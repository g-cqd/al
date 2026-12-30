/// Wave 124 (`t1260` / `QAL-P1-1`) — Comprehensive Positive & Negative Verification Suite
/// for `ConcurrencyKernel` (`E0310`–`W0314`: lock-across-await, actor reentrancy, stale index
/// across await, TOCTOU lock gap, and cross-function AB/BA lock order inversion) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w124_concurrency_lint_analyzer

use compiler.analyze.concurrency
use compiler.ast.parse_mod
use compiler.lexer.lexer

private fun runConc(_ src: Span<u8>, outFindings: inout Span<u32>) -> usize {
    var toks = Span<u64>(stack: 512)
    var scratch = Span<u8>(stack: 512)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 4096)
    var extra = Span<u32>(stack: 4096)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var fCnt = Span<usize>(stack: 1)
    fCnt[0] = 0
    if root != 0 && st[3] == 0 {
        ConcurrencyKernel.analyzeModule(src, toks[0..tn], ast, extra, root: root, &outFindings, &fCnt)
    }
    fCnt[0]
}

suite "W124 (QAL-P1-1) — Actor & Lock Concurrency Analyzer (E0310–W0314)" {
    test "1. E0310: lock held across await (manual .lock() & withLock) caught; unlock-before-await clean" {
        let badManual: Span<u8> = b"mod e1\npub fun holdAcrossAwait() -> u64 {\n    let g = mu.lock()\n    let v = await fetchData()\n    mu.unlock()\n    v\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runConc(badManual, &out) == 1 && out[0] == ConcurrencyKind.lockHeldAcrossAwait)

        let badWithLock: Span<u8> = b"mod e2\npub fun holdWithLock() -> u64 {\n    mu.withLock(await fetchData())\n    0\n}\n"
        expect(runConc(badWithLock, &out) == 1 && out[0] == ConcurrencyKind.lockHeldAcrossAwait)

        let cleanUnlock: Span<u8> = b"mod e3\npub fun releaseBeforeAwait() -> u64 {\n    let g = mu.lock()\n    let x = 1\n    mu.unlock()\n    let v = await fetchData()\n    v +% x\n}\n"
        expect(runConc(cleanUnlock, &out) == 0)
    }

    test "2. W0311: actor self.<field> mutated pre-await & read/mutated post-await caught; non-actor & untouched fields clean" {
        let badActorRead: Span<u8> = b"mod a1\npub actor Vault {\n    var balance: u64 = 0\n    pub fun withdraw(_ amt: u64) -> u64 {\n        self.balance = self.balance -% amt\n        let ok = await auditLog(amt)\n        self.balance +% ok\n    }\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runConc(badActorRead, &out) == 1 && out[0] == ConcurrencyKind.actorReentrancy)

        let badActorWrite: Span<u8> = b"mod a2\npub actor Counter {\n    var count: u64 = 0\n    pub fun bump() {\n        self.count = 1\n        let _r = await yieldNow()\n        self.count = 2\n    }\n}\n"
        expect(runConc(badActorWrite, &out) == 1 && out[0] == ConcurrencyKind.actorReentrancy)

        let cleanActorOtherField: Span<u8> = b"mod a3\npub actor Split {\n    var a: u64 = 0\n    var b: u64 = 0\n    pub fun step() -> u64 {\n        self.a = 1\n        let r = await yieldNow()\n        self.b +% r\n    }\n}\n"
        expect(runConc(cleanActorOtherField, &out) == 0)

        let cleanStruct: Span<u8> = b"mod a4\npub struct Plain {\n    var balance: u64\n    pub fun step() -> u64 {\n        self.balance = 1\n        let r = await yieldNow()\n        self.balance +% r\n    }\n}\n"
        expect(runConc(cleanStruct, &out) == 0)
    }

    test "3. E0312: index/count computed pre-await & subscripted post-await caught; post-await bounds re-check clean" {
        let badStale: Span<u8> = b"mod s1\npub fun readStale(_ xs: Span<u8>) -> u8 {\n    let idx = xs.count -% 1\n    let _r = await yieldNow()\n    xs[idx]\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runConc(badStale, &out) == 1 && out[0] == ConcurrencyKind.staleIndexAcrossAwait)

        let cleanRechecked: Span<u8> = b"mod s2\npub fun readSafe(_ xs: Span<u8>) -> u8 {\n    let idx = xs.count -% 1\n    let _r = await yieldNow()\n    if idx < xs.count {\n        return xs[idx]\n    }\n    0\n}\n"
        expect(runConc(cleanRechecked, &out) == 0)

        let cleanPostComputed: Span<u8> = b"mod s3\npub fun readFresh(_ xs: Span<u8>) -> u8 {\n    let _r = await yieldNow()\n    let idx = xs.count -% 1\n    xs[idx]\n}\n"
        expect(runConc(cleanPostComputed, &out) == 0)
    }

    test "4. W0313: TOCTOU lock gap (lock -> unlock -> re-lock -> mutate) caught; single critical section clean" {
        let badGap: Span<u8> = b"mod g1\npub fun checkThenAct(_ state: inout u64) {\n    let g1 = mu.lock()\n    let cur = state\n    mu.unlock()\n    let g2 = mu.lock()\n    state = cur +% 1\n    mu.unlock()\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runConc(badGap, &out) == 1 && out[0] == ConcurrencyKind.lockGap)

        let cleanSingle: Span<u8> = b"mod g2\npub fun atomicAct(_ state: inout u64) {\n    let g = mu.lock()\n    let cur = state\n    state = cur +% 1\n    mu.unlock()\n}\n"
        expect(runConc(cleanSingle, &out) == 0)
    }

    test "5. W0314: cross-function AB/BA nested lock order inversion caught; consistent AB/AB order clean" {
        let badAbBa: Span<u8> = b"mod o1\npub fun transferAB() {\n    let a = lockA.lock()\n    let b = lockB.lock()\n    lockB.unlock()\n    lockA.unlock()\n}\npub fun transferBA() {\n    let b = lockB.lock()\n    let a = lockA.lock()\n    lockA.unlock()\n    lockB.unlock()\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runConc(badAbBa, &out) == 1 && out[0] == ConcurrencyKind.lockOrderInversion)

        let cleanAbAb: Span<u8> = b"mod o2\npub fun op1() {\n    let a = lockA.lock()\n    let b = lockB.lock()\n    lockB.unlock()\n    lockA.unlock()\n}\npub fun op2() {\n    let a = lockA.lock()\n    let b = lockB.lock()\n    lockB.unlock()\n    lockA.unlock()\n}\n"
        expect(runConc(cleanAbAb, &out) == 0)
        expect(ConcurrencyKernel.codeLabel(ConcurrencyKind.lockHeldAcrossAwait) != ConcurrencyKernel.codeLabel(ConcurrencyKind.lockOrderInversion))
    }
}
