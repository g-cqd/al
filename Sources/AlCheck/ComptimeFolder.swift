internal import AlParse

/// Compile-time constant folder, pure-method constant propagator, and dead-branch eliminator
/// invoked during generic monomorphization (`Taquin<W: BoardWidth>` -> `Taquin__Width3` / `Taquin__Width4`,
/// `Taquin<W: usize>` -> `Taquin__3` / `Taquin__4`).
///
/// Automatically infers pure zero-argument constant methods (e.g., `Width3.width() -> 3`,
/// `Width4.goal() -> 0x0FEDCBA987654321`) without requiring `#` or `const` annotations, folds
/// constant integer/boolean expressions, collapses dead `if` branches, and prunes unreachable
/// tail code before `AlVerify` and LLVM codegen run.
enum ComptimeFolder {
    /// Infers all zero-parameter pure constant type methods in `module` (with fixed-point folding).
    static func inferConstMethods(in module: ModuleFile) -> [String: Expr] {
        var table: [String: Expr] = [:]
        var candidates: [(key: String, body: BlockExpr)] = []

        func collect(_ methods: [FunctionDecl], owner: String) {
            for m in methods where m.params.isEmpty && !m.isNative && m.body.statements.isEmpty {
                if m.body.trailingExpr != nil {
                    candidates.append(("\(owner).\(m.name)", m.body))
                }
            }
        }

        for decl in module.declarations {
            switch decl {
                case .structDecl(let s) where s.genericParams.isEmpty:
                    collect(s.methods, owner: s.name)
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    collect(e.methods, owner: e.name)
                case .extendDecl(let ext):
                    collect(ext.methods, owner: ext.targetTypeName)
                default:
                    break
            }
        }

        var changed = true
        while changed {
            changed = false
            for item in candidates where table[item.key] == nil {
                guard let trailing = item.body.trailingExpr else { continue }
                let folded = foldExpr(trailing, constMethods: table)
                switch folded {
                    case .intLit, .boolLit:
                        table[item.key] = folded
                        changed = true
                    default:
                        break
                }
            }
        }
        return table
    }

    static func foldBlock(_ block: BlockExpr, constMethods: [String: Expr] = [:]) -> BlockExpr {
        var out: [Stmt] = []
        for stmt in block.statements {
            let folded = foldStmt(stmt, constMethods: constMethods)
            out.append(contentsOf: folded)
            if let last = out.last, case .returnStmt = last {
                return BlockExpr(statements: out, trailingExpr: nil)
            }
        }
        return BlockExpr(
            statements: out,
            trailingExpr: block.trailingExpr.map { foldExpr($0, constMethods: constMethods) }
        )
    }

    static func foldStmt(_ stmt: Stmt, constMethods: [String: Expr] = [:]) -> [Stmt] {
        switch stmt {
            case .letBind(let n, let t, let v):
                return [.letBind(name: n, type: t, value: foldExpr(v, constMethods: constMethods))]
            case .asyncLetBind(let n, let t, let v):
                return [.asyncLetBind(name: n, type: t, value: foldExpr(v, constMethods: constMethods))]
            case .ghostBind(let n, let t, let v):
                return [.ghostBind(name: n, type: t, value: foldExpr(v, constMethods: constMethods))]
            case .varBind(let n, let t, let v):
                return [.varBind(name: n, type: t, value: foldExpr(v, constMethods: constMethods))]
            case .assign(let n, let op, let v):
                return [.assign(target: n, op: op, value: foldExpr(v, constMethods: constMethods))]
            case .memberAssign(let n, let f, let op, let v):
                return [.memberAssign(target: n, field: f, op: op, value: foldExpr(v, constMethods: constMethods))]
            case .indexAssign(let n, let idx, let v):
                return [
                    .indexAssign(
                        target: n,
                        index: foldExpr(idx, constMethods: constMethods),
                        value: foldExpr(v, constMethods: constMethods)
                    )
                ]
            case .returnStmt(let v):
                return [.returnStmt(v.map { foldExpr($0, constMethods: constMethods) })]
            case .forRange(let fr):
                return [
                    .forRange(
                        ForRangeStmt(
                            binding: fr.binding,
                            start: foldExpr(fr.start, constMethods: constMethods),
                            end: foldExpr(fr.end, constMethods: constMethods),
                            inclusive: fr.inclusive,
                            invariant: fr.invariant.map { foldExpr($0, constMethods: constMethods) },
                            limit: fr.limit.map { foldExpr($0, constMethods: constMethods) },
                            body: foldBlock(fr.body, constMethods: constMethods)
                        )
                    )
                ]
            case .forIn(let fi):
                return [
                    .forIn(
                        ForInStmt(
                            binding: fi.binding,
                            collection: foldExpr(fi.collection, constMethods: constMethods),
                            invariant: fi.invariant.map { foldExpr($0, constMethods: constMethods) },
                            limit: fi.limit.map { foldExpr($0, constMethods: constMethods) },
                            body: foldBlock(fi.body, constMethods: constMethods)
                        )
                    )
                ]
            case .forCond(let fc):
                let cond = foldExpr(fc.cond, constMethods: constMethods)
                if case .boolLit(false) = cond { return [] }
                return [
                    .forCond(
                        ForCondStmt(
                            cond: cond,
                            invariant: fc.invariant.map { foldExpr($0, constMethods: constMethods) },
                            limit: fc.limit.map { foldExpr($0, constMethods: constMethods) },
                            body: foldBlock(fc.body, constMethods: constMethods)
                        )
                    )
                ]
            case .deferStmt(let onErr, let errB, let b):
                return [.deferStmt(onError: onErr, errorBinding: errB, body: foldBlock(b, constMethods: constMethods))]
            case .throwStmt(let e):
                return [.throwStmt(foldExpr(e, constMethods: constMethods))]
            case .expr(let expr):
                return foldExprStmt(expr, constMethods: constMethods)
            case .breakStmt, .continueStmt:
                return [stmt]
        }
    }

    private static func foldExprStmt(_ expr: Expr, constMethods: [String: Expr]) -> [Stmt] {
        let folded = foldExpr(expr, constMethods: constMethods)
        if case .block(let blk) = folded {
            var res = blk.statements
            if let trailing = blk.trailingExpr { res.append(.expr(trailing)) }
            return res
        }
        return [.expr(folded)]
    }

    static func foldExpr(_ expr: Expr, constMethods: [String: Expr] = [:]) -> Expr {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                return foldBinary(
                    op: op,
                    lhs: foldExpr(lhs, constMethods: constMethods),
                    rhs: foldExpr(rhs, constMethods: constMethods)
                )
            case .unary(let op, let inner):
                return foldUnary(op: op, inner: foldExpr(inner, constMethods: constMethods))
            case .ifExpr(let cond, let thenB, let elseB):
                return foldIf(
                    cond: foldExpr(cond, constMethods: constMethods),
                    thenB: thenB,
                    elseB: elseB,
                    constMethods: constMethods
                )
            case .block(let b):
                let fb = foldBlock(b, constMethods: constMethods)
                if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
                return .block(fb)
            case .call(let callee, let gArgs, let args):
                let foldedCallee = foldExpr(callee, constMethods: constMethods)
                if gArgs.isEmpty && args.isEmpty,
                    case .member(.ident(let typeName), let methodName) = foldedCallee,
                    let constVal = constMethods["\(typeName).\(methodName)"]
                {
                    return constVal
                }
                let newArgs = args.map {
                    CallArg(
                        label: $0.label,
                        mode: $0.mode,
                        value: foldExpr($0.value, constMethods: constMethods),
                        isSpread: $0.isSpread
                    )
                }
                return .call(callee: foldedCallee, genericArgs: gArgs, args: newArgs)
            case .member(let b, let m):
                return .member(base: foldExpr(b, constMethods: constMethods), name: m)
            case .index(let b, let i):
                return .index(
                    base: foldExpr(b, constMethods: constMethods),
                    index: foldExpr(i, constMethods: constMethods)
                )
            case .slice, .arrayLit, .dictLit, .range, .spread:
                return foldCollectionOrRangeExpr(expr, constMethods: constMethods)
            case .cast(let inner, let ty):
                return .cast(foldExpr(inner, constMethods: constMethods), ty)
            case .moveExpr(let i): return .moveExpr(foldExpr(i, constMethods: constMethods))
            case .mutExpr(let i): return .mutExpr(foldExpr(i, constMethods: constMethods))
            case .awaitExpr(let i): return .awaitExpr(foldExpr(i, constMethods: constMethods))
            case .tryExpr(let i): return .tryExpr(foldExpr(i, constMethods: constMethods))
            case .doCatch(let b, let bind, let c):
                return .doCatch(
                    body: foldBlock(b, constMethods: constMethods),
                    errorBinding: bind,
                    catchBody: foldBlock(c, constMethods: constMethods)
                )
            case .tryPropagate(let i): return .tryPropagate(foldExpr(i, constMethods: constMethods))
            case .switchExpr(let s, let arms):
                let newArms = arms.map {
                    SwitchArm(
                        patterns: $0.patterns,
                        guardExpr: $0.guardExpr.map { foldExpr($0, constMethods: constMethods) },
                        isDefault: $0.isDefault,
                        body: foldBlock($0.body, constMethods: constMethods)
                    )
                }
                return .switchExpr(subject: foldExpr(s, constMethods: constMethods), arms: newArms)
            case .closure(let ps, let b):
                return .closure(params: ps, body: foldBlock(b, constMethods: constMethods))
            default:
                return expr
        }
    }

    private static func foldCollectionOrRangeExpr(_ expr: Expr, constMethods: [String: Expr]) -> Expr {
        let f: (Expr) -> Expr = { foldExpr($0, constMethods: constMethods) }
        switch expr {
            case .slice(let b, let s, let e, let inc):
                return .slice(base: f(b), start: s.map(f), end: e.map(f), inclusive: inc)
            case .arrayLit(let elems): return .arrayLit(elems.map(f))
            case .dictLit(let entries): return .dictLit(entries.map { DictEntry(key: f($0.key), value: f($0.value)) })
            case .tupleLit(let elems):
                return .tupleLit(elems.map { TupleExprElement(label: $0.label, value: f($0.value)) })
            case .range(let lo, let hi, let inc): return .range(start: f(lo), end: f(hi), inclusive: inc)
            case .spread(let inner): return .spread(f(inner))
            default: return expr
        }
    }

    private static func foldIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        constMethods: [String: Expr]
    ) -> Expr {
        if case .boolLit(true) = cond {
            let fb = foldBlock(thenB, constMethods: constMethods)
            if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
            return .block(fb)
        }
        if case .boolLit(false) = cond {
            guard let elseB else { return .block(BlockExpr(statements: [], trailingExpr: nil)) }
            let fb = foldBlock(elseB, constMethods: constMethods)
            if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
            return .block(fb)
        }
        return .ifExpr(
            cond: cond,
            thenBranch: foldBlock(thenB, constMethods: constMethods),
            elseBranch: elseB.map { foldBlock($0, constMethods: constMethods) }
        )
    }

    private static func foldUnary(op: UnaryOp, inner: Expr) -> Expr {
        switch (op, inner) {
            case (.not, .boolLit(let b)): return .boolLit(!b)
            case (.neg, .intLit(let v)): return .intLit(-v)
            case (.bitNot, .intLit(let v)): return .intLit(~v)
            default: return .unary(op, inner)
        }
    }

    private static func foldBinary(op: BinaryOp, lhs: Expr, rhs: Expr) -> Expr {
        if case .intLit(let a) = lhs, case .intLit(let b) = rhs {
            if let folded = foldIntBinary(op: op, a: a, b: b) { return folded }
        }
        if case .boolLit(let a) = lhs {
            switch op {
                case .and: return a ? rhs : .boolLit(false)
                case .or: return a ? .boolLit(true) : rhs
                case .eq: if case .boolLit(let b) = rhs { return .boolLit(a == b) }
                case .ne: if case .boolLit(let b) = rhs { return .boolLit(a != b) }
                default: break
            }
        }
        if case .boolLit(let b) = rhs {
            switch op {
                case .and: return b ? lhs : .boolLit(false)
                case .or: return b ? .boolLit(true) : lhs
                default: break
            }
        }
        return .binary(op, lhs, rhs)
    }

    private static func foldIntBinary(op: BinaryOp, a: Int64, b: Int64) -> Expr? {
        switch op {
            case .add, .addWrap: return .intLit(a &+ b)
            case .sub, .subWrap: return .intLit(a &- b)
            case .mul, .mulWrap: return .intLit(a &* b)
            case .div where b != 0: return .intLit(a / b)
            case .mod where b != 0: return .intLit(a % b)
            case .bitAnd: return .intLit(a & b)
            case .bitOr: return .intLit(a | b)
            case .bitXor: return .intLit(a ^ b)
            case .shl where b >= 0 && b < 64: return .intLit(a << b)
            case .shr where b >= 0 && b < 64: return .intLit(a >> b)
            case .eq: return .boolLit(a == b)
            case .ne: return .boolLit(a != b)
            case .lt: return .boolLit(a < b)
            case .le: return .boolLit(a <= b)
            case .gt: return .boolLit(a > b)
            case .ge: return .boolLit(a >= b)
            default: return nil
        }
    }
}

extension ComptimeFolder {
    static func requiresSpecialization(_ s: StructDecl) -> Bool {
        guard !s.genericParams.isEmpty else { return false }
        let scalarBounds: Set<String> = ["usize", "u8", "u16", "u32", "u64", "i32", "i64", "bool"]
        for gp in s.genericParams {
            if gp.isComptime { return true }
            if case .named(let b, _) = gp.constraint, scalarBounds.contains(b) { return true }
        }
        let gpNames = Set(s.genericParams.map(\.name))
        return s.methods.contains { blockMentionsTypeParam($0.body, names: gpNames) }
    }

    private static func blockMentionsTypeParam(_ block: BlockExpr, names: Set<String>) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .asyncLetBind(_, _, let v), .ghostBind(_, _, let v),
                    .varBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                    if exprMentionsTypeParam(v, names: names) { return true }
                case .indexAssign(_, let i, let v):
                    if exprMentionsTypeParam(i, names: names) || exprMentionsTypeParam(v, names: names) { return true }
                case .returnStmt(let v):
                    if let v, exprMentionsTypeParam(v, names: names) { return true }
                case .forRange(let fr):
                    if exprMentionsTypeParam(fr.start, names: names) || exprMentionsTypeParam(fr.end, names: names)
                        || blockMentionsTypeParam(fr.body, names: names)
                    {
                        return true
                    }
                case .forCond(let fc):
                    if exprMentionsTypeParam(fc.cond, names: names) || blockMentionsTypeParam(fc.body, names: names) {
                        return true
                    }
                case .forIn(let fi):
                    if exprMentionsTypeParam(fi.collection, names: names)
                        || blockMentionsTypeParam(fi.body, names: names)
                    {
                        return true
                    }
                case .deferStmt(_, _, let b):
                    if blockMentionsTypeParam(b, names: names) { return true }
                case .throwStmt(let e):
                    if exprMentionsTypeParam(e, names: names) { return true }
                case .breakStmt, .continueStmt:
                    break
            }
        }
        if let t = block.trailingExpr, exprMentionsTypeParam(t, names: names) { return true }
        return false
    }

    private static func exprMentionsTypeParam(_ expr: Expr, names: Set<String>) -> Bool {
        switch expr {
            case .member(.ident(let n), _):
                return names.contains(n)
            case .genericType(_, let gArgs):
                return gArgs.contains {
                    if case .named(let n, _) = $0 { return names.contains(n) }
                    return false
                }
            case .call(let c, _, let args):
                return exprMentionsTypeParam(c, names: names)
                    || args.contains { exprMentionsTypeParam($0.value, names: names) }
            case .member(let b, _):
                return exprMentionsTypeParam(b, names: names)
            case .index(let b, let i):
                return exprMentionsTypeParam(b, names: names) || exprMentionsTypeParam(i, names: names)
            case .slice(let b, let s, let e, _):
                return exprMentionsTypeParam(b, names: names)
                    || (s.map { exprMentionsTypeParam($0, names: names) } ?? false)
                    || (e.map { exprMentionsTypeParam($0, names: names) } ?? false)
            case .arrayLit(let elems):
                return elems.contains { exprMentionsTypeParam($0, names: names) }
            case .dictLit(let entries):
                return entries.contains {
                    exprMentionsTypeParam($0.key, names: names) || exprMentionsTypeParam($0.value, names: names)
                }
            case .tupleLit(let elems):
                return elems.contains { exprMentionsTypeParam($0.value, names: names) }
            case .range(let lo, let hi, _):
                return exprMentionsTypeParam(lo, names: names) || exprMentionsTypeParam(hi, names: names)
            case .spread(let inner):
                return exprMentionsTypeParam(inner, names: names)
            case .binary(_, let l, let r):
                return exprMentionsTypeParam(l, names: names) || exprMentionsTypeParam(r, names: names)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                return exprMentionsTypeParam(i, names: names)
            case .doCatch(let b, _, let c):
                return blockMentionsTypeParam(b, names: names) || blockMentionsTypeParam(c, names: names)
            case .ifExpr(let c, let t, let e):
                return exprMentionsTypeParam(c, names: names) || blockMentionsTypeParam(t, names: names)
                    || (e.map { blockMentionsTypeParam($0, names: names) } ?? false)
            case .block(let b), .closure(_, let b):
                return blockMentionsTypeParam(b, names: names)
            default:
                return false
        }
    }
}
