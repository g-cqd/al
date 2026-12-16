internal import AlCheck
internal import AlParse

/// Constants in proofs. A use of a constant is read as its initializer, which the checker made closed (it names
/// only literals, types and other constants by their full name), so it is lowered with no local in scope and no
/// enclosing type: it means the same thing at every use.
extension Verifier {
    /// The initializer and type of the constant `expr` names, when it names one and no local hides it.
    static func constantInitializer(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: SMTContext
    ) -> (value: Expr, type: AlType)? {
        let entry: (decl: FunctionDecl, sig: FunctionSignature)?
        switch expr {
            case .ident(let name) where env[name] == nil:
                entry =
                    ctx.enclosingType.flatMap { ctx.functions["\($0).__const_\(name)"] }
                    ?? ctx.functions["__const_\(name)"]
            case .member(.ident(let owner), let name) where env[owner] == nil && env["\(owner).\(name)"] == nil:
                entry = ctx.functions["\(owner).__const_\(name)"]
            default: entry = nil
        }
        guard let entry, let value = entry.decl.body.trailingExpr else { return nil }
        return (value, entry.sig.returnType)
    }

    /// Lowers a constant's initializer where it is used.
    static func lowerConstant(_ value: Expr, type: AlType, ctx: inout SMTContext) -> String {
        let enclosing = ctx.enclosingType
        ctx.enclosingType = nil
        defer { ctx.enclosingType = enclosing }
        return lowerExpr(value, env: [:], ctx: &ctx, hint: type)
    }

    /// Binds `prefix.<field>` to the fields of the struct constant `expr` names. Returns `false` when `expr` is not
    /// a constant built from its fields.
    static func bindStructConstant(
        _ expr: Expr,
        layout: StructLayout,
        prefix: String,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        guard let constant = constantInitializer(expr, env: env, ctx: ctx),
            constant.type.unwrappedSecret == .structType(layout.name)
        else { return false }
        let enclosing = ctx.enclosingType
        ctx.enclosingType = nil
        defer { ctx.enclosingType = enclosing }
        var fields: [String: SMTBinding] = [:]
        if !bindStructConstruction(constant.value, layout: layout, prefix: prefix, env: &fields, ctx: &ctx) {
            // Built by an `init`: the fields are what its contract says of the result.
            let lowered = lowerExpr(constant.value, env: [:], ctx: &ctx, hint: constant.type)
            bindStructFields(
                prefix: prefix,
                from: constant.value,
                value: lowered,
                layout: layout,
                env: &fields,
                ctx: &ctx
            )
        }
        for (key, binding) in fields { env[key] = binding }
        return true
    }

    /// `let name = Theme.base`: binds the fields of `name` to those of the struct constant. Returns `false` when
    /// `value` is not a struct constant.
    static func bindLocalToStructConstant(
        name: String,
        value: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> Bool {
        guard let constant = constantInitializer(value, env: env, ctx: ctx),
            case .structType(let typeName) = constant.type.unwrappedSecret, let layout = ctx.structLayouts[typeName],
            bindConstructedStruct(name: name, value: value, layout: layout, env: &env, ctx: &ctx)
        else { return false }
        env[name] = SMTBinding(smt: name, type: .structType(typeName))
        return true
    }

    /// A method called on a struct constant (`Size.unit.area()`): the receiver is the constant's value. Returns
    /// `nil` for any other call.
    static func lowerCallOnConstant(
        _ callee: Expr,
        _ genericArgs: [TypeExpr],
        _ args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        guard case .member(let receiver, let method) = callee,
            let bound = bindConstantReceiver(receiver, env: env, ctx: &ctx)
        else { return nil }
        return lowerCall(
            callee: .member(base: .ident(bound.name), name: method),
            genericArgs: genericArgs,
            args: args,
            env: bound.env,
            ctx: &ctx,
            hint: hint
        )
    }

    /// Binds the struct constant `receiver` names to a fresh local, so a method called on it sees its fields.
    static func bindConstantReceiver(
        _ receiver: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> (name: String, env: [String: SMTBinding])? {
        guard let constant = constantInitializer(receiver, env: env, ctx: ctx),
            case .structType(let typeName) = constant.type.unwrappedSecret, let layout = ctx.structLayouts[typeName]
        else { return nil }
        let name = ctx.fresh("__al_constant")
        var bound = env
        guard bindStructConstant(receiver, layout: layout, prefix: name, env: &bound, ctx: &ctx) else { return nil }
        bound[name] = SMTBinding(smt: name, type: .structType(typeName))
        return (name, bound)
    }

    /// The value of `expr.<path>` when `expr`, or the value it is a field of, is a struct constant
    /// (`Color.red.r`, `Theme.dark.accent.g`).
    static func lowerConstantField(
        of expr: Expr,
        path: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String? {
        if let constant = constantInitializer(expr, env: env, ctx: ctx) {
            guard case .structType(let name) = constant.type.unwrappedSecret, let layout = ctx.structLayouts[name]
            else { return nil }
            var fields: [String: SMTBinding] = [:]
            let root = "__al_constant"
            guard bindStructConstant(expr, layout: layout, prefix: root, env: &fields, ctx: &ctx) else { return nil }
            return fields["\(root).\(path)"]?.smt
        }
        guard case .member(let inner, let segment) = expr else { return nil }
        return lowerConstantField(of: inner, path: "\(segment).\(path)", env: env, ctx: &ctx)
    }

    /// Whether `function` carries a constant whose initializer is only values: literals, other constants, enum
    /// cases and the construction of structs from such values. Nothing in it can overflow, trap or fail a contract.
    static func isValueOnlyConstant(
        _ function: FunctionDecl,
        structLayouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout]
    ) -> Bool {
        guard function.name.hasPrefix("__const_"), function.params.isEmpty, function.body.statements.isEmpty,
            let value = function.body.trailingExpr
        else { return false }
        func isValue(_ expr: Expr) -> Bool {
            switch expr {
                case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .member(.ident, _),
                    .contextualMember(_, nil):
                    return true
                case .unary(.neg, .intLit), .unary(.neg, .bigIntLit), .unary(.neg, .floatLit): return true
                case .arrayLit(let elements): return elements.allSatisfy(isValue)
                case .call(.ident(let name), _, let args) where structLayouts[name] != nil:
                    return args.allSatisfy { isValue($0.value) }
                case .call(.member(.ident(let owner), _), _, let args) where enumLayouts[owner] != nil:
                    return args.allSatisfy { isValue($0.value) }
                default: return false
            }
        }
        return isValue(value)
    }
}
