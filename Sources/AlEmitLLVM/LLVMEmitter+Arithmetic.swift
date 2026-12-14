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
        if ir.emitRuntimeChecks && (tyStr == "i8" || tyStr == "i16" || tyStr == "i32" || tyStr == "i64") {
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
            let bits = tyStr == "i8" ? 8 : (tyStr == "i16" ? 16 : (tyStr == "i32" ? 32 : 64))
            let maxVal: Int64 = bits == 64 ? Int64.max : (Int64(1) << (bits - 1)) - 1
            let minVal: Int64 = bits == 64 ? Int64.min : -(Int64(1) << (bits - 1))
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
}
