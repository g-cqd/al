internal import AlParse

/// Static checking of relational protocol `axiom`s instantiated per concrete conformance (AX-3).
extension Checker {
    static func checkTypeInvariantsAndAxioms(
        module: ModuleFile,
        specialized: [StructDecl],
        tables: ModuleTables,
        meta: inout ModuleMetadata
    ) {
        checkTypeInvariants(module: module, specialized: specialized, tables: tables, into: &meta.diagnostics)
        meta.protocolAxioms = checkProtocolAxioms(
            module: module,
            specialized: specialized,
            tables: tables,
            into: &meta.diagnostics
        )
    }

    static func checkProtocolAxioms(
        module: ModuleFile,
        specialized: [StructDecl],
        tables: ModuleTables,
        into diagnostics: inout [CheckDiagnostic]
    ) -> [CheckedProtocolAxiom] {
        var protocols: [String: ProtocolDecl] = [:]
        var typeAliases: [String: [String: TypeExpr]] = [:]
        var conformances: [(typeName: String, protoName: String, isLocal: Bool)] = []
        var enumRawConformances: [(typeName: String, raw: TypeExpr, isLocal: Bool)] = []
        let localStart = min(module.localDeclStartIndex, module.declarations.count)

        func addConformances(_ typeName: String, _ list: [TypeExpr], isLocal: Bool) {
            for c in list {
                if case .named(let pn, _) = c, pn != "Sendable", pn != "unsafe Sendable" {
                    conformances.append((typeName, pn, isLocal))
                }
            }
        }
        for (idx, decl) in module.declarations.enumerated() {
            let isLocal = idx >= localStart
            switch decl {
                case .protocolDecl(let p): protocols[p.name] = p
                case .structDecl(let s) where !requiresSpecialization(s):
                    typeAliases[s.name] = s.typeAliases
                    addConformances(s.name, s.conformances, isLocal: isLocal)
                case .actorDecl(let a):
                    addConformances(a.name, a.conformances, isLocal: isLocal)
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    // `enum E: P` parses `P` as a raw type; it is resolved against protocols below.
                    if let raw = e.rawType { enumRawConformances.append((e.name, raw, isLocal)) }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    addConformances(ext.targetTypeName, ext.conformances, isLocal: isLocal)
                default: break
            }
        }
        for s in specialized {
            typeAliases[s.name] = s.typeAliases
            addConformances(s.name, s.conformances, isLocal: true)
        }

        for e in enumRawConformances {
            if case .named(let pn, _) = e.raw, protocols[pn] != nil { conformances.append((e.typeName, pn, e.isLocal)) }
        }

        let pureCallees = collectPureInvariantCallees(module: module, specialized: specialized)
        var out: [CheckedProtocolAxiom] = []
        var seen: Set<String> = []
        for entry in conformances
        where
            axiomConformerSupported(
                entry.typeName,
                protoName: entry.protoName,
                protocols: protocols,
                tables: tables,
                into: &diagnostics
            )
        {
            var visitedProtos: Set<String> = []
            for (originProto, axiom) in collectAxiomsRecursive(
                entry.protoName,
                protocols: protocols,
                visited: &visitedProtos
            ) {
                let dedup = "\(entry.typeName)::\(originProto)::\(axiom.name)"
                guard seen.insert(dedup).inserted else { continue }
                if let checked = checkOneAxiom(
                    AxiomCheckInput(
                        protoName: originProto,
                        typeName: entry.typeName,
                        axiom: axiom,
                        aliases: typeAliases[entry.typeName] ?? [:],
                        isLocal: entry.isLocal,
                        policy: module.policy,
                        tables: tables,
                        pureCallees: pureCallees
                    ),
                    into: &diagnostics
                ) {
                    out.append(checked)
                }
            }
        }
        return out
    }

    private struct AxiomCheckInput {
        let protoName: String
        let typeName: String
        let axiom: ProtocolAxiomDecl
        let aliases: [String: TypeExpr]
        let isLocal: Bool
        let policy: SafetyPolicy
        let tables: ModuleTables
        let pureCallees: Set<String>
    }

    private static func collectAxiomsRecursive(
        _ protoName: String,
        protocols: [String: ProtocolDecl],
        visited: inout Set<String>
    ) -> [(proto: String, axiom: ProtocolAxiomDecl)] {
        guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
        var out = proto.axioms.map { (protoName, $0) }
        for parent in proto.inheritedProtocols {
            if case .named(let pName, _) = parent {
                out.append(contentsOf: collectAxiomsRecursive(pName, protocols: protocols, visited: &visited))
            }
        }
        return out
    }

    private static func substituteAxiomType(
        _ ty: TypeExpr,
        selfName: String,
        aliases: [String: TypeExpr]
    ) -> TypeExpr {
        switch ty {
            case .named(let n, let args):
                if n == "Self", args.isEmpty { return .named(name: selfName, args: []) }
                if let resolved = aliases[n], args.isEmpty { return resolved }
                return .named(
                    name: n,
                    args: args.map { substituteAxiomType($0, selfName: selfName, aliases: aliases) }
                )
            case .secret(let inner): return .secret(substituteAxiomType(inner, selfName: selfName, aliases: aliases))
            case .optional(let inner):
                return .optional(substituteAxiomType(inner, selfName: selfName, aliases: aliases))
            default: return ty
        }
    }

    private static func substituteSelfInExpr(_ expr: Expr, selfName: String) -> Expr {
        ExprRewriter { e in
            switch e {
                case .ident("Self"): return .ident(selfName)
                case .member(.ident("Self"), let m): return .member(base: .ident(selfName), name: m)
                default: return e
            }
        }
        .expr(expr)
    }

    private static func checkOneAxiom(
        _ input: AxiomCheckInput,
        into diagnostics: inout [CheckDiagnostic]
    ) -> CheckedProtocolAxiom? {
        let qualName = "\(input.typeName).axiom.\(input.protoName).\(input.axiom.name)"
        guard !input.axiom.predicates.isEmpty else {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "protocol axiom '\(input.protoName).\(input.axiom.name)' must contain at least one predicate",
                    functionName: qualName
                )
            )
            return nil
        }

        let synthFn = FunctionDecl(
            visibility: .private,
            target: nil,
            name: qualName,
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: BlockExpr(statements: [], trailingExpr: nil)
        )
        var ctx = makeContext(
            fn: synthFn,
            qualifiedName: qualName,
            enclosingType: input.typeName,
            policy: input.policy,
            tables: input.tables
        )
        ctx.inGhostContext = true
        let resolvedParams = bindAxiomParams(input: input, qualName: qualName, ctx: &ctx)
        let purity = AxiomPurityContext(qualName: qualName, pureCallees: input.pureCallees)

        let substPre = input.axiom.precondition.map {
            let rewritten = resolveAxiomContextualMembers(substituteSelfInExpr($0, selfName: input.typeName), ctx: ctx)
            return lowerAxiomOperators(rewritten, ctx: ctx)
        }
        if let pre = substPre {
            checkAxiomExpr(pre, what: "'where' guard", qualName: qualName, purity: purity, ctx: &ctx)
        }
        var substPreds: [Expr] = []
        for pred in input.axiom.predicates {
            let rewritten = resolveAxiomContextualMembers(
                substituteSelfInExpr(pred, selfName: input.typeName),
                ctx: ctx
            )
            let sp = lowerAxiomOperators(rewritten, ctx: ctx)
            checkAxiomExpr(sp, what: "predicate", qualName: qualName, purity: purity, ctx: &ctx)
            substPreds.append(sp)
        }
        var seenMessages: Set<String> = []
        let unique = ctx.diagnostics.filter { seenMessages.insert($0.message).inserted }
        diagnostics.append(contentsOf: unique)
        guard unique.isEmpty else { return nil }
        return CheckedProtocolAxiom(
            protocolName: input.protoName,
            conformingType: input.typeName,
            axiomName: input.axiom.name,
            params: resolvedParams,
            precondition: substPre,
            predicates: substPreds,
            isLocal: input.isLocal
        )
    }

    private static func bindAxiomParams(
        input: AxiomCheckInput,
        qualName: String,
        ctx: inout FunctionContext
    ) -> [(name: String, type: AlType)] {
        var resolvedParams: [(name: String, type: AlType)] = []
        for param in input.axiom.params {
            if param.mode != .borrow {
                ctx.error("protocol axiom parameter '\(param.name)' cannot be 'mut'/'inout' or 'move'/'consuming'")
            }
            let substTy = substituteAxiomType(param.type, selfName: input.typeName, aliases: input.aliases)
            let resolved = resolveType(
                substTy,
                linearTypes: ctx.linearTypes,
                enumNames: Set(ctx.enumLayouts.keys),
                fn: qualName,
                into: &ctx.diagnostics
            )
            ctx.env[param.name] = resolved
            ctx.immutableBindings.insert(param.name)
            resolvedParams.append((param.name, resolved))
        }
        return resolvedParams
    }

    /// Lowers overloaded binary operators (`==`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, ...) inside
    /// protocol axiom clauses into their conforming type's `op_*` methods so axioms written with natural
    /// operator syntax (`a == a`, `!(a < a)`) verify via SMT just like explicit method calls!
    private static func lowerAxiomOperators(_ expr: Expr, ctx: FunctionContext) -> Expr {
        var sugarCtx = SugarRewriteContext(
            fnSigs: ctx.fnSigs,
            structLayouts: ctx.structLayouts,
            enumLayouts: ctx.enumLayouts,
            linearTypes: ctx.linearTypes,
            enumNames: Set(ctx.enumLayouts.keys),
            staticMethods: [],
            variadicParams: [:]
        )
        return rewriteExprSugar(expr, env: ctx.env, ctx: &sugarCtx)
    }
}
