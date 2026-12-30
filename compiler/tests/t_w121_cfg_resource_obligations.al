/// Wave 121 (`t1252` / `W121-C` / `QAL-P0-4`) — Path-Sensitive CFG Resource Obligation &
/// Secret-Wipe Analyzer (`ObligationKernel`) Verification Suite (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w121_cfg_resource_obligations

use compiler.analyze.obligations
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer

private fun runObligations(_ src: Span<u8>, outFindings: inout Span<u32>) -> usize {
    var toks = Span<u64>(stack: 512)
    var scratch = Span<u8>(stack: 256)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 4096)
    var extra = Span<u32>(stack: 4096)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var fCnt = Span<usize>(stack: 1)
    fCnt[0] = 0
    if root != 0 && st[3] == 0 {
        ObligationKernel.analyzeModule(src, toks[0..tn], ast, extra, root: root, &outFindings, &fCnt)
    }
    fCnt[0]
}

suite "W121-C (QAL-P0-4) — Path-Sensitive CFG Resource Obligations & Secret-Wipe Analyzer" {
    test "1. Early-return heap leak caught; defer-guarded & ownership-transfer allocations clean" {
        let leaky: Span<u8> = b"mod m1\npub fun f(_ cond: bool) -> u32 {\n    var b = Span<u8>.allocate(count: 16)\n    if cond { return 1 }\n    b.deallocate()\n    0\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runObligations(leaky, &out) == 1 && out[0] == ObligationKind.heapLeak)

        let safeDefer: Span<u8> = b"mod m2\npub fun f(_ cond: bool) -> u32 {\n    var b = Span<u8>.allocate(count: 16)\n    defer { b.deallocate() }\n    if cond { return 1 }\n    0\n}\n"
        expect(runObligations(safeDefer, &out) == 0)

        let xferRet: Span<u8> = b"mod m3\npub fun makeBuf(_ n: usize) -> Span<u8> {\n    let b = Span<u8>.allocate(count: n)\n    return b\n}\npub fun makeTail(_ n: usize) -> Span<u8> {\n    let b = Span<u8>.allocate(count: n)\n    b\n}\n"
        expect(runObligations(xferRet, &out) == 0)

        let branchBothFree: Span<u8> = b"mod m4\npub fun f(_ cond: bool) -> u32 {\n    var b = Span<u8>.allocate(count: 16)\n    if cond {\n        b.deallocate()\n        return 1\n    }\n    b.deallocate()\n    0\n}\n"
        expect(runObligations(branchBothFree, &out) == 0)
    }

    test "2. Double-free caught on sequential & conditional paths (without false positive on mutually exclusive return)" {
        let seqDbl: Span<u8> = b"mod d1\npub fun f() {\n    var b = Span<u8>.allocate(count: 8)\n    b.deallocate()\n    b.deallocate()\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runObligations(seqDbl, &out) == 1 && out[0] == ObligationKind.doubleFree)

        let condDbl: Span<u8> = b"mod d2\npub fun f(_ c: bool) {\n    var b = Span<u8>.allocate(count: 8)\n    if c { b.deallocate() }\n    b.deallocate()\n}\n"
        expect(runObligations(condDbl, &out) == 1 && out[0] == ObligationKind.doubleFree)
    }

    test "3. SecretBytes CWE-226 unwiped secret caught on early return; ConstantTime.wipe & defer wipe clean" {
        let unwiped: Span<u8> = b"mod s1\npub fun f(_ err: bool) -> u32 {\n    var key: SecretBytes = SecretBytes.alloc(32)\n    if err { return 1 }\n    ConstantTime.wipe(&key)\n    0\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runObligations(unwiped, &out) == 1 && out[0] == ObligationKind.secretNotWiped)

        let wipedOk: Span<u8> = b"mod s2\npub fun f(_ err: bool) -> u32 {\n    var key: SecretBytes = SecretBytes.alloc(32)\n    defer { ConstantTime.wipe(&key) }\n    if err { return 1 }\n    0\n}\n"
        expect(runObligations(wipedOk, &out) == 0)

        let directWipe: Span<u8> = b"mod s3\npub fun f() {\n    var key: SecretBytes = SecretBytes.alloc(32)\n    ConstantTime.wipe(&key)\n}\n"
        expect(runObligations(directWipe, &out) == 0)
    }

    test "4. FD (open/close) and Lock (lock/unlock) obligations caught when leaked & clean when discharged" {
        let fdLeak: Span<u8> = b"mod f1\npub fun f(_ err: bool) -> u32 {\n    let fd = open(\"x\", 0, 0)\n    if err { return 1 }\n    close(fd)\n    0\n}\n"
        var out = Span<u32>(stack: 64)
        expect(runObligations(fdLeak, &out) == 1 && out[0] == ObligationKind.fdLeak)

        let fdClean: Span<u8> = b"mod f2\npub fun f(_ err: bool) -> u32 {\n    let fd = open(\"x\", 0, 0)\n    defer { close(fd) }\n    if err { return 1 }\n    0\n}\n"
        expect(runObligations(fdClean, &out) == 0)

        let lockLeak: Span<u8> = b"mod l1\npub fun f(_ err: bool) -> u32 {\n    let g = mu.lock()\n    if err { return 1 }\n    g.unlock()\n    0\n}\n"
        expect(runObligations(lockLeak, &out) == 1 && out[0] == ObligationKind.lockLeak)

        let lockClean: Span<u8> = b"mod l2\npub fun f(_ err: bool) -> u32 {\n    let g = mu.lock()\n    defer { g.unlock() }\n    if err { return 1 }\n    0\n}\n"
        expect(runObligations(lockClean, &out) == 0)
    }
}
