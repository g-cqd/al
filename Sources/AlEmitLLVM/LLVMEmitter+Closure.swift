internal import AlCheck
internal import AlParse

/// Higher-order closure & function-pointer lowering (`(T) -> U` parameters, inline `{ x in ... }`
/// closure thunks, and indirect LLVM calls `call <ret> %fn_ptr(<args>)`).
extension LLVMEmitter {
    static func emitClosureThunk(
        params: [String],
        body: BlockExpr,
        expectedFnType: AlType,
        into ir: inout IRBuilder
    ) -> String {
        guard case .fnType(let paramTypes, let retType) = expectedFnType.unwrappedSecret else {
            return "null"
        }
        let id = ir.runtime.nextWorkerId
        ir.runtime.nextWorkerId += 1
        let fnName = "@__al_cl_\(id)"

        var clIR = IRBuilder(
            fnSigs: ir.fnSigs,
            nativeFns: ir.nativeFns,
            structLayouts: ir.structLayouts,
            enumLayouts: ir.enumLayouts,
            stringPool: ir.stringPool,
            runtime: ir.runtime,
            enclosingType: ir.enclosingType,
            currentReturnType: retType
        )
        var paramDecls: [String] = []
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
        ir.runtime.workerThunks.append(
            "define internal \(retIR) \(fnName)(\(paramDecls.joined(separator: ", "))) {\n__al_entry:\n\(bodyStr)\n}"
        )
        return fnName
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

        let fnPtr: String
        if slot.isPointer {
            let loaded = ir.fresh("fn_p")
            ir.emit("\(loaded) = load ptr, ptr \(slot.irName)")
            fnPtr = loaded
        } else {
            fnPtr = slot.irName
        }

        var argPieces: [String] = []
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
}
