internal import AlParse

/// Selection through a constant: with `static let isApple = Target.os != .linux`, an `if isApple { … }` is
/// decided by the compiler like a condition that names the fact. A condition is only decided where every
/// name in it is a boolean constant in scope: a local of the same name makes it an ordinary run-time branch.
extension Checker {
    /// The conditions of the `if`s of one function, each with its value where it stands, or `nil` when it is
    /// not built from constants there.
    typealias ConditionValues = [(condition: Expr, value: Bool?)]

    /// The value of every constant that is a boolean known at compile time, by the name of its carrier
    /// (`Owner.__const_name`, `__const_name`).
    static func constantBooleans(
        _ functions: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> [String: Bool] {
        var carriers: [String: (owner: String?, value: Expr)] = [:]
        for item in functions where item.fn.params.isEmpty && item.fn.body.statements.isEmpty {
            guard item.fn.name.hasPrefix(constantPrefix), let value = item.fn.body.trailingExpr else { continue }
            carriers[item.qualified] = (item.enclosing, value)
        }
        var known: [String: Bool] = [:]
        func value(of key: String, visiting: Set<String>) -> Bool? {
            if let found = known[key] { return found }
            guard let carrier = carriers[key], !visiting.contains(key) else { return nil }
            let result = booleanValue(of: carrier.value) { reference in
                let referenced: String? =
                    switch reference {
                        case .ident(let name):
                            // A constant of the same type hides a module constant of that name.
                            carrier.owner.map { "\($0).\(constantPrefix)\(name)" }
                                .flatMap { carriers[$0] == nil ? nil : $0 }
                                ?? constantPrefix + name
                        case .member(.ident(let owner), let name): "\(owner).\(constantPrefix)\(name)"
                        default: nil
                    }
                return referenced.flatMap { value(of: $0, visiting: visiting.union([key])) }
            }
            if let result { known[key] = result }
            return result
        }
        for key in carriers.keys.sorted() { _ = value(of: key, visiting: []) }
        return known
    }

    /// Evaluates boolean structure over literals and over the names `resolve` knows. Short-circuit evaluation is
    /// followed: `false && x` is false whatever `x` is, because `x` never runs.
    private static func booleanValue(of expr: Expr, resolve: (Expr) -> Bool?) -> Bool? {
        switch expr {
            case .boolLit(let value):
                return value
            case .unary(.not, let inner):
                return booleanValue(of: inner, resolve: resolve).map { !$0 }
            case .binary(.and, let lhs, let rhs):
                guard let left = booleanValue(of: lhs, resolve: resolve) else { return nil }
                return left ? booleanValue(of: rhs, resolve: resolve) : false
            case .binary(.or, let lhs, let rhs):
                guard let left = booleanValue(of: lhs, resolve: resolve) else { return nil }
                return left ? true : booleanValue(of: rhs, resolve: resolve)
            case .binary(let op, let lhs, let rhs) where op == .eq || op == .ne:
                guard let left = booleanValue(of: lhs, resolve: resolve),
                    let right = booleanValue(of: rhs, resolve: resolve)
                else { return nil }
                return (left == right) == (op == .eq)
            case .ident, .member(.ident, _):
                return resolve(expr)
            default:
                return nil
        }
    }

    /// Records the condition of an `if` with its compile-time value at this point of the function, if it has one.
    static func recordCondition(_ condition: Expr, ctx: inout FunctionContext) {
        let scope = ctx
        let value = booleanValue(of: condition) { reference in
            switch reference {
                case .ident(let name):
                    guard scope.env[name] == nil else { return nil }
                    if let owner = scope.enclosingType {
                        let owned = "\(owner).\(constantPrefix)\(name)"
                        // The type's own constant is the one meant, whether or not its value is known.
                        if scope.fnSigs[owned] != nil { return scope.constantBooleans[owned] }
                    }
                    return scope.constantBooleans[constantPrefix + name]
                case .member(.ident(let owner), let name):
                    guard scope.env[owner] == nil else { return nil }
                    return scope.constantBooleans["\(owner).\(constantPrefix)\(name)"]
                default:
                    return nil
            }
        }
        ctx.conditionValues.append((condition, value))
    }

    /// The conditions that have one and the same compile-time value everywhere they occur in a function. The
    /// same text may be a constant in one scope and a local in another; such a condition is left to run time.
    static func decidedConditions(_ recorded: ConditionValues) -> [(condition: Expr, value: Bool)] {
        let literals = pruneDecidedBranches()
        var decided: [(condition: Expr, value: Bool)] = []
        var undecided: [Expr] = []
        for entry in recorded {
            // As the condition reads once literal operands are simplified, which is how selection finds it.
            let condition = literals.expr(entry.condition)
            if case .boolLit = condition { continue }
            guard let value = entry.value, !undecided.contains(condition) else {
                undecided.append(condition)
                decided.removeAll { $0.condition == condition }
                continue
            }
            if let earlier = decided.first(where: { $0.condition == condition }) {
                if earlier.value != value {
                    undecided.append(condition)
                    decided.removeAll { $0.condition == condition }
                }
            } else {
                decided.append((condition, value))
            }
        }
        return decided
    }
}
