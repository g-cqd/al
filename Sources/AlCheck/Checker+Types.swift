internal import AlParse

/// Protocol conformance verification and `TypeExpr` -> `AlType` resolution.
extension Checker {
    static func verifyProtocolConformances(
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl],
        fnSigs: [String: FunctionSignature],
        typeAliases: [String: [String: TypeExpr]] = [:],
        linearTypes: Set<String> = [],
        enumNames: Set<String> = [],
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

        let builtInCompilerTypes: Set<String> = [
            "Span", "HeapBuf", "Str", "bool",
            "u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128", "usize", "f32", "f64"
        ]
        for (typeName, protos) in typeConformances.sorted(by: { $0.key < $1.key }) {
            if builtInCompilerTypes.contains(typeName) { continue }
            for protoExpr in protos {
                guard case .named(let protoName, _) = protoExpr else { continue }
                var visited: Set<String> = []
                for (sourceProto, req) in allRequirements(of: protoName, visited: &visited) {
                    let implSig: FunctionSignature? =
                        fnSigs["\(typeName).\(req.name)"]
                        ?? {
                            let prefix = "\(typeName).\(req.name)__ov"
                            let labelSuffix = req.params
                                .filter { $0.name != "self" }
                                .map { $0.externalLabel ?? "_" }
                                .joined(separator: "_")
                            let exactMangled =
                                "\(prefix)\(req.params.filter { $0.name != "self" }.count)_\(labelSuffix)"
                            if let exact = fnSigs[exactMangled] { return exact }
                            return fnSigs.first {
                                $0.key.hasPrefix(prefix) && $0.value.params.count == req.params.count
                            }?
                            .value
                        }()
                    guard let implSig else {
                        diagnostics.append(
                            CheckDiagnostic(
                                message:
                                    "type '\(typeName)' does not conform to protocol '\(sourceProto)': missing method '\(req.name)'",
                                functionName: typeName
                            )
                        )
                        continue
                    }
                    checkRequirementSignature(
                        ProtoReqSigCheck(
                            typeName: typeName,
                            sourceProto: sourceProto,
                            req: req,
                            implSig: implSig,
                            aliases: typeAliases[typeName] ?? [:],
                            linearTypes: linearTypes,
                            enumNames: enumNames
                        ),
                        into: &diagnostics
                    )
                }
            }
        }
    }

    private struct ProtoReqSigCheck {
        let typeName: String
        let sourceProto: String
        let req: FunctionDecl
        let implSig: FunctionSignature
        let aliases: [String: TypeExpr]
        let linearTypes: Set<String>
        let enumNames: Set<String>
    }

    private static func normalizeReqOptionals(_ ty: TypeExpr, enumNames: Set<String>) -> TypeExpr {
        switch ty {
            case .optional(let rawInner):
                let inner = normalizeReqOptionals(rawInner, enumNames: enumNames)
                let optName = "__AlOpt_\(mangleOptionalType(inner))"
                return enumNames.contains(optName) ? .named(name: optName, args: []) : .optional(inner)
            case .named(let n, let args):
                return .named(name: n, args: args.map { normalizeReqOptionals($0, enumNames: enumNames) })
            case .secret(let i):
                return .secret(normalizeReqOptionals(i, enumNames: enumNames))
            case .untrusted(let i):
                return .untrusted(normalizeReqOptionals(i, enumNames: enumNames))
            case .linear(let i):
                return .linear(normalizeReqOptionals(i, enumNames: enumNames))
            case .fnType(let iso, let a, let th, let ps, let r):
                return .fnType(
                    isolation: iso,
                    isAsync: a,
                    isThrows: th,
                    params: ps.map { normalizeReqOptionals($0, enumNames: enumNames) },
                    result: normalizeReqOptionals(r, enumNames: enumNames)
                )
            case .comptimeFun, .intConstant:
                return ty
        }
    }

    private static func resolveReqType(_ expr: TypeExpr, info: ProtoReqSigCheck, into scratch: inout [CheckDiagnostic])
        -> AlType
    {
        var map = info.aliases
        map["Self"] = .named(name: info.typeName, args: [])
        let substituted = substTypeExpr(expr, map: map)
        let normalized = normalizeReqOptionals(substituted, enumNames: info.enumNames)
        let resolved = resolveType(
            normalized,
            linearTypes: info.linearTypes,
            enumNames: info.enumNames,
            fn: info.sourceProto,
            into: &scratch
        )
        if resolved == .structType("Self") {
            return info.linearTypes.contains(info.typeName) ? .linear(info.typeName) : .structType(info.typeName)
        }
        return resolved
    }

    private static func checkRequirementSignature(
        _ info: ProtoReqSigCheck,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        var scratch: [CheckDiagnostic] = []
        let selfTy: AlType =
            info.linearTypes.contains(info.typeName) ? .linear(info.typeName) : .structType(info.typeName)
        let expectedParams = info.req.params.map { param -> AlType in
            if param.name == "self" { return selfTy }
            return resolveReqType(param.type, info: info, into: &scratch)
        }
        let expectedRet: AlType =
            info.req.returnType.map { resolveReqType($0, info: info, into: &scratch) } ?? .void

        guard info.implSig.params.count == expectedParams.count else {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "type '\(info.typeName)' does not conform to protocol '\(info.sourceProto)': method '\(info.req.name)' expects \(expectedParams.count) parameter(s), found \(info.implSig.params.count)",
                    functionName: info.typeName
                )
            )
            return
        }
        for (idx, (exp, got)) in zip(expectedParams, info.implSig.params).enumerated() where exp != got {
            if idx == 0 && info.req.params[0].name == "self" { continue }
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "type '\(info.typeName)' does not conform to protocol '\(info.sourceProto)': parameter \(idx) of '\(info.req.name)' has wrong type",
                    functionName: info.typeName
                )
            )
        }
        if expectedRet != info.implSig.returnType {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "type '\(info.typeName)' does not conform to protocol '\(info.sourceProto)': method '\(info.req.name)' has wrong return type",
                    functionName: info.typeName
                )
            )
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
            case .untrusted(let inner):
                return .untrusted(
                    resolveType(inner, linearTypes: linearTypes, enumNames: enumNames, fn: fn, into: &diagnostics)
                )
            case .linear(let inner):
                if case .named(let name, _) = inner { return .linear(name) }
                return .linear("Linear")
            case .optional(let inner):
                return .enumType("__AlOpt_\(mangleOptionalType(inner))")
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
                if isLinearType(resolved, linearTypes: linearTypes) {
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
            case "u128": return .u128
            case "i128": return .i128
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
                if isLinearType(elem, linearTypes: linearTypes) {
                    let message =
                        "a span cannot hold the linear type '\(structTypeName(elem) ?? "\(elem)")': an element could be overwritten, left behind or consumed twice"
                    if !diagnostics.contains(where: { $0.message == message && $0.functionName == fn }) {
                        diagnostics.append(CheckDiagnostic(message: message, functionName: fn))
                    }
                }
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
