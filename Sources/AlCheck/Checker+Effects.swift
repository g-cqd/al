internal import AlParse

extension Checker {
    struct EffectScanState {
        let enclosing: String?
        let knownNames: Set<String>
        let unsafeNames: Set<String>
        let fnParamNames: Set<String>
        var inUnsafeBlock: Bool = false
        var hasUnsafeBlock: Bool = false
        var calls: Set<String> = []
        var firstAlloc: String?
        var firstUnsafePrimitive: String?
        var firstUnguardedUnsafePrimitive: String?
    }

    /// Verifies static hard-real-time / avionics effect contracts across the module call graph:
    /// - `effects no_alloc`: forbids direct or transitive `HeapBuf.alloc*`, `UnsafeRawBuffer.alloc`/`realloc`, or `effects alloc`.
    /// - `effects no_recursion`: uses `DirectedGraphAnalyzer` (Tarjan SCC) to forbid direct or mutual recursion.
    static func checkResourceEffectContracts(
        module: ModuleFile,
        localNames: Set<String> = [],
        specializedStructs: [StructDecl] = [],
        specializedFunctions: [FunctionDecl] = [],
        resolvedCallEdges: [String: Set<String>] = [:],
        resolvedUnguardedCallees: [String: Set<String>] = [:],
        into diagnostics: inout [CheckDiagnostic]
    ) {
        let functions = collectEffectFunctions(
            in: module,
            localNames: localNames,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions
        )
        let knownNames = Set(functions.map(\.name))
        let unsafeNames = Set(
            functions.compactMap { $0.fn.spec?.effects.contains(.unsafe) == true ? $0.name : nil }
        )
        var callGraph: [String: [String]] = [:]
        var directAllocSites: [String: String] = [:]
        var directUnsafeSites: [String: String] = [:]
        var directUnguardedUnsafeSites: [String: String] = [:]
        var hasUnsafeBlockFns: Set<String> = []

        for item in functions {
            let fnParams = Set(
                item.fn.params.compactMap { p -> String? in
                    if case .fnType = p.type { return p.name }
                    return nil
                }
            )
            var state = EffectScanState(
                enclosing: item.enclosing,
                knownNames: knownNames,
                unsafeNames: unsafeNames,
                fnParamNames: fnParams
            )
            if item.fn.spec?.effects.contains(.alloc) == true {
                state.firstAlloc = "effects alloc"
            }
            collectCallsAndAllocs(in: item.fn.body, state: &state)
            if let resolved = resolvedCallEdges[item.name] {
                for callee in resolved.sorted() {
                    if knownNames.contains(callee) { state.calls.insert(callee) }
                    if unsafeNames.contains(callee), state.firstUnsafePrimitive == nil {
                        state.firstUnsafePrimitive = callee
                    }
                }
            }
            if let unguarded = resolvedUnguardedCallees[item.name] {
                for callee in unguarded.sorted() where unsafeNames.contains(callee) {
                    if state.firstUnguardedUnsafePrimitive == nil {
                        state.firstUnguardedUnsafePrimitive = callee
                    }
                }
            }
            callGraph[item.name] = state.calls.sorted()
            if let site = state.firstAlloc { directAllocSites[item.name] = site }
            if let raw = state.firstUnsafePrimitive { directUnsafeSites[item.name] = raw }
            if let unguarded = state.firstUnguardedUnsafePrimitive {
                directUnguardedUnsafeSites[item.name] = unguarded
            }
            if state.hasUnsafeBlock { hasUnsafeBlockFns.insert(item.name) }
        }

        let allocOrigin = propagateAllocOrigins(direct: directAllocSites, callGraph: callGraph)
        let ioCapsByFn = propagateIOCapabilities(functions: functions, callGraph: callGraph)
        let cycleByFn = computeRecursionCycles(nodes: functions.map(\.name), callGraph: callGraph)
        let ctNames = Set(
            functions.compactMap { $0.fn.spec?.effects.contains(.constantTime) == true ? $0.name : nil }
        )
        let nonCTByFn = propagateNonConstantTimeCallees(ctNames: ctNames, callGraph: callGraph)

        for item in functions {
            emitFunctionEffectDiagnostics(
                item: item,
                module: module,
                ev: FunctionEffectEvidence(
                    ioCaps: ioCapsByFn[item.name],
                    rawSite: directUnsafeSites[item.name],
                    unguardedRawSite: directUnguardedUnsafeSites[item.name],
                    hasUnsafeBlock: hasUnsafeBlockFns.contains(item.name),
                    allocOrigin: allocOrigin[item.name],
                    cycle: cycleByFn[item.name],
                    nonCTCallee: nonCTByFn[item.name]
                ),
                into: &diagnostics
            )
        }
    }

    struct FunctionEffectEvidence {
        let ioCaps: Set<String>?
        let rawSite: String?
        let unguardedRawSite: String?
        let hasUnsafeBlock: Bool
        let allocOrigin: String?
        let cycle: [String]?
        let nonCTCallee: String?
    }

    struct EffectFnItem {
        let name: String
        let enclosing: String?
        let fn: FunctionDecl
        let isLocal: Bool
    }

    static func emitUnsafePolicyDiagnostics(
        item: EffectFnItem,
        module: ModuleFile,
        hasUnsafeEffect: Bool,
        ev: FunctionEffectEvidence,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        if module.policy == .sealed, item.isLocal {
            if let rawSite = ev.rawSite {
                diagnostics.append(
                    CheckDiagnostic(
                        message: "sealed module forbids raw unsafe primitive '\(rawSite)'",
                        functionName: item.name
                    )
                )
            }
            if ev.hasUnsafeBlock {
                diagnostics.append(
                    CheckDiagnostic(message: "sealed module forbids 'unsafe { ... }' blocks", functionName: item.name)
                )
            }
            return
        }
        guard item.isLocal,
            !hasUnsafeEffect
        else { return }
        // A `test` has no signature to carry `effects unsafe`; an explicit `unsafe { }` block is its trust marker.
        let isTest = item.name.hasPrefix("test ")
        if module.policy >= .proven, !isTest, let rawSite = ev.rawSite {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "proven module requires 'effects unsafe' in function signature to use raw primitive '\(rawSite)' (even inside 'unsafe { ... }')",
                    functionName: item.name
                )
            )
        } else if module.policy >= .safe, let rawSite = ev.unguardedRawSite {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "\(module.policy) module requires 'effects unsafe' or an 'unsafe { ... }' block to use raw primitive '\(rawSite)'",
                    functionName: item.name
                )
            )
        }
    }

    static func emitFunctionEffectDiagnostics(
        item: EffectFnItem,
        module: ModuleFile,
        ev: FunctionEffectEvidence,
        into diagnostics: inout [CheckDiagnostic]
    ) {
        let effects = Set(item.fn.spec?.effects ?? [])
        let declaredIO = Set(
            (item.fn.spec?.effects ?? [])
                .compactMap { eff -> String? in
                    if case .io(let cap) = eff { return cap }
                    return nil
                }
        )
        if effects.contains(.constantTime), let nonCTCallee = ev.nonCTCallee {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "function '\(item.name)' declares 'effects constant_time' but calls non-constant-time function '\(nonCTCallee)'",
                    functionName: item.name
                )
            )
        }
        if module.policy >= .proven || effects.contains(.total), let requiredIO = ev.ioCaps {
            for cap in requiredIO.sorted() where !declaredIO.contains(cap) {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "function '\(item.name)' transitively uses capability 'io<\(cap)>' without declaring 'effects io<\(cap)>'",
                        functionName: item.name
                    )
                )
            }
        }
        emitUnsafePolicyDiagnostics(
            item: item,
            module: module,
            hasUnsafeEffect: effects.contains(.unsafe),
            ev: ev,
            into: &diagnostics
        )
        if effects.contains(.noAlloc), let allocOrigin = ev.allocOrigin {
            diagnostics.append(
                CheckDiagnostic(
                    message: "function '\(item.name)' declares 'effects no_alloc' but allocates via \(allocOrigin)",
                    functionName: item.name
                )
            )
        }
        if effects.contains(.noRecursion), let cycle = ev.cycle {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "function '\(item.name)' declares 'effects no_recursion' but participates in recursive cycle: \(cycle.joined(separator: " -> "))",
                    functionName: item.name
                )
            )
        }
    }

    static func collectEffectFunctions(
        in module: ModuleFile,
        localNames: Set<String> = [],
        specializedStructs: [StructDecl] = [],
        specializedFunctions: [FunctionDecl] = []
    ) -> [EffectFnItem] {
        var functions: [EffectFnItem] = []
        for (idx, decl) in module.declarations.enumerated() {
            let isLocal = idx >= module.localDeclStartIndex
            switch decl {
                case .function(let fn) where !fn.isNative:
                    functions.append(EffectFnItem(name: fn.name, enclosing: nil, fn: fn, isLocal: isLocal))
                case .structDecl(let s):
                    let localStruct = isLocal && !s.isImportedSpecialization
                    appendMethods(s.methods, owner: s.name, isLocal: localStruct, into: &functions)
                case .enumDecl(let e):
                    appendMethods(e.methods, owner: e.name, isLocal: isLocal, into: &functions)
                case .actorDecl(let a):
                    appendMethods(a.methods, owner: a.name, isLocal: isLocal, into: &functions)
                case .extendDecl(let ext):
                    appendMethods(ext.methods, owner: ext.targetTypeName, isLocal: isLocal, into: &functions)
                case .testDecl(let t) where isLocal:
                    functions.append(makeEffectTestItem(t, suite: nil))
                case .suiteDecl(let s) where isLocal:
                    functions.append(contentsOf: s.tests.map { makeEffectTestItem($0, suite: s.name) })
                default: break
            }
        }
        for s in specializedStructs {
            let localStruct = s.isLocal && !s.isImportedSpecialization
            appendMethods(s.methods, owner: s.name, isLocal: localStruct, into: &functions)
        }
        for fn in specializedFunctions where !fn.isNative {
            let localFn = isLocalFunction(fn.name, localNames: localNames)
            functions.append(EffectFnItem(name: fn.name, enclosing: nil, fn: fn, isLocal: localFn))
        }
        return functions
    }

    static func appendMethods(
        _ methods: [FunctionDecl],
        owner: String,
        isLocal: Bool,
        into functions: inout [EffectFnItem]
    ) {
        for m in methods where !m.isNative {
            functions.append(EffectFnItem(name: "\(owner).\(m.name)", enclosing: owner, fn: m, isLocal: isLocal))
        }
    }

    static func makeEffectTestItem(_ t: TestDecl, suite: String?) -> EffectFnItem {
        let name = "test \(suite.map { "\($0) :: \(t.name)" } ?? t.name)"
        let fn = FunctionDecl(
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            target: nil,
            name: name,
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: t.body
        )
        return EffectFnItem(name: name, enclosing: nil, fn: fn, isLocal: true)
    }

    static func propagateNonConstantTimeCallees(
        ctNames: Set<String>,
        callGraph: [String: [String]]
    ) -> [String: String] {
        var violations: [String: String] = [:]
        for (fnName, callees) in callGraph where ctNames.contains(fnName) {
            for callee in callees where !ctNames.contains(callee) {
                violations[fnName] = callee
                break
            }
        }
        var changed = true
        while changed {
            changed = false
            for (fnName, callees) in callGraph where ctNames.contains(fnName) && violations[fnName] == nil {
                for callee in callees {
                    if let downstream = violations[callee] {
                        violations[fnName] = "\(callee) -> \(downstream)"
                        changed = true
                        break
                    }
                }
            }
        }
        return violations
    }

    static func propagateIOCapabilities(
        functions: [EffectFnItem],
        callGraph: [String: [String]]
    ) -> [String: Set<String>] {
        var caps: [String: Set<String>] = [:]
        for item in functions {
            var direct: Set<String> = []
            for eff in item.fn.spec?.effects ?? [] {
                if case .io(let cap) = eff { direct.insert(cap) }
            }
            if !direct.isEmpty { caps[item.name] = direct }
        }
        var changed = true
        while changed {
            changed = false
            for (caller, callees) in callGraph {
                for callee in callees {
                    guard let calleeCaps = caps[callee] else { continue }
                    let before = caps[caller]?.count ?? 0
                    caps[caller, default: []].formUnion(calleeCaps)
                    if (caps[caller]?.count ?? 0) > before { changed = true }
                }
            }
        }
        return caps
    }

    static func propagateAllocOrigins(
        direct: [String: String],
        callGraph: [String: [String]]
    ) -> [String: String] {
        var allocOrigin = direct
        var changed = true
        while changed {
            changed = false
            for (caller, callees) in callGraph where allocOrigin[caller] == nil {
                for callee in callees {
                    if let reason = allocOrigin[callee] {
                        allocOrigin[caller] = "\(callee) (\(reason))"
                        changed = true
                        break
                    }
                }
            }
        }
        return allocOrigin
    }

    static func computeRecursionCycles(
        nodes: [String],
        callGraph: [String: [String]]
    ) -> [String: [String]] {
        let graphAnalysis = DirectedGraphAnalyzer.analyze(nodes: nodes, edges: callGraph)
        var cycleByFn: [String: [String]] = [:]
        for cyc in graphAnalysis.shortestCycles {
            for member in cyc { cycleByFn[member] = cyc }
        }
        return cycleByFn
    }
}
