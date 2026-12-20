/// Attribute or attached/freestanding macro invocation (`@Observable`, `@Observable(.notifying)`,
/// `@Clamped<i64>(min: 0, max: 100)`, `@dynamicMemberLookup`, `@resultBuilder`).
public struct AttributeDecl: Sendable, Equatable {
    public let name: String
    public let genericArgs: [TypeExpr]
    public let args: [CallArg]

    public init(name: String, genericArgs: [TypeExpr] = [], args: [CallArg] = []) {
        self.name = name
        self.genericArgs = genericArgs
        self.args = args
    }
}

/// Pure declarative Tier-0 macro definition (`macro doubleSum(a, b) = ((a +% b) *% 2)`)
/// OR Tier-1 procedural pure-`al` macro (`macro fun ctPow(_ base: i64, _ exp: i64) -> i64 { ... }`).
public struct MacroDecl: Sendable, Equatable {
    public let visibility: Visibility
    public let name: String
    public let params: [String]
    public let body: Expr
    public let proceduralFunction: FunctionDecl?

    public init(
        visibility: Visibility = .internal,
        name: String,
        params: [String],
        body: Expr,
        proceduralFunction: FunctionDecl? = nil
    ) {
        self.visibility = visibility
        self.name = name
        self.params = params
        self.body = body
        self.proceduralFunction = proceduralFunction
    }
}
