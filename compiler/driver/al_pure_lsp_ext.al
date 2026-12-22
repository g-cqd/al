/// LSP 3.17 Extended Handlers (`al lsp 1.2`): `textDocument/definition` & `textDocument/formatting` (`t348`).
mod compiler.driver.al_pure_lsp_ext

use compiler.driver.al_pure_fs
use compiler.lint.formatter
use compiler.lint.style_linter

pub struct PureLspExt {
    pub static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }

    pub static fun putRangeJson(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < src.count && pos[0] +% 2 < out.count limit 65_536 {
            let b: u8 = src[i]
            if b == '"' || b == '\\' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = b
                pos[0] = pos[0] +% 2
            } else if b == '\n' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = 'n'
                pos[0] = pos[0] +% 2
            } else if b == '\t' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = 't'
                pos[0] = pos[0] +% 2
            } else if b != '\r' {
                out[pos[0]] = b
                pos[0] = pos[0] +% 1
            }
            i = i +% 1
        }
    }

    pub static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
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

    pub static fun sendJson(_ body: Span<u8>, len: usize) {
        var hdr = Span<u8>(stack: 48)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("Content-Length: ", &hdr, &pos)
        PureLspExt.putU32(len as u32, &hdr, &pos)
        PureLspExt.putBytes("\r\n\r\n", &hdr, &pos)
        let _wh: bool = PureFS.writeAll(1, hdr, byteCount: pos[0])
        let _wb: bool = PureFS.writeAll(1, body, byteCount: len)
    }

    /// Handles `textDocument/definition`: jumps to declaration line & column for identifier at `(line, character)`.
    pub static fun sendDefinitionResult(
        id: u32, _ uriBuf: Span<u8>, uriLen: usize, found: bool, defLine: u32, defStartCh: u32, defEndCh: u32
    ) {
        var out = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        if !found {
            PureLspExt.putBytes(",\"result\":null}", &out, &pos)
            PureLspExt.sendJson(out, len: pos[0])
            return
        }
        PureLspExt.putBytes(",\"result\":{\"uri\":\"", &out, &pos)
        PureLspExt.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        PureLspExt.putBytes("\",\"range\":{\"start\":{\"line\":", &out, &pos)
        PureLspExt.putU32(defLine, &out, &pos)
        PureLspExt.putBytes(",\"character\":", &out, &pos)
        PureLspExt.putU32(defStartCh, &out, &pos)
        PureLspExt.putBytes("},\"end\":{\"line\":", &out, &pos)
        PureLspExt.putU32(defLine, &out, &pos)
        PureLspExt.putBytes(",\"character\":", &out, &pos)
        PureLspExt.putU32(defEndCh, &out, &pos)
        PureLspExt.putBytes("}}}}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }

    /// Handles `textDocument/formatting`: formats the active document via `AlFormatter` and emits a full-doc `TextEdit`.
    pub static fun handleFormatting(id: u32, _ doc: Span<u8>, docLen: usize) {
        if docLen == 0 {
            var empty = Span<u8>(stack: 64)
            var pos = Span<usize>(stack: 1)
            pos[0] = 0
            PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &empty, &pos)
            PureLspExt.putU32(id, &empty, &pos)
            PureLspExt.putBytes(",\"result\":[]}", &empty, &pos)
            PureLspExt.sendJson(empty, len: pos[0])
            return
        }
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        var fmt = Span<u8>(heap: 131_072)
        let nFmt: usize = AlFormatter.formatSource(doc[0..docLen], &fmt, cfg)
        var out = Span<u8>(heap: 262_144)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        PureLspExt.putBytes(",\"result\":[{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":999999,\"character\":0}},\"newText\":\"", &out, &pos)
        PureLspExt.putRangeJson(fmt, lo: 0, hi: nFmt, &out, &pos)
        PureLspExt.putBytes("\"}]}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }
}

test "PureLspExt serializes JSON bytes, u32 decimals and escaped string ranges" {
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 1)
    pos[0] = 0
    PureLspExt.putBytes("id=", &out, &pos)
    PureLspExt.putU32(420, &out, &pos)
    expect(pos[0] == 6 && out[3] == 52 && out[4] == 50 && out[5] == 48)
    let raw: Span<u8> = b"a\"b\nc"
    pos[0] = 0
    PureLspExt.putRangeJson(raw, lo: 0, hi: raw.count, &out, &pos)
    expect(pos[0] == 7 && out[1] == 92 && out[2] == 34 && out[4] == 92 && out[5] == 110)
}
