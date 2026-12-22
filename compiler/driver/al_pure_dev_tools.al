/// Real Pure-`al` Developer CLI Tools (`al doc`, `al mutate`, `al lsp`) — Breakthrough Rounds I & M (`t341` / `t345`).
///
/// - `al doc [--auto] [-o out.md] <files...>`: extracts `///` doc comments + `pub` signatures to Markdown.
/// - `al mutate [--auto] <files...>`: MutDafny-style spec-clause (`requires`/`ensures`/`invariant`) & operator
///   mutation-site census + spec-strength coverage report.
/// - `al lsp`: delegates to `PureLsp.run()` (LSP 3.17 JSON-RPC stdio server).
mod compiler.driver.al_pure_dev_tools

use compiler.ast.arena
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_lsp

pub struct PureDevTools {
    private static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }

    private static fun putRange(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < src.count && pos[0] < out.count limit 4096 {
            out[pos[0]] = src[i]
            pos[0] = pos[0] +% 1
            i = i +% 1
        }
    }

    private static fun findLineEnd(_ src: Span<u8>, from lo: usize) -> usize {
        var i: usize = lo
        for i < src.count && src[i] != '\n' limit 4096 { i = i +% 1 }
        i
    }

    private static fun trimLeft(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 { i = i +% 1 }
        i
    }

    private static fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool {
        if lo +% len > hi || lo +% len > src.count { return false }
        for i in 0..len {
            if src[lo +% i] != unsafe { UnsafeRawBuffer.stringByte(pat, at: i as u64) } { return false }
        }
        true
    }

    private static fun scanDocFile(
        _ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        var cur: usize = 0
        var prevDoc = false
        for cur < src.count limit 2048 {
            let eol: usize = PureDevTools.findLineEnd(src, from: cur)
            let lo: usize = PureDevTools.trimLeft(src, from: cur, to: eol)
            if PureDevTools.startsWith(src, at: lo, to: eol, "///", len: 3) {
                prevDoc = true
                PureDevTools.putBytes("> ", &out, &pos)
                let dLo: usize = PureDevTools.trimLeft(src, from: lo +% 3, to: eol)
                PureDevTools.putRange(src, lo: dLo, hi: eol, &out, &pos)
                PureDevTools.putBytes("\n", &out, &pos)
            } else if PureDevTools.startsWith(src, at: lo, to: eol, "pub ", len: 4) {
                stats[0] = stats[0] +% 1
                if prevDoc { stats[1] = stats[1] +% 1 }
                PureDevTools.putBytes("- `", &out, &pos)
                PureDevTools.putRange(src, lo: lo, hi: eol, &out, &pos)
                PureDevTools.putBytes("`\n", &out, &pos)
                prevDoc = false
            } else if lo < eol {
                prevDoc = false
            }
            cur = eol < src.count ? (eol +% 1) : src.count
        }
    }

    /// Runs `al doc [--auto] [-o out.md] <files...>` extracting `///` + `pub` Markdown documentation.
    pub static fun runDoc(
        t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>
    ) -> i32 {
        var out = Span<u8>(heap: 524_288)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var stats = Span<u32>(stack: 4)
        PureDevTools.putBytes("# al API Documentation\n\n", &out, &pos)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let pOff = pathOffs[fi] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            PureDevTools.putBytes("## ", &out, &pos)
            var pi: usize = pOff
            for pi < pathPool.count && pathPool[pi] != 0 && pos[0] < out.count limit 512 {
                out[pos[0]] = pathPool[pi]
                pos[0] = pos[0] +% 1
                pi = pi +% 1
            }
            PureDevTools.putBytes("\n\n", &out, &pos)
            PureDevTools.scanDocFile(srcPool[sOff..(sOff +% sLen)], &out, &pos, &stats)
            PureDevTools.putBytes("\n", &out, &pos)
        }
        let hasOut: bool = PureFS.strLength(outPath) > 0 && !PureFS.strEquals(outPath, "a.out")
        if hasOut {
            let _ok: bool = PureFS.writeFile(outPath, out, byteCount: pos[0])
        }
        PureFS.printStr("al-pure-doc: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(stats[0])
        PureFS.printStr(" pub-decls (")
        PureFS.printU32(stats[1])
        PureFS.printStr(" documented, ")
        PureFS.printU32(pos[0] as u32)
        PureFS.printStr(" B md, ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    private static fun classifyMutateWord(_ src: Span<u8>, _ tk: u64, stats: inout Span<u32>) {
        if AstArena.tokenIsWord(src, tk, 0x7365726975716572, len: 8) { stats[0] = stats[0] +% 1 }
        else if AstArena.tokenIsWord(src, tk, 0x73657275736E65, len: 7) { stats[1] = stats[1] +% 1 }
        else if AstArena.tokenIsLongWord(src, tk, 0x6E61697261766E69, 0x74, len: 9) { stats[2] = stats[2] +% 1 }
        else if AstArena.tokenIsWord(src, tk, 0x6E65766F7270, len: 6) { stats[4] = stats[4] +% 1 }
        else if AstArena.tokenIsWord(src, tk, 0x63657073, len: 4) { stats[5] = stats[5] +% 1 }
    }

    private static fun scanMutateFile(_ src: Span<u8>, _ toks: Span<u64>, stats: inout Span<u32>) {
        // stats: [0]=requires, [1]=ensures, [2]=invariants, [3]=opSites, [4]=provenMods, [5]=specBlocks
        for i in 0..toks.count {
            let tk: u64 = toks[i]
            let kind = ((tk >> 56) & 0xFF) as u32
            if kind == 25 || kind == 26 || kind == 90 {
                PureDevTools.classifyMutateWord(src, tk, &stats)
            } else if (kind >= 45 && kind <= 56) || kind == 66 || kind == 67 {
                stats[3] = stats[3] +% 1
            }
        }
    }

    /// Runs `al mutate [--auto] <files...>` — MutDafny spec-clause & operator mutation census (Breakthrough M).
    pub static fun runMutate(
        t0: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 6)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            PureDevTools.scanMutateFile(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &stats)
        }
        PureFS.printStr("al-pure-mutate: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(stats[4])
        PureFS.printStr(" proven, ")
        PureFS.printU32(stats[5])
        PureFS.printStr(" specs (")
        PureFS.printU32(stats[0])
        PureFS.printStr(" requires, ")
        PureFS.printU32(stats[1])
        PureFS.printStr(" ensures, ")
        PureFS.printU32(stats[2])
        PureFS.printStr(" invariants), ")
        PureFS.printU32(stats[3])
        PureFS.printStr(" op-mutants (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    /// Runs `al lsp` — delegates to `PureLsp.run()`.
    pub static fun runLsp() -> i32 {
        PureLsp.run()
    }
}
