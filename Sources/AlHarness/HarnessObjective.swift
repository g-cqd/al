internal import AemiJSON
internal import AlParse
internal import Foundation

/// Typed error for harness manifest parsing, I/O, or execution configuration.
public struct HarnessError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// The six orthogonal assurance axes evaluated by `al-harness`.
public enum HarnessAxis: String, Codable, CaseIterable, Sendable, Comparable {
    case language = "A"
    case proof = "B"
    case safety = "C"
    case security = "D"
    case performance = "E"
    case efficiency = "F"

    public var title: String {
        switch self {
            case .language: return "Language & Front-End Integrity"
            case .proof: return "Correctness & Formal Proof Quality"
            case .safety: return "Memory Safety, Linearity & Concurrency"
            case .security: return "Security & Side-Channel Hardening"
            case .performance: return "Performance & Tail Latency"
            case .efficiency: return "Efficiency (Memory, Size, Compile Time, FDs)"
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Execution speed / depth profile (`fast` targets <= 30 s local pre-push; `full` targets CI/release).
public enum HarnessProfile: String, Codable, CaseIterable, Sendable {
    case fast
    case full
}

/// SOTA numeric floors and ceilings attached to a target in `harness.toml`.
public struct HarnessThresholds: Codable, Sendable, Equatable {
    public let minPolicy: String
    public let minMutationKillPercent: Double
    public let minSpecMutationKillPercent: Double
    public let maxSolverStepsPerFn: Int
    public let maxUnsafeSites: Int
    public let maxUnsafePerKloc: Double
    public let maxNativeImports: Int
    public let maxCtWelchT: Double
    public let maxCompileMs: Double
    public let minCompileKlocPerSec: Double
    public let maxBinaryBytes: Int
    public let maxRssBytes: Int
    public let maxP99RegressionRatio: Double
    public let maxTailAmplification: Double
    public let maxLoadRatio: Double
    public let maxOptDeclines: Int
    public let allowLoadNoiseOverride: Bool
    public let requireReproducibleBuild: Bool

    public init(
        minPolicy: String = "safe",
        minMutationKillPercent: Double = 80.0,
        minSpecMutationKillPercent: Double = 50.0,
        maxSolverStepsPerFn: Int = 500_000,
        maxUnsafeSites: Int = 0,
        maxUnsafePerKloc: Double = 0.0,
        maxNativeImports: Int = 0,
        maxCtWelchT: Double = 10.0,
        maxCompileMs: Double = 30_000.0,
        minCompileKlocPerSec: Double = 1.0,
        maxBinaryBytes: Int = 2_097_152,
        maxRssBytes: Int = 268_435_456,
        maxP99RegressionRatio: Double = 0.15,
        maxTailAmplification: Double = 5.0,
        maxLoadRatio: Double = 1.0,
        maxOptDeclines: Int = 100,
        allowLoadNoiseOverride: Bool = false,
        requireReproducibleBuild: Bool = true
    ) {
        self.minPolicy = minPolicy
        self.minMutationKillPercent = minMutationKillPercent
        self.minSpecMutationKillPercent = minSpecMutationKillPercent
        self.maxSolverStepsPerFn = maxSolverStepsPerFn
        self.maxUnsafeSites = maxUnsafeSites
        self.maxUnsafePerKloc = maxUnsafePerKloc
        self.maxNativeImports = maxNativeImports
        self.maxCtWelchT = maxCtWelchT
        self.maxCompileMs = maxCompileMs
        self.minCompileKlocPerSec = minCompileKlocPerSec
        self.maxBinaryBytes = maxBinaryBytes
        self.maxRssBytes = maxRssBytes
        self.maxP99RegressionRatio = maxP99RegressionRatio
        self.maxTailAmplification = maxTailAmplification
        self.maxLoadRatio = maxLoadRatio
        self.maxOptDeclines = maxOptDeclines
        self.allowLoadNoiseOverride = allowLoadNoiseOverride
        self.requireReproducibleBuild = requireReproducibleBuild
    }
}

/// One declarative objective target in `harness.toml` / `objectives.json`.
public struct HarnessTargetSpec: Codable, Sendable, Equatable {
    public let id: String
    public let paths: [String]
    public let axes: [HarnessAxis]
    public let profiles: [HarnessProfile]
    public let unsafeAllowlist: [String]
    public let thresholds: HarnessThresholds

    public init(
        id: String,
        paths: [String],
        axes: [HarnessAxis] = HarnessAxis.allCases,
        profiles: [HarnessProfile] = [.fast, .full],
        unsafeAllowlist: [String] = [],
        thresholds: HarnessThresholds = HarnessThresholds()
    ) {
        self.id = id
        self.paths = paths
        self.axes = axes
        self.profiles = profiles
        self.unsafeAllowlist = unsafeAllowlist
        self.thresholds = thresholds
    }
}

/// Top-level declarative objective manifest loaded from `harness.toml` or `objectives.json`.
public struct HarnessManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let name: String
    public let timeoutSeconds: Int
    public let baselinePath: String?
    public let targets: [HarnessTargetSpec]

    public init(
        schemaVersion: Int = 1,
        name: String,
        timeoutSeconds: Int = 60,
        baselinePath: String? = nil,
        targets: [HarnessTargetSpec]
    ) {
        self.schemaVersion = schemaVersion
        self.name = name
        self.timeoutSeconds = timeoutSeconds
        self.baselinePath = baselinePath
        self.targets = targets
    }

    public static func load(fromPath path: String) throws(HarnessError) -> HarnessManifest {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            throw HarnessError("unable to read harness manifest at '\(path)'")
        }
        if path.hasSuffix(".json") {
            do {
                return try AemiJSON.JSONDecoder().decode(HarnessManifest.self, from: data)
            } catch {
                throw HarnessError("invalid JSON objective manifest '\(path)': \(error)")
            }
        }
        return try parseTOML(String(decoding: data, as: UTF8.self))
    }
}
