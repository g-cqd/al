public enum UnaryOp: Sendable, Equatable {
    case neg
    case not
    case bitNot
}

public enum BinaryOp: Sendable, Equatable {
    case add, sub, mul, div, mod
    case addWrap, subWrap, mulWrap
    case addSat, subSat, mulSat
    case shl, shr
    case bitAnd, bitOr, bitXor
    case eq, ne, lt, le, gt, ge
    case and, or
    case imply, equiv
    case coalesce
}

public struct CallArg: Sendable, Equatable {
    public let label: String?
    public let mode: ParamMode
    public let value: Expr
    public let isSpread: Bool

    public init(label: String?, mode: ParamMode = .borrow, value: Expr, isSpread: Bool = false) {
        self.label = label
        self.mode = mode
        self.value = value
        self.isSpread = isSpread
    }
}

public struct SwitchArm: Sendable, Equatable {
    public let patterns: [Pattern]
    public let guardExpr: Expr?
    public let isDefault: Bool
    public let body: BlockExpr

    public init(patterns: [Pattern], guardExpr: Expr?, isDefault: Bool, body: BlockExpr) {
        self.patterns = patterns
        self.guardExpr = guardExpr
        self.isDefault = isDefault
        self.body = body
    }
}

public enum Pattern: Sendable, Equatable {
    case wildcard
    case intLit(Int64)
    case bigIntLit(LiteralInt)
    case charLit(UInt8)
    case enumCase(name: String, bindings: [String])
}

public struct DictEntry: Sendable, Equatable {
    public let key: Expr
    public let value: Expr

    public init(key: Expr, value: Expr) {
        self.key = key
        self.value = value
    }
}

public struct TupleExprElement: Sendable, Equatable {
    public let label: String?
    public let value: Expr

    public init(label: String? = nil, value: Expr) {
        self.label = label
        self.value = value
    }
}

public indirect enum Expr: Sendable, Equatable {
    case intLit(Int64)
    /// An integer literal whose exact value does not fit `Int64` (`18446744073709551615`, 128-bit constants).
    case bigIntLit(LiteralInt)
    case floatLit(Double)
    case boolLit(Bool)
    case charLit(UInt8)
    case stringLit(String)
    case arrayLit([Expr])
    case dictLit([DictEntry])
    case tupleLit([TupleExprElement])
    case range(start: Expr, end: Expr, inclusive: Bool)
    case spread(Expr)
    case ident(String)
    case keyPath(String)
    case contextualInit([CallArg])
    case contextualMember(name: String, args: [CallArg]?)
    case member(base: Expr, name: String)
    case index(base: Expr, index: Expr)
    case slice(base: Expr, start: Expr?, end: Expr?, inclusive: Bool)
    case call(callee: Expr, genericArgs: [TypeExpr], args: [CallArg])
    case genericType(name: String, args: [TypeExpr])
    case closure(params: [String], body: BlockExpr)
    case unary(UnaryOp, Expr)
    case binary(BinaryOp, Expr, Expr)
    case cast(Expr, TypeExpr)
    case ifExpr(cond: Expr, thenBranch: BlockExpr, elseBranch: BlockExpr?)
    case switchExpr(subject: Expr, arms: [SwitchArm])
    case block(BlockExpr)
    case moveExpr(Expr)
    case mutExpr(Expr)
    case awaitExpr(Expr)
    case tryExpr(Expr)
    case doCatch(body: BlockExpr, errorBinding: String?, catchBody: BlockExpr)
    case tryPropagate(Expr)
}

public struct ParseError: Error, Sendable, Equatable {
    public let message: String
    public let offset: Int

    public init(message: String, offset: Int) {
        self.message = message
        self.offset = offset
    }
}
