/// Mutation operator domain separating logic, security/constant-time, memory/real-time, and spec non-vacuity checks.
public enum AlMutationDomain: String, Codable, CaseIterable, Sendable, Hashable {
    case logic
    case security
    case memory
    case spec
}

/// Litmus-compatible mutation operator evidence tier (each tier includes the ones before it).
public enum AlMutateTier: String, Codable, CaseIterable, Sendable, Comparable {
    /// Conditions, ternaries, and logical connectives.
    case stable
    /// Adds relational, boolean-literal, arithmetic, negation, and constant-time operators (default).
    case standard
    /// Adds bitwise, constant-boundary, unary-minus, defer, wrapping, range, and spec operators.
    case experimental

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// Static cross-operator subsumption mode (Just et al. ISSTA 2012; Ammann–Delamaro–Offutt ICST 2014; Litmus).
public enum AlSubsumptionMode: String, Codable, CaseIterable, Sendable {
    case none
    case minimal
}

/// Execution oracle selection for `al mutate run`.
public enum AlOracleMode: String, Codable, CaseIterable, Sendable {
    case proof
    case test
    case both
}

/// Persistent Litmus-compatible rule identifiers for `al` AST mutation operators.
public enum AlMutateRule: String, Codable, CaseIterable, Sendable, Hashable {
    // Logic / stable
    case negateCondition = "negate-condition"
    case swapTernary = "swap-ternary"
    case replaceLogical = "replace-logical"
    // Logic / standard
    case replaceRelational = "replace-relational"
    case flipBoolean = "flip-boolean"
    case replaceArithmetic = "replace-arithmetic"
    case removeNegation = "remove-negation"
    // Logic / experimental
    case replaceBitwise = "replace-bitwise"
    case returnBoundary = "return-boundary"
    case removeUnaryMinus = "remove-unary-minus"
    // Memory / real-time domain
    case removeDefer = "remove-defer"
    case replaceWrappingArithmetic = "replace-wrapping-arithmetic"
    case replaceRange = "replace-range"
    // Security / constant-time domain
    case replaceConstantTimeSelect = "replace-ct-select"
    case dropConstantTimeEffect = "drop-constant-time"
    // Spec non-vacuity domain
    case dropEnsuresClause = "drop-ensures"

    public var tier: AlMutateTier {
        switch self {
            case .negateCondition, .swapTernary, .replaceLogical:
                return .stable
            case .replaceRelational, .flipBoolean, .replaceArithmetic, .removeNegation,
                .replaceConstantTimeSelect:
                return .standard
            case .replaceBitwise, .returnBoundary, .removeUnaryMinus, .removeDefer,
                .replaceWrappingArithmetic, .replaceRange, .dropConstantTimeEffect, .dropEnsuresClause:
                return .experimental
        }
    }

    public var domain: AlMutationDomain {
        switch self {
            case .negateCondition, .swapTernary, .replaceLogical, .replaceRelational,
                .flipBoolean, .replaceArithmetic, .removeNegation, .replaceBitwise,
                .returnBoundary, .removeUnaryMinus:
                return .logic
            case .removeDefer, .replaceWrappingArithmetic, .replaceRange:
                return .memory
            case .replaceConstantTimeSelect, .dropConstantTimeEffect:
                return .security
            case .dropEnsuresClause:
                return .spec
        }
    }
}

/// Dual-oracle mutation verdict separating formal proof kills, static safety kills, runtime test kills,
/// machine-checked SMT equivalence, timeouts, and gaps.
public enum AlMutantVerdict: String, Codable, CaseIterable, Sendable, Equatable {
    /// Rejected by BOTH `FormalSAT` proof oracle AND native runtime tests (highest assurance).
    case killedByBoth = "killed_by_both"
    /// Rejected by `FormalSAT` proof oracle alone.
    case killedByProof = "killed_by_proof"
    /// Rejected by `AlCheck` static safety/linearity/secrecy/effect rules (counts as KILLED).
    case killedByCheck = "killed_by_check"
    /// Survived `FormalSAT` (spec too weak or absent), caught by native runtime tests.
    case killedByTest = "killed_by_test"
    /// Exceeded per-mutant execution timeout (e.g. infinite loop); child process group killed.
    case killedByTimeout = "killed_by_timeout"
    /// `FormalSAT` proved `∀ inputs: requires(inputs) => orig(inputs) == mutated(inputs)` (excluded from denominator).
    case provenEquivalent = "proven_equivalent"
    /// Explicitly accepted via `.al-mutate-accepted.json` or inline `// @al:mutate-accept` (excluded from denominator).
    case accepted
    /// Passed BOTH formal verification and all executed runtime tests — genuine assurance gap!
    case survived
    /// Never executed by any test in sequential baseline coverage pass.
    case uncovered
    /// Unrelated parse/type/compile error preventing execution (excluded from denominator).
    case unviable

    public var isKilled: Bool {
        switch self {
            case .killedByBoth, .killedByProof, .killedByCheck, .killedByTest, .killedByTimeout:
                return true
            case .provenEquivalent, .accepted, .survived, .uncovered, .unviable:
                return false
        }
    }

    public var isCountedInDenominator: Bool {
        switch self {
            case .killedByBoth, .killedByProof, .killedByCheck, .killedByTest, .killedByTimeout,
                .survived, .uncovered:
                return true
            case .provenEquivalent, .accepted, .unviable:
                return false
        }
    }
}
