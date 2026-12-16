internal import AlCheck
internal import AlParse

/// Reusable persistent worker pool runtime emitted into LLVM IR whenever `TaskGroup<T>.run` is used.
///
/// **Zero-ABA Per-Worker Wakeup Design (closes RT-3 CRITICAL-1 & CRITICAL-2):**
/// - Each worker `wid ∈ 1..63` owns its **own** 128-byte cache-line-aligned state slot
///   (`@__al_tg_wstate[wid]` = `[16 x i64]` = 128 bytes):
///     - `slot[0]` (`i64`): per-worker monotonic `reqGen` (written release by dispatcher ONLY for active `wid < workerCount`)
///     - `slot[1]` (`i64`): per-worker `ackGen` (written release by worker ONLY after completing `fn(arg)`!)
/// - **Zero ABA / zero generation-skipping / zero stack UAF:**
///   - Idle workers (`wid >= workerCount`) are NEVER woken, so they NEVER observe or race on `fn`/`args`!
///   - Every active worker `1..<workerCount` MUST write `ackGen = reqGen` (release) before the caller
///     returns and tears down `%tg_args`, guaranteeing strict happens-before with zero spurious wakeups!
/// - **Safe shutdown & restart:** `@__al_tg_pool_shutdown` stops all workers, joins every thread, and
///   resets `stop = 0`, `ready = 0`, `init = 0`, and all per-worker `reqGen`/`ackGen` to `0` so a
///   subsequent `TaskGroup.run` after shutdown starts cleanly without hanging!
/// - **Nested/concurrent safety:** Concurrent or nested `TaskGroup.run` calls try-acquire `@__al_tg_pool_busy`;
///   secondary callers cleanly fall back to stack-allocated `pthread_create`/`pthread_join`.
extension LLVMEmitter {
    static func emitTaskGroupPoolIR(sanitizeThread: Bool = false) -> String {
        guard sanitizeThread else { return taskGroupPoolIR }
        return taskGroupPoolIR.replacing(") nounwind {", with: ") nounwind sanitize_thread {")
    }

    static let taskGroupPoolIR: String = """
        @__al_tg_pool_init   = internal global i32 0, align 128
        @__al_tg_pool_busy   = internal global i32 0, align 128
        @__al_tg_pool_stop   = internal global i32 0, align 128
        @__al_tg_pool_fn     = internal global ptr null, align 8
        @__al_tg_pool_args   = internal global ptr null, align 8
        @__al_tg_pool_stride = internal global i64 0, align 8
        @__al_tg_pool_th     = internal global [64 x ptr] zeroinitializer, align 8
        @__al_tg_pool_wids   = internal global [64 x i64] zeroinitializer, align 8
        ; 64 cache-line-isolated 128-byte per-worker slots: [0]=reqGen, [1]=ackGen (zero false sharing!)
        @__al_tg_wstate      = internal global [64 x [16 x i64]] zeroinitializer, align 128
        @llvm.global_dtors   = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } { i32 65535, ptr @__al_tg_pool_shutdown, ptr null }]

        define void @__al_tg_pool_shutdown() nounwind {
        entry:
          %cur = load atomic i32, ptr @__al_tg_pool_init acquire, align 128
          %has_workers = icmp sgt i32 %cur, 1
          br i1 %has_workers, label %stop_all, label %done

        stop_all:
          store atomic i32 1, ptr @__al_tg_pool_stop release, align 128
          %i_slot = alloca i64, align 8
          store i64 1, ptr %i_slot, align 8
          %limit = sext i32 %cur to i64
          br label %jn_head

        jn_head:
          %i = load i64, ptr %i_slot, align 8
          %more = icmp slt i64 %i, %limit
          br i1 %more, label %jn_body, label %jn_done

        jn_body:
          %tp = getelementptr inbounds [64 x ptr], ptr @__al_tg_pool_th, i64 0, i64 %i
          %th = load ptr, ptr %tp, align 8
          %th_valid = icmp ne ptr %th, null
          br i1 %th_valid, label %do_join, label %skip_join

        do_join:
          %rc = call i32 @pthread_join(ptr %th, ptr null)
          store ptr null, ptr %tp, align 8
          br label %skip_join

        skip_join:
          %req_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %i, i64 0
          %ack_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %i, i64 1
          store atomic i64 0, ptr %req_p release, align 128
          store atomic i64 0, ptr %ack_p release, align 8
          %i_next = add i64 %i, 1
          store i64 %i_next, ptr %i_slot, align 8
          br label %jn_head

        jn_done:
          store atomic i32 0, ptr @__al_tg_pool_stop release, align 128
          store atomic i32 0, ptr @__al_tg_pool_init release, align 128
          br label %done

        done:
          ret void
        }

        define internal ptr @__al_tg_pool_loop(ptr %id_ptr) nounwind {
        entry:
          %wid = load i64, ptr %id_ptr, align 8
          %req_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %wid, i64 0
          %ack_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %wid, i64 1
          %seen_slot = alloca i64, align 8
          %spin_slot = alloca i32, align 4
          store i64 0, ptr %seen_slot, align 8
          br label %wait_head

        wait_head:
          %seen = load i64, ptr %seen_slot, align 8
          store i32 0, ptr %spin_slot, align 4
          br label %poll

        poll:
          %req = load atomic i64, ptr %req_p acquire, align 128
          %has_work = icmp ugt i64 %req, %seen
          br i1 %has_work, label %run_work, label %check_stop

        check_stop:
          %stop_now = load atomic i32, ptr @__al_tg_pool_stop acquire, align 128
          %should_exit = icmp ne i32 %stop_now, 0
          br i1 %should_exit, label %exit_worker, label %spin_step

        spin_step:
          %sc = load i32, ptr %spin_slot, align 4
          %sc_next = add i32 %sc, 1
          store i32 %sc_next, ptr %spin_slot, align 4
          %do_yield = icmp ugt i32 %sc, 4096
          br i1 %do_yield, label %yield_cpu, label %poll

        yield_cpu:
          %yr = call i32 @sched_yield()
          br label %poll

        run_work:
          store i64 %req, ptr %seen_slot, align 8
          %fn = load ptr, ptr @__al_tg_pool_fn, align 8
          %base = load ptr, ptr @__al_tg_pool_args, align 8
          %stride = load i64, ptr @__al_tg_pool_stride, align 8
          %off = mul i64 %wid, %stride
          %arg_p = getelementptr inbounds i8, ptr %base, i64 %off
          %res = call ptr %fn(ptr %arg_p)
          store atomic i64 %req, ptr %ack_p release, align 8
          br label %wait_head

        exit_worker:
          ret ptr null
        }

        ; Ensures workers 1..<need are spawned. Returns 1 on success, 0 if pthread_create failed.
        define internal i32 @__al_tg_pool_ensure(i64 %need) nounwind {
        entry:
          %cur = load atomic i32, ptr @__al_tg_pool_init acquire, align 128
          %need32 = trunc i64 %need to i32
          %enough = icmp sge i32 %cur, %need32
          br i1 %enough, label %ok, label %spawn_init

        spawn_init:
          %i_slot = alloca i64, align 8
          %start64 = sext i32 %cur to i64
          %start_is_zero = icmp slt i64 %start64, 1
          %first_w = select i1 %start_is_zero, i64 1, i64 %start64
          store i64 %first_w, ptr %i_slot, align 8
          br label %sp_head

        sp_head:
          %i = load i64, ptr %i_slot, align 8
          %more = icmp slt i64 %i, %need
          br i1 %more, label %sp_body, label %sp_finish

        sp_body:
          %req_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %i, i64 0
          %ack_p = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 %i, i64 1
          store atomic i64 0, ptr %req_p release, align 128
          store atomic i64 0, ptr %ack_p release, align 8
          %wp = getelementptr inbounds [64 x i64], ptr @__al_tg_pool_wids, i64 0, i64 %i
          store i64 %i, ptr %wp, align 8
          %tp = getelementptr inbounds [64 x ptr], ptr @__al_tg_pool_th, i64 0, i64 %i
          store ptr null, ptr %tp, align 8
          %rc = call i32 @pthread_create(ptr %tp, ptr null, ptr @__al_tg_pool_loop, ptr %wp)
          %failed = icmp ne i32 %rc, 0
          br i1 %failed, label %sp_fail, label %sp_next

        sp_next:
          %i_next = add i64 %i, 1
          store i64 %i_next, ptr %i_slot, align 8
          br label %sp_head

        sp_fail:
          %i_cur32 = trunc i64 %i to i32
          store atomic i32 %i_cur32, ptr @__al_tg_pool_init release, align 128
          ret i32 0

        sp_finish:
          store atomic i32 %need32, ptr @__al_tg_pool_init release, align 128
          br label %ok

        ok:
          ret i32 1
        }
        """

    private static func emitPrepareWorkerArgs(
        argsArr: String,
        argTyName: String,
        workerCount: String,
        idxSlot: String,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) {
        let prepHead = ir.freshLabel("tg_prep_head")
        let prepBody = ir.freshLabel("tg_prep_body")
        let prepDone = ir.freshLabel("tg_prep_done")
        ir.emit("store i64 0, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(prepHead)")
        ir.label(prepHead)
        let pi = ir.fresh("pi")
        let pcmp = ir.fresh("pcmp")
        ir.emit("\(pi) = load i64, ptr \(idxSlot)")
        ir.emit("\(pcmp) = icmp slt i64 \(pi), \(workerCount)")
        ir.emitTerminator("br i1 \(pcmp), label %\(prepBody), label %\(prepDone)")
        ir.label(prepBody)
        let pSlot = ir.fresh("p_arg")
        ir.emit("\(pSlot) = getelementptr inbounds [64 x \(argTyName)], ptr \(argsArr), i64 0, i64 \(pi)")
        emitStoreCaptures(into: pSlot, argTyName: argTyName, widValue: pi, captures: captures, ir: &ir)
        let pNext = ir.fresh("pi_next")
        ir.emit("\(pNext) = add i64 \(pi), 1")
        ir.emit("store i64 \(pNext), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(prepHead)")
        ir.label(prepDone)
    }

    private static func emitPoolWakeAndJoin(
        workerCount: String,
        idxSlot: String,
        fnName: String,
        argsArr: String,
        into ir: inout IRBuilder
    ) {
        // Wake ONLY active workers 1..<workerCount by incrementing each worker's own `@__al_tg_wstate[w][0]` (release).
        let wkHead = ir.freshLabel("tg_wk_h")
        let wkBody = ir.freshLabel("tg_wk_b")
        let wkDone = ir.freshLabel("tg_wk_d")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(wkHead)")
        ir.label(wkHead)
        let wi = ir.fresh("wi")
        let wcmp = ir.fresh("wcmp")
        ir.emit("\(wi) = load i64, ptr \(idxSlot)")
        ir.emit("\(wcmp) = icmp slt i64 \(wi), \(workerCount)")
        ir.emitTerminator("br i1 \(wcmp), label %\(wkBody), label %\(wkDone)")
        ir.label(wkBody)
        let wReqP = ir.fresh("wreq_p")
        let wOld = ir.fresh("wreq_old")
        let wNext = ir.fresh("wreq_new")
        let wiNext = ir.fresh("wi_next")
        ir.emit("\(wReqP) = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 \(wi), i64 0")
        ir.emit("\(wOld) = load i64, ptr \(wReqP), align 128")
        ir.emit("\(wNext) = add i64 \(wOld), 1")
        ir.emit("store atomic i64 \(wNext), ptr \(wReqP) release, align 128")
        ir.emit("\(wiNext) = add i64 \(wi), 1")
        ir.emit("store i64 \(wiNext), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(wkHead)")

        ir.label(wkDone)
        // Execute worker 0 inline while workers 1..<workerCount run in parallel!
        let rPool0 = ir.fresh("tg_p0")
        ir.emit("\(rPool0) = call ptr \(fnName)(ptr \(argsArr))")

        // Wait for EVERY active worker 1..<workerCount to acknowledge its exact `reqGen` via acquire load on `ackGen`.
        let jHead = ir.freshLabel("tg_ack_h")
        let jSpin = ir.freshLabel("tg_ack_spin")
        let jNext = ir.freshLabel("tg_ack_next")
        let jDone = ir.freshLabel("tg_ack_d")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jHead)")
        ir.label(jHead)
        let ji = ir.fresh("ji")
        let jcmp = ir.fresh("jcmp")
        ir.emit("\(ji) = load i64, ptr \(idxSlot)")
        ir.emit("\(jcmp) = icmp slt i64 \(ji), \(workerCount)")
        ir.emitTerminator("br i1 \(jcmp), label %\(jSpin), label %\(jDone)")
        ir.label(jSpin)
        let jReqP = ir.fresh("jreq_p")
        let jAckP = ir.fresh("jack_p")
        let jExp = ir.fresh("jexp")
        let jGot = ir.fresh("jgot")
        let jOk = ir.fresh("jok")
        ir.emit("\(jReqP) = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 \(ji), i64 0")
        ir.emit("\(jAckP) = getelementptr inbounds [64 x [16 x i64]], ptr @__al_tg_wstate, i64 0, i64 \(ji), i64 1")
        ir.emit("\(jExp) = load i64, ptr \(jReqP), align 128")
        ir.emit("\(jGot) = load atomic i64, ptr \(jAckP) acquire, align 8")
        ir.emit("\(jOk) = icmp eq i64 \(jGot), \(jExp)")
        ir.emitTerminator("br i1 \(jOk), label %\(jNext), label %\(jSpin)")
        ir.label(jNext)
        let jiNext = ir.fresh("ji_next")
        ir.emit("\(jiNext) = add i64 \(ji), 1")
        ir.emit("store i64 \(jiNext), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jHead)")
        ir.label(jDone)
    }

    static func emitPooledDispatchOrFallback(
        argTyName: String,
        fnName: String,
        workerCount: String,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) {
        ir.runtime.needsTaskPool = true
        if ir.nativeFns.contains("sched_yield") { ir.runtime.hasNativeSchedYield = true }
        let argsArr = ir.fresh("tg_args")
        let idxSlot = ir.fresh("tg_i")
        ir.emit("\(argsArr) = alloca [64 x \(argTyName)], align 16")
        ir.emit("\(idxSlot) = alloca i64, align 8")
        emitPrepareWorkerArgs(
            argsArr: argsArr,
            argTyName: argTyName,
            workerCount: workerCount,
            idxSlot: idxSlot,
            captures: captures,
            into: &ir
        )

        let onlyOne = ir.fresh("tg_one")
        let inlineLbl = ir.freshLabel("tg_inline")
        let multiLbl = ir.freshLabel("tg_multi")
        let exitLbl = ir.freshLabel("tg_exit")
        ir.emit("\(onlyOne) = icmp sle i64 \(workerCount), 1")
        ir.emitTerminator("br i1 \(onlyOne), label %\(inlineLbl), label %\(multiLbl)")

        ir.label(inlineLbl)
        let r0 = ir.fresh("tg_r0")
        ir.emit("\(r0) = call ptr \(fnName)(ptr \(argsArr))")
        ir.emitTerminator("br label %\(exitLbl)")

        ir.label(multiLbl)
        let busyPair = ir.fresh("pool_cas")
        let gotPool = ir.fresh("got_pool")
        let poolLbl = ir.freshLabel("tg_pool")
        let poolGoLbl = ir.freshLabel("tg_pool_go")
        let poolFailLbl = ir.freshLabel("tg_pool_fail")
        let fbLbl = ir.freshLabel("tg_fb")
        ir.emit("\(busyPair) = cmpxchg ptr @__al_tg_pool_busy, i32 0, i32 1 acq_rel acquire, align 128")
        ir.emit("\(gotPool) = extractvalue { i32, i1 } \(busyPair), 1")
        ir.emitTerminator("br i1 \(gotPool), label %\(poolLbl), label %\(fbLbl)")

        ir.label(poolLbl)
        let ensOk = ir.fresh("ens_ok")
        let ensBool = ir.fresh("ens_b")
        ir.emit("\(ensOk) = call i32 @__al_tg_pool_ensure(i64 \(workerCount))")
        ir.emit("\(ensBool) = icmp ne i32 \(ensOk), 0")
        ir.emitTerminator("br i1 \(ensBool), label %\(poolGoLbl), label %\(poolFailLbl)")

        ir.label(poolGoLbl)
        let strideGep = ir.fresh("stride_p")
        let strideBytes = ir.fresh("stride_i")
        ir.emit("\(strideGep) = getelementptr inbounds \(argTyName), ptr null, i64 1")
        ir.emit("\(strideBytes) = ptrtoint ptr \(strideGep) to i64")
        ir.emit("store ptr \(fnName), ptr @__al_tg_pool_fn, align 8")
        ir.emit("store ptr \(argsArr), ptr @__al_tg_pool_args, align 8")
        ir.emit("store i64 \(strideBytes), ptr @__al_tg_pool_stride, align 8")
        emitPoolWakeAndJoin(workerCount: workerCount, idxSlot: idxSlot, fnName: fnName, argsArr: argsArr, into: &ir)
        ir.emit("store atomic i32 0, ptr @__al_tg_pool_busy release, align 128")
        ir.emitTerminator("br label %\(exitLbl)")

        ir.label(poolFailLbl)
        ir.emit("store atomic i32 0, ptr @__al_tg_pool_busy release, align 128")
        ir.emitTerminator("br label %\(fbLbl)")

        ir.label(fbLbl)
        emitFallbackPthreads(
            argsArr: argsArr,
            argTyName: argTyName,
            fnName: fnName,
            workerCount: workerCount,
            idxSlot: idxSlot,
            into: &ir
        )
        ir.emitTerminator("br label %\(exitLbl)")
        ir.label(exitLbl)
    }

    private static func emitFallbackPthreads(
        argsArr: String,
        argTyName: String,
        fnName: String,
        workerCount: String,
        idxSlot: String,
        into ir: inout IRBuilder
    ) {
        let threadsArr = ir.fresh("tg_fb_th")
        ir.emit("\(threadsArr) = alloca [64 x ptr], align 8")
        let spHead = ir.freshLabel("fb_sp_h")
        let spBody = ir.freshLabel("fb_sp_b")
        let spDone = ir.freshLabel("fb_sp_d")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(spHead)")
        ir.label(spHead)
        let si = ir.fresh("fb_si")
        let scmp = ir.fresh("fb_scmp")
        ir.emit("\(si) = load i64, ptr \(idxSlot)")
        ir.emit("\(scmp) = icmp slt i64 \(si), \(workerCount)")
        ir.emitTerminator("br i1 \(scmp), label %\(spBody), label %\(spDone)")
        ir.label(spBody)
        let aSlot = ir.fresh("fb_as")
        let tSlot = ir.fresh("fb_ts")
        let rc = ir.fresh("fb_rc")
        ir.emit("\(aSlot) = getelementptr inbounds [64 x \(argTyName)], ptr \(argsArr), i64 0, i64 \(si)")
        ir.emit("\(tSlot) = getelementptr inbounds [64 x ptr], ptr \(threadsArr), i64 0, i64 \(si)")
        ir.emit("\(rc) = call i32 @pthread_create(ptr \(tSlot), ptr null, ptr \(fnName), ptr \(aSlot))")
        let sNext = ir.fresh("fb_sn")
        ir.emit("\(sNext) = add i64 \(si), 1")
        ir.emit("store i64 \(sNext), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(spHead)")
        ir.label(spDone)
        let r0 = ir.fresh("fb_r0")
        ir.emit("\(r0) = call ptr \(fnName)(ptr \(argsArr))")
        let jHead = ir.freshLabel("fb_jn_h")
        let jBody = ir.freshLabel("fb_jn_b")
        let jDone = ir.freshLabel("fb_jn_d")
        ir.emit("store i64 1, ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jHead)")
        ir.label(jHead)
        let ji = ir.fresh("fb_ji")
        let jcmp = ir.fresh("fb_jcmp")
        ir.emit("\(ji) = load i64, ptr \(idxSlot)")
        ir.emit("\(jcmp) = icmp slt i64 \(ji), \(workerCount)")
        ir.emitTerminator("br i1 \(jcmp), label %\(jBody), label %\(jDone)")
        ir.label(jBody)
        let jtp = ir.fresh("fb_jtp")
        let jt = ir.fresh("fb_jt")
        let jrc = ir.fresh("fb_jrc")
        ir.emit("\(jtp) = getelementptr inbounds [64 x ptr], ptr \(threadsArr), i64 0, i64 \(ji)")
        ir.emit("\(jt) = load ptr, ptr \(jtp)")
        ir.emit("\(jrc) = call i32 @pthread_join(ptr \(jt), ptr null)")
        let jNext = ir.fresh("fb_jn")
        ir.emit("\(jNext) = add i64 \(ji), 1")
        ir.emit("store i64 \(jNext), ptr \(idxSlot)")
        ir.emitTerminator("br label %\(jHead)")
        ir.label(jDone)
    }
}
