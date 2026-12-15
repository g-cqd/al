internal import AlCheck
internal import AlParse

extension Verifier {
    /// When an inlined callee returns a struct through its single exit (no `return` statement, so the fields
    /// bound for its trailing expression are the value on every path), records those fields under a fresh
    /// symbol that stands for the call's value.
    static func registerStructResult(
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        subEnv: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String? {
        guard let layout = scalarStructLayout(for: entry.sig.returnType, layouts: ctx.structLayouts),
            !blockHasReturn(entry.decl.body)
        else { return nil }
        var fields: [String: SMTBinding] = [:]
        for field in layout.fields {
            guard let binding = subEnv["result.\(field.name)"] else { return nil }
            fields[field.name] = binding
        }
        let key = ctx.havoc(.u32, prefix: "struct_value")
        ctx.structResults[key] = fields
        return key
    }

    /// Rebinds `prefix.<field>` for EVERY field of a struct value that `expr` produced (`value` is its lowered
    /// form), so no field binding of an earlier value survives: from the fields an inlined call constructed, from
    /// the fields of the variable or member path the expression names, or else as unconstrained fresh symbols.
    static func bindStructFields(
        prefix: String,
        from expr: Expr,
        value: String,
        layout: StructLayout,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let known = ctx.structResults[value]
        let source = structValuePath(expr)
        if source == prefix { return }  // `p = p`
        var rebound: [String: SMTBinding] = [:]
        for field in layout.fields {
            if let binding = known?[field.name] {
                rebound[field.name] = binding
            } else if let source, let binding = env["\(source).\(field.name)"] {
                rebound[field.name] = binding
            } else if field.type.portableBitWidth != nil || field.type.unwrappedSecret == .bool {
                let safe = String(prefix.map { $0 == "." ? "_" : $0 })
                rebound[field.name] = SMTBinding(
                    smt: ctx.havoc(field.type, prefix: "\(safe)_\(field.name)"),
                    type: field.type
                )
            }
        }
        for field in layout.fields { env["\(prefix).\(field.name)"] = rebound[field.name] }
    }

    /// `p`, `move p`, `a.b`: the variable or member path a struct-valued expression names.
    private static func structValuePath(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let name): name
            case .moveExpr(let inner), .mutExpr(let inner): structValuePath(inner)
            case .member(let base, let field): structValuePath(base).map { "\($0).\(field)" }
            default: nil
        }
    }

    /// Whether a block's trailing expression yields its value through nested blocks, each of which binds the
    /// value's fields itself.
    static func yieldsThroughNestedBlocks(_ expr: Expr) -> Bool {
        switch expr {
            case .ifExpr, .switchExpr, .block: true
            default: false
        }
    }

    /// A struct assignment `target = value`: every field binding of `target` is replaced.
    static func assignStructValue(
        target: String,
        value: Expr,
        type: AlType,
        layout: StructLayout,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        // Constructor arguments are evaluated against the old `target` fields (`p = P(x: p.y, y: p.x)`), so the
        // new fields are bound under a temporary name first.
        let scratch = "__al_assign_\(target)"
        var bound = env
        if bindStructConstruction(value, layout: layout, prefix: scratch, env: &bound, ctx: &ctx) {
            for field in layout.fields { env["\(target).\(field.name)"] = bound["\(scratch).\(field.name)"] }
            return
        }
        let lowered = lowerExpr(value, env: env, ctx: &ctx, hint: type)
        bindStructFields(prefix: target, from: value, value: lowered, layout: layout, env: &env, ctx: &ctx)
    }

    private static func blockHasReturn(_ block: BlockExpr) -> Bool {
        let probe = ReturnProbe()
        probe.scan(block)
        return probe.found
    }

    /// Byte length of a string literal or element count of an array literal, as passed to a `Span<T>` parameter.
    static func literalSpanCount(_ expr: Expr) -> Int? {
        switch expr {
            case .stringLit(let raw):
                return StringLiteral.byteCount(raw)
            case .arrayLit(let elems):
                return elems.count
            default:
                return nil
        }
    }
}

/// Finds a `return` statement anywhere in a block, including nested blocks and closures.
private final class ReturnProbe {
    var found = false

    func scan(_ block: BlockExpr) {
        let nested = ExprRewriter(
            blocks: { [unowned self] inner in
                self.scan(inner)
                return inner
            },
            { $0 }
        )
        for stmt in block.statements {
            if case .returnStmt = stmt { found = true }
            _ = nested.stmt(stmt)
        }
        if let trailing = block.trailingExpr { _ = nested.expr(trailing) }
    }
}
