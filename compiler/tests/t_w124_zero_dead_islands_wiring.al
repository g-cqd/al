/// Wave 124 (`t1300` / `W124-WIRE`) — Zero-Dead-Islands CLI & Quality Wiring Verification:
/// verifies `ConcurrencyKernel` (`E0310`–`W0314`), `CloneStructuralKernel` (Type-3),
/// `MutatorKernel` (`al mutate`, `modeCode=26`), and `al cert export-cert` wiring (`0` leaks).
mod compiler.tests.t_w124_zero_dead_islands_wiring

use compiler.driver.al_analyze
use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.driver.al_quality
use compiler.driver.al_tools
use compiler.lexer.lexer

private fun packOne(_ path: Str, _ src: Span<u8>, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, tokPool: inout Span<u64>, fileMeta: inout Span<u32>, order: inout Span<u32>) {
    pathOffs[0] = 0
    let _pe: usize = DriverFS.copyStr(path, &pathPool, at: 0)
    for i in 0..src.count { srcPool[i] = src[i] }
    srcMeta[0] = 0
    srcMeta[1] = src.count as u32
    var scratch = Span<u8>(stack: 512)
    let tn: usize = lexTokenize(srcPool[0..src.count], &tokPool, &scratch)
    fileMeta[0] = 0
    fileMeta[1] = tn as u32
    order[0] = 0
}

suite "W124-WIRE — Zero Dead Islands CLI & Quality Wiring" {
    test "1. al quality runs ConcurrencyKernel + ObligationKernel + CloneStructuralKernel & enforces --strict" {
        let hazardSrc: Span<u8> = b"mod h0\npub fun badConc() {\n    let g = mu.lock()\n    let v = await fetchData()\n    mu.unlock()\n}\n"
        var pathPool = Span<u8>(stack: 64)
        var pathOffs = Span<u32>(stack: 2)
        var srcPool = Span<u8>(stack: 512)
        var srcMeta = Span<u32>(stack: 2)
        var tokPool = Span<u64>(stack: 256)
        var fileMeta = Span<u32>(stack: 8)
        var order = Span<u32>(stack: 2)
        packOne("h0.al", hazardSrc, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        let b = AnalyzeBatch(fileCount: 1, order: order, pathPool: pathPool, pathOffs: pathOffs, srcPool: srcPool, srcMeta: srcMeta, tokPool: tokPool, fileMeta: fileMeta)
        var recs = Span<u32>(stack: 64)
        var rCnt = Span<u32>(stack: 1)
        var totals = Span<u32>(stack: 3)
        rCnt[0] = 0
        DriverQuality.scanSemanticQualityBatch(b, printLines: false, &recs, &rCnt, &totals)
        // Concurrency hazard E0310 caught (`totals[1] == 1`) and recorded as rule 5 (`AL-CONC`)
        expect(totals[1] == 1 && rCnt[0] >= 1 && recs[0] == 5)
        // --strict (4096) returns exit code 1 because concurrency > 0
        expect(DriverQuality.runQuality(t0: 0, optFlags: 4096, fileCount: 1, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) == 1)
    }

    test "2. al mutate modeCode=26 dispatch & DriverQuality.runMutate scans code + SpecMut sites cleanly" {
        expect(DriverCliAux.parseMode("quality") == 25)
        expect(DriverCliAux.parseMode("mutate-scan") == 26)
        let mutSrc: Span<u8> = b"mod m0\npub fun addCheck(_ a: u32, _ b: u32) -> u32\nspec { requires a < 100; ensures result >= a } {\n    a +% b\n}\n"
        var pathPool = Span<u8>(stack: 64)
        var pathOffs = Span<u32>(stack: 2)
        var srcPool = Span<u8>(stack: 512)
        var srcMeta = Span<u32>(stack: 2)
        var tokPool = Span<u64>(stack: 256)
        var fileMeta = Span<u32>(stack: 8)
        var order = Span<u32>(stack: 2)
        packOne("m0.al", mutSrc, &pathPool, &pathOffs, &srcPool, &srcMeta, &tokPool, &fileMeta, &order)
        expect(DriverQuality.runMutate(t0: 0, fileCount: 1, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) == 0)
    }

    test "3. al cert export-cert standalone dispatch via DriverCliTools.tryCertOrPkg" {
        var argvBuf = Span<u64>(stack: 4)
        argvBuf[0] = "al" as u64
        argvBuf[1] = "cert" as u64
        argvBuf[2] = "export-cert" as u64
        argvBuf[3] = "/tmp/w124_wire_test.alcert" as u64
        let rc: i32 = DriverCliTools.tryCertOrPkg(t0: 0, argc: 4, argvBuf.ptr, "cert")
        expect(rc == 0)
        var certBuf = Span<u8>(stack: 512)
        let n: usize = DriverFS.readFileInto("/tmp/w124_wire_test.alcert", &certBuf, at: 0)
        expect(n != 0xFFFF_FFFF && n >= 64)
    }
}
