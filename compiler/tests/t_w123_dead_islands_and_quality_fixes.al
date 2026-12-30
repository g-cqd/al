/// Wave 123 (`t1287` + `t1281` / `W123-B`) — Whole-Program Dead-Island Detection (`--islands`),
/// `ObligationKernel` `defer`+free CWE-415 Double-Free & Receiver Lock Tracking Fixes,
/// and `CloneKernel` `@target` `pub`/`fun` Boundary Fix (`0` leaks).
mod compiler.tests.t_w123_dead_islands_and_quality_fixes

use compiler.analyze.clones
use compiler.analyze.deadcode
use compiler.analyze.obligations
use compiler.ast.parse_mod
use compiler.driver.al_analyze
use compiler.driver.al_fs
use compiler.driver.al_quality
use compiler.lexer.lexer

private fun runOblig(_ src: Span<u8>, outFindings: inout Span<u32>) -> usize {
    var toks = Span<u64>(stack: 512)
    var scratch = Span<u8>(stack: 512)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 4096)
    var extra = Span<u32>(stack: 4096)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var fCnt = Span<usize>(stack: 1)
    fCnt[0] = 0
    if root != 0 && st[3] == 0 { ObligationKernel.analyzeModule(src, toks[0..tn], ast, extra, root: root, &outFindings, &fCnt) }
    fCnt[0]
}

private fun packTwo(_ p0: Str, _ s0: Span<u8>, _ p1: Str, _ s1: Span<u8>, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, tokPool: inout Span<u64>, fileMeta: inout Span<u32>, order: inout Span<u32>) {
    pathOffs[0] = 0
    let p1Off: usize = DriverFS.copyStr(p0, &pathPool, at: 0)
    pathOffs[1] = p1Off as u32
    let _end: usize = DriverFS.copyStr(p1, &pathPool, at: p1Off)
    for i in 0..s0.count { srcPool[i] = s0[i] }
    for i in 0..s1.count { srcPool[s0.count +% i] = s1[i] }
    srcMeta[0] = 0
    srcMeta[1] = s0.count as u32
    srcMeta[2] = s0.count as u32
    srcMeta[3] = s1.count as u32
    var scratch = Span<u8>(stack: 512)
    let n0: usize = lexTokenize(srcPool[0..s0.count], &tokPool, &scratch)
    var t1 = Span<u64>.allocate(count: 1024)
    defer { t1.deallocate() }
    let n1: usize = lexTokenize(srcPool[s0.count..(s0.count +% s1.count)], &t1, &scratch)
    for i in 0..n1 { tokPool[n0 +% i] = t1[i] }
    fileMeta[0] = 0
    fileMeta[1] = n0 as u32
    fileMeta[8] = n0 as u32
    fileMeta[9] = n1 as u32
    order[0] = 0
    order[1] = 1
}

suite "W123-B — Dead-Island Reachability (--islands) + Corpus-5 Obligation & Clone Fixes" {
    test "1. --islands catches unwired pub struct Island while keeping main->pub helper & examples/fixtures live" {
        let appSrc: Span<u8> = b"mod app\npub fun main() -> i32 { livePubHelper() }\n"
        let libSrc: Span<u8> = b"mod lib\npub fun livePubHelper() -> i32 { 0 }\npub struct Island {\n    pub static fun unused() -> u64 { 42 }\n}\n"
        var pathPool = Span<u8>(stack: 128)
        var pathOffs = Span<u32>(stack: 4)
        var srcPool = Span<u8>(stack: 1024)
        var srcMeta = Span<u32>(stack: 4)
        var tokPool = Span<u64>.allocate(count: 2048)
        defer { tokPool.deallocate() }
        var fileMeta = Span<u32>(stack: 16)
        var order = Span<u32>(stack: 4)
        packTwo("src/app.al", appSrc, "src/lib.al", libSrc, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        // Standard mode treats all `pub` as roots -> 0 dead private decls
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 4096) == 0)
        // --islands (0x0040_0000) + --strict (4096) catches Island.unused as a dead island and exits 1!
        let b = AnalyzeBatch(fileCount: 2, order: order, pathPool: pathPool, pathOffs: pathOffs, srcPool: srcPool, srcMeta: srcMeta, tokPool: tokPool, fileMeta: fileMeta)
        var recs = Span<u32>(stack: 32)
        var rCnt = Span<u32>(stack: 1)
        rCnt[0] = 0
        let packed: u64 = DriverAnalyze.scanDeadcodeBatch(b, printLines: false, islandsOnly: true, &recs, &rCnt)
        expect((packed >> 32) == 1 && rCnt[0] == 1 && recs[3] == 2)
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 0x0040_0000 | 4096) == 1)
        // Same library inside examples/ is an entry path -> 0 dead islands
        packTwo("examples/demo.al", libSrc, "fixtures/f.al", appSrc, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 0x0040_0000 | 4096) == 0)
        expect(DriverQuality.isQualityFlag("--islands") && (DriverQuality.parseQualityFlag("--islands", curFlags: 0) & 0x0040_0000) != 0)
        expect(DeadCodeKernel.isEntryPath(b"examples/demo.al\0", pathOff: 0) && DeadCodeKernel.isEntryPath(b"a/fixtures/x.al\0", pathOff: 0) && !DeadCodeKernel.isEntryPath(b"compiler/verify/x.al\0", pathOff: 0))
    }

    test "2. ObligationKernel catches defer+manual double-free (CWE-415) & accepts mu.lock() + defer { mu.unlock() }" {
        let deferDbl: Span<u8> = b"mod df\npub fun bad() {\n    var buf = Span<u8>.allocate(count: 16)\n    defer { buf.deallocate() }\n    buf.deallocate()\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runOblig(deferDbl, &out) == 1 && out[0] == ObligationKind.doubleFree)

        let deferEarlyDbl: Span<u8> = b"mod df2\npub fun badEarly(_ c: bool) -> u32 {\n    var buf = Span<u8>.allocate(count: 16)\n    defer { buf.deallocate() }\n    if c {\n        buf.deallocate()\n        return 1\n    }\n    0\n}\n"
        expect(runOblig(deferEarlyDbl, &out) == 1 && out[0] == ObligationKind.doubleFree)

        let muUnlockOk: Span<u8> = b"mod lk\npub fun good(_ c: bool) -> u32 {\n    let g = mu.lock()\n    defer { mu.unlock() }\n    if c { return 1 }\n    0\n}\n"
        expect(runOblig(muUnlockOk, &out) == 0)

        let muLeak: Span<u8> = b"mod lk2\npub fun badLock(_ c: bool) -> u32 {\n    let g = mu.lock()\n    if c { return 1 }\n    mu.unlock()\n    0\n}\n"
        expect(runOblig(muLeak, &out) == 1 && out[0] == ObligationKind.lockLeak)
    }

    test "3. CloneKernel exempts @target(macos) pub fun platOp vs @target(linux) pub fun platOp matching at pub or fun" {
        let src: Span<u8> = b"mod plat\n@target(macos)\npub fun platOp(_ a: u64, _ b: u64) -> u64 {\n    var x: u64 = a *% 3 +% b\n    if x > 100 {\n        x = (x ^ 0x55) +% 17\n    } else {\n        x = (x +% 9) *% 5\n    }\n    x +% a +% b\n}\npub fun sep(_ p: u32) -> u32 { p *% 11 +% 7 }\n@target(linux)\npub fun platOp(_ a: u64, _ b: u64) -> u64 {\n    var y: u64 = a *% 7 +% b\n    if y > 200 {\n        y = (y ^ 0xAA) +% 31\n    } else {\n        y = (y +% 4) *% 11\n    }\n    y +% a +% b\n}\n"
        var toks = Span<u64>(stack: 512)
        var scratch = Span<u8>(stack: 1024)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ids = Span<u32>(stack: 512)
        var tf = Span<u32>(stack: 512)
        var to = Span<u32>(stack: 512)
        let cur: usize = CloneKernel.appendFileStream(src, toks[0..tn], fileIdx: 0, sentinel: CloneKernel.sentinelBase(), &ids, &tf, &to, curPos: 0)
        var sa = Span<u32>(stack: 512)
        var rank = Span<u32>(stack: 512)
        var tmp = Span<u32>(stack: 512)
        var lcp = Span<u32>(stack: 512)
        var triples = Span<u32>(stack: 128)
        let pairs: usize = CloneKernel.findClonePairs(ids, n: cur, minimumTokens: 20, &sa, &rank, &tmp, &lcp, &triples)
        expect(pairs >= 1)
        // Every match between @target(macos) pub fun platOp and @target(linux) pub fun platOp (incl. starting at `pub` or `fun`) MUST be exempt!
        for p in 0..pairs {
            let offA = to[triples[p *% 3] as usize] as usize
            let offB = to[triples[p *% 3 +% 1] as usize] as usize
            expect(CloneKernel.isClonePairExempt(src, toks[0..tn], offA: offA, src, toks[0..tn], offB: offB))
        }
    }
}
