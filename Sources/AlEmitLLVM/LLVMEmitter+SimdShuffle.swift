internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitSimdLaneShuffleOrTbl(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        if method == "rotate_lanes" {
            guard op.lanes == 4, let shiftExpr = args.first?.value else { return op.lhs }
            if case .intLit(let shift) = shiftExpr {
                let s = ((Int(shift) % 4) + 4) % 4
                if s == 0 { return op.lhs }
                let idxs = (0 ..< 4).map { "i32 \(($0 + s) % 4)" }.joined(separator: ", ")
                let res = ir.fresh("vrl")
                ir.emit("\(res) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <\(idxs)>")
                return res
            }
            // Branchless dynamic lane rotation (`shift & 3`): 3 constant shuffles + 2-level select (CT-safe!).
            let rawS = emitExpr(shiftExpr, hint: .u32, into: &ir)
            let s32 = coerceValue(rawS, from: inferExprType(shiftExpr, ir: ir, hint: .u32), to: .u32, into: &ir)
            let bit0 = ir.fresh("vrl_b0")
            let bit1 = ir.fresh("vrl_b1")
            let c0 = ir.fresh("vrl_c0")
            let c1 = ir.fresh("vrl_c1")
            let r1 = ir.fresh("vrl_1")
            let r2 = ir.fresh("vrl_2")
            let r3 = ir.fresh("vrl_3")
            let lo = ir.fresh("vrl_lo")
            let hi = ir.fresh("vrl_hi")
            let out = ir.fresh("vrl_dyn")
            ir.emit("\(bit0) = and i32 \(s32), 1")
            ir.emit("\(c0) = icmp ne i32 \(bit0), 0")
            ir.emit("\(bit1) = and i32 \(s32), 2")
            ir.emit("\(c1) = icmp ne i32 \(bit1), 0")
            ir.emit(
                "\(r1) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 1, i32 2, i32 3, i32 0>"
            )
            ir.emit(
                "\(r2) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 2, i32 3, i32 0, i32 1>"
            )
            ir.emit(
                "\(r3) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 3, i32 0, i32 1, i32 2>"
            )
            ir.emit("\(lo) = select i1 \(c0), \(op.vTy) \(r1), \(op.vTy) \(op.lhs)")
            ir.emit("\(hi) = select i1 \(c0), \(op.vTy) \(r3), \(op.vTy) \(r2)")
            ir.emit("\(out) = select i1 \(c1), \(op.vTy) \(hi), \(op.vTy) \(lo)")
            return out
        }
        guard op.lanes == 16, op.elem == .u8, let idxExpr = args.first?.value else { return op.lhs }
        let idxVec = emitExpr(idxExpr, hint: op.simdTy, into: &ir)
        if ir.platform == .darwinArm64 || ir.platform == .iosArm64 || ir.platform == .iosArm64Simulator {
            ir.runtime.simdIntrinsics.insert(
                "declare <16 x i8> @llvm.aarch64.neon.tbl1.v16i8(<16 x i8>, <16 x i8>) nounwind readnone"
            )
            let res = ir.fresh("vtbl")
            ir.emit(
                "\(res) = call <16 x i8> @llvm.aarch64.neon.tbl1.v16i8(<16 x i8> \(op.lhs), <16 x i8> \(idxVec))"
            )
            return res
        }
        return emitPortableTbl16(table: op.lhs, indices: idxVec, into: &ir)
    }

    static func emitSimdSplat(expr: Expr, lanes: Int, elem: AlType, into ir: inout IRBuilder) -> String {
        let eTy = llvmType(elem)
        if case .intLit(let lit) = expr {
            return splatLiteral("\(lit)", lanes: lanes, eTy: eTy)
        }
        let raw = emitExpr(expr, hint: elem, into: &ir)
        let val = coerceValue(raw, from: inferExprType(expr, ir: ir, hint: elem), to: elem, into: &ir)
        let vTy = simdIRType(lanes: lanes, elem: elem)
        let ins = ir.fresh("vs_i")
        let splat = ir.fresh("vs_v")
        let mask = "<" + Array(repeating: "i32 0", count: lanes).joined(separator: ", ") + ">"
        ir.emit("\(ins) = insertelement \(vTy) poison, \(eTy) \(val), i32 0")
        ir.emit("\(splat) = shufflevector \(vTy) \(ins), \(vTy) poison, <\(lanes) x i32> \(mask)")
        return splat
    }

    static func splatLiteral(_ literal: String, lanes: Int, eTy: String) -> String {
        "<" + Array(repeating: "\(eTy) \(literal)", count: lanes).joined(separator: ", ") + ">"
    }
}
