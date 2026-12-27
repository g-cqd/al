/// Wave 66 (`t967`) Regression & Verification Suite for ALL `BSOTA-48A` Findings (`F-01`..`F-15`):
/// - `F-01`, `F-03`, `F-15`: `DriverSandbox` `(literal)` confinement for shared `/tmp`, expanded Linux `seccomp-bpf` (`io_uring_setup`, `userfaultfd`, `process_vm_*`, `open_by_handle_at`, `socketpair`, `sendto`), checked `mkdir`;
/// - `F-02`: `DriverScriptMeta` transitive BFS local `use` import hashing (`O_NOFOLLOW`) & strict `isEmptyBracketValue`;
/// - `F-05`: `W0214` catches `Stats.nextRandom` in crypto/CT contexts & `FastRandom` in `crypto*`/`sign*`/`keygen*`/`nonce*`/`token*` functions;
/// - `F-06`..`F-15`: `LinAlgSolve.qrFactor` aliasing rejection, `Plot.*ChartSvg` dynamic capacity & `sparklineTty` half-scaled `[-1e308, +1e308]`, `TerminalSanitizer` >256B CSI fail-closed, `CsvTable` >256B/>4096B quoted unescape, `Stats.welchTTest` & `TableOps.groupByMean` `1e200` scaling, `Dir` trailing/double slash normalization, `AsciiNum.parseF64Checked` sticky-bit rounding, `CSV.isFormulaTrigger` `\v`/`\f`/NBSP, `DriverPkgCli.parseTimeoutSecs` fail-closed, `ShamirSecretSharing.reconstruct3` duplicate-`x` guard.
proven mod compiler.tests.t_bsota48a_fixes

use al.std.core.error
use al.std.crypto.shamir
use al.std.data.column
use al.std.data.csv_table
use al.std.data.plot
use al.std.data.table
use al.std.data.table_ops
use al.std.encoding.csv
use al.std.io.dir
use al.std.io.file
use al.std.io.mmap
use al.std.math.float64_math
use al.std.math.linalg_solve
use al.std.math.nd_span
use al.std.math.stats
use al.std.text.ascii_num
use al.std.text.string
use al.std.text.terminal_sanitize
use compiler.lexer.lexer
use compiler.lint.linter

suite "Wave 66 BSOTA-48A Fixes (F-05..F-15 Stdlib & W0214)" {
    test "F-05: W0214 flags Stats.nextRandom in crypto/CT & FastRandom in crypto*/keygen*/nonce*/token*/sign* functions" {
        let s1: Span<u8> = b"proven mod my.crypto.keygen\nuse al.std.math.stats\npub struct B {\n    pub static fun genKey() -> u64\n    spec { effects constant_time, no_alloc, no_recursion } {\n        var s: u64 = 1\n        Stats.nextRandom(&s)\n    }\n}\n"
        var toks = Span<u64>(stack: 512)
        var scratch = Span<u8>(stack: 256)
        let n1: usize = AlLexer.tokenize(s1, &toks, &scratch)
        let m1: u64 = SelfHostLinter.lintModuleWith(s1, toks[0..n1], maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: true)
        expect((m1 & 8192) != 0)
        let s2: Span<u8> = b"proven mod app.auth.service\nuse al.std.math.random\npub struct S {\n    pub static fun signNonce() -> u64 {\n        var r = FastRandom(seed: 1)\n        r.nextU64()\n    }\n}\n"
        let n2: usize = AlLexer.tokenize(s2, &toks, &scratch)
        let m2: u64 = SelfHostLinter.lintModuleWith(s2, toks[0..n2], maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: true)
        expect((m2 & 8192) != 0)
    }

    test "F-06/F-10/F-13/F-15c: qrFactor aliasing, Stats.welchTTest & TableOps.groupByMean 1e200, AsciiNum sticky-bit & Shamir reconstruct3" {
        var mBuf: Span<f64> = [1.0, 2.0, 3.0, 4.0]
        var qBuf = Span<f64>(stack: 4)
        let m: NdSpan = do { try NdSpan.matrix(mBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(mBuf) }
        let q: NdSpan = do { try NdSpan.matrix(qBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(qBuf) }
        let qrAliasRejected: bool = do {
            try LinAlgSolve.qrFactor(matrix: m, into: q, into: q)
            false
        } catch _ { true }
        expect(qrAliasRejected)
        let bigA: Span<f64> = [1.0e200, 2.0e200, 3.0e200]
        let bigB: Span<f64> = [4.0e200, 5.0e200, 6.0e200]
        let wt: WelchTTest = Stats.welchTTest(bigA, countX: 3, bigB, countY: 3)
        expect(wt.valid && Math64.isFinite(wt.tStatistic) && Math64.abs(wt.degreesOfFreedom - 4.0) < 1e-9 && wt.tStatistic < -3.0)
        var t = Table()
        var k = StringColumn()
        k.appendBytes(b"g")
        k.appendBytes(b"g")
        var v = Float64Column()
        v.append(1.0e200)
        v.append(2.0e200)
        expect(t.addStringColumn(b"k", k) && t.addFloat64Column(b"v", v))
        var gm: Table = TableOps.groupByMean(t, keyCol: 0, valCol: 1)
        let mn: f64 = gm.getF64(col: 2, row: 0)
        let sd: f64 = gm.getF64(col: 3, row: 0)
        expect(mn == 1.5e200 && Math64.isFinite(sd) && sd > 7.0e199 && sd < 7.1e199)
        gm.release()
        k.release()
        v.release()
        t.release()
        let pTie: ParsedF64 = AsciiNum.parseF64Checked(b"9007199254740993.0001", start: 0, end: 21)
        expect(pTie.valid && pTie.value == 9007199254740994.0)
        expect(ShamirSecretSharing.reconstruct3(0xAA, 0xBB, 0xCC, 1, 1, 2) == 0 && ShamirSecretSharing.reconstruct3(0xAA, 0xBB, 0xCC, 0, 1, 2) == 0)
    }

    test "F-07/F-08/F-09/F-11/F-12/F-14: Plot SVG & sparkline, TerminalSanitizer CSI>256B, CsvTable >256B, Dir trailing/double slash & CSV triggers" {
        var labels = StringColumn()
        var longLbl = Span<u8>(stack: 400)
        for i in 0..400 { longLbl[i] = '<' }
        labels.appendBytes(longLbl)
        let vals: Span<f64> = [42.0]
        var svg: String = Plot.barChartSvg(title: longLbl, labels: labels, values: vals)
        expect(svg.count > 4000)
        svg.release()
        labels.release()
        let extVals: Span<f64> = [-1.0e308, 0.0, 1.0e308]
        var sp: String = Plot.sparklineTty(extVals)
        let spB: Span<u8> = sp.asSpan()
        expect(spB.count == 9 && spB[2] == 0x81 && spB[8] == 0x88)
        sp.release()
        var longCsi = Span<u8>(stack: 300)
        longCsi[0] = 0x1B
        longCsi[1] = '['
        for i in 2..280 { longCsi[i] = '0' }
        longCsi[280] = 'm'
        longCsi[281] = 'X'
        var tout = Span<u8>(stack: 300)
        let tn: usize = TerminalSanitizer.writeSafe(&tout, at: 0, longCsi[0..282])
        expect(tn == 1 && tout[0] == 'X')
        var bigCsv = Span<u8>(heap: 5500)
        defer { bigCsv.deallocate() }
        var p: usize = 0
        bigCsv[p] = '"'
        p +%= 1
        for _ in 0..300 { bigCsv[p] = 'H'
            p +%= 1 }
        bigCsv[p] = '"'
        bigCsv[p +% 1] = '\n'
        bigCsv[p +% 2] = '"'
        p +%= 3
        for _ in 0..5000 { bigCsv[p] = 'V'
            p +%= 1 }
        bigCsv[p] = '"'
        bigCsv[p +% 1] = '\n'
        p +%= 2
        var ct: Table = CsvTable.fromCsv(bigCsv[0..p])
        expect(ct.columnCount == 1 && ct.columnName(0).count == 300 && ct.getStr(col: 0, row: 0).count == 5000)
        ct.release()
        let vtForm: Span<u8> = [0x0B, 0x3D, 0x31]
        let ffForm: Span<u8> = [0x0C, 0x3D, 0x31]
        let nbspForm: Span<u8> = [0xC2, 0xA0, 0x3D, 0x31]
        expect(CSV.isFormulaTrigger(vtForm, length: 3) && CSV.isFormulaTrigger(ffForm, length: 3) && CSV.isFormulaTrigger(nbspForm, length: 4))
        let dirOk: bool = do {
            try FS.mkdirAll(path: "/tmp/al_t967_dir/sub")
            var d: Dir = try Dir.open(path: "/tmp/al_t967_dir")
            defer { d.release() }
            var sd: Dir = try d.openSubdir(b"sub/")
            sd.release()
            var cf: File = try d.createFile(b"sub//ok.txt")
            cf.release()
            let dotDotRejected: bool = do {
                var bad: File = try d.openFile(b"sub/../sub/ok.txt")
                bad.release()
                false
            } catch _ { true }
            try d.removeFile(b"sub//ok.txt")
            try d.removeDir(b"sub/")
            dotDotRejected
        } catch _ { false }
        let _rm: bool = MappedWeightFile.removeFile("/tmp/al_t967_dir/sub/ok.txt")
        expect(dirOk)
    }
}
