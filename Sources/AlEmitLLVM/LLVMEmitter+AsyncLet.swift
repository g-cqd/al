internal import AlCheck
internal import AlParse

/// Real concurrent value-returning `async let x: T = expr` + `await x` lowering via POSIX `pthread`s.
///
/// Spawns a child POSIX thread immediately at `async let` carrying captured outer locals in a stack-allocated
/// context struct `{ result: T, captures... }`, and idempotently joins via `pthread_join` on first `await x`,
/// returning the typed value `T` directly (zero heap allocation, zero C harness).
extension LLVMEmitter {
    struct AsyncLetHandle {
        let tidPtr: String
        let ctxPtr: String
        let ctxTypeName: String
        let resultType: AlType
        let joinedPtr: String
    }

    static func emitAsyncLetSpawn(name: String, type: AlType, value: Expr, into ir: inout IRBuilder) {
        ir.runtime.needsPthread = true
        let id = ir.runtime.nextWorkerId
        ir.runtime.nextWorkerId += 1
        let ctxTyName = "%__al_al_ctx_\(id)"
        let fnName = "@__al_al_worker_\(id)"

        let exprBlock = BlockExpr(statements: [], trailingExpr: value)
        let captures = collectCaptures(in: exprBlock, excluding: [], locals: ir.locals)
        let resIR = llvmType(type, layouts: ir.structLayouts)

        var fields: [String] = [resIR]
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                fields.append("ptr")
                fields.append("i64")
            } else if cap.slot.isPointer {
                fields.append("ptr")
            } else {
                fields.append(llvmType(cap.slot.type, layouts: ir.structLayouts))
            }
        }
        ir.runtime.workerTypeDefs.append("\(ctxTyName) = type { \(fields.joined(separator: ", ")) }")

        emitAsyncLetWorker(
            ctxTyName: ctxTyName,
            fnName: fnName,
            resultType: type,
            value: value,
            captures: captures,
            into: &ir
        )

        let handle = packAndSpawnAsyncLet(
            ctxTyName: ctxTyName,
            fnName: fnName,
            resultType: type,
            captures: captures,
            into: &ir
        )
        ir.asyncLetHandles[name] = handle
        if !ir.asyncLetScopes.isEmpty {
            ir.asyncLetScopes[ir.asyncLetScopes.count - 1].append(handle)
        }
        ir.locals[name] = LocalSlot(irName: handle.ctxPtr, type: type, isPointer: false, lenName: nil)
    }

    private static func emitAsyncLetWorker(
        ctxTyName: String,
        fnName: String,
        resultType: AlType,
        value: Expr,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) {
        let resIR = llvmType(resultType, layouts: ir.structLayouts)
        var workerIR = IRBuilder(
            platform: ir.platform,
            sanitizeThread: ir.sanitizeThread,
            fnSigs: ir.fnSigs,
            constantValues: ir.constantValues,
            nativeFns: ir.nativeFns,
            structLayouts: ir.structLayouts,
            enumLayouts: ir.enumLayouts,
            stringPool: ir.stringPool,
            runtime: ir.runtime,
            enclosingType: ir.enclosingType,
            currentReturnType: resultType
        )
        var fieldIdx = 1
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                let pPtr = workerIR.fresh("cap_p")
                let pVal = workerIR.fresh("cap_pv")
                let lPtr = workerIR.fresh("cap_l")
                let lVal = workerIR.fresh("cap_lv")
                workerIR.emit("\(pPtr) = getelementptr inbounds \(ctxTyName), ptr %raw_ctx, i32 0, i32 \(fieldIdx)")
                workerIR.emit("\(pVal) = load ptr, ptr \(pPtr)")
                workerIR.emit("\(lPtr) = getelementptr inbounds \(ctxTyName), ptr %raw_ctx, i32 0, i32 \(fieldIdx + 1)")
                workerIR.emit("\(lVal) = load i64, ptr \(lPtr)")
                workerIR.locals[cap.name] = LocalSlot(
                    irName: pVal,
                    type: cap.slot.type,
                    isPointer: false,
                    lenName: lVal
                )
                fieldIdx += 2
            } else if cap.slot.isPointer {
                let cPtr = workerIR.fresh("cap_p")
                let cVal = workerIR.fresh("cap_pv")
                workerIR.emit("\(cPtr) = getelementptr inbounds \(ctxTyName), ptr %raw_ctx, i32 0, i32 \(fieldIdx)")
                workerIR.emit("\(cVal) = load ptr, ptr \(cPtr)")
                workerIR.locals[cap.name] = LocalSlot(irName: cVal, type: cap.slot.type, isPointer: true, lenName: nil)
                fieldIdx += 1
            } else {
                let tyIR = llvmType(cap.slot.type, layouts: ir.structLayouts)
                let cPtr = workerIR.fresh("cap_p")
                let cVal = workerIR.fresh("cap_pv")
                workerIR.emit("\(cPtr) = getelementptr inbounds \(ctxTyName), ptr %raw_ctx, i32 0, i32 \(fieldIdx)")
                workerIR.emit("\(cVal) = load \(tyIR), ptr \(cPtr)")
                workerIR.locals[cap.name] = LocalSlot(irName: cVal, type: cap.slot.type, isPointer: false, lenName: nil)
                fieldIdx += 1
            }
        }
        let rawVal = emitExpr(value, hint: resultType, into: &workerIR)
        let coerced = coerceValue(
            rawVal,
            from: inferExprType(value, ir: workerIR, hint: resultType),
            to: resultType,
            into: &workerIR
        )
        let resSlot = workerIR.fresh("al_res_ptr")
        workerIR.emit("\(resSlot) = getelementptr inbounds \(ctxTyName), ptr %raw_ctx, i32 0, i32 0")
        workerIR.emit("store \(resIR) \(coerced), ptr \(resSlot)")
        workerIR.emitTerminator("ret ptr null")

        ir.stringPool = workerIR.stringPool
        ir.runtime = workerIR.runtime
        let body = (workerIR.entryAllocas + workerIR.lines).joined(separator: "\n")
        let tsanAttr = ir.sanitizeThread ? " sanitize_thread" : ""
        ir.runtime.workerThunks.append(
            "define internal ptr \(fnName)(ptr %raw_ctx) nounwind\(tsanAttr) {\nentry:\n\(body)\n}"
        )
    }

    private static func packAndSpawnAsyncLet(
        ctxTyName: String,
        fnName: String,
        resultType: AlType,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) -> AsyncLetHandle {
        let ctxPtr = ir.fresh("al_ctx")
        let tidPtr = ir.fresh("al_tid")
        let joinedPtr = ir.fresh("al_joined")
        ir.emit("\(ctxPtr) = alloca \(ctxTyName), align 8")
        ir.emit("\(tidPtr) = alloca ptr, align 8")
        ir.emit("\(joinedPtr) = alloca i1, align 1")
        ir.emit("store i1 false, ptr \(joinedPtr)")

        var packIdx = 1
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                let (pVal, lVal) = loadSpanSlotPair(cap.slot, into: &ir)
                let pDst = ir.fresh("pk_p")
                let lDst = ir.fresh("pk_l")
                ir.emit("\(pDst) = getelementptr inbounds \(ctxTyName), ptr \(ctxPtr), i32 0, i32 \(packIdx)")
                ir.emit("store ptr \(pVal), ptr \(pDst)")
                ir.emit("\(lDst) = getelementptr inbounds \(ctxTyName), ptr \(ctxPtr), i32 0, i32 \(packIdx + 1)")
                ir.emit("store i64 \(lVal), ptr \(lDst)")
                packIdx += 2
            } else if cap.slot.isPointer {
                let dst = ir.fresh("pk_p")
                ir.emit("\(dst) = getelementptr inbounds \(ctxTyName), ptr \(ctxPtr), i32 0, i32 \(packIdx)")
                ir.emit("store ptr \(cap.slot.irName), ptr \(dst)")
                packIdx += 1
            } else {
                let tyIR = llvmType(cap.slot.type, layouts: ir.structLayouts)
                let dst = ir.fresh("pk_v")
                ir.emit("\(dst) = getelementptr inbounds \(ctxTyName), ptr \(ctxPtr), i32 0, i32 \(packIdx)")
                ir.emit("store \(tyIR) \(cap.slot.irName), ptr \(dst)")
                packIdx += 1
            }
        }
        let rc = ir.fresh("al_rc")
        let spawnFailed = ir.fresh("al_fail")
        ir.emit("\(rc) = call i32 @pthread_create(ptr \(tidPtr), ptr null, ptr \(fnName), ptr \(ctxPtr))")
        ir.emit("\(spawnFailed) = icmp ne i32 \(rc), 0")
        ir.emit("store i1 \(spawnFailed), ptr \(joinedPtr)")

        return AsyncLetHandle(
            tidPtr: tidPtr,
            ctxPtr: ctxPtr,
            ctxTypeName: ctxTyName,
            resultType: resultType,
            joinedPtr: joinedPtr
        )
    }

    static func emitAsyncLetJoinOnly(handle: AsyncLetHandle, into ir: inout IRBuilder) {
        guard !ir.terminated else { return }
        let already = ir.fresh("al_done")
        let doJoin = ir.freshLabel("al_join")
        let afterJoin = ir.freshLabel("al_ready")
        ir.emit("\(already) = load i1, ptr \(handle.joinedPtr)")
        ir.emitTerminator("br i1 \(already), label %\(afterJoin), label %\(doJoin)")

        ir.label(doJoin)
        let tid = ir.fresh("al_tid_v")
        let jrc = ir.fresh("al_jrc")
        ir.emit("\(tid) = load ptr, ptr \(handle.tidPtr)")
        // H4 + RT-34 Addendum: release any held actor lock around `pthread_join` ONLY on the actual
        // un-joined wait path (covers explicit `await`, normal block exit, early return/throw/break/continue,
        // and avoids spurious lock release when a handle was already joined).
        let suspended = emitActorLockReleaseForAwait(into: &ir)
        ir.emit("\(jrc) = call i32 @pthread_join(ptr \(tid), ptr null)")
        if let (desc, savedDepth) = suspended {
            emitActorLockReacquireForAwait(descriptor: desc, savedDepth: savedDepth, into: &ir)
        }
        ir.emit("store i1 true, ptr \(handle.joinedPtr)")
        ir.emitTerminator("br label %\(afterJoin)")

        ir.label(afterJoin)
    }

    static func emitActiveAsyncLetJoins(fromDepth: Int, into ir: inout IRBuilder) {
        guard !ir.terminated, !ir.asyncLetScopes.isEmpty else { return }
        let start = min(max(0, fromDepth), ir.asyncLetScopes.count)
        let scopesToJoin = Array(ir.asyncLetScopes[start...])
        for scope in scopesToJoin.reversed() {
            for handle in scope.reversed() {
                emitAsyncLetJoinOnly(handle: handle, into: &ir)
            }
        }
    }

    static func emitAsyncLetJoin(handle: AsyncLetHandle, into ir: inout IRBuilder) -> String {
        emitAsyncLetJoinOnly(handle: handle, into: &ir)
        let resIR = llvmType(handle.resultType, layouts: ir.structLayouts)
        let resPtr = ir.fresh("al_out_p")
        let resVal = ir.fresh("al_out_v")
        ir.emit("\(resPtr) = getelementptr inbounds \(handle.ctxTypeName), ptr \(handle.ctxPtr), i32 0, i32 0")
        ir.emit("\(resVal) = load \(resIR), ptr \(resPtr)")
        return resVal
    }
}
