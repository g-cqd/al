internal import AlParse

/// Opaque return type monomorphization (`-> some ProtocolName`, e.g. `fun body(self) -> some View`):
/// statically resolves the concrete returned struct type from the function body and verifies protocol
/// conformance with zero heap boxing or dynamic dispatch.
extension Checker {
    static func inferStructTypeName(of expr: Expr, scope: OptionalBodyScope) -> String? {
        switch expr {
            case .ident(let n): return scope.varTypeName[n]
            case .call(.ident(let c), let ga, _): return ga.isEmpty ? c : (specializedStructName(c, args: ga) ?? c)
            case .call(.genericType(let tn, let ga), _, _), .call(.member(.genericType(let tn, let ga), _), _, _):
                return specializedStructName(tn, args: ga) ?? tn
            case .call(.member(.ident(let tn), _), _, _): return tn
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
                            isObservable: s.isObservable,
                            isLocal: s.isLocal,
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
                            }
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
            body: fn.body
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
