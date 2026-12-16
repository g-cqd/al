internal import AlParse

/// A stack span needs its element count when the function is compiled. A count written with constants
/// (`Span<u8>(stack: Limits.small * 2)`) is as fixed as a literal, so it is replaced by its value here, before
/// the pass that lays out stack spans.
extension Checker {
    /// Replaces the count of every `Span<T>(stack: count)` by its value when `count` is an integer expression
    /// over literals and constants. Anything else is left for the usual "needs a constant count" report.
    static func foldConstantStackCounts(_ module: ModuleFile) -> ModuleFile {
        let all = constantCarriers(module)
        guard !all.isEmpty else { return module }
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        let declarations = module.declarations.enumerated()
            .map { index, decl -> Decl in
                // The module being compiled cannot read a private constant of a module it imports. (An imported
                // declaration was checked against its own module when that module was compiled.)
                let carriers = index >= localStart ? all.filter { !$0.value.isForeignPrivate } : all
                func folded(_ function: FunctionDecl, in owner: String?) -> FunctionDecl {
                    // Each function is folded on its own: a local of another method does not hide anything here.
                    countFolder(owner: owner, carriers: carriers, scope: .function(function)).function(function)
                }
                switch decl {
                    case .function(let d): return .function(folded(d, in: nil))
                    case .structDecl(let d):
                        return .structDecl(
                            d.withMembers(fields: d.fields, methods: d.methods.map { folded($0, in: d.name) })
                        )
                    case .enumDecl(let d): return .enumDecl(d.withMethods(d.methods.map { folded($0, in: d.name) }))
                    case .actorDecl(let d):
                        return .actorDecl(
                            d.withMembers(fields: d.fields, methods: d.methods.map { folded($0, in: d.name) })
                        )
                    case .extendDecl(let d):
                        return .extendDecl(d.withMethods(d.methods.map { folded($0, in: d.targetTypeName) }))
                    case .testDecl, .suiteDecl:
                        return countFolder(owner: nil, carriers: carriers, scope: decl).decl(decl)
                    default:
                        return decl
                }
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

    /// Rewrites `Span<T>(stack: count)` inside `scope`. The typed form `let s: Span<T> = .(stack: count)` is not
    /// folded: `.(stack:)` alone does not say it builds a span.
    private static func countFolder(owner: String?, carriers: [String: Carrier], scope: Decl) -> ExprRewriter {
        ExprRewriter { expr in
            guard case .call(.ident("Span"), let generics, let arguments) = expr, arguments.count == 1,
                arguments[0].label == "stack"
            else { return expr }
            let count = arguments[0].value
            if case .intLit = count { return expr }
            // A local of the same name would be a run-time value: leave the count alone when any is bound.
            var names: Set<String> = []
            ExprWalker.visit(count) { if case .ident(let name) = $0 { names.insert(name) } }
            guard !binds(names, in: scope),
                let value = integerValue(of: count, owner: owner, carriers: carriers, visiting: [])
            else { return expr }
            let folded = [CallArg(label: "stack", mode: arguments[0].mode, value: .intLit(value))]
            return .call(callee: .ident("Span"), genericArgs: generics, args: folded)
        }
    }

    /// A constant's initializer, with the type it is declared with, and whether it is a private constant of an
    /// imported module.
    private struct Carrier {
        let owner: String?
        let value: Expr
        let type: TypeExpr?
        let isForeignPrivate: Bool
    }

    /// The initializer of every constant, by `name` for a module constant and `Owner.name` for a static one.
    private static func constantCarriers(_ module: ModuleFile) -> [String: Carrier] {
        var carriers: [String: Carrier] = [:]
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        var isLocal = false
        func record(_ function: FunctionDecl, owner: String?) {
            guard function.name.hasPrefix(constantPrefix), function.params.isEmpty,
                function.body.statements.isEmpty, let value = function.body.trailingExpr
            else { return }
            let name = String(function.name.dropFirst(constantPrefix.count))
            let isForeignPrivate = function.visibility == .private && !isLocal
            carriers[owner.map { "\($0).\(name)" } ?? name] = Carrier(
                owner: owner,
                value: value,
                type: function.returnType,
                isForeignPrivate: isForeignPrivate
            )
        }
        for (index, decl) in module.declarations.enumerated() {
            isLocal = index >= localStart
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

    /// The name of an integer type with its largest value, or `nil` for anything that is not one.
    private static func integerType(_ type: TypeExpr?) -> (name: String, limit: Int64)? {
        guard case .named(let name, let args)? = type, args.isEmpty, let limit = largestValue(ofTypeNamed: name)
        else { return nil }
        return (name, limit)
    }

    private static func largestValue(ofTypeNamed name: String) -> Int64? {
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

    /// The value with its integer type (`nil` for a literal, which takes the other operand's).
    private static func typed(
        _ expr: Expr,
        owner: String?,
        carriers: [String: Carrier],
        visiting: Set<String>
    ) -> (value: Int64, type: (name: String, limit: Int64)?)? {
        func constant(_ key: String) -> (value: Int64, type: (name: String, limit: Int64)?)? {
            guard let carrier = carriers[key], !visiting.contains(key), let type = integerType(carrier.type),
                let found = typed(
                    carrier.value,
                    owner: carrier.owner,
                    carriers: carriers,
                    visiting: visiting.union([key])
                ),
                (0 ... type.limit).contains(found.value)
            else { return nil }
            return (found.value, type)
        }
        func only(_ block: BlockExpr) -> (value: Int64, type: (name: String, limit: Int64)?)? {
            guard block.statements.isEmpty, let trailing = block.trailingExpr else { return nil }
            return typed(trailing, owner: owner, carriers: carriers, visiting: visiting)
        }
        switch expr {
            case .intLit(let value):
                guard value >= 0 else { return nil }
                return (value, nil)
            case .ident(let name):
                // A constant of the enclosing type hides a module constant of the same name.
                if let owner, carriers["\(owner).\(name)"] != nil { return constant("\(owner).\(name)") }
                return constant(name)
            case .member(.ident(let type), let name):
                return constant("\(type).\(name)")
            case .cast(let inner, let type):
                guard let found = typed(inner, owner: owner, carriers: carriers, visiting: visiting),
                    let target = integerType(type), found.value <= target.limit
                else { return nil }
                return (found.value, target)
            // A condition already decided for the target (`Target.os == .linux ? 16 : 32`).
            case .ifExpr(.boolLit(let taken), let thenBranch, let elseBranch?):
                return only(taken ? thenBranch : elseBranch)
            case .binary(let op, let lhs, let rhs):
                guard let left = typed(lhs, owner: owner, carriers: carriers, visiting: visiting),
                    let right = typed(rhs, owner: owner, carriers: carriers, visiting: visiting)
                else { return nil }
                // Two typed operands have the same type, or the expression does not type-check.
                if let a = left.type, let b = right.type, a.name != b.name { return nil }
                let type = left.type ?? right.type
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
                guard !result.overflow, (0 ... (type?.limit ?? Int64.max)).contains(result.partialValue) else {
                    return nil
                }
                return (result.partialValue, type)
            default:
                return nil
        }
    }
}
