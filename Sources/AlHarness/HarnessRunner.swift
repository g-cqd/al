internal import Foundation

/// Execution context shared with every `CheckProvider`.
public struct HarnessContext: Sendable {
    public let rootDir: String
    public let profile: HarnessProfile
    public let timeoutSeconds: Int
    public let host: HostTelemetry
    public let alBinaryPath: String?

    public init(
        rootDir: String,
        profile: HarnessProfile,
        timeoutSeconds: Int,
        host: HostTelemetry,
        alBinaryPath: String? = nil
    ) {
        self.rootDir = rootDir
        self.profile = profile
        self.timeoutSeconds = timeoutSeconds
        self.host = host
        self.alBinaryPath = alBinaryPath
    }
}

/// Pluggable axis evaluator conforming to the 6-axis generic checker matrix.
public protocol CheckProvider: Sendable {
    var axis: HarnessAxis { get }
    var name: String { get }
    func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict]
}

/// Orchestrates declarative objective evaluation across enabled axes, profiles, and targets.
public struct HarnessRunner: Sendable {
    public let providers: [any CheckProvider]

    public init(providers: [any CheckProvider]) {
        self.providers = providers
    }

    public static func defaultProviders() -> [any CheckProvider] {
        [
            LanguageIntegrityProvider(),
            ProofQualityProvider(),
            DifferentialOracleProvider(),
            MemorySafetyProvider(),
            SecurityHardeningProvider(),
            PerformanceProvider(),
            EfficiencyProvider()
        ]
    }

    public func run(
        manifest: HarnessManifest,
        rootDir: String,
        profile: HarnessProfile,
        axisFilter: Set<HarnessAxis>? = nil,
        baseline: HarnessReport? = nil,
        alBinaryPath: String? = nil
    ) -> HarnessReport {
        let start = ContinuousClock.now
        let host = HarnessAtomicIO.captureHostTelemetry()
        let ctx = HarnessContext(
            rootDir: rootDir,
            profile: profile,
            timeoutSeconds: manifest.timeoutSeconds,
            host: host,
            alBinaryPath: alBinaryPath
        )

        var verdicts: [CheckVerdict] = []
        for target in manifest.targets where target.profiles.contains(profile) {
            let activeAxes = Set(target.axes).intersection(axisFilter ?? Set(HarnessAxis.allCases))
            for provider in providers where activeAxes.contains(provider.axis) {
                verdicts.append(contentsOf: provider.run(target: target, context: ctx))
            }
        }

        let deltas: [BaselineDelta]
        if let baseline {
            let tol = manifest.targets.map(\.thresholds.maxP99RegressionRatio).min() ?? 0.15
            deltas = HarnessReport.diff(baseline: baseline, current: verdicts, toleranceRatio: tol)
        } else {
            deltas = []
        }

        let elapsed = start.duration(to: ContinuousClock.now)
        let ms = Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1e15
        return HarnessReport(
            schemaVersion: manifest.schemaVersion,
            manifestName: manifest.name,
            profile: profile,
            host: host,
            verdicts: verdicts,
            baselineDeltas: deltas,
            totalDurationMs: ms
        )
    }
}
