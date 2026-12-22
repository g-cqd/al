/// Formally verified linear-ownership, `local` escape, and concurrent-capture checker over `SemIR` (`proven`).
///
/// Linear state table `linearState[id]` per SSA `ValueID`:
/// - `0`: non-linear / inactive
/// - `1`: live unconsumed linear value (must be consumed exactly once before function exit)
/// - `2`: consumed via `opMove` or `opRelease` (any further use/move/release is an error)
/// - `3`: scheduled for guaranteed release via `opDeferEdge` or `opAsyncJoin`
///
/// Diagnostic codes written to `diagOut[0]` (with offending `ValueID` in `diagOut[1]`):
/// - `0`: clean
/// - `1`: use-after-move / use-after-release of a consumed linear value
/// - `2`: double-move / double-release of a consumed linear value
/// - `3`: linear resource leak at function exit (`opRet` / `opThrow`)
/// - `4`: `local` value escapes via `opRet` or `opStoreField` into a non-local destination
/// - `5`: `opAsyncSpawn` captures a `local` or `linear` (non-Sendable / mutable) value
proven mod compiler.semir.check_ownership

use compiler.semir.inst
use compiler.semir.types

/// Single-pass linear-resource, non-escaping `local`, and structured-concurrency capture verifier (`proven`).
pub struct SemOwnCheck {
    pub static fun diagOk() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun diagUseAfterMove() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun diagDoubleConsume() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun diagLinearLeak() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun diagLocalEscape() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun diagConcurrentCapture() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }

    private static fun readQual(_ words: Span<u64>, lim: usize, id: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && lim <= (words.count >> 1)
        ensures result <= 15
    } {
        let idx = id as usize
        if idx >= lim {
            return 0
        }
        SemInstBuf.unpackQualifiers(words[idx << 1])
    }

    private static fun isConsumed(_ linearState: Span<u8>, lim: usize, id: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim <= linearState.count
    } {
        let idx = id as usize
        idx < lim && linearState[idx] == 2
    }

    private static fun hasUnconsumedLinear(_ linearState: Span<u8>, lim: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim <= linearState.count && lim <= 1_000_000
    } {
        for k in 0..lim {
            if linearState[k] == 1 {
                return true
            }
        }
        false
    }

    private static fun skipsOperandUseCheck(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opConst() || op == SemOp.opParam() || op == SemOp.opBranch()
            || op == SemOp.opMove() || op == SemOp.opRelease() || op == SemOp.opDeferEdge() || op == SemOp.opAsyncJoin()
    }

    private static fun hasSecondOperand(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op != SemOp.opCondBr() && op != SemOp.opRet() && op != SemOp.opThrow()
    }

    private static fun checkConsumedOperands(
        _ linearState: Span<u8>,
        lim: usize,
        op: u8,
        arg0: u32,
        arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lim <= linearState.count
        ensures result <= 1
    } {
        if SemOwnCheck.skipsOperandUseCheck(op) {
            return 0
        }
        if SemOwnCheck.isConsumed(linearState, lim: lim, id: arg0) {
            return SemOwnCheck.diagUseAfterMove()
        }
        if SemOwnCheck.hasSecondOperand(op) && SemOwnCheck.isConsumed(linearState, lim: lim, id: arg1) {
            return SemOwnCheck.diagUseAfterMove()
        }
        0
    }

    private static fun checkLocalAndAsyncRules(
        _ words: Span<u64>,
        lim: usize,
        op: u8,
        instQual: u8,
        arg0: u32,
        arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && lim <= (words.count >> 1) && instQual <= 15
        ensures result == 0 || result == 4 || result == 5
    } {
        if op == SemOp.opRet() {
            let retQ: u8 = SemOwnCheck.readQual(words, lim: lim, id: arg0)
            if (retQ & SemType.qualLocal()) != 0 {
                return SemOwnCheck.diagLocalEscape()
            }
        }
        if op == SemOp.opStoreField() {
            let valQ: u8 = SemOwnCheck.readQual(words, lim: lim, id: arg1)
            if (valQ & SemType.qualLocal()) != 0 && (instQual & SemType.qualLocal()) == 0 {
                return SemOwnCheck.diagLocalEscape()
            }
        }
        if op == SemOp.opAsyncSpawn() {
            let capQ: u8 = SemOwnCheck.readQual(words, lim: lim, id: arg1)
            let forbidden: u8 = SemType.qualLocal() | SemType.qualLinear()
            if (capQ & forbidden) != 0 {
                return SemOwnCheck.diagConcurrentCapture()
            }
        }
        0
    }

    private static fun applyConsumeOrCleanup(
        linearState: inout Span<u8>,
        lim: usize,
        op: u8,
        arg0: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lim <= linearState.count
        ensures result == 0 || result == 2
    } {
        let target = arg0 as usize
        if target >= lim {
            return 0
        }
        if op == SemOp.opMove() || op == SemOp.opRelease() {
            if linearState[target] == 2 {
                return SemOwnCheck.diagDoubleConsume()
            }
            if linearState[target] == 1 || linearState[target] == 3 {
                linearState[target] = 2
            }
            return 0
        }
        if op == SemOp.opDeferEdge() || op == SemOp.opAsyncJoin() {
            if linearState[target] == 1 {
                linearState[target] = 3
            }
        }
        0
    }

    private static fun checkExitLeaks(linearState: inout Span<u8>, lim: usize, op: u8, arg0: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lim <= linearState.count && lim <= 1_000_000
        ensures result == 0 || result == 3
    } {
        if !SemOp.isFunctionExit(op) {
            return 0
        }
        if op == SemOp.opRet() && (arg0 as usize) < lim && linearState[arg0 as usize] == 1 {
            linearState[arg0 as usize] = 2
        }
        SemOwnCheck.hasUnconsumedLinear(linearState, lim: lim) ? SemOwnCheck.diagLinearLeak() : 0
    }

    private static fun checkInstStep(
        _ words: Span<u64>,
        lim: usize,
        at i: usize,
        linearState: inout Span<u8>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && lim <= (words.count >> 1) && lim <= linearState.count
        requires i < lim && lim <= 1_000_000
        ensures result <= 5
    } {
        let base: usize = i << 1
        let w0: u64 = words[base]
        let w1: u64 = words[base + 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let instQual: u8 = SemInstBuf.unpackQualifiers(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)

        if (instQual & SemType.qualLinear()) != 0 && op != SemOp.opMove() && op != SemOp.opRelease() {
            linearState[i] = 1
        }
        let uam: u32 = SemOwnCheck.checkConsumedOperands(linearState, lim: lim, op: op, arg0: arg0, arg1: arg1)
        if uam != 0 {
            return uam
        }

        let esc: u32 = SemOwnCheck.checkLocalAndAsyncRules(
            words, lim: lim, op: op, instQual: instQual, arg0: arg0, arg1: arg1
        )
        if esc != 0 {
            return esc
        }

        let cons: u32 = SemOwnCheck.applyConsumeOrCleanup(&linearState, lim: lim, op: op, arg0: arg0)
        if cons != 0 {
            return cons
        }

        SemOwnCheck.checkExitLeaks(&linearState, lim: lim, op: op, arg0: arg0)
    }

    /// Verifies linear ownership, `local` non-escape, and `async` capture safety across `words[0..instCount)`.
    /// Caller supplies scratch `linearState` (`linearState.count >= instCount`) and `diagOut` (`>= 2`).
    pub static fun checkFunction(
        _ words: Span<u64>,
        instCount: usize,
        linearState: inout Span<u8>,
        diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires diagOut.count >= 2 && linearState.count <= 1_000_000
        ensures result <= 5
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let cap: usize = words.count >> 1
        let lim0: usize = instCount <= cap ? instCount : cap
        let lim: usize = lim0 <= linearState.count ? lim0 : linearState.count
        for k in 0..lim {
            linearState[k] = 0
        }

        for i in 0..lim {
            let err: u32 = SemOwnCheck.checkInstStep(words, lim: lim, at: i, &linearState)
            if err != 0 {
                diagOut[0] = err
                diagOut[1] = i as u32
                return err
            }
        }
        0
    }
}

test "SemOwnCheck allows released linear values and rejects linear leak on return" {
    var words = Span<u64>(stack: 8)
    var st = Span<u8>(stack: 4)
    var diag = Span<u32>(stack: 2)
    // Inst 0: linear value; Inst 1: release(0); Inst 2: ret -> clean (0)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: SemType.qualLinear(), flags: 0, typeID: SemType.typeU64())
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opRelease(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid())
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    words[4] = SemInstBuf.packWord0(op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeVoid())
    words[5] = SemInstBuf.packWord1(arg0: 0xFFFF_FFFF, arg1: 0)
    expect(SemOwnCheck.checkFunction(words, instCount: 3, &st, &diag) == 0)
    // Omit release -> linear leak on ret must be rejected (!= 0)
    words[2] = words[4]
    words[3] = words[5]
    expect(SemOwnCheck.checkFunction(words, instCount: 2, &st, &diag) != 0)
}
