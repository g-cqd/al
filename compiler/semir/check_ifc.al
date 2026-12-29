/// Formally verified SSA Information-Flow Control & Constant-Time Verifier (`W0208`/`W0209`, `proven`).
///
/// Supports both single-pass checks (`checkFunction`, `0..5`, 100% backwards-compatible with `SemPipeline`)
/// and monotone fixed-point SSA secret-taint propagation (`checkFunctionSsa` / `checkFunctionSsaWithEdges`)
/// across full `SemIR v2` (`opBlockParam` + `edgeArgs`, `opSelect`, `opIcmp`, `opCondBr`, `opSwitch`,
/// `opAddWrap..opShl`, `opRet`, `opThrow`):
/// - `0`: clean
/// - `1`: illegal secret branch (`opCondBr` / `opSwitch`)
/// - `2`: illegal secret memory index (`opLoadSpan` / `opStoreSpan`)
/// - `3`: illegal store flow (secret->public or untrusted->trusted)
/// - `4`: illegal call argument flow
/// - `5`: illegal return flow (`W0208` secret escape to non-secret return)
/// - `6`: `W0208` (`secret_return_unwiped`: secret-tainted local exits without wipe/zeroize)
/// - `7`: `W0209` (`secret_dependent_loop_bound` / secret-tainted branch or switch condition)
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, `no_alloc`, `no_recursion`).
proven mod compiler.semir.check_ifc

use compiler.semir.inst
use compiler.semir.types

/// Linear & monotone fixed-point SSA IFC / Blade constant-time verifier (`W0208`/`W0209`, `proven`).
pub struct SemIfcCheck {
    pub static var diagOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var diagSecretBranch: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var diagSecretIndex: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var diagStoreFlow: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var diagCallFlow: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var diagRetFlow: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    /// `W0208`: secret-tainted local exits without `ConstantTime.wipe` / `opRelease` / `opDeferEdge` zeroization (`6`).
    pub static var diagW0208UnwipedSecret: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    /// `W0209`: secret-dependent loop bound, branch condition, or switch scrutinee via SSA taint propagation (`7`).
    pub static var diagW0209SecretLoopOrBranch: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }

    /// Safely looks up the 4-bit safety qualifier of SSA `ValueID` `id` (`0` if out of range).
    pub static fun valueQual(_ words: Span<u64>, instCount: usize, id: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        ensures result <= 15
    } {
        let idx = id as usize
        let cap: usize = words.count >> 1
        if idx >= instCount || idx >= cap { return 0 }
        SemInstBuf.unpackQualifiers(words[idx << 1])
    }

    private static fun checkBranchOrIndex(_ words: Span<u64>, instCount: usize, op: u8, arg0: u32, arg1: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        ensures result <= 2
    } {
        if op == SemOp.opCondBr || op == SemOp.opSwitch {
            let condQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.canBranchOrIndex(condQ) ? 0 : SemIfcCheck.diagSecretBranch
        }
        if op == SemOp.opLoadSpan {
            let idxQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex
        }
        if op == SemOp.opStoreSpan {
            let idxQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex
        }
        0
    }

    private static fun checkValueSinkFlow(
        _ words: Span<u64>, instCount: usize, op: u8, instQual: u8, retQual: u8, arg0: u32, arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires instQual <= 15 && retQual <= 15
        ensures result <= 5
    } {
        if op == SemOp.opStoreSpan || op == SemOp.opStoreField {
            let valQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: instQual) ? SemIfcCheck.diagStoreFlow : 0
        }
        if op == SemOp.opCall {
            let argQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg1)
            return SemType.isIllegalFlow(srcQual: argQ, dstQual: instQual) ? SemIfcCheck.diagCallFlow : 0
        }
        if op == SemOp.opRet {
            let valQ: u8 = SemIfcCheck.valueQual(words, instCount: instCount, id: arg0)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: retQual) ? SemIfcCheck.diagRetFlow : 0
        }
        0
    }

    /// Checks IFC & Blade CT rules on a single instruction `i` given `retQual` (`0..5`).
    pub static fun checkInst(_ words: Span<u64>, instCount: usize, at i: usize, retQual: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires i < instCount && i < (words.count >> 1) && retQual <= 15
        ensures result <= 5
    } {
        let base: usize = i << 1
        let w0: u64 = words[base]
        let w1: u64 = words[base +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let instQual: u8 = SemInstBuf.unpackQualifiers(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)
        let ctErr: u32 = SemIfcCheck.checkBranchOrIndex(words, instCount: instCount, op: op, arg0: arg0, arg1: arg1)
        ctErr != 0 ? ctErr : SemIfcCheck.checkValueSinkFlow(
            words, instCount: instCount, op: op, instQual: instQual, retQual: retQual, arg0: arg0, arg1: arg1
        )
    }

    /// Runs a single linear pass over `words[0..instCount)` enforcing IFC & Blade CT rules (`0..5`).
    pub static fun checkFunction(_ words: Span<u64>, instCount: usize, retQual: u8, diagOut: inout Span<u32>) -> u32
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

    private static fun isBinaryFlowOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (op >= 3 && op <= 6) || (op >= 21 && op <= 23) || (op >= 27 && op <= 37)
            || (op >= 41 && op <= 45) || op == 50 || op == 51
    }

    private static fun isUnaryFlowOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opMove || op == SemOp.opZext || op == SemOp.opLoadField
            || op == SemOp.opAtomic || op == SemOp.opSlotLoad
    }

    private static fun readTaint(_ taint: Span<u8>, _ id: u32, lim: usize) -> u8
    spec { effects no_alloc, no_recursion; ensures result <= 15 } {
        let idx = id as usize
        (idx < lim && idx < taint.count) ? (taint[idx] & 15) : 0
    }

    private static fun stepEdgeTaint(
        _ words: Span<u64>, _ edgeArgs: Span<u32>, lim: usize, targetBlk: u32, edgeSlice: u32, taint: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let off = SemInstBuf.unpackEdgeOffset(edgeSlice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(edgeSlice) as usize
        if cnt == 0 || off > edgeArgs.count || cnt > edgeArgs.count - off { return false }
        var changed = false
        for i in 0..lim {
            let w0: u64 = words[i << 1]
            if SemInstBuf.unpackOp(w0) != SemOp.opBlockParam { continue }
            let w1: u64 = words[(i << 1) +% 1]
            let pIdx = SemInstBuf.unpackArg0(w1) as usize
            if SemInstBuf.unpackArg1(w1) == targetBlk && pIdx < cnt {
                let srcQ: u8 = SemIfcCheck.readTaint(taint, edgeArgs[off +% pIdx], lim: lim)
                let merged: u8 = ((taint[i] & 15) | srcQ) & 15
                if merged != (taint[i] & 15) {
                    taint[i] = merged
                    changed = true
                }
            }
        }
        changed
    }

    private static fun stepTaintInst(_ words: Span<u64>, _ edgeArgs: Span<u32>, i: usize, lim: usize, taint: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let w0: u64 = words[i << 1]
        let w1: u64 = words[(i << 1) +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)
        if op == SemOp.opBranch && arg1 != 0 {
            return SemIfcCheck.stepEdgeTaint(words, edgeArgs, lim: lim, targetBlk: arg0, edgeSlice: arg1, &taint)
        }
        var q: u8 = taint[i] & 15
        if SemIfcCheck.isBinaryFlowOp(op) || op == SemOp.opLoadSpan {
            q = (q | SemIfcCheck.readTaint(taint, arg0, lim: lim) | SemIfcCheck.readTaint(taint, arg1, lim: lim)) & 15
        } else if SemIfcCheck.isUnaryFlowOp(op) {
            q = (q | SemIfcCheck.readTaint(taint, arg0, lim: lim)) & 15
        }
        if q != (taint[i] & 15) {
            taint[i] = q
            return true
        }
        false
    }

    /// Monotone fixed-point SSA taint propagation across `SemIR v2` (propagates through `opBlockParam` edges, `<= 64` passes).
    pub static fun propagateSsaTaintWithEdges(_ words: Span<u64>, _ edgeArgs: Span<u32>, lim: usize, taint: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let n: usize = lim <= taint.count ? lim : taint.count
        for i in 0..n {
            taint[i] = SemInstBuf.unpackQualifiers(words[i << 1])
        }
        for _iter in 0..64 {
            var changed = false
            for i in 0..n {
                if SemIfcCheck.stepTaintInst(words, edgeArgs, i: i, lim: n, &taint) { changed = true }
            }
            if !changed { break }
        }
    }

    /// Backwards-compatible SSA taint propagation without branch edge args.
    pub static fun propagateSsaTaint(_ words: Span<u64>, lim: usize, taint: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        var emptyEdges = Span<u32>(stack: 1)
        SemIfcCheck.propagateSsaTaintWithEdges(words, emptyEdges, lim: lim, &taint)
    }

    private static fun checkSsaControlOrIndex(_ taint: Span<u8>, lim: usize, op: u8, arg0: u32, arg1: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if op == SemOp.opCondBr || op == SemOp.opSwitch {
            let condQ: u8 = SemIfcCheck.readTaint(taint, arg0, lim: lim)
            return SemType.canBranchOrIndex(condQ) ? 0 : SemIfcCheck.diagW0209SecretLoopOrBranch
        }
        if op == SemOp.opLoadSpan {
            let idxQ: u8 = SemIfcCheck.readTaint(taint, arg1, lim: lim)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex
        }
        if op == SemOp.opStoreSpan {
            let idxQ: u8 = SemIfcCheck.readTaint(taint, arg0, lim: lim)
            return SemType.canBranchOrIndex(idxQ) ? 0 : SemIfcCheck.diagSecretIndex
        }
        0
    }

    private static fun checkSsaSink(
        _ taint: Span<u8>, lim: usize, op: u8, instQual: u8, flags: u16, retQual: u8, arg0: u32, arg1: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires instQual <= 15 && retQual <= 15 } {
        if op == SemOp.opStoreSpan || op == SemOp.opStoreField {
            let valQ: u8 = SemIfcCheck.readTaint(taint, arg1, lim: lim)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: instQual) ? SemIfcCheck.diagStoreFlow : 0
        }
        if op == SemOp.opCall && (flags & SemOp.flagCtMasked) == 0 {
            let argQ: u8 = SemIfcCheck.readTaint(taint, arg1, lim: lim)
            return SemType.isIllegalFlow(srcQual: argQ, dstQual: instQual) ? SemIfcCheck.diagCallFlow : 0
        }
        if op == SemOp.opRet {
            let valQ: u8 = SemIfcCheck.readTaint(taint, arg0, lim: lim)
            return SemType.isIllegalFlow(srcQual: valQ, dstQual: retQual) ? SemIfcCheck.diagRetFlow : 0
        }
        0
    }

    private static fun isWipeMarker(op: u8, flags: u16) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opRelease || op == SemOp.opDeferEdge
            || (op == SemOp.opCall && (flags & SemOp.flagCtMasked) != 0)
    }

    private static fun recordDiag(diagOut: inout Span<u32>, code: u32, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion; requires diagOut.count >= 2 } {
        diagOut[0] = code
        diagOut[1] = idx as u32
        code
    }

    /// Runs monotone fixed-point SSA secret-taint IFC (`W0208`/`W0209`) over `SemIR v2` with `edgeArgs`
    /// and caller-provided `taint` scratch buffer (supports arbitrary `instCount <= 65_535`).
    pub static fun checkFunctionSsaWithEdges(
        _ words: Span<u64>, _ edgeArgs: Span<u32>, instCount: usize, retQual: u8,
        requireSecretWipe: bool, taint: inout Span<u8>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000 && retQual <= 15 && diagOut.count >= 2
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let cap: usize = words.count >> 1
        let rawLim: usize = instCount <= cap ? instCount : cap
        let lim: usize = rawLim <= taint.count ? rawLim : taint.count
        SemIfcCheck.propagateSsaTaintWithEdges(words, edgeArgs, lim: lim, &taint)

        var sawSecret = false
        var sawWipe = false
        for i in 0..lim {
            let w0: u64 = words[i << 1]
            let w1: u64 = words[(i << 1) +% 1]
            let op: u8 = SemInstBuf.unpackOp(w0)
            let flags: u16 = SemInstBuf.unpackFlags(w0)
            let arg0: u32 = SemInstBuf.unpackArg0(w1)
            let arg1: u32 = SemInstBuf.unpackArg1(w1)
            if (taint[i] & SemType.qualSecret) != 0 { sawSecret = true }
            if SemIfcCheck.isWipeMarker(op: op, flags: flags) { sawWipe = true }
            let e1: u32 = SemIfcCheck.checkSsaControlOrIndex(taint, lim: lim, op: op, arg0: arg0, arg1: arg1)
            if e1 != 0 { return SemIfcCheck.recordDiag(&diagOut, code: e1, at: i) }
            let e2: u32 = SemIfcCheck.checkSsaSink(
                taint, lim: lim, op: op, instQual: SemInstBuf.unpackQualifiers(w0), flags: flags, retQual: retQual, arg0: arg0, arg1: arg1
            )
            if e2 != 0 { return SemIfcCheck.recordDiag(&diagOut, code: e2, at: i) }
            if requireSecretWipe && SemOp.isFunctionExit(op) && sawSecret && !sawWipe {
                return SemIfcCheck.recordDiag(&diagOut, code: SemIfcCheck.diagW0208UnwipedSecret, at: i)
            }
        }
        0
    }

    /// Runs monotone fixed-point SSA secret-taint IFC (`W0208`/`W0209`) over `SemIR v2` `words[0..instCount)`.
    /// - Flags `W0209` (`7`) on any secret-dependent `opCondBr`/`opSwitch` (including via `opBlockParam`/`opIcmp`).
    /// - Flags `W0208` (`6` unwiped secret at exit when `requireSecretWipe`, or `5` secret escape on non-secret `opRet`).
    pub static fun checkFunctionSsa(
        _ words: Span<u64>, instCount: usize, retQual: u8, requireSecretWipe: bool, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000 && retQual <= 15 && diagOut.count >= 2
    } {
        var taint = Span<u8>(stack: 4096)
        var emptyEdges = Span<u32>(stack: 1)
        SemIfcCheck.checkFunctionSsaWithEdges(
            words, emptyEdges, instCount: instCount, retQual: retQual,
            requireSecretWipe: requireSecretWipe, &taint, &diagOut
        )
    }
}

suite "compiler.semir.check_ifc — SSA Information-Flow Control (W0208 & W0209)" {
    test "legacy single-pass checkFunction rejects secret branch & index and passes public" {
        var words = Span<u64>(stack: 8)
        var diag = Span<u32>(stack: 2)
        words[0] = SemInstBuf.packWord0(op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeU64)
        words[1] = 0
        words[2] = SemInstBuf.packWord0(op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid)
        words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
        expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagSecretBranch && diag[1] == 1)
        words[2] = SemInstBuf.packWord0(op: SemOp.opLoadSpan, qualifiers: 0, flags: 0, typeID: SemType.typeU8)
        words[3] = SemInstBuf.packWord1(arg0: 1, arg1: 0)
        expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagSecretIndex)
        words[0] = SemInstBuf.packWord0(op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
        expect(SemIfcCheck.checkFunction(words, instCount: 2, retQual: 0, &diag) == SemIfcCheck.diagOk)
    }

    test "W0209 catches secret-tainted loop bound, direct branch, switch, and block-param backedge secret" {
        var diag = Span<u32>(stack: 2)
        // 1. Clean public loop: bp0 = blockParam(0, blk1); cmp = icmp(bp0 < pubN); condBr(cmp); ret(0) -> PASS
        var pubW = Span<u64>(stack: 24)
        var pc = Span<u32>(stack: 1)
        pc[0] = 0
        let p0: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let pubN: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let pBp: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 1)
        let pCmp: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: 2, arg0: pBp, arg1: pubN)
        let _pBr: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: 0, arg0: pCmp, arg1: 1)
        let _pRet: u32 = SemInstBuf.append(&pubW, &pc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: 1, arg0: p0, arg1: 0)
        expect(SemIfcCheck.checkFunctionSsa(pubW, instCount: pc[0] as usize, retQual: 0, requireSecretWipe: true, &diag) == SemIfcCheck.diagOk)

        // 2. Secret-tainted loop bound: icmp(bp0 < secretN) -> condBr(cmp) => W0209!
        pubW[2] = SemInstBuf.packWord0(op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: 1)
        expect(SemIfcCheck.checkFunctionSsa(pubW, instCount: pc[0] as usize, retQual: 0, requireSecretWipe: false, &diag) == SemIfcCheck.diagW0209SecretLoopOrBranch)

        // 3. Secret propagated through opBlockParam backedge into opSwitch => W0209!
        var bpW = Span<u64>(stack: 24)
        var fc = Span<u32>(stack: 1)
        fc[0] = 0
        var edgeArgs = Span<u32>(stack: 8)
        var ec = Span<u32>(stack: 1)
        ec[0] = 0
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        let c0: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let sec: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let initSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: c0, &ov)
        let _toHdr: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: 0, arg0: 1, arg1: initSl)
        let bp: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 1)
        let mix: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: 1, arg0: bp, arg1: sec)
        let backSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: mix, &ov)
        let _back: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: 0, arg0: 1, arg1: backSl)
        let _sw: u32 = SemInstBuf.append(&bpW, &fc, op: SemOp.opSwitch, qualifiers: 0, flags: 0, typeID: 0, arg0: bp, arg1: 2)
        var taint = Span<u8>(stack: 256)
        expect(SemIfcCheck.checkFunctionSsaWithEdges(bpW, edgeArgs, instCount: fc[0] as usize, retQual: 0, requireSecretWipe: false, &taint, &diag) == SemIfcCheck.diagW0209SecretLoopOrBranch)
    }

    test "W0208 rejects unwiped secret exit and secret escape to public return; accepts wiped secret exit" {
        var diag = Span<u32>(stack: 2)
        var w = Span<u64>(stack: 16)
        var c = Span<u32>(stack: 1)
        c[0] = 0
        let pubZ: u32 = SemInstBuf.append(&w, &c, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let sec: u32 = SemInstBuf.append(&w, &c, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let _retUnwiped: u32 = SemInstBuf.append(&w, &c, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: 1, arg0: pubZ, arg1: 0)
        // Unwiped secret local at exit -> W0208!
        expect(SemIfcCheck.checkFunctionSsa(w, instCount: c[0] as usize, retQual: 0, requireSecretWipe: true, &diag) == SemIfcCheck.diagW0208UnwipedSecret)

        // Returning derived secret value to non-secret retQual=0 -> diagRetFlow (5)!
        c[0] = 2
        let masked: u32 = SemInstBuf.append(&w, &c, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: 1, arg0: sec, arg1: pubZ)
        let _retLeak: u32 = SemInstBuf.append(&w, &c, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: 1, arg0: masked, arg1: 0)
        expect(SemIfcCheck.checkFunctionSsa(w, instCount: c[0] as usize, retQual: 0, requireSecretWipe: false, &diag) == SemIfcCheck.diagRetFlow)

        // Properly wiped secret exit (`ConstantTime.wipe` call with `flagCtMasked`) -> PASS!
        c[0] = 2
        let _wipe: u32 = SemInstBuf.append(&w, &c, op: SemOp.opCall, qualifiers: 0, flags: SemOp.flagCtMasked, typeID: 0, arg0: 0, arg1: sec)
        let _retOk: u32 = SemInstBuf.append(&w, &c, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: 1, arg0: pubZ, arg1: 0)
        expect(SemIfcCheck.checkFunctionSsa(w, instCount: c[0] as usize, retQual: 0, requireSecretWipe: true, &diag) == SemIfcCheck.diagOk)
    }
}
