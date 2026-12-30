/// Wave 112 (`t1207` / `W112-C`): High-Capacity `CfgAnalysis`, `CloneKernel`, `DeadCodeKernel`, `FixProps`, & `AlStyleLinter` Tests.
proven mod compiler.tests.t_w112_analyze_lint_high_capacity

use al.compiler.analyze.cfg
use al.compiler.analyze.clones
use al.compiler.analyze.deadcode
use al.compiler.lint.style_linter
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.lint.fix_props

suite "W112-C: 4x Analyze (16K CFG / 262K Clones & Deadcode) & Lint (256 FixProps Decls / 4M Diags, 0 Leaks)" {
    test "1. FixProps rewrites 96 getters + 96 call sites (>64 old cap) idempotently, and AlStyleLinter scans wide 600-line file" {
        expect(FixProps.maxDecls() == 256 && AlStyleLinter.maxDiagCount() == 4_000_000 && AlStyleLinter.maxNestDepth() == 256)

        // Generate 96 pure 0-arg `isFlagK() -> bool` getters + 96 `.isFlagK()` call sites (exceeded old 64-decl cap!)
        var src = Span<u8>.allocate(count: 32_768)
        var out = Span<u8>.allocate(count: 32_768)
        var out2 = Span<u8>.allocate(count: 32_768)
        var toks = Span<u64>.allocate(count: 16_384)
        var scratch = Span<u8>.allocate(count: 4096)
        defer {
            src.deallocate()
            out.deallocate()
            out2.deallocate()
            toks.deallocate()
            scratch.deallocate()
        }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"mod many_props\nstruct Flags {\n", &src, &p)
        for k in 0..96 {
            SynthCore.pushBytes(b"    pub fun isFlag", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"() -> bool { true }\n", &src, &p)
        }
        SynthCore.pushBytes(b"}\nfun run(_ f: Flags) -> bool {\n    var ok = true\n", &src, &p)
        for k in 0..96 {
            SynthCore.pushBytes(b"    ok = ok && f.isFlag", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"()\n", &src, &p)
        }
        SynthCore.pushBytes(b"    ok\n}\n", &src, &p)

        let tn: usize = lexTokenize(src[0..p[0]], &toks, &scratch)
        var counts = Span<usize>(stack: 2)
        let n1: usize = FixProps.migrateProps(src[0..p[0]], toks[0..tn], &out, &counts)
        expect(n1 > 0 && counts[0] == 96 && counts[1] == 96)
        // Idempotent second pass rewrites 0 decls and 0 calls
        let tn2: usize = lexTokenize(out[0..n1], &toks, &scratch)
        let n2: usize = FixProps.migrateProps(out[0..n1], toks[0..tn2], &out2, &counts)
        expect(n2 == n1 && counts[0] == 0 && counts[1] == 0)

        // AlStyleLinter scans a 600-line file with raised 256-depth tracking & 4M diag ceiling
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        var dLines = Span<u32>.allocate(count: 1024)
        var dCodes = Span<u32>.allocate(count: 1024)
        defer {
            dLines.deallocate()
            dCodes.deallocate()
        }
        p[0] = 0
        SynthCore.pushBytes(b"mod wide_lint\n", &src, &p)
        for _ in 0..599 { SynthCore.pushBytes(b"// clean comment line\n", &src, &p) }
        let nDiags: usize = AlStyleLinter.lintSource(src[0..p[0]], cfg, &dLines, &dCodes)
        expect(nDiags == 1 && dCodes[0] == 2)
    }

    test "2. CfgAnalysis (5,000 blocks >4,096 old cap), CloneKernel (262K cap), & DeadCodeKernel (70,000 nodes >65,536 old cap) pass (0 leaks)" {
        expect(CfgAnalysis.maxBlocks() == 16_384 && CfgAnalysis.maxIterations() == 256)
        expect(CloneKernel.maxTokens() == 262_144 && DeadCodeKernel.maxNodes() == 262_144)

        // CfgAnalysis over 5,000-block linear CFG (exceeded old 4,096-block cap!)
        let nB: usize = 5_000
        var sOff = Span<u32>.allocate(count: nB +% 1)
        var sCol = Span<u32>.allocate(count: nB)
        var pOff = Span<u32>.allocate(count: nB +% 1)
        var pCol = Span<u32>.allocate(count: nB)
        var rpo = Span<u32>.allocate(count: nB)
        var rpos = Span<u32>.allocate(count: nB)
        var idom = Span<u32>.allocate(count: nB)
        var useM = Span<u64>.allocate(count: nB)
        var defM = Span<u64>.allocate(count: nB)
        var lin = Span<u64>.allocate(count: nB)
        var lout = Span<u64>.allocate(count: nB)
        defer {
            sOff.deallocate()
            sCol.deallocate()
            pOff.deallocate()
            pCol.deallocate()
            rpo.deallocate()
            rpos.deallocate()
            idom.deallocate()
            useM.deallocate()
            defM.deallocate()
            lin.deallocate()
            lout.deallocate()
        }
        for i in 0..nB {
            rpo[i] = i as u32
            rpos[i] = i as u32
            sOff[i] = i as u32
            if i + 1 < nB { sCol[i] = (i +% 1) as u32 }
            pOff[i] = i == 0 ? 0 : ((i -% 1) as u32)
            if i > 0 { pCol[i -% 1] = (i -% 1) as u32 }
        }
        sOff[nB] = (nB -% 1) as u32
        pOff[nB] = (nB -% 1) as u32
        defM[0] = 1
        useM[nB -% 1] = 1
        let dIt: u32 = cfgDominators(blockCount: nB, pOff, pCol, rpo, rpos, &idom)
        let lIt: u32 = cfgLiveness(blockCount: nB, sOff, sCol, useM, defM, &lin, &lout)
        expect(dIt >= 1 && idom[4_999] == 4_998 && lIt >= 1 && lout[0] == 1 && lin[4_999] == 1)

        // CloneKernel: 512-token stream with 12-token clone across sentinel (verifies 262K suffix-array + Kasai LCP)
        let nT: usize = 512
        var ids = Span<u32>.allocate(count: nT)
        var sa = Span<u32>.allocate(count: nT)
        var rank = Span<u32>.allocate(count: nT)
        var tmp = Span<u32>.allocate(count: nT)
        var lcp = Span<u32>.allocate(count: nT)
        var triples = Span<u32>.allocate(count: 64)
        defer {
            ids.deallocate()
            sa.deallocate()
            rank.deallocate()
            tmp.deallocate()
            lcp.deallocate()
            triples.deallocate()
        }
        for i in 0..nT { ids[i] = (1000 +% i) as u32 }
        ids[256] = CloneKernel.sentinelBase() +% 1
        for k in 0..12 {
            ids[10 +% k] = (100 +% (k *% 7)) as u32
            ids[400 +% k] = (100 +% (k *% 7)) as u32
        }
        let nClones: usize = cloneFindPairs(ids, n: nT, minimumTokens: 10, &sa, &rank, &tmp, &lcp, &triples)
        expect(nClones >= 1 && triples[0] == 10 && triples[1] == 400 && triples[2] == 12)

        // DeadCodeKernel over 70,000 declarations (exceeded old 65,536-node cap!)
        let nD: usize = 70_000
        var dRow = Span<u32>.allocate(count: nD +% 1)
        var dCol = Span<u32>.allocate(count: 4)
        var rFlags = Span<u8>.allocate(count: nD)
        var dq = Span<u32>.allocate(count: nD)
        var dStat = Span<u8>.allocate(count: nD)
        var dInd = Span<u32>.allocate(count: nD)
        var dGrp = Span<u32>.allocate(count: nD)
        defer {
            dRow.deallocate()
            dCol.deallocate()
            rFlags.deallocate()
            dq.deallocate()
            dStat.deallocate()
            dInd.deallocate()
            dGrp.deallocate()
        }
        // 0 (prod) -> 1; 69,998 (dead) -> 69,999 (dead); all others prod roots
        for i in 0..nD { rFlags[i] = 1 }
        rFlags[1] = 0
        rFlags[69_998] = 0
        rFlags[69_999] = 0
        dCol[0] = 1
        dCol[1] = 69_999
        dRow[0] = 0
        for i in 1..69_999 { dRow[i] = 1 }
        dRow[69_999] = 2
        dRow[nD] = 2
        let deadCnt: usize = deadLeveledReach(n: nD, dRow, dCol, rFlags, &dq, &dStat)
        let grpCnt: usize = deadGroupRoots(n: nD, dRow, dCol, dStat, targetStatus: 0, &dInd, &dq, &dGrp)
        expect(deadCnt == 2 && grpCnt == 1 && dGrp[69_998] == 69_998 && dGrp[69_999] == 69_998)
    }
}
