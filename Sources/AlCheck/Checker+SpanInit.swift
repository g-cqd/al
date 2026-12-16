internal import AlParse

extension Checker {
    /// Maximum element count automatically placed on the stack for `Span<T>(capacity: N)` /
    /// `Span<T>(repeating: v, count: N)` when `N` is a compile-time constant literal.
    private static let maxAutoStackSpanElements: Int64 = 4096

    /// Rewrites ergonomic `Span<T>` constructors so callers never have to manually pick
    /// `StackBuf.alloc*` vs `HeapBuf.alloc*` / `HeapBuf.mmap*` or write manual `defer { HeapBuf.free(...) }`:
    ///
    /// - `var buf = Span<u8>(capacity: 32)` / `var buf: Span<u8> = .(capacity: 32)`:
    ///   - Constant `1 <= N <= 4096` → zero-heap `StackBuf.alloc*(N)` (exact `FormalSAT` length `N`).
    ///   - Dynamic `n` or `N > 4096` → `HeapBuf.alloc*(n)` + automatic `defer { HeapBuf.free(buf) }`.
    /// - `var buf = Span<u8>(repeating: 0xa3, count: 200)` / `var buf: Span<u8> = .(repeating: 0xa3, count: 200)`:
    ///   - Allocates stack (constant `<= 4096`) or heap (+ auto `defer { HeapBuf.free(buf) }`) and fills in a loop.
    /// - `var buf = Span<u8>(heap: n)` → `HeapBuf.alloc*(n)` + automatic `defer { HeapBuf.free(buf) }`.
    /// - `var buf = Span<u8>(stack: n)` → `StackBuf.alloc*(n)` (always stack, any count, no cleanup needed).
    /// - `var buf = Span<u64>(mapped: 256)` (or `mmap:`) → `HeapBuf.mmap_u64(256)` + automatic
    ///   `defer { HeapBuf.munmap_u64(buf) }`.
    static func tryEmitSpanConstructorBinding(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) -> Bool {
        guard let (spanTypeExpr, elemTypeExpr, args) = matchSpanConstructor(spec) else { return false }
        var unusedDiags: [CheckDiagnostic] = []
        let elemAlTy = resolveType(
            elemTypeExpr,
            linearTypes: ctx.linearTypes,
            enumNames: ctx.enumNames,
            fn: "",
            into: &unusedDiags
        )
        guard let plan = planSpanAllocation(args: args, elemType: elemAlTy, env: env, ctx: &ctx) else {
            return false
        }
        ctx.flushPreStmts(into: &out)
        env[spec.name] = .span(elemAlTy)

        let needsFill = plan.repeatValue != nil
        let targetName = (spec.isVar || !needsFill) ? spec.name : ctx.freshTemp("span")
        let bindStmt: Stmt =
            if spec.isVar || needsFill {
                .varBind(name: targetName, type: spanTypeExpr, value: plan.allocExpr)
            } else {
                .letBind(name: targetName, type: spanTypeExpr, value: plan.allocExpr)
            }
        out.append(bindStmt)

        if let releaseCall = plan.autoReleaseCall(targetName: targetName) {
            out.append(.deferStmt(onError: false, body: BlockExpr(statements: [], trailingExpr: releaseCall)))
        }
        if let fillVal = plan.repeatValue {
            let idxVar = ctx.freshTemp("fill")
            let body = BlockExpr(
                statements: [.indexAssign(target: targetName, index: .ident(idxVar), value: fillVal)],
                trailingExpr: nil
            )
            out.append(
                .forRange(
                    ForRangeStmt(
                        binding: idxVar,
                        start: .intLit(0),
                        end: plan.countExpr,
                        inclusive: false,
                        invariant: nil,
                        limit: nil,
                        body: body
                    )
                )
            )
        }
        if !spec.isVar, targetName != spec.name {
            out.append(.letBind(name: spec.name, type: spanTypeExpr, value: .ident(targetName)))
        }
        return true
    }

    private struct SpanAllocPlan {
        enum Cleanup {
            case none
            case heapFree
            case munmap(isU64: Bool)
        }
        let allocExpr: Expr
        let countExpr: Expr
        let repeatValue: Expr?
        let cleanup: Cleanup

        func autoReleaseCall(targetName: String) -> Expr? {
            switch cleanup {
                case .none:
                    return nil
                case .heapFree:
                    return .call(
                        callee: .member(base: .ident("HeapBuf"), name: "free"),
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: .ident(targetName))]
                    )
                case .munmap(let isU64):
                    let fn = isU64 ? "munmap_u64" : "munmap"
                    return .call(
                        callee: .member(base: .ident("HeapBuf"), name: fn),
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: .ident(targetName))]
                    )
            }
        }
    }

    private static func matchSpanConstructor(
        _ spec: BindingRewriteSpec
    ) -> (spanType: TypeExpr, elemType: TypeExpr, args: [CallArg])? {
        // Form 1: `var buf = Span<u8>(capacity: 32)` or `var buf: Span<u8> = Span<u8>(repeating: 0, count: 16)`
        if case .call(.ident("Span"), let gArgs, let args) = spec.val, let elem = gArgs.first, !args.isEmpty {
            let spanTy = spec.ty ?? .named(name: "Span", args: [elem])
            return (spanTy, elem, args)
        }
        // Form 2: `var buf: Span<u8> = .(capacity: 32)` / `.(repeating: 0, count: 16)` / `.(heap: n)` / `.(mmap: n)`
        if let ty = spec.ty, case .named("Span", let gArgs) = ty, let elem = gArgs.first,
            case .contextualInit(let args) = spec.val, !args.isEmpty
        {
            return (ty, elem, args)
        }
        return nil
    }

    private static func planSpanAllocation(
        args: [CallArg],
        elemType: AlType,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> SpanAllocPlan? {
        let allocMethod = stackBufAllocMethod(for: elemType)
        // `Span<T>(capacity: N)` or `Span<T>(N)`
        if args.count == 1, args[0].label == "capacity" || args[0].label == nil {
            let countExpr = rewriteExprSugar(args[0].value, env: env, ctx: &ctx)
            let useStack = isSmallConstPositiveInt(countExpr)
            let base = useStack ? "StackBuf" : "HeapBuf"
            let alloc = Expr.call(
                callee: .member(base: .ident(base), name: allocMethod),
                genericArgs: [],
                args: [CallArg(label: nil, mode: .borrow, value: countExpr)]
            )
            return SpanAllocPlan(
                allocExpr: alloc,
                countExpr: countExpr,
                repeatValue: nil,
                cleanup: useStack ? .none : .heapFree
            )
        }
        // `Span<T>(stack: N)`: always on the stack, released with the enclosing frame.
        if args.count == 1, args[0].label == "stack" {
            let countExpr = rewriteExprSugar(args[0].value, env: env, ctx: &ctx)
            let alloc = Expr.call(
                callee: .member(base: .ident("StackBuf"), name: allocMethod),
                genericArgs: [],
                args: [CallArg(label: nil, mode: .borrow, value: countExpr)]
            )
            return SpanAllocPlan(allocExpr: alloc, countExpr: countExpr, repeatValue: nil, cleanup: .none)
        }
        // `Span<T>(heap: N)`
        if args.count == 1, args[0].label == "heap" {
            let countExpr = rewriteExprSugar(args[0].value, env: env, ctx: &ctx)
            let alloc = Expr.call(
                callee: .member(base: .ident("HeapBuf"), name: allocMethod),
                genericArgs: [],
                args: [CallArg(label: nil, mode: .borrow, value: countExpr)]
            )
            return SpanAllocPlan(allocExpr: alloc, countExpr: countExpr, repeatValue: nil, cleanup: .heapFree)
        }
        // `Span<T>(mapped: N)` (also spelled `mmap:`): anonymous pages, unmapped when the scope ends. Only byte and
        // 64-bit elements have a mapping intrinsic; anything else is not a span constructor (a check error).
        if args.count == 1, args[0].label == "mapped" || args[0].label == "mmap" {
            let elem = elemType.unwrappedSecret
            guard elem == .u8 || elem == .u64 || elem == .i64 else { return nil }
            let countExpr = rewriteExprSugar(args[0].value, env: env, ctx: &ctx)
            let isU64 = elem == .u64 || elem == .i64
            let mmapFn = isU64 ? "mmap_u64" : "mmap"
            let alloc = Expr.call(
                callee: .member(base: .ident("HeapBuf"), name: mmapFn),
                genericArgs: [],
                args: [CallArg(label: nil, mode: .borrow, value: countExpr)]
            )
            return SpanAllocPlan(
                allocExpr: alloc,
                countExpr: countExpr,
                repeatValue: nil,
                cleanup: .munmap(isU64: isU64)
            )
        }
        // `Span<T>(repeating: val, count: N)`
        if args.count == 2, args[0].label == "repeating", args[1].label == "count" {
            let fillVal = rewriteExprSugar(args[0].value, env: env, ctx: &ctx)
            let countExpr = rewriteExprSugar(args[1].value, env: env, ctx: &ctx)
            let useStack = isSmallConstPositiveInt(countExpr)
            let base = useStack ? "StackBuf" : "HeapBuf"
            let alloc = Expr.call(
                callee: .member(base: .ident(base), name: allocMethod),
                genericArgs: [],
                args: [CallArg(label: nil, mode: .borrow, value: countExpr)]
            )
            return SpanAllocPlan(
                allocExpr: alloc,
                countExpr: countExpr,
                repeatValue: fillVal,
                cleanup: useStack ? .none : .heapFree
            )
        }
        return nil
    }

    private static func isSmallConstPositiveInt(_ expr: Expr) -> Bool {
        if case .intLit(let n) = expr, n > 0, n <= maxAutoStackSpanElements {
            return true
        }
        return false
    }

    static func tryRewriteCreateConstructorSugar(
        callee: Expr,
        genArgs: [TypeExpr],
        args: [CallArg],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        let resolved: (typeName: String, base: Expr)? =
            switch callee {
                case .ident(let tn) where !genArgs.isEmpty:
                    specializedStructName(tn, args: genArgs).map { ($0, Expr.genericType(name: tn, args: genArgs)) }
                case .ident(let tn) where genArgs.isEmpty:
                    (tn, Expr.ident(tn))
                case .genericType(let tn, let gArgs):
                    specializedStructName(tn, args: gArgs).map { ($0, callee) }
                default:
                    nil
            }
        guard let (typeName, baseExpr) = resolved, ctx.hasMethod(typeName, "create") else { return nil }
        if let layout = ctx.structLayouts[typeName] {
            let userFields = layout.fields.filter { !$0.name.hasPrefix("__al_actor_") }
            if args.count == userFields.count,
                zip(args, userFields).allSatisfy({ $0.label == $1.name })
            {
                return nil
            }
        }
        let rArgs = rewriteCallArgs(args, env: env, ctx: &ctx)
        return .call(callee: .member(base: baseExpr, name: "create"), genericArgs: [], args: rArgs)
    }

    static func rewriteStructOrCreateOverload(
        typeName: String,
        fields: [FieldDecl],
        args: [CallArg],
        ctx: OverloadRewriteCtx
    ) -> Expr? {
        let fieldNames = Set(fields.map(\.name))
        let allMatchFields =
            !args.isEmpty
            && args.allSatisfy { arg in
                guard let label = arg.label else { return false }
                return fieldNames.contains(label)
            }
        let hasLabeledArg = args.contains { $0.label != nil }
        if !allMatchFields, hasLabeledArg,
            let cands = ctx.table.candidates["\(typeName).create"], !cands.isEmpty,
            let matched = selectOverload(candidates: cands, args: args, ctx: ctx)
        {
            return .call(
                callee: .member(base: .ident(typeName), name: matched.candidate.mangledName),
                genericArgs: [],
                args: matched.filledArgs
            )
        }
        if allMatchFields || (args.isEmpty && ctx.table.candidates["\(typeName).empty"] == nil) {
            return .call(
                callee: .ident(typeName),
                genericArgs: [],
                args: fillStructFieldDefaults(fields: fields, args: args, ctx: ctx)
            )
        }
        return nil
    }
}
