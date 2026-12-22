/// Formally verified single-pass IFC & Blade constant-time safety checker over `SemInstBuf` (`proven`).
///
/// Diagnostic codes returned in `diagOut[0]` (with offending `ValueID` in `diagOut[1]`):
/// - `0`: clean (all IFC & Blade CT constraints satisfied)
/// - `1`: illegal secret branch (`opCondBr` with `qualSecret` condition)
/// - `2`: illegal secret memory index (`opLoadSpan` / `opStoreSpan` with `qualSecret` index)
/// - `3`: illegal flow into `opStoreSpan` / `opStoreField` (secret->public or untrusted->trusted sink)
/// - `4`: illegal flow across `opCall` argument/receiver qualifiers
/// - `5`: illegal flow at `opRet` (return value qualifiers exceed declared `retQual`)
proven mod compiler.semir.check_ifc

use compiler.semir.inst
use compiler.semir.types

/// Linear-time IFC & Blade constant-time verifier over packed 16-byte `SemInst` arrays (`proven`).
pub struct SemIfcCheck {
    pub static fun diagOk() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun diagSecretBranch() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun diagSecretIndex() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun diagStoreFlow() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun diagCallFlow() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun diagRetFlow() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }

    /// Safely looks up the 4-bit safety qualifier of SSA `ValueID` `id` (`0` if out of range).
    pub static fun valueQual(_ words: Span<u64>, instCount: usize, id: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        ensures result <= 15
    } {
        let idx = id as usize
        let cap: usize = words.count >> 1
        if idx >= instCount || idx >= cap {
            return 0
        }
        SemInstBuf.unpackQualifiers(words[idx << 1])
    }

    private static fun checkBranchOrIndex(
        _ words: Span<u64>,
        instCount: usize,
        op: u8,
        arg0: u32,
        arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        ensures result <= 2
    } {
        if op == SemOp.opCondBr() {
            let condQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.canBranchOrIndex(condQ) ? 0 : SemIfcCheck.diagSecretBranch()
        }
        if op == SemOp.opLoadSpan() {
            let idxQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex()
        }
        if op == SemOp.opStoreSpan() {
            let idxQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex()
        }
        0
    }

    private static fun checkValueSinkFlow(
        _ words: Span<u64>,
        instCount: usize,
        op: u8,
        instQual: u8,
        retQual: u8,
        arg0: u32,
        arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires instQual <= 15 && retQual <= 15
        ensures result <= 5
    } {
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            let valQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: instQual) ? SemIfcCheck.diagStoreFlow() : 0
        }
        if op == SemOp.opCall() {
            let argQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.isIllegalFlow(srcQual: argQ, dstQual: instQual) ? SemIfcCheck.diagCallFlow() : 0
        }
        if op == SemOp.opRet() {
            let valQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: retQual) ? SemIfcCheck.diagRetFlow() : 0
        }
        0
    }

    /// Checks IFC & Blade CT rules on a single instruction `i` given `retQual`.
    /// Returns diagnostic code `0..5`.
    pub static fun checkInst(
        _ words: Span<u64>,
        instCount: usize,
        at i: usize,
        retQual: u8
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires i < instCount && i < (words.count >> 1) && retQual <= 15
        ensures result <= 5
    } {
        let base: usize = i << 1
        let w0: u64 = words[base]
        let w1: u64 = words[base + 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let instQual: u8 = SemInstBuf.unpackQualifiers(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)

        let ctErr: u32 = SemIfcCheck.checkBranchOrIndex(words, instCount: instCount, op: op, arg0: arg0, arg1: arg1)
        if ctErr != 0 {
            return ctErr
        }
        SemIfcCheck.checkValueSinkFlow(
            words, instCount: instCount, op: op, instQual: instQual, retQual: retQual, arg0: arg0, arg1: arg1
        )
    }

    /// Runs a single linear pass over `words[0..instCount)` enforcing all IFC & Blade CT rules.
    /// Writes `(diagCode, offendingInstID)` into `diagOut[0..2]` and returns `diagCode` (`0` = clean).
    pub static fun checkFunction(
        _ words: Span<u64>,
        instCount: usize,
        retQual: u8,
        diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires retQual <= 15 && diagOut.count >= 2
        ensures result <= 5
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let cap: usize = words.count >> 1
        let lim: usize = instCount <= cap ? instCount : cap
        for i in 0..lim {
            let err: u32 = SemIfcCheck.checkInst(words, instCount: lim, at: i, retQual: retQual)
            if err != 0 {
                diagOut[0] = err
                diagOut[1] = i as u32
                return err
            }
        }
        0
    }
}

test "SemIfcCheck allows public control/index flow and rejects secret branches & secret span indices" {
    var words = Span<u64>(stack: 8)
    var diag = Span<u32>(stack: 2)
    // Inst 0: secret value; Inst 1: condBr on inst 0 -> must reject with diagSecretBranch (1)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64())
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opCondBr(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid())
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagSecretBranch())
    expect(diag[1] == 1)

    // Inst 1: loadSpan with secret index (arg1 = 0) -> must reject with diagSecretIndex (2)
    words[2] = SemInstBuf.packWord0(op: SemOp.opLoadSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU8())
    words[3] = SemInstBuf.packWord1(arg0: 1, arg1: 0)
    expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagSecretIndex())

    // Inst 0 made public -> clean (0)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagOk())
}
