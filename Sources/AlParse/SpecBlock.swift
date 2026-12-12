/// Effect row entries declared inside `spec { effects ... }`.
public enum EffectName: Sendable, Equatable, Hashable {
    case total
    case constantTime
    case alloc
    case div
    case trap
    case async
    case unsafe
    case throwsError(String)
    case io(String)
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
