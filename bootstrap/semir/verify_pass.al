/// Formally verified Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification & AX-1 proof-flag pass (`proven`, RT-AX-1A).
///
/// Walks `SemInstBuf` in SSA order, propagates width- & signedness-exact `Interval ∩ tnum` + `Pentagon` facts,
/// and promotes verified instructions in-place via `SemInstBuf.markFlags`:
/// - Core safety flags (`bits 0..3`): `flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`
/// - AX-1 zero-bloat LLVM optimization flags (`bits 4..9`, STRICTLY gated on `!isSecret && !isConstantTimeFn`
///   and exact instruction bit width + signedness): `flagNuw`, `flagNsw`, `flagNonZero`, `flagExact`,
///   `flagNneg`, `flagDisjoint`.
proven mod bootstrap.semir.verify_pass

use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.verify_tnum
use bootstrap.semir.verify_facts
use bootstrap.semir.verify_pentagon

/// Integrated Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) proof-flag promotion pass over `SemIR` (`proven`).
pub struct SemVerifyPass {
    /// Apple Silicon M1/M2 DMP pointer-exclusion threshold (`1 << 52`): values strictly below cannot form valid pointers.
    pub fun dmpSafeLimit() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == ((1 as u64) << 52)
    } {
        (1 as u64) << 52
    }

    private fun bitWidthForType(_ typeID: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 0 || result == 8 || result == 16 || result == 32 || result == 64
    } {
        if typeID == SemType.typeU8() || typeID == SemType.typeI8() { return 8 }
        if typeID == SemType.typeU16() || typeID == SemType.typeI16() { return 16 }
        if typeID == SemType.typeU32() || typeID == SemType.typeI32() { return 32 }
        if typeID == SemType.typeU64() || typeID == SemType.typeI64() || typeID == SemType.typeUsize() { return 64 }
        0
    }

    private fun isSignedType(_ typeID: u32) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        typeID == SemType.typeI8() || typeID == SemType.typeI16()
            || typeID == SemType.typeI32() || typeID == SemType.typeI64()
    }

    private fun markArithFlags(mut words: Span<u64>, at i: usize, allowOpt: bool, optFlags: u16) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000
        ensures  result == 1
    } {
        let flags: u16 = SemOp.flagOverflowProven() | (allowOpt ? optFlags : 0)
        let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: flags)
        1
    }

    private fun checkUnsignedArith(
        mut words: Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, mut slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures  result <= 1
    } {
        if op == SemOp.opAddChecked() {
            SemTnum.tnumAdd(mut slots, dst: i, a: arg0, b: arg1)
            if !SemProofFacts.mustBeUnsignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) { return 0 }
            let opt: u16 = SemOp.flagNuw()
                | (SemProofFacts.mustBeSignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw() : 0)
            return SemVerifyPass.markArithFlags(mut words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        if op == SemOp.opSubChecked() {
            SemTnum.tnumSub(mut slots, dst: i, a: arg0, b: arg1)
            if !SemProofFacts.mustBeUnsignedSubNoUnderflow(slots, a: arg0, b: arg1, bw: bw) { return 0 }
            let opt: u16 = SemOp.flagNuw()
                | (SemProofFacts.mustBeSignedSubNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw() : 0)
            return SemVerifyPass.markArithFlags(mut words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        if op == SemOp.opMulChecked() && SemProofFacts.mustBeUnsignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            let opt: u16 = SemOp.flagNuw()
                | (SemProofFacts.mustBeSignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw() : 0)
            return SemVerifyPass.markArithFlags(mut words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        0
    }

    private fun checkSignedArith(
        mut words: Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, mut slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures  result <= 1
    } {
        if op == SemOp.opAddChecked() && SemProofFacts.mustBeSignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            SemTnum.tnumAdd(mut slots, dst: i, a: arg0, b: arg1)
            return SemVerifyPass.markArithFlags(
                mut words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw() | SemOp.flagNuw()
            )
        }
        if op == SemOp.opSubChecked() && SemProofFacts.mustBeSignedSubNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            let uOk: bool = SemProofFacts.mustBeUnsignedSubNoUnderflow(slots, a: arg0, b: arg1, bw: bw)
            if uOk { SemTnum.tnumSub(mut slots, dst: i, a: arg0, b: arg1) }
            return SemVerifyPass.markArithFlags(
                mut words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw() | (uOk ? SemOp.flagNuw() : 0)
            )
        }
        if op == SemOp.opMulChecked() && SemProofFacts.mustBeSignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            return SemVerifyPass.markArithFlags(
                mut words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw() | SemOp.flagNuw()
            )
        }
        0
    }

    private fun checkOrAndShift(
        mut words: Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, mut slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures  result <= 1
    } {
        if op == SemOp.opOr() {
            SemTnum.tnumOr(mut slots, dst: i, a: arg0, b: arg1)
            if allowOpt && SemProofFacts.mustBeDisjoint(slots, a: arg0, b: arg1) {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagDisjoint())
                return 1
            }
            return 0
        }
        if op == SemOp.opLshr() && bw > 0 && bw <= 64 {
            let sLo: u64 = slots[arg1 * 4]
            if sLo == slots[(arg1 * 4) + 1] && sLo < (bw as u64) {
                SemTnum.tnumLshr(mut slots, dst: i, a: arg0, shift: sLo)
                if allowOpt && SemProofFacts.mustBeShiftExact(slots, a: arg0, shiftBits: sLo, bw: bw) {
                    let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagExact())
                    return 1
                }
            }
        }
        0
    }

    private fun checkDivAndZext(
        mut words: Span<u64>, at i: usize, op: u8, srcBW: u8, allowOpt: bool, arg0: usize, arg1: usize, mut slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures  result <= 1
    } {
        if op == SemOp.opUdiv() && allowOpt && SemProofFacts.mustBeNonZero(slots, a: arg1) {
            let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagNonZero())
            return 1
        }
        if op == SemOp.opZext() {
            let b0: usize = arg0 * 4
            SemTnum.store(mut slots, at: i, lo: slots[b0], hi: slots[b0 + 1], value: slots[b0 + 2], mask: slots[b0 + 3])
            // RT-AX-1A CRITICAL-1: check non-negativity against arg0's exact SOURCE bit width!
            if allowOpt && SemProofFacts.mustBeNonNeg(slots, a: arg0, bw: srcBW) {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagNneg())
                return 1
            }
        }
        0
    }

    private fun checkBoundsAndDmp(
        mut words: Span<u64>, at i: usize, op: u8, instQual: u8, arg0: usize, arg1: usize,
        _ slots: Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64 && instQual <= 15
        ensures  result <= 2
    } {
        var promoted: u32 = 0
        if op == SemOp.opLoadSpan() {
            let safe: bool = SemTnum.mustBeUnsignedLt(slots, a: arg1, b: arg0)
                || SemPentagon.provesLt(ltRows, leRows, a: arg1, b: arg0)
            if safe {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagBoundsProven())
                promoted = promoted + 1
            }
        }
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            let valHi: u64 = slots[(arg1 * 4) + 1]
            let isSecret: bool = (instQual & SemType.qualSecret()) != 0
            if isSecret && valHi < SemVerifyPass.dmpSafeLimit() {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagDmpSafe())
                promoted = promoted + 1
            }
        }
        promoted
    }

    /// Exports LLVM-legal half-open `!range` entries (`[lo, hi, validBit]` stride-3) into `rangeOut`.
    /// Strictly suppresses `!range` for `secret` / `constant_time` values and invalid/full-domain intervals.
    pub fun extractRangeTable(
        _ words: Span<u64>, instCount: usize, _ slots: Span<u64>, isConstantTimeFn: bool, mut rangeOut: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count && (instCount * 3) <= rangeOut.count
        ensures  result <= 1024
    } {
        var validCount: u32 = 0
        for i in 0..instCount invariant validCount <= (i as u32) {
            let w0: u64 = words[i << 1]
            let qual: u8 = SemInstBuf.unpackQualifiers(w0)
            let bw: u8 = SemVerifyPass.bitWidthForType(SemInstBuf.unpackTypeID(w0))
            let lo: u64 = slots[i * 4]
            let hi: u64 = slots[(i * 4) + 1]
            let rBase: usize = i * 3
            let canEmit: bool = !isConstantTimeFn && SemType.canBranchOrIndex(qual)
                && bw > 0 && SemProofFacts.isValidLlvmRange(lo: lo, hi: hi, bitWidth: bw)
            if canEmit {
                rangeOut[rBase] = lo
                rangeOut[rBase + 1] = hi
                rangeOut[rBase + 2] = 1
                validCount = validCount + 1
            } else {
                rangeOut[rBase] = 0
                rangeOut[rBase + 1] = 0
                rangeOut[rBase + 2] = 0
            }
        }
        validCount
    }

    private fun stepInst(
        mut words: Span<u64>, at i: usize, instCount: usize, isConstantTimeFn: bool,
        mut slots: Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024 && i < instCount
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        let w0: u64 = words[i << 1]
        let w1: u64 = words[(i << 1) + 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let qual: u8 = SemInstBuf.unpackQualifiers(w0)
        let typeID: u32 = SemInstBuf.unpackTypeID(w0)
        let bw: u8 = SemVerifyPass.bitWidthForType(typeID)
        let a0: usize = SemInstBuf.unpackArg0(w1) as usize
        let a1: usize = SemInstBuf.unpackArg1(w1) as usize
        if op == SemOp.opConst() {
            SemTnum.storeConst(mut slots, at: i, a0 as u64)
            return 0
        }
        if op == SemOp.opParam() || a0 >= instCount || (a1 >= instCount && op != SemOp.opZext()) {
            SemTnum.storeUnknown(mut slots, at: i)
            return 0
        }
        if op == SemOp.opAddWrap() {
            SemTnum.tnumAdd(mut slots, dst: i, a: a0, b: a1)
            return 0
        }
        let safeA1: usize = a1 < instCount ? a1 : a0
        let a0Word: u64 = words[a0 << 1]
        let opOptOk: bool = !isConstantTimeFn && SemType.canBranchOrIndex(qual)
            && SemType.canBranchOrIndex(SemInstBuf.unpackQualifiers(a0Word))
            && SemType.canBranchOrIndex(SemInstBuf.unpackQualifiers(words[safeA1 << 1]))
        let srcBW: u8 = SemVerifyPass.bitWidthForType(SemInstBuf.unpackTypeID(a0Word))
        SemTnum.storeUnknown(mut slots, at: i)
        let p0: u32 = SemVerifyPass.isSignedType(typeID)
            ? SemVerifyPass.checkSignedArith(mut words, at: i, op: op, bw: bw, allowOpt: opOptOk, arg0: a0, arg1: safeA1, mut slots)
            : SemVerifyPass.checkUnsignedArith(mut words, at: i, op: op, bw: bw, allowOpt: opOptOk, arg0: a0, arg1: safeA1, mut slots)
        let p1: u32 = SemVerifyPass.checkOrAndShift(mut words, at: i, op: op, bw: bw, allowOpt: opOptOk, arg0: a0, arg1: safeA1, mut slots)
        let p2: u32 = SemVerifyPass.checkDivAndZext(mut words, at: i, op: op, srcBW: srcBW, allowOpt: opOptOk, arg0: a0, arg1: safeA1, mut slots)
        let p3: u32 = SemVerifyPass.checkBoundsAndDmp(
            mut words, at: i, op: op, instQual: qual, arg0: a0, arg1: safeA1, slots, ltRows, leRows
        )
        p0 +% p1 +% p2 +% p3
    }

    /// Runs Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) + AX-1 proof-flag promotion across `words[0..instCount)`.
    pub fun runPassWithCt(
        mut words: Span<u64>, instCount: usize, isConstantTimeFn: bool,
        mut slots: Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        var promoted: u32 = 0
        for i in 0..instCount {
            promoted = promoted +% SemVerifyPass.stepInst(
                mut words, at: i, instCount: instCount, isConstantTimeFn: isConstantTimeFn, mut slots, ltRows, leRows
            )
        }
        promoted
    }

    /// Runs the Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification pass for a non-`constant_time` function.
    pub fun runPass(
        mut words: Span<u64>, instCount: usize, mut slots: Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        SemVerifyPass.runPassWithCt(
            mut words, instCount: instCount, isConstantTimeFn: false, mut slots, ltRows, leRows
        )
    }
}
