/// Syntactic type expression.
public indirect enum TypeExpr: Sendable, Equatable, CustomStringConvertible {
    case named(name: String, args: [TypeExpr])
    case optional(TypeExpr)
    case secret(TypeExpr)
    case untrusted(TypeExpr)
    case linear(TypeExpr)
    case comptimeFun(params: [TypeExpr], result: TypeExpr)
    case fnType(isolation: ActorIsolation, isAsync: Bool, isThrows: Bool, params: [TypeExpr], result: TypeExpr)
    case intConstant(Int)

    public var description: String {
        switch self {
            case .named(let name, let args):
                if args.isEmpty { return name }
                return "\(name)<\(args.map(\.description).joined(separator: ", "))>"
            case .optional(let inner):
                return "\(inner)?"
            case .secret(let inner):
                return "secret \(inner)"
            case .untrusted(let inner):
                return "untrusted \(inner)"
            case .linear(let inner):
                return "linear \(inner)"
            case .comptimeFun(let params, let result):
                return "comptime (\(params.map(\.description).joined(separator: ", "))) -> \(result)"
            case .fnType(let iso, let isAsync, let isThrows, let params, let result):
                var prefix = ""
                if case .actor(let a) = iso { prefix += "isolated(\(a)) " }
                if isAsync { prefix += "async " }
                let throwsStr = isThrows ? " throws" : ""
                return "\(prefix)(\(params.map(\.description).joined(separator: ", ")))\(throwsStr) -> \(result)"
            case .intConstant(let v):
                return "\(v)"
        }
    }
}
