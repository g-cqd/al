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
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    addConformances(ext.targetTypeName, ext.conformances, isLocal: isLocal)
                default: break
            }
        }
        for s in specialized {
            typeAliases[s.name] = s.typeAliases
            addConformances(s.name, s.conformances, isLocal: true)
        }

        let impureCallees = collectImpureAxiomCallees(module: module, specialized: specialized)
        var out: [CheckedProtocolAxiom] = []
        var seen: Set<String> = []
        for entry in conformances where tables.structLayouts[entry.typeName] != nil {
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
                        impureCallees: impureCallees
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
        let impureCallees: Set<String>
    }

    private struct AxiomPurityContext {
        let qualName: String
        let typeName: String
        let env: [String: AlType]
        let impureCallees: Set<String>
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

    private static func collectImpureAxiomCallees(module: ModuleFile, specialized: [StructDecl]) -> Set<String> {
        var impure: Set<String> = []
        func isImpure(_ fn: FunctionDecl) -> Bool {
            fn.nativeABI != nil || fn.isAsync || fn.thrownType != nil || fn.spec?.effects.contains(.unsafe) == true
        }
        func scan(_ owner: String, _ methods: [FunctionDecl]) {
            for m in methods where isImpure(m) { impure.insert("\(owner).\(m.name)") }
        }
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where isImpure(fn): impure.insert(fn.name)
                case .structDecl(let s): scan(s.name, s.methods)
                case .actorDecl(let a): scan(a.name, a.methods)
                case .enumDecl(let e): scan(e.name, e.methods)
                case .extendDecl(let ext): scan(ext.targetTypeName, ext.methods)
                default: break
            }
        }
        for s in specialized { scan(s.name, s.methods) }
        return impure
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
        let purity = AxiomPurityContext(
            qualName: qualName,
            typeName: input.typeName,
            env: ctx.env,
            impureCallees: input.impureCallees
        )

        let substPre = input.axiom.precondition.map { substituteSelfInExpr($0, selfName: input.typeName) }
        if let pre = substPre {
            checkAxiomPurity(pre, purity: purity, into: &ctx.diagnostics)
            let preTy = checkExpr(pre, ctx: &ctx).unwrappedSecret
            if preTy != .bool {
                ctx.error("protocol axiom 'where' guard on '\(qualName)' must have type 'bool', got '\(preTy)'")
            }
        }
        var substPreds: [Expr] = []
        for pred in input.axiom.predicates {
            let sp = substituteSelfInExpr(pred, selfName: input.typeName)
            checkAxiomPurity(sp, purity: purity, into: &ctx.diagnostics)
            let ty = checkExpr(sp, ctx: &ctx).unwrappedSecret
            if ty != .bool {
                ctx.error("protocol axiom predicate on '\(qualName)' must have type 'bool', got '\(ty)'")
            }
            substPreds.append(sp)
        }
        diagnostics.append(contentsOf: ctx.diagnostics)
        guard ctx.diagnostics.isEmpty else { return nil }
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

    private static func checkAxiomPurity(
        _ expr: Expr,
        purity: AxiomPurityContext,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        func fail(_ what: String) {
            diagnostics.append(
                CheckDiagnostic(
                    message: "protocol axiom '\(purity.qualName)' must be pure and wait-free (cannot contain \(what))",
                    functionName: purity.qualName
                )
            )
        }
        switch expr {
            case .awaitExpr: fail("'await'")
            case .tryExpr, .tryPropagate, .doCatch: fail("'try'")
            case .mutExpr: fail("'mut'")
            case .moveExpr: fail("'move'")
            case .closure: fail("closures")
            case .block(let b):
                if b.isUnsafe { fail("'unsafe'") }
                if !b.statements.isEmpty { fail("statements") }
                if let t = b.trailingExpr { checkAxiomPurity(t, purity: purity, into: &diagnostics) }
            case .binary(_, let l, let r):
                checkAxiomPurity(l, purity: purity, into: &diagnostics)
                checkAxiomPurity(r, purity: purity, into: &diagnostics)
            case .unary(_, let inner), .cast(let inner, _), .member(let inner, _):
                checkAxiomPurity(inner, purity: purity, into: &diagnostics)
            case .ifExpr(let c, let t, let e):
                checkAxiomPurity(c, purity: purity, into: &diagnostics)
                checkAxiomPurity(.block(t), purity: purity, into: &diagnostics)
                if let e { checkAxiomPurity(.block(e), purity: purity, into: &diagnostics) }
            case .call(let callee, _, let args):
                if let calleeKey = resolveAxiomCalleeKey(callee: callee, typeName: purity.typeName, env: purity.env),
                    purity.impureCallees.contains(calleeKey)
                {
                    fail("call to async/throwing/unsafe function '\(calleeKey)'")
                }
                checkAxiomPurity(callee, purity: purity, into: &diagnostics)
                for a in args { checkAxiomPurity(a.value, purity: purity, into: &diagnostics) }
            default:
                break
        }
    }

    private static func resolveAxiomCalleeKey(callee: Expr, typeName: String, env: [String: AlType]) -> String? {
        switch callee {
            case .ident(let n): return n
            case .member(.ident(let base), let method):
                if let bTy = env[base], let tn = structTypeName(bTy) { return "\(tn).\(method)" }
                return "\(base).\(method)"
            default: return "\(typeName).<expr>"
        }
    }
}
