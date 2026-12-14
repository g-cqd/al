public import AlCheck
public import AlParse
internal import AlVerify
internal import Foundation

/// Complete execution options for `AlMutationEngine.run(...)`.
public struct AlMutationRunConfig: Sendable {
    public let oracle: AlOracleMode
    public let planOptions: AlPlanOptions
    public let proveEquivalence: Bool
    public let batchLimit: Int
    public let timeoutMs: Int
    public let storePath: String?
    public let acceptedPath: String?
    public let diffBase: String?
    /// Also run the tests of package modules that import the target (`--no-dependent-tests` turns this off).
    public let dependentTests: Bool

    public init(
        oracle: AlOracleMode = .both,
        planOptions: AlPlanOptions = AlPlanOptions(),
        proveEquivalence: Bool = true,
        batchLimit: Int = 256,
        timeoutMs: Int = 30_000,
        storePath: String? = nil,
        acceptedPath: String? = nil,
        diffBase: String? = nil,
        dependentTests: Bool = true
    ) {
        self.dependentTests = dependentTests
        self.oracle = oracle
        self.planOptions = planOptions
        self.proveEquivalence = proveEquivalence
        self.batchLimit = max(1, min(batchLimit, 256))
        self.timeoutMs = max(200, timeoutMs)
        self.storePath = storePath
        self.acceptedPath = acceptedPath
        self.diffBase = diffBase
    }
}

/// Complete, JSON-serializable result of an `al mutate run` session.
/// A target file that could not be mutation-tested, and why. Any such file fails the quality gate.
public struct AlUnanalyzedFile: Error, Sendable, Equatable, Codable {
    public let path: String
    public let reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct AlMutationRunReport: Sendable, Equatable, Codable {
    public let schemaVersion: String
    public let oracle: AlOracleMode
    public let tier: AlMutateTier
    public let domains: [AlMutationDomain]
    public let subsumption: AlSubsumptionMode
    public let files: [String]
    public let outcomes: [AlMutantOutcome]
    public let subsumedCount: Int
    public let staleAcceptances: [String]
    public let cacheHits: Int
    public let peakTempDiskBytes: UInt64
    public let elapsedMillis: UInt64
    /// Files that were requested but not analyzed (optional so reports written before this field still decode).
    public var unanalyzed: [AlUnanalyzedFile]? = nil
    /// Mutants not planned because a function exceeded `--max-per-function` (optional for older reports).
    public var truncatedCount: Int? = nil

    public init(
        schemaVersion: String,
        oracle: AlOracleMode,
        tier: AlMutateTier,
        domains: [AlMutationDomain],
        subsumption: AlSubsumptionMode,
        files: [String],
        outcomes: [AlMutantOutcome],
        subsumedCount: Int,
        staleAcceptances: [String],
        cacheHits: Int,
        peakTempDiskBytes: UInt64,
        elapsedMillis: UInt64
    ) {
        self.schemaVersion = schemaVersion
        self.oracle = oracle
        self.tier = tier
        self.domains = domains
        self.subsumption = subsumption
        self.files = files
        self.outcomes = outcomes
        self.subsumedCount = subsumedCount
        self.staleAcceptances = staleAcceptances
        self.cacheHits = cacheHits
        self.peakTempDiskBytes = peakTempDiskBytes
        self.elapsedMillis = elapsedMillis
    }

    public var totalMutants: Int { outcomes.count }
    public var countedMutants: Int { outcomes.filter { $0.verdict.isCountedInDenominator }.count }
    public var killedMutants: Int { outcomes.filter { $0.verdict.isKilled }.count }
    public var survivedMutants: Int { outcomes.filter { $0.verdict == .survived }.count }
    public var uncoveredMutants: Int { outcomes.filter { $0.verdict == .uncovered }.count }
    public var equivalentMutants: Int { outcomes.filter { $0.verdict == .provenEquivalent }.count }
    public var acceptedMutants: Int { outcomes.filter { $0.verdict == .accepted }.count }
    public var specWeaknessCount: Int { outcomes.filter(\.specWeakness).count }

    public var mutationScorePercent: Double {
        countedMutants == 0 ? 100.0 : Double(killedMutants) * 100.0 / Double(countedMutants)
    }

    public var proofScorePercent: Double {
        let proofDenom = countedMutants
        guard proofDenom > 0 else { return 100.0 }
        let proofKilled =
            outcomes.filter {
                $0.verdict == .killedByBoth || $0.verdict == .killedByProof || $0.verdict == .killedByCheck
            }
            .count
        return Double(proofKilled) * 100.0 / Double(proofDenom)
    }

    public func count(of verdict: AlMutantVerdict) -> Int {
        outcomes.filter { $0.verdict == verdict }.count
    }
}

/// 3-Stage Zero-Bloat Dual-Oracle Mutation Engine (`AlMutate`).
public enum AlMutationEngine {
    public static let storeSchemaVersion = "al-mutate-v1|\(ProofCache.schemaVersion)"

    public static func run(
        filePaths: [String],
        config: AlMutationRunConfig = AlMutationRunConfig()
    ) -> AlMutationRunReport {
        let startTime = Date()
        let sortedFiles = filePaths.sorted()
        var store = config.storePath.map { AlMutationStore.load(from: $0) } ?? AlMutationStore()
        let acceptFile = config.acceptedPath.map { AlAcceptedMutantsFile.load(from: $0) }
        var matchedAcceptanceIDs: Set<String> = []

        var allOutcomes: [AlMutantOutcome] = []
        var totalSubsumed = 0
        var totalTruncated = 0
        var cacheHits = 0
        var peakDisk: UInt64 = 0

        var unanalyzed: [AlUnanalyzedFile] = []
        for path in sortedFiles {
            let module: LoadedModule
            do {
                module = try loadModule(path: path)
            } catch {
                unanalyzed.append(error)
                continue
            }
            let input = fileInput(path: path, module: module, config: config, acceptFile: acceptFile)
            let fileResult = evaluateModule(input: input, store: &store, matchedAcceptIDs: &matchedAcceptanceIDs)
            allOutcomes.append(contentsOf: fileResult.outcomes)
            if let reason = fileResult.unanalyzedReason {
                unanalyzed.append(AlUnanalyzedFile(path: path, reason: reason))
            }
            totalSubsumed += fileResult.subsumed
            totalTruncated += fileResult.truncated
            cacheHits += fileResult.cacheHits
            peakDisk = max(peakDisk, fileResult.peakDisk)
        }

        if let storePath = config.storePath {
            try? store.save(to: storePath)
        }

        let staleAccepts: [String] =
            acceptFile?.entries
            .filter { entry in
                sortedFiles.contains(entry.anchor.filePath) && !matchedAcceptanceIDs.contains(entry.id)
            }
            .map(\.id) ?? []

        let elapsedMs = UInt64(max(0, Date().timeIntervalSince(startTime) * 1000.0))
        var report = AlMutationRunReport(
            schemaVersion: storeSchemaVersion,
            oracle: config.oracle,
            tier: config.planOptions.tier,
            domains: config.planOptions.domains.sorted { $0.rawValue < $1.rawValue },
            subsumption: config.planOptions.subsumption,
            files: sortedFiles,
            outcomes: allOutcomes,
            subsumedCount: totalSubsumed,
            staleAcceptances: staleAccepts,
            cacheHits: cacheHits,
            peakTempDiskBytes: peakDisk,
            elapsedMillis: elapsedMs
        )
        report.unanalyzed = unanalyzed
        report.truncatedCount = totalTruncated
        return report
    }

    public struct LoadedModule: Sendable {
        public let source: String
        public let resolved: ModuleFile
        public let checked: CheckedModule
    }

    /// The evaluation input of one target: its plan options (narrowed to the diff when `--diff-base` is set), its
    /// dependent test hosts, and a cache key covering the target and every host's source.
    static func fileInput(
        path: String,
        module: LoadedModule,
        config: AlMutationRunConfig,
        acceptFile: AlAcceptedMutantsFile?
    ) -> FileEvalInput {
        let (source, resolved, checked) = (module.source, module.resolved, module.checked)
        let changedLines = config.diffBase.flatMap { AlGitDiffScope.changedLines(for: path, diffBase: $0) }
        let fileOpts = AlPlanOptions(
            tier: config.planOptions.tier,
            domains: config.planOptions.domains,
            allowedRules: config.planOptions.allowedRules,
            subsumption: config.planOptions.subsumption,
            maxMutantsPerFunction: config.planOptions.maxMutantsPerFunction,
            functionFilter: config.planOptions.functionFilter,
            onlyID: config.planOptions.onlyID,
            changedLines: changedLines ?? config.planOptions.changedLines
        )

        let dependents =
            config.dependentTests
            ? AlTestHosts.load(
                AlTestHosts.dependents(ofModule: resolved.name.joined(separator: "."), targetPath: path)
            )
            .hosts : []
        let hostHashes = dependents.map { "\($0.path)=\($0.sourceHash)" }.joined(separator: "|")
        return FileEvalInput(
            resolved: resolved,
            checked: checked,
            filePath: path,
            sourceHash: AlMutationSite.fnv1a64Hex(source + "\u{0}" + hostHashes),
            dependentHosts: dependents,
            planOptions: fileOpts,
            config: config,
            acceptFile: acceptFile
        )
    }

    /// Reads, parses, resolves and type-checks a target file; any failure is reported, never skipped.
    public static func loadModule(path: String) throws(AlUnanalyzedFile) -> LoadedModule {
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
            throw AlUnanalyzedFile(path: path, reason: "cannot be read")
        }
        let parsed: ModuleFile
        do {
            parsed = try Parser.parse(source)
        } catch {
            throw AlUnanalyzedFile(path: path, reason: "does not parse: \(error.message)")
        }
        let (resolved, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: path)
        if let first = importDiags.first {
            throw AlUnanalyzedFile(path: path, reason: "import error: \(first.message)")
        }
        let checked = Checker.check(resolved)
        if let first = checked.diagnostics.first {
            throw AlUnanalyzedFile(path: path, reason: "does not type-check: \(first.message)")
        }
        return LoadedModule(source: source, resolved: resolved, checked: checked)
    }

    public static func runOnModule(
        _ module: ModuleFile,
        filePath: String = "<memory>",
        config: AlMutationRunConfig = AlMutationRunConfig()
    ) -> AlMutationRunReport {
        let startTime = Date()
        let checked = Checker.check(module)
        var store = AlMutationStore()
        var matched: Set<String> = []
        let input = FileEvalInput(
            resolved: module,
            checked: checked,
            filePath: filePath,
            sourceHash: AlMutationSite.fnv1a64Hex("\(module.name.joined(separator: "."))|\(module.declarations.count)"),
            dependentHosts: [],
            planOptions: config.planOptions,
            config: config,
            acceptFile: nil
        )
        let res = evaluateModule(input: input, store: &store, matchedAcceptIDs: &matched)
        let elapsedMs = UInt64(max(0, Date().timeIntervalSince(startTime) * 1000.0))
        return AlMutationRunReport(
            schemaVersion: storeSchemaVersion,
            oracle: config.oracle,
            tier: config.planOptions.tier,
            domains: config.planOptions.domains.sorted { $0.rawValue < $1.rawValue },
            subsumption: config.planOptions.subsumption,
            files: [filePath],
            outcomes: res.outcomes,
            subsumedCount: res.subsumed,
            staleAcceptances: [],
            cacheHits: 0,
            peakTempDiskBytes: res.peakDisk,
            elapsedMillis: elapsedMs
        )
    }
}
