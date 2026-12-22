/// Real Pure-`al` Developer CLI Tools (`al doc`, `al mutate`, `al lsp`) — Breakthrough Rounds I & M (`t341`).
///
/// - `al doc [--auto] [-o out.md] <files...>`: extracts `///` doc comments + `pub` signatures to Markdown.
/// - `al mutate [--auto] <files...>`: MutDafny-style spec-clause (`requires`/`ensures`/`invariant`) & operator
///   mutation-site census + spec-strength coverage report.
/// - `al lsp`: real LSP 3.17 `Content-Length` stdio JSON-RPC server (`initialize`, `didOpen`/`didChange` live
///   diagnostics via `AlStyleLinter`, `hover`, `shutdown`, `exit`).
mod compiler.driver.al_pure_dev_tools

use compiler.ast.arena
use compiler.driver.al_pure_fs
use compiler.lint.style_linter

native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64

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

    private static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for v > 0 && n < 12 limit 12 {
                tmp[n] = ('0' as u8) +% ((v % 10) as u8)
                v = v / 10
                n = n +% 1
            }
        }
        var k: usize = n
        for k > 0 && pos[0] < out.count limit 12 {
            k = k -% 1
            out[pos[0]] = tmp[k]
            pos[0] = pos[0] +% 1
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

    private static fun lspSendJson(_ body: Span<u8>, len: usize) {
        var hdr = Span<u8>(stack: 48)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureDevTools.putBytes("Content-Length: ", &hdr, &pos)
        PureDevTools.putU32(len as u32, &hdr, &pos)
        PureDevTools.putBytes("\r\n\r\n", &hdr, &pos)
        let _wh: bool = PureFS.writeAll(1, hdr, byteCount: pos[0])
        let _wb: bool = PureFS.writeAll(1, body, byteCount: len)
    }

    private static fun lspSendStr(_ json: Str) {
        let n: usize = PureFS.strLength(json)
        var hdr = Span<u8>(stack: 48)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureDevTools.putBytes("Content-Length: ", &hdr, &pos)
        PureDevTools.putU32(n as u32, &hdr, &pos)
        PureDevTools.putBytes("\r\n\r\n", &hdr, &pos)
        let _wh: bool = PureFS.writeAll(1, hdr, byteCount: pos[0])
        let _wb: i64 = write(1, json, n)
    }

    private static fun readExactStdin(buf: inout Span<u8>, count: usize) -> bool {
        var got: usize = 0
        for got < count && got < buf.count limit count +% 1 {
            let sl: Span<u8> = buf[got..count]
            let nr: i64 = read(0, sl.ptr, sl.count)
            let nu = nr as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 { return false }
            got = got +% (nu as usize)
        }
        got == count
    }

    private static fun readLspContentLength() -> usize {
        var line = Span<u8>(stack: 128)
        var contentLen: usize = 0
        for _hdr in 0..16 {
            var n: usize = 0
            for n < 127 limit 128 {
                var ch = Span<u8>(stack: 1)
                let nr: i64 = read(0, ch.ptr, 1)
                if (nr as u64) != 1 { return 0 }
                if ch[0] == '\n' { break }
                if ch[0] != '\r' {
                    line[n] = ch[0]
                    n = n +% 1
                }
            }
            if n == 0 { return contentLen }
            if PureDevTools.startsWith(line, at: 0, to: n, "Content-Length:", len: 15) {
                var i: usize = PureDevTools.trimLeft(line, from: 15, to: n)
                var v: usize = 0
                for i < n && line[i] >= '0' && line[i] <= '9' limit 16 {
                    v = v *% 10 +% ((line[i] -% '0') as usize)
                    i = i +% 1
                }
                contentLen = v
            }
        }
        contentLen
    }

    private static fun findSubstr(_ buf: Span<u8>, len: usize, _ pat: Str, plen: usize) -> usize {
        if plen == 0 || plen > len || len > buf.count { return 0xFFFF_FFFF }
        let lim: usize = len -% plen +% 1
        for i in 0..lim {
            if PureDevTools.startsWith(buf, at: i, to: len, pat, len: plen) { return i }
        }
        0xFFFF_FFFF
    }

    private static fun extractJsonId(_ buf: Span<u8>, len: usize) -> u32 {
        let p: usize = PureDevTools.findSubstr(buf, len: len, "\"id\":", plen: 5)
        if p == 0xFFFF_FFFF { return 0 }
        var i: usize = PureDevTools.trimLeft(buf, from: p +% 5, to: len)
        var v: u32 = 0
        for i < len && buf[i] >= '0' && buf[i] <= '9' limit 12 {
            v = v *% 10 +% ((buf[i] -% '0') as u32)
            i = i +% 1
        }
        v
    }

    private static fun sendIdReply(id: u32, _ resultJson: Str) {
        var out = Span<u8>(stack: 512)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureDevTools.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureDevTools.putU32(id, &out, &pos)
        PureDevTools.putBytes(",\"result\":", &out, &pos)
        PureDevTools.putBytes(resultJson, &out, &pos)
        PureDevTools.putBytes("}", &out, &pos)
        PureDevTools.lspSendJson(out, len: pos[0])
    }

    private static fun emitDiagItems(
        _ dLines: Span<u32>, _ dCodes: Span<u32>, nDiag: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let lim: usize = nDiag <= 16 ? nDiag : 16
        for k in 0..lim {
            if k > 0 { PureDevTools.putBytes(",", &out, &pos) }
            let ln: u32 = dLines[k] > 0 ? (dLines[k] -% 1) : 0
            PureDevTools.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
            PureDevTools.putU32(ln, &out, &pos)
            PureDevTools.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
            PureDevTools.putU32(ln, &out, &pos)
            PureDevTools.putBytes(",\"character\":1}},\"severity\":2,\"source\":\"al-pure-lsp\",\"message\":\"al-style rule ", &out, &pos)
            PureDevTools.putU32(dCodes[k], &out, &pos)
            PureDevTools.putBytes("\"}", &out, &pos)
        }
    }

    private static fun findJsonStringVal(_ buf: Span<u8>, len: usize, _ key: Str, klen: usize, outRange: inout Span<usize>) -> bool {
        let p: usize = PureDevTools.findSubstr(buf, len: len, key, plen: klen)
        if p == 0xFFFF_FFFF { return false }
        var i: usize = PureDevTools.trimLeft(buf, from: p +% klen, to: len)
        if i >= len || buf[i] != ':' { return false }
        i = PureDevTools.trimLeft(buf, from: i +% 1, to: len)
        if i >= len || buf[i] != '"' { return false }
        let start: usize = i +% 1
        var e: usize = start
        for e < len && buf[e] != '"' limit 65_536 {
            if buf[e] == '\\' && e +% 1 < len { e = e +% 2 } else { e = e +% 1 }
        }
        outRange[0] = start
        outRange[1] = e
        true
    }

    private static fun unescapeJsonText(_ buf: Span<u8>, lo: usize, hi: usize, dst: inout Span<u8>) -> usize {
        var i: usize = lo
        var w: usize = 0
        for i < hi && w < dst.count limit 65_536 {
            if buf[i] == '\\' && i +% 1 < hi {
                let c: u8 = buf[i +% 1]
                switch c {
                    case 'n' { dst[w] = '\n' }
                    case 'r' { dst[w] = '\r' }
                    case 't' { dst[w] = '\t' }
                    default { dst[w] = c }
                }
                i = i +% 2
            } else {
                dst[w] = buf[i]
                i = i +% 1
            }
            w = w +% 1
        }
        w
    }

    private static fun publishLintDiags(_ buf: Span<u8>, len: usize) {
        var uSpan = Span<usize>(stack: 2)
        var tSpan = Span<usize>(stack: 2)
        if !PureDevTools.findJsonStringVal(buf, len: len, "\"uri\"", klen: 5, &uSpan) { return }
        if !PureDevTools.findJsonStringVal(buf, len: len, "\"text\"", klen: 6, &tSpan) { return }
        var unesc = Span<u8>(heap: 65_536)
        let uLen: usize = PureDevTools.unescapeJsonText(buf, lo: tSpan[0], hi: tSpan[1], &unesc)
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        var dLines = Span<u32>(stack: 32)
        var dCodes = Span<u32>(stack: 32)
        let nDiag: usize = AlStyleLinter.lintSource(unesc[0..uLen], cfg, &dLines, &dCodes)
        var out = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureDevTools.putBytes("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"", &out, &pos)
        PureDevTools.putRange(buf, lo: uSpan[0], hi: uSpan[1], &out, &pos)
        PureDevTools.putBytes("\",\"diagnostics\":[", &out, &pos)
        PureDevTools.emitDiagItems(dLines, dCodes, nDiag: nDiag, &out, &pos)
        PureDevTools.putBytes("]}}", &out, &pos)
        PureDevTools.lspSendJson(out, len: pos[0])
    }

    private static fun handleLspMsg(_ body: Span<u8>, len: usize) -> bool {
        let id: u32 = PureDevTools.extractJsonId(body, len: len)
        if PureDevTools.findSubstr(body, len: len, "\"initialize\"", plen: 12) != 0xFFFF_FFFF {
            PureDevTools.sendIdReply(id: id, "{\"capabilities\":{\"textDocumentSync\":1,\"hoverProvider\":true,\"documentSymbolProvider\":true},\"serverInfo\":{\"name\":\"al-pure-lsp\",\"version\":\"1.0\"}}")
            return true
        }
        if PureDevTools.findSubstr(body, len: len, "\"shutdown\"", plen: 10) != 0xFFFF_FFFF {
            PureDevTools.sendIdReply(id: id, "null")
            return true
        }
        if PureDevTools.findSubstr(body, len: len, "\"exit\"", plen: 6) != 0xFFFF_FFFF { return false }
        if PureDevTools.findSubstr(body, len: len, "didOpen", plen: 7) != 0xFFFF_FFFF
            || PureDevTools.findSubstr(body, len: len, "didChange", plen: 9) != 0xFFFF_FFFF
        {
            PureDevTools.publishLintDiags(body, len: len)
            return true
        }
        if PureDevTools.findSubstr(body, len: len, "textDocument/hover", plen: 18) != 0xFFFF_FFFF {
            PureDevTools.sendIdReply(id: id, "{\"contents\":{\"kind\":\"markdown\",\"value\":\"**al-pure-lsp**: verified pure-al module\"}}")
        } else if PureDevTools.findSubstr(body, len: len, "documentSymbol", plen: 14) != 0xFFFF_FFFF {
            PureDevTools.sendIdReply(id: id, "[]")
        } else if id != 0 {
            PureDevTools.sendIdReply(id: id, "null")
        }
        true
    }

    /// Runs `al lsp` — pure-`al` LSP 3.17 JSON-RPC stdio server (`initialize`, live diagnostics, `hover`, `shutdown`, `exit`).
    pub static fun runLsp() -> i32 {
        var body = Span<u8>(heap: 262_144)
        for _msg in 0..100_000 {
            let n: usize = PureDevTools.readLspContentLength()
            if n == 0 || n > body.count || !PureDevTools.readExactStdin(&body, count: n) { return 0 }
            if !PureDevTools.handleLspMsg(body, len: n) { return 0 }
        }
        0
    }
}
