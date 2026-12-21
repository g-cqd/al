internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// AL-SEC-10: Linux TTAS lock loop (load-poll before cmpxchg + `pause`/`yield` backoff — avoids
    /// bare-CAS cacheline ping-pong AND avoids P-core `isb` pipeline flushes!).
    static func emitLinuxTTASLockIR(lockPtr: String, labelPrefix: String, into ir: inout IRBuilder) {
        let pollLbl = ir.freshLabel("\(labelPrefix)_poll")
        let tryLbl = ir.freshLabel("\(labelPrefix)_try")
        let waitLbl = ir.freshLabel("\(labelPrefix)_wait")
        let heldLbl = ir.freshLabel("\(labelPrefix)_held")
        ir.emitTerminator("br label %\(pollLbl)")
        ir.label(pollLbl)
        let cur = ir.fresh("\(labelPrefix)_v")
        let isFree = ir.fresh("\(labelPrefix)_free")
        ir.emit("\(cur) = load atomic i32, ptr \(lockPtr) monotonic, align 4")
        ir.emit("\(isFree) = icmp eq i32 \(cur), 0")
        ir.emitTerminator("br i1 \(isFree), label %\(tryLbl), label %\(waitLbl)")
        ir.label(waitLbl)
        if ir.platform == .linuxX86_64 {
            ir.emit("call void asm sideeffect \"pause\", \"~{memory}\"()")
        } else {
            ir.emit("call void asm sideeffect \"yield\", \"~{memory}\"()")
        }
        ir.emitTerminator("br label %\(pollLbl)")
        ir.label(tryLbl)
        let cas = ir.fresh("\(labelPrefix)_cas")
        let ok = ir.fresh("\(labelPrefix)_ok")
        ir.emit("\(cas) = cmpxchg ptr \(lockPtr), i32 0, i32 1 acquire monotonic")
        ir.emit("\(ok) = extractvalue { i32, i1 } \(cas), 1")
        ir.emitTerminator("br i1 \(ok), label %\(heldLbl), label %\(waitLbl)")
        ir.label(heldLbl)
    }

    static func emitMutexLockIR(lockPtr: String, into ir: inout IRBuilder) {
        if ir.platform.isLinux {
            emitLinuxTTASLockIR(lockPtr: lockPtr, labelPrefix: "mtx", into: &ir)
        } else {
            ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
        }
    }

    static func emitMutexUnlockIR(lockPtr: String, into ir: inout IRBuilder) {
        if ir.platform.isLinux {
            ir.emit("store atomic i32 0, ptr \(lockPtr) release, align 4")
        } else {
            ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
        }
    }

    static func emitMutexWithLock(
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
        emitMutexLockIR(lockPtr: lockPtr, into: &ir)

        // Register unlock on `ir.deferScopes` so ANY early `return`, `throw`, `try` unwind, `break`,
        // or `continue` inside `withLock` unlocks in LIFO order with zero deadlock!
        ir.deferScopes.append([DeferEntry(mutexUnlockPtr: lockPtr)])
        let savedLocals = ir.locals
        if let paramName = params.first {
            ir.locals[paramName] = LocalSlot(irName: valPtr, type: valueType, isPointer: true, lenName: nil)
        }
        let result = emitBlock(body, targetType: valueType, into: &ir)
        ir.locals = savedLocals
        _ = ir.deferScopes.popLast()
        if !ir.terminated {
            emitMutexUnlockIR(lockPtr: lockPtr, into: &ir)
        }
        return result
    }
}
