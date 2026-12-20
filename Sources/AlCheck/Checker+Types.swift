internal import AlParse

/// Protocol conformance verification and `TypeExpr` -> `AlType` resolution.
extension Checker {
    static func checkMemberAccess(base: Expr, name: String, ctx: inout FunctionContext) -> AlType {
        if case .ident("reflect") = base, name == "declassify", ctx.fnName != testFunctionName {
            ctx.error("'reflect.declassify' is only allowed inside 'spec' or 'proof' blocks, never in runtime code")
        }
        if let staticTy = checkStaticTypeMember(base: base, name: name, ctx: &ctx) { return staticTy }
        let baseTy = checkExpr(base, ctx: &ctx)
        if let builtinTy = checkBuiltinMember(base: base, baseTy: baseTy, name: name, ctx: &ctx) { return builtinTy }
        if let typeName = receiverTypeName(baseTy),
            structTypeName(baseTy) == nil,
            let getterSig = ctx.fnSigs["\(typeName).__get_\(name)"]
        {
            rejectUnownedLinear(baseTy, base, use: "reading '.\(name)' of", ctx: &ctx)
            rejectLendingPartialSelf(base, to: "used to read '.\(name)'", ctx: &ctx)
            let getterName = "\(typeName).__get_\(name)"
            ctx.resolvedCallees.insert(getterName)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(getterName) }
            return getterSig.returnType
        }
        if let typeName = structTypeName(baseTy) {
            checkFieldAccessible(typeName: typeName, field: name, access: "read", ctx: &ctx)
            // A stored field or a computed property: either way the value is only read. (A method named as the
            // callee of a call is judged by the call.)
            if ctx.structLayouts[typeName]?.field(name) != nil {
                rejectUnownedLinear(baseTy, base, use: "reading '.\(name)' of", ctx: &ctx)
                rejectUseOfMovedField(base, name, ctx: &ctx)
            } else if ctx.fnSigs["\(typeName).__get_\(name)"] != nil {
                rejectUnownedLinear(baseTy, base, use: "reading '.\(name)' of", ctx: &ctx)
                rejectLendingPartialSelf(base, to: "used to read '.\(name)'", ctx: &ctx)
            }
            return checkStructMemberAccess(typeName: typeName, name: name, receiver: base, ctx: &ctx)
        }
        return .i32
    }

    private static func checkStaticTypeMember(base: Expr, name: String, ctx: inout FunctionContext) -> AlType? {
        guard case .ident(let owner) = base, ctx.env[owner] == nil else { return nil }
        if ctx.enumLayouts[owner]?.case(name) != nil { return .enumType(owner) }
        if let constSig = ctx.fnSigs["\(owner).__const_\(name)"] {
            reportForeignPrivateConstant("\(owner).\(constantPrefix)\(name)", shown: "\(owner).\(name)", ctx: &ctx)
            return constSig.returnType
        }
        if let staticGetter = ctx.fnSigs["\(owner).__get_\(name)"], staticGetter.params.isEmpty {
            let getterName = "\(owner).__get_\(name)"
            ctx.resolvedCallees.insert(getterName)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(getterName) }
            return staticGetter.returnType
        }
        if ctx.fnSigs["\(owner).\(name)"] != nil {
            let qualified = "\(owner).\(name)"
            ctx.resolvedCallees.insert(qualified)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(qualified) }
        }
        return nil
    }

    private static func checkBuiltinMember(
        base: Expr,
        baseTy: AlType,
        name: String,
        ctx: inout FunctionContext
    ) -> AlType? {
        if name == "count", case .span = baseTy { return .usize }
        if name == "ptr", case .span = baseTy { return .structType("Str") }
        if name == "len", case .span = baseTy {
            ctx.error("Span has no member 'len'; use '.count' instead")
            return .usize
        }
        if name == "count", isUnsizedStr(base, baseTy, ctx: ctx) {
            ctx.error(unsupportedStrAccess)
            return .usize
        }
        if name == "utf8" {
            if baseTy.isLinear, case .ident = base {
                // OK: borrowing an owned local/param binding (tracked via `borrowOwners`).
            } else if baseTy.isLinear {
                ctx.error(
                    "cannot take '.utf8' view of temporary linear '\(baseTy)' (heap storage would leak); bind it to a local variable first"
                )
            }
            return .span(.u8)
        }
        return nil
    }

    static func collectModuleMetadata(
        module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: [FunctionDecl],
        into meta: inout ModuleMetadata
    ) {
        for decl in module.declarations { if case .enumDecl(let e) = decl { meta.enumNames.insert(e.name) } }
        for decl in module.declarations { collectDeclarationMetadata(decl, into: &meta) }
        registerBuiltInConformances(into: &meta.typeConformances)
        applyConditionalExtensions(
            module: module,
            specializedStructs: &specializedStructs,
            typeConformances: &meta.typeConformances
        )
        for specStruct in specializedStructs { collectDeclarationMetadata(.structDecl(specStruct), into: &meta) }
        for specFn in specializedFunctions { meta.registerFn(specFn, qualifiedName: specFn.name) }
    }

    static func verifyProtocolConformances(
        meta: ModuleMetadata,
        typeAliases: [String: [String: TypeExpr]] = [:],
        into diagnostics: inout [CheckDiagnostic]
    ) {
        verifyProtocolConformances(
            typeConformances: meta.typeConformances,
            protocols: meta.protocols,
            fnSigs: meta.fnSigs,
            structLayouts: meta.structLayouts,
            typeAliases: typeAliases,
            linearTypes: meta.linearTypes,
            enumNames: meta.enumNames,
            sendableParameters: meta.concurrency.sendableParameters,
            into: &diagnostics
        )
    }

    static func verifyProtocolConformances(
        typeConformances: [String: [TypeExpr]],
        protocols: [String: ProtocolDecl],
        fnSigs: [String: FunctionSignature],
        structLayouts: [String: StructLayout] = [:],
        typeAliases: [String: [String: TypeExpr]] = [:],
        linearTypes: Set<String> = [],
        enumNames: Set<String> = [],
        sendableParameters: [String: Set<Int>] = [:],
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
                    let implSig = resolveProtocolImplSig(
                        typeName: typeName,
                        req: req,
                        fnSigs: fnSigs,
                        structLayouts: structLayouts,
                        linearTypes: linearTypes
                    )
                    guard let implSig else {
                        let kind =
                            req.name.hasPrefix("__get_") || req.name.hasPrefix("__set_") ? "property" : "method"
                        let shown = req.name
                            .replacing("__get_", with: "")
                            .replacing("__set_", with: "")
                        diagnostics.append(
                            CheckDiagnostic(
                                message:
                                    "type '\(typeName)' does not conform to protocol '\(sourceProto)': missing \(kind) '\(shown)'",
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
                            enumNames: enumNames,
                            implementationSendable: sendableParameters["\(typeName).\(req.name)"] ?? []
                        ),
                        into: &diagnostics
                    )
                }
            }
        }
    }

    private static func resolveProtocolImplSig(
        typeName: String,
        req: FunctionDecl,
        fnSigs: [String: FunctionSignature],
        structLayouts: [String: StructLayout],
        linearTypes: Set<String>
    ) -> FunctionSignature? {
        if let direct = fnSigs["\(typeName).\(req.name)"] { return direct }
        let selfTy: AlType = linearTypes.contains(typeName) ? .linear(typeName) : .structType(typeName)
        if req.name.hasPrefix("__get_") {
            let propName = String(req.name.dropFirst("__get_".count))
            if req.params.isEmpty {
                if let constSig = fnSigs["\(typeName).\(constantPrefix)\(propName)"] { return constSig }
            } else if let field = structLayouts[typeName]?.field(propName) {
                return FunctionSignature(params: [selfTy], returnType: field.type)
            }
        } else if req.name.hasPrefix("__set_") {
            let propName = String(req.name.dropFirst("__set_".count))
            if let field = structLayouts[typeName]?.field(propName), field.isMutable {
                return FunctionSignature(params: [selfTy, field.type], returnType: .void)
            }
        }
        let prefix = "\(typeName).\(req.name)__ov"
        let nonSelf = req.params.filter { $0.name != "self" }
        let labelSuffix = nonSelf.map { $0.externalLabel ?? "_" }.joined(separator: "_")
        if let exact = fnSigs["\(prefix)\(nonSelf.count)_\(labelSuffix)"] { return exact }
        return fnSigs.first { $0.key.hasPrefix(prefix) && $0.value.params.count == req.params.count }?.value
    }

    private struct ProtoReqSigCheck {
        let typeName: String
        let sourceProto: String
        let req: FunctionDecl
        let implSig: FunctionSignature
        let aliases: [String: TypeExpr]
        let linearTypes: Set<String>
        let enumNames: Set<String>
        let implementationSendable: Set<Int>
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
            case .tuple(let es):
                return .tuple(
                    es.map {
                        TupleTypeElement(label: $0.label, type: normalizeReqOptionals($0.type, enumNames: enumNames))
                    }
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
        let shown = humanMemberName(info.req.name)
        let kind = info.req.name.hasPrefix("__get_") || info.req.name.hasPrefix("__set_") ? "property" : "method"
        let prefix = "type '\(info.typeName)' does not conform to protocol '\(info.sourceProto)'"
        let reqIsStatic = info.req.isStatic || info.req.params.first?.name != "self"
        let implHasSelf =
            info.implSig.params.first.map {
                $0.unwrappedSecret == .structType(info.typeName) || $0.unwrappedSecret == .linear(info.typeName)
                    || $0.unwrappedSecret == .enumType(info.typeName)
            } ?? false
        if reqIsStatic && implHasSelf && info.implSig.params.count == info.req.params.count + 1 {
            diagnostics.append(
                CheckDiagnostic(
                    message: "\(prefix): \(kind) '\(shown)' must be declared 'static'",
                    functionName: info.typeName
                )
            )
            return
        }
        let selfTy: AlType =
            info.linearTypes.contains(info.typeName) ? .linear(info.typeName) : .structType(info.typeName)
        let expectedParams = info.req.params.map {
            $0.name == "self" ? selfTy : resolveReqType($0.type, info: info, into: &scratch)
        }
        let expectedRet: AlType = info.req.returnType.map { resolveReqType($0, info: info, into: &scratch) } ?? .void
        guard info.implSig.params.count == expectedParams.count else {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "\(prefix): \(kind) '\(shown)' expects \(expectedParams.count) parameter(s), found \(info.implSig.params.count)",
                    functionName: info.typeName
                )
            )
            return
        }
        if let reqMode = info.req.params.first.flatMap({ $0.name == "self" ? $0.mode : nil }),
            let implMode = info.implSig.paramModes.first,
            !receiverModeSatisfies(required: reqMode, implemented: implMode)
        {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "\(prefix): \(kind) '\(shown)' is \(receiverModeName(implMode)) but the requirement is \(receiverModeName(reqMode))",
                    functionName: info.typeName
                )
            )
        }
        for (idx, (exp, got)) in zip(expectedParams, info.implSig.params).enumerated() where exp != got {
            if idx == 0 && info.req.params[0].name == "self" { continue }
            diagnostics.append(
                CheckDiagnostic(
                    message: "\(prefix): parameter \(idx) of '\(shown)' has wrong type",
                    functionName: info.typeName
                )
            )
        }
        let required = Set(info.req.params.indices.filter { info.req.params[$0].isSendable })
        for position in info.implementationSendable.subtracting(required).sorted() {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "\(prefix): parameter \(position) of '\(shown)' is 'sendable' but the requirement's is not",
                    functionName: info.typeName
                )
            )
        }
        if expectedRet != info.implSig.returnType {
            diagnostics.append(
                CheckDiagnostic(
                    message: "\(prefix): \(kind) '\(shown)' has wrong return type",
                    functionName: info.typeName
                )
            )
        }
    }

    /// A `mutating` requirement accepts a non-mutating impl (Swift's rule); a non-mutating requirement needs one; a
    /// `consuming` requirement needs a `consuming` impl, so a linear receiver is never left unconsumed.
    private static func receiverModeSatisfies(required: ParamMode, implemented: ParamMode) -> Bool {
        switch implemented {
            case .borrow: return required == .borrow || required == .mut
            case .mut: return required == .mut
            case .move: return required == .move
            default: return implemented == required
        }
    }

    private static func receiverModeName(_ mode: ParamMode) -> String {
        switch mode {
            case .mut: "'mutating'"
            case .move: "'consuming'"
            default: "non-mutating"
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
            case .tuple(let es):
                return .structType(canonicalTupleStructName(es))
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
