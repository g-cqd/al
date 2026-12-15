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
