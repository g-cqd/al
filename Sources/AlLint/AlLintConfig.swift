/// Metric thresholds enforced on `.al` source files by ``AlLinter``.
public struct AlLintConfig: Sendable, Equatable {
    public let maxFileLines: Int
    public let maxCyclomaticComplexity: Int
    public let maxFunctionStatements: Int
    public let forbidRedundantTotal: Bool
    public let enforceLowerCamelCase: Bool

    public init(
        maxFileLines: Int = 350,
        maxCyclomaticComplexity: Int = 12,
        maxFunctionStatements: Int = 45,
        forbidRedundantTotal: Bool = true,
        enforceLowerCamelCase: Bool = true
    ) {
        self.maxFileLines = maxFileLines
        self.maxCyclomaticComplexity = maxCyclomaticComplexity
        self.maxFunctionStatements = maxFunctionStatements
        self.forbidRedundantTotal = forbidRedundantTotal
        self.enforceLowerCamelCase = enforceLowerCamelCase
    }

    public static let `default` = AlLintConfig()
}

/// A single metrics or hygiene finding emitted by ``AlLinter``.
public struct AlLintViolation: Sendable, Equatable {
    public let rule: String
    public let symbol: String?
    public let message: String

    public init(rule: String, symbol: String? = nil, message: String) {
        self.rule = rule
        self.symbol = symbol
        self.message = message
    }
}
