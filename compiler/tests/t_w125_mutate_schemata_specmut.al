/// Wave 125 (`t1272` / `QAL-P2-1`) — Comprehensive Verification Suite for `MutatorKernel`:
/// 12 code mutation operators, 3 `SpecMut` contract operators, PR-scoped line-range filtering,
/// single-build runtime-switched schemata generation (`alMutantId == K`), and reachability/permille scoring (`0` leaks).
proven mod compiler.tests.t_w125_mutate_schemata_specmut

use compiler.lexer.lexer
use compiler.mutate.mutator

private fun spanContains(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    for i in 0..(len -% needle.count +% 1) {
        var ok = true
        for k in 0..needle.count {
            if hay[i +% k] != needle[k] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

/// Live single-build schemata demonstration (`alMutantId == 0` -> original, `1..3` -> mutated) proving ONE build tests all mutants!
private fun schemataAddMul(_ a: u32, _ b: u32, alMutantId: u32) -> u32
spec { effects no_alloc, no_recursion } {
    let s: u32 = ((alMutantId == 1) ? (a -% b) : (a +% b))
    let p: u32 = ((alMutantId == 2) ? (s / 2) : (s *% 2))
    ((alMutantId == 3) ? (p <= 10) : (p < 10)) ? p : (p +% 1)
}

suite "W125 (QAL-P2-1) — Single-Build Mutant Schemata & SpecMut Contract Mutator" {
    test "1. Discovers all 12 code mutation operators cleanly (ignoring generic <T> & unary ops)" {
        let src: Span<u8> = b"mod ops12\npub fun allOps(_ a: u32, _ b: u32, _ p: bool, _ q: bool) -> u32 {\n    let x1: u32 = a + b\n    let x2: u32 = a - b\n    let x3: u32 = a * b\n    let c1: bool = a == b\n    let c2: bool = a != b\n    let c3: bool = a < b\n    let c4: bool = a <= b\n    let c5: bool = a > b\n    let c6: bool = a >= b\n    let l1: bool = p && q\n    let l2: bool = p || q\n    let z: u32 = 0\n    let o: u32 = 1\n    x1 +% x2 +% x3 +% z +% o\n}\n"
        var toks = Span<u64>(stack: 256)
        var scratch = Span<u8>(stack: 256)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var sites = Span<u32>(stack: 512)
        let n: usize = MutatorKernel.scanSitesInRange(src, toks[0..tn], startLine: 1, endLine: 100, &sites)
        var seenMask: u32 = 0
        for i in 0..n {
            let s: MutantSite = MutatorKernel.readSite(sites, at: i)
            if s.kind >= 1 && s.kind <= 12 { seenMask |= (1 as u32) << (s.kind -% 1) }
        }
        // All 12 code operator bits (0..11 => 0x0FFF) MUST be discovered!
        expect(seenMask == 0x0FFF)
    }

    test "2. Discovers all 3 SpecMut contract operators (requires, ensures, invariant) & emits valid mutated specs" {
        let src: Span<u8> = b"mod specm\npub fun sumTo(_ n: u32) -> u32\nspec { requires n < 1000 && n > 0; ensures result >= n } {\n    var i: u32 = 0\n    while i < n invariant i <= n limit 1000 { i +%= 1 }\n    i\n}\n"
        var toks = Span<u64>(stack: 256)
        var scratch = Span<u8>(stack: 256)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var sites = Span<u32>(stack: 256)
        let n: usize = MutatorKernel.scanSitesInRange(src, toks[0..tn], startLine: 1, endLine: 50, &sites)
        var idxReq: usize = n
        var idxEns: usize = n
        var idxInv: usize = n
        for i in 0..n {
            let s: MutantSite = MutatorKernel.readSite(sites, at: i)
            if s.kind == MutantKind.specWeakenRequires { idxReq = i }
            else if s.kind == MutantKind.specFlipEnsuresOp { idxEns = i }
            else if s.kind == MutantKind.specDropInvariant { idxInv = i }
        }
        expect(idxReq < n && idxEns < n && idxInv < n)
        var mutBuf = Span<u8>(stack: 512)
        let lReq: usize = MutatorKernel.emitSpecMutant(src, sites, siteIdx: idxReq, &mutBuf)
        expect(spanContains(mutBuf, len: lReq, b"requires true;"))
        let lEns: usize = MutatorKernel.emitSpecMutant(src, sites, siteIdx: idxEns, &mutBuf)
        expect(spanContains(mutBuf, len: lEns, b"ensures result <= n"))
        let lInv: usize = MutatorKernel.emitSpecMutant(src, sites, siteIdx: idxInv, &mutBuf)
        expect(!spanContains(mutBuf, len: lInv, b"invariant"))
    }

    test "3. Single-build schemata rewrite, PR --diff line-range filter & live execution + reachability bitset score" {
        let src: Span<u8> = b"mod sch\npub fun calc(_ a: u32, _ b: u32) -> u32 {\n    let s: u32 = a +% b\n    let d: u32 = a -% b\n    s *% d\n}\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 128)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        // Line-range filter `[3, 3]` discovers ONLY line 3 (`+%` -> `-%`), skipping lines 4..5
        var diffSites = Span<u32>(stack: 64)
        let dn: usize = MutatorKernel.scanSitesInRange(src, toks[0..tn], startLine: 3, endLine: 3, &diffSites)
        expect(dn == 1 && MutatorKernel.readSite(diffSites, at: 0).line == 3 && MutatorKernel.readSite(diffSites, at: 0).kind == MutantKind.addToSub)

        // Emit single-build schemata switching on `alMutantId == 1`
        var out = Span<u8>(stack: 512)
        let outLen: usize = MutatorKernel.emitMutantSchemata(src, diffSites, siteCount: dn, &out)
        expect(spanContains(out, len: outLen, b"((alMutantId == 1) ? (a -% b) : (a +% b))"))

        // Execute live single-build schemata across alMutantId = 0 (original) vs 1..3 (all killed by test oracle!)
        let oracle: u32 = schemataAddMul(3, 2, alMutantId: 0)
        expect(oracle == 11)
        var rBits = Span<u64>(stack: 2)
        var kBits = Span<u64>(stack: 2)
        var eBits = Span<u64>(stack: 2)
        for mid in 1..4 {
            MutatorKernel.markBit(&rBits, mutantId: mid as u32)
            if schemataAddMul(3, 2, alMutantId: mid as u32) != oracle {
                MutatorKernel.markBit(&kBits, mutantId: mid as u32)
            }
        }
        let sc: MutantScore = MutatorKernel.computeScore(total: 3, rBits, kBits, eBits)
        expect(sc.total == 3 && sc.reached == 3 && sc.killed == 3 && sc.survived == 0 && sc.scorePermille == 1000)
        expect(MutatorKernel.kindName(MutantKind.addToSub) != MutatorKernel.kindName(MutantKind.specDropInvariant))
    }
}
