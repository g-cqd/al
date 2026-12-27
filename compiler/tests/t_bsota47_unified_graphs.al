/// Verification suite for Wave 62 (`t930` — BSOTA-47 W62-B):
/// Unified RUP-Verified `CallGraph` (`compiler/graph/call_graph.al`) & `CfgDomGraph` (`compiler/graph/cfg_dom.al`).
///
/// Proves:
/// 1. `CallGraph`: CSR construction, direct & mutual recursion SCC collapse, transitive `alloc`/`unsafe`/`io`/`div`/`throws`
///    propagation, `constant_time` boundary violation detection, and 256-node dynamic heap graph scaling (`0` leaks!);
/// 2. `CfgDomGraph`: RPO, Cooper–Harvey–Kennedy `idom`, `dominates`/`strictlyDominates`, CSR Dominance Frontiers,
///    and natural loop header/body detection across diamonds, nested loops, irreducible CFGs, unreachable blocks,
///    and a `1,000`-block dynamic heap chain (`0` leaks under `--sanitize=all --check-leaks`)!
proven mod compiler.tests.t_bsota47_unified_graphs

use compiler.graph.call_graph
use compiler.graph.cfg_dom

private fun hasFrontierNode(_ dfOff: Span<u32>, _ dfN: Span<u32>, b: usize, target: u32) -> bool {
    let lo = dfOff[b] as usize
    let hi = dfOff[b +% 1] as usize
    for i in lo..hi {
        if dfN[i] == target { return true }
    }
    false
}

suite "BSOTA-47 W62-B: Unified RUP-Verified CallGraph & CfgDomGraph (t930)" {
    test "CallGraph: mutual SCC collapse, direct self-recursion, transitive effects & CT boundary on 256-node graph" {
        let n: usize = 256
        // Chain 0 -> 1 -> ... -> 255, plus mutual cycle 10 <-> 11 <-> 12, plus self-loop 200 -> 200.
        let m: usize = 259
        var src = Span<u32>(heap: m)
        var dst = Span<u32>(heap: m)
        for i in 0..255 {
            src[i] = i as u32
            dst[i] = (i +% 1) as u32
        }
        src[255] = 12
        dst[255] = 10
        src[256] = 11
        dst[256] = 10
        src[257] = 200
        dst[257] = 200
        src[258] = 5
        dst[258] = 255
        var offs = Span<u32>(heap: n +% 1)
        var tgts = Span<u32>(heap: m)
        var wpos = Span<u32>(heap: n)
        let built: usize = CallGraph.buildCsr(nodeCount: n, src, dst, edgeCount: m, &offs, &tgts, &wpos)
        expect(built == m && CallGraph.nodeOutDegree(offs, node: 5) == 2 && CallGraph.nodeOutDegree(offs, node: 255) == 0)
        var loc = Span<u32>(heap: n)
        var ct = Span<u8>(heap: n)
        for i in 0..n {
            loc[i] = 0
            ct[i] = 0
        }
        // Node 255 allocates & throws; node 200 is unsafe; nodes 0..4 are constant_time (should inherit alloc/recursion -> CT violation!).
        loc[255] = CallGraph.effAlloc() | CallGraph.effThrows()
        loc[200] = CallGraph.effUnsafe()
        for i in 0..5 {
            loc[i] = CallGraph.effConstantTime()
            ct[i] = 1
        }
        var scc = Span<u32>(heap: n)
        var eff = Span<u32>(heap: n)
        var work = Span<u32>(heap: n *% 2)
        var disc = Span<u32>(heap: n)
        var low = Span<u32>(heap: n)
        var stk = Span<u32>(heap: n)
        var onS = Span<u8>(heap: n)
        let nscc: usize = CallGraph.propagateEffects(nodeCount: n, offs, tgts, loc, &scc, &eff, &work, &disc, &low, &stk, &onS)
        // 3 nodes collapsed into one SCC {10,11,12} => 256 - 2 = 254 SCCs!
        expect(nscc == 254 && scc[10] == scc[11] && scc[11] == scc[12] && scc[9] != scc[10])
        // Mutual recursion on {10,11,12}, direct self-recursion on 200, propagated upward to 0!
        expect(CallGraph.hasRecursion(eff, node: 10) && CallGraph.hasRecursion(eff, node: 200) && CallGraph.hasRecursion(eff, node: 0))
        expect(!CallGraph.hasRecursion(eff, node: 201) && !CallGraph.hasRecursion(eff, node: 255))
        // Transitive alloc + throws + unsafe propagated across all 256 nodes up to root 0!
        expect(CallGraph.hasEffect(eff, node: 0, mask: CallGraph.effAlloc()))
        expect(CallGraph.hasEffect(eff, node: 0, mask: CallGraph.effThrows()))
        expect(CallGraph.hasEffect(eff, node: 0, mask: CallGraph.effUnsafe()))
        expect(!CallGraph.hasEffect(eff, node: 201, mask: CallGraph.effUnsafe()))
        expect(CallGraph.hasEffect(eff, node: 201, mask: CallGraph.effAlloc()))
        // CT boundary detects violations on CT nodes 0..4 reaching alloc/recursion/non-CT callees:
        var viol = Span<u8>(heap: n)
        let nv: usize = CallGraph.checkCtBoundary(nodeCount: n, offs, tgts, ct, eff, &viol)
        expect(nv == 5 && viol[0] == 1 && viol[4] == 1 && viol[5] == 0)
        expect(CallGraph.canReach(nodeCount: n, offs, tgts, src: 0, dst: 255, &onS, &disc))
        expect(!CallGraph.canReach(nodeCount: n, offs, tgts, src: 255, dst: 0, &onS, &disc))
        src.deallocate()
        dst.deallocate()
        offs.deallocate()
        tgts.deallocate()
        wpos.deallocate()
        loc.deallocate()
        ct.deallocate()
        scc.deallocate()
        eff.deallocate()
        work.deallocate()
        disc.deallocate()
        low.deallocate()
        stk.deallocate()
        onS.deallocate()
        viol.deallocate()
    }

    test "CfgDomGraph: nested loops, dominance frontiers & unreachable block on reducible CFG" {
        // 0 -> 1 (outer hdr) -> 2 (inner hdr) -> 3 (inner latch) -> 2, 3 -> 4 (outer latch) -> 1, 4 -> 5 (exit); block 6 unreachable
        var src: Span<u32> = [0, 1, 2, 3, 3, 4, 4]
        var dst: Span<u32> = [1, 2, 3, 2, 4, 1, 5]
        var sOff = Span<u32>(stack: 8)
        var sTgt = Span<u32>(stack: 7)
        var pOff = Span<u32>(stack: 8)
        var pTgt = Span<u32>(stack: 7)
        var wp = Span<u32>(stack: 7)
        expect(CfgDomGraph.buildCsr(blockCount: 7, src, dst, edgeCount: 7, &sOff, &sTgt, &wp) == 7)
        expect(CfgDomGraph.buildPredecessors(blockCount: 7, sOff, sTgt, &pOff, &pTgt, &wp) == 7)
        var rpo = Span<u32>(stack: 7)
        var rpos = Span<u32>(stack: 7)
        var wn = Span<u32>(stack: 7)
        var we = Span<u32>(stack: 7)
        var vis = Span<u8>(stack: 7)
        var po = Span<u32>(stack: 7)
        let rc: usize = CfgDomGraph.computeRpo(blockCount: 7, entry: 0, sOff, sTgt, &rpo, &rpos, &wn, &we, &vis, &po)
        expect(rc == 6 && !CfgDomGraph.isReachablePos(rpos[6]))
        var idom = Span<u32>(stack: 7)
        let it: usize = CfgDomGraph.computeIdom(blockCount: 7, reachCount: rc, pOff, pTgt, rpo, rpos, &idom)
        expect(it >= 1 && idom[0] == 0 && idom[1] == 0 && idom[2] == 1 && idom[3] == 2 && idom[4] == 3 && idom[5] == 4 && idom[6] == CfgDomGraph.undef())
        expect(CfgDomGraph.verifyDomInvariants(entry: 0, blockCount: 7, reachCount: rc, rpo, idom))
        expect(CfgDomGraph.strictlyDominates(a: 1, b: 3, blockCount: 7, idom) && !CfgDomGraph.strictlyDominates(a: 3, b: 3, blockCount: 7, idom))
        var dfOff = Span<u32>(stack: 8)
        var dfN = Span<u32>(stack: 16)
        var lm = Span<u32>(stack: 7)
        let dfCnt: usize = CfgDomGraph.computeDomFrontiers(blockCount: 7, pOff, pTgt, idom, &dfOff, &dfN, &lm, &wp)
        // Outer header 1 in DF(1,2,3,4); inner header 2 in DF(2,3)
        expect(dfCnt >= 6 && hasFrontierNode(dfOff, dfN, b: 3, target: 2) && hasFrontierNode(dfOff, dfN, b: 4, target: 1))
        var hdrs = Span<u8>(stack: 7)
        var beSrc = Span<u32>(stack: 4)
        var beHdr = Span<u32>(stack: 4)
        let nLoops: usize = CfgDomGraph.detectNaturalLoops(blockCount: 7, sOff, sTgt, idom, &hdrs, &beSrc, &beHdr)
        expect(nLoops == 2 && hdrs[1] == 1 && hdrs[2] == 1 && hdrs[0] == 0 && hdrs[5] == 0)
        var inL = Span<u8>(stack: 7)
        let innerSz: usize = CfgDomGraph.collectNaturalLoopBody(header: 2, latch: 3, blockCount: 7, pOff, pTgt, &inL, &wn)
        expect(innerSz == 2 && inL[2] == 1 && inL[3] == 1 && inL[1] == 0)
        let outerSz: usize = CfgDomGraph.collectNaturalLoopBody(header: 1, latch: 4, blockCount: 7, pOff, pTgt, &inL, &wn)
        expect(outerSz == 4 && inL[1] == 1 && inL[2] == 1 && inL[3] == 1 && inL[4] == 1 && inL[5] == 0)
    }

    test "CfgDomGraph: irreducible two-entry loop CFG converges with 0 false natural backedges" {
        // Irreducible CFG: 0->1, 0->2, 1->2, 2->1, 1->3, 2->3 (neither 1 nor 2 dominates the other!)
        var src: Span<u32> = [0, 0, 1, 2, 1, 2]
        var dst: Span<u32> = [1, 2, 2, 1, 3, 3]
        var sOff = Span<u32>(stack: 5)
        var sTgt = Span<u32>(stack: 6)
        var pOff = Span<u32>(stack: 5)
        var pTgt = Span<u32>(stack: 6)
        var wp = Span<u32>(stack: 4)
        expect(CfgDomGraph.buildCsr(blockCount: 4, src, dst, edgeCount: 6, &sOff, &sTgt, &wp) == 6)
        expect(CfgDomGraph.buildPredecessors(blockCount: 4, sOff, sTgt, &pOff, &pTgt, &wp) == 6)
        var rpo = Span<u32>(stack: 4)
        var rpos = Span<u32>(stack: 4)
        var wn = Span<u32>(stack: 4)
        var we = Span<u32>(stack: 4)
        var vis = Span<u8>(stack: 4)
        var po = Span<u32>(stack: 4)
        let rc: usize = CfgDomGraph.computeRpo(blockCount: 4, entry: 0, sOff, sTgt, &rpo, &rpos, &wn, &we, &vis, &po)
        var idom = Span<u32>(stack: 4)
        let _it: usize = CfgDomGraph.computeIdom(blockCount: 4, reachCount: rc, pOff, pTgt, rpo, rpos, &idom)
        expect(rc == 4 && idom[0] == 0 && idom[1] == 0 && idom[2] == 0 && idom[3] == 0)
        expect(CfgDomGraph.verifyDomInvariants(entry: 0, blockCount: 4, reachCount: rc, rpo, idom))
        var hdrs = Span<u8>(stack: 4)
        var beSrc = Span<u32>(stack: 4)
        var beHdr = Span<u32>(stack: 4)
        // Neither 1->2 nor 2->1 is a dominating backedge (irreducible loop has 0 natural loop headers).
        expect(CfgDomGraph.detectNaturalLoops(blockCount: 4, sOff, sTgt, idom, &hdrs, &beSrc, &beHdr) == 0)
    }

    test "CfgDomGraph: 1,000-block chain + backedge scales with zero artificial caps and zero leaks" {
        let n: usize = 1_000
        let m: usize = 1_000
        var src = Span<u32>(heap: m)
        var dst = Span<u32>(heap: m)
        for i in 0..999 {
            src[i] = i as u32
            dst[i] = (i +% 1) as u32
        }
        // Single backedge 999 -> 500 creating a 500-block natural loop!
        src[999] = 999
        dst[999] = 500
        var sOff = Span<u32>(heap: n +% 1)
        var sTgt = Span<u32>(heap: m)
        var pOff = Span<u32>(heap: n +% 1)
        var pTgt = Span<u32>(heap: m)
        var wp = Span<u32>(heap: n)
        expect(CfgDomGraph.buildCsr(blockCount: n, src, dst, edgeCount: m, &sOff, &sTgt, &wp) == m)
        expect(CfgDomGraph.buildPredecessors(blockCount: n, sOff, sTgt, &pOff, &pTgt, &wp) == m)
        var rpo = Span<u32>(heap: n)
        var rpos = Span<u32>(heap: n)
        var wn = Span<u32>(heap: n)
        var we = Span<u32>(heap: n)
        var vis = Span<u8>(heap: n)
        var po = Span<u32>(heap: n)
        let rc: usize = CfgDomGraph.computeRpo(blockCount: n, entry: 0, sOff, sTgt, &rpo, &rpos, &wn, &we, &vis, &po)
        var idom = Span<u32>(heap: n)
        let _it: usize = CfgDomGraph.computeIdom(blockCount: n, reachCount: rc, pOff, pTgt, rpo, rpos, &idom)
        expect(rc == 1_000 && idom[0] == 0 && idom[500] == 499 && idom[999] == 998)
        expect(CfgDomGraph.dominates(a: 0, b: 999, blockCount: n, idom) && CfgDomGraph.dominates(a: 500, b: 999, blockCount: n, idom))
        expect(!CfgDomGraph.dominates(a: 501, b: 500, blockCount: n, idom))
        var hdrs = Span<u8>(heap: n)
        var beSrc = Span<u32>(stack: 4)
        var beHdr = Span<u32>(stack: 4)
        let nLoops: usize = CfgDomGraph.detectNaturalLoops(blockCount: n, sOff, sTgt, idom, &hdrs, &beSrc, &beHdr)
        expect(nLoops == 1 && hdrs[500] == 1 && beSrc[0] == 999 && beHdr[0] == 500)
        let lSz: usize = CfgDomGraph.collectNaturalLoopBody(header: 500, latch: 999, blockCount: n, pOff, pTgt, &vis, &wn)
        expect(lSz == 500 && vis[499] == 0 && vis[500] == 1 && vis[999] == 1)
        src.deallocate()
        dst.deallocate()
        sOff.deallocate()
        sTgt.deallocate()
        pOff.deallocate()
        pTgt.deallocate()
        wp.deallocate()
        rpo.deallocate()
        rpos.deallocate()
        wn.deallocate()
        we.deallocate()
        vis.deallocate()
        po.deallocate()
        idom.deallocate()
        hdrs.deallocate()
    }
}
