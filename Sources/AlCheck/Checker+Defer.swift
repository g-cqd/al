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
        ctx.deferLinearBaselines.append(ctx.unconsumedLinear)
        ctx.deferDeferBaselines.append(ctx.activeDeferBlocks.count)
        ctx.deferReturnUnconsumed.append([])
        ctx.deferReturnConsumed.append([])
        if let errorBinding {
            if ctx.thrownType == nil, ctx.catchDepth == 0 {
                ctx.error(
                    "'defer { \(errorBinding) in ... }' requires a 'throws' function or enclosing 'do { ... } catch' block"
                )
            }
            ctx.env[errorBinding] = deferErrorOptionalType(ctx: ctx)
        }
        _ = checkBlock(body, ctx: &ctx)
        _ = ctx.deferLinearBaselines.popLast()
        _ = ctx.deferDeferBaselines.popLast()
        let earlyUnconsumed = ctx.deferReturnUnconsumed.popLast() ?? []
        let earlyConsumed = ctx.deferReturnConsumed.popLast() ?? []
        if blockAlwaysExits(body) {
            ctx.unconsumedLinear = earlyUnconsumed
            ctx.consumedLinear = earlyConsumed
        } else if !earlyUnconsumed.isEmpty || !earlyConsumed.isEmpty {
            // Merge early `return` paths from inside `defer` with fallthrough path so an outer linear
            // value consumed ONLY on fallthrough (not on `guard ... else { return }`) stays unconsumed.
            ctx.unconsumedLinear.formUnion(earlyUnconsumed)
            ctx.consumedLinear.formIntersection(earlyConsumed)
        }
        ctx.env = savedEnv
        ctx.deferDepth = savedDeferDepth
        ctx.loopDepthInDefer = savedLoopDepth
    }

    static func checkReturnInDefer(_ expr: Expr?, ctx: inout FunctionContext) {
        if expr != nil {
            ctx.error("'return' inside a 'defer' block cannot return a value (use bare 'return' to exit this defer)")
            if let expr { _ = checkExpr(expr, ctx: &ctx) }
            return
        }
        let outerLinear = ctx.deferLinearBaselines.last ?? []
        let deferBase = ctx.deferDeferBaselines.last ?? ctx.activeDeferBlocks.count
        var sim = ctx
        sim.diagnostics = []
        sim.activeDeferBlocks = []
        if deferBase < ctx.activeDeferBlocks.count {
            for entry in ctx.activeDeferBlocks[deferBase...].reversed() where !entry.onError {
                checkDeferBody(entry.body, errorBinding: entry.errorBinding, ctx: &sim)
            }
        }
        let leakedLocal = sim.unconsumedLinear.subtracting(outerLinear).sorted()
        for leaked in leakedLocal {
            ctx.error("linear value '\(leaked)' is leaked on early 'return' from 'defer'")
        }
        if !ctx.deferReturnUnconsumed.isEmpty {
            let idx = ctx.deferReturnUnconsumed.count - 1
            ctx.deferReturnUnconsumed[idx].formUnion(sim.unconsumedLinear.intersection(outerLinear))
            if ctx.deferReturnConsumed[idx].isEmpty {
                ctx.deferReturnConsumed[idx] = sim.consumedLinear
            } else {
                ctx.deferReturnConsumed[idx].formIntersection(sim.consumedLinear)
            }
        }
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
