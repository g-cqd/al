public import AlParse

/// Static semantic, linearity (`Free`/`Linear`), secrecy (`secret` + `constant_time`),
/// safety-policy (`draft`/`safe`/`proven`/`sealed`), and loop-bound checker for `al`.
public enum Checker {
    struct FunctionContext {
        let policy: SafetyPolicy
        let isCT: Bool
        let isUnsafe: Bool
        var allowsDiv: Bool
        let isAsync: Bool
        let thrownType: AlType?
        let isolation: ActorIsolation
        let fnName: String
        let enclosingType: String?
        let linearTypes: Set<String>
        let actorTypes: Set<String>
        let consumingMethods: Set<String>
        let ctFunctions: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
        var inAwait: Bool = false
        var inTry: Bool = false
        var inGhostContext: Bool = false
        var catchDepth: Int = 0
        var catchLinearBaselines: [Set<String>] = []
        var catchDeferBaselines: [Int] = []
        var catchConsumedOuterLinear: [Set<String>] = []
        var catchUnconsumedOuterAtThrow: [Set<String>] = []
        var caughtErrorType: AlType?
        var env: [String: AlType] = [:]
        var immutableBindings: Set<String> = []
        var mutParamNames: Set<String> = []
        /// Monotonic generation per owner variable (`owner -> gen`); incremented on any mutation, move,
        /// `release`, or `mut` argument pass so older `.utf8`/slice/alias/local-struct borrows stay invalidated.
        var borrowOwnerGen: [String: Int] = [:]
        var borrowRefs: [String: [(owner: String, gen: Int)]] = [:]
        /// Span bindings provably derived from the function's single input `Span` parameter (lifetime-tied return).
        var spanDerivedFromInputParam: Set<String> = []
        /// Outer mutable non-thread-safe bindings forbidden from being captured inside `TaskGroup.run` / `async let`.
        var concurrentOuterMutable: Set<String> = []
        var ghostBindings: Set<String> = []
        /// Compile-time-known lengths of stack buffers, array literals, and constant slices for eager OOB rejection.
        var constSpanLengths: [String: Int64] = [:]
        var unconsumedLinear: Set<String> = []
        var consumedLinear: Set<String> = []
        var activeDeferBlocks: [(onError: Bool, body: BlockExpr)] = []
        var diagnostics: [CheckDiagnostic] = []
        /// Qualified keys of every function the checker resolved a call to in this body (call graph edges).
        var resolvedCallees: Set<String> = []

        mutating func error(_ message: String) {
            diagnostics.append(CheckDiagnostic(message: message, functionName: fnName))
        }
    }

    struct ModuleMetadata {
        var linearTypes: Set<String> = [
            "Arena", "Socket", "SecretKey", "HandshakeProof", "VerifiedStream",
            "Lock", "ReadLock", "WriteLock", "Permit"
        ]
        var actorTypes: Set<String> = []
        var consumingMethods: Set<String> = []
        var ctFunctions: Set<String> = []
        var fnSigs: [String: FunctionSignature] = [:]
        var fnIsolation: [String: ActorIsolation] = [:]
        var structLayouts: [String: StructLayout] = [:]
        var enumLayouts: [String: EnumLayout] = [:]
        var enumNames: Set<String> = []
        var protocols: [String: ProtocolDecl] = [:]
        var typeConformances: [String: [TypeExpr]] = [:]
        var diagnostics: [CheckDiagnostic] = []

        mutating func registerFn(_ f: FunctionDecl, qualifiedName: String, enclosingType: String? = nil) {
            if f.params.contains(where: { $0.name == "self" && $0.mode == .move }) {
                consumingMethods.insert(qualifiedName)
            }
            if f.spec?.effects.contains(.constantTime) == true {
                ctFunctions.insert(qualifiedName)
            }
            let pTypes = f.params.map { param -> AlType in
                if param.name == "self", let enc = enclosingType {
                    if enumNames.contains(enc) { return .enumType(enc) }
                    return linearTypes.contains(enc) ? .linear(enc) : .structType(enc)
                }
                return Checker.resolveType(
                    param.type,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: qualifiedName,
                    into: &diagnostics
                )
            }
            let rType =
                f.returnType.map {
                    Checker.resolveType(
                        $0,
                        linearTypes: linearTypes,
                        enumNames: enumNames,
                        fn: qualifiedName,
                        into: &diagnostics
                    )
                }
                ?? .void
            let thrownTy: AlType? =
                if let tt = f.thrownType {
                    Checker.resolveType(
                        tt,
                        linearTypes: linearTypes,
                        enumNames: enumNames,
                        fn: qualifiedName,
                        into: &diagnostics
                    )
                } else if f.isThrows {
                    .i32
                } else {
                    nil
                }
            fnSigs[qualifiedName] = FunctionSignature(
                params: pTypes,
                paramModes: f.params.map(\.mode),
                returnType: rType,
                thrownType: thrownTy
            )
            if f.isolation == .inherited, let enc = enclosingType, actorTypes.contains(enc) {
                fnIsolation[qualifiedName] = .actor(enc)
            } else {
                fnIsolation[qualifiedName] = f.isolation
            }
        }

        mutating func registerStructLayout(
            name: String,
            fields: [FieldDecl],
            isObservable: Bool = false,
            isPacked: Bool = false,
            isActor: Bool = false,
            isLocal: Bool = false
        ) {
            if isObservable {
                let userFields = fields.filter { $0.name != "__obs_version" && $0.name != "__obs_dirty_mask" }
                if userFields.count > 64 {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "observable struct '\(name)' has \(userFields.count) fields, exceeding the 64-bit dirty-tracking limit (max 64 fields)",
                            functionName: name
                        )
                    )
                }
            }
            let resolved = fields.map { field -> StructFieldLayout in
                let fTy = Checker.resolveType(
                    field.type,
                    linearTypes: linearTypes,
                    enumNames: enumNames,
                    fn: name,
                    into: &diagnostics
                )
                if case .fnType = fTy.unwrappedSecret {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "non-escaping closure type cannot be stored in struct field '\(name).\(field.name)' (stack environment would dangle)",
                            functionName: name
                        )
                    )
                }
                return StructFieldLayout(name: field.name, type: fTy, isMutable: field.isMutable)
            }
            structLayouts[name] = StructLayout(
                name: name,
                fields: resolved,
                isObservable: isObservable,
                isPacked: isPacked,
                isActor: isActor,
                isLocal: isLocal
            )
        }

        mutating func registerEnumLayout(_ decl: EnumDecl) {
            if decl.cases.count > 256 {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "enum '\(decl.name)' has \(decl.cases.count) cases, exceeding the 256-case u8 tag limit",
                        functionName: decl.name
                    )
                )
            }
            var nextTag: Int64 = 0
            let resolved = decl.cases.map { c -> EnumCaseLayout in
                let tag = Checker.explicitEnumTag(c.rawValue) ?? nextTag
                if tag < 0 || tag > 255 {
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "enum case '\(decl.name).\(c.name)' has tag \(tag) outside valid u8 range 0...255",
                            functionName: decl.name
                        )
                    )
                }
                nextTag = tag &+ 1  // an out-of-range tag is already an error; never trap here
                let payloadTy = c.payload.first.map {
                    Checker.resolveType(
                        $0.type,
                        linearTypes: linearTypes,
                        enumNames: enumNames,
                        fn: decl.name,
                        into: &diagnostics
                    )
                }
                return EnumCaseLayout(name: c.name, tag: tag, payloadType: payloadTy)
            }
            enumLayouts[decl.name] = EnumLayout(name: decl.name, cases: resolved)
        }
    }

    private static func collectStructTypeAliases(
        module: ModuleFile,
        specialized: [StructDecl]
    ) -> [String: [String: TypeExpr]] {
        var aliases: [String: [String: TypeExpr]] = [:]
        for decl in module.declarations {
            if case .structDecl(let s) = decl, !s.typeAliases.isEmpty { aliases[s.name] = s.typeAliases }
        }
        for s in specialized where !s.typeAliases.isEmpty { aliases[s.name] = s.typeAliases }
        return aliases
    }

    private static func buildModuleTables(from meta: ModuleMetadata) -> ModuleTables {
        ModuleTables(
            linearTypes: meta.linearTypes,
            actorTypes: meta.actorTypes,
            consumingMethods: meta.consumingMethods,
            ctFunctions: meta.ctFunctions,
            enumNames: meta.enumNames,
            fnSigs: meta.fnSigs,
            fnIsolation: meta.fnIsolation,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts
        )
    }

    public static func check(_ parsedModule: ModuleFile) -> CheckedModule {
        var meta = ModuleMetadata()
        let folded = foldLiteralExpressions(parsedModule, diagnostics: &meta.diagnostics)
        var (module, specializedStructs, specializedFunctions) = normalizeAndSpecializeModule(
            folded,
            diagnostics: &meta.diagnostics
        )
        for decl in module.declarations {
            if case .enumDecl(let e) = decl { meta.enumNames.insert(e.name) }
        }
        for decl in module.declarations {
            collectDeclarationMetadata(decl, into: &meta)
        }
        registerBuiltInConformances(into: &meta.typeConformances)
        applyConditionalExtensions(
            module: module,
            specializedStructs: &specializedStructs,
            typeConformances: &meta.typeConformances
        )
        for specStruct in specializedStructs {
            collectDeclarationMetadata(.structDecl(specStruct), into: &meta)
        }
        for specFn in specializedFunctions {
            meta.registerFn(specFn, qualifiedName: specFn.name)
        }
        verifyProtocolConformances(
            typeConformances: meta.typeConformances,
            protocols: meta.protocols,
            fnSigs: meta.fnSigs,
            typeAliases: collectStructTypeAliases(module: module, specialized: specializedStructs),
            linearTypes: meta.linearTypes,
            enumNames: meta.enumNames,
            into: &meta.diagnostics
        )
        checkResourceEffectContracts(module: module, into: &meta.diagnostics)

        let tables = buildModuleTables(from: meta)
        let desugaredModule = desugarAndSynthesizeAutoRelease(
            module: module,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            tables: tables
        )
        let checkableFns =
            collectCheckableFunctions(from: desugaredModule.declarations, specialized: specializedStructs)
            + specializedFunctions.map { (qualified: $0.name, enclosing: nil as String?, fn: $0) }
        var callEdges: [String: Set<String>] = [:]
        for item in checkableFns where !item.fn.isNative {
            var ctx = makeContext(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: desugaredModule.policy,
                tables: tables
            )
            checkFunctionHeader(item.fn, module: desugaredModule, ctx: &ctx)
            if item.fn.genericParams.isEmpty {
                checkFunctionBodyAndLeaks(item.fn, ctx: &ctx)
            }
            meta.diagnostics.append(contentsOf: ctx.diagnostics)
            callEdges[item.qualified, default: []].formUnion(ctx.resolvedCallees)
        }

        meta.diagnostics += safetyDiagnostics(desugaredModule, checkableFns, specializedStructs, specializedFunctions)

        let semantics = buildSemantics(desugaredModule, callEdges: callEdges, tables: tables, meta: &meta)

        return CheckedModule(
            module: desugaredModule,
            diagnostics: meta.diagnostics,
            functionTypes: meta.fnSigs,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions,
            semantics: semantics
        )
    }
}

extension Checker {
    static func collectDeclarationMetadata(_ decl: Decl, into meta: inout ModuleMetadata) {
        switch decl {
            case .structDecl(let s):
                if s.isLinear { meta.linearTypes.insert(s.name) }
                meta.registerStructLayout(
                    name: s.name,
                    fields: s.fields,
                    isObservable: s.isObservable,
                    isPacked: s.isPacked,
                    isLocal: s.isLocal
                )
                meta.typeConformances[s.name, default: []].append(contentsOf: s.conformances)
                for m in s.methods { meta.registerFn(m, qualifiedName: "\(s.name).\(m.name)", enclosingType: s.name) }
            case .enumDecl(let e):
                if e.isLinear { meta.linearTypes.insert(e.name) }
                meta.registerEnumLayout(e)
                for m in e.methods { meta.registerFn(m, qualifiedName: "\(e.name).\(m.name)", enclosingType: e.name) }
            case .actorDecl(let a):
                meta.actorTypes.insert(a.name)
                meta.registerStructLayout(name: a.name, fields: a.fields, isActor: true)
                meta.typeConformances[a.name, default: []].append(contentsOf: a.conformances)
                for m in a.methods { meta.registerFn(m, qualifiedName: "\(a.name).\(m.name)", enclosingType: a.name) }
            case .protocolDecl(let p):
                meta.protocols[p.name] = p
            case .extendDecl(let ext):
                guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { break }
                meta.typeConformances[ext.targetTypeName, default: []].append(contentsOf: ext.conformances)
                for m in ext.methods {
                    meta.registerFn(
                        m,
                        qualifiedName: "\(ext.targetTypeName).\(m.name)",
                        enclosingType: ext.targetTypeName
                    )
                }
            case .function(let f):
                meta.registerFn(f, qualifiedName: f.name)
            case .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias:
                break
        }
    }

    private static func checkFunctionBodyAndLeaks(_ fn: FunctionDecl, ctx: inout FunctionContext) {
        checkSpecLiterals(fn.spec, ctx: &ctx)
        let bodyTy = checkBlock(fn.body, ctx: &ctx)
        if let retTy = ctx.fnSigs[ctx.fnName]?.returnType {
            if case .span = retTy.unwrappedSecret, let trail = fn.body.trailingExpr,
                !exprDerivesFromInputSpan(trail, ctx: ctx)
            {
                ctx.error(
                    "cannot return span derived from local storage from '\(ctx.fnName)'; returned span must derive from the input Span parameter"
                )
            }
            checkReturnValueTypeAndLiteral(fn.body.trailingExpr, expected: retTy, actual: bodyTy, ctx: &ctx)
            if bodyTy.isSecret && !retTy.isSecret {
                ctx.error("cannot return 'secret' value from public function '\(ctx.fnName)'")
            }
            if bodyTy.isUntrusted && !retTy.isUntrusted {
                ctx.error(
                    "cannot return 'untrusted' value from trusted function '\(ctx.fnName)' without 'reflect.endorse(...)'"
                )
            }
        }
        for leaked in ctx.unconsumedLinear.sorted() {
            ctx.error("linear value '\(leaked)' is never consumed before function exit")
        }
    }

    private static func collectCheckableFunctions(
        from declarations: [Decl],
        specialized: [StructDecl] = []
    ) -> [(qualified: String, enclosing: String?, fn: FunctionDecl)] {
        var out: [(String, String?, FunctionDecl)] = []
        for decl in declarations {
            switch decl {
                case .function(let fn): out.append((fn.name, nil, fn))
                case .structDecl(let s):
                    guard !requiresSpecialization(s) else { continue }
                    for m in s.methods { out.append(("\(s.name).\(m.name)", s.name, m)) }
                case .enumDecl(let e):
                    for m in e.methods { out.append(("\(e.name).\(m.name)", e.name, m)) }
                case .actorDecl(let a):
                    for m in a.methods { out.append(("\(a.name).\(m.name)", a.name, m)) }
                case .extendDecl(let ext):
                    guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { continue }
                    for m in ext.methods { out.append(("\(ext.targetTypeName).\(m.name)", ext.targetTypeName, m)) }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias:
                    break
            }
        }
        for s in specialized {
            for m in s.methods { out.append(("\(s.name).\(m.name)", s.name, m)) }
        }
        return out
    }

    struct ModuleTables {
        let linearTypes: Set<String>
        let actorTypes: Set<String>
        let consumingMethods: Set<String>
        let ctFunctions: Set<String>
        let enumNames: Set<String>
        let fnSigs: [String: FunctionSignature]
        let fnIsolation: [String: ActorIsolation]
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
    }

    static func makeContext(
        fn: FunctionDecl,
        qualifiedName: String,
        enclosingType: String?,
        policy: SafetyPolicy,
        tables: ModuleTables
    ) -> FunctionContext {
        let effects = Set(fn.spec?.effects ?? [])
        let thrownTy = tables.fnSigs[qualifiedName]?.thrownType ?? (fn.isThrows ? .i32 : nil)
        let effectiveIsolation: ActorIsolation =
            if fn.isolation == .inherited, let enc = enclosingType, tables.actorTypes.contains(enc) {
                .actor(enc)
            } else {
                fn.isolation
            }
        var ctx = FunctionContext(
            policy: policy,
            isCT: effects.contains(.constantTime),
            isUnsafe: effects.contains(.unsafe),
            allowsDiv: effects.contains(.div),
            isAsync: fn.isAsync || effects.contains(.async),
            thrownType: thrownTy,
            isolation: effectiveIsolation,
            fnName: qualifiedName,
            enclosingType: enclosingType,
            linearTypes: tables.linearTypes,
            actorTypes: tables.actorTypes,
            consumingMethods: tables.consumingMethods,
            ctFunctions: tables.ctFunctions,
            fnSigs: tables.fnSigs,
            fnIsolation: tables.fnIsolation,
            structLayouts: tables.structLayouts,
            enumLayouts: tables.enumLayouts
        )
        for param in fn.params {
            let ty: AlType =
                if param.name == "self", let enc = enclosingType {
                    if tables.enumNames.contains(enc) {
                        .enumType(enc)
                    } else {
                        tables.linearTypes.contains(enc) ? .linear(enc) : .structType(enc)
                    }
                } else {
                    resolveType(
                        param.type,
                        linearTypes: tables.linearTypes,
                        enumNames: tables.enumNames,
                        fn: fn.name,
                        into: &ctx.diagnostics
                    )
                }
            ctx.env[param.name] = ty
            if param.isGhost {
                ctx.ghostBindings.insert(param.name)
            }
            if param.mode != .mut, param.mode != .out {
                ctx.immutableBindings.insert(param.name)
            } else {
                ctx.mutParamNames.insert(param.name)
            }
            if ty.isLinear, param.mode == .move, param.name != "self" {
                ctx.unconsumedLinear.insert(param.name)
            }
        }
        return ctx
    }
}

extension Checker {
    static func checkFunctionHeader(_ fn: FunctionDecl, module: ModuleFile, ctx: inout FunctionContext) {
        // Note: `effects total` is the IMPLICIT DEFAULT of every function in `al` —
        // functions only declare `effects ...` inside `spec` when opting into non-total effects
        // (`alloc`, `io<Cap>`, `throws(E)`, `constant_time`, `div`, `async`, `unsafe`).
        let effects = Set(fn.spec?.effects ?? [])
        if module.policy >= .proven, fn.isPublic, fn.spec == nil {
            ctx.error("'\(module.policy)' module requires a 'spec { ... }' contract on public function '\(fn.name)'")
        }
        if module.policy == .sealed, effects.contains(.unsafe) {
            ctx.error("'sealed' module forbids 'unsafe' effect in '\(fn.name)'")
        }
        if module.isSeam, fn.isPublic, !fn.genericParams.isEmpty {
            ctx.error(
                "public function '\(fn.name)' exported across a 'seam' boundary cannot have open generic parameters"
            )
        }
        if let sig = ctx.fnSigs[ctx.fnName], case .fnType = sig.returnType.unwrappedSecret {
            ctx.error(
                "non-escaping closure type cannot be returned from '\(ctx.fnName)' (stack environment would dangle)"
            )
        }
        seedSingleSpanReturnParam(fn, ctx: &ctx)
    }
}
