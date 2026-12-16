internal import AlParse

extension Checker {
    static func checkFunctionBodyAndLeaks(_ fn: FunctionDecl, ctx: inout FunctionContext) {
        checkSpecLiterals(fn.spec, ctx: &ctx)
        let bodyTy = checkBlock(fn.body, ctx: &ctx)
        if let retTy = ctx.fnSigs[ctx.fnName]?.returnType {
            if case .span = retTy.unwrappedSecret, let trail = fn.body.trailingExpr,
                !exprDerivesFromInputSpan(trail, ctx: ctx)
            {
                ctx.error(
                    "cannot return span derived from local storage from '\(ctx.fnName)'; returned span must derive from the input Span parameter"
                )
            }
            checkReturnValueTypeAndLiteral(fn.body.trailingExpr, expected: retTy, actual: bodyTy, ctx: &ctx)
            if bodyTy.isSecret && !retTy.isSecret {
                ctx.error("cannot return 'secret' value from public function '\(ctx.fnName)'")
            }
            if bodyTy.isUntrusted && !retTy.isUntrusted {
                ctx.error(
                    "cannot return 'untrusted' value from trusted function '\(ctx.fnName)' without 'reflect.endorse(...)'"
                )
            }
        }
        for leaked in ctx.unconsumedLinear.sorted() {
            ctx.error("linear value '\(leaked)' is never consumed before function exit")
        }
    }
}
