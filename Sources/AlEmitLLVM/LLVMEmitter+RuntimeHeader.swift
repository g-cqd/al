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
        var needsObjCResizeDelegate: Bool = false
        var needsOSVersionRuntime: Bool = false
        var needsUnlikelyBranchWeights: Bool = false
        var needsColdThenBranchWeights: Bool = false
        var needsArm64AesFeature: Bool = false
        var needsArm64Sha2Feature: Bool = false
        var needsArm64Sha3Feature: Bool = false
        var needsObjC: Bool = false
        var needsTestRuntime: Bool = false
        var needsTestTrapRuntime: Bool = false
        var needsTestLeakCheck: Bool = false
        var overflowIntrinsics: Set<String> = []
        var simdIntrinsics: Set<String> = []
        var simdHelpers: [String: String] = [:]
        var actorLocks: Set<String> = []
        var workerTypeDefs: [String] = []
        var workerThunks: [String] = []
        var nextWorkerId: Int = 0
    }

    static func emitRuntimeHeader(
        _ reqs: RuntimeRequirements,
        platform: TargetPlatform = .host,
        sanitizeThread: Bool = false,
        nativeFns: Set<String> = []
    ) -> String {
        var out = ""
        if !reqs.workerTypeDefs.isEmpty {
            out += reqs.workerTypeDefs.joined(separator: "\n") + "\n\n"
        }
        out += emitSyncExterns(reqs, platform: platform, sanitizeThread: sanitizeThread)
        out += emitMemoryAndTimingExterns(reqs, platform: platform, sanitizeThread: sanitizeThread)
        out += emitObjCHeader(reqs.needsObjC, platform: platform)
        out += emitTestRuntimeHelpers(reqs, nativeFns: nativeFns, sanitizeThread: sanitizeThread)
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
            if platform.isLinux {
                out += "@__al_actor_lock_\(actor) = internal global [40 x i8] zeroinitializer, align 8\n"
            } else {
                out += "@__al_actor_lock_\(actor) = internal global i32 0, align 4\n"
            }
            out += "@__al_actor_depth_\(actor) = internal thread_local global i32 0, align 4\n"
        }
        if !reqs.actorLocks.isEmpty { out += "\n" }
        return out
    }

    private static func emitSyncExterns(
        _ reqs: RuntimeRequirements,
        platform: TargetPlatform,
        sanitizeThread: Bool
    ) -> String {
        var out = ""
        if reqs.needsUnfairLock {
            out +=
                platform.isLinux
                ? "declare i32 @pthread_mutex_lock(ptr)\ndeclare i32 @pthread_mutex_unlock(ptr)\n\n"
                : "declare void @os_unfair_lock_lock(ptr)\ndeclare void @os_unfair_lock_unlock(ptr)\ndeclare zeroext i1 @os_unfair_lock_trylock(ptr)\n\n"
        }
        if reqs.needsDispatchSem {
            out +=
                platform.isLinux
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
            out += emitTaskGroupPoolIR(sanitizeThread: sanitizeThread) + "\n\n"
        }
        if reqs.needsPthreadSelf {
            out += "declare ptr @pthread_self()\n\n"
        }
        return out
    }

    private static func emitMemoryAndTimingExterns(
        _ reqs: RuntimeRequirements,
        platform: TargetPlatform,
        sanitizeThread: Bool
    ) -> String {
        let szTy = platform.usizeIR
        var out = ""
        if reqs.needsHeapAlloc || reqs.needsRealloc {
            out +=
                "declare noalias ptr @calloc(\(szTy) noundef, \(szTy) noundef) nounwind\ndeclare void @free(ptr nocapture) nounwind\n\n"
        }
        if reqs.needsRealloc { out += "declare ptr @realloc(ptr nocapture, \(szTy) noundef) nounwind\n\n" }
        if reqs.needsMmap {
            out +=
                "declare ptr @mmap(ptr, \(szTy) noundef, i32 noundef, i32 noundef, i32 noundef, i64 noundef) nounwind\ndeclare i32 @munmap(ptr, \(szTy) noundef) nounwind\n\n"
        }
        if reqs.needsTimingSafe {
            out +=
                "declare i64 @timingsafe_enable_if_supported()\ndeclare void @timingsafe_restore_if_supported(i64)\n\n"
        }
        if reqs.needsVolatileMemset {
            out += "declare void @llvm.memset.p0.\(szTy)(ptr nocapture writeonly, i8, \(szTy), i1 immarg)\n\n"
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
            out +=
                sanitizeThread
                ? threadLocalSlotIR.replacing(") nounwind {", with: ") nounwind sanitize_thread {")
                : threadLocalSlotIR
        }
        if reqs.needsObjCResizeDelegate { out += objcResizeDelegateIR }
        if reqs.needsOSVersionRuntime {
            out += emitOSVersionRuntimeIR(platform: platform, sanitizeThread: sanitizeThread)
        }
        return out
    }

    private static let threadLocalSlotIR: String = """
        @__al_tls_key = internal global i64 0, align 8
        @__al_tls_state = internal global i32 0, align 4
        declare i32 @pthread_key_create(ptr, ptr) nounwind
        declare ptr @pthread_getspecific(i64) nounwind
        declare i32 @pthread_setspecific(i64, ptr) nounwind

        define internal i64 @__al_tls_ensure_key() nounwind {
        entry:
          %st = load atomic i32, ptr @__al_tls_state acquire, align 4
          %ready = icmp eq i32 %st, 2
          br i1 %ready, label %done, label %init
        init:
          %cas = cmpxchg ptr @__al_tls_state, i32 0, i32 1 seq_cst acquire
          %won = extractvalue { i32, i1 } %cas, 1
          br i1 %won, label %create, label %spin
        create:
          %rc = call i32 @pthread_key_create(ptr @__al_tls_key, ptr null)
          store atomic i32 2, ptr @__al_tls_state release, align 4
          br label %done
        spin:
          %s2 = load atomic i32, ptr @__al_tls_state acquire, align 4
          %ok2 = icmp eq i32 %s2, 2
          br i1 %ok2, label %done, label %spin
        done:
          %k = load i64, ptr @__al_tls_key, align 8
          ret i64 %k
        }

        define internal i64 @__al_tls_get() nounwind {
          %k = call i64 @__al_tls_ensure_key()
          %p = call ptr @pthread_getspecific(i64 %k)
          %v = ptrtoint ptr %p to i64
          ret i64 %v
        }

        define internal void @__al_tls_set(i64 %v) nounwind {
          %k = call i64 @__al_tls_ensure_key()
          %p = inttoptr i64 %v to ptr
          %rc = call i32 @pthread_setspecific(i64 %k, ptr %p)
          ret void
        }


        """

    private static let objcResizeDelegateIR: String = """
        @__al_resize_fn = internal global ptr null, align 8
        @__al_resize_env = internal global ptr null, align 8
        @__al_resize_cls_name = private unnamed_addr constant [23 x i8] c"AlWindowResizeDelegate\\00"
        @__al_resize_sel_name = private unnamed_addr constant [17 x i8] c"windowDidResize:\\00"
        @__al_resize_sig = private unnamed_addr constant [5 x i8] c"v@:@\\00"
        @__al_resize_nsobj = private unnamed_addr constant [9 x i8] c"NSObject\\00"
        @__al_resize_alloc_sel = private unnamed_addr constant [6 x i8] c"alloc\\00"
        @__al_resize_init_sel = private unnamed_addr constant [5 x i8] c"init\\00"
        @__al_resize_setdel_sel = private unnamed_addr constant [13 x i8] c"setDelegate:\\00"
        @__al_resize_send_sel = private unnamed_addr constant [11 x i8] c"sendEvent:\\00"
        declare ptr @objc_allocateClassPair(ptr, ptr, i64) nounwind
        declare i1 @class_addMethod(ptr, ptr, ptr, ptr) nounwind
        declare void @objc_registerClassPair(ptr) nounwind

        define internal void @__al_objc_window_did_resize(ptr %self, ptr %cmd, ptr %notif) nounwind {
        entry:
          %fn = load ptr, ptr @__al_resize_fn, align 8
          %ok = icmp ne ptr %fn, null
          br i1 %ok, label %call_cb, label %done
        call_cb:
          %env = load ptr, ptr @__al_resize_env, align 8
          call void %fn(ptr %env)
          br label %done
        done:
          ret void
        }

        define internal i64 @__al_attach_resize_delegate(ptr %nsWindow) nounwind {
        entry:
          %existing = call ptr @objc_getClass(ptr @__al_resize_cls_name)
          %has = icmp ne ptr %existing, null
          br i1 %has, label %inst, label %make_cls
        make_cls:
          %base = call ptr @objc_getClass(ptr @__al_resize_nsobj)
          %new_cls = call ptr @objc_allocateClassPair(ptr %base, ptr @__al_resize_cls_name, i64 0)
          %ok_cls = icmp ne ptr %new_cls, null
          br i1 %ok_cls, label %reg_cls, label %fail
        reg_cls:
          %rsel = call ptr @sel_registerName(ptr @__al_resize_sel_name)
          %added = call i1 @class_addMethod(ptr %new_cls, ptr %rsel, ptr @__al_objc_window_did_resize, ptr @__al_resize_sig)
          call void @objc_registerClassPair(ptr %new_cls)
          br label %inst
        inst:
          %cls = phi ptr [ %existing, %entry ], [ %new_cls, %reg_cls ]
          %s_alloc = call ptr @sel_registerName(ptr @__al_resize_alloc_sel)
          %raw = call ptr (ptr, ptr) @objc_msgSend(ptr %cls, ptr %s_alloc)
          %s_init = call ptr @sel_registerName(ptr @__al_resize_init_sel)
          %del = call ptr (ptr, ptr) @objc_msgSend(ptr %raw, ptr %s_init)
          %s_set = call ptr @sel_registerName(ptr @__al_resize_setdel_sel)
          call void (ptr, ptr, ptr) @objc_msgSend(ptr %nsWindow, ptr %s_set, ptr %del)
          %res = ptrtoint ptr %del to i64
          ret i64 %res
        fail:
          ret i64 0
        }


        """

    /// Intercepts type-level runtime & timing-safety intrinsics (`ConstantTime`, `ObjC`, `HeapBuf`, `Semaphore`, `TaskGroup`).
    static func tryEmitTypeRuntimeCall(
        callee: Expr,
        genericArgs: [TypeExpr] = [],
        args: [CallArg],
        suspendActorLock: Bool = false,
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
            return emitTaskGroupRun(args: args, suspendActorLock: suspendActorLock, into: &ir)
        }
        if case .member(.ident("TaskGroup"), "run") = callee {
            return emitTaskGroupRun(args: args, suspendActorLock: suspendActorLock, into: &ir)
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
                if ir.platform.isLinux {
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
                if ir.platform.isLinux {
                    ir.emit("\(rc) = call i32 @sem_trywait(ptr \(opaquePtr))")
                    ir.emit("\(ok) = icmp eq i32 \(rc), 0")
                    return ok
                }
                ir.emit("\(rc) = call i64 @dispatch_semaphore_wait(ptr \(opaquePtr), i64 0)")
                ir.emit("\(ok) = icmp eq i64 \(rc), 0")
                return ok
            case "signal":
                let rc = ir.fresh("sem_s")
                if ir.platform.isLinux {
                    ir.emit("\(rc) = call i32 @sem_post(ptr \(opaquePtr))")
                    let ext = ir.fresh("sem_s64")
                    ir.emit("\(ext) = sext i32 \(rc) to i64")
                    return ext
                }
                ir.emit("\(rc) = call i64 @dispatch_semaphore_signal(ptr \(opaquePtr))")
                return rc
            case "destroy":
                if ir.platform.isLinux {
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
        if ir.platform.isLinux {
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
