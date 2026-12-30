/// Wave 111 (`t1202` / `W111-C`): High-Capacity `CfgDomGraph`, `CallGraph`, `SelfHostGraph`, & `SemPipeline` Tests (0 Leaks).
proven mod compiler.tests.t_w111_graph_pipeline_caps

use compiler.graph.call_graph
use compiler.graph.cfg_dom
use compiler.graph.scc
use compiler.semir.inst
use compiler.semir.pipeline
use compiler.semir.types

private fun addEdge(_ eSrc: inout Span<u32>, _ eDst: inout Span<u32>, ec: inout Span<usize>, _ s: u32, _ d: u32) {
    let i: usize = ec[0]
    eSrc[i] = s
    eDst[i] = d
    ec[0] = i +% 1
}

suite "W111-C: High-Scale CfgDomGraph (200 Blks), Tarjan/KahnFast (512 Nodes), CallGraph (512 Fns), & SemPipeline (5,000 Fns)" {
    test "1. CfgDomGraph computes RPO, CHK idom, frontiers & natural loops on a 200-block diamond-loop CFG (0 leaks)" {
        expect(CfgDomGraph.maxBlocks() == 40_000_000 && CallGraph.maxNodes() == 40_000_000 && SelfHostGraph.maxNodes() == 1_000_000_000)

        let nB: usize = 200
        var eSrc = Span<u32>.allocate(count: 400)
        var eDst = Span<u32>.allocate(count: 400)
        var ec = Span<usize>(stack: 1)
        for d in 0..49 {
            let h = (d *% 3) as u32
            addEdge(&eSrc, &eDst, &ec, h, h +% 1)
            addEdge(&eSrc, &eDst, &ec, h, h +% 2)
            addEdge(&eSrc, &eDst, &ec, h +% 1, h +% 3)
            addEdge(&eSrc, &eDst, &ec, h +% 2, h +% 3)
        }
        addEdge(&eSrc, &eDst, &ec, 147, 0)
        for k in 147..199 { addEdge(&eSrc, &eDst, &ec, k as u32, (k +% 1) as u32) }

        var sOff = Span<u32>.allocate(count: nB +% 1)
        var sTgt = Span<u32>.allocate(count: ec[0])
        var pOff = Span<u32>.allocate(count: nB +% 1)
        var pTgt = Span<u32>.allocate(count: ec[0])
        var wp = Span<u32>.allocate(count: nB)
        var rpo = Span<u32>.allocate(count: nB)
        var rpos = Span<u32>.allocate(count: nB)
        var wn = Span<u32>.allocate(count: nB)
        var we = Span<u32>.allocate(count: nB)
        var vis = Span<u8>.allocate(count: nB)
        var po = Span<u32>.allocate(count: nB)
        var idom = Span<u32>.allocate(count: nB)
        var dfOff = Span<u32>.allocate(count: nB +% 1)
        var dfN = Span<u32>.allocate(count: 512)
        var lm = Span<u32>.allocate(count: nB)
        var hdrs = Span<u8>.allocate(count: nB)
        var beS = Span<u32>.allocate(count: 16)
        var beH = Span<u32>.allocate(count: 16)
        var inL = Span<u8>.allocate(count: nB)
        defer {
            eSrc.deallocate()
            eDst.deallocate()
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
            dfOff.deallocate()
            dfN.deallocate()
            lm.deallocate()
            hdrs.deallocate()
            beS.deallocate()
            beH.deallocate()
            inL.deallocate()
        }

        expect(CfgDomGraph.buildCsr(blockCount: nB, eSrc, eDst, edgeCount: ec[0], &sOff, &sTgt, &wp) == ec[0])
        expect(CfgDomGraph.buildPredecessors(blockCount: nB, sOff, sTgt, &pOff, &pTgt, &wp) == ec[0])
        let rc: usize = CfgDomGraph.computeRpo(blockCount: nB, entry: 0, sOff, sTgt, &rpo, &rpos, &wn, &we, &vis, &po)
        let it: usize = CfgDomGraph.computeIdom(blockCount: nB, reachCount: rc, pOff, pTgt, rpo, rpos, &idom)
        expect(rc == 200 && it >= 1 && idom[147] == 144 && idom[199] == 198 && CfgDomGraph.verifyDomInvariants(entry: 0, blockCount: nB, reachCount: rc, rpo, idom))
        expect(CfgDomGraph.computeDomFrontiers(blockCount: nB, pOff, pTgt, idom, &dfOff, &dfN, &lm, &wp) >= 98)
        expect(CfgDomGraph.detectNaturalLoops(blockCount: nB, sOff, sTgt, idom, &hdrs, &beS, &beH) == 1 && hdrs[0] == 1)
        expect(CfgDomGraph.collectNaturalLoopBody(header: 0, latch: 147, blockCount: nB, pOff, pTgt, &inL, &wn) == 148)
    }

    test "2. Tarjan/KahnFast (512 nodes), CallGraph (512 fns), & SemPipeline (5,000-fn module + 256-inst IR) pass with 0 leaks" {
        let nV: usize = 512
        var eSrc = Span<u32>.allocate(count: 600)
        var eDst = Span<u32>.allocate(count: 600)
        var offs = Span<u32>.allocate(count: nV +% 1)
        var tgts = Span<u32>.allocate(count: 600)
        var wpos = Span<u32>.allocate(count: nV)
        var indeg = Span<u32>.allocate(count: nV)
        var q = Span<u32>.allocate(count: nV)
        var ord = Span<u32>.allocate(count: nV)
        defer {
            eSrc.deallocate()
            eDst.deallocate()
            offs.deallocate()
            tgts.deallocate()
            wpos.deallocate()
            indeg.deallocate()
            q.deallocate()
            ord.deallocate()
        }

        for i in 0..511 {
            eSrc[i] = i as u32
            eDst[i] = (i +% 1) as u32
        }
        expect(CallGraph.buildCsr(nodeCount: nV, eSrc, eDst, edgeCount: 511, &offs, &tgts, &wpos) == 511)
        let sorted: usize = SelfHostGraph.kahnTopoSortFast(nodeCount2: nV, offs, tgts, &indeg, &q, &ord)
        expect(sorted == 512 && ord[0] == 0 && ord[511] == 511)

        eSrc[511] = 501
        eDst[511] = 500
        expect(CallGraph.buildCsr(nodeCount: nV, eSrc, eDst, edgeCount: 512, &offs, &tgts, &wpos) == 512)
        var loc = Span<u32>.allocate(count: nV)
        var scc = Span<u32>.allocate(count: nV)
        var eff = Span<u32>.allocate(count: nV)
        var work = Span<u32>.allocate(count: nV *% 2 +% 2)
        var disc = Span<u32>.allocate(count: nV)
        var low = Span<u32>.allocate(count: nV)
        var stk = Span<u32>.allocate(count: nV)
        var onS = Span<u8>.allocate(count: nV)
        defer {
            loc.deallocate()
            scc.deallocate()
            eff.deallocate()
            work.deallocate()
            disc.deallocate()
            low.deallocate()
            stk.deallocate()
            onS.deallocate()
        }
        loc[0] = CallGraph.effConstantTime()
        loc[511] = CallGraph.effAlloc()
        let nScc: usize = CallGraph.propagateEffects(nodeCount: nV, offs, tgts, loc, &scc, &eff, &work, &disc, &low, &stk, &onS)
        expect(nScc == 511 && scc[500] == scc[501] && CallGraph.hasRecursion(eff, node: 500) && CallGraph.hasEffect(eff, node: 0, mask: CallGraph.effAlloc()))
        expect(CallGraph.canReach(nodeCount: nV, offs, tgts, src: 0, dst: 511, &onS, &disc))

        expect(SemPipeline.maxInsts() == 65_535 && SemPipeline.maxBlocks() == 4_096 && SemPipeline.maxModuleFns() == 16_384)
        let bigFns: usize = 5_000
        var rp = Span<u32>.allocate(count: bigFns +% 1)
        var ci = Span<u32>.allocate(count: bigFns)
        var decl = Span<u64>.allocate(count: bigFns)
        var dir = Span<u64>.allocate(count: bigFns)
        defer {
            rp.deallocate()
            ci.deallocate()
            decl.deallocate()
            dir.deallocate()
        }
        for f in 0..(bigFns -% 1) {
            rp[f] = f as u32
            ci[f] = (f +% 1) as u32
        }
        rp[bigFns -% 1] = (bigFns -% 1) as u32
        rp[bigFns] = (bigFns -% 1) as u32
        decl[0] = 1
        dir[bigFns -% 1] = 16
        expect(SemPipeline.auditModuleEffects(fnCount: bigFns, rp, ci, decl, dir) != 0)

        var words = Span<u64>.allocate(count: 600)
        defer { words.deallocate() }
        var cnt = Span<u32>(stack: 1)
        let c0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
        var prev: u32 = c0
        for _ in 0..254 {
            prev = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: prev, arg1: c0)
        }
        let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: prev, arg1: 0)
        var stats = Span<u32>(stack: 8)
        expect(SemPipeline.runOnWords(&words, nInst: 256, retQual: 0, nameHash: 99, &stats) == 0 && stats[3] > 0)
    }
}
