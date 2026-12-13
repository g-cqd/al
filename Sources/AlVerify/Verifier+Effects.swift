internal import AlCheck
internal import AlParse

/// Write-set analysis for loop and call havocking.
///
/// Collects every variable a block may change: assignments at any depth (including inside nested
/// expressions), scalar `mut` arguments, and `base.*` for receivers of method calls (which may mutate
/// `self`). Span contents changed by index writes or `mut` span arguments are collected separately.
extension Verifier {
    /// Decides whether `base.method(...)` may change `base`: only for `mut self` methods, or when the call
    /// cannot be resolved to a method of `base`'s struct type.
    struct WriteSetResolver {
        let env: [String: SMTBinding]
        let functions: [String: (decl: FunctionDecl, sig: FunctionSignature)]
        let enclosingType: String?

        init(env: [String: SMTBinding], ctx: SMTContext) {
            self.env = env
            self.functions = ctx.functions
            self.enclosingType = ctx.enclosingType
        }

        func receiverMayMutate(_ base: String, _ method: String) -> Bool {
            if functions["\(base).\(method)"] != nil { return false }  // static call on a type name
            let owner: String?
            switch env[base]?.type.unwrappedSecret {
                case .structType(let n), .linear(let n): owner = n
                default: owner = base == "self" ? enclosingType : nil
            }
            guard let owner, let entry = functions["\(owner).\(method)"] else { return true }
            return entry.decl.params.contains { $0.name == "self" && $0.mode == .mut }
        }
    }

    static func collectModifiedVars(in block: BlockExpr, resolver: WriteSetResolver) -> Set<String> {
        var modified: Set<String> = []
        for stmt in block.statements { collectStmtEffects(stmt, resolver: resolver, into: &modified) }
        if let trailing = block.trailingExpr { collectExprEffects(trailing, resolver: resolver, into: &modified) }
        return modified
    }

    static func collectModifiedArrays(in block: BlockExpr, resolver: WriteSetResolver) -> Set<String> {
        var arrays: Set<String> = []
        for name in collectModifiedVars(in: block, resolver: resolver) where !name.hasSuffix(".*") {
            arrays.insert(name)
        }
        collectIndexWrites(in: block, into: &arrays)
        return arrays
    }

    private static func collectIndexWrites(in block: BlockExpr, into out: inout Set<String>) {
        for stmt in block.statements {
            switch stmt {
                case .indexAssign(let target, _, _): out.insert(target)
                case .forRange(let l): collectIndexWrites(in: l.body, into: &out)
                case .forIn(let l): collectIndexWrites(in: l.body, into: &out)
                case .forCond(let l): collectIndexWrites(in: l.body, into: &out)
                case .deferStmt(_, let b): collectIndexWrites(in: b, into: &out)
                case .expr(let e), .letBind(_, _, let e), .varBind(_, _, let e), .assign(_, _, let e):
                    forEachNestedBlock(in: e) { collectIndexWrites(in: $0, into: &out) }
                default: break
            }
        }
        if let trailing = block.trailingExpr {
            forEachNestedBlock(in: trailing) { collectIndexWrites(in: $0, into: &out) }
        }
    }

    private static func collectStmtEffects(_ stmt: Stmt, resolver: WriteSetResolver, into out: inout Set<String>) {
        switch stmt {
            case .assign(let name, _, let val):
                out.insert(name)
                collectExprEffects(val, resolver: resolver, into: &out)
            case .memberAssign(let base, let field, _, let val):
                out.insert("\(base).\(field)")
                collectExprEffects(val, resolver: resolver, into: &out)
            case .indexAssign(_, let idx, let val):
                collectExprEffects(idx, resolver: resolver, into: &out)
                collectExprEffects(val, resolver: resolver, into: &out)
            case .letBind(_, _, let val), .varBind(_, _, let val), .asyncLetBind(_, _, let val),
                .ghostBind(_, _, let val),
                .expr(let val), .throwStmt(let val):
                collectExprEffects(val, resolver: resolver, into: &out)
            case .returnStmt(let val?):
                collectExprEffects(val, resolver: resolver, into: &out)
            case .forRange(let l):
                collectExprEffects(l.start, resolver: resolver, into: &out)
                collectExprEffects(l.end, resolver: resolver, into: &out)
                out.formUnion(collectModifiedVars(in: l.body, resolver: resolver))
            case .forIn(let l):
                collectExprEffects(l.collection, resolver: resolver, into: &out)
                out.formUnion(collectModifiedVars(in: l.body, resolver: resolver))
            case .forCond(let l):
                collectExprEffects(l.cond, resolver: resolver, into: &out)
                out.formUnion(collectModifiedVars(in: l.body, resolver: resolver))
            case .deferStmt(_, let body):
                out.formUnion(collectModifiedVars(in: body, resolver: resolver))
            case .returnStmt(nil), .breakStmt, .continueStmt:
                break
        }
    }

    static func collectExprEffects(_ expr: Expr, resolver: WriteSetResolver, into out: inout Set<String>) {
        switch expr {
            case .call(let callee, _, let args):
                if case .member(.ident(let base), let method) = callee, resolver.receiverMayMutate(base, method) {
                    out.insert("\(base).*")
                }
                for arg in args {
                    if arg.mode == .mut, let name = rootIdent(arg.value) { out.insert(name) }
                    collectExprEffects(arg.value, resolver: resolver, into: &out)
                }
                collectExprEffects(callee, resolver: resolver, into: &out)
            case .mutExpr(let inner):
                if let name = rootIdent(inner) { out.insert(name) }
            case .binary(_, let l, let r), .index(let l, let r):
                collectExprEffects(l, resolver: resolver, into: &out)
                collectExprEffects(r, resolver: resolver, into: &out)
            case .unary(_, let inner), .cast(let inner, _), .moveExpr(let inner), .awaitExpr(let inner),
                .tryExpr(let inner), .tryPropagate(let inner), .member(let inner, _):
                collectExprEffects(inner, resolver: resolver, into: &out)
            case .contextualInit(let args):
                for arg in args { collectExprEffects(arg.value, resolver: resolver, into: &out) }
            case .contextualMember(_, let args?):
                for arg in args { collectExprEffects(arg.value, resolver: resolver, into: &out) }
            default:
                forEachNestedBlock(in: expr) { out.formUnion(collectModifiedVars(in: $0, resolver: resolver)) }
        }
    }

    /// Calls `body` for every block directly nested in `expr` (branches, arms, closures, do/catch).
    static func forEachNestedBlock(in expr: Expr, _ body: (BlockExpr) -> Void) {
        switch expr {
            case .ifExpr(_, let t, let e):
                body(t)
                if let e { body(e) }
            case .switchExpr(_, let arms):
                for a in arms { body(a.body) }
            case .block(let b), .closure(_, let b):
                body(b)
            case .doCatch(let b, _, let h):
                body(b)
                body(h)
            default:
                break
        }
    }

    private static func rootIdent(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner): return rootIdent(inner)
            default: return nil
        }
    }

    /// Replaces each named binding (or every `base.<field>` for `base.*`) by a fresh unconstrained symbol.
    static func havocVars(_ names: Set<String>, in env: inout [String: SMTBinding], ctx: inout SMTContext) {
        var targets: Set<String> = []
        for name in names {
            if name.hasSuffix(".*") {
                let prefix = String(name.dropLast())
                for key in env.keys where key.hasPrefix(prefix) { targets.insert(key) }
            } else if env[name] != nil {
                targets.insert(name)
            }
        }
        for name in targets.sorted() {
            guard let existing = env[name] else { continue }
            guard existing.type.portableBitWidth != nil || existing.type.unwrappedSecret == .bool else { continue }
            let safeName = String(name.map { $0 == "." ? "_" : $0 })
            let freshSym = ctx.fresh("havoc_\(safeName)")
            ctx.decls.append("(declare-const \(freshSym) \(smtSort(for: existing.type)))")
            env[name] = SMTBinding(smt: freshSym, type: existing.type)
        }
    }

    static func havocArrays(_ names: Set<String>, ctx: inout SMTContext) {
        for name in names.sorted() where ctx.spanArrays[name] != nil || ctx.spanElemTypes[name] != nil {
            ctx.havocSpanContents(name, elemType: ctx.spanElemTypes[name] ?? .u8)
        }
    }
}
