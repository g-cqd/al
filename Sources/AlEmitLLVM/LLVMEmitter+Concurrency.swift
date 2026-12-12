internal import AlCheck
internal import AlParse

/// Hardware concurrency lowering for Lane-2 LLVM IR:
///   - `Atomic<T>` (`load` -> `LDAR`, `store` -> `STLR`, `fetch_add`/`fetch_sub` -> ARM64 LSE `LDADDAL`,
///     `compare_exchange` -> ARM64 LSE `CASAL`)
///   - `Mutex<T>` (`with_lock { val in ... }` -> direct Darwin `os_unfair_lock_lock` / `os_unfair_lock_unlock`
///     with zero-cost inline closure body!)
extension LLVMEmitter {
    static func inferTrailingType(_ block: BlockExpr, ir: IRBuilder, fallback: AlType) -> AlType {
        guard let trailing = block.trailingExpr else { return fallback }
        return inferExprType(trailing, ir: ir, hint: fallback)
    }

    static func functionAttributes(
        for fn: FunctionDecl,
        sig: FunctionSignature,
        hasNativeExterns: Bool
    ) -> String {
        var attrs = ["nounwind"]
        let effects = Set(fn.spec?.effects ?? [])
        if effects.contains(.constantTime) {
            attrs.append("speculative_load_hardening")
        }
        let mayDiverge =
            effects.contains(.div) || effects.contains(.unsafe) || effects.contains(.async)
            || fn.isAsync || fn.isolation.canonicalActorName != nil
            || fn.name.hasPrefix("__al_test_")
        let hasClosureParam = sig.params.contains {
            if case .fnType = $0.unwrappedSecret { return true }
            return false
        }
        let hasSideEffect =
            hasClosureParam
            || effects.contains {
                switch $0 {
                    case .io, .alloc, .unsafe, .async, .constantTime: return true
                    default: return false
                }
            } || blockHasRuntimeCall(fn.body)
        let hasMut = fn.params.contains { $0.mode == .mut }
        let hasPtrParam =
            fn.params.contains { $0.name == "self" }
            || sig.params.contains {
                if case .span = $0.unwrappedSecret { return true }
                return false
            }
        if !mayDiverge && !hasSideEffect && !hasNativeExterns {
            attrs.append("willreturn")
            if !hasMut && !hasPtrParam {
                attrs.append("memory(none)")
            } else if !hasMut {
                attrs.append("memory(argmem: read)")
            }
        }
        let isLeaf = !blockHasLoop(fn.body)
        if isLeaf && fn.body.statements.count <= 4 {
            attrs.append("inlinehint")
        }
        return attrs.joined(separator: " ")
    }

    private static func blockHasRuntimeCall(_ block: BlockExpr) -> Bool {
        func exprUsesRuntime(_ expr: Expr) -> Bool {
            switch expr {
                case .call(let callee, _, let args):
                    if case .member(.ident(let base), _) = callee,
                        base == "ObjC" || base == "RawBuf" || base == "HeapBuf" || base == "TaskGroup"
                            || base == "ConstantTime" || base == "Metal" || base == "MetalDevice"
                            || base == "MetalQueue" || base == "MetalBuffer" || base == "MetalPipeline"
                            || base == "MetalEncoder"
                    {
                        return true
                    }
                    return exprUsesRuntime(callee) || args.contains { exprUsesRuntime($0.value) }
                case .member(let base, _): return exprUsesRuntime(base)
                case .unary(_, let inner), .cast(let inner, _), .awaitExpr(let inner),
                    .moveExpr(let inner), .mutExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner):
                    return exprUsesRuntime(inner)
                case .doCatch(let b, _, let c):
                    return blockHasRuntimeCall(b) || blockHasRuntimeCall(c)
                case .binary(_, let lhs, let rhs): return exprUsesRuntime(lhs) || exprUsesRuntime(rhs)
                case .ifExpr(let cond, let thenB, let elseB):
                    return exprUsesRuntime(cond) || blockHasRuntimeCall(thenB)
                        || (elseB.map(blockHasRuntimeCall) ?? false)
                case .block(let b): return blockHasRuntimeCall(b)
                default: return false
            }
        }
        for stmt in block.statements {
            switch stmt {
                case .asyncLetBind: return true
                case .letBind(_, _, let value), .varBind(_, _, let value),
                    .assign(_, _, let value), .memberAssign(_, _, _, let value):
                    if exprUsesRuntime(value) { return true }
                case .indexAssign(_, let idx, let value):
                    if exprUsesRuntime(idx) || exprUsesRuntime(value) { return true }
                case .returnStmt(let expr): if let expr, exprUsesRuntime(expr) { return true }
                case .expr(let expr): if exprUsesRuntime(expr) { return true }
                case .forRange(let loop):
                    if exprUsesRuntime(loop.start) || exprUsesRuntime(loop.end) || blockHasRuntimeCall(loop.body) {
                        return true
                    }
                case .forCond(let loop):
                    if exprUsesRuntime(loop.cond) || blockHasRuntimeCall(loop.body) { return true }
                case .deferStmt(_, let body):
                    if blockHasRuntimeCall(body) { return true }
                case .throwStmt(let e):
                    if exprUsesRuntime(e) { return true }
                case .breakStmt, .continueStmt: break
            }
        }
        return block.trailingExpr.map(exprUsesRuntime) ?? false
    }

    private static func blockHasLoop(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .forRange, .forCond: return true
                case .expr(.ifExpr(_, let t, let e)):
                    if blockHasLoop(t) || (e.map(blockHasLoop) ?? false) { return true }
                default: break
            }
        }
        return false
    }

    /// Translates FormalSAT-proven `spec { ensures result <= K }` into LLVM `noundef range(iN 0, K+1)`!
    static func returnAttributes(for fn: FunctionDecl, returnType: AlType) -> String {
        let base = returnType.unwrappedSecret
        if base == .bool { return "noundef zeroext " }
        guard base.isInt else { return "" }
        guard let width = base.portableBitWidth, !base.isSignedInt else { return "noundef " }
        let irW = base == .usize ? 64 : width
        for ens in fn.spec?.ensures ?? [] {
            if case .binary(.le, .ident("result"), .intLit(let hi)) = ens, hi >= 0 {
                let maxVal: Int64 = irW == 8 ? 255 : (irW == 16 ? 65535 : Int64.max - 1)
                if hi < maxVal {
                    return "noundef range(i\(irW) 0, \(hi + 1)) "
                }
            }
        }
        return "noundef "
    }

    static func emitConcurrencyExternsIfNeeded(in module: CheckedModule) -> String {
        let usesMutex = module.structLayouts.keys.contains { $0.hasPrefix("Mutex__") }
        guard usesMutex else { return "" }
        return """
            declare void @os_unfair_lock_lock(ptr)
            declare void @os_unfair_lock_unlock(ptr)
            declare zeroext i1 @os_unfair_lock_trylock(ptr)

            """
    }

    static func specializeTypeName(_ base: String, args: [TypeExpr]) -> String? {
        guard !args.isEmpty else { return nil }
        var parts: [String] = []
        for arg in args {
            switch arg {
                case .intConstant(let v):
                    parts.append("\(v)")
                case .named(let n, let inner) where inner.isEmpty:
                    if n.count == 1, n.first?.isUppercase == true { return nil }
                    parts.append(n)
                default:
                    return nil
            }
        }
        return "\(base)__\(parts.joined(separator: "__"))"
    }

    /// Intercepts hardware-intrinsic concurrency calls on `Atomic<T>` and `Mutex<T>`.
    /// Returns `nil` for normal calls so standard dispatch proceeds untouched.
    static func tryEmitConcurrencyCall(
        baseName: String,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard let slot = ir.locals[baseName],
            slot.isPointer,
            let owner = structTypeName(slot.type),
            let layout = ir.structLayouts[owner]
        else { return nil }

        if owner.hasPrefix("Atomic__"), let field = layout.field("value") {
            return emitAtomicIntrinsic(
                slot: slot,
                owner: owner,
                valueType: field.type,
                methodName: methodName,
                args: args,
                into: &ir
            )
        }
        if owner.hasPrefix("Mutex__"), let field = layout.field("value"), methodName == "with_lock" {
            ir.runtime.needsUnfairLock = true
            return emitMutexWithLock(
                slot: slot,
                owner: owner,
                valueType: field.type,
                args: args,
                into: &ir
            )
        }
        if owner == "Semaphore" {
            return tryEmitSemaphoreCall(slot: slot, methodName: methodName, into: &ir)
        }
        return nil
    }

    private static func emitAtomicIntrinsic(
        slot: LocalSlot,
        owner: String,
        valueType: AlType,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        let irTy = llvmType(valueType, layouts: ir.structLayouts)
        let align = max(bitWidth(valueType) / 8, 1)
        let gep = ir.fresh("atom_ptr")
        ir.emit("\(gep) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 0")

        switch methodName {
            case "load":
                let dst = ir.fresh("aload")
                ir.emit("\(dst) = load atomic \(irTy), ptr \(gep) acquire, align \(align)")
                return dst

            case "store":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                ir.emit("store atomic \(irTy) \(val), ptr \(gep) release, align \(align)")
                return "0"

            case "fetch_add", "fetch_sub":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let op = methodName == "fetch_add" ? "add" : "sub"
                let old = ir.fresh("armw")
                ir.emit("\(old) = atomicrmw \(op) ptr \(gep), \(irTy) \(val) acq_rel, align \(align)")
                return old

            case "compare_exchange":
                guard args.count >= 2 else { return "0" }
                let expExpr = args.first(where: { $0.label == "expected" })?.value ?? args[0].value
                let desExpr = args.first(where: { $0.label == "desired" })?.value ?? args[1].value
                let rawExp = emitExpr(expExpr, hint: valueType, into: &ir)
                let exp = coerceValue(
                    rawExp,
                    from: inferExprType(expExpr, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let rawDes = emitExpr(desExpr, hint: valueType, into: &ir)
                let des = coerceValue(
                    rawDes,
                    from: inferExprType(desExpr, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let pair = ir.fresh("cmpxchg")
                let ok = ir.fresh("cxok")
                ir.emit("\(pair) = cmpxchg ptr \(gep), \(irTy) \(exp), \(irTy) \(des) acq_rel acquire, align \(align)")
                ir.emit("\(ok) = extractvalue { \(irTy), i1 } \(pair), 1")
                return ok

            default:
                return nil
        }
    }

    private static func emitMutexWithLock(
        slot: LocalSlot,
        owner: String,
        valueType: AlType,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard let closureArg = args.first?.value, case .closure(let params, let body) = closureArg else {
            return "0"
        }
        let lockPtr = ir.fresh("lock_ptr")
        let valPtr = ir.fresh("val_ptr")
        ir.emit("\(lockPtr) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 0")
        ir.emit("\(valPtr) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 1")
        if ir.platform == .linuxX86_64 {
            let lrc = ir.fresh("mlk")
            ir.emit("\(lrc) = call i32 @pthread_mutex_lock(ptr \(lockPtr))")
        } else {
            ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
        }

        let savedLocals = ir.locals
        if let paramName = params.first {
            ir.locals[paramName] = LocalSlot(irName: valPtr, type: valueType, isPointer: true, lenName: nil)
        }
        let result = emitBlock(body, targetType: valueType, into: &ir)
        ir.locals = savedLocals
        if ir.platform == .linuxX86_64 {
            let urc = ir.fresh("mulk")
            ir.emit("\(urc) = call i32 @pthread_mutex_unlock(ptr \(lockPtr))")
        } else {
            ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
        }
        return result
    }
}
