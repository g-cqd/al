internal import AlParse

/// A stack span needs its element count when the function is compiled. A count written with constants
/// (`Span<u8>(stack: Limits.small * 2)`) is as fixed as a literal, so it is replaced by its value here, before
/// the pass that lays out stack spans.
extension Checker {
    /// Replaces the count of every `Span<T>(stack: count)` by its value when `count` is an integer expression
    /// over literals and constants. Anything else is left for the usual "needs a constant count" report.
    static func foldConstantStackCounts(_ module: ModuleFile) -> ModuleFile {
        let carriers = constantCarriers(module)
        guard !carriers.isEmpty else { return module }
        let declarations = module.declarations.map { decl -> Decl in
            let owner: String? =
                switch decl {
                    case .structDecl(let d): d.name
                    case .enumDecl(let d): d.name
                    case .actorDecl(let d): d.name
                    case .extendDecl(let d): d.targetTypeName
                    default: nil
                }
            return ExprRewriter { expr in
                let arguments: [CallArg]
                switch expr {
                    case .call(.ident("Span"), _, let args): arguments = args
                    case .contextualInit(let args): arguments = args
                    default: return expr
                }
                guard arguments.count == 1, arguments[0].label == "stack" else { return expr }
                let count = arguments[0].value
                if case .intLit = count { return expr }
                // A local of the same name would be a run-time value: leave the count alone when any is bound.
                var names: Set<String> = []
                ExprWalker.visit(count) { if case .ident(let name) = $0 { names.insert(name) } }
                guard !binds(names, in: decl),
                    let value = integerValue(of: count, owner: owner, carriers: carriers, visiting: [])
                else { return expr }
                let folded = [CallArg(label: "stack", mode: arguments[0].mode, value: .intLit(value))]
                if case .call(let callee, let generics, _) = expr {
                    return .call(callee: callee, genericArgs: generics, args: folded)
                }
                return .contextualInit(folded)
            }
            .decl(decl)
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    /// A constant's initializer, with the type it is declared with.
    private typealias Carrier = (owner: String?, value: Expr, type: TypeExpr?)

    /// The initializer of every constant, by `name` for a module constant and `Owner.name` for a static one.
    private static func constantCarriers(_ module: ModuleFile) -> [String: Carrier] {
        var carriers: [String: Carrier] = [:]
        func record(_ function: FunctionDecl, owner: String?) {
            guard function.name.hasPrefix(constantPrefix), function.params.isEmpty,
                function.body.statements.isEmpty, let value = function.body.trailingExpr
            else { return }
            let name = String(function.name.dropFirst(constantPrefix.count))
            carriers[owner.map { "\($0).\(name)" } ?? name] = (owner, value, function.returnType)
        }
        for decl in module.declarations {
            switch decl {
                case .function(let d): record(d, owner: nil)
                case .structDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .enumDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .actorDecl(let d): d.methods.forEach { record($0, owner: d.name) }
                case .extendDecl(let d): d.methods.forEach { record($0, owner: d.targetTypeName) }
                default: break
            }
        }
        return carriers
    }

    /// The largest value of an integer type, or `nil` for anything that is not one.
    private static func largestValue(of type: TypeExpr?) -> Int64? {
        guard case .named(let name, let args)? = type, args.isEmpty else { return nil }
        switch name {
            case "u8": return Int64(UInt8.max)
            case "u16": return Int64(UInt16.max)
            case "u32": return Int64(UInt32.max)
            case "i8": return Int64(Int8.max)
            case "i16": return Int64(Int16.max)
            case "i32": return Int64(Int32.max)
            case "u64", "usize", "i64": return Int64.max
            default: return nil
        }
    }

    /// The value of a non-negative integer expression over literals and constants, or `nil` when it is anything
    /// else. The value is what the expression gives at run time: where the checked arithmetic of the operand
    /// type would trap (overflow, a negative result, division by zero), or where the operator wraps or
    /// saturates, nothing is folded.
    private static func integerValue(
        of expr: Expr,
        owner: String?,
        carriers: [String: Carrier],
        visiting: Set<String>
    ) -> Int64? {
        typed(expr, owner: owner, carriers: carriers, visiting: visiting)?.value
    }

    /// The value with the largest value its type allows (`nil` for a literal, which takes the other operand's).
    private static func typed(
        _ expr: Expr,
        owner: String?,
        carriers: [String: Carrier],
        visiting: Set<String>
    ) -> (value: Int64, limit: Int64?)? {
        func constant(_ key: String) -> (value: Int64, limit: Int64?)? {
            guard let carrier = carriers[key], !visiting.contains(key), let limit = largestValue(of: carrier.type),
                let found = typed(
                    carrier.value,
                    owner: carrier.owner,
                    carriers: carriers,
                    visiting: visiting.union([key])
                ),
                (0 ... limit).contains(found.value)
            else { return nil }
            return (found.value, limit)
        }
        switch expr {
            case .intLit(let value):
                return value >= 0 ? (value, nil) : nil
            case .ident(let name):
                // A constant of the enclosing type hides a module constant of the same name.
                if let owner, carriers["\(owner).\(name)"] != nil { return constant("\(owner).\(name)") }
                return constant(name)
            case .member(.ident(let type), let name):
                return constant("\(type).\(name)")
            case .cast(let inner, let type):
                guard let found = typed(inner, owner: owner, carriers: carriers, visiting: visiting),
                    let limit = largestValue(of: type), found.value <= limit
                else { return nil }
                return (found.value, limit)
            case .binary(let op, let lhs, let rhs):
                guard let left = typed(lhs, owner: owner, carriers: carriers, visiting: visiting),
                    let right = typed(rhs, owner: owner, carriers: carriers, visiting: visiting)
                else { return nil }
                // Two typed operands have the same type, or the expression does not type-check.
                if let a = left.limit, let b = right.limit, a != b { return nil }
                let limit = left.limit ?? right.limit
                let result: (partialValue: Int64, overflow: Bool)
                switch op {
                    case .add: result = left.value.addingReportingOverflow(right.value)
                    case .sub: result = left.value.subtractingReportingOverflow(right.value)
                    case .mul: result = left.value.multipliedReportingOverflow(by: right.value)
                    case .div where right.value != 0: result = left.value.dividedReportingOverflow(by: right.value)
                    case .mod where right.value != 0:
                        result = left.value.remainderReportingOverflow(dividingBy: right.value)
                    default: return nil
                }
                guard !result.overflow, (0 ... (limit ?? Int64.max)).contains(result.partialValue) else { return nil }
                return (result.partialValue, limit)
            default:
                return nil
        }
    }
}
