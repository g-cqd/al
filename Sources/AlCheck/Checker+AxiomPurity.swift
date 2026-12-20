internal import AlParse

/// Fail-closed purity & conformer checks for relational protocol `axiom`s (AX-3, RT-AX-3-S0).
///
/// - Every expression kind is matched explicitly; unlisted kinds are rejected (never silently accepted).
/// - Every callee must resolve, through the checker's own types, to a function declared
///   `spec { effects no_alloc, no_recursion }` (non-`unsafe`, non-`async`, non-`throws`, non-`extern`),
///   the same bar `invariant { ... }` predicates must clear. Chained receivers (`a.f().g()`) resolve via the
///   type of the receiver expression, so they cannot hide an impure callee.
extension Checker {
    struct AxiomPurityContext {
        let qualName: String
        let pureCallees: Set<String>
    }

    /// Returns `true` iff `typeName` can carry checked axioms; payload enums and unknown conformers fail closed.
    static func axiomConformerSupported(
        _ typeName: String,
        protoName: String,
        protocols: [String: ProtocolDecl],
        tables: ModuleTables,
        into diagnostics: inout [CheckDiagnostic]
    ) -> Bool {
        if tables.structLayouts[typeName] != nil { return true }
        guard let layout = tables.enumLayouts[typeName] else { return false }
        if layout.cases.allSatisfy({ $0.payloadType == nil }) { return true }
        var visited: Set<String> = []
        guard protocolHasAxioms(protoName, protocols: protocols, visited: &visited) else { return false }
        diagnostics.append(
            CheckDiagnostic(
                message:
                    "protocol axioms on payload enum '\(typeName)' (conformance to '\(protoName)') are not supported yet",
                functionName: typeName
            )
        )
        return false
    }

    private static func protocolHasAxioms(
        _ name: String,
        protocols: [String: ProtocolDecl],
        visited: inout Set<String>
    ) -> Bool {
        guard visited.insert(name).inserted, let proto = protocols[name] else { return false }
        if !proto.axioms.isEmpty { return true }
        return proto.inheritedProtocols.contains { parent in
            guard case .named(let pn, _) = parent else { return false }
            return protocolHasAxioms(pn, protocols: protocols, visited: &visited)
        }
    }

    private static func axiomPurityFail(_ what: String, purity: AxiomPurityContext, ctx: inout FunctionContext) {
        ctx.diagnostics.append(
            CheckDiagnostic(
                message: "protocol axiom '\(purity.qualName)' must be pure and wait-free (cannot contain \(what))",
                functionName: purity.qualName
            )
        )
    }

    static func checkAxiomPurity(_ expr: Expr, purity: AxiomPurityContext, ctx: inout FunctionContext) {
        func walk(_ e: Expr) { checkAxiomPurity(e, purity: purity, ctx: &ctx) }
        func walkBlock(_ b: BlockExpr) {
            if b.isUnsafe { axiomPurityFail("'unsafe'", purity: purity, ctx: &ctx) }
            if !b.statements.isEmpty { axiomPurityFail("statements", purity: purity, ctx: &ctx) }
            if let t = b.trailingExpr { walk(t) }
        }
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident:
                break
            case .contextualMember(_, let args):
                for a in args ?? [] { walk(a.value) }
            case .contextualInit(let args):
                for a in args { walk(a.value) }
            case .arrayLit(let elems):
                for el in elems { walk(el) }
            case .range(let start, let end, _):
                walk(start)
                walk(end)
            case .member(let base, _), .unary(_, let base), .cast(let base, _):
                walk(base)
            case .index(let base, let idx):
                walk(base)
                walk(idx)
            case .slice(let base, let start, let end, _):
                walk(base)
                if let start { walk(start) }
                if let end { walk(end) }
            case .binary(_, let l, let r):
                walk(l)
                walk(r)
            case .ifExpr(let c, let t, let el):
                walk(c)
                walkBlock(t)
                if let el { walkBlock(el) }
            case .switchExpr(let subject, let arms):
                walk(subject)
                for arm in arms {
                    if let g = arm.guardExpr { walk(g) }
                    walkBlock(arm.body)
                }
            case .block(let b):
                walkBlock(b)
            case .call(let callee, _, let args):
                checkAxiomCallee(callee, purity: purity, ctx: &ctx)
                for a in args { walk(a.value) }
            case .awaitExpr: axiomPurityFail("'await'", purity: purity, ctx: &ctx)
            case .tryExpr, .tryPropagate, .doCatch: axiomPurityFail("'try'", purity: purity, ctx: &ctx)
            case .mutExpr: axiomPurityFail("'mut'", purity: purity, ctx: &ctx)
            case .moveExpr: axiomPurityFail("'move'", purity: purity, ctx: &ctx)
            case .closure: axiomPurityFail("closures", purity: purity, ctx: &ctx)
            case .dictLit, .tupleLit, .spread, .keyPath, .genericType:
                axiomPurityFail("unsupported expression", purity: purity, ctx: &ctx)
        }
    }

    private static func axiomNominalName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n): return n
            default: return nil
        }
    }

    /// Resolves the callee through the checker's types on a scratch context, then requires an explicitly pure target.
    private static func checkAxiomCallee(_ callee: Expr, purity: AxiomPurityContext, ctx: inout FunctionContext) {
        let key: String?
        switch callee {
            case .ident(let n) where ctx.structLayouts[n] != nil:
                // Memberwise construction is pure unless the type declares an explicit `init`.
                key = ctx.fnSigs["\(n).init"] == nil ? nil : "\(n).init"
                if key == nil { return }
            case .ident(let n):
                key = n
            case .member(.ident(let t), let m)
            where ctx.env[t] == nil && (ctx.structLayouts[t] != nil || ctx.enumLayouts[t] != nil):
                key = "\(t).\(m)"
            case .member(let base, let m):
                checkAxiomPurity(base, purity: purity, ctx: &ctx)
                var scratch = ctx
                key = axiomNominalName(checkExpr(base, ctx: &scratch)).map { "\($0).\(m)" }
            default:
                key = nil
        }
        guard let key else {
            axiomPurityFail("unresolvable call", purity: purity, ctx: &ctx)
            return
        }
        if !purity.pureCallees.contains(key) {
            axiomPurityFail(
                "call to '\(key)' not declared 'spec { effects no_alloc, no_recursion }'",
                purity: purity,
                ctx: &ctx
            )
        }
    }

    /// Type-checks one axiom expression after its purity check. A purity failure stops there, so a rejected
    /// callee does not cascade into unrelated "undeclared function" or "got 'void'" errors.
    static func checkAxiomExpr(
        _ expr: Expr,
        what: String,
        qualName: String,
        purity: AxiomPurityContext,
        ctx: inout FunctionContext
    ) {
        let before = ctx.diagnostics.count
        checkAxiomPurity(expr, purity: purity, ctx: &ctx)
        guard ctx.diagnostics.count == before else { return }
        let ty = checkExpr(expr, ctx: &ctx).unwrappedSecret
        if ty != .bool {
            ctx.error("protocol axiom \(what) on '\(qualName)' must have type 'bool', got '\(ty)'")
        }
    }

    /// Resolves `.case` operands of `==` / `!=` against the other operand's unit-enum type
    /// (`a == .on` becomes `a == Mode.on`), as the sugar pass does for ordinary function bodies.
    static func resolveAxiomContextualMembers(_ expr: Expr, ctx: FunctionContext) -> Expr {
        func enumName(of e: Expr) -> String? {
            var scratch = ctx
            scratch.diagnostics = []
            if case .enumType(let n) = checkExpr(e, ctx: &scratch).unwrappedSecret { return n }
            return nil
        }
        func resolve(_ side: Expr, against other: Expr) -> Expr {
            guard case .contextualMember(let name, nil) = side, let en = enumName(of: other),
                ctx.enumLayouts[en]?.case(name) != nil
            else { return resolveAxiomContextualMembers(side, ctx: ctx) }
            return .member(base: .ident(en), name: name)
        }
        switch expr {
            case .binary(let op, let l, let r) where op == .eq || op == .ne:
                return .binary(op, resolve(l, against: r), resolve(r, against: l))
            case .binary(let op, let l, let r):
                return .binary(
                    op,
                    resolveAxiomContextualMembers(l, ctx: ctx),
                    resolveAxiomContextualMembers(r, ctx: ctx)
                )
            case .unary(let op, let inner):
                return .unary(op, resolveAxiomContextualMembers(inner, ctx: ctx))
            default:
                return expr
        }
    }
}
