/// Formally verified Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification & AX-1 proof-flag pass (`proven`, RT-AX-1A).
///
/// Walks `SemInstBuf` in SSA order, propagates width- & signedness-exact `Interval ∩ tnum` + `Pentagon` facts,
/// tracks transitive `secret` operand taint via a 4096-bit stack bitset, and promotes verified instructions in-place:
/// - Core safety flags (`bits 0..3`): `flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`
/// - AX-1 zero-bloat LLVM optimization flags (`bits 4..9`, STRICTLY gated on `!isSecret && !isConstantTimeFn`
///   with transitive secret-operand suppression and exact instruction width + signedness):
///   `flagNuw`, `flagNsw`, `flagNonZero`, `flagExact`, `flagNneg`, `flagDisjoint`.
proven mod compiler.semir.verify_pass

use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_facts
use compiler.semir.verify_pentagon
use compiler.semir.verify_tnum

/// Integrated Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) proof-flag promotion pass over `SemIR` (`proven`).
pub struct SemVerifyPass {
    /// Apple Silicon M1/M2 DMP pointer-exclusion threshold (`1 << 52`): values strictly below cannot form valid pointers.
    pub static fun dmpSafeLimit() -> u64 spec {
        effects no_alloc, no_recursion
        ensures result == ((1 as u64) << 52)
    } {
        (1 as u64) << 52
    }

    private static fun markArithFlags(words: inout Span<u64>, at i: usize, allowOpt: bool, optFlags: u16) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000
        ensures result == 1
    } {
        let flags: u16 = SemOp.flagOverflowProven | SemOp.flagProofProvenance | (allowOpt ? optFlags : 0)
        let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: flags)
        1
    }

    private static fun checkUnsignedArith(
        words: inout Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, slots: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures result <= 1
    } {
        if op == SemOp.opAddChecked {
            SemTnum.tnumAdd(&slots, dst: i, a: arg0, b: arg1)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            if !SemProofFacts.mustBeUnsignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
                return 0
            }
            let opt: u16 = SemOp.flagNuw
            | (SemProofFacts.mustBeSignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw : 0)
            return SemVerifyPass.markArithFlags(&words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        if op == SemOp.opSubChecked {
            SemTnum.tnumSub(&slots, dst: i, a: arg0, b: arg1)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            if !SemProofFacts.mustBeUnsignedSubNoUnderflow(slots, a: arg0, b: arg1, bw: bw) {
                return 0
            }
            let opt: u16 = SemOp.flagNuw
            | (SemProofFacts.mustBeSignedSubNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw : 0)
            return SemVerifyPass.markArithFlags(&words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        if op == SemOp.opMulChecked && SemProofFacts.mustBeUnsignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            let opt: u16 = SemOp.flagNuw
            | (SemProofFacts.mustBeSignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) ? SemOp.flagNsw : 0)
            return SemVerifyPass.markArithFlags(&words, at: i, allowOpt: allowOpt, optFlags: opt)
        }
        0
    }

    private static fun checkSignedArith(
        words: inout Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, slots: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures result <= 1
    } {
        if op == SemOp.opAddChecked && SemProofFacts.mustBeSignedAddNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            SemTnum.tnumAdd(&slots, dst: i, a: arg0, b: arg1)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            return SemVerifyPass.markArithFlags(
                &words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw | SemOp.flagNuw
            )
        }
        if op == SemOp.opSubChecked && SemProofFacts.mustBeSignedSubNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            let uOk: bool = SemProofFacts.mustBeUnsignedSubNoUnderflow(slots, a: arg0, b: arg1, bw: bw)
            if uOk {
                SemTnum.tnumSub(&slots, dst: i, a: arg0, b: arg1)
                SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            }
            return SemVerifyPass.markArithFlags(
                &words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw | (uOk ? SemOp.flagNuw : 0)
            )
        }
        if op == SemOp.opMulChecked && SemProofFacts.mustBeSignedMulNoOverflow(slots, a: arg0, b: arg1, bw: bw) {
            return SemVerifyPass.markArithFlags(
                &words, at: i, allowOpt: allowOpt, optFlags: SemOp.flagNsw | SemOp.flagNuw
            )
        }
        0
    }

    private static fun checkOrAndShift(
        words: inout Span<u64>, at i: usize, op: u8, bw: u8, allowOpt: bool, arg0: usize, arg1: usize, slots: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures result <= 1
    } {
        if op == SemOp.opOr {
            SemTnum.tnumOr(&slots, dst: i, a: arg0, b: arg1)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            if allowOpt && SemProofFacts.mustBeDisjoint(slots, a: arg0, b: arg1) {
                let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagDisjoint | SemOp.flagProofProvenance)
                return 1
            }
            return 0
        }
        if op == SemOp.opLshr && bw > 0 && bw <= 64 {
            let sLo: u64 = slots[arg1 * 4]
            if sLo == slots[(arg1 * 4) + 1] && sLo < (bw as u64) {
                SemTnum.tnumLshr(&slots, dst: i, a: arg0, shift: sLo)
                SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
                if allowOpt && SemProofFacts.mustBeShiftExact(slots, a: arg0, shiftBits: sLo, bw: bw) {
                    let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagExact | SemOp.flagProofProvenance)
                    return 1
                }
            }
        }
        0
    }

    private static fun checkDivAndZext(
        words: inout Span<u64>, at i: usize, op: u8, srcBW: u8, allowOpt: bool, arg0: usize, arg1: usize, slots: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures result <= 1
    } {
        if op == SemOp.opUdiv && allowOpt && SemProofFacts.mustBeNonZero(slots, a: arg1) {
            let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagNonZero | SemOp.flagProofProvenance)
            return 1
        }
        if op == SemOp.opZext {
            let b0: usize = arg0 * 4
            SemTnum.store(&slots, at: i, lo: slots[b0], hi: slots[b0 + 1], value: slots[b0 + 2], mask: slots[b0 + 3])
            if allowOpt && SemProofFacts.mustBeNonNeg(slots, a: arg0, bw: srcBW) {
                let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagNneg | SemOp.flagProofProvenance)
                return 1
            }
        }
        0
    }

    private static fun updateSecretTaint(secBits: inout Span<u64>, at i: usize, op: u8, qual: u8, a0: usize, a1: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i < 65_536 && (i >> 6) < secBits.count && qual <= 15
    } {
        let s0: bool = SemProofFacts.arg0IsSsa(op) && a0 < i && SemProofFacts.bitTest(secBits, at: a0)
        let s1: bool = SemProofFacts.arg1IsSsa(op) && a1 < i && SemProofFacts.bitTest(secBits, at: a1)
        let tainted: bool = !SemType.canBranchOrIndex(qual) || s0 || s1
        if tainted {
            SemProofFacts.bitSet(&secBits, at: i)
        }
        tainted
    }

    /// Exports LLVM-legal half-open `!range` entries (`[lo, hi, validBit]` stride-3) into `rangeOut`.
    /// Strictly suppresses `!range` for `secret` / transitively secret-tainted / `constant_time` values.
    pub static fun extractRangeTable(
        _ words: Span<u64>, instCount: usize, _ slots: Span<u64>, isConstantTimeFn: bool, rangeOut: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 4096
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count && (instCount * 3) <= rangeOut.count
        ensures result <= 4096
    } {
        var secBits = Span<u64>(stack: 64)
        for k in 0..64 {
            secBits[k] = 0
        }
        var validCount: u32 = 0
        for i in 0..instCount invariant validCount <= (i as u32) {
            let w0: u64 = words[i << 1]
            let w1: u64 = words[(i << 1) + 1]
            let op: u8 = SemInstBuf.unpackOp(w0)
            let qual: u8 = SemInstBuf.unpackQualifiers(w0)
            let bw: u8 = SemProofFacts.bitWidthForType(SemInstBuf.unpackTypeID(w0))
            let tainted: bool = SemVerifyPass.updateSecretTaint(
                &secBits, at: i, op: op, qual: qual,
                a0: SemInstBuf.unpackArg0(w1) as usize, a1: SemInstBuf.unpackArg1(w1) as usize
            )
            let rBase: usize = i * 3
            let canEmit: bool = !isConstantTimeFn && !tainted && bw > 0
                && SemProofFacts.isValidLlvmRange(lo: slots[i * 4], hi: slots[(i * 4) + 1], bitWidth: bw)
            if canEmit {
                rangeOut[rBase] = slots[i * 4]
                rangeOut[rBase + 1] = slots[(i * 4) + 1]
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

    private static fun checkDmpStore(
        words: inout Span<u64>, at i: usize, isSecretStore: bool, valIdx: usize, _ slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && valIdx < 250_000 && (valIdx * 4) + 4 <= slots.count
        ensures result <= 1
    } {
        if isSecretStore && slots[(valIdx * 4) + 1] < SemVerifyPass.dmpSafeLimit() {
            let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagDmpSafe)
            return 1
        }
        0
    }

    private static fun checkBoundsAndDmp(
        words: inout Span<u64>, at i: usize, op: u8, tainted: bool, arg0: usize, arg1: usize,
        _ slots: Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
        ensures result <= 1
    } {
        if op == SemOp.opLoadSpan {
            if SemTnum.mustBeUnsignedLt(slots, a: arg1, b: arg0) || SemPentagon.provesLt(ltRows, leRows, a: arg1, b: arg0) {
                let _ok: bool = SemInstBuf.markFlags(&words, id: i as u32, addFlags: SemOp.flagBoundsProven | SemOp.flagProofProvenance)
                return 1
            }
            return 0
        }
        if op == SemOp.opStoreSpan {
            return SemVerifyPass.checkDmpStore(&words, at: i, isSecretStore: tainted, valIdx: arg1, slots)
        }
        0
    }

    private static fun isNonArithBypassOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opParam || op == SemOp.opBlockParam || op == SemOp.opSlotAlloc
    }

    private static fun stepInst(
        words: inout Span<u64>, at i: usize, instCount: usize, isConstantTimeFn: bool,
        secBits: inout Span<u64>, slots: inout Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_535 && i < instCount && (i >> 6) < secBits.count
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        let w0: u64 = words[i << 1]
        let w1: u64 = words[(i << 1) + 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let typeID: u32 = SemInstBuf.unpackTypeID(w0)
        let bw: u8 = SemProofFacts.bitWidthForType(typeID)
        let a0 = SemInstBuf.unpackArg0(w1) as usize
        let a1 = SemInstBuf.unpackArg1(w1) as usize
        let tainted: bool = SemVerifyPass.updateSecretTaint(
            &secBits, at: i, op: op, qual: SemInstBuf.unpackQualifiers(w0), a0: a0, a1: a1
        )
        if op == SemOp.opConst {
            SemTnum.storeConst(&slots, at: i, a0 as u64)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            return 0
        }
        SemTnum.storeUnknown(&slots, at: i)
        SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
        if op == SemOp.opStoreField {
            return a1 < instCount ? SemVerifyPass.checkDmpStore(&words, at: i, isSecretStore: tainted, valIdx: a1, slots) : 0
        }
        if SemVerifyPass.isNonArithBypassOp(op) || a0 >= instCount || (a1 >= instCount && op != SemOp.opZext) {
            return 0
        }
        if op == SemOp.opAddWrap {
            SemTnum.tnumAdd(&slots, dst: i, a: a0, b: a1)
            SemProofFacts.maskSlotToWidth(&slots, at: i, bw: bw)
            return 0
        }
        let safeA1: usize = a1 < instCount ? a1 : a0
        let allowOpt: bool = !isConstantTimeFn && !tainted
        let srcBW: u8 = SemProofFacts.bitWidthForType(SemInstBuf.unpackTypeID(words[a0 << 1]))
        let p0: u32 = SemProofFacts.isSignedType(typeID)
        ? SemVerifyPass.checkSignedArith(&words, at: i, op: op, bw: bw, allowOpt: allowOpt, arg0: a0, arg1: safeA1, &slots)
        : SemVerifyPass.checkUnsignedArith(&words, at: i, op: op, bw: bw, allowOpt: allowOpt, arg0: a0, arg1: safeA1, &slots)
        let p1: u32 = SemVerifyPass.checkOrAndShift(&words, at: i, op: op, bw: bw, allowOpt: allowOpt, arg0: a0, arg1: safeA1, &slots)
        let p2: u32 = SemVerifyPass.checkDivAndZext(&words, at: i, op: op, srcBW: srcBW, allowOpt: allowOpt, arg0: a0, arg1: safeA1, &slots)
        let p3: u32 = SemVerifyPass.checkBoundsAndDmp(
            &words, at: i, op: op, tainted: tainted, arg0: a0, arg1: safeA1, slots, ltRows, leRows
        )
        p0 +% p1 +% p2 +% p3
    }

    /// Runs Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) + AX-1 proof-flag promotion across `words[0..instCount)`
    /// using caller-provided `secBits` (`(instCount + 63) >> 6 <= secBits.count`), supporting up to `65_535` insts.
    pub static fun runPassWithSecBits(
        words: inout Span<u64>, instCount: usize, isConstantTimeFn: bool,
        secBits: inout Span<u64>, slots: inout Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_535
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ((instCount + 63) >> 6) <= secBits.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        let bitWords: usize = (instCount + 63) >> 6
        for k in 0..bitWords {
            secBits[k] = 0
        }
        var promoted: u32 = 0
        for i in 0..instCount {
            promoted = promoted +% SemVerifyPass.stepInst(
                &words, at: i, instCount: instCount, isConstantTimeFn: isConstantTimeFn,
                &secBits, &slots, ltRows, leRows
            )
        }
        promoted
    }

    /// Runs Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) + AX-1 proof-flag promotion across `words[0..instCount)`.
    pub static fun runPassWithCt(
        words: inout Span<u64>, instCount: usize, isConstantTimeFn: bool,
        slots: inout Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 4096
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        var secBits = Span<u64>(stack: 64)
        SemVerifyPass.runPassWithSecBits(
            &words, instCount: instCount, isConstantTimeFn: isConstantTimeFn,
            &secBits, &slots, ltRows, leRows
        )
    }

    /// Runs the Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification pass for a non-`constant_time` function.
    pub static fun runPass(
        words: inout Span<u64>, instCount: usize, slots: inout Span<u64>, _ ltRows: Span<u64>, _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 4096
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        SemVerifyPass.runPassWithCt(
            &words, instCount: instCount, isConstantTimeFn: false, &slots, ltRows, leRows
        )
    }
}

test "SemVerifyPass promotes proven non-overflowing public const add and blocks promotion in CT mode" {
    var words = Span<u64>(stack: 8)
    words[0] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[1] = 10
    words[2] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[3] = 20
    words[4] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[5] = SemInstBuf.packWord1(arg0: 0, arg1: 1)
    var slots = Span<u64>(stack: 16)
    var lt = Span<u64>(stack: 64)
    var le = Span<u64>(stack: 64)
    expect(SemVerifyPass.runPass(&words, instCount: 3, &slots, lt, le) >= 1)
    expect((SemInstBuf.unpackFlags(words[4]) & SemOp.flagNuw) != 0)
    words[0] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64)
    words[4] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    let _ct: u32 = SemVerifyPass.runPassWithCt(&words, instCount: 3, isConstantTimeFn: true, &slots, lt, le)
    expect((SemInstBuf.unpackFlags(words[4]) & SemOp.flagNuw) == 0)
}
