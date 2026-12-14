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
            ir.runtime.actorLocks.insert(actorName)
            ir.runtime.needsUnfairLock = true
            let lockPtr: String
            if let enc = ir.enclosingType, enc == actorName,
                let selfSlot = ir.locals["self"], selfSlot.isPointer,
                let layout = ir.structLayouts[enc], layout.isActor,
                let lockFieldIdx = layout.fieldIndex("__al_actor_lock")
            {
                let gep = ir.fresh("alock_p")
                ir.emit(
                    "\(gep) = getelementptr inbounds %struct.\(enc), ptr \(selfSlot.irName), i32 0, i32 \(lockFieldIdx)"
                )
                lockPtr = gep
            } else {
                lockPtr = "@__al_actor_lock_\(actorName)"
            }
            ir.activeActorLockPtr = lockPtr
            let depth = ir.fresh("adepth")
            let needLock = ir.fresh("aneed")
            let acqLbl = ir.freshLabel("actor_acq")
            let heldLbl = ir.freshLabel("actor_held")
            ir.emit("\(depth) = load i32, ptr @__al_actor_depth_\(actorName)")
            ir.emit("\(needLock) = icmp eq i32 \(depth), 0")
            ir.emitTerminator("br i1 \(needLock), label %\(acqLbl), label %\(heldLbl)")
            ir.label(acqLbl)
            if ir.platform == .linuxX86_64 {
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
        if fn.spec?.effects.contains(.constantTime) == true {
            if ir.platform == .linuxX86_64 {
                ir.activeDitToken = "linux_lfence"
                ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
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
        if let ditTok = ir.activeDitToken {
            if ir.platform == .linuxX86_64 {
                ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
            } else if ir.platform == .iosArm64Simulator {
                ir.emit("call void asm sideeffect \"csdb\\0Amsr dit, $0\", \"r,~{memory}\"(i64 \(ditTok))")
            } else {
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                ir.emit("call void @timingsafe_restore_if_supported(i64 \(ditTok))")
            }
        }
        if let actorName = ir.activeActorLock {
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
            if ir.platform == .linuxX86_64 {
                let rc = ir.fresh("aulk")
                ir.emit("\(rc) = call i32 @pthread_mutex_unlock(ptr \(lockPtr))")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
            }
            ir.emitTerminator("br label %\(doneLbl)")
            ir.label(doneLbl)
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
        let rawLen = slot.lenName ?? "0"
        let byteCount: String
        if elemBytes == 1 {
            byteCount = rawLen
        } else {
            let scaled = ir.fresh("wipe_bytes")
            ir.emit("\(scaled) = mul i64 \(rawLen), \(elemBytes)")
            byteCount = scaled
        }
        ir.emit("call void @llvm.memset.p0.i64(ptr \(slot.irName), i8 0, i64 \(byteCount), i1 true)")
        ir.emit("call void asm sideeffect \"\", \"r,~{memory}\"(ptr \(slot.irName))")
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
                ir.runtime.needsTimingSafe = true
                let tok = ir.fresh("dit_tok")
                ir.emit("\(tok) = call i64 @timingsafe_enable_if_supported()")
                return tok
            case "end_timing_safe":
                if ir.platform == .linuxX86_64 {
                    ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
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
                if ir.platform == .linuxX86_64 {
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
        if method == "free" || method == "free_u32" || method == "free_f32" || method == "free_u64" {
            ir.runtime.needsHeapAlloc = true
            ir.emit("call void @free(ptr \(slot.irName))")
            return "0"
        }
        if method == "munmap" || method == "munmap_u64" {
            ir.runtime.needsMmap = true
            emitVolatileWipe(slot: slot, into: &ir)
            let scale = method == "munmap_u64" ? 8 : 1
            let len = slot.lenName ?? "0"
            let bytes = ir.fresh("unmap_bytes")
            ir.emit("\(bytes) = mul i64 \(len), \(scale)")
            let rc = ir.fresh("unmap_rc")
            ir.emit("\(rc) = call i32 @munmap(ptr \(slot.irName), i64 \(bytes))")
            return "0"
        }
        return nil
    }
}
