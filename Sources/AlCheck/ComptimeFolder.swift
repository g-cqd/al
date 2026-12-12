internal import AlParse

/// Compile-time constant folder and dead-branch eliminator invoked during generic & comptime
/// monomorphization (`Taquin<#W: usize>` -> `Taquin__3` / `Taquin__4`).
///
/// Infers compile-time invariants (`#W == 3`, `(#W & 1) == 1`, `#W * #W`), folds constant
/// integer/boolean expressions, collapses dead `if` branches, and prunes unreachable tail code
/// after unconditional `return` statements before `AlVerify` and LLVM codegen ever run.
enum ComptimeFolder {
    static func foldBlock(_ block: BlockExpr) -> BlockExpr {
        var out: [Stmt] = []
        for stmt in block.statements {
            let folded = foldStmt(stmt)
            out.append(contentsOf: folded)
            if let last = out.last, case .returnStmt = last {
                return BlockExpr(statements: out, trailingExpr: nil)
            }
        }
        return BlockExpr(statements: out, trailingExpr: block.trailingExpr.map(foldExpr))
    }

    static func foldStmt(_ stmt: Stmt) -> [Stmt] {
        switch stmt {
            case .letBind(let n, let t, let v):
                return [.letBind(name: n, type: t, value: foldExpr(v))]
            case .asyncLetBind(let n, let t, let v):
                return [.asyncLetBind(name: n, type: t, value: foldExpr(v))]
            case .varBind(let n, let t, let v):
                return [.varBind(name: n, type: t, value: foldExpr(v))]
            case .assign(let n, let op, let v):
                return [.assign(target: n, op: op, value: foldExpr(v))]
            case .memberAssign(let n, let f, let op, let v):
                return [.memberAssign(target: n, field: f, op: op, value: foldExpr(v))]
            case .indexAssign(let n, let idx, let v):
                return [.indexAssign(target: n, index: foldExpr(idx), value: foldExpr(v))]
            case .returnStmt(let v):
                return [.returnStmt(v.map(foldExpr))]
            case .forRange(let fr):
                return [
                    .forRange(
                        ForRangeStmt(
                            binding: fr.binding,
                            start: foldExpr(fr.start),
                            end: foldExpr(fr.end),
                            inclusive: fr.inclusive,
                            invariant: fr.invariant.map(foldExpr),
                            limit: fr.limit.map(foldExpr),
                            body: foldBlock(fr.body)
                        )
                    )
                ]
            case .forCond(let fc):
                let cond = foldExpr(fc.cond)
                if case .boolLit(false) = cond { return [] }
                return [
                    .forCond(
                        ForCondStmt(
                            cond: cond,
                            invariant: fc.invariant.map(foldExpr),
                            limit: fc.limit.map(foldExpr),
                            body: foldBlock(fc.body)
                        )
                    )
                ]
            case .deferStmt(let onErr, let b):
                return [.deferStmt(onError: onErr, body: foldBlock(b))]
            case .expr(let expr):
                return foldExprStmt(expr)
            case .breakStmt, .continueStmt:
                return [stmt]
        }
    }

    private static func foldExprStmt(_ expr: Expr) -> [Stmt] {
        let folded = foldExpr(expr)
        if case .block(let blk) = folded {
            var res = blk.statements
            if let trailing = blk.trailingExpr { res.append(.expr(trailing)) }
            return res
        }
        return [.expr(folded)]
    }

    static func foldExpr(_ expr: Expr) -> Expr {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                return foldBinary(op: op, lhs: foldExpr(lhs), rhs: foldExpr(rhs))
            case .unary(let op, let inner):
                return foldUnary(op: op, inner: foldExpr(inner))
            case .ifExpr(let cond, let thenB, let elseB):
                return foldIf(cond: foldExpr(cond), thenB: thenB, elseB: elseB)
            case .block(let b):
                let fb = foldBlock(b)
                if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
                return .block(fb)
            case .call(let callee, let gArgs, let args):
                let newArgs = args.map { CallArg(label: $0.label, mode: $0.mode, value: foldExpr($0.value)) }
                return .call(callee: foldExpr(callee), genericArgs: gArgs, args: newArgs)
            case .member(let b, let m):
                return .member(base: foldExpr(b), name: m)
            case .index(let b, let i):
                return .index(base: foldExpr(b), index: foldExpr(i))
            case .cast(let inner, let ty):
                return .cast(foldExpr(inner), ty)
            case .moveExpr(let i): return .moveExpr(foldExpr(i))
            case .mutExpr(let i): return .mutExpr(foldExpr(i))
            case .awaitExpr(let i): return .awaitExpr(foldExpr(i))
            case .tryPropagate(let i): return .tryPropagate(foldExpr(i))
            case .switchExpr(let s, let arms):
                let newArms = arms.map {
                    SwitchArm(
                        patterns: $0.patterns,
                        guardExpr: $0.guardExpr.map(foldExpr),
                        isDefault: $0.isDefault,
                        body: foldBlock($0.body)
                    )
                }
                return .switchExpr(subject: foldExpr(s), arms: newArms)
            case .closure(let ps, let b):
                return .closure(params: ps, body: foldBlock(b))
            default:
                return expr
        }
    }

    private static func foldIf(cond: Expr, thenB: BlockExpr, elseB: BlockExpr?) -> Expr {
        if case .boolLit(true) = cond {
            let fb = foldBlock(thenB)
            if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
            return .block(fb)
        }
        if case .boolLit(false) = cond {
            guard let elseB else { return .block(BlockExpr(statements: [], trailingExpr: nil)) }
            let fb = foldBlock(elseB)
            if fb.statements.isEmpty, let t = fb.trailingExpr { return t }
            return .block(fb)
        }
        return .ifExpr(cond: cond, thenBranch: foldBlock(thenB), elseBranch: elseB.map(foldBlock))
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
