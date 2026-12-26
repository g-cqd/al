/// Real `al` Developer CLI Tools (`al doc` Markdown & searchable HTML, executable `al mutate`, `al lsp 1.3`).
mod compiler.driver.al_dev_tools

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_affected
use compiler.driver.al_ci_plan
use compiler.driver.al_fs
use compiler.driver.al_lsp
use compiler.driver.al_matrix
use compiler.driver.al_pipeline
use compiler.driver.al_pipeline_cache
use compiler.driver.al_seam_hot
use compiler.lexer.lexer
use compiler.verify.spec_verify

pub struct DriverDevTools {
    private static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun putRange(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < src.count && pos[0] < out.count limit 4096 {
            out[pos[0]] = src[i]
            pos[0] +%= 1
            i +%= 1
        }
    }

    private static fun putHtmlEsc(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < src.count && pos[0] +% 6 < out.count limit 4096 {
            let b: u8 = src[i]
            if b == '<' {
                DriverDevTools.putBytes("&lt;", &out, &pos)
            }
            else if b == '>' {
                DriverDevTools.putBytes("&gt;", &out, &pos)
            }
            else if b == '&' {
                DriverDevTools.putBytes("&amp;", &out, &pos)
            }
            else {
                out[pos[0]] = b
                pos[0] +%= 1
            }
            i +%= 1
        }
    }

    private static fun findLineEnd(_ src: Span<u8>, from lo: usize) -> usize {
        var i: usize = lo
        while i < src.count && src[i] != '\n' limit 4096 {
            i = i +% 1
        }
        i
    }

    private static fun trimLeft(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 {
            i = i +% 1
        }
        i
    }

    private static fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool {
        if lo +% len > hi || lo +% len > src.count {
            return false
        }
        for i in 0..len {
            if src[lo +% i] != (pat as *u8)[i] {
                return false
            }
        }
        true
    }

    /// Returns `true` when `path` ends with `.html` (triggers searchable HTML5 API site generation).
    pub static fun isHtmlPath(_ path: Str) -> bool {
        let n: usize = DriverFS.strLength(path)
        if n < 5 {
            return false
        }
        let p: *u8 = path
        p[n -% 5] == '.' && p[n -% 4] == 'h' && p[n -% 3] == 't' && p[n -% 2] == 'm' && p[n -% 1] == 'l'
    }

    private static fun scanDocFile(
        _ src: Span<u8>, isHtml: bool, out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        var cur: usize = 0
        var prevDoc = false
        while cur < src.count limit 2048 {
            let eol: usize = DriverDevTools.findLineEnd(src, from: cur)
            let lo: usize = DriverDevTools.trimLeft(src, from: cur, to: eol)
            if DriverDevTools.startsWith(src, at: lo, to: eol, "///", len: 3) {
                prevDoc = true
                let dLo: usize = DriverDevTools.trimLeft(src, from: lo +% 3, to: eol)
                if isHtml {
                    DriverDevTools.putBytes("<p class=\"doc\">", &out, &pos)
                    DriverDevTools.putHtmlEsc(src, lo: dLo, hi: eol, &out, &pos)
                    DriverDevTools.putBytes("</p>\n", &out, &pos)
                } else {
                    DriverDevTools.putBytes("> ", &out, &pos)
                    DriverDevTools.putRange(src, lo: dLo, hi: eol, &out, &pos)
                    DriverDevTools.putBytes("\n", &out, &pos)
                }
            } else if DriverDevTools.startsWith(src, at: lo, to: eol, "pub ", len: 4) {
                stats[0] +%= 1
                if prevDoc {
                    stats[1] = stats[1] +% 1
                }
                if isHtml {
                    DriverDevTools.putBytes("<div class=\"item\"><code>", &out, &pos)
                    DriverDevTools.putHtmlEsc(src, lo: lo, hi: eol, &out, &pos)
                    DriverDevTools.putBytes("</code></div>\n", &out, &pos)
                } else {
                    DriverDevTools.putBytes("- `", &out, &pos)
                    DriverDevTools.putRange(src, lo: lo, hi: eol, &out, &pos)
                    DriverDevTools.putBytes("`\n", &out, &pos)
                }
                prevDoc = false
            } else if lo < eol {
                prevDoc = false
            }
            cur = eol < src.count ? (eol +% 1) : src.count
        }
    }

    private static fun emitDocHeader(isHtml: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if !isHtml {
            DriverDevTools.putBytes("# al API Documentation\n\n", &out, &pos)
            return
        }
        DriverDevTools.putBytes("<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>al API Docs</title><style>body{font-family:system-ui,sans-serif;max-width:960px;margin:2rem auto;padding:0 1rem;background:#0e1116;color:#e6edf3}input{width:100%;padding:.6rem;font-size:1rem;background:#161b22;color:#e6edf3;border:1px solid #30363d;border-radius:6px}.item{padding:.4rem .6rem;margin:.3rem 0;background:#161b22;border-radius:4px}code{color:#79c0ff}.doc{color:#8b949e;margin:.2rem 0 .2rem .6rem}</style></head><body><h1>al API Documentation</h1><input id=\"q\" placeholder=\"Search symbols...\" oninput=\"const s=this.value.toLowerCase();document.querySelectorAll('.item').forEach(e=>e.style.display=e.textContent.toLowerCase().includes(s)?'':'none')\">\n", &out, &pos)
    }

    private static fun emitDocPathHeader(
        isHtml: bool, _ pathPool: Span<u8>, pOff: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        DriverDevTools.putBytes(isHtml ? "<section><h2>" : "## ", &out, &pos)
        let pLen: usize = DriverFS.strLength(((pathPool.rawPtr as u64) +% (pOff as u64)) as Str)
        let pHi: usize = pOff +% pLen <= pathPool.count ? (pOff +% pLen) : pathPool.count
        if isHtml {
            DriverDevTools.putHtmlEsc(pathPool, lo: pOff, hi: pHi, &out, &pos)
        } else {
            for pi in pOff..pHi {
                if pos[0] < out.count {
                    out[pos[0]] = pathPool[pi]
                    pos[0] +%= 1
                }
            }
        }
        DriverDevTools.putBytes(isHtml ? "</h2>\n" : "\n\n", &out, &pos)
    }

    /// Runs `al doc [--auto] [-o out.md|out.html] <files...>` extracting `///` + `pub` docs.
    pub static fun runDoc(
        t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>
    ) -> i32 {
        var out = Span<u8>(heap: 524_288)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var stats = Span<u32>(stack: 4)
        let isHtml: bool = DriverDevTools.isHtmlPath(outPath)
        DriverDevTools.emitDocHeader(isHtml: isHtml, &out, &pos)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let pOff = pathOffs[fi] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            DriverDevTools.emitDocPathHeader(isHtml: isHtml, pathPool, pOff: pOff, &out, &pos)
            DriverDevTools.scanDocFile(srcPool[sOff..(sOff +% sLen)], isHtml: isHtml, &out, &pos, &stats)
            DriverDevTools.putBytes(isHtml ? "</section>\n" : "\n", &out, &pos)
        }
        if isHtml {
            DriverDevTools.putBytes("</body></html>\n", &out, &pos)
        }
        let hasOut: bool = DriverFS.strLength(outPath) > 0 && !DriverFS.strEquals(outPath, "a.out")
        if hasOut {
            let _ok: bool = DriverFS.writeFile(outPath, out, byteCount: pos[0])
        }
        DriverFS.printStr("al doc: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" pub-decls (")
        DriverFS.printU32(stats[1])
        DriverFS.printStr(" documented, ")
        DriverFS.printU32(pos[0] as u32)
        DriverFS.printStr(isHtml ? " B html, " : " B md, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun classifyMutateWord(_ src: Span<u8>, _ tk: u64, stats: inout Span<u32>) {
        if AstArena.tokenIsWord(src, tk, 0x7365726975716572, len: 8) {
            stats[0] = stats[0] +% 1
        }
        else if AstArena.tokenIsWord(src, tk, 0x73657275736E65, len: 7) {
            stats[1] = stats[1] +% 1
        }
        else if AstArena.tokenIsLongWord(src, tk, 0x6E61697261766E69, 0x74, len: 9) {
            stats[2] = stats[2] +% 1
        }
        else if AstArena.tokenIsWord(src, tk, 0x6E65766F7270, len: 6) {
            stats[4] = stats[4] +% 1
        }
        else if AstArena.tokenIsWord(src, tk, 0x63657073, len: 4) {
            stats[5] = stats[5] +% 1
        }
    }

    private static fun scanMutateFile(_ src: Span<u8>, _ toks: Span<u64>, stats: inout Span<u32>) {
        for i in 0..toks.count {
            let tk: u64 = toks[i]
            let kind = ((tk >> 56) & 0xFF) as u32
            if kind == 25 || kind == 26 || kind == 90 {
                DriverDevTools.classifyMutateWord(src, tk, &stats)
            } else if (kind >= 45 && kind <= 56) || kind == 66 || kind == 67 {
                stats[3] +%= 1
            }
        }
    }

    /// Packs up to `maxBytes` ASCII bytes of `s` into `dst[lenSlot + 1...]` when `active` is true and `s != "out.ll"`.
    pub static fun packFilterWords(active: bool, _ s: Str, dst: inout Span<u32>, lenSlot: usize, maxBytes: usize) {
        if !active || lenSlot >= dst.count || DriverFS.strEquals(s, "out.ll") {
            return
        }
        let nRaw: usize = DriverFS.strLength(s)
        let capWords: usize = dst.count > lenSlot +% 1 ? (dst.count -% lenSlot -% 1) : 0
        let lim0: usize = nRaw < maxBytes ? nRaw : maxBytes
        let n: usize = lim0 < capWords *% 4 ? lim0 : capWords *% 4
        dst[lenSlot] = n as u32
        for k in 0..n {
            let wIdx: usize = lenSlot +% 1 +% (k / 4)
            let b = (s as *u8)[k] as u32
            dst[wIdx] = dst[wIdx] | (b << (((k & 3) *% 8) as u32))
        }
    }

    private static fun mutateOpByte(_ kind: u32) -> u8 {
        if kind == 45 || kind == 50 {
            return '>'
        }
        if kind == 46 || kind == 51 {
            return '<'
        }
        if kind == 48 {
            return '!'
        }
        if kind == 49 {
            return '='
        }
        if kind == 52 {
            return '-'
        }
        if kind == 53 {
            return '+'
        }
        0
    }

    /// Mutates one comparison/equality operator byte in-place (`==`<->`!=`, `<`<->`>`) and runs `SpecVerifier` to score kills.
    pub static fun executeSpecMutants(_ src: Span<u8>, _ toks: Span<u64>, maxMutants: usize, outCounts: inout Span<u32>) {
        if src.count == 0 || src.count > 65_536 {
            return
        }
        var mutBuf = Span<u8>(heap: 65_536)
        for i in 0..src.count {
            mutBuf[i] = src[i]
        }
        var mToks = Span<u64>(heap: 16_384)
        var scratch = Span<u8>(heap: 4096)
        var ast = Span<u32>(heap: 32_768)
        var extra = Span<u32>(heap: 32_768)
        var st = Span<u32>(stack: 16)
        var rep = Span<u32>(stack: 16)
        var tested: usize = 0
        for i in 0..toks.count {
            if tested >= maxMutants {
                break
            }
            let tk: u64 = toks[i]
            let repl: u8 = DriverDevTools.mutateOpByte(((tk >> 56) & 0xFF) as u32)
            let off = (tk & 0xFFFF_FFFF) as usize
            if repl == 0 || off >= src.count {
                continue
            }
            let orig: u8 = mutBuf[off]
            mutBuf[off] = repl
            let tn: usize = lexTokenize(mutBuf[0..src.count], &mToks, &scratch)
            let root: u32 = AstModParser.parseModule(mutBuf[0..src.count], mToks[0..tn], &ast, &extra, &st)
            let killed: bool = root == 0 || st[3] != 0 || SpecVerifier.verifyModuleSpecs(mutBuf[0..src.count], mToks[0..tn], ast, extra, moduleRoot: root, &rep) > 0
            mutBuf[off] = orig
            tested +%= 1
            outCounts[0] +%= 1
            if killed {
                outCounts[1] = outCounts[1] +% 1
            }
        }
    }

    /// Runs `al mutate [--auto] <files...>` — MutDafny spec-clause census + live FormalSAT mutation kill-score.
    pub static fun runMutate(
        t0: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 6)
        var execStats = Span<u32>(stack: 2)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let fToks: Span<u64> = tokPool[tO..(tO +% tC)]
            let beforeSpecs: u32 = stats[5]
            DriverDevTools.scanMutateFile(fSrc, fToks, &stats)
            if stats[5] > beforeSpecs && execStats[0] < 12 {
                DriverDevTools.executeSpecMutants(fSrc, fToks, maxMutants: (12 -% (execStats[0] as usize)), &execStats)
            }
        }
        DriverFS.printStr("al mutate: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" proven, ")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(" specs (")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" requires, ")
        DriverFS.printU32(stats[1])
        DriverFS.printStr(" ensures, ")
        DriverFS.printU32(stats[2])
        DriverFS.printStr(" invariants), ")
        DriverFS.printU32(stats[3])
        DriverFS.printStr(" op-mutants, executed ")
        DriverFS.printU32(execStats[1])
        DriverFS.printStr("/")
        DriverFS.printU32(execStats[0])
        DriverFS.printStr(" killed (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Runs `al lsp` — delegates to `DriverLsp.run()`.
    pub static fun runLsp() -> i32 {
        DriverLsp.run()
    }

    private static fun pipelineBoolFlag(_ a: Str) -> u32 {
        if DriverFS.strEquals(a, "--dry-run") { return 1 }
        if DriverFS.strEquals(a, "--json") { return 2 }
        if DriverFS.strEquals(a, "--no-cache") { return 8 }
        DriverFS.strEquals(a, "--affected") ? 16 : 0
    }

    private static fun parsePipelineArgs(argc: i32, _ argvPtr: *u64, outPaths: inout Span<u64>) -> u32 {
        outPaths[0] = "al.toml" as u64
        outPaths[1] = "" as u64
        outPaths[2] = "HEAD~1" as u64
        var flags: u32 = 0
        var i: usize = 2
        while i < (argc as usize) limit 64 {
            let a = argvPtr[i] as Str
            let bf: u32 = DriverDevTools.pipelineBoolFlag(a)
            if bf != 0 { flags = flags | bf }
            else if DriverFS.strEquals(a, "--since") && i +% 1 < (argc as usize) { i +%= 1
                outPaths[2] = argvPtr[i] }
            else if DriverFS.strEquals(a, "--manifest") && i +% 1 < (argc as usize) { i +%= 1
                outPaths[0] = argvPtr[i] }
            else if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") { return 4 }
            else if (a as *u8)[0] != '-' { outPaths[1] = argvPtr[i] }
            i +%= 1
        }
        flags
    }

    private static fun prunePipelineAffected(_ toml: Span<u8>, _ sinceRef: Str, meta: inout Span<u32>, counts: Span<u32>) {
        var chBuf = Span<u8>.allocate(count: 65_536)
        defer { chBuf.deallocate() }
        let chLen: usize = DriverAffected.readGitChangedFiles(sinceRef, &chBuf)
        let n = counts[0] as usize
        for i in 0..n {
            if (meta[i *% 8 +% 6] & 2) == 0 { continue }
            if !DriverAffected.stepInputsAffected(toml, stepOff: meta[i *% 8] as usize, chBuf, changedLen: chLen) {
                meta[i *% 8 +% 6] = meta[i *% 8 +% 6] & 0xFFFF_FFFD
            }
        }
    }

    /// Runs `al pipeline [name] [--manifest path] [--dry-run] [--json] [--no-cache] [--affected] [--since ref]`.
    pub static fun runPipeline(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 3)
        let flags: u32 = DriverDevTools.parsePipelineArgs(argc: argc, argv as *u64, &paths)
        if flags == 4 {
            DriverFS.printStr("usage: al pipeline [name] [--manifest al.toml] [--dry-run] [--json] [--no-cache] [--affected] [--since HEAD~1]\n")
            return 0
        }
        var toml = Span<u8>(heap: 65_536)
        let nRead: usize = DriverFS.readFileInto(paths[0] as Str, &toml, at: 0)
        if nRead == 0 || nRead == 0xFFFF_FFFF {
            DriverFS.printStr("al pipeline: cannot read manifest\n")
            return 1
        }
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        let err: u32 = DriverPipeline.planPipeline(toml[0..nRead], paths[1] as Str, &meta, &rawDeps, &pipeSteps, &counts)
        if err == 0 && (flags & 16) != 0 { DriverDevTools.prunePipelineAffected(toml[0..nRead], paths[2] as Str, &meta, counts) }
        var out = Span<u8>(heap: 32_768)
        let outLen: usize = DriverPipeline.formatPlan(toml[0..nRead], meta, counts, asJson: (flags & 2) != 0, &out)
        if err != 0 || (flags & 1) != 0 {
            let _w: bool = DriverFS.writeAll(1, out[0..outLen], byteCount: outLen)
            return err as i32
        }
        let useCache: bool = (flags & 8) == 0 && DriverPipelineCache.envCacheEnabled()
        let rc: i32 = DriverPipeline.executeWavesEx(toml[0..nRead], meta, counts, cacheDir: ".al-cache/pipeline", useCache: useCache)
        if (flags & 2) != 0 {
            let _wj: bool = DriverFS.writeAll(1, out[0..outLen], byteCount: outLen)
        } else {
            DriverFS.printStr(rc == 0 ? "al pipeline: PASS (" : "al pipeline: FAIL (")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
        }
        rc
    }

    /// Runs `al ci plan [--format ci-plan-v1] ...` or `al ci --emit-matrix [--target <group|csv>]`.
    pub static fun runCi(argc: i32, _ argv: Str) -> i32 {
        let prc: i32 = DriverCiPlan.tryRunCiPlan(argc: argc, argv)
        if prc >= 0 { return prc }
        let argvPtr = argv as *u64
        for i in 2..(argc as usize) {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") {
                DriverFS.printStr("usage: al ci <plan [--format ci-plan-v1] [--affected] [--since ref] | --emit-matrix [--target <group|csv>]>\n")
                return 0
            }
        }
        let mrc: i32 = DriverMatrix.tryRunEmitMatrix(argc: argc, argv)
        if mrc >= 0 { return mrc }
        DriverFS.printStr("usage: al ci <plan [--format ci-plan-v1] | --emit-matrix [--target <group|csv>]>\n")
        2
    }

    /// Dispatches standalone developer commands (`lsp`, `pipeline`, `ci`, `hooks`, `dev --hot`, `ctl`), returning `-1` if unmatched.
    pub static fun tryRunDevCmd(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "lsp") { return DriverDevTools.runLsp() }
        if DriverFS.strEquals(cmd, "pipeline") { return DriverDevTools.runPipeline(t0: t0, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "ci") { return DriverDevTools.runCi(argc: argc, argv) }
        if DriverFS.strEquals(cmd, "hooks") { return DriverCiPlan.runHooks(argc: argc, argv) }
        if DriverFS.strEquals(cmd, "dev") { return DriverSeamHot.tryRunDevHot(t0: t0, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "ctl") { return DriverSeamHot.runCtl(t0: t0, argc: argc, argv) }
        -1
    }
}

test "DriverDevTools detects HTML output paths and executes FormalSAT spec-clause mutants" {
    expect(DriverDevTools.isHtmlPath("docs/api.html") && !DriverDevTools.isHtmlPath("docs/api.md"))
    let src: Span<u8> = b"proven mod m\npub fun one() -> u64 spec { ensures result == 1 } { 1 }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var counts = Span<u32>(stack: 2)
    DriverDevTools.executeSpecMutants(src, toks[0..tn], maxMutants: 4, &counts)
    expect(counts[0] >= 1 && counts[1] >= 1)
}
