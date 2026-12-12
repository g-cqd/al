/// Syntactic type expression.
public indirect enum TypeExpr: Sendable, Equatable {
    case named(name: String, args: [TypeExpr])
    case optional(TypeExpr)
    case secret(TypeExpr)
    case linear(TypeExpr)
    case comptimeFun(params: [TypeExpr], result: TypeExpr)
    case fnType(isolation: ActorIsolation, isAsync: Bool, isThrows: Bool, params: [TypeExpr], result: TypeExpr)
    case intConstant(Int)
}
