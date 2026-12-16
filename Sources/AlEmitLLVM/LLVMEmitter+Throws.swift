internal import AlCheck
internal import AlParse

/// Zero-cost typed `throws(E)` / `throw` / `try` / `do { ... } catch` lowering for LLVM IR.
///
/// Any throwing function lowers to a direct tagged aggregate return `{ i8, <valIR>, <errIR> }`
/// (zero C++ stack unwinding tables, zero heap allocation, zero RTTI — works identically on
/// ARM64, x86-64, and `wasm32`):
///   - field 0 (`i8`): `0` = normal return, `1` = error thrown
///   - field 1 (`<valIR>`): normal return value (`i8` placeholder when returning `void`)
///   - field 2 (`<errIR>`): typed error value (enum, struct, or scalar)
extension LLVMEmitter {
    struct ActorLockDescriptor {
        let instanceLock: (lockPtr: String, ownerPtr: String, depthPtr: String)?
        let globalActorName: String?
        let globalLockPtr: String?
    }

    enum DeferAction {
        case block(errorBinding: String?, body: BlockExpr)
        case mutexUnlock(ptr: String)
        case actorReacquire(descriptor: ActorLockDescriptor, savedDepth: String)
    }

    struct DeferEntry {
        let onError: Bool
        let action: DeferAction

        init(onError: Bool, errorBinding: String? = nil, body: BlockExpr) {
            self.onError = onError
            self.action = .block(errorBinding: errorBinding, body: body)
        }

        init(mutexUnlockPtr: String) {
            self.onError = false
            self.action = .mutexUnlock(ptr: mutexUnlockPtr)
        }

        init(actorReacquire descriptor: ActorLockDescriptor, savedDepth: String) {
            self.onError = false
            self.action = .actorReacquire(descriptor: descriptor, savedDepth: savedDepth)
        }
    }

    struct CatchTarget {
        let catchLabel: String
        let errSlot: String?
        let errType: AlType
        let deferDepth: Int
    }

    static func throwingReturnIRType(
        returnType: AlType,
        thrownType: AlType,
        layouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout]
    ) -> String {
        let valIR = returnType == .void ? "i8" : llvmType(returnType, layouts: layouts, enumLayouts: enumLayouts)
        let errIR = llvmType(thrownType, layouts: layouts, enumLayouts: enumLayouts)
        return "{ i8, \(valIR), \(errIR) }"
    }

    static func emitReturnSuccess(value: String?, into ir: inout IRBuilder) {
        let fnRet = ir.currentReturnType
        emitActiveDefers(fromDepth: 0, isErrorPath: false, retType: fnRet, into: &ir)
        emitFunctionEpilogueGuards(into: &ir)

        if let thrownTy = ir.currentThrownType {
            let aggIR = throwingReturnIRType(
                returnType: fnRet,
                thrownType: thrownTy,
                layouts: ir.structLayouts,
                enumLayouts: ir.enumLayouts
            )
            let valIR = fnRet == .void ? "i8" : llvmType(fnRet, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let r1 = ir.fresh("ok_r1")
            let r2 = ir.fresh("ok_r2")
            ir.emit("\(r1) = insertvalue \(aggIR) zeroinitializer, i8 0, 0")
            ir.emit("\(r2) = insertvalue \(aggIR) \(r1), \(valIR) \(value ?? "0"), 1")
            ir.emitTerminator("ret \(aggIR) \(r2)")
        } else if fnRet == .void {
            ir.emitTerminator(ir.returnsNullPtrOnVoid ? "ret ptr null" : "ret void")
        } else if ir.isTestFunction, fnRet == .bool {
            if ir.checkLeaks {
                ir.runtime.needsHeapAlloc = true
                ir.runtime.needsTestLeakCheck = true
                ir.emit("call void @__al_test_check_leaks()")
            }
            let failed = ir.fresh("tfail")
            let okFlag = ir.fresh("tok")
            let combined = ir.fresh("tcomb")
            ir.emit("\(failed) = call zeroext i1 @__al_test_has_failed()")
            ir.emit("\(okFlag) = xor i1 \(failed), true")
            ir.emit("\(combined) = and i1 \(value ?? "0"), \(okFlag)")
            ir.emitTerminator("ret i1 \(combined)")
        } else {
            let retIR = llvmReturnType(fnRet, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            ir.emitTerminator("ret \(retIR) \(value ?? "0")")
        }
    }

    static func emitThrowValue(errVal: String, errType: AlType, into ir: inout IRBuilder) {
        if let target = ir.catchTargets.last {
            let coercedForDefer = coerceValue(errVal, from: errType, to: target.errType, into: &ir)
            emitActiveDefers(
                fromDepth: target.deferDepth,
                isErrorPath: true,
                retType: ir.currentReturnType,
                thrownErr: (val: coercedForDefer, type: target.errType),
                into: &ir
            )
            if let slot = target.errSlot {
                let errIR = llvmType(target.errType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                ir.emit("store \(errIR) \(coercedForDefer), ptr \(slot)")
            }
            ir.emitTerminator("br label %\(target.catchLabel)")
            return
        }

        let fnRet = ir.currentReturnType
        let thrownTy = ir.currentThrownType ?? errType
        let coercedErr = coerceValue(errVal, from: errType, to: thrownTy, into: &ir)
        emitActiveDefers(
            fromDepth: 0,
            isErrorPath: true,
            retType: fnRet,
            thrownErr: (val: coercedErr, type: thrownTy),
            into: &ir
        )
        emitFunctionEpilogueGuards(into: &ir)

        let aggIR = throwingReturnIRType(
            returnType: fnRet,
            thrownType: thrownTy,
            layouts: ir.structLayouts,
            enumLayouts: ir.enumLayouts
        )
        let errIR = llvmType(thrownTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let r1 = ir.fresh("err_r1")
        let r2 = ir.fresh("err_r2")
        ir.emit("\(r1) = insertvalue \(aggIR) zeroinitializer, i8 1, 0")
        ir.emit("\(r2) = insertvalue \(aggIR) \(r1), \(errIR) \(coercedErr), 2")
        ir.emitTerminator("ret \(aggIR) \(r2)")
    }

    static func emitThrowStmt(_ expr: Expr, into ir: inout IRBuilder) {
        let hint = ir.catchTargets.last?.errType ?? ir.currentThrownType ?? .i32
        let raw = emitExpr(expr, hint: hint, into: &ir)
        let actualTy = inferExprType(expr, ir: ir, hint: hint)
        emitThrowValue(errVal: raw, errType: actualTy, into: &ir)
    }

    static func emitThrowingCallUnwrap(
        rawAgg: String,
        calleeSig: FunctionSignature,
        into ir: inout IRBuilder
    ) -> String {
        guard let calleeThrown = calleeSig.thrownType else { return rawAgg }
        let aggIR = throwingReturnIRType(
            returnType: calleeSig.returnType,
            thrownType: calleeThrown,
            layouts: ir.structLayouts,
            enumLayouts: ir.enumLayouts
        )
        let tag = ir.fresh("try_tag")
        let isErr = ir.fresh("try_is_err")
        let errVal = ir.fresh("try_err_val")
        let okLbl = ir.freshLabel("try_ok")
        let errLbl = ir.freshLabel("try_fail")
        ir.emit("\(tag) = extractvalue \(aggIR) \(rawAgg), 0")
        ir.emit("\(isErr) = icmp ne i8 \(tag), 0")
        ir.emitTerminator("br i1 \(isErr), label %\(errLbl), label %\(okLbl)")

        ir.label(errLbl)
        ir.emit("\(errVal) = extractvalue \(aggIR) \(rawAgg), 2")
        emitThrowValue(errVal: errVal, errType: calleeThrown, into: &ir)

        ir.label(okLbl)
        if calleeSig.returnType == .void { return "0" }
        let okVal = ir.fresh("try_ok_val")
        ir.emit("\(okVal) = extractvalue \(aggIR) \(rawAgg), 1")
        return okVal
    }

    static func emitDoCatch(
        body: BlockExpr,
        errorBinding: String?,
        catchBody: BlockExpr,
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        let errType = inferBlockThrownType(body, ir: ir)
        let errSlot: String?
        if errorBinding != nil {
            let errIR = llvmType(errType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let slot = ir.fresh("catch_err_slot")
            ir.emit("\(slot) = alloca \(errIR)")
            ir.emit("store \(errIR) zeroinitializer, ptr \(slot)")
            errSlot = slot
        } else {
            errSlot = nil
        }

        let hasVal = hint != .void
        let resIR = hasVal ? llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts) : "i8"
        let resSlot = hasVal ? ir.fresh("do_res") : ""
        if hasVal { ir.emit("\(resSlot) = alloca \(resIR)") }

        let catchLbl = ir.freshLabel("catch_blk")
        let endLbl = ir.freshLabel("do_end")

        ir.catchTargets.append(
            CatchTarget(
                catchLabel: catchLbl,
                errSlot: errSlot,
                errType: errType,
                deferDepth: ir.deferScopes.count
            )
        )
        let bodyVal = emitBlock(body, targetType: hint, into: &ir)
        ir.catchTargets.removeLast()

        if !ir.terminated {
            if hasVal {
                let bodyTy = body.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint
                let coerced = coerceValue(bodyVal, from: bodyTy, to: hint, into: &ir)
                ir.emit("store \(resIR) \(coerced), ptr \(resSlot)")
            }
            ir.emitTerminator("br label %\(endLbl)")
        }

        ir.label(catchLbl)
        let savedLocals = ir.locals
        if let errorBinding, let errSlot {
            ir.locals[errorBinding] = LocalSlot(irName: errSlot, type: errType, isPointer: true, lenName: nil)
        }
        let catchVal = emitBlock(catchBody, targetType: hint, into: &ir)
        ir.locals = savedLocals
        if !ir.terminated {
            if hasVal {
                let catchTy = catchBody.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint
                let coerced = coerceValue(catchVal, from: catchTy, to: hint, into: &ir)
                ir.emit("store \(resIR) \(coerced), ptr \(resSlot)")
            }
            ir.emitTerminator("br label %\(endLbl)")
        }

        ir.label(endLbl)
        if !hasVal { return "0" }
        let out = ir.fresh("do_out")
        ir.emit("\(out) = load \(resIR), ptr \(resSlot)")
        return out
    }

    private static func emitDeferOptionalErrorSlot(
        thrownErr: (val: String, type: AlType)?,
        into ir: inout IRBuilder
    ) -> LocalSlot? {
        let baseErrTy: AlType = thrownErr?.type ?? ir.catchTargets.last?.errType ?? ir.currentThrownType ?? .i32
        let optName = Checker.optionalEnumNameForAlType(baseErrTy)
        guard let layout = ir.enumLayouts[optName] else { return nil }
        let slot = ir.fresh("defer_err")
        ir.emit("\(slot) = alloca %enum.\(optName), align 8")
        ir.emit("store %enum.\(optName) zeroinitializer, ptr \(slot)")
        if let thrownErr, let someCase = layout.case("some") {
            let tagPtr = ir.fresh("defer_etp")
            ir.emit("\(tagPtr) = getelementptr inbounds %enum.\(optName), ptr \(slot), i32 0, i32 0")
            ir.emit("store i8 \(someCase.tag), ptr \(tagPtr)")
            if let payloadTy = someCase.payloadType {
                let coerced = coerceValue(thrownErr.val, from: thrownErr.type, to: payloadTy, into: &ir)
                let pIR = llvmType(payloadTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let payPtr = ir.fresh("defer_epp")
                ir.emit("\(payPtr) = getelementptr inbounds %enum.\(optName), ptr \(slot), i32 0, i32 1")
                ir.emit("store \(pIR) \(coerced), ptr \(payPtr)")
            }
        } else if let noneCase = layout.case("none") {
            let tagPtr = ir.fresh("defer_etp")
            ir.emit("\(tagPtr) = getelementptr inbounds %enum.\(optName), ptr \(slot), i32 0, i32 0")
            ir.emit("store i8 \(noneCase.tag), ptr \(tagPtr)")
        }
        return LocalSlot(irName: slot, type: .enumType(optName), isPointer: true, lenName: nil)
    }

    static func emitDeferEntry(
        _ entry: DeferEntry,
        retType: AlType,
        thrownErr: (val: String, type: AlType)? = nil,
        into ir: inout IRBuilder
    ) {
        switch entry.action {
            case .block(let errorBinding, let body):
                let savedLocals = ir.locals
                let deferEndLbl = ir.freshLabel("defer_end")
                ir.deferReturnTargets.append((label: deferEndLbl, deferDepth: ir.deferScopes.count))
                if let errorBinding, let errSlot = emitDeferOptionalErrorSlot(thrownErr: thrownErr, into: &ir) {
                    ir.locals[errorBinding] = errSlot
                }
                _ = emitBlock(body, targetType: .void, fnReturnType: retType, into: &ir)
                ir.deferReturnTargets.removeLast()
                if !ir.terminated {
                    ir.emitTerminator("br label %\(deferEndLbl)")
                }
                ir.label(deferEndLbl)
                ir.locals = savedLocals
            case .mutexUnlock(let lockPtr):
                emitMutexUnlockIR(lockPtr: lockPtr, into: &ir)
            case .actorReacquire(let descriptor, let savedDepth):
                emitActorLockReacquireForAwait(descriptor: descriptor, savedDepth: savedDepth, into: &ir)
                // RT-33 CRITICAL-1: restore active actor lock descriptors so subsequent epilogue guards
                // on throw / `?` unwind paths unlock the re-acquired actor instead of leaking it locked!
                ir.activeActorInstanceLock = descriptor.instanceLock
                ir.activeActorLock = descriptor.globalActorName
                ir.activeActorLockPtr = descriptor.globalLockPtr
        }
    }

    static func emitActiveDefers(
        fromDepth: Int,
        isErrorPath: Bool,
        retType: AlType,
        thrownErr: (val: String, type: AlType)? = nil,
        into ir: inout IRBuilder
    ) {
        emitActiveAsyncLetJoins(fromDepth: fromDepth, into: &ir)
        let saved = ir.deferScopes
        let start = min(max(0, fromDepth), saved.count)
        let toRun = Array(saved[start...])
        ir.deferScopes = Array(saved[..<start])
        for scope in toRun.reversed() {
            for entry in scope.reversed() where !entry.onError || isErrorPath {
                emitDeferEntry(entry, retType: retType, thrownErr: isErrorPath ? thrownErr : nil, into: &ir)
            }
        }
        ir.deferScopes = saved
    }

    private static func inferBlockThrownType(_ block: BlockExpr, ir: IRBuilder) -> AlType {
        func scanExpr(_ expr: Expr) -> AlType? {
            switch expr {
                case .tryExpr(let inner), .awaitExpr(let inner):
                    return scanExpr(inner)
                case .call(let callee, _, let args):
                    if let target = resolveThrownCalleeSig(callee: callee, ir: ir), let tt = target.thrownType {
                        return tt
                    }
                    for a in args {
                        if let t = scanExpr(a.value) { return t }
                    }
                    return scanExpr(callee)
                case .ifExpr(let c, let t, let e):
                    return scanExpr(c) ?? scanBlock(t) ?? e.flatMap(scanBlock)
                case .block(let b):
                    return scanBlock(b)
                default:
                    return nil
            }
        }
        func scanBlock(_ b: BlockExpr) -> AlType? {
            for stmt in b.statements {
                switch stmt {
                    case .throwStmt(let e):
                        return inferExprType(e, ir: ir, hint: .i32)
                    case .ghostBind:
                        break
                    case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                        .assign(_, _, let v), .memberAssign(_, _, _, let v), .indexAssign(_, _, let v), .expr(let v):
                        if let t = scanExpr(v) { return t }
                    case .returnStmt(let v):
                        if let v, let t = scanExpr(v) { return t }
                    case .forRange(let l):
                        if let t = scanBlock(l.body) { return t }
                    case .forIn(let l):
                        if let t = scanBlock(l.body) { return t }
                    case .forCond(let l):
                        if let t = scanBlock(l.body) { return t }
                    default:
                        break
                }
            }
            return b.trailingExpr.flatMap(scanExpr)
        }
        return scanBlock(block) ?? .i32
    }

    private static func resolveThrownCalleeSig(callee: Expr, ir: IRBuilder) -> FunctionSignature? {
        if case .ident(let name) = callee {
            if let enc = ir.enclosingType, let sig = ir.fnSigs["\(enc).\(name)"] { return sig }
            return ir.fnSigs[name]
        }
        if case .member(.ident(let base), let method) = callee {
            if let slot = ir.locals[base], let owner = structTypeName(slot.type),
                let sig = ir.fnSigs["\(owner).\(method)"]
            {
                return sig
            }
            return ir.fnSigs["\(base).\(method)"]
        }
        return nil
    }
}
