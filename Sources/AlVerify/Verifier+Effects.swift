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
        let structLayouts: [String: StructLayout]
        /// Callee/parameter pairs being analysed (recursion yields "every field").
        var visiting: Set<String> = []

        init(env: [String: SMTBinding], ctx: SMTContext) {
            self.env = env
            self.functions = ctx.functions
            self.enclosingType = ctx.enclosingType
            self.structLayouts = ctx.structLayouts
        }

        private init(
            env: [String: SMTBinding],
            enclosingType: String?,
            visiting: Set<String>,
            like other: WriteSetResolver
        ) {
            self.env = env
            self.functions = other.functions
            self.enclosingType = enclosingType
            self.structLayouts = other.structLayouts
            self.visiting = visiting
        }

        /// Whether `root.a.b.method(...)` may change `root.a.b`: unless the path resolves to a struct whose
        /// `method` does not take `mut self`.
        func nestedReceiverMayMutate(root: String, fields: [String], method: String) -> Bool {
            var owner: String?
            switch env[root]?.type.unwrappedSecret {
                case .structType(let n), .linear(let n): owner = n
                default: owner = root == "self" ? enclosingType : nil
            }
            for field in fields {
                guard let current = owner, let fieldType = structLayouts[current]?.field(field)?.type else {
                    return true
                }
                switch fieldType.unwrappedSecret {
                    case .structType(let n), .linear(let n): owner = n
                    default: return true
                }
            }
            guard let owner, let entry = functions["\(owner).\(method)"] else { return true }
            return entry.decl.params.contains { $0.name == "self" && $0.mode == .mut }
        }

        /// The function a call resolves to, with its key; `nil` when it cannot be resolved statically.
        func calleeEntry(_ callee: Expr) -> (key: String, entry: (decl: FunctionDecl, sig: FunctionSignature))? {
            var keys: [String] = []
            switch callee {
                case .ident(let name):
                    if let enclosingType { keys.append("\(enclosingType).\(name)") }
                    keys.append(name)
                case .member(.ident(let base), let method):
                    keys.append("\(base).\(method)")
                    switch env[base]?.type.unwrappedSecret {
                        case .structType(let n), .linear(let n): keys.append("\(n).\(method)")
                        default: if base == "self", let enclosingType { keys.append("\(enclosingType).\(method)") }
                    }
                default: break
            }
            for key in keys {
                if let entry = functions[key] { return (key, entry) }
            }
            return nil
        }

        /// The fields of a `mut` struct argument that the callee can change: the fields it assigns directly, plus
        /// those changed by the functions it passes the parameter on to. `nil` means "possibly every field"
        /// (unresolved or native callee, whole-value assignment, mutating method on the parameter, recursion,
        /// a non-struct parameter).
        func mutatedFields(callee: Expr, argumentIndex: Int, argumentCount: Int) -> Set<String>? {
            guard let (key, entry) = calleeEntry(callee), !entry.decl.isNative else { return nil }
            let params = Array(zip(entry.decl.params, entry.sig.params).filter { $0.0.name != "self" })
            guard params.count == argumentCount, argumentIndex < params.count else { return nil }
            let (param, paramType) = params[argumentIndex]
            switch paramType.unwrappedSecret {
                case .structType, .linear: break
                default: return nil
            }
            let visitKey = "\(key)#\(param.name)"
            guard !visiting.contains(visitKey), visiting.count < 16 else { return nil }
            var calleeEnv: [String: SMTBinding] = [:]
            for (p, ty) in zip(entry.decl.params, entry.sig.params) {
                calleeEnv[p.name] = SMTBinding(smt: p.name, type: ty)
            }
            let owner = key.split(separator: ".").count > 1 ? key.split(separator: ".").first.map(String.init) : nil
            let inner = WriteSetResolver(
                env: calleeEnv,
                enclosingType: owner,
                visiting: visiting.union([visitKey]),
                like: self
            )
            let modified = Verifier.collectModifiedVars(in: entry.decl.body, resolver: inner)
            if modified.contains(param.name) || modified.contains("\(param.name).*") { return nil }
            let prefix = "\(param.name)."
            var fields: Set<String> = []
            for name in modified where name.hasPrefix(prefix) {
                fields.insert(String(name.dropFirst(prefix.count).split(separator: ".").first ?? ""))
            }
            // A local shadowing the parameter can only add fields here (its writes are counted too), never hide one.
            return fields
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
                case .deferStmt(_, _, let b): collectIndexWrites(in: b, into: &out)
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
            case .deferStmt(_, _, let body):
                out.formUnion(collectModifiedVars(in: body, resolver: resolver))
            case .returnStmt(nil), .breakStmt, .continueStmt:
                break
        }
    }

    static func collectExprEffects(_ expr: Expr, resolver: WriteSetResolver, into out: inout Set<String>) {
        switch expr {
            case .call(let callee, _, let args):
                if isWait(expr), let owner = resolver.enclosingType, resolver.structLayouts[owner]?.isActor == true {
                    out.insert("self.*")
                }
                if case .member(.ident(let base), let method) = callee, resolver.receiverMayMutate(base, method) {
                    out.insert("\(base).*")
                }
                // `root.a.b.method(...)`: a mutating method on a nested field changes that field's bindings.
                if case .member(let receiver, let method) = callee, case .member = receiver,
                    let path = memberPath(receiver),
                    resolver.nestedReceiverMayMutate(root: path.root, fields: path.fields, method: method)
                {
                    out.insert("\(([path.root] + path.fields).joined(separator: ".")).*")
                }
                for (index, arg) in args.enumerated() {
                    if arg.mode == .mut, let name = rootIdent(arg.value) {
                        // A `mut` struct argument changes only the fields its callee can write.
                        if case .ident = arg.value,
                            let fields = resolver.mutatedFields(
                                callee: callee,
                                argumentIndex: index,
                                argumentCount: args.count
                            )
                        {
                            for field in fields { out.insert("\(name).\(field)") }
                        } else {
                            out.insert(name)
                        }
                    }
                    collectExprEffects(arg.value, resolver: resolver, into: &out)
                }
                collectExprEffects(callee, resolver: resolver, into: &out)
            case .mutExpr(let inner):
                if let name = rootIdent(inner) { out.insert(name) }
            case .binary(_, let l, let r), .index(let l, let r):
                collectExprEffects(l, resolver: resolver, into: &out)
                collectExprEffects(r, resolver: resolver, into: &out)
            case .awaitExpr(let inner):
                // An actor gives up its isolation while it waits: other calls may run on it and change its
                // state, so nothing known about `self` before an `await` is known after it.
                if let owner = resolver.enclosingType, resolver.structLayouts[owner]?.isActor == true {
                    out.insert("self.*")
                }
                collectExprEffects(inner, resolver: resolver, into: &out)
            case .unary(_, let inner), .cast(let inner, _), .moveExpr(let inner),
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

    /// `root.a.b` as its root variable and field path.
    private static func memberPath(_ expr: Expr) -> (root: String, fields: [String])? {
        switch expr {
            case .ident(let name): return (name, [])
            case .member(let base, let field):
                guard let inner = memberPath(base) else { return nil }
                return (inner.root, inner.fields + [field])
            default: return nil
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
            } else {
                // A whole variable also covers its fields: `p = …` or `f(mut p)` changes every `p.<field>`.
                if env[name] != nil { targets.insert(name) }
                let prefix = "\(name)."
                for key in env.keys where key.hasPrefix(prefix) { targets.insert(key) }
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
