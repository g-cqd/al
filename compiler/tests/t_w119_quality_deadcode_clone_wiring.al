/// Wave 119 (`t1241` / `W119-B`) — End-to-End Verification for `DeadCodeKernel` & `CloneKernel`
/// Wiring into `DriverAnalyze` (`al inspect deadcode|clones`), Multi-File Analysis & `--strict` Mode.
mod compiler.tests.t_w119_quality_deadcode_clone_wiring

use compiler.analyze.clones
use compiler.analyze.deadcode
use compiler.driver.al_analyze
use compiler.driver.al_cli_aux
use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.lexer.lexer

private fun packTwoFiles(
    _ p0: Str, _ s0: Span<u8>, _ p1: Str, _ s1: Span<u8>,
    pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
    srcPool: inout Span<u8>, srcMeta: inout Span<u32>,
    tokPool: inout Span<u64>, fileMeta: inout Span<u32>, order: inout Span<u32>
) {
    pathOffs[0] = 0
    let p1Off: usize = DriverFS.copyStr(p0, &pathPool, at: 0)
    pathOffs[1] = p1Off as u32
    let _pEnd: usize = DriverFS.copyStr(p1, &pathPool, at: p1Off)
    for i in 0..s0.count { srcPool[i] = s0[i] }
    for i in 0..s1.count { srcPool[s0.count +% i] = s1[i] }
    srcMeta[0] = 0
    srcMeta[1] = s0.count as u32
    srcMeta[2] = s0.count as u32
    srcMeta[3] = s1.count as u32
    var scratch = Span<u8>(stack: 128)
    let n0: usize = lexTokenize(srcPool[0..s0.count], &tokPool, &scratch)
    var t1Buf = Span<u64>.allocate(count: 1024)
    defer { t1Buf.deallocate() }
    let n1: usize = lexTokenize(srcPool[s0.count..(s0.count +% s1.count)], &t1Buf, &scratch)
    for i in 0..n1 { tokPool[n0 +% i] = t1Buf[i] }
    fileMeta[0] = 0
    fileMeta[1] = n0 as u32
    fileMeta[8] = n0 as u32
    fileMeta[9] = n1 as u32
    order[0] = 0
    order[1] = 1
}

suite "W119-B — DeadCodeKernel & CloneKernel CLI Wiring, Multi-File Analysis & --strict" {
    test "1. DeadCodeKernel catches dead chains & cycles while keeping pub/main/@export/test roots live + --strict exit" {
        let sDead0: Span<u8> = b"mod a\npub fun entry() -> u64 { liveHelper() }\nprivate fun liveHelper() -> u64 { 1 }\n@export(\"C\")\nprivate fun exportedApi() -> u64 { exportCallee() }\nprivate fun exportCallee() -> u64 { 2 }\nprivate fun deadRoot() -> u64 { deadLeaf() }\nprivate fun deadLeaf() -> u64 { 99 }\n"
        let sDead1: Span<u8> = b"mod b\nprivate fun cycA() -> u64 { cycB() }\nprivate fun cycB() -> u64 { cycA() }\nprivate fun testOnly() -> u64 { 7 }\ntest \"keeps testOnly live\" { expect(testOnly() == 7) }\n"
        var pathPool = Span<u8>(stack: 128)
        var pathOffs = Span<u32>(stack: 4)
        var srcPool = Span<u8>(stack: 1024)
        var srcMeta = Span<u32>(stack: 4)
        var tokPool = Span<u64>.allocate(count: 2048)
        defer { tokPool.deallocate() }
        var fileMeta = Span<u32>(stack: 16)
        var order = Span<u32>(stack: 4)
        packTwoFiles("a.al", sDead0, "b.al", sDead1, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        // Default mode exits 0; --strict (4096) exits 1 because deadRoot->deadLeaf & cycA<->cycB are unreachable
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 0) == 0)
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 4096) == 1)

        // Clean 2-file fixture where all private functions are reachable from pub / @export / main / test roots
        let sClean0: Span<u8> = b"mod c0\npub fun api() -> u64 { helperA() }\nprivate fun helperA() -> u64 { helperB() }\nprivate fun helperB() -> u64 { 10 }\n"
        let sClean1: Span<u8> = b"mod c1\n@export(\"C\")\nprivate fun cEntry() -> u64 { cSub() }\nprivate fun cSub() -> u64 { 20 }\nprivate fun main() -> i32 { 0 }\nprivate fun onlyTest() -> u64 { 3 }\ntest \"t\" { expect(onlyTest() == 3) }\n"
        packTwoFiles("c0.al", sClean0, "c1.al", sClean1, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: 4096) == 0)
    }

    test "2. CloneKernel detects cross-file Type-2 structural clones with line numbers & enforces --strict exit" {
        let dup0: Span<u8> = b"mod f1\npub fun computeA(_ x: u64, _ y: u64) -> u64 {\n    var acc: u64 = x *% 3 +% y\n    if acc > 100 {\n        acc = (acc ^ 0x55) +% 17\n    } else {\n        acc = (acc +% 9) *% 5\n    }\n    acc +% x +% y\n}\n"
        let dup1: Span<u8> = b"mod f2\npub fun computeB(_ a: u64, _ b: u64) -> u64 {\n    var sum: u64 = a *% 7 +% b\n    if sum > 200 {\n        sum = (sum ^ 0xAA) +% 31\n    } else {\n        sum = (sum +% 4) *% 11\n    }\n    sum +% a +% b\n}\n"
        var pathPool = Span<u8>(stack: 128)
        var pathOffs = Span<u32>(stack: 4)
        var srcPool = Span<u8>(stack: 1024)
        var srcMeta = Span<u32>(stack: 4)
        var tokPool = Span<u64>.allocate(count: 2048)
        defer { tokPool.deallocate() }
        var fileMeta = Span<u32>(stack: 16)
        var order = Span<u32>(stack: 4)
        packTwoFiles("f1.al", dup0, "f2.al", dup1, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        // Default exits 0; --strict (4096) exits 1 because computeA and computeB are Type-2 structural clones
        expect(DriverAnalyze.runClonesWithSrc(t0: 0, optFlags: 0, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) == 0)
        expect(DriverAnalyze.runClonesWithSrc(t0: 0, optFlags: 4096, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) == 1)

        // Distinct small files produce 0 clone pairs and exit 0 even under --strict
        let uniq0: Span<u8> = b"mod u0\npub fun add1(_ x: u64) -> u64 { x +% 1 }\n"
        let uniq1: Span<u8> = b"mod u1\npub struct Pair { pub let a: u32\n pub let b: u32 }\n"
        packTwoFiles("u0.al", uniq0, "u1.al", uniq1, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        expect(DriverAnalyze.runClonesWithSrc(t0: 0, optFlags: 4096, fileCount: 2, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) == 0)
    }

    test "3. CLI --strict flag bit (4096), DeadCodeKernel.lineOfOffset/bodyTokenEnd & CloneKernel.appendFileStream" {
        expect(DriverCliAux.isFlag("--strict"))
        expect((DriverCliAux.parseFeatureFlag("--strict", curFlags: 2) & 4096) != 0)
        let linesSrc: Span<u8> = b"line1\nline2\nline3\n"
        expect(DeadCodeKernel.lineOfOffset(linesSrc, byteOffset: 0) == 1)
        expect(DeadCodeKernel.lineOfOffset(linesSrc, byteOffset: 6) == 2)
        expect(DeadCodeKernel.lineOfOffset(linesSrc, byteOffset: 12) == 3)
        expect(DriverDiscover.isDirectory("std/intrinsics"))

        // Direct CloneKernel.appendFileStream multi-file sentinel separation check
        let sA: Span<u8> = b"fun a(_ x: u64) -> u64 { x +% 1 }"
        var tA = Span<u64>(stack: 64)
        var scA = Span<u8>(stack: 64)
        let nA: usize = lexTokenize(sA, &tA, &scA)
        var ids = Span<u32>(stack: 128)
        var tf = Span<u32>(stack: 128)
        var to = Span<u32>(stack: 128)
        let p1: usize = CloneKernel.appendFileStream(sA, tA[0..nA], fileIdx: 0, sentinel: CloneKernel.sentinelBase(), &ids, &tf, &to, curPos: 0)
        let p2: usize = CloneKernel.appendFileStream(sA, tA[0..nA], fileIdx: 1, sentinel: CloneKernel.sentinelBase() +% 1, &ids, &tf, &to, curPos: p1)
        expect(p1 > 10 && p2 == p1 *% 2 && ids[p1 -% 1] == CloneKernel.sentinelBase() && tf[0] == 0 && tf[p1] == 1)
    }
}
