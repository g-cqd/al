internal import AlCheck
internal import AlParse

/// Low-level owned heap buffer intrinsics (`UnsafeRawBuffer`) backing linear auto-growing stdlib containers
/// (`Array`, `Dictionary`, `String`, `OwnedVectorU64`, `OwnedMapU64`) via `calloc`/`realloc`/`free` with zero Swift bridge.
extension LLVMEmitter {
    static func tryEmitRawBufCall(
        method: String,
        genericArgs: [TypeExpr] = [],
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "elem_size":
                let elemTy = genericArgs.first.map(resolveTypeExpr) ?? .u64
                let irTy = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let gep = ir.fresh("sz_p")
                let sz = ir.fresh("sz_v")
                ir.emit("\(gep) = getelementptr \(irTy), ptr null, i64 1")
                ir.emit("\(sz) = ptrtoint ptr \(gep) to i64")
                return sz
            case "load":
                let elemTy = genericArgs.first.map(resolveTypeExpr) ?? .u64
                let irTy = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                return emitRawLoad(args: args, elemIR: irTy, align: byteStride(for: elemTy), into: &ir)
            case "trap":
                ir.runtime.needsTrap = true
                ir.emit("call void @llvm.trap()")
                ir.emitTerminator("unreachable")
                return "0"
            case "store":
                let elemTy = genericArgs.first.map(resolveTypeExpr) ?? .u64
                let irTy = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                return emitRawStore(
                    args: args,
                    elemType: elemTy,
                    elemIR: irTy,
                    align: byteStride(for: elemTy),
                    into: &ir
                )
            case "alloc":
                return emitRawAlloc(args: args, into: &ir)
            case "realloc":
                guard args.count >= 2 else { return "0" }
                ir.runtime.needsRealloc = true
                let ptr = emitRawPtr(args[0].value, into: &ir)
                let bytes = emitRawU64(args[1].value, into: &ir)
                let next = ir.fresh("rb_re")
                let asInt = ir.fresh("rb_rei")
                ir.emit("\(next) = call ptr @realloc(ptr \(ptr), i64 \(bytes))")
                ir.emit("\(asInt) = ptrtoint ptr \(next) to i64")
                return asInt
            case "free":
                return emitRawFree(args: args, into: &ir)
            case "load_u8": return emitRawLoad(args: args, elemIR: "i8", align: 1, into: &ir)
            case "load_u64": return emitRawLoad(args: args, elemIR: "i64", align: 8, into: &ir)
            case "atomic_load_u64": return emitRawAtomicLoadU64(args: args, into: &ir)
            case "atomic_store_u64": return emitRawAtomicStoreU64(args: args, into: &ir)
            case "load_simd16": return emitRawLoadSimd16(args: args, into: &ir)
            case "store_u8": return emitRawStore(args: args, elemType: .u8, elemIR: "i8", align: 1, into: &ir)
            case "store_u64":
                return emitRawStore(args: args, elemType: .u64, elemIR: "i64", align: 8, into: &ir)
            case "str_byte":
                return emitRawStrByte(args: args, into: &ir)
            case "tlsGet":
                ir.runtime.needsThreadLocalSlot = true
                let val = ir.fresh("tls_v")
                ir.emit("\(val) = call i64 @__al_tls_get()")
                return val
            case "tlsSet":
                guard let vExpr = args.first?.value else { return "0" }
                ir.runtime.needsThreadLocalSlot = true
                let val = emitRawU64(vExpr, into: &ir)
                ir.emit("call void @__al_tls_set(i64 \(val))")
                return "0"
            case "argvAt", "pointerToU64", "u64ToPointer",
                "call0", "call1", "call2", "call3", "call4", "call5", "call6", "call7":
                return emitRawPureBridge(method: method, args: args, into: &ir)
            default:
                return nil
        }
    }

    private static func emitRawStrByte(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "0" }
        let strPtr = emitExpr(args[0].value, hint: .structType("Str"), into: &ir)
        let idx = emitRawU64(args[1].value, into: &ir)
        let gep = ir.fresh("sb_p")
        let val = ir.fresh("sb_v")
        ir.emit("\(gep) = getelementptr inbounds i8, ptr \(strPtr), i64 \(idx)")
        ir.emit("\(val) = load i8, ptr \(gep), align 1")
        return val
    }

    private static func emitRawPureBridge(method: String, args: [CallArg], into ir: inout IRBuilder) -> String {
        switch method {
            case "argvAt":
                guard args.count >= 2 else { return "null" }
                let argvPtr = emitRawPtr(args[0].value, into: &ir)
                let idx = emitRawU64(args[1].value, into: &ir)
                let gep = ir.fresh("av_p")
                let val = ir.fresh("av_v")
                ir.emit("\(gep) = getelementptr inbounds ptr, ptr \(argvPtr), i64 \(idx)")
                ir.emit("\(val) = load ptr, ptr \(gep), align 8")
                return val
            case "pointerToU64":
                guard let pExpr = args.first?.value else { return "0" }
                let iv = ir.fresh("p2i")
                ir.emit("\(iv) = ptrtoint ptr \(emitRawPtr(pExpr, into: &ir)) to i64")
                return iv
            case "u64ToPointer":
                guard let vExpr = args.first?.value else { return "null" }
                let p = ir.fresh("i2p")
                ir.emit("\(p) = inttoptr i64 \(emitRawU64(vExpr, into: &ir)) to ptr")
                return p
            default:
                guard let fnExpr = args.first?.value else { return "0" }
                let fnPtr = emitRawPtr(fnExpr, into: &ir)
                let callArgs = args.dropFirst().map { "i64 \(emitRawU64($0.value, into: &ir))" }
                let res = ir.fresh("rcall")
                ir.emit("\(res) = call i64 \(fnPtr)(\(callArgs.joined(separator: ", ")))")
                return res
        }
    }

    private static func emitRawLoadSimd16(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "zeroinitializer" }
        let ptr = emitRawPtr(args[0].value, into: &ir)
        let idx = emitRawU64(args[1].value, into: &ir)
        let gep = ir.fresh("rb_v16p")
        let val = ir.fresh("rb_v16v")
        ir.emit("\(gep) = getelementptr inbounds i8, ptr \(ptr), i64 \(idx)")
        ir.emit("\(val) = load <16 x i8>, ptr \(gep), align 1")
        return val
    }

    private static func emitRawAtomicLoadU64(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "0" }
        let idx = emitRawU64(args[1].value, into: &ir)
        let ptr: String
        if let (sPtr, sLen, _) = emitSpanPair(args[0].value, into: &ir) {
            if ir.emitRuntimeChecks {
                let ok = ir.fresh("aoob_ok")
                ir.emit("\(ok) = icmp ult i64 \(idx), \(sLen)")
                emitTrapGuard(cond: ok, into: &ir)
            }
            ptr = sPtr
        } else {
            ptr = emitRawPtr(args[0].value, into: &ir)
        }
        let gep = ir.fresh("rb_alp")
        let val = ir.fresh("rb_alv")
        ir.emit("\(gep) = getelementptr inbounds i64, ptr \(ptr), i64 \(idx)")
        ir.emit("\(val) = load atomic i64, ptr \(gep) monotonic, align 8")
        return val
    }

    private static func emitRawAtomicStoreU64(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 3 else { return "0" }
        let idx = emitRawU64(args[1].value, into: &ir)
        let val = emitRawU64(args[2].value, into: &ir)
        let ptr: String
        if let (sPtr, sLen, _) = emitSpanPair(args[0].value, into: &ir) {
            if ir.emitRuntimeChecks {
                let ok = ir.fresh("aoob_ok")
                ir.emit("\(ok) = icmp ult i64 \(idx), \(sLen)")
                emitTrapGuard(cond: ok, into: &ir)
            }
            ptr = sPtr
        } else {
            ptr = emitRawPtr(args[0].value, into: &ir)
        }
        let gep = ir.fresh("rb_asp")
        ir.emit("\(gep) = getelementptr inbounds i64, ptr \(ptr), i64 \(idx)")
        ir.emit("store atomic i64 \(val), ptr \(gep) monotonic, align 8")
        return "0"
    }

    private static func emitRawLoad(args: [CallArg], elemIR: String, align: Int, into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return "0" }
        let ptr = emitRawPtr(args[0].value, into: &ir)
        let idx = emitRawU64(args[1].value, into: &ir)
        let gep = ir.fresh("rb_lp")
        let val = ir.fresh("rb_lv")
        ir.emit("\(gep) = getelementptr inbounds \(elemIR), ptr \(ptr), i64 \(idx)")
        ir.emit("\(val) = load \(elemIR), ptr \(gep), align \(align)")
        return val
    }

    private static func emitRawStore(
        args: [CallArg],
        elemType: AlType,
        elemIR: String,
        align: Int,
        into ir: inout IRBuilder
    ) -> String {
        guard args.count >= 3 else { return "0" }
        let ptr = emitRawPtr(args[0].value, into: &ir)
        let idx = emitRawU64(args[1].value, into: &ir)
        let rawV = emitExpr(args[2].value, hint: elemType, into: &ir)
        let v = coerceValue(rawV, from: inferExprType(args[2].value, ir: ir, hint: elemType), to: elemType, into: &ir)
        let gep = ir.fresh("rb_sp")
        ir.emit("\(gep) = getelementptr inbounds \(elemIR), ptr \(ptr), i64 \(idx)")
        ir.emit("store \(elemIR) \(v), ptr \(gep), align \(align)")
        return "0"
    }

    private static func emitRawAlloc(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard let nExpr = args.first?.value else { return "0" }
        ir.runtime.needsHeapAlloc = true
        let bytes = emitRawU64(nExpr, into: &ir)
        let ptr = ir.fresh("rb_ptr")
        let asInt = ir.fresh("rb_i")
        if ir.checkLeaks {
            ir.runtime.needsTestRuntime = true
            ir.runtime.needsTestLeakCheck = true
            ir.emit("\(ptr) = call ptr @__al_test_alloc(i64 \(bytes), i64 1)")
        } else {
            ir.emit("\(ptr) = call ptr @calloc(i64 \(bytes), i64 1)")
        }
        ir.emit("\(asInt) = ptrtoint ptr \(ptr) to i64")
        return asInt
    }

    private static func emitRawFree(args: [CallArg], into ir: inout IRBuilder) -> String {
        guard let pExpr = args.first?.value else { return "0" }
        ir.runtime.needsHeapAlloc = true
        let ptr = emitRawPtr(pExpr, into: &ir)
        if ir.checkLeaks {
            ir.runtime.needsTestRuntime = true
            ir.runtime.needsTestLeakCheck = true
            ir.emit("call void @__al_test_free(ptr \(ptr))")
        } else {
            ir.emit("call void @free(ptr \(ptr))")
        }
        return "0"
    }

    private static func emitRawU64(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: .u64, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: .u64), to: .u64, into: &ir)
    }

    private static func byteStride(for ty: AlType) -> Int {
        AlEmitLLVMContracts.scalarByteStride(bitWidth: bitWidth(ty))
    }

    private static func emitRawPtr(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let ty = inferExprType(expr, ir: ir, hint: .u64).unwrappedSecret
        if ty == .structType("Str") {
            return emitExpr(expr, hint: .structType("Str"), into: &ir)
        }
        if case .span = ty, let (sPtr, _, _) = emitSpanPair(expr, into: &ir) {
            return sPtr
        }
        let intVal = emitRawU64(expr, into: &ir)
        let ptr = ir.fresh("rb_p")
        ir.emit("\(ptr) = inttoptr i64 \(intVal) to ptr")
        return ptr
    }
}
