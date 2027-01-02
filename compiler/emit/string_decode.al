/// Shared `al` string-literal & interpolation scanner/decoder (`compiler/emit/string_decode.al`).
proven mod compiler.emit.string_decode

use compiler.lexer.lexer
use compiler.lexer.scanners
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
            if p >= end || src[p] != 35 {
                break
            }
            hashes +%= 1
            p +%= 1
        }
        hashes
    }

    private static fun isTripleAt(_ src: Span<u8>, at p: usize, end: usize) -> bool {
        p +% 2 < end && src[p] == 34 && src[p +% 1] == 34 && src[p +% 2] == 34
    }

    /// Parses string-literal token header into `hdr[0..5]`:
    /// `[contentStart, contentEnd, hashCount, isMultiline, dedentCols]`.
    pub static fun parseHeader(_ src: Span<u8>, _ tok: u64, hdr: inout Span<usize>) {
        for z in 0..5 {
            hdr[z] = 0
        }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count {
            return
        }
        let end: usize = off +% len
        let p0: usize = (off < end && src[off] == 98) ? (off +% 1) : off
        let hashes: usize = StringDecode.parseHeaderCountHashes(src, pIn: p0, end: end)
        let p: usize = p0 +% hashes
        let isTriple: bool = StringDecode.isTripleAt(src, at: p, end: end)
        let qCnt: usize = isTriple ? 3 : 1
        let cStart0: usize = p +% qCnt
        let closeNeeded: usize = qCnt +% hashes
        if end < closeNeeded || cStart0 > end -% closeNeeded {
            return
        }
        hdr[0] = cStart0
        hdr[1] = end -% closeNeeded
        hdr[2] = hashes
        hdr[3] = isTriple ? 1 : 0
        if isTriple {
            StringDecode.adjustMultilineBounds(src, &hdr)
        }
    }

    private static fun scanClosingIndent(_ src: Span<u8>, s: usize, e: usize, outIndent: inout Span<usize>) -> bool {
        var indent: usize = 0
        var scan: usize = e
        for _w in 0..256 {
            if scan <= s {
                break
            }
            let b: u8 = src[scan -% 1]
            if b == 10 {
                break
            }
            if b != 32 && b != 9 {
                outIndent[0] = 0
                outIndent[1] = scan
                return false
            }
            indent +%= 1
            scan -%= 1
        }
        outIndent[0] = indent
        outIndent[1] = scan
        true
    }

    /// Applies Swift-style multiline `"""` leading-newline strip & closing-delimiter indent calculation.
    private static fun adjustMultilineBounds(_ src: Span<u8>, hdr: inout Span<usize>) {
        var s: usize = hdr[0]
        var e: usize = hdr[1]
        if s < e && src[s] == 13 {
            s = s +% 1
        }
        if s < e && src[s] == 10 {
            s = s +% 1
        }
        var info = Span<usize>(stack: 2)
        if StringDecode.scanClosingIndent(src, s: s, e: e, &info) {
            let scan: usize = info[1]
            if scan > s && src[scan -% 1] == 10 {
                e = scan -% 1
                if e > s && src[e -% 1] == 13 {
                    e = e -% 1
                }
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
            p +%= 1
        }
        p
    }

    private static fun hexNibble(_ ch: u8) -> i32 {
        if ch >= 48 && ch <= 57 { return (ch -% 48) as i32 }
        if ch >= 65 && ch <= 70 { return (ch -% 55) as i32 }
        if ch >= 97 && ch <= 102 { return (ch -% 87) as i32 }
        -1
    }

    /// Decodes a single-quoted character literal (`'a'`, `'\n'`, `'\xFF'`, `'\''`, `'\\'`) to its `u8` byte value.
    pub static fun decodeCharLiteral(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 3 || off +% len > src.count {
            return 0
        }
        if src[off +% 1] == 92 && len == 6 && src[off +% 2] == 120 {
            let hi: i32 = StringDecode.hexNibble(src[off +% 3])
            let lo: i32 = StringDecode.hexNibble(src[off +% 4])
            if hi >= 0 && lo >= 0 {
                return (((hi << 4) | lo) & 0xFF) as u64
            }
        }
        if src[off +% 1] == 92 && len >= 4 {
            return StringDecode.decodeEscapeByte(src[off +% 2]) as u64
        }
        src[off +% 1] as u64
    }

    private static fun skipNewlineContinuation(_ src: Span<u8>, p: usize, e: usize, nb: u8, st: inout Span<usize>) {
        var np: usize = p +% 2
        if nb == 13 && np < e && src[np] == 10 {
            np = np +% 1
        }
        st[0] = np
        st[2] = 1
    }

    private static fun tryDecodeHexEscape(
        _ src: Span<u8>, xPos: usize, e: usize, writeBytes: bool, out: inout Span<u8>, st: inout Span<usize>
    ) -> bool {
        if xPos +% 2 >= e {
            return false
        }
        let hi: i32 = StringDecode.hexNibble(src[xPos +% 1])
        let lo: i32 = StringDecode.hexNibble(src[xPos +% 2])
        if hi < 0 || lo < 0 {
            return false
        }
        if writeBytes && st[1] < out.count {
            out[st[1]] = (((hi << 4) | lo) & 0xFF) as u8
        }
        st[0] = xPos +% 3
        st[1] +%= 1
        st[2] = 0
        true
    }

    private static fun handleEscapeAt(
        _ src: Span<u8>, p: usize, e: usize, hashes: usize, isTriple: bool,
        writeBytes: bool, out: inout Span<u8>, st: inout Span<usize>
    ) -> bool {
        if src[p] != 92 || !StringDecode.matchesEscapeHashes(src, at: p, end: e, hashes: hashes) {
            return false
        }
        let xPos: usize = p +% 1 +% hashes
        let nb: u8 = src[xPos]
        if hashes == 0 && isTriple && (nb == 10 || nb == 13) {
            StringDecode.skipNewlineContinuation(src, p: p, e: e, nb: nb, &st)
            return true
        }
        if nb == 120 && StringDecode.tryDecodeHexEscape(src, xPos: xPos, e: e, writeBytes: writeBytes, &out, &st) {
            return true
        }
        if !StringDecode.isValidEscape(nb) {
            return false
        }
        if writeBytes && st[1] < out.count {
            out[st[1]] = StringDecode.decodeEscapeByte(nb)
        }
        st[0] = p +% 2 +% hashes
        st[1] +%= 1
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
            if st[0] >= e {
                return false
            }
        }
        if StringDecode.handleEscapeAt(src, p: st[0], e: e, hashes: hashes, isTriple: isTriple, writeBytes: writeBytes, &out, &st) {
            return true
        }
        let b: u8 = src[st[0]]
        if writeBytes && st[1] < out.count {
            out[st[1]] = b
        }
        st[1] +%= 1
        st[0] +%= 1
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
            if st[0] >= e {
                break
            }
            if !StringDecode.stepOneDecodedByte(src, e: e, hashes: hdr[2], isTriple: isTriple, dedent: hdr[4], writeBytes: writeBytes, &out, &st) {
                break
            }
        }
        st[1]
    }

    /// Decodes a sub-slice `src[s..e)` (used by `llvm_str_interp.al` for literal chunks around `\(expr)`).
    pub static fun decodeSlice(
        _ src: Span<u8>, s: usize, e: usize, hashes: usize, isTriple: bool, dedent: usize, atLineStart: bool,
        out: inout Span<u8>
    ) -> usize {
        var st = Span<usize>(stack: 3)
        st[0] = s
        st[1] = 0
        st[2] = atLineStart ? 1 : 0
        for _step in 0..65_536 {
            if st[0] >= e {
                break
            }
            if !StringDecode.stepOneDecodedByte(src, e: e, hashes: hashes, isTriple: isTriple, dedent: dedent, writeBytes: true, &out, &st) {
                break
            }
        }
        st[1]
    }

    /// Returns `true` iff string literal token `tok` contains at least one unescaped `\(...)` (or `\#(...)`) interpolation.
    pub static fun hasInterpolation(_ src: Span<u8>, _ tok: u64) -> bool {
        var hdr = Span<usize>(stack: 5)
        StringDecode.parseHeader(src, tok, &hdr)
        let e: usize = hdr[1]
        let hashes: usize = hdr[2]
        var p: usize = hdr[0]
        for _step in 0..65_536 {
            if p >= e {
                return false
            }
            if src[p] == 92 {
                if StringDecode.matchesEscapeHashes(src, at: p, end: e, hashes: hashes) && src[p +% 1 +% hashes] == 40 {
                    return true
                }
                p +%= 2
            } else {
                p +%= 1
            }
        }
        false
    }

    /// Scans one interpolation segment starting at `st[0]` up to the next `\(...)` or `e`.
    pub static fun nextInterpSegment(
        _ src: Span<u8>, e: usize, hashes: usize,
        st: inout Span<usize>, seg: inout Span<usize>
    ) -> bool {
        let start: usize = st[0]
        if start >= e {
            return false
        }
        var p: usize = start
        for _step in 0..65_536 {
            if p >= e {
                break
            }
            if src[p] == 92 && matchesInterp(src, at: p, hashes: hashes) && p +% 2 +% hashes < e {
                let exprS: usize = p +% 2 +% hashes
                let afterClose: usize = skipInterpParens(src, from: exprS)
                seg[0] = start
                seg[1] = p
                seg[2] = exprS
                seg[3] = (afterClose > exprS && afterClose <= e) ? (afterClose -% 1) : exprS
                seg[4] = 1
                st[0] = afterClose <= e ? afterClose : e
                return true
            }
            p = (src[p] == 92 && p +% 1 < e) ? (p +% 2) : (p +% 1)
        }
        seg[0] = start
        seg[1] = e
        seg[2] = 0
        seg[3] = 0
        seg[4] = 0
        st[0] = e
        true
    }

    private static fun skipWs(_ src: Span<u8>, from p0: usize, end: usize) -> usize {
        var p: usize = p0
        for _w in 0..32 {
            if p >= end || (src[p] != 32 && src[p] != 9) {
                break
            }
            p +%= 1
        }
        p
    }

    private static fun parseSmallDigits(_ src: Span<u8>, from p0: usize, end: usize) -> i32 {
        if p0 >= end || src[p0] < 48 || src[p0] > 57 {
            return -1
        }
        var p: usize = p0
        var v: i32 = 0
        for _d in 0..2 {
            if p >= end || src[p] < 48 || src[p] > 57 {
                break
            }
            v = v *% 10 +% ((src[p] -% 48) as i32)
            p +%= 1
        }
        v <= 12 ? v : 12
    }

    private static fun parseFixedDecimal(_ src: Span<u8>, from p0: usize, end: usize) -> i32 {
        var p: usize = StringDecode.skipWs(src, from: p0, end: end)
        let kw: Span<u8> = b"fixed"
        if p +% 5 > end || p +% 5 > src.count {
            return -1
        }
        for k in 0..5 {
            if src[p +% k] != kw[k] {
                return -1
            }
        }
        p = StringDecode.skipWs(src, from: p +% 5, end: end)
        if p >= end || src[p] != 58 {
            return -1
        }
        StringDecode.parseSmallDigits(src, from: StringDecode.skipWs(src, from: p +% 1, end: end), end: end)
    }

    private static fun parenDelta(_ b: u8) -> i32 {
        (b == 40 || b == 91) ? 1 : ((b == 41 || b == 93) ? -1 : 0)
    }

    /// Splits a top-level `, fixed: N` precision suffix off an interpolation slice `src[exprStart..exprEnd)`.
    /// Writes trimmed end into `outEnd[0]` and returns `N` (`0..12`), or `-1` if no `, fixed:` suffix is present.
    pub static fun splitInterpFixed(_ src: Span<u8>, exprStart: usize, exprEnd: usize, outEnd: inout Span<usize>) -> i32 {
        outEnd[0] = exprEnd
        var depth: i32 = 0
        var inStr = false
        for p in exprStart..exprEnd {
            let b: u8 = src[p]
            if b == 34 {
                inStr = !inStr
                continue
            }
            if inStr {
                continue
            }
            depth +%= StringDecode.parenDelta(b)
            if b == 44 && depth == 0 {
                let dec: i32 = StringDecode.parseFixedDecimal(src, from: p +% 1, end: exprEnd)
                if dec >= 0 {
                    outEnd[0] = p
                    return dec
                }
            }
        }
        -1
    }

    /// Lexes `src[exprStart..exprEnd)` and shifts token offsets by `+exprStart` into `src`.
    pub static fun lexInterpExpr(
        _ src: Span<u8>, exprStart: usize, exprEnd: usize, outToks: inout Span<u64>
    ) -> usize {
        if exprStart >= exprEnd || exprEnd > src.count {
            return 0
        }
        let len: usize = exprEnd -% exprStart
        if len > 512 {
            return 0
        }
        var exprBuf = Span<u8>(stack: 512)
        for i in 0..len {
            exprBuf[i] = src[exprStart +% i]
        }
        var scratch = Span<u8>(stack: 128)
        let tn: usize = lexTokenize(exprBuf[0..len], &outToks, &scratch)
        for i in 0..tn {
            let t: u64 = outToks[i]
            outToks[i] = (t & 0xFFFF_FFFF_0000_0000) | (((t & 0xFFFF_FFFF) +% (exprStart as u64)) & 0xFFFF_FFFF)
        }
        tn
    }

    /// Returns exact decoded byte count of string token `tok` (0 heap allocations).
    pub static fun decodedLength(_ src: Span<u8>, _ tok: u64) -> usize {
        var dummy = Span<u8>(stack: 1)
        StringDecode.decodeInto(src, tok, writeBytes: false, &dummy)
    }
}

test "StringDecode decodes escape sequences, char literals, strings and interpolation checks" {
    expect(StringDecode.decodeEscapeByte(110) == 10 && StringDecode.decodeEscapeByte(116) == 9)
    expect(StringDecode.decodeEscapeByte(34) == 34 && StringDecode.decodeEscapeByte(92) == 92)
    let src: Span<u8> = b"\"hi\\n!\" \"a\\(x)\""
    let t0: u64 = (0 as u64) | ((7 as u64) << 32) | ((4 as u64) << 56)
    let t1: u64 = (8 as u64) | ((7 as u64) << 32) | ((4 as u64) << 56)
    var buf = Span<u8>(stack: 16)
    let n: usize = StringDecode.decodeInto(src, t0, writeBytes: true, &buf)
    expect(n == 4 && buf[0] == 104 && buf[1] == 105 && buf[2] == 10 && buf[3] == 33)
    expect(!StringDecode.hasInterpolation(src, t0) && StringDecode.hasInterpolation(src, t1))
}
