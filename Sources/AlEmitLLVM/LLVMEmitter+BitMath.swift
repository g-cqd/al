internal import AlCheck
internal import AlParse

/// Hardware bit-manipulation & IEEE-754 FMA intrinsics (`Bits.*` and `Math.*`) lowering directly
/// to LLVM intrinsics (`@llvm.cttz`, `@llvm.ctlz`, `@llvm.ctpop`, `@llvm.fshl`, `@llvm.fshr`,
/// `@llvm.bswap`, `@llvm.fma`) -> single-cycle ARM64 (`rbit+clz`, `clz`, `cnt`, `extr`, `rev`, `fmadd`)
/// and x86-64 (`tzcnt`, `lzcnt`, `popcnt`, `rol`/`ror`, `bswap`, `vfmadd`) instructions.
extension LLVMEmitter {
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
            default:
                return nil
        }
    }
}
