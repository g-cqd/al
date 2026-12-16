internal import AlParse

/// Helpers for unified `defer { ... }` / `defer { error in ... }` checking and error-optional naming.
extension Checker {
    static func deferErrorOptionalType(ctx: FunctionContext) -> AlType {
        let errTy: AlType = ctx.caughtErrorType ?? ctx.thrownType ?? .i32
        return .enumType(optionalEnumNameForAlType(errTy))
    }

    public static func optionalEnumNameForAlType(_ ty: AlType) -> String {
        switch ty {
            case .i32: return "__AlOpt_i32"
            case .i64: return "__AlOpt_i64"
            case .i128: return "__AlOpt_i128"
            case .u8: return "__AlOpt_u8"
            case .u16: return "__AlOpt_u16"
            case .u32: return "__AlOpt_u32"
            case .u64: return "__AlOpt_u64"
            case .u128: return "__AlOpt_u128"
            case .usize: return "__AlOpt_usize"
            case .f32: return "__AlOpt_f32"
            case .f64: return "__AlOpt_f64"
            case .bool: return "__AlOpt_bool"
            case .enumType(let n), .structType(let n), .linear(let n):
                return "__AlOpt_\(n)"
            default:
                return "__AlOpt_i32"
        }
    }

    static func checkDeferBody(
        _ body: BlockExpr,
        errorBinding: String?,
        ctx: inout FunctionContext
    ) {
        let savedEnv = ctx.env
        let savedDeferDepth = ctx.deferDepth
        let savedLoopDepth = ctx.loopDepthInDefer
        ctx.deferDepth += 1
        ctx.loopDepthInDefer = 0
        if let errorBinding {
            ctx.env[errorBinding] = deferErrorOptionalType(ctx: ctx)
        }
        _ = checkBlock(body, ctx: &ctx)
        ctx.env = savedEnv
        ctx.deferDepth = savedDeferDepth
        ctx.loopDepthInDefer = savedLoopDepth
    }

    static func checkForLoopInStmt(_ stmt: Stmt, ctx: inout FunctionContext) {
        if ctx.deferDepth > 0 { ctx.loopDepthInDefer += 1 }
        defer { if ctx.deferDepth > 0 { ctx.loopDepthInDefer -= 1 } }
        switch stmt {
            case .forRange(let loop):
                _ = checkExpr(loop.start, ctx: &ctx)
                if checkExpr(loop.end, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control loop bound (timing side-channel)")
                }
                ctx.env[loop.binding] = .usize
                checkLoopBodyLinearSafety(loop.body, ctx: &ctx)
            case .forIn(let loop):
                checkForInStmt(loop, ctx: &ctx)
            case .forCond(let loop):
                if ctx.policy >= .safe, !ctx.allowsDiv, loop.limit == nil {
                    ctx.error("conditional 'for' loop requires a 'limit <expr>' termination bound (or 'effects div')")
                }
                if checkExpr(loop.cond, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control conditional loop (timing side-channel)")
                }
                checkLoopBodyLinearSafety(loop.body, loopCond: loop.cond, ctx: &ctx)
            default:
                break
        }
    }
}
