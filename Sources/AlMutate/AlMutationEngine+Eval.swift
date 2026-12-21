internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Foundation

/// Stage 1 (in-memory proof/check/equivalence) & Stage 2 (batched LLVM schema runtime) evaluation helpers.
extension AlMutationEngine {
    struct FileEvalInput {
        let resolved: ModuleFile
        let checked: CheckedModule
        let filePath: String
        let sourceHash: String
        /// Importing modules whose tests also run against the mutants (see `AlTestHosts`).
        let dependentHosts: [AlTestHost]
        let planOptions: AlPlanOptions
        let config: AlMutationRunConfig
        let acceptFile: AlAcceptedMutantsFile?
    }

    struct FileEvalResult {
        let outcomes: [AlMutantOutcome]
        let subsumed: Int
        let cacheHits: Int
        let peakDisk: UInt64
        var unanalyzedReason: String? = nil
        var truncated: Int = 0
    }

    struct Stage1State {
        var proofKilled: Bool = false
        var checkKilled: Bool = false
        var checkDetail: String?
        var equivalentHash: String?
        var unviableDetail: String?
        var elapsedMicros: UInt64 = 0
        /// The mutated function after the checker's rewrites (overloads, defaults, contextual `.case`, literal
        /// sugar): what the schema compiles, since code generation only understands the desugared form.
        var checkedFunction: FunctionDecl?
    }

    static func evaluateModule(
        input: FileEvalInput,
        store: inout AlMutationStore,
        matchedAcceptIDs: inout Set<String>
    ) -> FileEvalResult {
        let plan = AlMutationPlanner.plan(
            resolvedModule: input.resolved,
            filePath: input.filePath,
            options: input.planOptions
        )
        guard !plan.sites.isEmpty else {
            var empty = FileEvalResult(outcomes: [], subsumed: plan.subsumedCount, cacheHits: 0, peakDisk: 0)
            empty.truncated = plan.truncatedCount
            return empty
        }

        let inlineAccepts = input.resolved.syntax?.inlineDirectives(prefix: "@al:mutate-accept") ?? []
        var finalByID: [String: AlMutantOutcome] = [:]
        var stage1ByID: [String: Stage1State] = [:]
        var runtimeCandidates: [AlMutationSite] = []
        var cacheHits = 0

        for site in plan.sites {
            if let accepted = matchAccepted(
                site: site,
                acceptFile: input.acceptFile,
                inlineAccepts: inlineAccepts,
                matchedAcceptIDs: &matchedAcceptIDs
            ) {
                finalByID[site.id] = accepted
                continue
            }
            let cacheKey = "\(storeSchemaVersion)|\(input.config.oracle.rawValue)|\(input.sourceHash)|\(site.id)"
            if let cached = store.lookup(key: cacheKey) {
                cacheHits += 1
                finalByID[site.id] = cloneCached(cached)
                continue
            }
            let s1 = runStage1(site: site, resolved: input.resolved, checked: input.checked, config: input.config)
            stage1ByID[site.id] = s1
            if let immediate = immediateVerdict(site: site, stage1: s1, oracle: input.config.oracle) {
                finalByID[site.id] = immediate
            } else {
                runtimeCandidates.append(site)
            }
        }

        let runtime = evaluateRuntimeCandidates(
            candidates: runtimeCandidates,
            input: input,
            stage1ByID: stage1ByID,
            finalByID: &finalByID
        )

        var ordered: [AlMutantOutcome] = []
        for site in plan.sites {
            if let outcome = finalByID[site.id] {
                ordered.append(outcome)
                if !outcome.fromCache && outcome.verdict != .accepted {
                    let cacheKey =
                        "\(storeSchemaVersion)|\(input.config.oracle.rawValue)|\(input.sourceHash)|\(site.id)"
                    store.record(key: cacheKey, outcome: outcome)
                }
            }
        }
        var result = FileEvalResult(
            outcomes: ordered,
            subsumed: plan.subsumedCount,
            cacheHits: cacheHits,
            peakDisk: runtime.peakDisk
        )
        result.unanalyzedReason = runtime.baselineFailure
        result.truncated = plan.truncatedCount
        return result
    }

    private static func matchAccepted(
        site: AlMutationSite,
        acceptFile: AlAcceptedMutantsFile?,
        inlineAccepts: [(line: Int, text: String)],
        matchedAcceptIDs: inout Set<String>
    ) -> AlMutantOutcome? {
        if let accepted = acceptFile?.match(site: site) {
            matchedAcceptIDs.insert(accepted.id)
            return AlMutantOutcome(site: site, verdict: .accepted, detail: accepted.reason)
        }
        if let inline = inlineAccepts.first(where: {
            abs($0.line - site.line) <= 1 && ($0.text.contains(site.rule.rawValue) || $0.text == "@al:mutate-accept")
        }) {
            return AlMutantOutcome(site: site, verdict: .accepted, detail: inline.text)
        }
        return nil
    }

    private static func cloneCached(_ cached: AlMutantOutcome) -> AlMutantOutcome {
        AlMutantOutcome(
            id: cached.id,
            filePath: cached.filePath,
            functionName: cached.functionName,
            rule: cached.rule,
            domain: cached.domain,
            tier: cached.tier,
            line: cached.line,
            column: cached.column,
            astPath: cached.astPath,
            original: cached.original,
            replacement: cached.replacement,
            description: cached.description,
            verdict: cached.verdict,
            detail: cached.detail,
            smtHash: cached.smtHash,
            elapsedMicros: 0,
            fromCache: true,
            specWeakness: cached.specWeakness
        )
    }

    private static func immediateVerdict(
        site: AlMutationSite,
        stage1: Stage1State,
        oracle: AlOracleMode
    ) -> AlMutantOutcome? {
        if let unviable = stage1.unviableDetail {
            return AlMutantOutcome(
                site: site,
                verdict: .unviable,
                detail: unviable,
                elapsedMicros: stage1.elapsedMicros
            )
        }
        if stage1.checkKilled {
            return AlMutantOutcome(
                site: site,
                verdict: .killedByCheck,
                detail: stage1.checkDetail,
                elapsedMicros: stage1.elapsedMicros
            )
        }
        if let eqHash = stage1.equivalentHash {
            return AlMutantOutcome(
                site: site,
                verdict: .provenEquivalent,
                detail: "FormalSAT proved semantic equivalence",
                smtHash: eqHash,
                elapsedMicros: stage1.elapsedMicros
            )
        }
        if oracle == .proof || site.domain == .spec {
            let v: AlMutantVerdict = stage1.proofKilled ? .killedByProof : .survived
            return AlMutantOutcome(site: site, verdict: v, elapsedMicros: stage1.elapsedMicros)
        }
        return nil
    }

    private static func evaluateRuntimeCandidates(
        candidates: [AlMutationSite],
        input: FileEvalInput,
        stage1ByID: [String: Stage1State],
        finalByID: inout [String: AlMutantOutcome]
    ) -> (peakDisk: UInt64, baselineFailure: String?) {
        guard !candidates.isEmpty else { return (0, nil) }
        let ownTests = AlSchemaRunner.countFlattenedTests(in: input.resolved) > 0
        let hosts = (ownTests ? [input.checked] : []) + input.dependentHosts.map(\.checked)
        guard !hosts.isEmpty else {
            for site in candidates {
                let s1 = stage1ByID[site.id] ?? Stage1State()
                let v: AlMutantVerdict = s1.proofKilled ? .killedByProof : .uncovered
                finalByID[site.id] = AlMutantOutcome(
                    site: site,
                    verdict: v,
                    detail: s1.proofKilled ? nil : "no tests in the module or in modules that import it",
                    elapsedMicros: s1.elapsedMicros
                )
            }
            return (0, nil)
        }

        var peakDisk: UInt64 = 0
        var baselineFailure: String?
        var offset = 0
        while offset < candidates.count {
            let end = min(offset + input.config.batchLimit, candidates.count)
            let batch = candidates[offset ..< end]
                .map { site in
                    stage1ByID[site.id]?.checkedFunction.map { site.withMutatedFunction($0) } ?? site
                }
            offset = end
            let run = runOnHosts(hosts, batch: batch, ownTests: ownTests, timeoutMs: input.config.timeoutMs)
            peakDisk = max(peakDisk, run.peakDisk)
            if let reason = run.baselineFailure {
                baselineFailure = reason
                for site in batch {
                    let s1 = stage1ByID[site.id] ?? Stage1State()
                    finalByID[site.id] = AlMutantOutcome(
                        site: site,
                        verdict: .unviable,
                        detail: "not run: \(reason)",
                        elapsedMicros: s1.elapsedMicros
                    )
                }
                continue
            }
            for site in batch {
                let s1 = stage1ByID[site.id] ?? Stage1State()
                finalByID[site.id] = combineVerdicts(
                    site: site,
                    stage1: s1,
                    runtime: run.verdicts[site.siteIndex] ?? .uncovered,
                    runtimeMicros: run.micros[site.siteIndex] ?? 0,
                    hasSpec: site.originalFunction.spec != nil
                )
            }
        }
        return (peakDisk, baselineFailure)
    }

    struct HostRun {
        var verdicts: [Int: AlSchemaRuntimeVerdict] = [:]
        var micros: [Int: UInt64] = [:]
        var peakDisk: UInt64 = 0
        var baselineFailure: String?
    }

    /// Runs a batch on every test host and keeps, per mutant, the strongest verdict: a kill by any host's tests
    /// beats a pass, which beats not run and uncovered. The target's own tests must pass unmutated; an importer
    /// whose tests fail unmutated is left out (its breakage is not the target's).
    static func runOnHosts(
        _ hosts: [CheckedModule],
        batch: [AlMutationSite],
        ownTests: Bool,
        timeoutMs: Int
    ) -> HostRun {
        var run = HostRun()
        var usable = 0
        var firstFailure: String?
        for (i, host) in hosts.enumerated() {
            let res = AlSchemaRunner.runBatch(checked: host, sites: batch, timeoutMs: timeoutMs)
            run.peakDisk = max(run.peakDisk, res.peakDiskBytes)
            guard res.baselinePassed else {
                let reason = res.baselineFailure ?? "the unmutated tests could not be run"
                if i == 0, ownTests {
                    run.baselineFailure = reason
                    return run
                }
                firstFailure = firstFailure ?? reason
                continue
            }
            usable += 1
            for site in batch {
                let v = res.verdicts[site.siteIndex] ?? .uncovered
                run.micros[site.siteIndex, default: 0] += res.elapsedMicros[site.siteIndex] ?? 0
                if strength(v) > strength(run.verdicts[site.siteIndex] ?? .uncovered) {
                    run.verdicts[site.siteIndex] = v
                }
            }
        }
        if usable == 0 { run.baselineFailure = firstFailure }
        return run
    }

    private static func strength(_ v: AlSchemaRuntimeVerdict) -> Int {
        switch v {
            case .failed, .crashed, .timeout: 3
            case .passed: 2
            case .notRun: 1
            case .uncovered: 0
        }
    }

    static func runStage1(
        site: AlMutationSite,
        resolved: ModuleFile,
        checked: CheckedModule,
        config: AlMutationRunConfig
    ) -> Stage1State {
        let t0 = Date()
        var state = Stage1State()
        let mutatedMod = buildMutatedModule(site: site, in: resolved)
        let mutChecked = Checker.check(mutatedMod)
        state.checkedFunction = checkedFunction(of: site, in: mutChecked.module)

        if !mutChecked.isValid {
            // Only a rejection by a safety rule is a kill; any plain type error means the mutant is ill-formed.
            let diags = mutChecked.diagnostics
            let msg = diags.first?.message ?? "static check failed"
            if diags.allSatisfy(isSafetyDiagnostic) {
                state.checkKilled = true
                state.checkDetail = msg
            } else {
                state.unviableDetail = (diags.first { !isSafetyDiagnostic($0) })?.message ?? msg
            }
            state.elapsedMicros = UInt64(max(0, Date().timeIntervalSince(t0) * 1_000_000.0))
            return state
        }

        if site.domain == .security, site.originalFunction.spec?.effects.contains(.constantTime) == true {
            if let first = ConstantTimeIRAuditor.audit(checked: mutChecked).first {
                state.checkKilled = true
                state.checkDetail = "CT IR violation: \(first.reason)"
                state.elapsedMicros = UInt64(max(0, Date().timeIntervalSince(t0) * 1_000_000.0))
                return state
            }
            if site.rule == .replaceConstantTimeSelect {
                let origIR = LLVMEmitter.emit(checked)
                let mutIR = LLVMEmitter.emit(mutChecked)
                let origCTCount =
                    (origIR.components(separatedBy: "csel ").count - 1)
                    + (origIR.components(separatedBy: "cmovne ").count - 1)
                let mutCTCount =
                    (mutIR.components(separatedBy: "csel ").count - 1)
                    + (mutIR.components(separatedBy: "cmovne ").count - 1)
                if mutCTCount < origCTCount {
                    state.checkKilled = true
                    state.checkDetail = "CT security oracle: lost optimizer-proof csel/cmovne inline asm barrier"
                    state.elapsedMicros = UInt64(max(0, Date().timeIntervalSince(t0) * 1_000_000.0))
                    return state
                }
            }
        }

        if config.oracle == .proof || config.oracle == .both {
            if let spec = site.mutatedFunction.spec, !spec.ensures.isEmpty || resolved.policy >= .proven {
                // AL-SEC-41: Count ONLY concrete `.counterexampleFound` as `.killedByProof` — never `.deferred`/`.solverError`!
                if let receipt = Verifier.verifySingle(functionNamed: site.functionName, in: mutChecked),
                    case .counterexampleFound = receipt.status
                {
                    state.proofKilled = true
                }
            }
        }

        if config.proveEquivalence, !state.proofKilled {
            if case .provenEquivalent(let hash) = AlEquivalenceProver.checkEquivalence(
                site: site,
                in: resolved,
                checked: checked
            ) {
                state.equivalentHash = hash
            }
        }

        state.elapsedMicros = UInt64(max(0, Date().timeIntervalSince(t0) * 1_000_000.0))
        return state
    }

    private static func combineVerdicts(
        site: AlMutationSite,
        stage1: Stage1State,
        runtime: AlSchemaRuntimeVerdict,
        runtimeMicros: UInt64,
        hasSpec: Bool
    ) -> AlMutantOutcome {
        let totalUs = stage1.elapsedMicros + runtimeMicros
        switch runtime {
            case .timeout:
                return AlMutantOutcome(
                    site: site,
                    verdict: .killedByTimeout,
                    detail: "exceeded runtime timeout (process group killed)",
                    elapsedMicros: totalUs
                )
            case .failed(let detail):
                let v: AlMutantVerdict = stage1.proofKilled ? .killedByBoth : .killedByTest
                return AlMutantOutcome(
                    site: site,
                    verdict: v,
                    detail: detail,
                    elapsedMicros: totalUs,
                    specWeakness: !stage1.proofKilled && hasSpec
                )
            case .crashed(let sig):
                let v: AlMutantVerdict = stage1.proofKilled ? .killedByBoth : .killedByTest
                return AlMutantOutcome(
                    site: site,
                    verdict: v,
                    detail: "trapped/crashed with signal \(sig)",
                    elapsedMicros: totalUs,
                    specWeakness: !stage1.proofKilled && hasSpec
                )
            case .passed:
                let v: AlMutantVerdict = stage1.proofKilled ? .killedByProof : .survived
                return AlMutantOutcome(site: site, verdict: v, elapsedMicros: totalUs)
            case .notRun:
                return AlMutantOutcome(
                    site: site,
                    verdict: .unviable,
                    detail: "not run: the test runner reached its overall deadline",
                    elapsedMicros: totalUs
                )
            case .uncovered:
                let v: AlMutantVerdict = stage1.proofKilled ? .killedByProof : .uncovered
                return AlMutantOutcome(
                    site: site,
                    verdict: v,
                    detail: stage1.proofKilled ? nil : "never reached by any test",
                    elapsedMicros: totalUs
                )
        }
    }

    /// Rule-coded safety diagnostics, or the checker's linearity / secrecy / effect / isolation errors.
    static func isSafetyDiagnostic(_ diag: CheckDiagnostic) -> Bool {
        if let code = diag.code { return safetyCodes.contains(code) }
        let lower = diag.message.lowercased()
        return safetyPhrases.contains { lower.contains($0) }
    }

    private static let safetyCodes: Set<String> = ["heap-ownership", "span-escape", "linear-branch"]

    private static let safetyPhrases = [
        "linear value", "linear synchronization handle", "'secret'", "secret value", "timing side-channel",
        "constant_time", "no_alloc", "no_recursion", "'sealed'", "exclusivity", "'untrusted'", "declassify"
    ]

    /// The declaration of `site`'s function in a checked (desugared) module: same name, at the same index when the
    /// checker kept the order, otherwise the first declaration of that name.
    static func checkedFunction(of site: AlMutationSite, in module: ModuleFile) -> FunctionDecl? {
        let parts = site.functionName.split(separator: ".", maxSplits: 1).map(String.init)
        let owner = parts.count == 2 ? parts[0] : nil
        let name = parts.last ?? site.functionName
        let indices = [site.declIndex] + Array(module.declarations.indices)
        for i in indices where i < module.declarations.count {
            switch module.declarations[i] {
                case .function(let fn) where owner == nil && fn.name == name:
                    return fn
                case .structDecl(let sd) where sd.name == owner:
                    if let m = sd.methods.first(where: { $0.name == name }) { return m }
                case .enumDecl(let ed) where ed.name == owner:
                    if let m = ed.methods.first(where: { $0.name == name }) { return m }
                default:
                    continue
            }
        }
        return nil
    }

    private static func buildMutatedModule(site: AlMutationSite, in resolved: ModuleFile) -> ModuleFile {
        var decls = resolved.declarations
        guard site.declIndex < decls.count else { return resolved }
        switch decls[site.declIndex] {
            case .function:
                decls[site.declIndex] = .function(site.mutatedFunction)
            case .structDecl(let sd):
                if let mIdx = site.methodIndex, mIdx < sd.methods.count {
                    var methods = sd.methods
                    methods[mIdx] = site.mutatedFunction
                    decls[site.declIndex] = .structDecl(sd.replacingMethods(methods))
                }
            case .enumDecl(let ed):
                if let mIdx = site.methodIndex, mIdx < ed.methods.count {
                    var methods = ed.methods
                    methods[mIdx] = site.mutatedFunction
                    decls[site.declIndex] = .enumDecl(ed.replacingMethods(methods))
                }
            default:
                break
        }
        return ModuleFile(
            policy: resolved.policy,
            isSeam: resolved.isSeam,
            name: resolved.name,
            imports: resolved.imports,
            declarations: decls,
            syntax: resolved.syntax,
            localDeclStartIndex: resolved.localDeclStartIndex
        )
    }
}
