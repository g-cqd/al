/// Effect row entries declared inside `spec { effects ... }`.
public enum EffectName: Sendable, Equatable, Hashable, CustomStringConvertible {
    case total
    case constantTime
    case alloc
    case noAlloc
    case noRecursion
    case div
    case trap
    case async
    case unsafe
    case throwsError(String)
    case io(String)

    public var description: String {
        switch self {
            case .total: return "total"
            case .constantTime: return "constant_time"
            case .alloc: return "alloc"
            case .noAlloc: return "no_alloc"
            case .noRecursion: return "no_recursion"
            case .div: return "div"
            case .trap: return "trap"
            case .async: return "async"
            case .unsafe: return "unsafe"
            case .throwsError(let e): return "throws(\(e))"
            case .io(let cap): return "io<\(cap)>"
        }
    }
}

/// Formal specification clauses attached to a declaration.
public struct SpecBlock: Sendable, Equatable {
    public let effects: [EffectName]
    public let requires: [Expr]
    public let ensures: [Expr]
    public let invariants: [Expr]
    public let limits: [Expr]
    public let proves: [Expr]

    public init(
        effects: [EffectName],
        requires: [Expr],
        ensures: [Expr],
        invariants: [Expr],
        limits: [Expr],
        proves: [Expr]
    ) {
        self.effects = effects
        self.requires = requires
        self.ensures = ensures
        self.invariants = invariants
        self.limits = limits
        self.proves = proves
    }
}
