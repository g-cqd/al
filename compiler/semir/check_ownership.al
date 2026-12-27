/// Formally verified linear-ownership, 64-bit `originMask` alias & `inout` exclusivity, block-parameter
/// CFG merge balance, `local` escape, and concurrent-capture checker over `SemIR v2` (`proven`, C11-seed-safe).
///
/// Linear state table `linearState[id]` per SSA `ValueID`:
/// - `0`: non-linear / inactive
/// - `1`: live unconsumed linear value (must be consumed exactly once before function exit)
/// - `2`: consumed via `opMove` or `opRelease` (any further use/move/release is an error)
/// - `3`: scheduled for guaranteed release via `opDeferEdge` or `opAsyncJoin`
///
/// Diagnostic codes written to `diagOut[0]` (with offending `ValueID` in `diagOut[1]`):
/// - `0`: clean (`diagOk`)
/// - `1`: use-after-move / use-after-release (`diagUseAfterMove`)
/// - `2`: double-move / double-release (`diagDoubleConsume`)
/// - `3`: linear resource leak at function exit (`diagLinearLeak`)
/// - `4`: `local` value escapes via `opRet` or `opStoreField` (`diagLocalEscape`)
/// - `5`: `opAsyncSpawn` captures a `local` or `linear` value (`diagConcurrentCapture`)
/// - `6`: overlapping `inout` / exclusive alias in a single call (`diagExclusiveOverlap`)
/// - `7`: unbalanced linear move across multi-predecessor CFG block-parameter merge (`diagBranchMismatch`)
proven mod compiler.semir.check_ownership

use compiler.semir.inst
use compiler.semir.types

/// Unified `SemIR v2` linear-ownership, 64-bit `originMask` exclusivity & CFG-merge verifier (`proven`).
pub struct SemOwnCheck {
    pub static var diagOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var diagUseAfterMove: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var diagDoubleConsume: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var diagLinearLeak: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var diagLocalEscape: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var diagConcurrentCapture: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var diagExclusiveOverlap: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var diagBranchMismatch: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }

    /// Bit 15 in `opCall`/`opCallIndirect` `flags` or `edgeArgs` marks an `inout` (exclusive) argument slot.
    pub static var argInoutBit: u32 spec { effects no_alloc, no_recursion; ensures result == 0x8000_0000 } { 0x8000_0000 }

    private static fun readQual(_ words: Span<u64>, lim: usize, id: u32) -> u8
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && lim <= (words.count >> 1); ensures result <= 15 } {
        let idx = id as usize
        idx < lim ? SemInstBuf.unpackQualifiers(words[idx << 1]) : 0
    }

    private static fun isConsumed(_ linearState: Span<u8>, lim: usize, id: u32) -> bool
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count } {
        let idx = id as usize
        idx < lim && linearState[idx] == 2
    }

    private static fun hasUnconsumedLinear(_ linearState: Span<u8>, lim: usize) -> bool
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count && lim <= 1_000_000 } {
        for k in 0..lim { if linearState[k] == 1 { return true } }
        false
    }

    private static fun skipsOperandUseCheck(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opConst || op == SemOp.opParam || op == SemOp.opBranch || op == SemOp.opBlockParam
            || op == SemOp.opMove || op == SemOp.opRelease || op == SemOp.opDeferEdge || op == SemOp.opAsyncJoin
            || op == SemOp.opSlotAlloc || op == SemOp.opTrap
    }

    private static fun hasSecondOperand(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op != SemOp.opCondBr && op != SemOp.opRet && op != SemOp.opThrow && op != SemOp.opCall && op != SemOp.opCallIndirect
    }

    private static fun checkConsumedOperands(_ linearState: Span<u8>, lim: usize, op: u8, arg0: u32, arg1: u32) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count; ensures result <= 1 } {
        if SemOwnCheck.skipsOperandUseCheck(op) { return 0 }
        if SemOwnCheck.isConsumed(linearState, lim: lim, id: arg0) { return SemOwnCheck.diagUseAfterMove }
        if SemOwnCheck.hasSecondOperand(op) && SemOwnCheck.isConsumed(linearState, lim: lim, id: arg1) { return SemOwnCheck.diagUseAfterMove }
        0
    }

    private static fun checkLocalAndAsyncRules(_ words: Span<u64>, lim: usize, op: u8, instQual: u8, arg0: u32, arg1: u32) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && lim <= (words.count >> 1) && instQual <= 15; ensures result == 0 || result == 4 || result == 5 } {
        if op == SemOp.opRet && (SemOwnCheck.readQual(words, lim: lim, id: arg0) & SemType.qualLocal) != 0 { return SemOwnCheck.diagLocalEscape }
        if op == SemOp.opStoreField && (SemOwnCheck.readQual(words, lim: lim, id: arg1) & SemType.qualLocal) != 0 && (instQual & SemType.qualLocal) == 0 { return SemOwnCheck.diagLocalEscape }
        if op == SemOp.opAsyncSpawn && (SemOwnCheck.readQual(words, lim: lim, id: arg1) & (SemType.qualLocal | SemType.qualLinear)) != 0 { return SemOwnCheck.diagConcurrentCapture }
        0
    }

    private static fun applyConsumeOrCleanup(linearState: inout Span<u8>, lim: usize, op: u8, arg0: u32) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count; ensures result == 0 || result == 2 } {
        let target = arg0 as usize
        if target >= lim { return 0 }
        if op == SemOp.opMove || op == SemOp.opRelease {
            if linearState[target] == 2 { return SemOwnCheck.diagDoubleConsume }
            if linearState[target] == 1 || linearState[target] == 3 { linearState[target] = 2 }
            return 0
        }
        if (op == SemOp.opDeferEdge || op == SemOp.opAsyncJoin) && linearState[target] == 1 { linearState[target] = 3 }
        0
    }

    private static fun checkExitLeaks(linearState: inout Span<u8>, lim: usize, op: u8, arg0: u32) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count && lim <= 1_000_000; ensures result == 0 || result == 3 } {
        if !SemOp.isFunctionExit(op) { return 0 }
        if op == SemOp.opRet && (arg0 as usize) < lim && linearState[arg0 as usize] == 1 { linearState[arg0 as usize] = 2 }
        SemOwnCheck.hasUnconsumedLinear(linearState, lim: lim) ? SemOwnCheck.diagLinearLeak : 0
    }

    private static fun allocFreshOriginBit(at i: usize, origins: inout Span<u64>, extraRoots: inout Span<u32>, nextBit: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires i < origins.count && nextBit.count >= 1 } {
        let b: u32 = nextBit[0]
        if b < 64 {
            origins[i] = (1 as u64) << (b as u64)
            if i < extraRoots.count { extraRoots[i] = 0 }
        } else {
            origins[i] = 0
            if i < extraRoots.count { extraRoots[i] = b +% 1 }
        }
        nextBit[0] = b +% 1
    }

    private static fun isUnaryOriginForward(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opSlice || op == SemOp.opLoadField || op == SemOp.opMove || op == SemOp.opSlotLoad
    }

    private static fun isFreshOriginRoot(_ op: u8, flags: u16) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opParam || op == SemOp.opSlotAlloc || (op == SemOp.opSlice && (flags & SemOp.flagDisjoint) != 0)
    }

    private static fun readExtra(_ extraRoots: Span<u32>, _ id: u32) -> u32
    spec { effects no_alloc, no_recursion } { (id as usize) < extraRoots.count ? extraRoots[id as usize] : 0 }

    private static fun propagateExtraRoot(at i: usize, op: u8, arg0: u32, arg1: u32, extraRoots: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        let e0: u32 = SemOwnCheck.readExtra(extraRoots, arg0)
        let e1: u32 = SemOwnCheck.readExtra(extraRoots, arg1)
        if op == SemOp.opSlotStore {
            if (arg0 as usize) < extraRoots.count && extraRoots[arg0 as usize] == 0 { extraRoots[arg0 as usize] = e1 }
            return
        }
        if i >= extraRoots.count { return }
        if op == SemOp.opSelect { extraRoots[i] = e0 != 0 ? e0 : e1 }
        else if e0 != 0 && (SemOwnCheck.isUnaryOriginForward(op) || op == SemOp.opCall || op == SemOp.opCallIndirect) { extraRoots[i] = e0 }
    }

    /// Assigns a fresh 64-bit origin bit (bits `0..63`) or an exact overflow root ID (`extraRoots[i] = b + 1` for
    /// roots `>= 64` — zero sticky-bit false-positive overlap!, `BSOTA-48C F-14`), propagating across projections.
    private static fun updateOriginMask(
        lim: usize, at i: usize, op: u8, flags: u16, arg0: u32, arg1: u32,
        origins: inout Span<u64>, extraRoots: inout Span<u32>, nextBit: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires i < lim && lim <= origins.count && nextBit.count >= 1 } {
        if SemOwnCheck.isFreshOriginRoot(op, flags: flags) {
            SemOwnCheck.allocFreshOriginBit(at: i, &origins, &extraRoots, &nextBit)
            return
        }
        let m0: u64 = (arg0 as usize) < lim ? origins[arg0 as usize] : 0
        let m1: u64 = (arg1 as usize) < lim ? origins[arg1 as usize] : 0
        if SemOwnCheck.isUnaryOriginForward(op) { origins[i] = m0 }
        else if op == SemOp.opSelect { origins[i] = m0 | m1 }
        else if op == SemOp.opSlotStore && (arg0 as usize) < lim { origins[arg0 as usize] = origins[arg0 as usize] | m1 }
        else if (op == SemOp.opCall || op == SemOp.opCallIndirect) && m0 != 0 { origins[i] = m0 }
        SemOwnCheck.propagateExtraRoot(at: i, op: op, arg0: arg0, arg1: arg1, &extraRoots)
    }

    private static fun hasExtraOverlap(_ edgeArgs: Span<u32>, off: usize, j: usize, er: u32, isInout: bool, _ extraRoots: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if er == 0 { return false }
        for p in 0..j {
            let praw: u32 = edgeArgs[off +% p]
            let pInout: bool = (praw & SemOwnCheck.argInoutBit) != 0
            let pvid = (praw & 0x7FFF_FFFF) as usize
            if (isInout || pInout) && pvid < extraRoots.count && extraRoots[pvid] == er { return true }
        }
        false
    }

    /// Checks a call's packed `edgeArgs` slice for overlapping `inout` (exclusive) origin masks AND exact overflow roots `>= 64`.
    private static fun checkCallExclusivity(
        _ edgeArgs: Span<u32>, argSlice: u32, _ origins: Span<u64>, _ extraRoots: Span<u32>, lim: usize
    ) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= origins.count; ensures result == 0 || result == 6 } {
        let off = SemInstBuf.unpackEdgeOffset(argSlice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(argSlice) as usize
        if cnt < 2 || off +% cnt > edgeArgs.count { return 0 }
        var exclMask: u64 = 0
        var allReadMask: u64 = 0
        for j in 0..cnt {
            let raw: u32 = edgeArgs[off +% j]
            let isInout: bool = (raw & SemOwnCheck.argInoutBit) != 0
            let vid = (raw & 0x7FFF_FFFF) as usize
            let om: u64 = vid < lim ? origins[vid] : 0
            let er: u32 = vid < extraRoots.count ? extraRoots[vid] : 0
            if SemOwnCheck.hasExtraOverlap(edgeArgs, off: off, j: j, er: er, isInout: isInout, extraRoots) { return SemOwnCheck.diagExclusiveOverlap }
            if om == 0 { continue }
            if isInout {
                if (exclMask & om) != 0 || (allReadMask & om) != 0 { return SemOwnCheck.diagExclusiveOverlap }
                exclMask |= om
            } else {
                if (exclMask & om) != 0 { return SemOwnCheck.diagExclusiveOverlap }
                allReadMask |= om
            }
        }
        0
    }

    private static fun checkCallArgsConsumed(_ edgeArgs: Span<u32>, argSlice: u32, _ linearState: Span<u8>, lim: usize) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count; ensures result == 0 || result == 1 } {
        let off = SemInstBuf.unpackEdgeOffset(argSlice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(argSlice) as usize
        if cnt == 0 || off +% cnt > edgeArgs.count { return 0 }
        for j in 0..cnt {
            let vid: u32 = edgeArgs[off +% j] & 0x7FFF_FFFF
            if SemOwnCheck.isConsumed(linearState, lim: lim, id: vid) { return SemOwnCheck.diagUseAfterMove }
        }
        0
    }

    /// Checks a direct `opCall`/`opCallIndirect` instruction against both `linearState` (use-after-move)
    /// and 64-bit `originMask` + `extraRoots` exclusivity (`&a, &b` overlap rejection, disjoint sub-slices accepted).
    private static fun checkCallStep(
        op: u8, arg0: u32, arg1: u32, _ edgeArgs: Span<u32>,
        _ linearState: Span<u8>, _ origins: Span<u64>, _ extraRoots: Span<u32>, lim: usize, useExcl: bool
    ) -> u32
    spec { effects no_alloc, no_recursion; requires lim <= linearState.count; ensures result <= 6 } {
        if op != SemOp.opCall && op != SemOp.opCallIndirect { return 0 }
        if !useExcl { return SemOwnCheck.isConsumed(linearState, lim: lim, id: arg1) ? SemOwnCheck.diagUseAfterMove : 0 }
        let uam: u32 = SemOwnCheck.checkCallArgsConsumed(edgeArgs, argSlice: arg1, linearState, lim: lim)
        if uam != 0 { return uam }
        let ex: u32 = lim <= origins.count ? SemOwnCheck.checkCallExclusivity(edgeArgs, argSlice: arg1, origins, extraRoots, lim: lim) : 0
        if ex != 0 { return ex }
        let _unused: u32 = arg0
        0
    }

    private static fun checkInstStep(
        _ words: Span<u64>, lim: usize, at i: usize, _ edgeArgs: Span<u32>,
        linearState: inout Span<u8>, origins: inout Span<u64>, extraRoots: inout Span<u32>, nextBit: inout Span<u32>, useExcl: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && lim <= (words.count >> 1) && lim <= linearState.count && nextBit.count >= 1
        requires i < lim && lim <= 1_000_000
        ensures result <= 7
    } {
        let base: usize = i << 1
        let w0: u64 = words[base]
        let w1: u64 = words[base +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let instQual: u8 = SemInstBuf.unpackQualifiers(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)

        if (instQual & SemType.qualLinear) != 0 && op != SemOp.opMove && op != SemOp.opRelease { linearState[i] = 1 }
        if useExcl && lim <= origins.count { SemOwnCheck.updateOriginMask(lim: lim, at: i, op: op, flags: flags, arg0: arg0, arg1: arg1, &origins, &extraRoots, &nextBit) }
        let uam: u32 = SemOwnCheck.checkConsumedOperands(linearState, lim: lim, op: op, arg0: arg0, arg1: arg1)
        if uam != 0 { return uam }
        let ce: u32 = SemOwnCheck.checkCallStep(op: op, arg0: arg0, arg1: arg1, edgeArgs, linearState, origins, extraRoots, lim: lim, useExcl: useExcl)
        if ce != 0 { return ce }
        let esc: u32 = SemOwnCheck.checkLocalAndAsyncRules(words, lim: lim, op: op, instQual: instQual, arg0: arg0, arg1: arg1)
        if esc != 0 { return esc }
        let cons: u32 = SemOwnCheck.applyConsumeOrCleanup(&linearState, lim: lim, op: op, arg0: arg0)
        if cons != 0 { return cons }
        SemOwnCheck.checkExitLeaks(&linearState, lim: lim, op: op, arg0: arg0)
    }

    private static fun copyStateSlice(_ src: Span<u8>, srcOff: usize, dst: inout Span<u8>, dstOff: usize, n: usize)
    spec { effects no_alloc, no_recursion; requires srcOff +% n <= src.count && dstOff +% n <= dst.count } {
        for k in 0..n { dst[dstOff +% k] = src[srcOff +% k] }
    }

    private static fun applyEdgeArgMoves(_ edgeArgs: Span<u32>, argSlice: u32, lim: usize, tmp: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires lim <= tmp.count } {
        let eOff = SemInstBuf.unpackEdgeOffset(argSlice) as usize
        let eCnt = SemInstBuf.unpackEdgeCount(argSlice) as usize
        if eCnt == 0 || eOff +% eCnt > edgeArgs.count { return }
        for j in 0..eCnt {
            let vid = (edgeArgs[eOff +% j] & 0x7FFF_FFFF) as usize
            if vid < lim && tmp[vid] == 1 { tmp[vid] = 2 }
        }
    }

    private static fun mergeLinearStates(blkIn: inout Span<u8>, tgtOff: usize, _ tmp: Span<u8>, lim: usize) -> u32
    spec { effects no_alloc, no_recursion; requires tgtOff +% lim <= blkIn.count && lim <= tmp.count; ensures result == 0 || result == 7 } {
        for k in 0..lim {
            let a: u8 = blkIn[tgtOff +% k]
            let b: u8 = tmp[k]
            if (a == 1 && b == 2) || (a == 2 && b == 1) { return SemOwnCheck.diagBranchMismatch }
            if a == 0 && b != 0 { blkIn[tgtOff +% k] = b }
        }
        0
    }

    private static fun mergePredIntoBlock(
        lim: usize, _ predOut: Span<u8>, predOff: usize, tgt: usize,
        blkIn: inout Span<u8>, blkVisited: inout Span<u8>, _ edgeArgs: Span<u32>, argSlice: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires tgt < blkVisited.count && lim <= 256; ensures result == 0 || result == 7 } {
        let tgtOff: usize = tgt *% lim
        if tgtOff +% lim > blkIn.count || predOff +% lim > predOut.count { return 0 }
        var tmp = Span<u8>(stack: 256)
        SemOwnCheck.copyStateSlice(predOut, srcOff: predOff, &tmp, dstOff: 0, n: lim)
        SemOwnCheck.applyEdgeArgMoves(edgeArgs, argSlice: argSlice, lim: lim, &tmp)
        if blkVisited[tgt] == 0 {
            SemOwnCheck.copyStateSlice(tmp, srcOff: 0, &blkIn, dstOff: tgtOff, n: lim)
            blkVisited[tgt] = 1
            return 0
        }
        SemOwnCheck.mergeLinearStates(&blkIn, tgtOff: tgtOff, tmp, lim: lim)
    }

    private static fun stepBlockTerminator(
        _ words: Span<u64>, lim: usize, blockCount: usize, blk: usize, termInst: usize,
        _ blkOut: Span<u8>, blkIn: inout Span<u8>, blkVisited: inout Span<u8>, _ edgeArgs: Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires termInst < lim && lim <= (words.count >> 1) && lim <= 256; ensures result == 0 || result == 7 } {
        let w0: u64 = words[termInst << 1]
        let w1: u64 = words[(termInst << 1) +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)
        let pOff: usize = blk *% lim
        if op == SemOp.opBranch && (arg0 as usize) < blockCount {
            return SemOwnCheck.mergePredIntoBlock(lim: lim, blkOut, predOff: pOff, tgt: arg0 as usize, &blkIn, &blkVisited, edgeArgs, argSlice: arg1)
        }
        if op == SemOp.opCondBr {
            let tB = SemInstBuf.unpackCondThen(arg1) as usize
            let eB = SemInstBuf.unpackCondElse(arg1) as usize
            if tB < blockCount {
                let r0: u32 = SemOwnCheck.mergePredIntoBlock(lim: lim, blkOut, predOff: pOff, tgt: tB, &blkIn, &blkVisited, edgeArgs, argSlice: 0)
                if r0 != 0 { return r0 }
            }
            if eB < blockCount {
                return SemOwnCheck.mergePredIntoBlock(lim: lim, blkOut, predOff: pOff, tgt: eB, &blkIn, &blkVisited, edgeArgs, argSlice: 0)
            }
        }
        0
    }

    private static fun checkBlockBody(
        _ words: Span<u64>, lim: usize, startI: usize, lenI: usize, _ edgeArgs: Span<u32>,
        curSt: inout Span<u8>, origins: inout Span<u64>, extraRoots: inout Span<u32>, nextBit: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && lim <= (words.count >> 1) && lim <= curSt.count && lim <= origins.count && nextBit.count >= 1 && diagOut.count >= 2 && lim <= 1_000_000; ensures result <= 7 } {
        for s in 0..lenI {
            let idx: usize = startI +% s
            if idx >= lim { break }
            let err: u32 = SemOwnCheck.checkInstStep(words, lim: lim, at: idx, edgeArgs, &curSt, &origins, &extraRoots, &nextBit, useExcl: true)
            if err != 0 { diagOut[0] = err
                diagOut[1] = idx as u32
                return err }
        }
        0
    }

    /// Full `SemIR v2` CFG + 64-bit `originMask` + exact overflow root exclusivity + block-parameter linear merge verifier.
    pub static fun checkFunctionCfg(
        _ words: Span<u64>, instCount: usize, _ blocks: Span<u64>, blockCount: usize,
        _ edgeArgs: Span<u32>, origins: inout Span<u64>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 256 && blockCount <= 64
        requires diagOut.count >= 2 && instCount <= origins.count && blockCount <= blocks.count
        ensures result <= 7
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let cap: usize = words.count >> 1
        let lim: usize = instCount <= cap ? instCount : cap
        for k in 0..lim { origins[k] = 0 }
        var extraRoots = Span<u32>(stack: 256)
        var nextBit = Span<u32>(stack: 1)
        var blkIn = Span<u8>(stack: 16_384)
        var blkOut = Span<u8>(stack: 16_384)
        var blkVis = Span<u8>(stack: 64)
        var curSt = Span<u8>(stack: 256)
        if blockCount == 0 || lim == 0 || blockCount *% lim > blkIn.count { return 0 }
        blkVis[0] = 1
        for b in 0..blockCount {
            if blkVis[b] == 0 { continue }
            let startI = SemInstBuf.unpackArg0(blocks[b]) as usize
            let lenI = SemInstBuf.unpackArg1(blocks[b]) as usize
            SemOwnCheck.copyStateSlice(blkIn, srcOff: b *% lim, &curSt, dstOff: 0, n: lim)
            let bErr: u32 = SemOwnCheck.checkBlockBody(words, lim: lim, startI: startI, lenI: lenI, edgeArgs, &curSt, &origins, &extraRoots, &nextBit, &diagOut)
            if bErr != 0 { return bErr }
            SemOwnCheck.copyStateSlice(curSt, srcOff: 0, &blkOut, dstOff: b *% lim, n: lim)
            if lenI > 0 && startI +% lenI -% 1 < lim {
                let mErr: u32 = SemOwnCheck.stepBlockTerminator(words, lim: lim, blockCount: blockCount, blk: b, termInst: startI +% lenI -% 1, blkOut, &blkIn, &blkVis, edgeArgs)
                if mErr != 0 { diagOut[0] = mErr
                    diagOut[1] = (startI +% lenI -% 1) as u32
                    return mErr }
            }
        }
        0
    }

    /// Backwards-compatible linear-ownership, `local` non-escape, and `async` capture verifier across `words[0..instCount)`.
    pub static fun checkFunction(
        _ words: Span<u64>, instCount: usize, linearState: inout Span<u8>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1_000_000
        requires diagOut.count >= 2 && linearState.count <= 1_000_000
        ensures result <= 7
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        let cap: usize = words.count >> 1
        let lim0: usize = instCount <= cap ? instCount : cap
        let lim: usize = lim0 <= linearState.count ? lim0 : linearState.count
        for k in 0..lim { linearState[k] = 0 }
        var dummyOrig = Span<u64>(stack: 1)
        var dummyExtra = Span<u32>(stack: 1)
        var dummyEdges = Span<u32>(stack: 1)
        var nextBit = Span<u32>(stack: 1)
        for i in 0..lim {
            let err: u32 = SemOwnCheck.checkInstStep(words, lim: lim, at: i, dummyEdges, &linearState, &dummyOrig, &dummyExtra, &nextBit, useExcl: false)
            if err != 0 { diagOut[0] = err
                diagOut[1] = i as u32
                return err }
        }
        0
    }
}

test "SemOwnCheck allows released linear values and rejects linear leak on return" {
    var words = Span<u64>(stack: 8)
    var st = Span<u8>(stack: 4)
    var diag = Span<u32>(stack: 2)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam, qualifiers: SemType.qualLinear, flags: 0, typeID: SemType.typeU64)
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opRelease, qualifiers: 0, flags: 0, typeID: SemType.typeVoid)
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    words[4] = SemInstBuf.packWord0(op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeVoid)
    words[5] = SemInstBuf.packWord1(arg0: 0xFFFF_FFFF, arg1: 0)
    expect(SemOwnCheck.checkFunction(words, instCount: 3, &st, &diag) == 0)
    words[2] = words[4]
    words[3] = words[5]
    expect(SemOwnCheck.checkFunction(words, instCount: 2, &st, &diag) != 0)
}
