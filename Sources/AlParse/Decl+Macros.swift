/// Attribute or attached/freestanding macro invocation (`@Observable`, `@Observable(.notifying)`,
/// `@Clamped(min: 0, max: 100)`, `@dynamicMemberLookup`, `@resultBuilder`).
public struct AttributeDecl: Sendable, Equatable {
    public let name: String
    public let args: [CallArg]

    public init(name: String, args: [CallArg] = []) {
        self.name = name
        self.args = args
    }
}

/// Pure declarative Tier-0 macro definition (`macro doubleSum(a, b) = ((a +% b) *% 2)`).
public struct MacroDecl: Sendable, Equatable {
    public let visibility: Visibility
    public let name: String
    public let params: [String]
    public let body: Expr

    public init(visibility: Visibility = .internal, name: String, params: [String], body: Expr) {
        self.visibility = visibility
        self.name = name
        self.params = params
        self.body = body
    }
}
