internal import AlParse

extension Checker {
    /// A `Str` parameter or call result is a pointer to NUL-terminated bytes with no stored length; code generators
    /// have no lowering for its `s.len`, `s[i]` or `for c in s`, which used to compile to the constant 0.
    static let unsupportedStrAccess =
        "this 'Str' has no known length (only literals and locals bound to them do): "
        + "use 'RawBuf.str_byte(s, at: i)', a 'String', or a 'Span<u8>' literal"

    /// A `Str` whose length the code generator cannot know: a literal, or a local bound to one, carries its byte
    /// length; a parameter or call result is only a pointer.
    static func isUnsizedStr(_ expr: Expr, _ ty: AlType, ctx: FunctionContext) -> Bool {
        guard ty.unwrappedSecret == .structType("Str") else { return false }
        return evalConstSpanLen(expr, ctx: ctx) == nil
    }

    static func checkAwait(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        if !ctx.isAsync {
            ctx.error("'await' can only be used inside an 'async' function")
        }
        for held in ctx.unconsumedLinear.sorted() {
            if let ty = ctx.env[held], case .linear(let name) = ty,
                name == "Lock" || name == "ReadLock" || name == "WriteLock" || name == "Permit"
            {
                ctx.error("cannot hold linear synchronization handle '\(held)' (\(name)) across an 'await' suspension")
            }
        }
        let prev = ctx.inAwait
        ctx.inAwait = true
        let ty = checkExpr(inner, ctx: &ctx)
        ctx.inAwait = prev
        return ty
    }

    /// `let` bindings and parameters not passed `mut` cannot be reassigned or written through.
    static func checkMutable(_ target: String, what: String, ctx: inout FunctionContext) {
        guard ctx.immutableBindings.contains(target) else { return }
        ctx.error("cannot \(what) '\(target)': it is a 'let' binding or a parameter not declared 'mut'")
    }
}
