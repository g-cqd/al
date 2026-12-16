internal import AlParse

/// Tracks active `defer` nesting, inner loop depth, and early-return linear snapshots.
struct DeferCheckState {
    var depth: Int = 0
    var loopDepth: Int = 0
    var linearBaselines: [Set<String>] = []
    var deferBaselines: [Int] = []
    var returnUnconsumed: [Set<String>] = []
    var returnConsumed: [Set<String>] = []
}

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
        let savedDepth = ctx.deferState.depth
        let savedLoopDepth = ctx.deferState.loopDepth
        ctx.deferState.depth += 1
        ctx.deferState.loopDepth = 0
        ctx.deferState.linearBaselines.append(ctx.unconsumedLinear)
        ctx.deferState.deferBaselines.append(ctx.activeDeferBlocks.count)
        ctx.deferState.returnUnconsumed.append([])
        ctx.deferState.returnConsumed.append([])
        if let errorBinding {
            if ctx.thrownType == nil, ctx.catchDepth == 0 {
                ctx.error(
                    "'defer { \(errorBinding) in ... }' requires a 'throws' function or enclosing 'do { ... } catch' block"
                )
            }
            ctx.env[errorBinding] = deferErrorOptionalType(ctx: ctx)
        }
        _ = checkBlock(body, ctx: &ctx)
        _ = ctx.deferState.linearBaselines.popLast()
        _ = ctx.deferState.deferBaselines.popLast()
        let earlyUnconsumed = ctx.deferState.returnUnconsumed.popLast() ?? []
        let earlyConsumed = ctx.deferState.returnConsumed.popLast() ?? []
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
        ctx.deferState.depth = savedDepth
        ctx.deferState.loopDepth = savedLoopDepth
    }

    static func checkReturnInDefer(_ expr: Expr?, ctx: inout FunctionContext) {
        if expr != nil {
            ctx.error("'return' inside a 'defer' block cannot return a value (use bare 'return' to exit this defer)")
            if let expr { _ = checkExpr(expr, ctx: &ctx) }
            return
        }
        let outerLinear = ctx.deferState.linearBaselines.last ?? []
        let deferBase = ctx.deferState.deferBaselines.last ?? ctx.activeDeferBlocks.count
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
        if !ctx.deferState.returnUnconsumed.isEmpty {
            let idx = ctx.deferState.returnUnconsumed.count - 1
            ctx.deferState.returnUnconsumed[idx].formUnion(sim.unconsumedLinear.intersection(outerLinear))
            if ctx.deferState.returnConsumed[idx].isEmpty {
                ctx.deferState.returnConsumed[idx] = sim.consumedLinear
            } else {
                ctx.deferState.returnConsumed[idx].formIntersection(sim.consumedLinear)
            }
        }
    }

    static func checkForLoopInStmt(_ stmt: Stmt, ctx: inout FunctionContext) {
        if ctx.deferState.depth > 0 { ctx.deferState.loopDepth += 1 }
        defer { if ctx.deferState.depth > 0 { ctx.deferState.loopDepth -= 1 } }
        switch stmt {
            case .forRange(let loop):
                // Bounds are `usize`: a negative literal would wrap to ~2^64 and run nothing.
                for bound in [loop.start, loop.end] where isNegativeIntLiteral(bound) {
                    ctx.error("for-range bound cannot be negative: bounds are 'usize'")
                }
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

    static func isNegativeIntLiteral(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit(let v): v < 0
            case .unary(.neg, .intLit(let v)): v > 0
            case .unary(.neg, .cast(.intLit(let v), _)), .cast(.unary(.neg, .intLit(let v)), _): v > 0
            default: false
        }
    }

    static func checkBindingInit(
        val: Expr,
        declared: AlType?,
        isAsyncLet: Bool,
        ctx: inout FunctionContext
    ) -> AlType {
        if let decl = declared, case .fnType(let expParams, let expRet) = decl.unwrappedSecret {
            if case .closure(let cParams, let cBody) = val {
                return checkClosureWithExpected(
                    params: cParams,
                    body: cBody,
                    expectedParams: expParams,
                    expectedReturn: expRet,
                    ctx: &ctx
                )
            }
            if case .block(let bBody) = val, expParams.isEmpty {
                return checkClosureWithExpected(
                    params: [],
                    body: bBody,
                    expectedParams: [],
                    expectedReturn: expRet,
                    ctx: &ctx
                )
            }
        }
        if isAsyncLet {
            // The initializer runs on another task, concurrently with the rest of this function.
            return checkDetached(.asyncLet, ctx: &ctx) { checkExpr(val, ctx: &$0) }
        }
        return checkExpr(val, ctx: &ctx)
    }
}
