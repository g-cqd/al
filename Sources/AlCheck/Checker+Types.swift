internal import AlParse

/// Protocol conformance verification and `TypeExpr` -> `AlType` resolution.
extension Checker {
    static func verifyProtocolConformances(
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl],
        fnSigs: [String: FunctionSignature],
        into diagnostics: inout [CheckDiagnostic]
    ) {
        func allRequirements(of protoName: String, visited: inout Set<String>) -> [(String, FunctionDecl)] {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
            var out = proto.requirements.map { (protoName, $0) }
            for parent in proto.inheritedProtocols {
                if case .named(let parentName, _) = parent {
                    out.append(contentsOf: allRequirements(of: parentName, visited: &visited))
                }
            }
            return out
        }

        for (typeName, protos) in typeConformances.sorted(by: { $0.key < $1.key }) {
            for protoExpr in protos {
                guard case .named(let protoName, _) = protoExpr else { continue }
                var visited: Set<String> = []
                for (sourceProto, req) in allRequirements(of: protoName, visited: &visited)
                where fnSigs["\(typeName).\(req.name)"] == nil {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "type '\(typeName)' does not conform to protocol '\(sourceProto)': missing method '\(req.name)'",
                            functionName: typeName
                        )
                    )
                }
            }
        }
    }

    static func resolveType(
        _ expr: TypeExpr,
        linearTypes: Set<String>,
        enumNames: Set<String> = [],
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        switch expr {
            case .secret(let inner):
                return .secret(
                    resolveType(inner, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                )
            case .linear(let inner):
                if case .named(let name, _) = inner { return .linear(name) }
                return .linear("Linear")
            case .optional(let inner):
                return resolveType(inner, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
            case .fnType(_, _, _, let params, let result):
                let pTys = params.map {
                    resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                }
                let rTy = resolveType(
                    result,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: fn,
                    into: &diagnostics
                )
                return .fnType(params: pTys, returnType: rTy)
            case .comptimeFun:
                return .void
            case .intConstant:
                return .usize
            case .named(let name, let args):
                return resolveNamedType(
                    name,
                    args: args,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: fn,
                    into: &diagnostics
                )
        }
    }

    private static func resolveNamedType(
        _ name: String,
        args: [TypeExpr],
        linearTypes: Set<String>,
        enumNames: Set<String>,
        fn: String,
        into diagnostics: inout [CheckDiagnostic]
    ) -> AlType {
        if name == "Shared" || name == "Arena" {
            for arg in args {
                let resolved = resolveType(
                    arg,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: fn,
                    into: &diagnostics
                )
                if resolved.isLinear {
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "cannot store linear type inside '\(name)' (requires 'Free' kind)",
                            functionName: fn
                        )
                    )
                }
            }
        }
        switch name {
            case "bool": return .bool
            case "void", "Void": return .void
            case "u8": return .u8
            case "u16": return .u16
            case "u32": return .u32
            case "u64": return .u64
            case "usize": return .usize
            case "i32": return .i32
            case "i64": return .i64
            case "f32": return .f32
            case "f64": return .f64
            case "Span":
                let elem =
                    args.first.map {
                        resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                    } ?? .u8
                return .span(elem)
            case "Simd2":
                let elem =
                    args.first.map {
                        resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                    } ?? .u64
                return .simd(lanes: 2, elem: elem)
            case "Simd4":
                let elem =
                    args.first.map {
                        resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                    } ?? .u32
                return .simd(lanes: 4, elem: elem)
            case "Simd16":
                let elem =
                    args.first.map {
                        resolveType($0, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                    } ?? .u8
                return .simd(lanes: 16, elem: elem)
            default:
                if enumNames.contains(name) { return .enumType(name) }
                if let spec = specializedStructName(name, args: args) {
                    return linearTypes.contains(name) ? .linear(spec) : .structType(spec)
                }
                return linearTypes.contains(name) ? .linear(name) : .structType(name)
        }
    }
}
