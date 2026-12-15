internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitCheckedIntArith(
        op: String,
        signed: Bool,
        tyStr: String,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) -> String {
        let dst = ir.fresh("op")
        if ir.emitRuntimeChecks
            && (tyStr == "i8" || tyStr == "i16" || tyStr == "i32" || tyStr == "i64" || tyStr == "i128")
        {
            let prefix = signed ? "s" : "u"
            let intr = "@llvm.\(prefix)\(op).with.overflow.\(tyStr)"
            ir.runtime.overflowIntrinsics.insert(
                "declare { \(tyStr), i1 } \(intr)(\(tyStr), \(tyStr)) nounwind readnone"
            )
            let pair = ir.fresh("ov_pair")
            let ov = ir.fresh("ov_flag")
            let ok = ir.fresh("ov_ok")
            ir.emit("\(pair) = call { \(tyStr), i1 } \(intr)(\(tyStr) \(lhs), \(tyStr) \(rhs))")
            ir.emit("\(ov) = extractvalue { \(tyStr), i1 } \(pair), 1")
            ir.emit("\(ok) = xor i1 \(ov), true")
            emitTrapGuard(cond: ok, into: &ir)
            ir.emit("\(dst) = extractvalue { \(tyStr), i1 } \(pair), 0")
            return dst
        }
        let nwFlag = signed ? "nsw" : "nuw"
        ir.emit("\(dst) = \(op) \(nwFlag) \(tyStr) \(lhs), \(rhs)")
        return dst
    }

    static func emitSaturatingIntArith(
        op: String,
        signed: Bool,
        tyStr: String,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) -> String {
        let prefix = signed ? "s" : "u"
        let intr = "@llvm.\(prefix)\(op).sat.\(tyStr)"
        ir.runtime.overflowIntrinsics.insert("declare \(tyStr) \(intr)(\(tyStr), \(tyStr)) nounwind readnone")
        let dst = ir.fresh("sat")
        ir.emit("\(dst) = call \(tyStr) \(intr)(\(tyStr) \(lhs), \(tyStr) \(rhs))")
        return dst
    }

    static func emitSaturatingMul(
        signed: Bool,
        tyStr: String,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) -> String {
        let prefix = signed ? "s" : "u"
        let intr = "@llvm.\(prefix)mul.with.overflow.\(tyStr)"
        ir.runtime.overflowIntrinsics.insert(
            "declare { \(tyStr), i1 } \(intr)(\(tyStr), \(tyStr)) nounwind readnone"
        )
        let pair = ir.fresh("smul_p")
        let prod = ir.fresh("smul_v")
        let ov = ir.fresh("smul_ov")
        ir.emit("\(pair) = call { \(tyStr), i1 } \(intr)(\(tyStr) \(lhs), \(tyStr) \(rhs))")
        ir.emit("\(prod) = extractvalue { \(tyStr), i1 } \(pair), 0")
        ir.emit("\(ov) = extractvalue { \(tyStr), i1 } \(pair), 1")
        let satVal: String
        if !signed {
            satVal = "-1"
        } else {
            let bits = tyStr == "i8" ? 8 : (tyStr == "i16" ? 16 : (tyStr == "i32" ? 32 : (tyStr == "i64" ? 64 : 128)))
            let maxVal = bits <= 64 ? "\(AlEmitLLVMContracts.signedMaxForBits(bits))" : signedMaxLiteral(width: bits)
            let minVal = bits <= 64 ? "\(AlEmitLLVMContracts.signedMinForBits(bits))" : signedMinLiteral(width: bits)
            let xored = ir.fresh("smul_x")
            let isNeg = ir.fresh("smul_neg")
            let lim = ir.fresh("smul_lim")
            ir.emit("\(xored) = xor \(tyStr) \(lhs), \(rhs)")
            ir.emit("\(isNeg) = icmp slt \(tyStr) \(xored), 0")
            ir.emit("\(lim) = select i1 \(isNeg), \(tyStr) \(minVal), \(tyStr) \(maxVal)")
            satVal = lim
        }
        let dst = ir.fresh("sat")
        ir.emit("\(dst) = select i1 \(ov), \(tyStr) \(satVal), \(tyStr) \(prod)")
        return dst
    }

    /// Runtime guards for `/` and `%` in unverified code: a zero divisor traps, and so does signed `MIN / -1` (and
    /// `MIN % -1`), which LLVM leaves undefined and x86 faults on.
    static func emitDivisionGuards(
        signed: Bool,
        width: Int,
        tyStr: String,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) {
        let nonZero = ir.fresh("div_nz")
        ir.emit("\(nonZero) = icmp ne \(tyStr) \(rhs), 0")
        emitTrapGuard(cond: nonZero, into: &ir)
        guard signed else { return }
        let isMin = ir.fresh("div_lmin")
        let isMinusOne = ir.fresh("div_rm1")
        let both = ir.fresh("div_ovf")
        let ok = ir.fresh("div_ok")
        ir.emit("\(isMin) = icmp eq \(tyStr) \(lhs), \(signedMinLiteral(width: width))")
        ir.emit("\(isMinusOne) = icmp eq \(tyStr) \(rhs), -1")
        ir.emit("\(both) = and i1 \(isMin), \(isMinusOne)")
        ir.emit("\(ok) = xor i1 \(both), true")
        emitTrapGuard(cond: ok, into: &ir)
    }

    /// Runtime guard for `<<` and `>>` in unverified code: a shift by the bit width or more is poison in LLVM.
    static func emitShiftGuard(width: Int, tyStr: String, amount: String, into ir: inout IRBuilder) {
        let inRange = ir.fresh("shift_ok")
        ir.emit("\(inRange) = icmp ult \(tyStr) \(amount), \(width)")
        emitTrapGuard(cond: inRange, into: &ir)
    }

    /// The most negative value of a signed integer of `width` bits, as an LLVM integer literal.
    static func signedMinLiteral(width: Int) -> String {
        LiteralInt(Int64(1)).shiftedLeft(width - 1)?.negated().description ?? "\(Int64.min)"
    }

    /// The largest positive value of a signed integer of `width` bits, as an LLVM integer literal.
    static func signedMaxLiteral(width: Int) -> String {
        LiteralInt(Int64(1)).shiftedLeft(width - 1)?.subtracting(LiteralInt(Int64(1)))?.description ?? "\(Int64.max)"
    }
}
