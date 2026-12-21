/// Shared pure-`al` string-literal decoder (`compiler/emit/string_decode.al`).
///
/// Decodes all `al` string literal forms identically across LLVM binary C-API (`al_pure_capi_decl`),
/// LLVM textual IR (`llvm_render_names`), `.utf8` length calculation (`llvm_expr_p4`), and C11 emit:
/// - Standard `"..."` strings with `\n`, `\r`, `\t`, `\0`, `\\`, `\"`, `\'` escapes.
/// - Raw `#"..."#` / `##"..."##` strings (suppresses `\` escapes unless preceded by matching `#` count).
/// - Multiline `"""..."""` and raw multiline `#"""..."""#` strings with Swift-style closing-delimiter
///   dedent: strips the single leading newline after opening `"""`, computes the indentation width of
///   the closing `"""` line, strips up to that many leading spaces/tabs from every content line, and
///   strips the final newline immediately preceding the closing delimiter line!
mod compiler.emit.string_decode

use compiler.parser.cursor

pub struct StringDecode {
    /// Decodes a single escape character after `\` (or `\#...`).
    pub static fun decodeEscapeByte(_ nb: u8) -> u8 {
        switch nb {
            case 110 { 10 }
            case 114 { 13 }
            case 116 { 9 }
            case 48 { 0 }
            default { nb }
        }
    }

    private static fun isValidEscape(_ ch: u8) -> bool {
        ch == 110 || ch == 114 || ch == 116 || ch == 48 || ch == 92 || ch == 34 || ch == 39
    }

    private static fun parseHeaderCountHashes(_ src: Span<u8>, pIn: usize, end: usize) -> usize {
        var p: usize = pIn
        var hashes: usize = 0
        for _h in 0..32 {
            if p >= end || src[p] != 35 { break }
            hashes = hashes +% 1
            p = p +% 1
        }
        hashes
    }

    private static fun isTripleAt(_ src: Span<u8>, at p: usize, end: usize) -> bool {
        p +% 2 < end && src[p] == 34 && src[p +% 1] == 34 && src[p +% 2] == 34
    }

    /// Parses string-literal token header into `hdr[0..5]`:
    /// `[contentStart, contentEnd, hashCount, isMultiline, dedentCols]`.
    pub static fun parseHeader(_ src: Span<u8>, _ tok: u64, hdr: inout Span<usize>) {
        for z in 0..5 { hdr[z] = 0 }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count { return }
        let end: usize = off +% len
        let p0: usize = (off < end && src[off] == 98) ? (off +% 1) : off
        let hashes: usize = StringDecode.parseHeaderCountHashes(src, pIn: p0, end: end)
        let p: usize = p0 +% hashes
        let isTriple: bool = StringDecode.isTripleAt(src, at: p, end: end)
        let qCnt: usize = isTriple ? 3 : 1
        let cStart0: usize = p +% qCnt
        let closeNeeded: usize = qCnt +% hashes
        if end < closeNeeded || cStart0 > end -% closeNeeded { return }
        hdr[0] = cStart0
        hdr[1] = end -% closeNeeded
        hdr[2] = hashes
        hdr[3] = isTriple ? 1 : 0
        if isTriple { StringDecode.adjustMultilineBounds(src, &hdr) }
    }

    private static fun scanClosingIndent(_ src: Span<u8>, s: usize, e: usize, outIndent: inout Span<usize>) -> bool {
        var indent: usize = 0
        var scan: usize = e
        for _w in 0..256 {
            if scan <= s { break }
            let b: u8 = src[scan -% 1]
            if b == 10 { break }
            if b != 32 && b != 9 {
                outIndent[0] = 0
                outIndent[1] = scan
                return false
            }
            indent = indent +% 1
            scan = scan -% 1
        }
        outIndent[0] = indent
        outIndent[1] = scan
        true
    }

    /// Applies Swift-style multiline `"""` leading-newline strip & closing-delimiter indent calculation.
    private static fun adjustMultilineBounds(_ src: Span<u8>, hdr: inout Span<usize>) {
        var s: usize = hdr[0]
        var e: usize = hdr[1]
        if s < e && src[s] == 13 { s = s +% 1 }
        if s < e && src[s] == 10 { s = s +% 1 }
        var info = Span<usize>(stack: 2)
        if StringDecode.scanClosingIndent(src, s: s, e: e, &info) {
            let scan: usize = info[1]
            if scan > s && src[scan -% 1] == 10 {
                e = scan -% 1
                if e > s && src[e -% 1] == 13 { e = e -% 1 }
            } else if scan == s {
                e = s
            }
            hdr[4] = info[0]
        }
        hdr[0] = s
        hdr[1] = e
    }

    private static fun matchesEscapeHashes(_ src: Span<u8>, at pos: usize, end: usize, hashes: usize) -> bool {
        if pos +% 1 +% hashes >= end {
            return false
        }
        for h in 0..hashes {
            if src[pos +% 1 +% h] != 35 {
                return false
            }
        }
        true
    }

    private static fun skipLineIndent(_ src: Span<u8>, from pos: usize, end: usize, dedent: usize) -> usize {
        var p: usize = pos
        for _d in 0..dedent {
            if p >= end || (src[p] != 32 && src[p] != 9) {
                break
            }
            p = p +% 1
        }
        p
    }

    /// Decodes a single-quoted character literal (`'a'`, `'\n'`, `'\''`, `'\\'`) to its `u8` byte value.
    pub static fun decodeCharLiteral(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 3 || off +% len > src.count {
            return 0
        }
        if src[off +% 1] == 92 && len >= 4 {
            return StringDecode.decodeEscapeByte(src[off +% 2]) as u64
        }
        src[off +% 1] as u64
    }

    private static fun skipNewlineContinuation(_ src: Span<u8>, p: usize, e: usize, nb: u8, st: inout Span<usize>) {
        var np: usize = p +% 2
        if nb == 13 && np < e && src[np] == 10 { np = np +% 1 }
        st[0] = np
        st[2] = 1
    }

    private static fun handleEscapeAt(
        _ src: Span<u8>, p: usize, e: usize, hashes: usize, isTriple: bool,
        writeBytes: bool, out: inout Span<u8>, st: inout Span<usize>
    ) -> bool {
        if src[p] != 92 || !StringDecode.matchesEscapeHashes(src, at: p, end: e, hashes: hashes) {
            return false
        }
        let nb: u8 = src[p +% 1 +% hashes]
        if hashes == 0 && isTriple && (nb == 10 || nb == 13) {
            StringDecode.skipNewlineContinuation(src, p: p, e: e, nb: nb, &st)
            return true
        }
        if !StringDecode.isValidEscape(nb) {
            return false
        }
        if writeBytes && st[1] < out.count {
            out[st[1]] = StringDecode.decodeEscapeByte(nb)
        }
        st[0] = p +% 2 +% hashes
        st[1] = st[1] +% 1
        st[2] = 0
        true
    }

    private static fun stepOneDecodedByte(
        _ src: Span<u8>, e: usize, hashes: usize, isTriple: bool, dedent: usize,
        writeBytes: bool, out: inout Span<u8>, st: inout Span<usize>
    ) -> bool {
        if st[2] != 0 && dedent > 0 {
            st[0] = StringDecode.skipLineIndent(src, from: st[0], end: e, dedent: dedent)
            st[2] = 0
            if st[0] >= e { return false }
        }
        if StringDecode.handleEscapeAt(src, p: st[0], e: e, hashes: hashes, isTriple: isTriple, writeBytes: writeBytes, &out, &st) {
            return true
        }
        let b: u8 = src[st[0]]
        if writeBytes && st[1] < out.count { out[st[1]] = b }
        st[1] = st[1] +% 1
        st[0] = st[0] +% 1
        st[2] = (isTriple && b == 10) ? 1 : 0
        true
    }

    /// Decodes string token `tok` into `out[0..written]` (if `writeBytes == true`) and returns decoded byte count.
    /// Supports arbitrary lengths up to `65_536` bytes (`out.count` bounds writes cleanly).
    pub static fun decodeInto(_ src: Span<u8>, _ tok: u64, writeBytes: bool, out: inout Span<u8>) -> usize {
        var hdr = Span<usize>(stack: 5)
        StringDecode.parseHeader(src, tok, &hdr)
        let e: usize = hdr[1]
        let isTriple: bool = hdr[3] != 0
        var st = Span<usize>(stack: 3)
        st[0] = hdr[0]
        st[1] = 0
        st[2] = isTriple ? 1 : 0
        for _step in 0..65_536 {
            if st[0] >= e { break }
            if !StringDecode.stepOneDecodedByte(src, e: e, hashes: hdr[2], isTriple: isTriple, dedent: hdr[4], writeBytes: writeBytes, &out, &st) {
                break
            }
        }
        st[1]
    }

    /// Returns exact decoded byte count of string token `tok` (0 heap allocations).
    pub static fun decodedLength(_ src: Span<u8>, _ tok: u64) -> usize {
        var dummy = Span<u8>(stack: 1)
        StringDecode.decodeInto(src, tok, writeBytes: false, &dummy)
    }
}
