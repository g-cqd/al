internal import AlParse

extension Checker {
    /// Runs refinement normalization, protocol/overload normalization, generic specialization,
    /// and tagged-optional desugaring, returning the fully normalized module + specialized decls.
    static func normalizeAndSpecializeModule(
        _ rawModule: ModuleFile,
        diagnostics: inout [CheckDiagnostic]
    ) -> (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]) {
        diagnostics += DeclarationSafety.checkTypeAliasTargets(rawModule)
        validateTupleSignatures(rawModule, diagnostics: &diagnostics)
        let refNormalized = normalizeTypeAliasesAndRefinements(
            normalizeOpaqueParameters(rawModule),
            diagnostics: &diagnostics
        )
        var rawProtocols: [String: ProtocolDecl] = [:]
        for case .protocolDecl(let p) in refNormalized.declarations { rawProtocols[p.name] = p }
        let protocolExtMethods = collectProtocolExtensionMethods(
            in: refNormalized.declarations,
            protocols: rawProtocols
        )
        let protoNormalized = normalizeProtocolsAndGenericMethods(refNormalized, diagnostics: &diagnostics)
        var overloaded = inferGenericCallArguments(normalizeOverloadsAndDefaults(protoNormalized))
        var boundNotes: [CheckDiagnostic] = []
        var specializedStructs = collectSpecializedStructs(
            from: overloaded,
            onInstantiation: { boundNotes += sendableBoundNotes(of: $0.name, $0.genericParams, arguments: $1) },
            onEnumInstantiation: { boundNotes += sendableBoundNotes(of: $0.name, $0.genericParams, arguments: $1) }
        )
        var preMeta = ModuleMetadata()
        var typeAliasesByType = collectPreSpecializationMetadata(in: overloaded, into: &preMeta)
        applyConditionalExtensions(
            module: overloaded,
            specializedStructs: &specializedStructs,
            typeConformances: &preMeta.typeConformances,
            protocols: preMeta.protocols,
            protocolExtMethods: protocolExtMethods
        )
        for spec in specializedStructs where !spec.typeAliases.isEmpty {
            typeAliasesByType[spec.name] = spec.typeAliases
        }
        var specializedFunctions = collectSpecializedFunctions(
            from: &overloaded,
            typeConformances: preMeta.typeConformances,
            protocols: preMeta.protocols,
            typeAliasesByType: typeAliasesByType,
            diagnostics: &diagnostics
        )
        let known = Set(specializedStructs.map(\.name))
        var discovered = collectSpecializedStructs(
            from: overloaded,
            extraFunctions: specializedFunctions,
            onInstantiation: { boundNotes += sendableBoundNotes(of: $0.name, $0.genericParams, arguments: $1) },
            onEnumInstantiation: { boundNotes += sendableBoundNotes(of: $0.name, $0.genericParams, arguments: $1) }
        )
        .filter { !known.contains($0.name) }
        diagnostics += boundNotes
        if !discovered.isEmpty {
            applyConditionalExtensions(
                module: overloaded,
                specializedStructs: &discovered,
                typeConformances: &preMeta.typeConformances,
                protocols: preMeta.protocols,
                protocolExtMethods: protocolExtMethods
            )
            specializedStructs += discovered
        }
        finalizeSpecializationChecks(
            overloaded: overloaded,
            specializedStructs: specializedStructs,
            preMeta: preMeta,
            diagnostics: &diagnostics
        )
        let tupleNormalized = normalizeTuples(
            overloaded,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            diagnostics: &diagnostics
        )
        let module = normalizeOptionals(
            tupleNormalized,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            diagnostics: &diagnostics
        )
        return (module, specializedStructs, specializedFunctions)
    }

    private static func collectPreSpecializationMetadata(
        in module: ModuleFile,
        into preMeta: inout ModuleMetadata
    ) -> [String: [String: TypeExpr]] {
        var typeAliasesByType: [String: [String: TypeExpr]] = [:]
        for decl in module.declarations {
            if case .enumDecl(let e) = decl { preMeta.enumNames.insert(e.name) }
            if case .structDecl(let s) = decl, !s.typeAliases.isEmpty { typeAliasesByType[s.name] = s.typeAliases }
        }
        for decl in module.declarations { collectDeclarationMetadata(decl, into: &preMeta) }
        registerBuiltInConformances(into: &preMeta.typeConformances)
        return typeAliasesByType
    }

    private static func finalizeSpecializationChecks(
        overloaded: ModuleFile,
        specializedStructs: [StructDecl],
        preMeta: ModuleMetadata,
        diagnostics: inout [CheckDiagnostic]
    ) {
        if specializedStructs.count >= maxStructSpecializations {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "generic instantiation limit exceeded: more than \(maxStructSpecializations) struct specializations; is a generic struct polymorphically recursive?",
                    code: "generic-instantiation-limit"
                )
            )
        }
        validateLinearContainerSpecializations(
            in: overloaded,
            specializedStructs: specializedStructs,
            typeConformances: preMeta.typeConformances,
            protocols: preMeta.protocols,
            diagnostics: &diagnostics
        )
    }

    static func isLinearInnerType(_ ty: TypeExpr, linearTypes: Set<String>) -> Bool {
        switch ty {
            case .linear: return true
            case .named(let n, let args):
                if linearTypes.contains(n) { return true }
                if !args.isEmpty, let spec = specializedStructName(n, args: args), linearTypes.contains(spec) {
                    return true
                }
                return false
            case .secret(let i), .untrusted(let i), .optional(let i):
                return isLinearInnerType(i, linearTypes: linearTypes)
            default:
                return false
        }
    }
}
