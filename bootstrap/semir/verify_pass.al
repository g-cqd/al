/// Formally verified Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification pass over `SemInstBuf` (`proven`).
///
/// Walks `SemInstBuf` in SSA order, propagates `Interval ∩ tnum` + `Pentagon` relational facts,
/// and promotes verified instructions in-place via `SemInstBuf.markFlags`:
/// - `SemOp.flagOverflowProven()` on `opAddChecked` / `opSubChecked` / `opMulChecked`
/// - `SemOp.flagBoundsProven()` on `opLoadSpan` / `opStoreSpan` (discharged by `AbstractBV` or `Pentagon`!)
/// - `SemOp.flagDmpSafe()` on secret `opStoreSpan` / `opStoreField` when upper bits are provably `< (1 << 52)`
///   (Apple Silicon M1/M2 Data-Memory-Dependent Prefetcher pointer-chasing immunity!)
proven mod bootstrap.semir.verify_pass

use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.verify_tnum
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

    private fun checkArithOverflow(
        mut words: Span<u64>,
        at i: usize,
        op: u8,
        arg0: usize,
        arg1: usize,
        mut slots: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && i < 250_000 && arg0 < 250_000 && arg1 < 250_000
        requires (i * 4) + 4 <= slots.count && (arg0 * 4) + 4 <= slots.count && (arg1 * 4) + 4 <= slots.count
        ensures  result <= 1
    } {
        if op == SemOp.opAddChecked() {
            SemTnum.tnumAdd(mut slots, dst: i, a: arg0, b: arg1)
            if SemTnum.mustBeAddNoOverflow(slots, a: arg0, b: arg1) {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagOverflowProven())
                return 1
            }
            return 0
        }
        if op == SemOp.opSubChecked() {
            SemTnum.tnumSub(mut slots, dst: i, a: arg0, b: arg1)
            if SemTnum.mustBeSubNoUnderflow(slots, a: arg0, b: arg1) {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagOverflowProven())
                return 1
            }
            return 0
        }
        if op == SemOp.opMulChecked() {
            SemTnum.storeUnknown(mut slots, at: i)
            if SemTnum.mustBeMulNoOverflow(slots, a: arg0, b: arg1) {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagOverflowProven())
                return 1
            }
            return 0
        }
        0
    }

    private fun checkBoundsAndDmp(
        mut words: Span<u64>,
        at i: usize,
        op: u8,
        instQual: u8,
        arg0: usize,
        arg1: usize,
        _ slots: Span<u64>,
        _ ltRows: Span<u64>,
        _ leRows: Span<u64>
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
            // arg0 = spanCount SSA ID, arg1 = index SSA ID -> prove index < spanCount!
            let safe: bool = SemTnum.mustBeUnsignedLt(slots, a: arg1, b: arg0)
                || SemPentagon.provesLt(ltRows, leRows, a: arg1, b: arg0)
            if safe {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagBoundsProven())
                promoted = promoted + 1
            }
        }
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            // Secret store DMP-safety: value upper bound < (1 << 52) cannot masquerade as an ARM64 pointer!
            let valHi: u64 = slots[(arg1 * 4) + 1]
            let isSecret: bool = (instQual & SemType.qualSecret()) != 0
            if isSecret && valHi < SemVerifyPass.dmpSafeLimit() {
                let _ok: bool = SemInstBuf.markFlags(mut words, id: i as u32, addFlags: SemOp.flagDmpSafe())
                promoted = promoted + 1
            }
        }
        promoted
    }

    /// Runs the Tier-0 (`AbstractBV`) + Tier-1 (`Pentagon`) verification pass across `words[0..instCount)`,
    /// marking `flagOverflowProven`, `flagBoundsProven`, and `flagDmpSafe` directly on `words`.
    /// Returns total number of proof flags promoted.
    pub fun runPass(
        mut words: Span<u64>,
        instCount: usize,
        mut slots: Span<u64>,
        _ ltRows: Span<u64>,
        _ leRows: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires instCount <= (words.count >> 1) && (instCount * 4) <= slots.count
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        var promoted: u32 = 0
        for i in 0..instCount {
            let base: usize = i << 1
            let w0: u64 = words[base]
            let w1: u64 = words[base + 1]
            let op: u8 = SemInstBuf.unpackOp(w0)
            let qual: u8 = SemInstBuf.unpackQualifiers(w0)
            let a0: usize = SemInstBuf.unpackArg0(w1) as usize
            let a1: usize = SemInstBuf.unpackArg1(w1) as usize

            if op == SemOp.opConst() {
                SemTnum.storeConst(mut slots, at: i, a0 as u64)
            } else if op == SemOp.opParam() {
                SemTnum.storeUnknown(mut slots, at: i)
            } else if op == SemOp.opAddWrap() && a0 < instCount && a1 < instCount {
                SemTnum.tnumAdd(mut slots, dst: i, a: a0, b: a1)
            } else if a0 < instCount && a1 < instCount {
                // Default unknown before checkArithOverflow/checkBoundsAndDmp refines result interval!
                SemTnum.storeUnknown(mut slots, at: i)
                promoted = promoted +% SemVerifyPass.checkArithOverflow(
                    mut words, at: i, op: op, arg0: a0, arg1: a1, mut slots
                )
                promoted = promoted +% SemVerifyPass.checkBoundsAndDmp(
                    mut words, at: i, op: op, instQual: qual, arg0: a0, arg1: a1, slots, ltRows, leRows
                )
            } else {
                SemTnum.storeUnknown(mut slots, at: i)
            }
        }
        promoted
    }
}
