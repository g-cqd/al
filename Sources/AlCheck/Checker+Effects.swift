internal import AlParse

extension Checker {
    private struct EffectScanState {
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

    private struct FunctionEffectEvidence {
        let ioCaps: Set<String>?
        let rawSite: String?
        let unguardedRawSite: String?
        let hasUnsafeBlock: Bool
        let allocOrigin: String?
        let cycle: [String]?
        let nonCTCallee: String?
    }

    private struct EffectFnItem {
        let name: String
        let enclosing: String?
        let fn: FunctionDecl
        let isLocal: Bool
    }

    private static func emitUnsafePolicyDiagnostics(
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
            !module.name.starts(with: ["al", "std"]),
            !module.name.starts(with: ["al", "bootstrap"]),
            !module.name.starts(with: ["bootstrap"]),
            !hasUnsafeEffect
        else { return }
        if module.policy >= .proven, let rawSite = ev.rawSite {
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

    private static func emitFunctionEffectDiagnostics(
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

    private static func collectEffectFunctions(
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
                    // Compiler-tagged provenance (RT-14 C-1): ONLY structs synthesized by GenericInstantiator
                    // from an imported generic template carry `isImportedSpecialization == true`.
                    // User-defined `struct Array__Spoof` has `isImportedSpecialization == false`!
                    let localStruct = isLocal && !s.isImportedSpecialization
                    for m in s.methods where !m.isNative {
                        functions.append(
                            EffectFnItem(name: "\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: localStruct)
                        )
                    }
                case .enumDecl(let e):
                    for m in e.methods where !m.isNative {
                        functions.append(
                            EffectFnItem(name: "\(e.name).\(m.name)", enclosing: e.name, fn: m, isLocal: isLocal)
                        )
                    }
                case .actorDecl(let a):
                    for m in a.methods where !m.isNative {
                        functions.append(
                            EffectFnItem(name: "\(a.name).\(m.name)", enclosing: a.name, fn: m, isLocal: isLocal)
                        )
                    }
                case .extendDecl(let ext):
                    for m in ext.methods where !m.isNative {
                        functions.append(
                            EffectFnItem(
                                name: "\(ext.targetTypeName).\(m.name)",
                                enclosing: ext.targetTypeName,
                                fn: m,
                                isLocal: isLocal
                            )
                        )
                    }
                default: break
            }
        }
        for s in specializedStructs {
            let localStruct = s.isLocal && !s.isImportedSpecialization
            for m in s.methods where !m.isNative {
                functions.append(
                    EffectFnItem(name: "\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: localStruct)
                )
            }
        }
        for fn in specializedFunctions where !fn.isNative {
            let localFn = isLocalFunction(fn.name, localNames: localNames)
            functions.append(EffectFnItem(name: fn.name, enclosing: nil, fn: fn, isLocal: localFn))
        }
        return functions
    }

    private static func propagateNonConstantTimeCallees(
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

    private static func propagateIOCapabilities(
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

    private static func propagateAllocOrigins(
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

    private static func computeRecursionCycles(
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

    private static func collectCallsAndAllocs(in block: BlockExpr, state: inout EffectScanState) {
        let prevUnsafe = state.inUnsafeBlock
        if block.isUnsafe {
            state.inUnsafeBlock = true
            state.hasUnsafeBlock = true
        }
        defer { state.inUnsafeBlock = prevUnsafe }
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .expr(let v), .throwStmt(let v):
                    scanExprForEffects(v, state: &state)
                case .memberAssign(let target, let field, _, let v):
                    if target == "self", let enc = state.enclosing {
                        let setName = "\(enc).__set_\(field)"
                        if state.knownNames.contains(setName) { state.calls.insert(setName) }
                        let getName = "\(enc).__get_\(field)"
                        if state.knownNames.contains(getName) { state.calls.insert(getName) }
                    }
                    scanExprForEffects(v, state: &state)
                case .indexAssign(_, let idx, let v):
                    scanExprForEffects(idx, state: &state)
                    scanExprForEffects(v, state: &state)
                case .returnStmt(let v):
                    if let v { scanExprForEffects(v, state: &state) }
                case .forRange(let l):
                    scanExprForEffects(l.start, state: &state)
                    scanExprForEffects(l.end, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .forCond(let l):
                    scanExprForEffects(l.cond, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .forIn(let l):
                    scanExprForEffects(l.collection, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .deferStmt(_, let db):
                    collectCallsAndAllocs(in: db, state: &state)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = block.trailingExpr { scanExprForEffects(t, state: &state) }
    }

    private static func scanExprForEffects(_ expr: Expr, state: inout EffectScanState) {
        switch expr {
            case .call(let callee, _, let args):
                recordCalleeEffect(callee, state: &state)
                scanExprForEffects(callee, state: &state)
                for a in args { scanExprForEffects(a.value, state: &state) }
            case .member(let b, let m):
                if case .ident("self") = b, let enc = state.enclosing {
                    let getterName = "\(enc).__get_\(m)"
                    if state.knownNames.contains(getterName) { state.calls.insert(getterName) }
                }
                scanExprForEffects(b, state: &state)
            case .index(let b, let i):
                scanExprForEffects(b, state: &state)
                scanExprForEffects(i, state: &state)
            case .slice(let b, let s, let e, _):
                scanExprForEffects(b, state: &state)
                if let s { scanExprForEffects(s, state: &state) }
                if let e { scanExprForEffects(e, state: &state) }
            case .arrayLit(let elems):
                for e in elems { scanExprForEffects(e, state: &state) }
            case .dictLit(let entries):
                for entry in entries {
                    scanExprForEffects(entry.key, state: &state)
                    scanExprForEffects(entry.value, state: &state)
                }
            case .range(let lo, let hi, _):
                scanExprForEffects(lo, state: &state)
                scanExprForEffects(hi, state: &state)
            case .spread(let inner):
                scanExprForEffects(inner, state: &state)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                scanExprForEffects(i, state: &state)
            case .binary(_, let l, let r):
                scanExprForEffects(l, state: &state)
                scanExprForEffects(r, state: &state)
            case .ifExpr(let c, let t, let e):
                scanExprForEffects(c, state: &state)
                collectCallsAndAllocs(in: t, state: &state)
                if let e { collectCallsAndAllocs(in: e, state: &state) }
            case .switchExpr(let s, let arms):
                scanExprForEffects(s, state: &state)
                for a in arms { collectCallsAndAllocs(in: a.body, state: &state) }
            case .block(let b), .closure(_, let b): collectCallsAndAllocs(in: b, state: &state)
            case .doCatch(let b, _, let c):
                collectCallsAndAllocs(in: b, state: &state)
                collectCallsAndAllocs(in: c, state: &state)
            default: break
        }
    }

    private static func recordUnsafeSite(_ site: String, state: inout EffectScanState) {
        if state.firstUnsafePrimitive == nil { state.firstUnsafePrimitive = site }
        if !state.inUnsafeBlock, state.firstUnguardedUnsafePrimitive == nil {
            state.firstUnguardedUnsafePrimitive = site
        }
    }

    private static func recordCalleeEffect(_ callee: Expr, state: inout EffectScanState) {
        switch callee {
            case .ident(let n) where state.knownNames.contains(n):
                state.calls.insert(n)
                if state.unsafeNames.contains(n) { recordUnsafeSite(n, state: &state) }
            case .ident(let n) where state.fnParamNames.contains(n):
                state.calls.insert("<indirect:\(n)>")
            case .member(.ident("HeapBuf"), let m) where m.hasPrefix("alloc"):
                if state.firstAlloc == nil { state.firstAlloc = "HeapBuf.\(m)" }
            case .member(.ident("UnsafeRawBuffer"), let m):
                recordUnsafeSite("UnsafeRawBuffer.\(m)", state: &state)
                if m == "alloc" || m == "realloc", state.firstAlloc == nil { state.firstAlloc = "UnsafeRawBuffer.\(m)" }
            case .member(.ident("ObjC"), let m):
                recordUnsafeSite("ObjC.\(m)", state: &state)
            case .member(.ident(let base), let m):
                let q: String
                if base == "self", let enc = state.enclosing {
                    q = "\(enc).\(m)"
                } else {
                    q = "\(base).\(m)"
                }
                if state.knownNames.contains(q) { state.calls.insert(q) }
                if state.unsafeNames.contains(q) { recordUnsafeSite(q, state: &state) }
            default: break
        }
    }
}
