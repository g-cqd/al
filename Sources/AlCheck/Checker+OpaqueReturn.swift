internal import AlParse

/// Opaque return type monomorphization (`-> some ProtocolName`, e.g. `fun body(self) -> some View`):
/// statically resolves the concrete returned struct type from the function body and verifies protocol
/// conformance with zero heap boxing or dynamic dispatch.
extension Checker {
    static func synthesizeRefinementGuardHelpers(
        resolvedBase: [String: TypeExpr],
        resolvedPreds: [String: [Expr]],
        substVar: (Expr, Expr) -> Expr
    ) -> [Decl] {
        var helperDecls: [Decl] = []
        for aliasName in resolvedPreds.keys.sorted() {
            guard let baseTy = resolvedBase[aliasName], let pList = resolvedPreds[aliasName] else { continue }
            let hasDiv = pList.contains(where: exprContainsDivOrMod)
            let effects: [EffectName] = hasDiv ? [.noAlloc, .noRecursion] : [.constantTime, .noAlloc, .noRecursion]
            let reqs = pList.map { substVar($0, .ident("value")) }
            let helper = FunctionDecl(
                visibility: .private,
                isNative: false,
                nativeABI: nil,
                isAsync: false,
                isThrows: false,
                thrownType: nil,
                isolation: .inherited,
                target: nil,
                name: "__al_refine_\(aliasName)",
                genericParams: [],
                params: [
                    ParamDecl(
                        externalLabel: "_",
                        name: "value",
                        mode: .borrow,
                        type: baseTy,
                        defaultValue: nil,
                        isGhost: false,
                        isVariadic: false
                    )
                ],
                returnType: baseTy,
                spec: SpecBlock(
                    effects: effects,
                    requires: reqs,
                    ensures: [.binary(.eq, .ident("result"), .ident("value"))],
                    invariants: [],
                    limits: [],
                    proves: []
                ),
                body: BlockExpr(statements: [], trailingExpr: .ident("value"))
            )
            helperDecls.append(.function(helper))
        }
        return helperDecls
    }

    private static func exprContainsDivOrMod(_ expr: Expr) -> Bool {
        switch expr {
            case .binary(.div, _, _), .binary(.mod, _, _): return true
            case .binary(_, let l, let r): return exprContainsDivOrMod(l) || exprContainsDivOrMod(r)
            case .unary(_, let i), .cast(let i, _): return exprContainsDivOrMod(i)
            default: return false
        }
    }

    private static func typeConformsToProtocol(
        _ typeName: String,
        protocolName: String,
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl]
    ) -> Bool {
        var queue: [String] = []
        for conf in typeConformances[typeName] ?? [] {
            if case .named(let n, _) = conf { queue.append(n) }
        }
        var visited: Set<String> = []
        while let cur = queue.popLast() {
            if cur == protocolName { return true }
            guard visited.insert(cur).inserted, let proto = protocols[cur] else { continue }
            for parent in proto.inheritedProtocols {
                if case .named(let pName, _) = parent { queue.append(pName) }
            }
        }
        return false
    }

    static func validateLinearContainerSpecializations(
        in module: ModuleFile,
        specializedStructs: [StructDecl],
        typeConformances: [String: [TypeExpr]] = [:],
        protocols: [String: ProtocolDecl] = [:],
        diagnostics: inout [CheckDiagnostic]
    ) {
        var linearTypes: Set<String> = []
        for d in module.declarations {
            switch d {
                case .structDecl(let s) where s.isLinear: linearTypes.insert(s.name)
                case .enumDecl(let e) where e.isLinear: linearTypes.insert(e.name)
                default: break
            }
        }
        for s in specializedStructs where s.isLinear { linearTypes.insert(s.name) }
        for spec in specializedStructs {
            for base in ["Array", "Dictionary"] where spec.name.hasPrefix("\(base)__") {
                let parts = spec.name.dropFirst(base.count + 2).split(separator: "__").map(String.init)
                for arg in parts where linearTypes.contains(arg) {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "cannot instantiate '\(base)' with linear type argument '\(arg)' (elements would leak on release or allow double-free via copy)",
                            functionName: module.name.joined(separator: ".")
                        )
                    )
                }
                if base == "Dictionary", let keyName = parts.first {
                    let isHashable = typeConformsToProtocol(
                        keyName,
                        protocolName: "Hashable",
                        typeConformances: typeConformances,
                        protocols: protocols
                    )
                    if !isHashable || keyName == "Str" {
                        diagnostics.append(
                            CheckDiagnostic(
                                message:
                                    "Dictionary key type '\(keyName)' must be a value type conforming to 'Hashable'",
                                functionName: module.name.joined(separator: ".")
                            )
                        )
                    }
                }
            }
        }
    }

    static func inferStructTypeName(of expr: Expr, scope: OptionalBodyScope) -> String? {
        switch expr {
            case .ident(let n): return scope.varTypeName[n]
            case .call(.ident(let c), let ga, _): return ga.isEmpty ? c : (specializedStructName(c, args: ga) ?? c)
            case .call(.genericType(let tn, let ga), _, _), .call(.member(.genericType(let tn, let ga), _), _, _):
                return specializedStructName(tn, args: ga) ?? tn
            case .call(.member(.ident(let tn), _), _, _): return tn
            case .member(.ident(let tn), _): return tn
            default: return nil
        }
    }

    static func resolveOpaqueReturnTypes(
        in decls: [Decl],
        conformances: [String: Set<String>],
        diagnostics: inout [CheckDiagnostic]
    ) -> [Decl] {
        var structs: Set<String> = []
        for d in decls {
            if case .structDecl(let s) = d { structs.insert(s.name) }
        }
        return decls.map { decl in
            switch decl {
                case .function(let fn):
                    return .function(
                        resolveOpaqueFnReturn(
                            fn,
                            structs: structs,
                            conformances: conformances,
                            diagnostics: &diagnostics
                        )
                    )
                case .structDecl(let s):
                    return .structDecl(
                        StructDecl(
                            visibility: s.visibility,
                            isLinear: s.isLinear,
                            isPacked: s.isPacked,
                            isLocal: s.isLocal,
                            isImportedSpecialization: s.isImportedSpecialization,
                            isolation: s.isolation,
                            name: s.name,
                            genericParams: s.genericParams,
                            conformances: s.conformances,
                            typeAliases: s.typeAliases,
                            fields: s.fields,
                            methods: s.methods.map {
                                resolveOpaqueFnReturn(
                                    $0,
                                    structs: structs,
                                    conformances: conformances,
                                    diagnostics: &diagnostics
                                )
                            },
                            invariants: s.invariants
                        )
                    )
                default:
                    return decl
            }
        }
    }

    private static func resolveOpaqueFnReturn(
        _ fn: FunctionDecl,
        structs: Set<String>,
        conformances: [String: Set<String>],
        diagnostics: inout [CheckDiagnostic]
    ) -> FunctionDecl {
        guard case .named(let retName, let args) = fn.returnType,
            retName.hasPrefix("__al_some_")
        else { return fn }
        let protoName = String(retName.dropFirst("__al_some_".count))
        let inferred = inferReturnedStructName(in: fn.body, structs: structs)
        let concreteTy: TypeExpr
        if let inferred {
            if !conformances[inferred, default: []].contains(protoName) {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "opaque return 'some \(protoName)' returns '\(inferred)' which does not conform to '\(protoName)'",
                        functionName: fn.name
                    )
                )
            }
            concreteTy = .named(name: inferred, args: args)
        } else {
            diagnostics.append(
                CheckDiagnostic(
                    message: "could not infer concrete type for opaque return 'some \(protoName)' in '\(fn.name)'",
                    functionName: fn.name
                )
            )
            concreteTy = .named(name: protoName, args: args)
        }
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType,
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: fn.params,
            returnType: concreteTy,
            spec: fn.spec,
            body: fn.body,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    private static func inferReturnedStructName(in block: BlockExpr, structs: Set<String>) -> String? {
        var locals: [String: String] = [:]
        for stmt in block.statements {
            switch stmt {
                case .letBind(let n, let ty, let val), .varBind(let n, let ty, let val):
                    if case .named(let tn, _) = ty, structs.contains(tn) {
                        locals[n] = tn
                    } else if let inf = inferExprStructName(val, locals: locals, structs: structs) {
                        locals[n] = inf
                    }
                case .returnStmt(let expr?):
                    if let hit = inferExprStructName(expr, locals: locals, structs: structs) { return hit }
                default: break
            }
        }
        return block.trailingExpr.flatMap { inferExprStructName($0, locals: locals, structs: structs) }
    }

    private static func inferExprStructName(_ expr: Expr, locals: [String: String], structs: Set<String>) -> String? {
        switch expr {
            case .ident(let n): return locals[n]
            case .call(.ident(let callee), _, _) where structs.contains(callee): return callee
            case .call(.member(.ident(let base), _), _, _) where structs.contains(base): return base
            case .block(let b): return inferReturnedStructName(in: b, structs: structs)
            case .ifExpr(_, let t, let e):
                return inferReturnedStructName(in: t, structs: structs)
                    ?? e.flatMap { inferReturnedStructName(in: $0, structs: structs) }
            default: return nil
        }
    }
}
