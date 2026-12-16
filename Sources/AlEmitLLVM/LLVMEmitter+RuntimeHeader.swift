internal import AlCheck
internal import AlParse

/// Runtime header declarations (`os_unfair_lock`, `dispatch_semaphore`, `pthread`, `calloc`/`mmap`,
/// `timingsafe_*`, SIMD/ObjC intrinsics) and `Semaphore` / type-level runtime call routing.
extension LLVMEmitter {
    struct RuntimeRequirements {
        var needsUnfairLock: Bool = false
        var needsDispatchSem: Bool = false
        var needsPthread: Bool = false
        var needsTaskPool: Bool = false
        var hasNativeSchedYield: Bool = false
        var needsPthreadSelf: Bool = false
        var needsHeapAlloc: Bool = false
        var needsRealloc: Bool = false
        var needsMmap: Bool = false
        var needsTimingSafe: Bool = false
        var needsVolatileMemset: Bool = false
        var bitIntrinsics: Set<String> = []
        var needsTrap: Bool = false
        var needsAssume: Bool = false
        var needsThreadLocalSlot: Bool = false
        var needsUnlikelyBranchWeights: Bool = false
        var needsObjC: Bool = false
        var overflowIntrinsics: Set<String> = []
        var simdIntrinsics: Set<String> = []
        var simdHelpers: [String: String] = [:]
        var actorLocks: Set<String> = []
        var workerTypeDefs: [String] = []
        var workerThunks: [String] = []
        var nextWorkerId: Int = 0
    }

    static func emitRuntimeHeader(_ reqs: RuntimeRequirements, platform: TargetPlatform = .host) -> String {
        var out = ""
        if !reqs.workerTypeDefs.isEmpty {
            out += reqs.workerTypeDefs.joined(separator: "\n") + "\n\n"
        }
        out += emitSyncExterns(reqs, platform: platform)
        out += emitMemoryAndTimingExterns(reqs)
        out += emitObjCHeader(reqs.needsObjC)
        if !reqs.overflowIntrinsics.isEmpty {
            out += reqs.overflowIntrinsics.sorted().joined(separator: "\n") + "\n\n"
        }
        if !reqs.simdIntrinsics.isEmpty {
            out += reqs.simdIntrinsics.sorted().joined(separator: "\n") + "\n\n"
        }
        if !reqs.simdHelpers.isEmpty {
            for key in reqs.simdHelpers.keys.sorted() {
                if let def = reqs.simdHelpers[key] {
                    out += def + "\n\n"
                }
            }
        }
        for actor in reqs.actorLocks.sorted() {
            if platform == .linuxX86_64 {
                out += "@__al_actor_lock_\(actor) = internal global [40 x i8] zeroinitializer, align 8\n"
            } else {
                out += "@__al_actor_lock_\(actor) = internal global i32 0, align 4\n"
            }
            out += "@__al_actor_depth_\(actor) = internal thread_local global i32 0, align 4\n"
        }
        if !reqs.actorLocks.isEmpty { out += "\n" }
        return out
    }

    private static func emitSyncExterns(_ reqs: RuntimeRequirements, platform: TargetPlatform) -> String {
        var out = ""
        if reqs.needsUnfairLock {
            out +=
                platform == .linuxX86_64
                ? "declare i32 @pthread_mutex_lock(ptr)\ndeclare i32 @pthread_mutex_unlock(ptr)\n\n"
                : "declare void @os_unfair_lock_lock(ptr)\ndeclare void @os_unfair_lock_unlock(ptr)\ndeclare zeroext i1 @os_unfair_lock_trylock(ptr)\n\n"
        }
        if reqs.needsDispatchSem {
            out +=
                platform == .linuxX86_64
                ? "declare i32 @sem_init(ptr, i32, i32)\ndeclare i32 @sem_wait(ptr)\ndeclare i32 @sem_trywait(ptr)\ndeclare i32 @sem_post(ptr)\ndeclare i32 @sem_destroy(ptr)\n\n"
                : "declare ptr @dispatch_semaphore_create(i64)\ndeclare i64 @dispatch_semaphore_wait(ptr, i64)\ndeclare i64 @dispatch_semaphore_signal(ptr)\ndeclare void @dispatch_release(ptr)\n\n"
        }
        if reqs.needsPthread {
            out += "declare i32 @pthread_create(ptr, ptr, ptr, ptr)\ndeclare i32 @pthread_join(ptr, ptr)\n\n"
        }
        if reqs.needsTaskPool {
            if !reqs.hasNativeSchedYield {
                out += "declare i32 @sched_yield()\n\n"
            }
            out += taskGroupPoolIR + "\n\n"
        }
        if reqs.needsPthreadSelf {
            out += "declare ptr @pthread_self()\n\n"
        }
        return out
    }

    private static func emitMemoryAndTimingExterns(_ reqs: RuntimeRequirements) -> String {
        var out = ""
        if reqs.needsHeapAlloc || reqs.needsRealloc {
            out += "declare ptr @calloc(i64, i64)\ndeclare void @free(ptr)\n\n"
        }
        if reqs.needsRealloc { out += "declare ptr @realloc(ptr, i64)\n\n" }
        if reqs.needsMmap {
            out += "declare ptr @mmap(ptr, i64, i32, i32, i32, i64)\ndeclare i32 @munmap(ptr, i64)\n\n"
        }
        if reqs.needsTimingSafe {
            out +=
                "declare i64 @timingsafe_enable_if_supported()\ndeclare void @timingsafe_restore_if_supported(i64)\n\n"
        }
        if reqs.needsVolatileMemset {
            out += "declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)\n\n"
        }
        if !reqs.bitIntrinsics.isEmpty {
            for decl in reqs.bitIntrinsics.sorted() {
                out += "\(decl)\n"
            }
            out += "\n"
        }
        if reqs.needsTrap {
            out += "declare void @llvm.trap() noreturn nounwind cold\n\n"
        }
        if reqs.needsAssume {
            out += "declare void @llvm.assume(i1 noundef)\n\n"
        }
        if reqs.needsThreadLocalSlot {
            out += "@__al_tls_context_slot = internal thread_local global i64 0, align 8\n\n"
        }
        return out
    }

    /// Intercepts type-level runtime & timing-safety intrinsics (`ConstantTime`, `ObjC`, `HeapBuf`, `Semaphore`, `TaskGroup`).
    static func tryEmitTypeRuntimeCall(
        callee: Expr,
        genericArgs: [TypeExpr] = [],
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        if case .member(.ident("ConstantTime"), let method) = callee {
            return emitConstantTimeIntrinsic(method: method, args: args, into: &ir)
        }
        if case .member(.ident("ObjC"), let method) = callee {
            return tryEmitObjCCall(method: method, args: args, into: &ir)
        }
        if case .member(.ident("UnsafeRawBuffer"), let method) = callee {
            return tryEmitRawBufCall(method: method, genericArgs: genericArgs, args: args, into: &ir)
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
                if ir.platform == .linuxX86_64 {
                    ir.emit("\(rc) = call i32 @sem_wait(ptr \(opaquePtr))")
                    let ext = ir.fresh("sem_w64")
                    ir.emit("\(ext) = sext i32 \(rc) to i64")
                    return ext
                }
                ir.emit("\(rc) = call i64 @dispatch_semaphore_wait(ptr \(opaquePtr), i64 -1)")
                return rc
            case "try_wait":
                let rc = ir.fresh("sem_tw")
                let ok = ir.fresh("sem_ok")
                if ir.platform == .linuxX86_64 {
                    ir.emit("\(rc) = call i32 @sem_trywait(ptr \(opaquePtr))")
                    ir.emit("\(ok) = icmp eq i32 \(rc), 0")
                    return ok
                }
                ir.emit("\(rc) = call i64 @dispatch_semaphore_wait(ptr \(opaquePtr), i64 0)")
                ir.emit("\(ok) = icmp eq i64 \(rc), 0")
                return ok
            case "signal":
                let rc = ir.fresh("sem_s")
                if ir.platform == .linuxX86_64 {
                    ir.emit("\(rc) = call i32 @sem_post(ptr \(opaquePtr))")
                    let ext = ir.fresh("sem_s64")
                    ir.emit("\(ext) = sext i32 \(rc) to i64")
                    return ext
                }
                ir.emit("\(rc) = call i64 @dispatch_semaphore_signal(ptr \(opaquePtr))")
                return rc
            case "destroy":
                if ir.platform == .linuxX86_64 {
                    ir.runtime.needsHeapAlloc = true
                    let drc = ir.fresh("sem_d")
                    ir.emit("\(drc) = call i32 @sem_destroy(ptr \(opaquePtr))")
                    ir.emit("call void @free(ptr \(opaquePtr))")
                } else {
                    ir.emit("call void @dispatch_release(ptr \(opaquePtr))")
                }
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
        if ir.platform == .linuxX86_64 {
            ir.runtime.needsHeapAlloc = true
            let init32 = ir.fresh("sem_i32")
            let irc = ir.fresh("sem_irc")
            ir.emit("\(semPtr) = call ptr @calloc(i64 32, i64 1)")
            emitNonNullGuard(semPtr, into: &ir)
            ir.emit("\(init32) = trunc i64 \(initVal) to i32")
            ir.emit("\(irc) = call i32 @sem_init(ptr \(semPtr), i32 0, i32 \(init32))")
            let initOk = ir.fresh("sem_init_ok")
            ir.emit("\(initOk) = icmp eq i32 \(irc), 0")
            emitTrapGuard(cond: initOk, into: &ir)
        } else {
            // dispatch_semaphore_create returns NULL for a negative count or when it cannot allocate.
            ir.emit("\(semPtr) = call ptr @dispatch_semaphore_create(i64 \(initVal))")
            emitNonNullGuard(semPtr, into: &ir)
        }
        ir.emit("\(semInt) = ptrtoint ptr \(semPtr) to i64")
        ir.emit("\(s1) = insertvalue %struct.Semaphore undef, i64 \(semInt), 0")
        ir.emit("\(s2) = insertvalue %struct.Semaphore \(s1), i32 \(capVal), 1")
        return s2
    }

    /// Traps when a runtime object could not be created: a null handle must never be stored and used later.
    private static func emitNonNullGuard(_ ptr: String, into ir: inout IRBuilder) {
        let ok = ir.fresh("rt_nonnull")
        ir.emit("\(ok) = icmp ne ptr \(ptr), null")
        emitTrapGuard(cond: ok, into: &ir)
    }
}
