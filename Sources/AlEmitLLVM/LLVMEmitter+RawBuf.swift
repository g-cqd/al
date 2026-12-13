internal import AlCheck
internal import AlParse

/// Low-level owned heap buffer intrinsics (`RawBuf`) backing linear auto-growing stdlib containers
/// (`Array`, `Dictionary`, `String`, `OwnedVecU64`, `OwnedMapU64`) via `calloc`/`realloc`/`free` with zero Swift bridge.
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
                return "\(byteStride(for: elemTy))"
            case "load":
                let elemTy = genericArgs.first.map(resolveTypeExpr) ?? .u64
                let irTy = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                return emitRawLoad(args: args, elemIR: irTy, align: byteStride(for: elemTy), into: &ir)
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
                guard let nExpr = args.first?.value else { return "0" }
                ir.runtime.needsHeapAlloc = true
                let bytes = emitRawU64(nExpr, into: &ir)
                let ptr = ir.fresh("rb_ptr")
                let asInt = ir.fresh("rb_i")
                ir.emit("\(ptr) = call ptr @calloc(i64 \(bytes), i64 1)")
                ir.emit("\(asInt) = ptrtoint ptr \(ptr) to i64")
                return asInt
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
                guard let pExpr = args.first?.value else { return "0" }
                ir.runtime.needsHeapAlloc = true
                let ptr = emitRawPtr(pExpr, into: &ir)
                ir.emit("call void @free(ptr \(ptr))")
                return "0"
            case "load_u8":
                return emitRawLoad(args: args, elemIR: "i8", align: 1, into: &ir)
            case "load_u64":
                return emitRawLoad(args: args, elemIR: "i64", align: 8, into: &ir)
            case "store_u8":
                return emitRawStore(args: args, elemType: .u8, elemIR: "i8", align: 1, into: &ir)
            case "store_u64":
                return emitRawStore(args: args, elemType: .u64, elemIR: "i64", align: 8, into: &ir)
            case "str_byte":
                guard args.count >= 2 else { return "0" }
                let strPtr = emitExpr(args[0].value, hint: .span(.u8), into: &ir)
                let idx = emitRawU64(args[1].value, into: &ir)
                let gep = ir.fresh("sb_p")
                let val = ir.fresh("sb_v")
                ir.emit("\(gep) = getelementptr inbounds i8, ptr \(strPtr), i64 \(idx)")
                ir.emit("\(val) = load i8, ptr \(gep), align 1")
                return val
            default:
                return nil
        }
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

    private static func emitRawU64(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: .u64, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: .u64), to: .u64, into: &ir)
    }

    private static func byteStride(for ty: AlType) -> Int {
        switch ty.unwrappedSecret {
            case .bool, .u8: return 1
            case .u16: return 2
            case .u32, .i32, .f32: return 4
            default: return 8
        }
    }

    private static func emitRawPtr(_ expr: Expr, into ir: inout IRBuilder) -> String {
        let intVal = emitRawU64(expr, into: &ir)
        let ptr = ir.fresh("rb_p")
        ir.emit("\(ptr) = inttoptr i64 \(intVal) to ptr")
        return ptr
    }
}
