/// Unified `al quality` Umbrella Command + `al mutate` + JSON & SARIF 2.1.0 Emitter (`compiler/driver/al_quality.al`).
///
/// Single-pass quality suite combining:
/// 1. Lint (`DriverLintDir`),
/// 2. Dead code / `--islands` (`DeadCodeKernel`),
/// 3. Type-2 (`CloneKernel` with `@target` & `al:allow` exemption) + Type-3 (`CloneStructuralKernel`) clones,
/// 4. CFG Resource Obligations (`ObligationKernel`),
/// 5. Actor & Lock Concurrency Hazards (`ConcurrencyKernel`, `E0310`–`W0314`),
/// plus `al mutate` (`MutatorKernel`: 12 code + 3 `SpecMut` operators) — `0` leaks.
mod compiler.driver.al_quality

use compiler.analyze.clones
use compiler.analyze.clones_structural
use compiler.analyze.concurrency
use compiler.analyze.deadcode
use compiler.analyze.obligations
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_analyze
use compiler.driver.al_fs
use compiler.driver.al_lint_dir
use compiler.mutate.mutator
use compiler.parser.cursor

/// Unified `al quality` & `al mutate` driver with JSON & SARIF 2.1.0 serialization (zero leaks).
pub struct DriverQuality {
    /// Returns `true` for `al quality` / `--islands` flags (`--format=json`, `--format=sarif`, `--strict-clones`, `--islands`).
    pub static fun isQualityFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--format=json") || DriverFS.strEquals(arg, "--format=sarif")
            || DriverFS.strEquals(arg, "--strict-clones") || DriverFS.strEquals(arg, "--islands")
    }
    /// Encodes `al quality` / `--islands` flags into `optFlags`.
    pub static fun parseQualityFlag(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "--format=json") { return curFlags | 0x1000_0000 }
        if DriverFS.strEquals(arg, "--format=sarif") { return curFlags | 0x2000_0000 }
        if DriverFS.strEquals(arg, "--strict-clones") { return curFlags | 16_384 }
        if DriverFS.strEquals(arg, "--islands") { return curFlags | 0x0040_0000 }
        curFlags
    }
    private static fun pushStr(out: inout Span<u8>, pos: inout Span<usize>, _ s: Str) {
        var i: usize = 0
        let sp = s as *u8
        var p: usize = pos[0]
        while i < 8192 limit 8192 {
            let b: u8 = sp[i]
            if b == 0 { break }
            if p < out.count { out[p] = b
                p +%= 1 }
            i +%= 1
        }
        pos[0] = p
    }
    private static fun pushU32(out: inout Span<u8>, pos: inout Span<usize>, val: u32) {
        var digits = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 { digits[0] = 48
            n = 1 }
        while v > 0 && n < 12 limit 12 { digits[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1 }
        var p: usize = pos[0]
        while n > 0 limit 12 { n -%= 1
            if p < out.count { out[p] = digits[n]
                p +%= 1 } }
        pos[0] = p
    }
    private static fun pushJsonEscapedPath(out: inout Span<u8>, pos: inout Span<usize>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) {
        if fi >= pathOffs.count { return }
        var i = pathOffs[fi] as usize
        var p: usize = pos[0]
        while i < pathPool.count limit 1024 {
            let b: u8 = pathPool[i]
            if b == 0 { break }
            if (b == 34 || b == 92) && p +% 1 < out.count { out[p] = 92
                out[p +% 1] = b
                p +%= 2 }
            else if b >= 32 && p < out.count { out[p] = b
                p +%= 1 }
            i +%= 1
        }
        pos[0] = p
    }
    private static fun ruleIdFor(_ code: u32) -> Str {
        if code == 1 { return "AL-LINT" }
        if code == 2 { return "AL-DEAD" }
        if code == 3 { return "AL-CLONE" }
        code == 4 ? "AL-OBLIG" : "AL-CONC"
    }
    private static fun levelFor(_ code: u32) -> Str { (code == 1 || code == 4 || code == 5) ? "error" : "warning" }
    private static fun obligMsgFor(_ aux: u32) -> Str {
        if aux == ObligationKind.heapLeak { return "Path-sensitive heap allocation leak on function exit" }
        if aux == ObligationKind.doubleFree { return "Double-free / duplicate resource discharge" }
        if aux == ObligationKind.fdLeak { return "Unclosed file descriptor on function exit" }
        if aux == ObligationKind.lockLeak { return "Unreleased lock on function exit" }
        "Unwiped SecretBytes buffer on function exit (CWE-226)"
    }
    private static fun pushResultMessage(out: inout Span<u8>, pos: inout Span<usize>, code: u32, aux: u32) {
        if code == 1 { DriverQuality.pushStr(&out, &pos, "Lint violation mask=")
            DriverQuality.pushU32(&out, &pos, aux) }
        else if code == 2 { DriverQuality.pushStr(&out, &pos, aux == 2 ? "Unreachable public/library declaration (dead island)" : (aux != 0 ? "Unreachable private declaration (dead root)" : "Unreachable private declaration (transitively dead)")) }
        else if code == 3 { DriverQuality.pushStr(&out, &pos, "Structural clone (")
            DriverQuality.pushU32(&out, &pos, (aux >> 16) & 0xFFFF)
            DriverQuality.pushStr(&out, &pos, " metric, partner line ")
            DriverQuality.pushU32(&out, &pos, aux & 0xFFFF)
            DriverQuality.pushStr(&out, &pos, ")") }
        else if code == 4 { DriverQuality.pushStr(&out, &pos, DriverQuality.obligMsgFor(aux)) }
        else { DriverQuality.pushStr(&out, &pos, ConcurrencyKernel.codeLabel(aux))
            DriverQuality.pushStr(&out, &pos, ": ")
            DriverQuality.pushStr(&out, &pos, ConcurrencyKernel.messageFor(aux)) }
    }
    /// Formats a compact RFC 8259 JSON summary into `out[0..len)`.
    pub static fun formatJsonSummary(files: u32, lintCnt: u32, deadCnt: u32, cloneCnt: u32, obligCnt: u32, concCnt: u32, elapsedMs: u32, strictFail: bool, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverQuality.pushStr(&out, &pos, "{\"tool\":\"al-quality\",\"files\":")
        DriverQuality.pushU32(&out, &pos, files)
        DriverQuality.pushStr(&out, &pos, ",\"lint\":")
        DriverQuality.pushU32(&out, &pos, lintCnt)
        DriverQuality.pushStr(&out, &pos, ",\"deadcode\":")
        DriverQuality.pushU32(&out, &pos, deadCnt)
        DriverQuality.pushStr(&out, &pos, ",\"clones\":")
        DriverQuality.pushU32(&out, &pos, cloneCnt)
        DriverQuality.pushStr(&out, &pos, ",\"obligations\":")
        DriverQuality.pushU32(&out, &pos, obligCnt)
        DriverQuality.pushStr(&out, &pos, ",\"concurrency\":")
        DriverQuality.pushU32(&out, &pos, concCnt)
        DriverQuality.pushStr(&out, &pos, ",\"elapsedMs\":")
        DriverQuality.pushU32(&out, &pos, elapsedMs)
        DriverQuality.pushStr(&out, &pos, strictFail ? ",\"status\":\"fail\"}\n" : ",\"status\":\"ok\"}\n")
        pos[0]
    }
    /// Formats a valid SARIF 2.1.0 JSON report from flat `[rule, fi, line, aux]` records into `out[0..len)`.
    pub static fun formatSarifReport(_ recs: Span<u32>, recCount: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverQuality.pushStr(&out, &pos, "{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al-quality\",\"version\":\"0.124.0\",\"informationUri\":\"https://al-lang.org\",\"rules\":[")
        DriverQuality.pushStr(&out, &pos, "{\"id\":\"AL-LINT\",\"name\":\"AlLintViolation\",\"shortDescription\":{\"text\":\"Static lint rule violation\"}},")
        DriverQuality.pushStr(&out, &pos, "{\"id\":\"AL-DEAD\",\"name\":\"UnreachableDecl\",\"shortDescription\":{\"text\":\"Unreachable declaration or dead island\"}},")
        DriverQuality.pushStr(&out, &pos, "{\"id\":\"AL-CLONE\",\"name\":\"StructuralClone\",\"shortDescription\":{\"text\":\"Type-2 or Type-3 structural code clone\"}},")
        DriverQuality.pushStr(&out, &pos, "{\"id\":\"AL-OBLIG\",\"name\":\"ResourceObligation\",\"shortDescription\":{\"text\":\"Resource leak, double-free, or CWE-226 secret wipe violation\"}},")
        DriverQuality.pushStr(&out, &pos, "{\"id\":\"AL-CONC\",\"name\":\"ConcurrencyHazard\",\"shortDescription\":{\"text\":\"Actor or lock concurrency hazard (E0310-W0314)\"}}")
        DriverQuality.pushStr(&out, &pos, "]}},\"results\":[")
        let lim: usize = recCount < 200 ? recCount : 200
        for i in 0..lim {
            if i *% 4 +% 3 >= recs.count { break }
            if i > 0 { DriverQuality.pushStr(&out, &pos, ",") }
            let code: u32 = recs[i *% 4]
            let line: u32 = recs[i *% 4 +% 2]
            DriverQuality.pushStr(&out, &pos, "{\"ruleId\":\"")
            DriverQuality.pushStr(&out, &pos, DriverQuality.ruleIdFor(code))
            DriverQuality.pushStr(&out, &pos, "\",\"level\":\"")
            DriverQuality.pushStr(&out, &pos, DriverQuality.levelFor(code))
            DriverQuality.pushStr(&out, &pos, "\",\"message\":{\"text\":\"")
            DriverQuality.pushResultMessage(&out, &pos, code: code, aux: recs[i *% 4 +% 3])
            DriverQuality.pushStr(&out, &pos, "\"},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"")
            DriverQuality.pushJsonEscapedPath(&out, &pos, pathPool, pathOffs, fi: recs[i *% 4 +% 1] as usize)
            DriverQuality.pushStr(&out, &pos, "\"},\"region\":{\"startLine\":")
            DriverQuality.pushU32(&out, &pos, line > 0 ? line : 1)
            DriverQuality.pushStr(&out, &pos, "}}}]}")
        }
        DriverQuality.pushStr(&out, &pos, "]}]}\n")
        pos[0]
    }
    private static fun scanLintRecords(fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, outRecs: inout Span<u32>, recCnt: inout Span<u32>) -> u32 {
        var viols: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let mask: u64 = DriverLintDir.lintModuleHonoringDirectives(fSrc, fToks, maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: true) & 16383
            if mask != 0 {
                viols +%= 1
                DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 1, fi: fi as u32, line: 1, aux: mask as u32)
            }
        }
        viols
    }
    private static fun obligationKindLabel(_ kind: u32) -> Str {
        kind == ObligationKind.heapLeak ? "heap_leak" : (kind == ObligationKind.doubleFree ? "double_free" : (kind == ObligationKind.fdLeak ? "fd_leak" : (kind == ObligationKind.lockLeak ? "lock_leak" : "secret_not_wiped (CWE-226)")))
    }
    private static fun emitObligFindings(_ b: AnalyzeBatch, fi: usize, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ findings: Span<u32>, fCnt: usize, printLines: bool, printed: inout Span<u32>, outRecs: inout Span<u32>, recCnt: inout Span<u32>) {
        for k in 0..fCnt {
            let kind: u32 = findings[k *% 4]
            let siteTi = findings[k *% 4 +% 3] as usize
            let line: u32 = siteTi < fToks.count ? DeadCodeKernel.lineOfOffset(fSrc, byteOffset: tokenOffset(fToks[siteTi])) : 1
            DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 4, fi: fi as u32, line: line, aux: kind)
            if printLines && printed[0] < 100 {
                let fnTi = findings[k *% 4 +% 1] as usize
                let varTi = findings[k *% 4 +% 2] as usize
                DriverFS.printStr("  ")
                DriverAnalyze.printPathAt(b.pathPool, b.pathOffs, fi: fi)
                DriverFS.printStr(":")
                DriverFS.printU32(line)
                DriverFS.printStr(" :: ")
                if fnTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[fnTi]) }
                DriverFS.printStr(" :: ")
                DriverFS.printStr(DriverQuality.obligationKindLabel(kind))
                DriverFS.printStr(" on '")
                if varTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[varTi]) }
                DriverFS.printStr("'\n")
                printed[0] +%= 1
            }
        }
    }
    private static fun emitConcFindings(_ b: AnalyzeBatch, fi: usize, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ findings: Span<u32>, fCnt: usize, printLines: bool, printed: inout Span<u32>, outRecs: inout Span<u32>, recCnt: inout Span<u32>) {
        for k in 0..fCnt {
            let kind: u32 = findings[k *% 4]
            let siteTi = findings[k *% 4 +% 2] as usize
            let line: u32 = siteTi < fToks.count ? DeadCodeKernel.lineOfOffset(fSrc, byteOffset: tokenOffset(fToks[siteTi])) : 1
            DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 5, fi: fi as u32, line: line, aux: kind)
            if printLines && printed[0] < 100 {
                let fnTi = findings[k *% 4 +% 1] as usize
                DriverFS.printStr("  ")
                DriverAnalyze.printPathAt(b.pathPool, b.pathOffs, fi: fi)
                DriverFS.printStr(":")
                DriverFS.printU32(line)
                DriverFS.printStr(" :: ")
                if fnTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[fnTi]) }
                DriverFS.printStr(" :: ")
                DriverFS.printStr(ConcurrencyKernel.codeLabel(kind))
                DriverFS.printStr(" ")
                DriverFS.printStr(ConcurrencyKernel.messageFor(kind))
                DriverFS.printStr("\n")
                printed[0] +%= 1
            }
        }
    }
    private static fun emitType3Clones(_ b: AnalyzeBatch, fi: usize, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ pairs: Span<u32>, pCnt: usize, outRecs: inout Span<u32>, recCnt: inout Span<u32>) -> u32 {
        var added: u32 = 0
        for p in 0..pCnt {
            let tA = pairs[p *% 5 +% 3] as usize
            let tB = pairs[p *% 5 +% 4] as usize
            let offA: usize = tA < fToks.count ? tokenOffset(fToks[tA]) : 0
            let offB: usize = tB < fToks.count ? tokenOffset(fToks[tB]) : 0
            if fSrc.count > 0 && CloneKernel.isClonePairExempt(fSrc, fToks, offA: offA, fSrc, fToks, offB: offB) { continue }
            let lineA: u32 = DeadCodeKernel.lineOfOffset(fSrc, byteOffset: offA)
            let lineB: u32 = DeadCodeKernel.lineOfOffset(fSrc, byteOffset: offB)
            DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 3, fi: fi as u32, line: lineA, aux: ((pairs[p *% 5 +% 2] & 0xFFFF) << 16) | (lineB & 0xFFFF))
            added +%= 1
        }
        added
    }
    /// Runs `ObligationKernel`, `ConcurrencyKernel`, and `CloneStructuralKernel` (Type-3) in one parsed AST pass (`0` leaks).
    /// Writes `[obligCnt, concCnt, t3CloneCnt]` into `outTotals`.
    pub static fun scanSemanticQualityBatch(_ b: AnalyzeBatch, printLines: bool, outRecs: inout Span<u32>, recCnt: inout Span<u32>, outTotals: inout Span<u32>) {
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        var fBuf = Span<u32>.allocate(count: 4096)
        var t3Buf = Span<u32>.allocate(count: 512)
        defer { ast.deallocate()
            extra.deallocate()
            fBuf.deallocate()
            t3Buf.deallocate() }
        var st = Span<u32>(stack: 16)
        var fCnt = Span<usize>(stack: 1)
        var printed = Span<u32>(stack: 1)
        printed[0] = 0
        outTotals[0] = 0
        outTotals[1] = 0
        outTotals[2] = 0
        for idx in 0..b.fileCount {
            let fi = b.order[idx] as usize
            let fSrc: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fi)
            let tO = b.fileMeta[idx *% 8] as usize
            let tC = b.fileMeta[idx *% 8 +% 1] as usize
            let fToks: Span<u64> = b.tokPool[tO..(tO +% tC)]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                fCnt[0] = 0
                ObligationKernel.analyzeModule(fSrc, fToks, ast, extra, root: root, &fBuf, &fCnt)
                DriverQuality.emitObligFindings(b, fi: fi, fSrc, fToks, fBuf, fCnt: fCnt[0], printLines: printLines, &printed, &outRecs, &recCnt)
                outTotals[0] +%= fCnt[0] as u32
                fCnt[0] = 0
                ConcurrencyKernel.analyzeModule(fSrc, fToks, ast, extra, root: root, &fBuf, &fCnt)
                DriverQuality.emitConcFindings(b, fi: fi, fSrc, fToks, fBuf, fCnt: fCnt[0], printLines: printLines, &printed, &outRecs, &recCnt)
                outTotals[1] +%= fCnt[0] as u32
            }
            let t3n: usize = CloneStructuralKernel.findType3Clones(fSrc, fToks, tokenCount: tC, minTokens: 20, thresholdPermille: 800, &t3Buf, maxPairs: 64)
            outTotals[2] +%= DriverQuality.emitType3Clones(b, fi: fi, fSrc, fToks, t3Buf, pCnt: t3n, &outRecs, &recCnt)
        }
    }
    /// Runs `al mutate [--auto] <files|dirs...>` backed by `MutatorKernel` (12 code + 3 `SpecMut` operators, `0` leaks).
    pub static fun runMutate(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        var sites = Span<u32>.allocate(count: 16_384)
        defer { sites.deallocate() }
        var totalCode: u32 = 0
        var totalSpec: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let n: usize = MutatorKernel.scanSitesInRange(fSrc, fToks, startLine: 1, endLine: 1_000_000, &sites)
            var fc: u32 = 0
            var fs: u32 = 0
            for i in 0..n { if MutatorKernel.readSite(sites, at: i).kind <= 12 { fc +%= 1 } else { fs +%= 1 } }
            totalCode +%= fc
            totalSpec +%= fs
            if fileCount == 1 {
                DriverFS.printStr("al mutate: ")
                DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                DriverFS.printStr(" | ")
                DriverFS.printU32(fc +% fs)
                DriverFS.printStr(" mutant sites (code=")
                DriverFS.printU32(fc)
                DriverFS.printStr(", spec=")
                DriverFS.printU32(fs)
                DriverFS.printStr(", ")
                DriverFS.printMs(DriverFS.nowNs() -% t0)
                DriverFS.printStr(")\n")
                return 0
            }
        }
        DriverFS.printStr("al mutate: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(totalCode +% totalSpec)
        DriverFS.printStr(" mutant sites (code=")
        DriverFS.printU32(totalCode)
        DriverFS.printStr(", spec=")
        DriverFS.printU32(totalSpec)
        DriverFS.printStr(", ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
    private static fun emitHumanSummary(fileCount: usize, lintCnt: u32, deadCnt: u32, cloneCnt: u32, obligCnt: u32, concCnt: u32, t0: u64) {
        DriverFS.printStr("al quality: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | lint=")
        DriverFS.printU32(lintCnt)
        DriverFS.printStr(", deadcode=")
        DriverFS.printU32(deadCnt)
        DriverFS.printStr(", clones=")
        DriverFS.printU32(cloneCnt)
        DriverFS.printStr(", obligations=")
        DriverFS.printU32(obligCnt)
        DriverFS.printStr(", concurrency=")
        DriverFS.printU32(concCnt)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }
    /// Runs unified `al quality [--strict] [--strict-clones] [--islands] [--format=json|sarif] <files|dirs...>`.
    pub static fun runQuality(t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        let wantJson: bool = (optFlags & 0x1000_0000) != 0
        let wantSarif: bool = (optFlags & 0x2000_0000) != 0
        let printLines: bool = !wantJson && !wantSarif
        var recs = Span<u32>.allocate(count: 4096)
        var recCnt = Span<u32>(stack: 1)
        var semTotals = Span<u32>(stack: 3)
        recCnt[0] = 0
        defer { recs.deallocate() }
        let b = AnalyzeBatch(fileCount: fileCount, order: order, pathPool: pathPool, pathOffs: pathOffs, srcPool: srcPool, srcMeta: srcMeta, tokPool: tokPool, fileMeta: fileMeta)
        let lintCnt: u32 = DriverQuality.scanLintRecords(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &recs, &recCnt)
        let deadCnt = (DriverAnalyze.scanDeadcodeBatch(b, printLines: printLines, islandsOnly: (optFlags & 0x0040_0000) != 0, &recs, &recCnt) >> 32) as u32
        let t2Clones: u32 = DriverAnalyze.scanCloneBatch(b, printLines: printLines, &recs, &recCnt)
        DriverQuality.scanSemanticQualityBatch(b, printLines: printLines, &recs, &recCnt, &semTotals)
        let cloneCnt: u32 = t2Clones +% semTotals[2]
        let obligCnt: u32 = semTotals[0]
        let concCnt: u32 = semTotals[1]
        let strictFail: bool = ((optFlags & 4096) != 0 && (lintCnt +% deadCnt +% obligCnt +% concCnt) > 0) || ((optFlags & 16_384) != 0 && cloneCnt > 0)
        if wantSarif {
            var buf = Span<u8>.allocate(count: 131_072)
            defer { buf.deallocate() }
            let _w: bool = DriverFS.writeAll(1, buf, byteCount: DriverQuality.formatSarifReport(recs, recCount: recCnt[0] as usize, pathPool, pathOffs, &buf))
        } else if wantJson {
            var buf = Span<u8>(stack: 512)
            let ms = ((DriverFS.nowNs() -% t0) / 1_000_000) as u32
            let _w: bool = DriverFS.writeAll(1, buf, byteCount: DriverQuality.formatJsonSummary(files: fileCount as u32, lintCnt: lintCnt, deadCnt: deadCnt, cloneCnt: cloneCnt, obligCnt: obligCnt, concCnt: concCnt, elapsedMs: ms, strictFail: strictFail, &buf))
        } else { DriverQuality.emitHumanSummary(fileCount: fileCount, lintCnt: lintCnt, deadCnt: deadCnt, cloneCnt: cloneCnt, obligCnt: obligCnt, concCnt: concCnt, t0: t0) }
        strictFail ? 1 : 0
    }
}

test "DriverQuality flags, JSON summary, and SARIF 2.1.0 report emit valid structured payloads" {
    expect(DriverQuality.isQualityFlag("--format=sarif") && DriverQuality.isQualityFlag("--format=json") && DriverQuality.isQualityFlag("--islands"))
    var jBuf = Span<u8>(stack: 256)
    let jn: usize = DriverQuality.formatJsonSummary(files: 8, lintCnt: 0, deadCnt: 1, cloneCnt: 2, obligCnt: 0, concCnt: 1, elapsedMs: 5, strictFail: false, &jBuf)
    expect(jn > 60 && jBuf[0] == '{' && jBuf[jn -% 2] == '}')
    var recs: Span<u32> = [5, 0, 12, ConcurrencyKind.lockHeldAcrossAwait]
    var pPool = Span<u8>(stack: 32)
    let _c: usize = DriverFS.copyStr("std/a.al", &pPool, at: 0)
    var pOffs: Span<u32> = [0]
    var sBuf = Span<u8>.allocate(count: 4096)
    defer { sBuf.deallocate() }
    let sn: usize = DriverQuality.formatSarifReport(recs, recCount: 1, pPool, pOffs, &sBuf)
    expect(sn > 200 && sBuf[0] == '{' && sBuf[sn -% 2] == '}')
}
