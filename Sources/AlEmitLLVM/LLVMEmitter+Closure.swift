internal import AlCheck
internal import AlParse

/// First-class capturing closures lowered to a zero-heap-allocation `{ ptr fn, ptr env }` fat pair.
///
/// - Capturing closures (`{ x in x *% scale +% bias }` or `{ x in total += x }`) pack outer locals
///   and `var` pointers into a stack-allocated `%__al_cl_env_N` struct.
/// - Named function references (`triple`) are wrapped in a 1-instruction tail-call adapter `{ @wrap, null }`.
/// - Indirect calls extract `fn_ptr` + `env_ptr` and invoke `call <ret> %fn_ptr(ptr %env_ptr, <args...>)`.
extension LLVMEmitter {
    static func emitClosureThunk(
        params: [String],
        body: BlockExpr,
        expectedFnType: AlType,
        forceRuntimeChecks: Bool = false,
        into ir: inout IRBuilder
    ) -> String {
        let paramTypes: [AlType]
        let retType: AlType
        if case .fnType(let pTys, let rTy) = expectedFnType.unwrappedSecret {
            paramTypes = pTys
            retType = rTy
        } else {
            // Never silently emit a null function pointer (`zeroinitializer`) that jumps to 0x0:
            // synthesize a safe typed fallback thunk using `u64` parameter slots and the inferred body type.
            paramTypes = params.map { _ in .u64 }
            retType = expectedFnType == .void ? .void : expectedFnType
        }
        let id = ir.runtime.nextWorkerId
        ir.runtime.nextWorkerId += 1
        let fnName = "@__al_cl_\(id)"
        let envTyName = "%__al_cl_env_\(id)"

        let captures = collectCaptures(in: body, excluding: Set(params), locals: ir.locals)
        let envPtr = packClosureEnv(envTyName: envTyName, captures: captures, into: &ir)

        var clIR = IRBuilder(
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
            currentReturnType: retType,
            checkLeaks: ir.checkLeaks,
            emitRuntimeChecks: ir.emitRuntimeChecks || forceRuntimeChecks
        )
        unpackClosureEnv(envTyName: envTyName, captures: captures, into: &clIR)

        var paramDecls: [String] = ["ptr %__al_env"]
        for (idx, pTy) in paramTypes.enumerated() {
            let pName = idx < params.count ? params[idx] : "_arg\(idx)"
            let irTy = llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            paramDecls.append("\(irTy) %\(pName)")
            clIR.locals[pName] = LocalSlot(irName: "%\(pName)", type: pTy, isPointer: false, lenName: nil)
        }

        let resVal = emitBlock(body, targetType: retType, into: &clIR)
        if !clIR.terminated {
            if retType == .void {
                clIR.emitTerminator("ret void")
            } else {
                let rawTy = body.trailingExpr.map { inferExprType($0, ir: clIR, hint: retType) } ?? retType
                let coerced = coerceValue(resVal, from: rawTy, to: retType, into: &clIR)
                let retIR = llvmType(retType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                clIR.emitTerminator("ret \(retIR) \(coerced)")
            }
        }

        ir.stringPool = clIR.stringPool
        ir.runtime = clIR.runtime
        let retIR = llvmType(retType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let bodyStr = (clIR.entryAllocas + clIR.lines).joined(separator: "\n")
        let tsanAttr = ir.sanitizeThread ? " sanitize_thread" : ""
        ir.runtime.workerThunks.append(
            "define internal \(retIR) \(fnName)(\(paramDecls.joined(separator: ", "))) nounwind\(tsanAttr) {\n__al_entry:\n\(bodyStr)\n}"
        )

        let p1 = ir.fresh("cl_p1")
        let p2 = ir.fresh("cl_p2")
        ir.emit("\(p1) = insertvalue { ptr, ptr } undef, ptr \(fnName), 0")
        ir.emit("\(p2) = insertvalue { ptr, ptr } \(p1), ptr \(envPtr), 1")
        return p2
    }

    static func emitNamedFnClosureAdapter(
        fnName: String,
        expectedFnType: AlType,
        into ir: inout IRBuilder
    ) -> String {
        guard case .fnType(let paramTypes, let retType) = expectedFnType.unwrappedSecret else {
            return "zeroinitializer"
        }
        let id = ir.runtime.nextWorkerId
        ir.runtime.nextWorkerId += 1
        let wrapName = "@__al_fnwrap_\(id)"
        let retIR = llvmType(retType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)

        var paramDecls = ["ptr %__al_env"]
        var fwdArgs: [String] = []
        for (idx, pTy) in paramTypes.enumerated() {
            let irTy = llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            paramDecls.append("\(irTy) %a\(idx)")
            fwdArgs.append("\(irTy) %a\(idx)")
        }

        let callBody: String
        if retType == .void {
            callBody = "  tail call void @\(fnName)(\(fwdArgs.joined(separator: ", ")))\n  ret void"
        } else {
            callBody =
                "  %r = tail call \(retIR) @\(fnName)(\(fwdArgs.joined(separator: ", ")))\n  ret \(retIR) %r"
        }
        let tsanAttr = ir.sanitizeThread ? " sanitize_thread" : ""
        ir.runtime.workerThunks.append(
            "define internal \(retIR) \(wrapName)(\(paramDecls.joined(separator: ", "))) nounwind\(tsanAttr) {\n__al_entry:\n\(callBody)\n}"
        )

        let p1 = ir.fresh("fw_p1")
        let p2 = ir.fresh("fw_p2")
        ir.emit("\(p1) = insertvalue { ptr, ptr } undef, ptr \(wrapName), 0")
        ir.emit("\(p2) = insertvalue { ptr, ptr } \(p1), ptr null, 1")
        return p2
    }

    static func tryEmitIndirectFnCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard case .ident(let fnVar) = callee,
            let slot = ir.locals[fnVar],
            case .fnType(let paramTypes, let retType) = slot.type.unwrappedSecret
        else { return nil }

        let pairVal: String
        if slot.isPointer {
            let loaded = ir.fresh("fn_pair")
            ir.emit("\(loaded) = load { ptr, ptr }, ptr \(slot.irName)")
            pairVal = loaded
        } else {
            pairVal = slot.irName
        }

        let fnPtr = ir.fresh("fn_ptr")
        let envPtr = ir.fresh("fn_env")
        ir.emit("\(fnPtr) = extractvalue { ptr, ptr } \(pairVal), 0")
        ir.emit("\(envPtr) = extractvalue { ptr, ptr } \(pairVal), 1")

        var argPieces: [String] = ["ptr \(envPtr)"]
        for (idx, pTy) in paramTypes.enumerated() {
            let irTy = llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            if idx < args.count {
                let raw = emitExpr(args[idx].value, hint: pTy, into: &ir)
                let val = coerceValue(raw, from: inferExprType(args[idx].value, ir: ir, hint: pTy), to: pTy, into: &ir)
                argPieces.append("\(irTy) \(val)")
            } else {
                argPieces.append("\(irTy) 0")
            }
        }

        let retIR = llvmType(retType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        if retType == .void {
            ir.emit("call void \(fnPtr)(\(argPieces.joined(separator: ", ")))")
            return "0"
        }
        let dst = ir.fresh("icall")
        ir.emit("\(dst) = call \(retIR) \(fnPtr)(\(argPieces.joined(separator: ", ")))")
        return dst
    }

    private static func packClosureEnv(
        envTyName: String,
        captures: [(name: String, slot: LocalSlot)],
        into ir: inout IRBuilder
    ) -> String {
        guard !captures.isEmpty else { return "null" }
        var fields: [String] = []
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                fields.append("ptr")
                fields.append("i64")
            } else if cap.slot.isPointer {
                fields.append("ptr")
            } else {
                fields.append(llvmType(cap.slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts))
            }
        }
        ir.runtime.workerTypeDefs.append("\(envTyName) = type { \(fields.joined(separator: ", ")) }")

        let envPtr = ir.fresh("cl_env")
        ir.emit("\(envPtr) = alloca \(envTyName), align 8")
        var idx = 0
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                let (pVal, lVal) = loadSpanSlotPair(cap.slot, into: &ir)
                let pDst = ir.fresh("ce_p")
                let lDst = ir.fresh("ce_l")
                ir.emit("\(pDst) = getelementptr inbounds \(envTyName), ptr \(envPtr), i32 0, i32 \(idx)")
                ir.emit("store ptr \(pVal), ptr \(pDst)")
                ir.emit("\(lDst) = getelementptr inbounds \(envTyName), ptr \(envPtr), i32 0, i32 \(idx + 1)")
                ir.emit("store i64 \(lVal), ptr \(lDst)")
                idx += 2
            } else if cap.slot.isPointer {
                let dst = ir.fresh("ce_p")
                ir.emit("\(dst) = getelementptr inbounds \(envTyName), ptr \(envPtr), i32 0, i32 \(idx)")
                ir.emit("store ptr \(cap.slot.irName), ptr \(dst)")
                idx += 1
            } else {
                let tyIR = llvmType(cap.slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let dst = ir.fresh("ce_v")
                ir.emit("\(dst) = getelementptr inbounds \(envTyName), ptr \(envPtr), i32 0, i32 \(idx)")
                ir.emit("store \(tyIR) \(cap.slot.irName), ptr \(dst)")
                idx += 1
            }
        }
        return envPtr
    }

    private static func unpackClosureEnv(
        envTyName: String,
        captures: [(name: String, slot: LocalSlot)],
        into clIR: inout IRBuilder
    ) {
        var idx = 0
        for cap in captures {
            if case .span = cap.slot.type.unwrappedSecret {
                let pPtr = clIR.fresh("uc_p")
                let pVal = clIR.fresh("uc_pv")
                let lPtr = clIR.fresh("uc_l")
                let lVal = clIR.fresh("uc_lv")
                clIR.emit("\(pPtr) = getelementptr inbounds \(envTyName), ptr %__al_env, i32 0, i32 \(idx)")
                clIR.emit("\(pVal) = load ptr, ptr \(pPtr)")
                clIR.emit("\(lPtr) = getelementptr inbounds \(envTyName), ptr %__al_env, i32 0, i32 \(idx + 1)")
                clIR.emit("\(lVal) = load i64, ptr \(lPtr)")
                clIR.locals[cap.name] = LocalSlot(irName: pVal, type: cap.slot.type, isPointer: false, lenName: lVal)
                idx += 2
            } else if cap.slot.isPointer {
                let cPtr = clIR.fresh("uc_p")
                let cVal = clIR.fresh("uc_pv")
                clIR.emit("\(cPtr) = getelementptr inbounds \(envTyName), ptr %__al_env, i32 0, i32 \(idx)")
                clIR.emit("\(cVal) = load ptr, ptr \(cPtr)")
                clIR.locals[cap.name] = LocalSlot(irName: cVal, type: cap.slot.type, isPointer: true, lenName: nil)
                idx += 1
            } else {
                let tyIR = llvmType(cap.slot.type, layouts: clIR.structLayouts, enumLayouts: clIR.enumLayouts)
                let cPtr = clIR.fresh("uc_p")
                let cVal = clIR.fresh("uc_pv")
                clIR.emit("\(cPtr) = getelementptr inbounds \(envTyName), ptr %__al_env, i32 0, i32 \(idx)")
                clIR.emit("\(cVal) = load \(tyIR), ptr \(cPtr)")
                clIR.locals[cap.name] = LocalSlot(irName: cVal, type: cap.slot.type, isPointer: false, lenName: nil)
                idx += 1
            }
        }
    }
}
