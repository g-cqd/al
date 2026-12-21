internal import AlCheck
internal import AlParse

/// Hardware timing-safety (`PSTATE.DIT` + ARM64 `CSDB`), volatile non-eliminable wiping
/// (`@llvm.memset.p0.i64(..., i1 true)`), and page-aligned `mmap`/`munmap` arena lowering.
extension LLVMEmitter {
    static func emitFunctionPrologueGuards(_ fn: FunctionDecl, into ir: inout IRBuilder) {
        let inferredActor: String? =
            if fn.isolation == .inherited, let enc = ir.enclosingType, ir.structLayouts[enc]?.isActor == true {
                enc
            } else {
                nil
            }
        if let actorName = fn.isolation.canonicalActorName ?? inferredActor {
            ir.activeActorLock = actorName
            if let enc = ir.enclosingType, enc == actorName,
                let selfSlot = ir.locals["self"], selfSlot.isPointer,
                let layout = ir.structLayouts[enc], layout.isActor,
                let lockIdx = layout.fieldIndex("__al_actor_lock"),
                let ownerIdx = layout.fieldIndex("__al_actor_owner"),
                let depthIdx = layout.fieldIndex("__al_actor_depth")
            {
                emitPerInstanceActorLockPrologue(
                    enc: enc,
                    selfPtr: selfSlot.irName,
                    lockIdx: lockIdx,
                    ownerIdx: ownerIdx,
                    depthIdx: depthIdx,
                    into: &ir
                )
            } else {
                ir.runtime.actorLocks.insert(actorName)
                ir.runtime.needsUnfairLock = true
                let lockPtr = "@__al_actor_lock_\(actorName)"
                ir.activeActorLockPtr = lockPtr
                let depth = ir.fresh("adepth")
                let needLock = ir.fresh("aneed")
                let acqLbl = ir.freshLabel("actor_acq")
                let heldLbl = ir.freshLabel("actor_held")
                ir.emit("\(depth) = load i32, ptr @__al_actor_depth_\(actorName)")
                ir.emit("\(needLock) = icmp eq i32 \(depth), 0")
                ir.emitTerminator("br i1 \(needLock), label %\(acqLbl), label %\(heldLbl)")
                ir.label(acqLbl)
                if ir.platform.isLinux {
                    let rc = ir.fresh("alk")
                    ir.emit("\(rc) = call i32 @pthread_mutex_lock(ptr \(lockPtr))")
                } else {
                    ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
                }
                ir.emitTerminator("br label %\(heldLbl)")
                ir.label(heldLbl)
                let nextDepth = ir.fresh("adepth_inc")
                ir.emit("\(nextDepth) = add i32 \(depth), 1")
                ir.emit("store i32 \(nextDepth), ptr @__al_actor_depth_\(actorName)")
            }
        }
        if fn.spec?.effects.contains(.constantTime) == true && !ir.omitDitGuards && !ir.platform.isWasm32 {
            if ir.platform == .linuxX86_64 {
                ir.activeDitToken = "linux_lfence"
                ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
            } else if ir.platform == .linuxArm64 {
                ir.activeDitToken = "linux_csdb"
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
            } else if ir.platform == .iosArm64Simulator {
                // Apple Simulator libSystem omits `timingsafe_enable_if_supported`; toggle ARMv8.4 PSTATE.DIT directly.
                let tok = ir.fresh("dit_tok")
                ir.activeDitToken = tok
                ir.emit("\(tok) = call i64 asm sideeffect \"mrs $0, dit\\0Amsr dit, #1\", \"=r,~{memory}\"()")
            } else {
                ir.runtime.needsTimingSafe = true
                let tok = ir.fresh("dit_tok")
                ir.activeDitToken = tok
                ir.emit("\(tok) = call i64 @timingsafe_enable_if_supported()")
            }
        }
    }

    static func emitFunctionEpilogueGuards(into ir: inout IRBuilder) {
        emitEpilogueInvariantGuards(into: &ir)
        if let ditTok = ir.activeDitToken {
            if ir.platform == .linuxX86_64 {
                ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
            } else if ir.platform == .linuxArm64 {
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
            } else if ir.platform == .iosArm64Simulator {
                // Apple Simulator libSystem omits `timingsafe_enable_if_supported`; toggle ARMv8.4 PSTATE.DIT directly.
                // `csdb` works on every arm64 iOS/macOS target (including generic `-target arm64-apple-ios18.0` without `+sb`).
                ir.emit("call void asm sideeffect \"csdb\\0Amsr dit, $0\", \"r,~{memory}\"(i64 \(ditTok))")
            } else if ir.platform == .darwinArm64 {
                // Apple Silicon macOS supports ARMv8.5 `sb` (stops PHT branch + value speculation) alongside `csdb`.
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                ir.emit("call void asm sideeffect \".inst 0xd50330ff\", \"~{memory}\"()")
                ir.emit("call void @timingsafe_restore_if_supported(i64 \(ditTok))")
            } else {
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                ir.emit("call void @timingsafe_restore_if_supported(i64 \(ditTok))")
            }
        }
        if let instLock = ir.activeActorInstanceLock {
            let depth = ir.fresh("adepth_cur")
            let nextDepth = ir.fresh("adepth_dec")
            let shouldRel = ir.fresh("arel")
            let relLbl = ir.freshLabel("actor_rel")
            let doneLbl = ir.freshLabel("actor_done")
            ir.emit("\(depth) = load i32, ptr \(instLock.depthPtr)")
            ir.emit("\(nextDepth) = sub i32 \(depth), 1")
            ir.emit("store i32 \(nextDepth), ptr \(instLock.depthPtr)")
            ir.emit("\(shouldRel) = icmp eq i32 \(nextDepth), 0")
            ir.emitTerminator("br i1 \(shouldRel), label %\(relLbl), label %\(doneLbl)")
            ir.label(relLbl)
            ir.emit("store atomic i64 0, ptr \(instLock.ownerPtr) release, align 8")
            if ir.platform.isLinux {
                ir.emit("store atomic i32 0, ptr \(instLock.lockPtr) release, align 4")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr \(instLock.lockPtr))")
            }
            ir.emitTerminator("br label %\(doneLbl)")
            ir.label(doneLbl)
        } else if let actorName = ir.activeActorLock {
            let lockPtr = ir.activeActorLockPtr ?? "@__al_actor_lock_\(actorName)"
            let depth = ir.fresh("adepth_cur")
            let nextDepth = ir.fresh("adepth_dec")
            let shouldRel = ir.fresh("arel")
            let relLbl = ir.freshLabel("actor_rel")
            let doneLbl = ir.freshLabel("actor_done")
            ir.emit("\(depth) = load i32, ptr @__al_actor_depth_\(actorName)")
            ir.emit("\(nextDepth) = sub i32 \(depth), 1")
            ir.emit("store i32 \(nextDepth), ptr @__al_actor_depth_\(actorName)")
            ir.emit("\(shouldRel) = icmp eq i32 \(nextDepth), 0")
            ir.emitTerminator("br i1 \(shouldRel), label %\(relLbl), label %\(doneLbl)")
            ir.label(relLbl)
            if ir.platform.isLinux {
                let rc = ir.fresh("aulk")
                ir.emit("\(rc) = call i32 @pthread_mutex_unlock(ptr \(lockPtr))")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
            }
            ir.emitTerminator("br label %\(doneLbl)")
            ir.label(doneLbl)
        }
    }

    /// Portable per-instance reentrant actor lock: uses embedded `self.__al_actor_{lock,owner,depth}` fields
    /// so distinct actor instances NEVER share a TLS depth counter, and Linux uses a 4-byte atomic acquire/release
    /// lock inside the 8-byte `__al_actor_lock` field (zero 40-byte `pthread_mutex_t` OOB!).
    private static func emitPerInstanceActorLockPrologue(
        enc: String,
        selfPtr: String,
        lockIdx: Int,
        ownerIdx: Int,
        depthIdx: Int,
        into ir: inout IRBuilder
    ) {
        ir.runtime.needsPthreadSelf = true
        if !ir.platform.isLinux { ir.runtime.needsUnfairLock = true }
        let lockPtr = ir.fresh("alock_p")
        let ownerPtr = ir.fresh("aown_p")
        let depthPtr = ir.fresh("adep_p")
        ir.emit("\(lockPtr) = getelementptr inbounds %struct.\(enc), ptr \(selfPtr), i32 0, i32 \(lockIdx)")
        ir.emit("\(ownerPtr) = getelementptr inbounds %struct.\(enc), ptr \(selfPtr), i32 0, i32 \(ownerIdx)")
        ir.emit("\(depthPtr) = getelementptr inbounds %struct.\(enc), ptr \(selfPtr), i32 0, i32 \(depthIdx)")
        ir.activeActorInstanceLock = (lockPtr: lockPtr, ownerPtr: ownerPtr, depthPtr: depthPtr)

        let tidPtr = ir.fresh("atid_p")
        let tidVal = ir.fresh("atid")
        let curOwn = ir.fresh("aown_v")
        let isSame = ir.fresh("aown_eq")
        let acqLbl = ir.freshLabel("actor_acq")
        let heldLbl = ir.freshLabel("actor_held")
        ir.emit("\(tidPtr) = call ptr @pthread_self()")
        ir.emit("\(tidVal) = ptrtoint ptr \(tidPtr) to i64")
        ir.emit("\(curOwn) = load atomic i64, ptr \(ownerPtr) acquire, align 8")
        ir.emit("\(isSame) = icmp eq i64 \(curOwn), \(tidVal)")
        ir.emitTerminator("br i1 \(isSame), label %\(heldLbl), label %\(acqLbl)")

        ir.label(acqLbl)
        if ir.platform.isLinux {
            let spinLbl = ir.freshLabel("actor_spin")
            ir.emitTerminator("br label %\(spinLbl)")
            ir.label(spinLbl)
            let cas = ir.fresh("acas")
            let ok = ir.fresh("acas_ok")
            ir.emit("\(cas) = cmpxchg ptr \(lockPtr), i32 0, i32 1 acquire monotonic")
            ir.emit("\(ok) = extractvalue { i32, i1 } \(cas), 1")
            ir.emitTerminator("br i1 \(ok), label %\(heldLbl), label %\(spinLbl)")
        } else {
            ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
            ir.emitTerminator("br label %\(heldLbl)")
        }

        ir.label(heldLbl)
        ir.emit("store atomic i64 \(tidVal), ptr \(ownerPtr) release, align 8")
        let depth = ir.fresh("adepth")
        let nextDepth = ir.fresh("adepth_inc")
        ir.emit("\(depth) = load i32, ptr \(depthPtr)")
        ir.emit("\(nextDepth) = add i32 \(depth), 1")
        ir.emit("store i32 \(nextDepth), ptr \(depthPtr)")
    }

    /// H4: Releases the currently held actor lock (saving its recursive depth) right before an `await`
    /// suspension point so child `async let` tasks or reentrant callbacks into the same/other actors
    /// never deadlock. Returns `(descriptor, savedDepth)`, or `nil` if no actor lock is currently held.
    static func emitActorLockReleaseForAwait(into ir: inout IRBuilder) -> (ActorLockDescriptor, String)? {
        if let instLock = ir.activeActorInstanceLock {
            let desc = ActorLockDescriptor(instanceLock: instLock, globalActorName: nil, globalLockPtr: nil)
            let savedDepth = ir.fresh("await_depth")
            ir.emit("\(savedDepth) = load i32, ptr \(instLock.depthPtr)")
            ir.emit("store i32 0, ptr \(instLock.depthPtr)")
            ir.emit("store atomic i64 0, ptr \(instLock.ownerPtr) release, align 8")
            if ir.platform.isLinux {
                ir.emit("store atomic i32 0, ptr \(instLock.lockPtr) release, align 4")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr \(instLock.lockPtr))")
            }
            return (desc, savedDepth)
        }
        if let actorName = ir.activeActorLock {
            let lockPtr = ir.activeActorLockPtr ?? "@__al_actor_lock_\(actorName)"
            let desc = ActorLockDescriptor(instanceLock: nil, globalActorName: actorName, globalLockPtr: lockPtr)
            let savedDepth = ir.fresh("await_depth")
            ir.emit("\(savedDepth) = load i32, ptr @__al_actor_depth_\(actorName)")
            ir.emit("store i32 0, ptr @__al_actor_depth_\(actorName)")
            if ir.platform.isLinux {
                let rc = ir.fresh("aulk_aw")
                ir.emit("\(rc) = call i32 @pthread_mutex_unlock(ptr \(lockPtr))")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
            }
            return (desc, savedDepth)
        }
        return nil
    }

    /// H4: Re-acquires the suspended actor lock and restores `savedDepth` after an `await` completes
    /// (called on BOTH normal continuation AND `throw`/error unwind via `DeferAction.actorReacquire`).
    static func emitActorLockReacquireForAwait(
        descriptor: ActorLockDescriptor,
        savedDepth: String,
        into ir: inout IRBuilder
    ) {
        if let instLock = descriptor.instanceLock {
            ir.runtime.needsPthreadSelf = true
            let tidPtr = ir.fresh("atid_aw_p")
            let tidVal = ir.fresh("atid_aw")
            ir.emit("\(tidPtr) = call ptr @pthread_self()")
            ir.emit("\(tidVal) = ptrtoint ptr \(tidPtr) to i64")
            if ir.platform.isLinux {
                let spinLbl = ir.freshLabel("actor_reacq_spin")
                let doneLbl = ir.freshLabel("actor_reacq_done")
                ir.emitTerminator("br label %\(spinLbl)")
                ir.label(spinLbl)
                let cas = ir.fresh("acas_aw")
                let ok = ir.fresh("acas_aw_ok")
                ir.emit("\(cas) = cmpxchg ptr \(instLock.lockPtr), i32 0, i32 1 acquire monotonic")
                ir.emit("\(ok) = extractvalue { i32, i1 } \(cas), 1")
                ir.emitTerminator("br i1 \(ok), label %\(doneLbl), label %\(spinLbl)")
                ir.label(doneLbl)
            } else {
                ir.emit("call void @os_unfair_lock_lock(ptr \(instLock.lockPtr))")
            }
            ir.emit("store atomic i64 \(tidVal), ptr \(instLock.ownerPtr) release, align 8")
            ir.emit("store i32 \(savedDepth), ptr \(instLock.depthPtr)")
            return
        }
        if let actorName = descriptor.globalActorName {
            let lockPtr = descriptor.globalLockPtr ?? "@__al_actor_lock_\(actorName)"
            if ir.platform.isLinux {
                let rc = ir.fresh("alk_aw")
                ir.emit("\(rc) = call i32 @pthread_mutex_lock(ptr \(lockPtr))")
            } else {
                ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
            }
            ir.emit("store i32 \(savedDepth), ptr @__al_actor_depth_\(actorName)")
        }
    }

    /// Emits an `await <expr>` suspension point (H4, RT-33 CRITICAL-1 & HIGH-1):
    /// - For `await call(args...)` / `await try call(args...)`: evaluates receiver & all arguments
    ///   WHILE STILL HOLDING the actor lock (zero data race on `self.*` arguments!), releases only
    ///   around the `call` instruction, and re-acquires BEFORE unwrapping any thrown error.
    /// - For `await handle` (`async let` join): releases the actor lock around `pthread_join`, then re-acquires.
    /// - Fallback for arbitrary expressions: releases with `DeferAction.actorReacquire` (restoring active lock
    ///   descriptors on throw/unwind so `emitFunctionEpilogueGuards` always unlocks cleanly).
    static func emitAwaitSuspended(_ inner: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        switch inner {
            case .call(let callee, let genArgs, let args):
                return emitCall(callee: callee, genericArgs: genArgs, args: args, suspendActorLock: true, into: &ir)
            case .tryExpr(.call(let callee, let genArgs, let args)):
                return emitCall(callee: callee, genericArgs: genArgs, args: args, suspendActorLock: true, into: &ir)
            case .tryPropagate(.call(let callee, let genArgs, let args)):
                return emitTryPropagate(
                    inner: .awaitExpr(.call(callee: callee, genericArgs: genArgs, args: args)),
                    hint: hint,
                    into: &ir
                )
            case .ident(let name) where ir.asyncLetHandles[name] != nil:
                let handle = ir.asyncLetHandles[name]!
                return emitAsyncLetJoin(handle: handle, into: &ir)
            default:
                let suspended = emitActorLockReleaseForAwait(into: &ir)
                let savedInst = ir.activeActorInstanceLock
                let savedActor = ir.activeActorLock
                let savedLockPtr = ir.activeActorLockPtr
                if let (desc, savedDepth) = suspended {
                    ir.deferScopes.append([DeferEntry(actorReacquire: desc, savedDepth: savedDepth)])
                    ir.activeActorInstanceLock = nil
                    ir.activeActorLock = nil
                    ir.activeActorLockPtr = nil
                }
                let result = emitExpr(inner, hint: hint, into: &ir)
                if let (desc, savedDepth) = suspended {
                    _ = ir.deferScopes.popLast()
                    ir.activeActorInstanceLock = savedInst
                    ir.activeActorLock = savedActor
                    ir.activeActorLockPtr = savedLockPtr
                    if !ir.terminated {
                        emitActorLockReacquireForAwait(descriptor: desc, savedDepth: savedDepth, into: &ir)
                    }
                }
                return result
        }
    }

    private static func emitConstantTimeSelect(is32: Bool, args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 3 else { return "0" }
        let widthTy: AlType = is32 ? .u32 : .u64
        let irW = is32 ? "i32" : "i64"
        let condRaw = emitExpr(args[0].value, hint: .bool, into: &ir)
        let condBool = coerceValue(
            condRaw,
            from: inferExprType(args[0].value, ir: ir, hint: .bool),
            to: .bool,
            into: &ir
        )
        let condWord = ir.fresh("ct_cond")
        ir.emit("\(condWord) = zext i1 \(condBool) to \(irW)")
        let aRaw = emitExpr(args[1].value, hint: widthTy, into: &ir)
        let aVal = coerceValue(aRaw, from: inferExprType(args[1].value, ir: ir, hint: widthTy), to: widthTy, into: &ir)
        let bRaw = emitExpr(args[2].value, hint: widthTy, into: &ir)
        let bVal = coerceValue(bRaw, from: inferExprType(args[2].value, ir: ir, hint: widthTy), to: widthTy, into: &ir)
        let res = ir.fresh("ct_sel")
        if ir.platform == .linuxX86_64 {
            ir.emit(
                "\(res) = call \(irW) asm sideeffect \"test $1, $1\\0Acmovne $2, $0\", \"=r,r,r,0,~{cc}\"(\(irW) \(condWord), \(irW) \(aVal), \(irW) \(bVal))"
            )
        } else {
            ir.emit(
                "\(res) = call \(irW) asm sideeffect \"cmp $1, #0\\0Acsel $0, $2, $3, ne\", \"=&r,r,r,r,~{cc}\"(\(irW) \(condWord), \(irW) \(aVal), \(irW) \(bVal))"
            )
        }
        return res
    }

    /// Emits a non-eliminable volatile zeroing wipe + compiler memory barrier over a `Span<T>`.
    static func emitVolatileWipe(slot: LocalSlot, into ir: inout IRBuilder) {
        ir.runtime.needsVolatileMemset = true
        let elemBytes: Int
        if case .span(let elem) = slot.type.unwrappedSecret {
            elemBytes = max(bitWidth(elem) / 8, 1)
        } else {
            elemBytes = 1
        }
        let szTy = LLVMEmitter.usizeIR
        let wipePtr: String
        let rawLen: String
        if slot.isPointer, case .span = slot.type.unwrappedSecret {
            let loaded = ir.fresh("wsp")
            let p = ir.fresh("wsp_ptr")
            let l = ir.fresh("wsp_len")
            ir.emit("\(loaded) = load \(LLVMEmitter.spanAggIR), ptr \(slot.irName)")
            ir.emit("\(p) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 0")
            ir.emit("\(l) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 1")
            wipePtr = p
            rawLen = l
        } else {
            wipePtr = slot.irName
            rawLen = slot.lenName ?? "0"
        }
        let byteCount: String
        if elemBytes == 1 {
            byteCount = rawLen
        } else {
            let scaled = ir.fresh("wipe_bytes")
            ir.emit("\(scaled) = mul \(szTy) \(rawLen), \(elemBytes)")
            byteCount = scaled
        }
        ir.emit("call void @llvm.memset.p0.\(szTy)(ptr \(wipePtr), i8 0, \(szTy) \(byteCount), i1 true)")
        if !ir.platform.isWasm32 {
            ir.emit("call void asm sideeffect \"\", \"r,~{memory}\"(ptr \(wipePtr))")
        }
    }

    static func emitConstantTimeIntrinsic(method: String, args: [CallArg], into ir: inout IRBuilder) -> String? {
        switch method {
            case "wipe":
                guard let first = args.first?.value else { return "0" }
                let targetName: String? =
                    switch first {
                        case .ident(let n): n
                        case .mutExpr(.ident(let n)): n
                        default: nil
                    }
                if let name = targetName, let slot = ir.locals[name] {
                    emitVolatileWipe(slot: slot, into: &ir)
                }
                return "0"
            case "begin_timing_safe":
                if ir.platform == .linuxX86_64 {
                    ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
                    return "0"
                }
                if ir.platform == .linuxArm64 {
                    ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                    return "0"
                }
                ir.runtime.needsTimingSafe = true
                let tok = ir.fresh("dit_tok")
                ir.emit("\(tok) = call i64 @timingsafe_enable_if_supported()")
                return tok
            case "end_timing_safe":
                if ir.platform == .linuxX86_64 {
                    ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
                    return "0"
                }
                if ir.platform == .linuxArm64 {
                    ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                    return "0"
                }
                ir.runtime.needsTimingSafe = true
                if let first = args.first?.value {
                    let raw = emitExpr(first, hint: .u64, into: &ir)
                    let tok = coerceValue(raw, from: inferExprType(first, ir: ir, hint: .u64), to: .u64, into: &ir)
                    ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                    ir.emit("call void @timingsafe_restore_if_supported(i64 \(tok))")
                }
                return "0"
            case "is_dit_enabled":
                if ir.platform.isLinux {
                    return "true"
                }
                let reg = ir.fresh("dit_reg")
                let masked = ir.fresh("dit_bit")
                let isOn = ir.fresh("dit_on")
                ir.emit("\(reg) = call i64 asm sideeffect \"mrs $0, s3_3_c4_c2_5\", \"=r\"()")
                ir.emit("\(masked) = and i64 \(reg), 16777216")
                ir.emit("\(isOn) = icmp ne i64 \(masked), 0")
                return isOn
            case "select_u64", "select_u32":
                return emitConstantTimeSelect(is32: method == "select_u32", args: args, into: &ir)
            case "barrier":
                guard let first = args.first?.value else { return "0" }
                let valTy = inferExprType(first, ir: ir, hint: .u64)
                let raw = emitExpr(first, hint: valTy, into: &ir)
                let irTy = llvmType(valTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let res = ir.fresh("ct_bar")
                ir.emit("\(res) = call \(irTy) asm sideeffect \"\", \"=r,0\"(\(irTy) \(raw))")
                return res
            default:
                return nil
        }
    }

    static func emitHeapReleaseIntrinsic(method: String, slot: LocalSlot, into ir: inout IRBuilder) -> String? {
        let heapPtr: String
        let heapLen: String
        if slot.isPointer, case .span = slot.type.unwrappedSecret {
            let loaded = ir.fresh("hsp")
            let p = ir.fresh("hsp_ptr")
            let l = ir.fresh("hsp_len")
            ir.emit("\(loaded) = load \(LLVMEmitter.spanAggIR), ptr \(slot.irName)")
            ir.emit("\(p) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 0")
            ir.emit("\(l) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 1")
            heapPtr = p
            heapLen = l
        } else {
            heapPtr = slot.irName
            heapLen = slot.lenName ?? "0"
        }
        if ["free", "free_u32", "free_f32", "free_u64", "free_i64", "free_f64"].contains(method) {
            ir.runtime.needsHeapAlloc = true
            if ir.checkLeaks {
                ir.runtime.needsTestRuntime = true
                ir.runtime.needsTestLeakCheck = true
                ir.emit("call void @__al_test_free(ptr \(heapPtr))")
            } else {
                ir.emit("call void @free(ptr \(heapPtr))")
            }
            return "0"
        }
        if method == "munmap" || method == "munmap_u64" {
            if ir.platform.isWasm32 {
                emitVolatileWipe(slot: slot, into: &ir)
                return "0"
            }
            ir.runtime.needsMmap = true
            emitVolatileWipe(slot: slot, into: &ir)
            let szTy = LLVMEmitter.usizeIR
            let scale = method == "munmap_u64" ? 8 : 1
            let bytes = ir.fresh("unmap_bytes")
            ir.emit("\(bytes) = mul \(szTy) \(heapLen), \(scale)")
            let rc = ir.fresh("unmap_rc")
            ir.emit("\(rc) = call i32 @munmap(ptr \(heapPtr), \(szTy) \(bytes))")
            return "0"
        }
        return nil
    }
}
