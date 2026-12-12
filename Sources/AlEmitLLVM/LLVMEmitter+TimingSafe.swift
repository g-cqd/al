internal import AlCheck
internal import AlParse

/// Hardware timing-safety (`PSTATE.DIT` + ARM64 `CSDB`), volatile non-eliminable wiping
/// (`@llvm.memset.p0.i64(..., i1 true)`), and page-aligned `mmap`/`munmap` arena lowering.
extension LLVMEmitter {
    static func emitFunctionPrologueGuards(_ fn: FunctionDecl, into ir: inout IRBuilder) {
        if let actorName = fn.isolation.canonicalActorName {
            ir.activeActorLock = actorName
            ir.runtime.actorLocks.insert(actorName)
            ir.runtime.needsUnfairLock = true
            if ir.platform == .linuxX86_64 {
                let rc = ir.fresh("alk")
                ir.emit("\(rc) = call i32 @pthread_mutex_lock(ptr @__al_actor_lock_\(actorName))")
            } else {
                ir.emit("call void @os_unfair_lock_lock(ptr @__al_actor_lock_\(actorName))")
            }
        }
        if fn.spec?.effects.contains(.constantTime) == true {
            if ir.platform == .linuxX86_64 {
                ir.activeDitToken = "linux_lfence"
                ir.emit("call void asm sideeffect \"lfence\", \"~{memory}\"()")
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
            } else {
                ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                ir.emit("call void @timingsafe_restore_if_supported(i64 \(ditTok))")
            }
        }
        if let actorName = ir.activeActorLock {
            if ir.platform == .linuxX86_64 {
                let rc = ir.fresh("aulk")
                ir.emit("\(rc) = call i32 @pthread_mutex_unlock(ptr @__al_actor_lock_\(actorName))")
            } else {
                ir.emit("call void @os_unfair_lock_unlock(ptr @__al_actor_lock_\(actorName))")
            }
        }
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
                ir.runtime.needsTimingSafe = true
                let tok = ir.fresh("dit_tok")
                ir.emit("\(tok) = call i64 @timingsafe_enable_if_supported()")
                return tok
            case "end_timing_safe":
                ir.runtime.needsTimingSafe = true
                if let first = args.first?.value {
                    let raw = emitExpr(first, hint: .u64, into: &ir)
                    let tok = coerceValue(raw, from: inferExprType(first, ir: ir, hint: .u64), to: .u64, into: &ir)
                    ir.emit("call void asm sideeffect \"csdb\", \"~{memory}\"()")
                    ir.emit("call void @timingsafe_restore_if_supported(i64 \(tok))")
                }
                return "0"
            case "is_dit_enabled":
                let reg = ir.fresh("dit_reg")
                let masked = ir.fresh("dit_bit")
                let isOn = ir.fresh("dit_on")
                ir.emit("\(reg) = call i64 asm sideeffect \"mrs $0, s3_3_c4_c2_5\", \"=r\"()")
                ir.emit("\(masked) = and i64 \(reg), 16777216")
                ir.emit("\(isOn) = icmp ne i64 \(masked), 0")
                return isOn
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
