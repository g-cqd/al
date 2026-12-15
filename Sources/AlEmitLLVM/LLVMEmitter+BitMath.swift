internal import AlCheck
internal import AlParse

/// Hardware bit-manipulation & IEEE-754 FMA intrinsics (`Bits.*` and `Math.*`) lowering directly
/// to LLVM intrinsics (`@llvm.cttz`, `@llvm.ctlz`, `@llvm.ctpop`, `@llvm.fshl`, `@llvm.fshr`,
/// `@llvm.bswap`, `@llvm.fma`) -> single-cycle ARM64 (`rbit+clz`, `clz`, `cnt`, `extr`, `rev`, `fmadd`)
/// and x86-64 (`tzcnt`, `lzcnt`, `popcnt`, `rol`/`ror`, `bswap`, `vfmadd`) instructions.
extension LLVMEmitter {
    /// Portable 16-byte SIMD lookup (`table[indices[i]]`, `0` if `indices[i] >= 16`) for non-ARM64 targets.
    static func emitPortableTbl16(table: String, indices: String, into ir: inout IRBuilder) -> String {
        let tabSlot = ir.fresh("vtbl_tab")
        ir.emit("\(tabSlot) = alloca <16 x i8>, align 16")
        ir.emit("store <16 x i8> \(table), ptr \(tabSlot), align 16")
        var acc = "zeroinitializer"
        for lane in 0 ..< 16 {
            let idx = ir.fresh("vt_i")
            let inRange = ir.fresh("vt_ok")
            let clamped = ir.fresh("vt_ci")
            let idx64 = ir.fresh("vt_64")
            let gep = ir.fresh("vt_p")
            let byte = ir.fresh("vt_b")
            let sel = ir.fresh("vt_v")
            let next = ir.fresh("vt_a")
            ir.emit("\(idx) = extractelement <16 x i8> \(indices), i32 \(lane)")
            ir.emit("\(inRange) = icmp ult i8 \(idx), 16")
            ir.emit("\(clamped) = select i1 \(inRange), i8 \(idx), i8 0")
            ir.emit("\(idx64) = zext i8 \(clamped) to i64")
            ir.emit("\(gep) = getelementptr inbounds i8, ptr \(tabSlot), i64 \(idx64)")
            ir.emit("\(byte) = load i8, ptr \(gep), align 1")
            ir.emit("\(sel) = select i1 \(inRange), i8 \(byte), i8 0")
            ir.emit("\(next) = insertelement <16 x i8> \(acc), i8 \(sel), i32 \(lane)")
            acc = next
        }
        return acc
    }

    static func tryEmitHardwareBitOrMathCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard case .member(.ident(let base), let method) = callee else { return nil }
        if base == "Bits" {
            return emitBitsIntrinsic(method: method, args: args, into: &ir)
        }
        if base == "Math" {
            return emitMathIntrinsic(method: method, args: args, into: &ir)
        }
        return nil
    }

    private static func emitBitsIntrinsic(
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "trailingZeros32", "trailingZeros64", "leadingZeros32", "leadingZeros64":
                guard let first = args.first else { return nil }
                let is64 = method.hasSuffix("64")
                let ty: AlType = is64 ? .u64 : .u32
                let tyStr = is64 ? "i64" : "i32"
                let intr = method.hasPrefix("trailing") ? "llvm.cttz.\(tyStr)" : "llvm.ctlz.\(tyStr)"
                let raw = emitExpr(first.value, hint: ty, into: &ir)
                let val = coerceValue(raw, from: inferExprType(first.value, ir: ir, hint: ty), to: ty, into: &ir)
                ir.runtime.bitIntrinsics.insert("declare \(tyStr) @\(intr)(\(tyStr), i1 immarg) nounwind readnone")
                let dst = ir.fresh("bits")
                ir.emit("\(dst) = call \(tyStr) @\(intr)(\(tyStr) \(val), i1 false)")
                return dst
            case "popcount32", "popcount64", "byteSwap32", "byteSwap64":
                guard let first = args.first else { return nil }
                let is64 = method.hasSuffix("64")
                let ty: AlType = is64 ? .u64 : .u32
                let tyStr = is64 ? "i64" : "i32"
                let baseIntr = method.hasPrefix("popcount") ? "llvm.ctpop" : "llvm.bswap"
                let intr = "\(baseIntr).\(tyStr)"
                let raw = emitExpr(first.value, hint: ty, into: &ir)
                let val = coerceValue(raw, from: inferExprType(first.value, ir: ir, hint: ty), to: ty, into: &ir)
                ir.runtime.bitIntrinsics.insert("declare \(tyStr) @\(intr)(\(tyStr)) nounwind readnone")
                let dst = ir.fresh("bits")
                ir.emit("\(dst) = call \(tyStr) @\(intr)(\(tyStr) \(val))")
                return dst
            case "rotateLeft32", "rotateLeft64", "rotateRight32", "rotateRight64":
                guard args.count >= 2 else { return nil }
                let is64 = method.hasSuffix("64")
                let ty: AlType = is64 ? .u64 : .u32
                let tyStr = is64 ? "i64" : "i32"
                let intr = method.hasPrefix("rotateLeft") ? "llvm.fshl.\(tyStr)" : "llvm.fshr.\(tyStr)"
                let rawV = emitExpr(args[0].value, hint: ty, into: &ir)
                let v = coerceValue(rawV, from: inferExprType(args[0].value, ir: ir, hint: ty), to: ty, into: &ir)
                let rawN = emitExpr(args[1].value, hint: ty, into: &ir)
                let n = coerceValue(rawN, from: inferExprType(args[1].value, ir: ir, hint: ty), to: ty, into: &ir)
                ir.runtime.bitIntrinsics.insert(
                    "declare \(tyStr) @\(intr)(\(tyStr), \(tyStr), \(tyStr)) nounwind readnone"
                )
                let dst = ir.fresh("rot")
                ir.emit("\(dst) = call \(tyStr) @\(intr)(\(tyStr) \(v), \(tyStr) \(v), \(tyStr) \(n))")
                return dst
            default:
                return nil
        }
    }

    private static func emitMathIntrinsic(
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "fma32", "fma64":
                guard args.count >= 3 else { return nil }
                let is64 = method == "fma64"
                let ty: AlType = is64 ? .f64 : .f32
                let tyStr = is64 ? "double" : "float"
                let intr = is64 ? "llvm.fma.f64" : "llvm.fma.f32"
                let a = coerceValue(
                    emitExpr(args[0].value, hint: ty, into: &ir),
                    from: inferExprType(args[0].value, ir: ir, hint: ty),
                    to: ty,
                    into: &ir
                )
                let b = coerceValue(
                    emitExpr(args[1].value, hint: ty, into: &ir),
                    from: inferExprType(args[1].value, ir: ir, hint: ty),
                    to: ty,
                    into: &ir
                )
                let c = coerceValue(
                    emitExpr(args[2].value, hint: ty, into: &ir),
                    from: inferExprType(args[2].value, ir: ir, hint: ty),
                    to: ty,
                    into: &ir
                )
                ir.runtime.bitIntrinsics.insert(
                    "declare \(tyStr) @\(intr)(\(tyStr), \(tyStr), \(tyStr)) nounwind readnone"
                )
                let dst = ir.fresh("fma")
                ir.emit("\(dst) = call \(tyStr) @\(intr)(\(tyStr) \(a), \(tyStr) \(b), \(tyStr) \(c))")
                return dst
            case "sqrt32", "sqrt64":
                guard let first = args.first else { return nil }
                let is64 = method == "sqrt64"
                let ty: AlType = is64 ? .f64 : .f32
                let tyStr = is64 ? "double" : "float"
                let intr = is64 ? "llvm.sqrt.f64" : "llvm.sqrt.f32"
                let a = coerceValue(
                    emitExpr(first.value, hint: ty, into: &ir),
                    from: inferExprType(first.value, ir: ir, hint: ty),
                    to: ty,
                    into: &ir
                )
                ir.runtime.bitIntrinsics.insert("declare \(tyStr) @\(intr)(\(tyStr)) nounwind readnone")
                let dst = ir.fresh("sqrt")
                ir.emit("\(dst) = call \(tyStr) @\(intr)(\(tyStr) \(a))")
                return dst
            default:
                return nil
        }
    }
}
