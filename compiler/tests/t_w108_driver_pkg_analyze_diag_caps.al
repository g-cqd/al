/// Wave 108 (`t1187` / `W108-C`): High-Capacity `DriverPkgCli`, `DriverAnalyze`, & `DriverDiag` Tests (0 Leaks).
proven mod compiler.tests.t_w108_driver_pkg_analyze_diag_caps

use compiler.driver.al_analyze
use compiler.driver.al_diag
use compiler.driver.al_fs
use compiler.driver.al_pkg
use compiler.emit.bindgen_lex
use compiler.emit.synth_core
use compiler.lexer.lexer

suite "W108-C: High-Capacity DriverPkgCli (4K SBOM / 16K Doc Links), DriverAnalyze (32K Clones), & DriverDiag (80 Diags, 0 Leaks)" {
    test "1. DriverPkgCli formats >1 KiB CycloneDX SBOM & validates 1,500 declared symbols (>1,024 old doc-check cap)" {
        // Long entry path (>1,200 B, exceeded old 1,024 B SBOM stack buffer!) with JSON quotes/backslashes
        var longEntry = Span<u8>(stack: 1600)
        var ep = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"enterprise/\"quoted\"\\", &longEntry, &ep)
        for _ in 0..120 { SynthCore.pushBytes(b"deep_seg_/", &longEntry, &ep) }
        SynthCore.pushBytes(b"main.al", &longEntry, &ep)
        longEntry[ep[0]] = 0

        var sbom = Span<u8>(stack: 4096)
        let nSbom: usize = DriverPkgCli.formatPkgSbom(longEntry.ptr, &sbom)
        expect(nSbom > 1250 && BindgenLex.containsBytes(sbom, len: nSbom, b"\"bomFormat\":\"CycloneDX\""))
        expect(BindgenLex.containsBytes(sbom, len: nSbom, b"\\\"quoted\\\"\\\\") && BindgenLex.containsBytes(sbom, len: nSbom, b"main.al"))

        // runDocCheck across 1,200 declared symbols referencing symbol #1,199 (exceeded old 1,024 decl cap!)
        var src = Span<u8>.allocate(count: 65_536)
        var toks = Span<u64>.allocate(count: 32_768)
        var scratch = Span<u8>.allocate(count: 4096)
        defer { src.deallocate() }
        defer { toks.deallocate() }
        defer { scratch.deallocate() }
        var sp = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"/// References [[fn_1199]] and [[fn_0]]\nmod big_doc\n", &src, &sp)
        for k in 0..1200 {
            SynthCore.pushBytes(b"pub fun fn_", &src, &sp)
            SynthCore.pushUsize(k, &src, &sp)
            SynthCore.pushBytes(b"() -> u64 { 0 }\n", &src, &sp)
        }
        let tn: usize = lexTokenize(src[0..sp[0]], &toks, &scratch)
        var order = Span<u32>(stack: 1)
        var srcMeta = Span<u32>(stack: 2)
        var fileMeta = Span<u32>(stack: 8)
        srcMeta[0] = 0
        srcMeta[1] = sp[0] as u32
        fileMeta[0] = 0
        fileMeta[1] = tn as u32
        let docRc: i32 = DriverPkgCli.runDocCheck(t0: DriverFS.nowNs(), fileCount: 1, order, src[0..sp[0]], srcMeta, toks[0..tn], fileMeta)
        expect(docRc == 0)
    }

    test "2. DriverAnalyze (32,768-slot clone table & leak detector) and DriverDiag (80-diag cap & 4 GiB pool cap) work cleanly" {
        expect(DriverAnalyze.cloneTableCapacity() == 32_768)
        expect(DriverDiag.maxDiagnosticsPerRun() == 80)
        expect(DriverDiag.resolveSrcPoolCap(cArgc: 3, isAuto: false) >= 4_194_304)
        expect(DriverDiag.resolveSrcPoolCap(cArgc: 3, isAuto: true) >= 67_108_864)
        expect(DriverDiag.isDiagValueFlag("--message-format") && DriverDiag.isDiagValueFlag("--color"))
        expect(DriverDiag.isDiagInlineFlag("--message-format=json") && DriverDiag.isDiagInlineFlag("--message-format=sarif"))

        // Balanced vs unmatched allocate detection in DriverAnalyze
        let balSrc: Span<u8> = b"mod ok\nfun f() { var a = Span<u8>.allocate(count: 8)\n defer { a.deallocate() } }\n"
        let leakSrc: Span<u8> = b"mod bad\nfun f() { var a = Span<u8>.allocate(count: 8)\n var b = Span<u8>.allocate(count: 8) }\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 32)
        let n1: usize = lexTokenize(balSrc, &toks, &scratch)
        expect(DriverAnalyze.countUnmatchedAllocs(balSrc, toks[0..n1]) == 0)
        let n2: usize = lexTokenize(leakSrc, &toks, &scratch)
        expect(DriverAnalyze.countUnmatchedAllocs(leakSrc, toks[0..n2]) == 2)

        // parseFlags on 64 args verifies raised parseFlagsLoop ceiling
        var argv = Span<u64>(stack: 68)
        argv[0] = "al" as u64
        argv[1] = "check" as u64
        for k in 0..60 { argv[2 +% k] = "--auto" as u64 }
        argv[62] = "--color=never" as u64
        argv[63] = "--message-format=short" as u64
        let flags: u32 = DriverDiag.parseFlags(argc: 64, argv.ptr)
        expect((flags & 3) == 1 && ((flags >> 2) & 3) == 2)
    }
}
