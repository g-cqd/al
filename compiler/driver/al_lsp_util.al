/// Shared JSON-RPC Framing, Text-Scanning, and Declaration-Parsing Utilities for `al lsp`.
///
/// Centralizes pure text/JSON primitives used by both `DriverLsp` and `DriverLspExt` so
/// neither server handler duplicates low-level scanning, escaping, or modifier skipping.
mod compiler.driver.al_lsp_util

use compiler.driver.al_fs

/// Shared stateless LSP JSON-RPC and document-scanning utilities.
pub struct DriverLspUtil {
    /// Copies null-terminated ASCII bytes of `s` into `out[pos[0]..]` and advances `pos[0]`.
    pub static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun putJsonCtrl(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] +% 6 >= out.count { return }
        let hiN: u8 = (b >> 4) & 15
        let loN: u8 = b & 15
        out[pos[0]] = '\\'
        out[pos[0] +% 1] = 'u'
        out[pos[0] +% 2] = '0'
        out[pos[0] +% 3] = '0'
        out[pos[0] +% 4] = hiN < 10 ? (48 +% hiN) : (87 +% hiN)
        out[pos[0] +% 5] = loN < 10 ? (48 +% loN) : (87 +% loN)
        pos[0] +%= 6
    }

    /// Appends `src[lo..hi)` into `out` with JSON string escaping (`"`, `\`, `\n`, `\t`, `\u00XX`).
    pub static fun putRangeJson(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < src.count && pos[0] +% 2 < out.count limit 65_536 {
            let b: u8 = src[i]
            if b == '"' || b == '\\' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = b
                pos[0] +%= 2
            } else if b == '\n' || b == '\t' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = b == '\n' ? 'n' : 't'
                pos[0] +%= 2
            } else if b >= 32 {
                out[pos[0]] = b
                pos[0] +%= 1
            } else if b != '\r' {
                DriverLspUtil.putJsonCtrl(b, &out, &pos)
            }
            i +%= 1
        }
    }

    /// Appends unsigned base-10 ASCII digits of `val` into `out[pos[0]..]`.
    pub static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            while v > 0 && n < 12 limit 12 {
                tmp[n] = ('0' as u8) +% ((v % 10) as u8)
                v = v / 10
                n +%= 1
            }
        }
        var k: usize = n
        while k > 0 && pos[0] < out.count limit 12 {
            k -%= 1
            out[pos[0]] = tmp[k]
            pos[0] +%= 1
        }
    }

    /// Writes a JSON-RPC `Content-Length` framed payload to standard output.
    pub static fun sendJson(_ body: Span<u8>, len: usize) {
        var hdr = Span<u8>(stack: 48)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("Content-Length: ", &hdr, &pos)
        DriverLspUtil.putU32(len as u32, &hdr, &pos)
        DriverLspUtil.putBytes("\r\n\r\n", &hdr, &pos)
        let _wh: bool = DriverFS.writeAll(1, hdr, byteCount: pos[0])
        let _wb: bool = DriverFS.writeAll(1, body, byteCount: len)
    }

    /// Sends a JSON-RPC response containing `resultJson` for request `id`.
    pub static fun sendIdReply(id: u32, _ resultJson: Str) {
        var out = Span<u8>(stack: 512)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":", &out, &pos)
        DriverLspUtil.putBytes(resultJson, &out, &pos)
        DriverLspUtil.putBytes("}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    /// Returns `true` for ASCII identifier bytes (`[A-Za-z0-9_]`).
    pub static fun isIdent(_ b: u8) -> bool {
        (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
    }

    /// Advances past leading spaces and tabs within `s[lo..hi)`.
    pub static fun trimL(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    /// Returns the index of the next `\n` byte within `s[lo..hi)`, or `hi` if none.
    pub static fun lineEnd(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && s[i] != '\n' limit 4096 {
            i +%= 1
        }
        i
    }

    /// Returns `true` when `s[lo..hi)` begins with the first `len` bytes of `pat`.
    pub static fun starts(_ s: Span<u8>, at lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool {
        if lo +% len > hi || lo +% len > s.count {
            return false
        }
        for i in 0..len {
            if s[lo +% i] != (pat as *u8)[i] {
                return false
            }
        }
        true
    }

    /// Finds the first offset of `pat[0..plen)` inside `buf[0..len)`, or `0xFFFF_FFFF`.
    pub static fun findSubstr(_ buf: Span<u8>, len: usize, _ pat: Str, plen: usize) -> usize {
        if plen == 0 || plen > len || len > buf.count {
            return 0xFFFF_FFFF
        }
        let lim: usize = len -% plen +% 1
        for i in 0..lim {
            if DriverLspUtil.starts(buf, at: i, to: len, pat, len: plen) {
                return i
            }
        }
        0xFFFF_FFFF
    }

    /// Returns `true` when slices `a[lo1..hi1)` and `b[lo2..hi2)` contain identical bytes.
    pub static fun spanEq(_ a: Span<u8>, lo1: usize, hi1: usize, _ b: Span<u8>, lo2: usize, hi2: usize) -> bool {
        if hi1 -% lo1 != hi2 -% lo2 {
            return false
        }
        let n: usize = hi1 -% lo1
        for i in 0..n {
            if a[lo1 +% i] != b[lo2 +% i] {
                return false
            }
        }
        true
    }

    /// Returns `true` when `word[wLo..wHi)` begins with `pfx[pLo..pHi)`.
    pub static fun hasPrefix(_ word: Span<u8>, wLo: usize, wHi: usize, _ pfx: Span<u8>, pLo: usize, pHi: usize) -> bool {
        let pn: usize = pHi -% pLo
        if pn == 0 {
            return true
        }
        if wHi -% wLo < pn {
            return false
        }
        for i in 0..pn {
            if word[wLo +% i] != pfx[pLo +% i] {
                return false
            }
        }
        true
    }

    /// Extracts an unsigned integer JSON field value for `key` from `buf[0..len)`, or `0` if absent.
    pub static fun extractJsonU32(_ buf: Span<u8>, len: usize, _ key: Str, klen: usize) -> u32 {
        let p: usize = DriverLspUtil.findSubstr(buf, len: len, key, plen: klen)
        if p == 0xFFFF_FFFF {
            return 0
        }
        var i: usize = DriverLspUtil.trimL(buf, from: p +% klen, to: len)
        if i >= len || buf[i] != ':' {
            return 0
        }
        i = DriverLspUtil.trimL(buf, from: i +% 1, to: len)
        var v: u32 = 0
        while i < len && buf[i] >= '0' && buf[i] <= '9' limit 12 {
            v = v *% 10 +% ((buf[i] -% '0') as u32)
            i +%= 1
        }
        v
    }

    /// Locates the raw unquoted byte range of string JSON field `key` in `buf[0..len)`.
    pub static fun findJsonStringVal(_ buf: Span<u8>, len: usize, _ key: Str, klen: usize, outRange: inout Span<usize>) -> bool {
        let p: usize = DriverLspUtil.findSubstr(buf, len: len, key, plen: klen)
        if p == 0xFFFF_FFFF {
            return false
        }
        var i: usize = DriverLspUtil.trimL(buf, from: p +% klen, to: len)
        if i >= len || buf[i] != ':' {
            return false
        }
        i = DriverLspUtil.trimL(buf, from: i +% 1, to: len)
        if i >= len || buf[i] != '"' {
            return false
        }
        let start: usize = i +% 1
        var e: usize = start
        while e < len && buf[e] != '"' limit 65_536 {
            if buf[e] == '\\' && e +% 1 < len {
                e +%= 2
            } else {
                e +%= 1
            }
        }
        outRange[0] = start
        outRange[1] = e
        true
    }

    /// Decodes JSON string escapes (`\n`, `\r`, `\t`, `\"`, `\\`) from `buf[lo..hi)` into `dst`.
    pub static fun unescapeJsonText(_ buf: Span<u8>, lo: usize, hi: usize, dst: inout Span<u8>) -> usize {
        var i: usize = lo
        var w: usize = 0
        while i < hi && w < dst.count limit 65_536 {
            if buf[i] == '\\' && i +% 1 < hi {
                switch buf[i +% 1] {
                    case 'n' { dst[w] = '\n' }
                    case 'r' { dst[w] = '\r' }
                    case 't' { dst[w] = '\t' }
                    default { dst[w] = buf[i +% 1] }
                }
                i +%= 2
            } else {
                dst[w] = buf[i]
                i +%= 1
            }
            w +%= 1
        }
        w
    }

    private static fun skipDeclModifiers(_ doc: Span<u8>, lo: usize, hi: usize) -> usize {
        var c: usize = lo
        if DriverLspUtil.starts(doc, at: c, to: hi, "pub ", len: 4) {
            c +%= 4
        } else if DriverLspUtil.starts(doc, at: c, to: hi, "private ", len: 8) {
            c +%= 8
        }
        if DriverLspUtil.starts(doc, at: c, to: hi, "static ", len: 7) {
            c +%= 7
        }
        if DriverLspUtil.starts(doc, at: c, to: hi, "mutating ", len: 9) {
            c +%= 9
        }
        c
    }

    /// Parses a declaration header (`struct`/`enum`/`protocol`/`fun`) on `doc[lo..hi)`.
    /// Returns the LSP symbol kind (`23`/`10`/`11`/`12`) when `isSymbolKind` is `true`, or completion kind (`23`/`13`/`8`/`3`) otherwise.
    pub static fun parseDeclOnLine(_ doc: Span<u8>, lo: usize, hi: usize, isSymbolKind: bool, nameR: inout Span<usize>) -> u32 {
        var c: usize = DriverLspUtil.skipDeclModifiers(doc, lo: lo, hi: hi)
        var kind: u32 = 0
        if DriverLspUtil.starts(doc, at: c, to: hi, "struct ", len: 7) {
            c +%= 7
            kind = 23
        } else if DriverLspUtil.starts(doc, at: c, to: hi, "enum ", len: 5) {
            c +%= 5
            kind = isSymbolKind ? 10 : 13
        } else if DriverLspUtil.starts(doc, at: c, to: hi, "protocol ", len: 9) {
            c +%= 9
            kind = isSymbolKind ? 11 : 8
        } else if DriverLspUtil.starts(doc, at: c, to: hi, "fun ", len: 4) {
            c +%= 4
            kind = isSymbolKind ? 12 : 3
        } else {
            return 0
        }
        c = DriverLspUtil.trimL(doc, from: c, to: hi)
        var e: usize = c
        while e < hi && DriverLspUtil.isIdent(doc[e]) limit 128 {
            e +%= 1
        }
        if e <= c {
            return 0
        }
        nameR[0] = c
        nameR[1] = e
        kind
    }

    /// Converts a UTF-16 code-unit column (`targetUtf16`) on `doc[lineStart..lineEnd)` into its exact UTF-8 byte offset.
    /// Non-BMP characters (`b >= 0xF0`, e.g. emoji) advance by 4 UTF-8 bytes and 2 UTF-16 code units (surrogate pair).
    pub static fun utf16ColToByteOffset(_ doc: Span<u8>, lineStart: usize, lineEnd: usize, targetUtf16: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = lineStart
        var col: u32 = 0
        let hi: usize = lineEnd <= doc.count ? lineEnd : doc.count
        while i < hi && col < targetUtf16 limit 4096 {
            let b: u8 = doc[i]
            let bStep: usize = b < 0x80 ? 1 : (b >= 0xF0 ? 4 : (b >= 0xE0 ? 3 : (b >= 0xC0 ? 2 : 1)))
            let u16Step: u32 = b >= 0xF0 ? 2 : 1
            if col +% u16Step > targetUtf16 {
                break
            }
            col +%= u16Step
            i = (i +% bStep <= hi) ? (i +% bStep) : hi
        }
        i
    }

    /// Converts a UTF-8 byte offset `bytePos` on the line starting at `lineStart` into its exact UTF-16 code-unit column.
    /// Non-BMP characters (`b >= 0xF0`, e.g. emoji) count as 2 UTF-16 code units (surrogate pair).
    pub static fun byteOffsetToUtf16Col(_ doc: Span<u8>, lineStart: usize, bytePos: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        var i: usize = lineStart
        var col: u32 = 0
        let hi: usize = bytePos <= doc.count ? bytePos : doc.count
        while i < hi limit 4096 {
            let b: u8 = doc[i]
            let bStep: usize = b < 0x80 ? 1 : (b >= 0xF0 ? 4 : (b >= 0xE0 ? 3 : (b >= 0xC0 ? 2 : 1)))
            col +%= b >= 0xF0 ? 2 : 1
            i = (i +% bStep <= hi) ? (i +% bStep) : hi
        }
        col
    }

    /// Locates the identifier spanning UTF-16 position `(targetLine, targetChar)` inside `doc[0..docLen)`.
    pub static fun findWordAtPos(_ doc: Span<u8>, docLen: usize, targetLine: u32, targetChar: u32, outWord: inout Span<usize>) -> bool {
        var cur: usize = 0
        var ln: u32 = 0
        while cur < docLen && ln < targetLine limit 4096 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            cur = eol < docLen ? (eol +% 1) : docLen
            ln +%= 1
        }
        let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
        let at: usize = DriverLspUtil.utf16ColToByteOffset(doc, lineStart: cur, lineEnd: eol, targetUtf16: targetChar)
        if at >= eol || !DriverLspUtil.isIdent(doc[at]) {
            return false
        }
        var ws: usize = at
        while ws > cur && DriverLspUtil.isIdent(doc[ws -% 1]) limit 128 {
            ws -%= 1
        }
        var we: usize = at
        while we < eol && DriverLspUtil.isIdent(doc[we]) limit 128 {
            we +%= 1
        }
        outWord[0] = ws
        outWord[1] = we
        we > ws
    }

    /// Converts a `use <mod.path>` slice into a relative `.al` file path (for example `al.std.io.path` -> `std/io/path.al`).
    pub static fun resolveUseRelPath(_ doc: Span<u8>, lo: usize, hi: usize, pathBuf: inout Span<u8>) -> usize {
        var i: usize = lo
        if DriverLspUtil.starts(doc, at: i, to: hi, "al.std.", len: 7) {
            i +%= 3
        }
        var p: usize = 0
        while i < hi && p +% 8 < pathBuf.count limit 256 {
            let b: u8 = doc[i]
            if b == ' ' || b == '\t' || b == '\r' || b == '/' {
                break
            }
            pathBuf[p] = b == '.' ? ('/' as u8) : b
            p +%= 1
            i +%= 1
        }
        if p == 0 {
            return 0
        }
        pathBuf[p] = '.'
        pathBuf[p +% 1] = 'a'
        pathBuf[p +% 2] = 'l'
        pathBuf[p +% 3] = 0
        p +% 3
    }
    /// Computes a 64-bit FNV-1a digest over `src[lo..hi)`.
    pub static fun fnvHashRange(_ src: Span<u8>, lo: usize, hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        var i: usize = lo
        let lim: usize = hi <= src.count ? hi : src.count
        while i < lim limit 65_536 {
            h = (h ^ (src[i] as u64)) *% 0x0100_0000_01B3
            i +%= 1
        }
        h
    }

    /// Mixes token bytes `src[lo..hi)` plus a `0xFF` token separator into FNV-1a state `h0`.
    pub static fun mixTokenHash(h0: u64, _ src: Span<u8>, lo: usize, hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = h0
        var i: usize = lo
        while i < hi && i < src.count limit 4096 {
            h = (h ^ (src[i] as u64)) *% 0x0100_0000_01B3
            i +%= 1
        }
        (h ^ 0xFF) *% 0x0100_0000_01B3
    }

    /// Scans the end offset of a string/char literal, identifier, or single punctuator starting at `i`.
    pub static fun scanSemanticTokenEnd(_ src: Span<u8>, from i: usize, to n: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if i >= n { return n }
        let b: u8 = src[i]
        if b == '"' || b == '\'' {
            var e: usize = i +% 1
            while e < n limit 4096 {
                if src[e] == '\\' && e +% 1 < n { e +%= 2 }
                else if src[e] == b { return e +% 1 }
                else { e +%= 1 }
            }
            return n
        }
        if DriverLspUtil.isIdent(b) {
            var e: usize = i +% 1
            while e < n && DriverLspUtil.isIdent(src[e]) limit 256 { e +%= 1 }
            return e
        }
        i +% 1
    }
}

test "DriverLspUtil encodes JSON, extracts fields, locates identifiers, and resolves use paths" {
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 1)
    DriverLspUtil.putBytes("id=", &out, &pos)
    DriverLspUtil.putU32(420, &out, &pos)
    expect(pos[0] == 6 && out[3] == '4' && out[4] == '2' && out[5] == '0')

    let json: Span<u8> = b"{\"id\": 17, \"newName\": \"renamed\"}"
    expect(DriverLspUtil.extractJsonU32(json, len: json.count, "\"id\"", klen: 4) == 17)
    var ns = Span<usize>(stack: 2)
    expect(DriverLspUtil.findJsonStringVal(json, len: json.count, "\"newName\"", klen: 9, &ns))
    expect(ns[1] -% ns[0] == 7)

    let imp: Span<u8> = b"al.std.io.path"
    var pbuf = Span<u8>(stack: 64)
    let pn: usize = DriverLspUtil.resolveUseRelPath(imp, lo: 0, hi: imp.count, &pbuf)
    expect(pn == 14 && pbuf[0] == 's' && pbuf[3] == '/' && pbuf[11] == '.' && pbuf[13] == 'l')

    // AL-BUG-26: UTF-16 code-unit <-> UTF-8 byte offset across 2-byte (`é`), 3-byte (`中`), and 4-byte emoji (`🚀`)
    // Line: "// " (3) + "é" (2B, 1 u16) + "中" (3B, 1 u16) + "🚀" (4B, 2 u16) + " foo" (4B, 4 u16)
    var line = Span<u8>(stack: 20)
    line[0] = '/'
    line[1] = '/'
    line[2] = ' '
    line[3] = 0xC3
    line[4] = 0xA9
    line[5] = 0xE4
    line[6] = 0xB8
    line[7] = 0xAD
    line[8] = 0xF0
    line[9] = 0x9F
    line[10] = 0x9A
    line[11] = 0x80
    line[12] = ' '
    line[13] = 'f'
    line[14] = 'o'
    line[15] = 'o'
    // Byte 13 ('f') -> UTF-16 col = 3 + 1 + 1 + 2 + 1 = 8
    expect(DriverLspUtil.byteOffsetToUtf16Col(line, lineStart: 0, bytePos: 13) == 8)
    expect(DriverLspUtil.byteOffsetToUtf16Col(line, lineStart: 0, bytePos: 16) == 11)
    expect(DriverLspUtil.utf16ColToByteOffset(line, lineStart: 0, lineEnd: 16, targetUtf16: 8) == 13)
    // Mid-surrogate-pair (col 6 inside 🚀 at cols 5..7) clamps to byte 8
    expect(DriverLspUtil.utf16ColToByteOffset(line, lineStart: 0, lineEnd: 16, targetUtf16: 6) == 8)
    var wSpan = Span<usize>(stack: 2)
    expect(DriverLspUtil.findWordAtPos(line, docLen: 16, targetLine: 0, targetChar: 9, &wSpan))
    expect(wSpan[0] == 13 && wSpan[1] == 16)
}
