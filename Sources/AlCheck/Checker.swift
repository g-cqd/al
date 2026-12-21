public import AlParse
internal import Foundation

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
        var isolation: ActorIsolation
        /// Set while checking code that holds no isolation whatever function it is written in: a closure body
        /// (it runs wherever its receiver calls it) or an `async let` initializer (it runs on another task).
        var detachedCode: DetachedCode?
        /// Set while the argument being checked is the closure of `TaskGroup.run`.
        var nextClosureIsTaskBody: Bool = false
        /// Boolean constants known at compile time, by carrier name (see `constantBooleans`).
        var constantBooleans: [String: Bool] = [:]
        /// The condition of every `if` checked so far in this function, with its compile-time value if any.
        var conditionValues: ConditionValues = []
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
        var structInvariants: [String: [Expr]] = [:]
        var invariantFields: [String: Set<String>] = [:]
        /// Non-`pub` fields of imported types; empty when checking a function from an imported module.
        var foreignHiddenFields: [String: Set<String>] = [:]
        /// Qualified names of `private` functions and methods of imported modules; empty for imported code.
        var foreignPrivateFunctions: Set<String> = []
        var inAwait: Bool = false
        var inTry: Bool = false
        var deferState = DeferCheckState()
        var expectedClosureReturn: AlType? = nil
        var inGhostContext: Bool = false
        var catchDepth: Int = 0
        var catchLinearBaselines: [Set<String>] = []
        var catchDeferBaselines: [Int] = []
        var catchConsumedOuterLinear: [Set<String>] = []
        var catchUnconsumedOuterAtThrow: [Set<String>] = []
        var caughtErrorType: AlType?
        var env: [String: AlType] = [:]
        var immutableBindings: Set<String> = []
        /// Span bindings (including `var` aliases/slices) whose backing memory is read-only.
        var readOnlySpans: Set<String> = []
        var mutParamNames: Set<String> = []
        /// Monotonic generation per owner variable (`owner -> gen`); incremented on any mutation, move,
        /// `release`, or `mut` argument pass so older `.utf8`/slice/alias/local-struct borrows stay invalidated.
        var borrowOwnerGen: [String: Int] = [:]
        var borrowRefs: [String: [(owner: String, gen: Int)]] = [:]
        /// Span bindings provably derived from the function's single input `Span` parameter (lifetime-tied return).
        var spanDerivedFromInputParam: Set<String> = []
        /// Root backing-buffer provenance for every derived `Span` binding (`var s1 = buf[0..4]` -> `["buf"]`),
        /// preventing simultaneous overlapping `&s1, &s2` aliasing (`CRIT-02`) and stack-`Span` escape (`CRIT-05`).
        var spanBackingRoots: [String: Set<String>] = [:]
        /// Sub-slice range metadata for derived `Span` bindings (`s = base[lo..hi]` -> `(base, lo, hi)`),
        /// allowing provably disjoint halves (`scratch[0..half]` & `scratch[half..scratch.count]`) to coexist safely
        /// while still rejecting overlapping aliases (`buf[0..4]` & `buf[0..4]`) (`CRIT-02`).
        var spanSliceRanges: [String: (root: String, lo: String, hi: String)] = [:]
        /// Bindings whose backing storage is stack-allocated (`Span<T>(stack: N)` or slice/alias thereof).
        var stackBackedSpans: Set<String> = []
        /// Outer mutable non-thread-safe bindings forbidden from being captured inside `TaskGroup.run` / `async let`.
        var concurrentOuterMutable: Set<String> = []
        var ghostBindings: Set<String> = []
        /// Compile-time-known lengths of stack buffers, array literals, and constant slices for eager OOB rejection.
        var constSpanLengths: [String: Int64] = [:]
        var unconsumedLinear: Set<String> = []
        var consumedLinear: Set<String> = []
        var activeDeferBlocks: [(onError: Bool, errorBinding: String?, body: BlockExpr)] = []
        /// What was still to be consumed, and how many defers were active, on entering each enclosing loop body.
        var loopLinearBaselines: [(linear: Set<String>, defers: Int)] = []
        /// Types whose author asserts they may be shared between tasks (`: unsafe Sendable`).
        var unsafeSendable: Set<String> = []
        /// Outer bindings a concurrent closure may not use because their type is not `Sendable`, with the reason.
        var concurrentOuterNonSendable: [String: String] = [:]
        /// Set while the value being read is moved out: giving a value away is not sharing it.
        var movingOut: Bool = false
        /// Loans of values that are not `Sendable` to child tasks (see `Checker+Sendable`).
        var childLoans = ChildLoans()
        /// What each local bound to a closure captured, and which function parameters of each function are run
        /// on other tasks (see `Checker+FunctionValues`).
        var closureCaptures: [String: Set<String>] = [:]
        var closureHazards: [String: [String: String]] = [:]
        /// Copyable bindings given away with `consume`: unlike a linear value, a branch that consumed one makes it
        /// consumed afterwards whatever the others did.
        var consumedCopyable: Set<String> = []
        var declared = ConcurrencyDeclarations()
        /// Linear parameters the function only borrows, and whether it takes `move self`.
        var borrowedLinearParams: Set<String> = []
        var ownsSelf: Bool = false
        var diagnostics: [CheckDiagnostic] = []
        /// Qualified keys of every function the checker resolved a call to in this body (call graph edges).
        var resolvedCallees: Set<String> = []
        var resolvedUnguardedCallees: Set<String> = []
        var inUnsafeBlock: Bool = false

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
        var concurrency = ConcurrencyDeclarations()
        var consumingMethods: Set<String> = []
        var ctFunctions: Set<String> = []
        var fnSigs: [String: FunctionSignature] = [:]
        var fnIsolation: [String: ActorIsolation] = [:]
        var structLayouts: [String: StructLayout] = [:]
        var enumLayouts: [String: EnumLayout] = [:]
        var protocolAxioms: [CheckedProtocolAxiom] = []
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
                    return Checker.resolveEnclosingSelfType(enc, enumNames: enumNames, linearTypes: linearTypes)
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
            let sig = FunctionSignature(
                params: pTypes,
                paramModes: f.params.map(\.mode),
                returnType: rType,
                thrownType: thrownTy,
                isAsync: f.isAsync
            )
            fnSigs[qualifiedName] = sig
            // Register the un-mangled dispatcher symbol (`foo` / `Type.foo`) from `target(scalar)`
            // so callers invoking the portable name type-check and resolve directly to the runtime dispatcher.
            if f.target == .scalar, let range = f.name.range(of: "__target_") {
                let baseLeaf = String(f.name[..<range.lowerBound])
                let baseQual = enclosingType.map { "\($0).\(baseLeaf)" } ?? baseLeaf
                if fnSigs[baseQual] == nil {
                    fnSigs[baseQual] = sig
                }
            }
            if f.isolation == .inherited, let enc = enclosingType, actorTypes.contains(enc) {
                fnIsolation[qualifiedName] = .actor(enc)
            } else {
                fnIsolation[qualifiedName] = f.isolation
            }
        }

        mutating func registerStructLayout(
            name: String,
            fields: [FieldDecl],
            isPacked: Bool = false,
            isActor: Bool = false,
            isLocal: Bool = false
        ) {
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
                diagnostics += Checker.linearFieldOfCopyableType(name, field.name, fTy, linearTypes: linearTypes)
                return StructFieldLayout(name: field.name, type: fTy, isMutable: field.isMutable)
            }
            structLayouts[name] = StructLayout(
                name: name,
                fields: resolved,
                isPacked: isPacked,
                isActor: isActor,
                isLocal: isLocal
            )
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

    /// Checks `parsedModule` as compiled for `target` (the machine running the compiler unless given). Target
    /// facts are decided for that target; the checked module records it, and must be emitted for it.
    public static func check(_ parsedModule: ModuleFile, target: TargetFacts = .host) -> CheckedModule {
        var meta = ModuleMetadata()
        meta.concurrency = ConcurrencyDeclarations(parsedModule)
        let (folded, readsTarget) = desugarSourceForms(
            synthesizeConformanceReceivers(parsedModule),
            target: target,
            diagnostics: &meta.diagnostics
        )
        meta.diagnostics += privateNamesInDefaultArguments(folded)
        meta.diagnostics +=
            propertyMethodClashes(folded) + oneLetterTypeDiagnostics(folded)
            + genericEnumDiagnostics(folded)
        let hiddenFields = foreignHiddenFields(folded)
        let localNames = localFunctionNames(folded)
        meta.diagnostics += checkForeignMemberwiseConstruction(folded)
        var (module, specializedStructs, specializedFunctions) = normalizeAndSpecializeModule(
            folded,
            diagnostics: &meta.diagnostics
        )
        let privateFunctions = foreignPrivateFunctions(module)
        collectModuleMetadata(
            module: module,
            specializedStructs: &specializedStructs,
            specializedFunctions: specializedFunctions,
            into: &meta
        )
        verifyProtocolConformances(
            meta: meta,
            typeAliases: collectStructTypeAliases(module: module, specialized: specializedStructs),
            into: &meta.diagnostics
        )
        let (typeInvariants, invariantFields) = collectTypeInvariants(module: module, specialized: specializedStructs)
        let tables = buildModuleTables(from: meta, invariants: typeInvariants, invariantFields: invariantFields)
        checkTypeInvariantsAndAxioms(module: module, specialized: specializedStructs, tables: tables, meta: &meta)
        meta.diagnostics += checkDeclaredSendable(module, tables: tables, conformances: meta.typeConformances)
        let desugaredModule = desugarAndSynthesizeAutoRelease(
            module: module,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            tables: tables
        )
        let checkableFns =
            collectCheckableFunctions(from: desugaredModule.declarations, specialized: specializedStructs)
            + specializedFunctions.map { (qualified: $0.name, enclosing: nil as String?, fn: $0) }
        let (callEdges, unguardedCallEdges, decided) = checkFunctionBodies(
            checkableFns,
            module: desugaredModule,
            tables: tables,
            visibility: (localNames, hiddenFields, privateFunctions),
            into: &meta.diagnostics
        )

        checkResourceEffectContracts(
            module: desugaredModule,
            localNames: localNames,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions,
            resolvedCallEdges: callEdges,
            resolvedUnguardedCallees: unguardedCallEdges,
            into: &meta.diagnostics
        )

        meta.diagnostics += safetyDiagnostics(
            desugaredModule,
            parsedModule.isTrustedStdlib,
            checkableFns,
            specializedStructs,
            specializedFunctions
        )

        let selected = selectingDecidedBranches(
            desugaredModule,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions,
            decided: decided
        )
        let sem = buildSemantics(selected.module, callEdges: callEdges, tables: tables, meta: &meta)
        return checkedModule(
            selected,
            meta: meta,
            semantics: sem.semantics,
            on: (target, readsTarget),
            testInfo: (sem.testParamTypes, sem.voidTestOrdinals)
        )
    }
}

extension Checker {
    private static func checkFunctionBodies(
        _ checkableFns: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        module: ModuleFile,
        tables: ModuleTables,
        visibility: (localNames: Set<String>, hiddenFields: [String: Set<String>], privateFunctions: Set<String>),
        into diagnostics: inout [CheckDiagnostic]
    ) -> (
        callEdges: [String: Set<String>], unguardedCallEdges: [String: Set<String>],
        conditions: [String: ConditionValues]
    ) {
        var callEdges: [String: Set<String>] = [:]
        var unguardedCallEdges: [String: Set<String>] = [:]
        var conditions: [String: ConditionValues] = [:]
        let booleans = constantBooleans(checkableFns)
        for item in checkableFns where !item.fn.isNative {
            var ctx = makeContext(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: module.policy,
                tables: tables
            )
            ctx.constantBooleans = booleans
            if isLocalFunction(item.qualified, localNames: visibility.localNames) {
                ctx.foreignHiddenFields = visibility.hiddenFields
                ctx.foreignPrivateFunctions = visibility.privateFunctions
            }
            checkFunctionHeader(item.fn, module: module, ctx: &ctx)
            if item.fn.genericParams.isEmpty {
                checkFunctionBodyAndLeaks(item.fn, ctx: &ctx)
            }
            diagnostics.append(contentsOf: ctx.diagnostics)
            callEdges[item.qualified, default: []].formUnion(ctx.resolvedCallees)
            unguardedCallEdges[item.qualified, default: []].formUnion(ctx.resolvedUnguardedCallees)
            if !ctx.conditionValues.isEmpty { conditions[item.qualified, default: []] += ctx.conditionValues }
        }
        return (callEdges, unguardedCallEdges, conditions)
    }

    static func collectDeclarationMetadata(_ decl: Decl, into meta: inout ModuleMetadata) {
        switch decl {
            case .structDecl(let s):
                if s.isLinear { meta.linearTypes.insert(s.name) }
                meta.registerStructLayout(
                    name: s.name,
                    fields: s.fields,
                    isPacked: s.isPacked,
                    isLocal: s.isLocal
                )
                meta.typeConformances[s.name, default: []].append(contentsOf: s.conformances)
                for m in s.methods { meta.registerFn(m, qualifiedName: "\(s.name).\(m.name)", enclosingType: s.name) }
            case .enumDecl(let e):
                if e.isLinear { meta.linearTypes.insert(e.name) }
                meta.registerEnumLayout(e)
                if !e.conformances.isEmpty {
                    meta.typeConformances[e.name, default: []].append(contentsOf: e.conformances)
                } else if let raw = e.rawType {
                    meta.typeConformances[e.name, default: []].append(raw)
                }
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
            case .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias, .macroDecl:
                break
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
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias, .macroDecl:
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
        let unsafeSendable: Set<String>
        let concurrency: ConcurrencyDeclarations
        let structInvariants: [String: [Expr]]
        let invariantFields: [String: Set<String>]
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
        ctx.unsafeSendable = tables.unsafeSendable
        ctx.declared = tables.concurrency
        ctx.structInvariants = tables.structInvariants
        ctx.invariantFields = tables.invariantFields
        for param in fn.params {
            let ty: AlType =
                if param.name == "self", let enc = enclosingType {
                    resolveEnclosingSelfType(enc, enumNames: tables.enumNames, linearTypes: tables.linearTypes)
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
            if param.mode == .mut || param.mode == .out {
                ctx.mutParamNames.insert(param.name)
            } else if param.mode != .move {
                // An owned (`consuming` / `move`) parameter or receiver is the callee's own copy: like Swift's SE-0377
                // it may be written locally; the caller can't observe it and linear obligations still apply.
                ctx.immutableBindings.insert(param.name)
            }
            registerLinearParameter(param, type: ty, ctx: &ctx)
        }
        markPlainFunctionParameters(fn, ctx: &ctx)
        return ctx
    }
}
