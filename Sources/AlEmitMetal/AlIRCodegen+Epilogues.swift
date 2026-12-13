internal import AlIR

extension AlIRCodegen {
    static func epilogueHasBias(_ epilogue: [AlIREpilogueStage]) -> Bool {
        epilogue.contains {
            if case .biasAdd = $0 { return true }
            return false
        }
    }

    static func epilogueNeedsExp(_ epilogue: [AlIREpilogueStage]) -> Bool {
        epilogue.contains {
            if case .activation(let act) = $0 {
                return act == .sigmoid || act == .silu || act == .tanh || act == .gelu
            }
            return false
        }
    }

    static func splatV64(_ scalarLit: String, name: String, into lines: inout [String]) -> String {
        let ins = "%\(name)_ins"
        let spl = "%\(name)_spl"
        lines.append("  \(ins) = insertelement <64 x float> poison, float \(scalarLit), i64 0")
        lines.append("  \(spl) = shufflevector <64 x float> \(ins), <64 x float> poison, <64 x i32> zeroinitializer")
        return spl
    }

    /// Hardware-verified AGX3 `simdgroup_float8x8` per-lane `<64 x float>` ownership map:
    /// Each of the 32 lanes owns elements `[0]` and `[1]` at even column
    /// `col0 = ((lane & 1) << 1) | ((lane & 8) >> 1)` and `col1 = col0 | 1`
    /// (row `((lane >> 1) & 3) | ((lane & 16) >> 2)`).
    static func emitLaneColumnOffset(laneReg: String = "%lane", outReg: String = "%laneCol64") -> String {
        """
          %lc_lo0 = shl i32 \(laneReg), 1
          %lc_lo = and i32 %lc_lo0, 2
          %lc_hi0 = lshr i32 \(laneReg), 1
          %lc_hi = and i32 %lc_hi0, 4
          %lc_32 = or i32 %lc_lo, %lc_hi
          \(outReg) = zext i32 %lc_32 to i64
        """
    }

    /// Emits in-register `<64 x float>` bias-add + activation directly on a `simdgroup_float8x8`
    /// vector register before `simdgroup_matrix_8x8_store` — zero barrier, zero TG bounce, zero reload!
    static func emitInRegisterTileEpilogue(
        inputReg: String,
        prefix: String,
        epilogue: [AlIREpilogueStage],
        biasColBaseReg: String? = nil
    ) -> (lines: [String], resultReg: String) {
        var lines: [String] = []
        var cur = inputReg
        for (idx, stage) in epilogue.enumerated() {
            switch stage {
                case .biasAdd:
                    if let baseReg = biasColBaseReg {
                        cur = emitV64ColumnBias(input: cur, baseReg: baseReg, tag: "\(prefix)_b\(idx)", into: &lines)
                    }
                case .activation(let act):
                    cur = emitSingleV64Activation(act, input: cur, tag: "\(prefix)_\(idx)", into: &lines)
            }
        }
        return (lines, cur)
    }

    private static func emitV64ColumnBias(
        input: String,
        baseReg: String,
        tag: String,
        into lines: inout [String]
    ) -> String {
        let mask = (["i32 0", "i32 1"] + [String](repeating: "i32 0", count: 62)).joined(separator: ", ")
        lines.append("  %\(tag)_ci = add nuw nsw i64 \(baseReg), %laneCol64")
        lines.append("  %\(tag)_bp = getelementptr inbounds float, float addrspace(1)* %bias, i64 %\(tag)_ci")
        lines.append("  %\(tag)_bv = bitcast float addrspace(1)* %\(tag)_bp to <2 x float> addrspace(1)*")
        lines.append("  %\(tag)_b2 = load <2 x float>, <2 x float> addrspace(1)* %\(tag)_bv, align 8")
        lines.append("  %\(tag)_b64 = shufflevector <2 x float> %\(tag)_b2, <2 x float> poison, <64 x i32> <\(mask)>")
        lines.append("  %\(tag)_add = fadd fast <64 x float> \(input), %\(tag)_b64")
        return "%\(tag)_add"
    }

    private static func emitSingleV64Activation(
        _ act: AlIRElemOp,
        input: String,
        tag: String,
        into lines: inout [String]
    ) -> String {
        switch act {
            case .relu:
                lines.append("  %\(tag)_pos = fcmp fast ogt <64 x float> \(input), zeroinitializer")
                lines.append(
                    "  %\(tag)_relu = select fast <64 x i1> %\(tag)_pos, <64 x float> \(input), <64 x float> zeroinitializer"
                )
                return "%\(tag)_relu"
            case .abs:
                lines.append("  %\(tag)_neg = fneg fast <64 x float> \(input)")
                lines.append("  %\(tag)_apos = fcmp fast oge <64 x float> \(input), zeroinitializer")
                lines.append(
                    "  %\(tag)_abs = select fast <64 x i1> %\(tag)_apos, <64 x float> \(input), <64 x float> %\(tag)_neg"
                )
                return "%\(tag)_abs"
            case .sigmoid, .silu:
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                lines.append("  %\(tag)_neg = fneg fast <64 x float> \(input)")
                lines.append("  %\(tag)_exp = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> %\(tag)_neg)")
                lines.append("  %\(tag)_den = fadd fast <64 x float> %\(tag)_exp, \(ones)")
                lines.append("  %\(tag)_out = fdiv fast <64 x float> \(act == .silu ? input : ones), %\(tag)_den")
                return "%\(tag)_out"
            case .tanh:
                let twos = splatV64("2.000000e+00", name: "\(tag)_two", into: &lines)
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                lines.append("  %\(tag)_m2x = fmul fast <64 x float> \(input), \(twos)")
                lines.append("  %\(tag)_nm2x = fneg fast <64 x float> %\(tag)_m2x")
                lines.append("  %\(tag)_exp = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> %\(tag)_nm2x)")
                lines.append("  %\(tag)_num = fsub fast <64 x float> \(ones), %\(tag)_exp")
                lines.append("  %\(tag)_den = fadd fast <64 x float> \(ones), %\(tag)_exp")
                lines.append("  %\(tag)_tanh = fdiv fast <64 x float> %\(tag)_num, %\(tag)_den")
                return "%\(tag)_tanh"
            case .gelu:
                let k = splatV64("0x3FFB3B6460000000", name: "\(tag)_gk", into: &lines)
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                lines.append("  %\(tag)_kx = fmul fast <64 x float> \(input), \(k)")
                lines.append("  %\(tag)_nkx = fneg fast <64 x float> %\(tag)_kx")
                lines.append("  %\(tag)_exp = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> %\(tag)_nkx)")
                lines.append("  %\(tag)_den = fadd fast <64 x float> %\(tag)_exp, \(ones)")
                lines.append("  %\(tag)_gelu = fdiv fast <64 x float> \(input), %\(tag)_den")
                return "%\(tag)_gelu"
            default:
                return input
        }
    }
}
