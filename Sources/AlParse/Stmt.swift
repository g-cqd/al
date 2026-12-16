/// Brace-delimited block with optional implicit trailing expression return.
/// `isUnsafe` is `true` for explicit `unsafe { ... }` blocks gating `UnsafeRawBuffer`/`ObjC` in `safe`/`proven` modules.
public struct BlockExpr: Sendable, Equatable {
    public let statements: [Stmt]
    public let trailingExpr: Expr?
    public let isUnsafe: Bool

    public init(statements: [Stmt], trailingExpr: Expr?, isUnsafe: Bool = false) {
        self.statements = statements
        self.trailingExpr = trailingExpr
        self.isUnsafe = isUnsafe
    }
}

public enum AssignOp: Sendable, Equatable {
    case set
    case add
    case sub
    case mul
    case bitOr
    case bitAnd
    case bitXor
}

public struct ForRangeStmt: Sendable, Equatable {
    public let binding: String
    public let start: Expr
    public let end: Expr
    public let inclusive: Bool
    public let invariant: Expr?
    public let limit: Expr?
    public let body: BlockExpr

    public init(
        binding: String,
        start: Expr,
        end: Expr,
        inclusive: Bool,
        invariant: Expr?,
        limit: Expr?,
        body: BlockExpr
    ) {
        self.binding = binding
        self.start = start
        self.end = end
        self.inclusive = inclusive
        self.invariant = invariant
        self.limit = limit
        self.body = body
    }
}

public struct ForCondStmt: Sendable, Equatable {
    public let cond: Expr
    public let invariant: Expr?
    public let limit: Expr?
    public let body: BlockExpr

    public init(cond: Expr, invariant: Expr?, limit: Expr?, body: BlockExpr) {
        self.cond = cond
        self.invariant = invariant
        self.limit = limit
        self.body = body
    }
}

/// Collection iteration loop (`for elem in collection [invariant ...] [limit ...] { ... }`).
public struct ForInStmt: Sendable, Equatable {
    public let binding: String
    public let collection: Expr
    public let invariant: Expr?
    public let limit: Expr?
    public let body: BlockExpr

    public init(binding: String, collection: Expr, invariant: Expr?, limit: Expr?, body: BlockExpr) {
        self.binding = binding
        self.collection = collection
        self.invariant = invariant
        self.limit = limit
        self.body = body
    }
}

public enum Stmt: Sendable, Equatable {
    case letBind(name: String, type: TypeExpr?, value: Expr)
    case asyncLetBind(name: String, type: TypeExpr?, value: Expr)
    case ghostBind(name: String, type: TypeExpr?, value: Expr)
    case varBind(name: String, type: TypeExpr?, value: Expr)
    case assign(target: String, op: AssignOp, value: Expr)
    case memberAssign(target: String, field: String, op: AssignOp, value: Expr)
    case indexAssign(target: String, index: Expr, value: Expr)
    case returnStmt(Expr?)
    case throwStmt(Expr)
    case breakStmt
    case continueStmt
    case forRange(ForRangeStmt)
    case forIn(ForInStmt)
    case forCond(ForCondStmt)
    case deferStmt(onError: Bool, errorBinding: String? = nil, body: BlockExpr)
    case expr(Expr)
}
