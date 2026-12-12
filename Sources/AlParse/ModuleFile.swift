/// Module-wide verification policy (`draft` < `safe` default < `proven` < `sealed`).
public enum SafetyPolicy: Int, Sendable, Equatable, Comparable {
    case draft = 0
    case safe = 1
    case proven = 2
    case sealed = 3

    public static func < (lhs: SafetyPolicy, rhs: SafetyPolicy) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Hardware or WebAssembly specialization target attached via `target(...)`.
public enum TargetArch: String, Sendable, Equatable {
    case scalar
    case neon
    case avx2
    case avx512
    case sve2
    case amx
    case metal
    case wasm128
}

/// Top-level parsed `al` source file.
public struct ModuleFile: Sendable, Equatable {
    public let policy: SafetyPolicy
    public let isSeam: Bool
    public let name: [String]
    public let declarations: [Decl]

    public init(policy: SafetyPolicy, isSeam: Bool, name: [String], declarations: [Decl]) {
        self.policy = policy
        self.isSeam = isSeam
        self.name = name
        self.declarations = declarations
    }
}
