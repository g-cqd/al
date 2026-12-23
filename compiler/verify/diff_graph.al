/// Pure Zero-Search Difference-Graph Witness Replay & Relational Bounds Elision (`proven mod`).
///
/// Mirrors the best of Blood's `compiler/prove/witness.blood` and extends `al`'s `LlvmPco.computeBoundsPlan`
/// with:
/// 1. **Zero-Search, Zero-Alloc Witness Replay (`replayDiffPath`, `replayNegCycle`):** independently verifies
///    shortest-path certificates (`dst - src <= bound`) and negative-cycle infeasibility certificates
///    (`sum(w_e) < 0` on a closed cycle) with checked 64-bit arithmetic and zero search/recursion/allocation.
/// 2. **Sound Bin-IR Relational Bounds Elision (`refineBoundsPlan`):** discharges provable `idx < len` GEP
///    bounds checks in binary-IR (`plan[k] = 1`):
///    - Branch-dominated `icmp ult idx, len` (e.g., `for i in 0..n` & guarded `if idx < len`),
///    - Ternary clamp `phi [idx, trueBB] [len - 1, falseBB]` guarded by `len != 0 && icmp ult idx, len`,
///    - Binary-search midpoint `mid = lo + ((hi - lo) >> 1)` inside `while lo < hi` where `hi <= len`.
proven mod compiler.verify.diff_graph

use compiler.verify.octagon_pass

/// Zero-search difference-constraint witness checker & Bin-IR relational bounds eliminator.
pub struct DiffGraph {
    private static fun checkedAddI64(_ a: i64, _ b: i64, ok: inout Span<u32>) -> i64 {
        let sum: i64 = a +% b
        if (b > 0 && sum < a) || (b < 0 && sum > a) {
            ok[0] = 0
        }
        sum
    }

    private static fun walkWitnessEdges(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64, startNode: i64,
        _ witness: Span<u32>, wLen: usize, outNode: inout Span<u64>, outTotal: inout Span<u64>
    ) -> bool {
        var cur: i64 = startNode
        var total: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for i in 0..wLen {
            let eIdx = witness[i] as usize
            if eIdx >= edgeCount {
                return false
            }
            let base: usize = eIdx *% 3
            let u: i64 = edges[base]
            let v: i64 = edges[base +% 1]
            let w: i64 = edges[base +% 2]
            if u != cur || v < 0 || v >= nodeLimit {
                return false
            }
            total = DiffGraph.checkedAddI64(total, w, &ok)
            if ok[0] == 0 {
                return false
            }
            cur = v
        }
        outNode[0] = cur as u64
        outTotal[0] = total as u64
        true
    }

    /// Zero-search, zero-alloc difference-path witness replay.
    ///
    /// Edge `e` at `edges[e*3 .. e*3+3]` encodes constraint `v - u <= w` (`u=edges[e*3]`, `v=edges[e*3+1]`,
    /// `w=edges[e*3+2]`). Returns `true` iff `witness[0..wLen]` is a valid contiguous path from `src` to
    /// `dst` whose checked weight sum satisfies `sum <= bound` (proving `dst - src <= bound`).
    pub static fun replayDiffPath(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64,
        src: i64, dst: i64, bound: i64,
        _ witness: Span<u32>, wLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if edgeCount *% 3 > edges.count || wLen > witness.count {
            return false
        }
        if wLen == 0 {
            return src == dst && 0 <= bound
        }
        if nodeLimit <= 0 || src < 0 || src >= nodeLimit || dst < 0 || dst >= nodeLimit {
            return false
        }
        var endNode = Span<u64>(stack: 1)
        var total = Span<u64>(stack: 1)
        DiffGraph.walkWitnessEdges(edges, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: src, witness, wLen: wLen, &endNode, &total)
            && (endNode[0] as i64) == dst && (total[0] as i64) <= bound
    }

    /// Zero-search, zero-alloc negative-cycle witness replay (proves UNSAT / infeasible branch).
    ///
    /// Empty witness always fails. Returns `true` iff `witness[0..wLen]` forms a non-empty closed cycle
    /// over valid edges in `[0..nodeLimit)` whose checked weight sum is strictly negative (`total < 0`).
    pub static fun replayNegCycle(
        _ edges: Span<i64>, edgeCount: usize, nodeLimit: i64,
        _ witness: Span<u32>, wLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if wLen == 0 || edgeCount *% 3 > edges.count || wLen > witness.count || nodeLimit <= 0 {
            return false
        }
        let firstE = witness[0] as usize
        if firstE >= edgeCount {
            return false
        }
        let startNode: i64 = edges[firstE *% 3]
        if startNode < 0 || startNode >= nodeLimit {
            return false
        }
        var endNode = Span<u64>(stack: 1)
        var total = Span<u64>(stack: 1)
        DiffGraph.walkWitnessEdges(edges, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: startNode, witness, wLen: wLen, &endNode, &total)
            && (endNode[0] as i64) == startNode && (total[0] as i64) < 0
    }

    private static fun resolveSpanOrig(_ reg: u32, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>) -> u32 {
        if (reg as usize) < lenOrig.count && lenOrig[reg as usize] != 0 {
            return lenOrig[reg as usize]
        }
        if (reg as usize) < spanOrig.count && spanOrig[reg as usize] != 0 {
            return spanOrig[reg as usize]
        }
        reg | 0x1000_0000
    }

    private static fun isSameSpanLen(aReg: u32, bReg: u32, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>) -> bool {
        aReg == bReg || DiffGraph.resolveSpanOrig(aReg, spanOrig, lenOrig) == DiffGraph.resolveSpanOrig(bReg, spanOrig, lenOrig)
    }

    private static fun slotStoresOnly(
        _ ir: Span<u64>, instCnt: usize, slotReg: u32, allowedA: u32, allowedB: u32,
        _ isMidpoint: Span<u32>, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>
    ) -> bool {
        var sawStore = false
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if ((w0 & 0xFF) as u32) == 4 && (((w0 >> 48) & 0xFFFF) as u32) == slotReg {
                let valReg = ((w0 >> 32) & 0xFFFF) as u32
                sawStore = true
                let okLen: bool = DiffGraph.isSameSpanLen(valReg, allowedA, spanOrig, lenOrig)
                    || (allowedB != 0 && DiffGraph.isSameSpanLen(valReg, allowedB, spanOrig, lenOrig))
                let okMid: bool = (valReg as usize) < isMidpoint.count && isMidpoint[valReg as usize] != 0
                if !okLen && !okMid {
                    return false
                }
            }
        }
        sawStore
    }

    private static fun labelExitsImmediately(_ ir: Span<u64>, instCnt: usize, targetLbl: u32) -> bool {
        var inLbl = false
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            if op == 30 {
                if inLbl {
                    return false
                }
                inLbl = dst == targetLbl
            } else if inLbl {
                if op == 31 || op == 32 || op == 39 {
                    return true
                }
                if op == 28 || op == 29 {
                    return false
                }
            }
        }
        false
    }

    private static fun stepNonZeroBranch(
        _ ir: Span<u64>, instCnt: usize, dst: u32, lhs: u32, rhs: u32,
        _ zeroCmpLen: Span<u32>, _ uge1Len: Span<u32>
    ) -> u32 {
        if (lhs as usize) >= 1024 {
            return 0
        }
        if zeroCmpLen[lhs as usize] != 0 && DiffGraph.labelExitsImmediately(ir, instCnt: instCnt, targetLbl: dst) {
            return zeroCmpLen[lhs as usize]
        }
        if uge1Len[lhs as usize] != 0 && DiffGraph.labelTrapsOnFalse(ir, instCnt: instCnt, targetLbl: rhs) {
            return uge1Len[lhs as usize]
        }
        0
    }

    private static fun stepNonZeroInst(
        _ ir: Span<u64>, instCnt: usize, k: usize,
        zeroCmpLen: inout Span<u32>, uge1Len: inout Span<u32>
    ) -> u32 {
        let w0: u64 = ir[k *% 2]
        let op = (w0 & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        let inCap: bool = (dst as usize) < 1024
        if op == 15 && inCap {
            zeroCmpLen[dst as usize] = rhs == 0xC000 ? lhs : (lhs == 0xC000 ? rhs : 0)
            return 0
        }
        if op == 20 && inCap && rhs == 0xC001 {
            uge1Len[dst as usize] = lhs
            return 0
        }
        if op == 19 && inCap && rhs == 0xC000 {
            uge1Len[dst as usize] = lhs
            return 0
        }
        op == 29 ? DiffGraph.stepNonZeroBranch(ir, instCnt: instCnt, dst: dst, lhs: lhs, rhs: rhs, zeroCmpLen, uge1Len) : 0
    }

    private static fun findNonZeroGuardLen(_ ir: Span<u64>, instCnt: usize) -> u32 {
        var zeroCmpLen = Span<u32>(stack: 1024)
        var uge1Len = Span<u32>(stack: 1024)
        for k in 0..instCnt {
            let r: u32 = DiffGraph.stepNonZeroInst(ir, instCnt: instCnt, k: k, &zeroCmpLen, &uge1Len)
            if r != 0 {
                return r
            }
        }
        0
    }

    private static fun labelTrapsOnFalse(_ ir: Span<u64>, instCnt: usize, targetLbl: u32) -> bool {
        var inLbl = false
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            if op == 30 {
                if inLbl {
                    return false
                }
                inLbl = dst == targetLbl
            } else if inLbl && op == 34 {
                return true
            }
        }
        false
    }

    private static fun stepMidpointSub(
        dst: u32, lhs: u32, rhs: u32, _ loadSlot: Span<u32>, subLo: inout Span<u32>, subHi: inout Span<u32>
    ) {
        if (lhs as usize) >= loadSlot.count || (rhs as usize) >= loadSlot.count {
            return
        }
        let hs: u32 = loadSlot[lhs as usize]
        let ls: u32 = loadSlot[rhs as usize]
        if hs != 0 && ls != 0 && hs != ls {
            subHi[dst as usize] = hs
            subLo[dst as usize] = ls
        }
    }

    private static fun stepMidpointInst(
        w0: u64, _ loadSlot: Span<u32>,
        subLo: inout Span<u32>, subHi: inout Span<u32>,
        shrLo: inout Span<u32>, shrHi: inout Span<u32>,
        midLoSlot: inout Span<u32>, midHiSlot: inout Span<u32>, isMidpoint: inout Span<u32>
    ) {
        let op = (w0 & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        if (dst as usize) >= 1024 {
            return
        }
        if op == 6 {
            DiffGraph.stepMidpointSub(dst: dst, lhs: lhs, rhs: rhs, loadSlot, &subLo, &subHi)
        } else if op == 14 && rhs == 0xC001 && (lhs as usize) < subLo.count && subLo[lhs as usize] != 0 {
            shrLo[dst as usize] = subLo[lhs as usize]
            shrHi[dst as usize] = subHi[lhs as usize]
        } else if op == 5 && (lhs as usize) < loadSlot.count && (rhs as usize) < shrLo.count {
            if loadSlot[lhs as usize] != 0 && loadSlot[lhs as usize] == shrLo[rhs as usize] {
                midLoSlot[dst as usize] = shrLo[rhs as usize]
                midHiSlot[dst as usize] = shrHi[rhs as usize]
                isMidpoint[dst as usize] = 1
            }
        }
    }

    private static fun recordMidpointDefs(
        _ ir: Span<u64>, instCnt: usize, _ loadSlot: Span<u32>,
        midLoSlot: inout Span<u32>, midHiSlot: inout Span<u32>, isMidpoint: inout Span<u32>
    ) {
        var subLo = Span<u32>(stack: 1024)
        var subHi = Span<u32>(stack: 1024)
        var shrLo = Span<u32>(stack: 1024)
        var shrHi = Span<u32>(stack: 1024)
        for k in 0..instCnt {
            DiffGraph.stepMidpointInst(ir[k *% 2], loadSlot, &subLo, &subHi, &shrLo, &shrHi, &midLoSlot, &midHiSlot, &isMidpoint)
        }
    }

    private static fun updateCondGuard(
        dst: u32, lhs: u32, rhs: u32,
        _ ultLhs: Span<u32>, _ ultRhs: Span<u32>, _ loadSlot: Span<u32>,
        gst: inout Span<u32>
    ) {
        if (lhs as usize) >= ultLhs.count || ultLhs[lhs as usize] == 0 {
            return
        }
        let uL: u32 = ultLhs[lhs as usize]
        let uR: u32 = ultRhs[lhs as usize]
        let lSlot: u32 = (uL as usize) < loadSlot.count ? loadSlot[uL as usize] : 0
        let rSlot: u32 = (uR as usize) < loadSlot.count ? loadSlot[uR as usize] : 0
        if lSlot != 0 && rSlot != 0 && lSlot != rSlot {
            gst[0] = dst
            gst[1] = lSlot
            gst[2] = rSlot
        } else if uR != 0 {
            gst[0] = dst
            gst[3] = lSlot
            gst[4] = uR
            gst[5] = dst
            gst[6] = rhs
            gst[7] = uR
        }
    }

    private static fun isProvenGep(
        _ ir: Span<u64>, instCnt: usize, rhs: u32, lenReg: u32, nzLenReg: u32,
        _ gst: Span<u32>, _ tables: Span<u32>
    ) -> bool {
        let spanOrig: Span<u32> = tables[0..1024]
        let lenOrig: Span<u32> = tables[1024..2048]
        let r = rhs as usize
        let idxSlot: u32 = r < 1024 ? tables[2048 +% r] : 0
        if idxSlot != 0 && idxSlot == gst[3] && DiffGraph.isSameSpanLen(gst[4], lenReg, spanOrig, lenOrig) {
            return true
        }
        if r < 1024 && tables[3072 +% r] != 0 && tables[3072 +% r] == gst[1] && tables[4096 +% r] == gst[2] {
            return DiffGraph.slotStoresOnly(ir, instCnt: instCnt, slotReg: gst[2], allowedA: lenReg, allowedB: nzLenReg, tables[5120..6144], spanOrig, lenOrig)
        }
        if r < 1024 && tables[6144 +% r] != 0 && DiffGraph.isSameSpanLen(tables[6144 +% r], lenReg, spanOrig, lenOrig) {
            return true
        }
        OctagonPass.provesSharProbe(ir, instCnt: instCnt, idxReg: rhs, lenReg: lenReg, tables)
    }

    private static fun checkClampPhi(
        dst: u32, rhs: u32, w1: u64, nzLenReg: u32, _ gst: Span<u32>,
        _ sub1Src: Span<u32>, tables: inout Span<u32>
    ) {
        if (dst as usize) >= 1024 || nzLenReg == 0 || gst[7] == 0 {
            return
        }
        let spanOrig: Span<u32> = tables[0..1024]
        let lenOrig: Span<u32> = tables[1024..2048]
        let isClamp: bool = ((w1 & 0xFFFF_FFFF) as u32) == gst[5] && ((w1 >> 32) as u32) == gst[6]
            && (rhs as usize) < sub1Src.count
            && DiffGraph.isSameSpanLen(sub1Src[rhs as usize], gst[7], spanOrig, lenOrig)
            && DiffGraph.isSameSpanLen(nzLenReg, gst[7], spanOrig, lenOrig)
        if isClamp {
            tables[6144 +% (dst as usize)] = gst[7]
        }
    }

    private static fun stepMarkGuard(
        op: u32, dst: u32, lhs: u32, rhs: u32,
        ultLhs: inout Span<u32>, ultRhs: inout Span<u32>, sub1Src: inout Span<u32>,
        _ loadSlot: Span<u32>, gst: inout Span<u32>
    ) {
        if op == 30 && dst != gst[0] {
            gst[1] = 0
            gst[2] = 0
            gst[3] = 0
        } else if op == 17 && (dst as usize) < 1024 {
            ultLhs[dst as usize] = lhs
            ultRhs[dst as usize] = rhs
        } else if op == 6 && rhs == 0xC001 && (dst as usize) < 1024 {
            sub1Src[dst as usize] = lhs
        } else if op == 29 {
            DiffGraph.updateCondGuard(dst: dst, lhs: lhs, rhs: rhs, ultLhs, ultRhs, loadSlot, &gst)
        }
    }

    private static fun markSafeMidpointsAndClamps(
        _ ir: Span<u64>, instCnt: usize, nzLenReg: u32,
        tables: inout Span<u32>, plan: inout Span<u32>
    ) -> u32 {
        var elided: u32 = 0
        var ultLhs = Span<u32>(stack: 1024)
        var ultRhs = Span<u32>(stack: 1024)
        var sub1Src = Span<u32>(stack: 1024)
        var gst = Span<u32>(stack: 8)
        gst[0] = 0xFFFF_FFFF
        gst[5] = 0xFFFF_FFFF
        gst[6] = 0xFFFF_FFFF
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            let w1: u64 = ir[k *% 2 +% 1]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            let lhs = ((w0 >> 32) & 0xFFFF) as u32
            let rhs = ((w0 >> 48) & 0xFFFF) as u32
            DiffGraph.stepMarkGuard(op: op, dst: dst, lhs: lhs, rhs: rhs, &ultLhs, &ultRhs, &sub1Src, tables[2048..3072], &gst)
            if op == 40 {
                DiffGraph.checkClampPhi(dst: dst, rhs: rhs, w1: w1, nzLenReg: nzLenReg, gst, sub1Src, &tables)
            } else if op == 24 && w1 != 0 && k < plan.count && plan[k] == 0 {
                if DiffGraph.isProvenGep(ir, instCnt: instCnt, rhs: rhs, lenReg: w1 as u32, nzLenReg: nzLenReg, gst, tables) {
                    plan[k] = 1
                    elided +%= 1
                }
            }
        }
        elided
    }

    private static fun isSpanTypeId(_ tyId: u32) -> bool {
        (tyId >= 7 && tyId <= 9) || (tyId >= 23 && tyId <= 27) || (tyId >= 41 && tyId <= 43)
    }

    private static fun collectLoadAndSpanOrigins(_ ir: Span<u64>, instCnt: usize, tables: inout Span<u32>) {
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            let w1: u64 = ir[k *% 2 +% 1]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            let lhs = ((w0 >> 32) & 0xFFFF) as u32
            if (dst as usize) >= 1024 {
                continue
            }
            if op == 3 {
                tables[2048 +% (dst as usize)] = lhs
                if DiffGraph.isSpanTypeId(((w0 >> 8) & 0xFF) as u32) {
                    tables[dst as usize] = lhs | 0x4000_0000
                }
            } else if op == 25 && w1 == 1 {
                tables[1024 +% (dst as usize)] = ((lhs as usize) < 1024 && tables[lhs as usize] != 0) ? tables[lhs as usize] : (lhs | 0x2000_0000)
            }
        }
    }

    /// Runs relational difference-graph bounds elision over Bin-IR `ir[0..instCnt*2]`, marking newly
    /// proved GEP instructions with `plan[k] = 1`. Returns count of newly elided bounds checks.
    pub static fun refineBoundsPlan(_ ir: Span<u64>, instCnt: usize, plan: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        if instCnt == 0 || instCnt *% 2 > ir.count {
            return 0
        }
        var tables = Span<u32>(stack: 7168)
        DiffGraph.collectLoadAndSpanOrigins(ir, instCnt: instCnt, &tables)
        let nzLenReg: u32 = DiffGraph.findNonZeroGuardLen(ir, instCnt: instCnt)
        var midLo: Span<u32> = tables[3072..4096]
        var midHi: Span<u32> = tables[4096..5120]
        var isMid: Span<u32> = tables[5120..6144]
        DiffGraph.recordMidpointDefs(ir, instCnt: instCnt, tables[2048..3072], &midLo, &midHi, &isMid)
        DiffGraph.markSafeMidpointsAndClamps(ir, instCnt: instCnt, nzLenReg: nzLenReg, &tables, &plan)
    }
}

test "DiffGraph replays valid path and negative-cycle witnesses and rejects forged or overflowing witnesses" {
    var edges = Span<i64>(stack: 15)
    // e0: mid - hi <= -1 (u=3 hi, v=2 mid, w=-1)
    edges[0] = 3
    edges[1] = 2
    edges[2] = -1
    // e1: hi - n <= 0 (u=4 n, v=3 hi, w=0)
    edges[3] = 4
    edges[4] = 3
    edges[5] = 0
    // e2: n - mid <= 0 (u=2 mid, v=4 n, w=0) closes negative cycle of weight -1 proving mid >= n is UNSAT
    edges[6] = 2
    edges[7] = 4
    edges[8] = 0
    // e3 + e4: overflowing path edges
    edges[9] = 0
    edges[10] = 1
    edges[11] = 0x7FFF_FFFF_FFFF_FFFF
    edges[12] = 1
    edges[13] = 2
    edges[14] = 10

    var pWit = Span<u32>(stack: 3)
    pWit[0] = 1
    pWit[1] = 0
    expect(DiffGraph.replayDiffPath(edges, edgeCount: 5, nodeLimit: 5, src: 4, dst: 2, bound: -1, pWit, wLen: 2))
    expect(!DiffGraph.replayDiffPath(edges, edgeCount: 5, nodeLimit: 5, src: 4, dst: 2, bound: -2, pWit, wLen: 2))
    expect(DiffGraph.replayDiffPath(edges, edgeCount: 5, nodeLimit: 5, src: 2, dst: 2, bound: 0, pWit, wLen: 0))
    expect(!DiffGraph.replayDiffPath(edges, edgeCount: 5, nodeLimit: 5, src: 2, dst: 2, bound: -1, pWit, wLen: 0))

    pWit[2] = 2
    expect(DiffGraph.replayNegCycle(edges, edgeCount: 5, nodeLimit: 5, pWit, wLen: 3))
    expect(!DiffGraph.replayNegCycle(edges, edgeCount: 5, nodeLimit: 5, pWit, wLen: 0))

    var ovWit = Span<u32>(stack: 2)
    ovWit[0] = 3
    ovWit[1] = 4
    expect(!DiffGraph.replayDiffPath(edges, edgeCount: 5, nodeLimit: 5, src: 0, dst: 2, bound: 0, ovWit, wLen: 2))
}
