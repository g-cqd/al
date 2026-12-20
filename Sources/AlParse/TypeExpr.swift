/// An element of a tuple type `(T, U)` or `(label: T, other: U)`.
public struct TupleTypeElement: Sendable, Equatable {
    public let label: String?
    public let type: TypeExpr

    public init(label: String? = nil, type: TypeExpr) {
        self.label = label
        self.type = type
    }
}

public indirect enum TypeExpr: Sendable, Equatable, CustomStringConvertible {
    case named(name: String, args: [Self])
    case optional(Self)
    case secret(Self)
    case untrusted(Self)
    case linear(Self)
    case tuple([TupleTypeElement])
    case comptimeFun(params: [Self], result: Self)
    case fnType(isolation: ActorIsolation, isAsync: Bool, isThrows: Bool, params: [Self], result: Self)
    case intConstant(Int)

    public var description: String {
        switch self {
            case .named(let n, let args):
                return args.isEmpty ? n : "\(n)<\(args.map(\.description).joined(separator: ", "))>"
            case .optional(let inner):
                return "\(inner.description)?"
            case .secret(let inner):
                return "secret \(inner.description)"
            case .untrusted(let inner):
                return "untrusted \(inner.description)"
            case .linear(let inner):
                return "linear \(inner.description)"
            case .tuple(let elems):
                let body =
                    elems.map { e in
                        if let l = e.label { return "\(l): \(e.type.description)" }
                        return e.type.description
                    }
                    .joined(separator: ", ")
                return "(\(body))"
            case .comptimeFun(let params, let result):
                return "#fun(\(params.map(\.description).joined(separator: ", "))) -> \(result.description)"
            case .fnType(let iso, let isAsync, let isThrows, let params, let result):
                var pre = ""
                switch iso {
                    case .actor(let a): pre += "isolated(\(a)) "
                    case .concurrent: pre += "concurrent "
                    case .nonisolated: pre += "nonisolated "
                    case .inherited: break
                }
                if isAsync { pre += "async " }
                let th = isThrows ? " throws" : ""
                return "\(pre)(\(params.map(\.description).joined(separator: ", ")))\(th) -> \(result.description)"
            case .intConstant(let n):
                return "\(n)"
        }
    }
}
