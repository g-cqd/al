internal import AlCheck
internal import AlParse

/// Runtime header declarations (`os_unfair_lock`, `dispatch_semaphore`, `pthread`, `calloc`/`mmap`,
/// `timingsafe_*`, SIMD/ObjC intrinsics) and `Semaphore` / type-level runtime call routing.
extension LLVMEmitter {
    struct RuntimeRequirements {
        var needsUnfairLock: Bool = false
        var needsDispatchSem: Bool = false
        var needsPthread: Bool = false
        var needsHeapAlloc: Bool = false
        var needsMmap: Bool = false
        var needsTimingSafe: Bool = false
        var needsVolatileMemset: Bool = false
        var needsObjC: Bool = false
        var simdIntrinsics: Set<String> = []
        var actorLocks: Set<String> = []
        var workerTypeDefs: [String] = []
        var workerThunks: [String] = []
        var nextWorkerId: Int = 0
    }

    static func emitRuntimeHeader(_ reqs: RuntimeRequirements) -> String {
        var out = ""
        if !reqs.workerTypeDefs.isEmpty {
            out += reqs.workerTypeDefs.joined(separator: "\n") + "\n\n"
        }
        if reqs.needsUnfairLock {
            out += """
                declare void @os_unfair_lock_lock(ptr)
                declare void @os_unfair_lock_unlock(ptr)
                declare zeroext i1 @os_unfair_lock_trylock(ptr)

                """
        }
        if reqs.needsDispatchSem {
            out += """
                declare ptr @dispatch_semaphore_create(i64)
                declare i64 @dispatch_semaphore_wait(ptr, i64)
                declare i64 @dispatch_semaphore_signal(ptr)
                declare void @dispatch_release(ptr)

                """
        }
        if reqs.needsPthread {
            out += """
                declare i32 @pthread_create(ptr, ptr, ptr, ptr)
                declare i32 @pthread_join(ptr, ptr)

                """
        }
        if reqs.needsHeapAlloc {
            out += """
                declare ptr @calloc(i64, i64)
                declare void @free(ptr)

                """
        }
        if reqs.needsMmap {
            out += """
                declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
                declare i32 @munmap(ptr, i64)

                """
        }
        if reqs.needsTimingSafe {
            out += """
                declare i64 @timingsafe_enable_if_supported()
                declare void @timingsafe_restore_if_supported(i64)

                """
        }
        if reqs.needsVolatileMemset {
            out += "declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)\n\n"
        }
        out += emitObjCHeader(reqs.needsObjC)
        if !reqs.simdIntrinsics.isEmpty {
            out += reqs.simdIntrinsics.sorted().joined(separator: "\n") + "\n\n"
        }
        for actor in reqs.actorLocks.sorted() {
            out += "@__al_actor_lock_\(actor) = internal global i32 0, align 4\n"
        }
        if !reqs.actorLocks.isEmpty { out += "\n" }
        return out
    }

    /// Intercepts type-level runtime & timing-safety intrinsics (`ConstantTime`, `ObjC`, `HeapBuf`, `Semaphore`, `TaskGroup`).
    static func tryEmitTypeRuntimeCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        if case .member(.ident("ConstantTime"), let method) = callee {
            return emitConstantTimeIntrinsic(method: method, args: args, into: &ir)
        }
        if case .member(.ident("ObjC"), let method) = callee {
            return tryEmitObjCCall(method: method, args: args, into: &ir)
        }
        if case .member(.ident("HeapBuf"), let method) = callee,
            case .ident(let bufName)? = args.first?.value,
            let slot = ir.locals[bufName]
        {
            return emitHeapReleaseIntrinsic(method: method, slot: slot, into: &ir)
        }
        if case .member(.ident("Semaphore"), "create") = callee {
            return emitSemaphoreCreate(args: args, into: &ir)
        }
        if case .member(.genericType("TaskGroup", _), "run") = callee {
            return emitTaskGroupRun(args: args, into: &ir)
        }
        if case .member(.ident("TaskGroup"), "run") = callee {
            return emitTaskGroupRun(args: args, into: &ir)
        }
        return nil
    }

    /// Intercepts instance-level `Semaphore` blocking methods (`wait`, `try_wait`, `signal`, `destroy`).
    static func tryEmitSemaphoreCall(
        slot: LocalSlot,
        methodName: String,
        into ir: inout IRBuilder
    ) -> String? {
        guard slot.isPointer, structTypeName(slot.type) == "Semaphore" else { return nil }
        ir.runtime.needsDispatchSem = true
        let handlePtr = ir.fresh("sem_hptr")
        let rawHandle = ir.fresh("sem_h")
        let opaquePtr = ir.fresh("sem_ptr")
        ir.emit("\(handlePtr) = getelementptr inbounds %struct.Semaphore, ptr \(slot.irName), i32 0, i32 0")
        ir.emit("\(rawHandle) = load i64, ptr \(handlePtr)")
        ir.emit("\(opaquePtr) = inttoptr i64 \(rawHandle) to ptr")

        switch methodName {
            case "wait":
                let rc = ir.fresh("sem_w")
                ir.emit("\(rc) = call i64 @dispatch_semaphore_wait(ptr \(opaquePtr), i64 -1)")
                return rc
            case "try_wait":
                let rc = ir.fresh("sem_tw")
                let ok = ir.fresh("sem_ok")
                ir.emit("\(rc) = call i64 @dispatch_semaphore_wait(ptr \(opaquePtr), i64 0)")
                ir.emit("\(ok) = icmp eq i64 \(rc), 0")
                return ok
            case "signal":
                let rc = ir.fresh("sem_s")
                ir.emit("\(rc) = call i64 @dispatch_semaphore_signal(ptr \(opaquePtr))")
                return rc
            case "destroy":
                ir.emit("call void @dispatch_release(ptr \(opaquePtr))")
                return "0"
            default:
                return nil
        }
    }

    private static func emitSemaphoreCreate(args: [CallArg], into ir: inout IRBuilder) -> String {
        ir.runtime.needsDispatchSem = true
        let initExpr = args.first(where: { $0.label == "initial" })?.value ?? args.first?.value
        let capExpr = args.first(where: { $0.label == "capacity" })?.value ?? initExpr
        let initVal: String
        if let initExpr {
            let raw = emitExpr(initExpr, hint: .i64, into: &ir)
            initVal = coerceValue(raw, from: inferExprType(initExpr, ir: ir, hint: .i64), to: .i64, into: &ir)
        } else {
            initVal = "0"
        }
        let capVal: String
        if let capExpr {
            let raw = emitExpr(capExpr, hint: .u32, into: &ir)
            capVal = coerceValue(raw, from: inferExprType(capExpr, ir: ir, hint: .u32), to: .u32, into: &ir)
        } else {
            capVal = "1"
        }

        let semPtr = ir.fresh("sem_raw")
        let semInt = ir.fresh("sem_i64")
        let s1 = ir.fresh("sem_aggA")
        let s2 = ir.fresh("sem_aggB")
        ir.emit("\(semPtr) = call ptr @dispatch_semaphore_create(i64 \(initVal))")
        ir.emit("\(semInt) = ptrtoint ptr \(semPtr) to i64")
        ir.emit("\(s1) = insertvalue %struct.Semaphore undef, i64 \(semInt), 0")
        ir.emit("\(s2) = insertvalue %struct.Semaphore \(s1), i32 \(capVal), 1")
        return s2
    }
}
