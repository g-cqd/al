/// RFC 4648 Base64 (standard and URL-safe alphabets) with hardware 64-byte LUT `Simd16<u8>.tbl4` acceleration,
/// plus lowercase hexadecimal with `Simd16<u8>.tbl` 16-byte LUT acceleration (zero allocation).
///
/// ```al
/// let src: Span<u8> = "al!"
/// var enc = Span<u8>(stack: 8)
/// let n: usize = Base64.encode(src, &enc)
/// expect(n == 4 && enc[0] == 'Y' && enc[1] == 'W' && enc[2] == 'w' && enc[3] == 'h')
/// ```
proven mod al.std.encoding.base64

use al.std.collections.array
use al.std.core.protocols
use al.std.text.string

/// Why decoding failed.
pub enum EncodingError: Error, Sendable {
    case badLength
    case badCharacter
    case outputTooSmall

    /// Numeric `Error` code (`1..3`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self { case .badLength { 1 } case .badCharacter { 2 } case .outputTooSmall { 3 } }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .badLength { "invalid base64 length" } case .badCharacter { "invalid base64 character" }
            case .outputTooSmall { "output buffer too small" }
        }
    }
}

/// Base64 encoding and decoding (hardware-accelerated via `Simd16<u8>.tbl`).
pub struct Base64: Sendable {
    /// Encoded length (with padding) of `n` input bytes.
    pub static fun encodedLength(_ n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires n <= 1_000_000_000; ensures result == ((n + 2) / 3) * 4 } { ((n + 2) / 3) * 4 }

    /// Alphabet character for a 6-bit value; `url` selects `-_` instead of `+/`.
    pub static fun symbol(_ v: u32, url: bool) -> u8
    spec { effects no_alloc, no_recursion; requires v < 64 } {
        if v < 26 { return 'A' +% (v as u8) }
        if v < 52 { return 'a' +% ((v - 26) as u8) }
        if v < 62 { return '0' +% ((v - 52) as u8) }
        v == 62 ? (url ? '-' : '+') : (url ? '_' : '/')
    }

    /// 6-bit value of an alphabet character, or 64 when `c` is not in the alphabet.
    pub static fun value(_ c: u8, url: bool) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 64 } {
        if c >= 'A' && c <= 'Z' { return (c - 'A') as u32 }
        if c >= 'a' && c <= 'z' { return ((c - 'a') as u32) + 26 }
        if c >= '0' && c <= '9' { return ((c - '0') as u32) + 52 }
        if c == (url ? '-' : '+') { return 62 }
        c == (url ? '_' : '/') ? 63 : 64
    }

    /// Encodes 12 bytes at `src[i..i+16]` into 16 Base64 ASCII bytes at `out[o..o+16]` via 1-instruction `Simd16<u8>.tbl4`.
    @inline(always)
    private static fun encodeSimdChunk(_ src: Span<u8>, at i: usize, out: inout Span<u8>, outAt o: usize, _ l0: Simd16<u8>, _ l1: Simd16<u8>, _ l2: Simd16<u8>, _ l3: Simd16<u8>)
    spec { effects no_alloc, no_recursion; requires i <= 1_000_000_000 && o <= 2_000_000_000 && i + 16 <= src.count && o + 16 <= out.count } {
        let inp = Simd16<u8>.load(src, at: i)
        let t0: Simd16<u8> = inp.tbl(Simd16<u8>.make(0, 255, 255, 255, 3, 255, 255, 255, 6, 255, 255, 255, 9, 255, 255, 255)).shr(2)
        let t1: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 0, 255, 255, 255, 3, 255, 255, 255, 6, 255, 255, 255, 9, 255, 255)).shl(4)
        let t2: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 1, 255, 255, 255, 4, 255, 255, 255, 7, 255, 255, 255, 10, 255, 255)).shr(4)
        let t3: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 1, 255, 255, 255, 4, 255, 255, 255, 7, 255, 255, 255, 10, 255)).shl(2)
        let t4: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 2, 255, 255, 255, 5, 255, 255, 255, 8, 255, 255, 255, 11, 255)).shr(6)
        let t5: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 255, 2, 255, 255, 255, 5, 255, 255, 255, 8, 255, 255, 255, 11))
        let idx: Simd16<u8> = (t0 | t1 | t2 | t3 | t4 | t5) & Simd16<u8>.splat(63)
        Simd16<u8>.tbl4(l0, l1, l2, l3, idx).store(&out, at: o)
    }

    /// Validates & translates 16 Base64 bytes via Muła-Lemire 3-`tbl` nibble-LUT (returns `false` on any invalid byte).
    @inline(always)
    private static fun decodeSimd16(
        _ inp: Simd16<u8>, _ lutLo: Simd16<u8>, _ lutHi: Simd16<u8>, _ lutSub: Simd16<u8>,
        url: bool, out: inout Span<u8>, outAt o: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires o <= 1_000_000_000 && o + 16 <= out.count } {
        let loNib: Simd16<u8> = inp & Simd16<u8>.splat(0x0F)
        let hiNib: Simd16<u8> = inp.shr(4)
        if (lutLo.tbl(loNib) & lutHi.tbl(hiNib)).anyNonzero() { return false }
        let baseSub: Simd16<u8> = lutSub.tbl(hiNib)
        let v: Simd16<u8> = url
            ? inp.sub(baseSub.sub(inp.eqMask(Simd16<u8>.splat(0x5F)) & Simd16<u8>.splat(33)))
            : inp.sub(baseSub).sub(inp.eqMask(Simd16<u8>.splat(0x2F)) & Simd16<u8>.splat(3))
        let b0: Simd16<u8> = v.tbl(Simd16<u8>.make(0, 255, 255, 4, 255, 255, 8, 255, 255, 12, 255, 255, 255, 255, 255, 255)).shl(2)
        let b1: Simd16<u8> = v.tbl(Simd16<u8>.make(1, 255, 255, 5, 255, 255, 9, 255, 255, 13, 255, 255, 255, 255, 255, 255)).shr(4)
        let b2: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 1, 255, 255, 5, 255, 255, 9, 255, 255, 13, 255, 255, 255, 255, 255)).shl(4)
        let b3: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 2, 255, 255, 6, 255, 255, 10, 255, 255, 14, 255, 255, 255, 255, 255)).shr(2)
        let b4: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 255, 2, 255, 255, 6, 255, 255, 10, 255, 255, 14, 255, 255, 255, 255)).shl(6)
        let res: Simd16<u8> = b0 | b1 | b2 | b3 | b4 | v.tbl(Simd16<u8>.make(255, 255, 3, 255, 255, 7, 255, 255, 11, 255, 255, 15, 255, 255, 255, 255))
        res.store(&out, at: o)
        true
    }

    /// Encodes 12-byte blocks via `@target(simd)` 1-instruction `Simd16<u8>.tbl4`; returns next input offset (`<= count`, multiple of 3).
    private @target(simd) static fun encodeBulk(_ src: Span<u8>, out: inout Span<u8>, url: bool) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= ((src.count + 2) / 3) * 4 } {
        let count: usize = src.count
        let l0 = Simd16<u8>.make(65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80)
        let l1 = Simd16<u8>.make(81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 97, 98, 99, 100, 101, 102)
        let l2 = Simd16<u8>.make(103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118)
        let l3: Simd16<u8> = url
            ? Simd16<u8>.make(119, 120, 121, 122, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 45, 95)
            : Simd16<u8>.make(119, 120, 121, 122, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 43, 47)
        var i: usize = 0
        var o: usize = 0
        while i + 16 <= count && o + 16 <= out.count
        invariant i <= count && o <= 2 * count && i % 3 == 0 && 4 *% i == 3 *% o
        limit count - i {
            Base64.encodeSimdChunk(src, at: i, &out, outAt: o, l0, l1, l2, l3)
            i += 12
            o += 16
        }
        i
    }

    /// Scalar single-proxy fallback for `encodeBulk` (`@target(scalar)`): hands full span to exact scalar loop.
    private @target(scalar) static fun encodeBulk(_ src: Span<u8>, out: inout Span<u8>, url: bool) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= ((src.count + 2) / 3) * 4 } { 0 }

    /// Encodes `src` into `out` with `=` padding using single-proxy `@target(simd|scalar)` `Simd16<u8>.tbl`; returns bytes written.
    pub static fun encode(_ src: Span<u8>, out: inout Span<u8>, url: bool = false) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && out.count >= ((src.count + 2) / 3) * 4
    } {
        let count: usize = src.count
        let bulk: usize = Base64.encodeBulk(src, &out, url: url)
        var i: usize = (bulk <= count && bulk % 3 == 0) ? bulk : 0
        var o: usize = (i / 3) * 4
        while i + 3 <= count
        invariant i <= count && o <= 2 * count && 4 *% i == 3 *% o
        limit count - i {
            let w: u32 = ((src[i] as u32) << 16) | ((src[i + 1] as u32) << 8) | (src[i + 2] as u32)
            out[o] = Base64.symbol((w >> 18) & 63, url: url)
            out[o + 1] = Base64.symbol((w >> 12) & 63, url: url)
            out[o + 2] = Base64.symbol((w >> 6) & 63, url: url)
            out[o + 3] = Base64.symbol(w & 63, url: url)
            i += 3
            o += 4
        }
        let rest: usize = count - i
        if rest == 0 { return o }
        let b1: u32 = rest == 2 ? (src[i + 1] as u32) : 0
        let w: u32 = ((src[i] as u32) << 16) | (b1 << 8)
        out[o] = Base64.symbol((w >> 18) & 63, url: url)
        out[o + 1] = Base64.symbol((w >> 12) & 63, url: url)
        out[o + 2] = rest == 2 ? Base64.symbol((w >> 6) & 63, url: url) : '='
        out[o + 3] = '='
        o + 4
    }

    private static fun padding(_ src: Span<u8>, at i: usize, len count: usize) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && count <= src.count && i + 4 <= count
        ensures result <= 2
    } {
        if i + 4 != count {
            return 0
        }
        let pad2: bool = src[i + 2] == '='
        let pad3: bool = src[i + 3] == '='
        if pad2 && !pad3 { throw .badCharacter }
        pad2 ? 2 : (pad3 ? 1 : 0)
    }

    /// Enforces RFC 4648 §3.5 canonical zero pad-bits (prevents Base64 signature/token malleability).
    private static fun quad(_ src: Span<u8>, at i: usize, pad: usize, url: bool) throws(EncodingError) -> u32
    spec { effects no_alloc, no_recursion; requires i <= 1_000_000_000 && i + 4 <= src.count && pad <= 2; ensures result < 16777216 } {
        let v0: u32 = Base64.value(src[i], url: url)
        let v1: u32 = Base64.value(src[i + 1], url: url)
        let v2: u32 = pad == 2 ? 0 : Base64.value(src[i + 2], url: url)
        let v3: u32 = pad >= 1 ? 0 : Base64.value(src[i + 3], url: url)
        if v0 == 64 || v1 == 64 || v2 == 64 || v3 == 64 { throw .badCharacter }
        if (pad == 2 && (v1 & 0x0F) != 0) || (pad == 1 && (v2 & 0x03) != 0) { throw .badCharacter }
        (v0 << 18) | (v1 << 12) | (v2 << 6) | v3
    }

    private static fun decodeTail(
        _ src: Span<u8>, from startIn: usize, len count: usize,
        out: inout Span<u8>, outOffset startOut: usize, finalPad: usize, url: bool
    ) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count >= 4 && count <= src.count && count <= 1_000_000_000 && count % 4 == 0 && finalPad <= 2
        requires startIn < count && startIn % 4 == 0 && startOut == (startIn / 4) * 3
        requires out.count >= ((count / 4) * 3) - finalPad
    } {
        var i: usize = startIn
        var o: usize = startOut
        while i < count
        invariant i <= count && i % 4 == 0 && o == (i / 4) * 3 - (i == count ? finalPad : 0)
        limit count - i {
            let pad: usize = (i + 4 == count) ? finalPad : 0
            let w: u32 = try Base64.quad(src, at: i, pad: pad, url: url)
            out[o] = ((w >> 16) & 255) as u8
            if pad < 2 {
                out[o + 1] = ((w >> 8) & 255) as u8
            }
            if pad == 0 {
                out[o + 2] = (w & 255) as u8
            }
            i += 4
            o += 3 - pad
        }
        o
    }

    /// Decodes 64 Base64 ASCII bytes (4x16B -> 48B) via Muła-Lemire nibble-LUT; returns `false` on any invalid byte.
    @inline(always)
    private static fun decodeSimd64(
        _ src: Span<u8>, at i: usize, _ lutLo: Simd16<u8>, _ lutHi: Simd16<u8>, _ lutOff: Simd16<u8>,
        url: bool, out: inout Span<u8>, outAt o: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires i <= 1_000_000_000 && o <= 1_000_000_000 && i + 64 <= src.count && o + 52 <= out.count } {
        Base64.decodeSimd16(Simd16<u8>.load(src, at: i), lutLo, lutHi, lutOff, url: url, &out, outAt: o)
            && Base64.decodeSimd16(Simd16<u8>.load(src, at: i +% 16), lutLo, lutHi, lutOff, url: url, &out, outAt: o +% 12)
            && Base64.decodeSimd16(Simd16<u8>.load(src, at: i +% 32), lutLo, lutHi, lutOff, url: url, &out, outAt: o +% 24)
            && Base64.decodeSimd16(Simd16<u8>.load(src, at: i +% 48), lutLo, lutHi, lutOff, url: url, &out, outAt: o +% 36)
    }

    private static fun decodeLoop(
        _ src: Span<u8>, out: inout Span<u8>, exactOut: usize, url: bool,
        _ lutLo: Simd16<u8>, _ lutHi: Simd16<u8>, _ lutOff: Simd16<u8>
    ) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count >= 4 && src.count <= 1_000_000_000 && src.count % 4 == 0 && exactOut <= out.count } {
        let count: usize = src.count
        var i: usize = 0
        var o: usize = 0
        while i + 68 <= count && o + 52 <= exactOut invariant i < count && i % 4 == 0 && o <= exactOut && o == (i / 4) * 3 limit count - i {
            if !Base64.decodeSimd64(src, at: i, lutLo, lutHi, lutOff, url: url, &out, outAt: o) { throw .badCharacter }
            i += 64
            o += 48
        }
        while i + 20 <= count && o + 16 <= exactOut invariant i < count && i % 4 == 0 && o <= exactOut && o == (i / 4) * 3 limit count - i {
            if !Base64.decodeSimd16(Simd16<u8>.load(src, at: i), lutLo, lutHi, lutOff, url: url, &out, outAt: o) { throw .badCharacter }
            i += 16
            o += 12
        }
        i
    }
    /// Decodes 64B (4x16B -> 48B) & 16B chunks via `@target(simd)` Muła-Lemire nibble-LUT; returns next input offset.
    private @target(simd) static fun decodeBulk(_ src: Span<u8>, out: inout Span<u8>, exactOut: usize, url: bool) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count >= 4 && src.count <= 1_000_000_000 && src.count % 4 == 0 && exactOut <= out.count } {
        let lutLo: Simd16<u8> = url ? Simd16<u8>.make(11, 3, 3, 3, 3, 3, 3, 3, 3, 3, 7, 55, 55, 53, 55, 39) : Simd16<u8>.make(11, 3, 3, 3, 3, 3, 3, 3, 3, 3, 7, 21, 23, 23, 23, 21)
        let lutHi: Simd16<u8> = url ? Simd16<u8>.make(1, 1, 2, 4, 8, 16, 8, 32, 1, 1, 1, 1, 1, 1, 1, 1) : Simd16<u8>.make(1, 1, 2, 4, 8, 16, 8, 16, 1, 1, 1, 1, 1, 1, 1, 1)
        let lutSub: Simd16<u8> = url ? Simd16<u8>.make(0, 0, 239, 252, 65, 65, 71, 71, 0, 0, 0, 0, 0, 0, 0, 0) : Simd16<u8>.make(0, 0, 237, 252, 65, 65, 71, 71, 0, 0, 0, 0, 0, 0, 0, 0)
        try Base64.decodeLoop(src, &out, exactOut: exactOut, url: url, lutLo, lutHi, lutSub)
    }
    /// Scalar single-proxy fallback for `decodeBulk` (`@target(scalar)`): hands full span to `decodeTail`.
    private @target(scalar) static fun decodeBulk(_ src: Span<u8>, out: inout Span<u8>, exactOut: usize, url: bool) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count >= 4 && src.count <= 1_000_000_000 && src.count % 4 == 0 && exactOut <= out.count } { 0 }

    /// Decodes canonical padded Base64 `src` into `out` via single-proxy `@target(simd|scalar)` `Simd16<u8>.tbl`;
    /// returns the exact number of bytes written and never writes past the decoded output length.
    pub static fun decode(_ src: Span<u8>, out: inout Span<u8>, url: bool) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        let count: usize = src.count
        if count % 4 != 0 { throw .badLength }
        if count == 0 { return 0 }
        let finalPad: usize = try Base64.padding(src, at: count - 4, len: count)
        let exactOut: usize = ((count / 4) * 3) - finalPad
        if out.count < exactOut { throw .outputTooSmall }
        let bulk: usize = try Base64.decodeBulk(src, &out, exactOut: exactOut, url: url)
        let i: usize = (bulk < count && bulk % 4 == 0) ? bulk : 0
        try Base64.decodeTail(src, from: i, len: count, &out, outOffset: (i / 4) * 3, finalPad: finalPad, url: url)
    }

    /// Buffer-free Base64 encoder returning an owned `String` (inline SSO for `<= 12` input bytes, `0` heap allocs!).
    pub static fun encodeString(_ src: Span<u8>, url: bool = false) -> String {
        if src.count == 0 { return String() }
        var out = String(capacity: Base64.encodedLength(src.count))
        var chunk = Span<u8>(stack: 256)
        var pos: usize = 0
        while pos < src.count limit (src.count / 192) + 2 {
            let rem: usize = src.count -% pos
            let take: usize = rem > 192 ? 192 : rem
            let n: usize = Base64.encode(src[pos..(pos +% take)], &chunk, url: url)
            out.appendBytes(chunk[0..n])
            pos +%= take
        }
        out
    }

    /// Buffer-free canonical padded Base64 decoder returning an owned `Array<u8>` (`0` leaks on error).
    pub static fun decodeBytes(_ src: Span<u8>, url: bool = false) throws(EncodingError) -> Array<u8> {
        if src.count % 4 != 0 { throw .badLength }
        if src.count == 0 { return Array<u8>() }
        let finalPad: usize = try Base64.padding(src, at: src.count - 4, len: src.count)
        let exactOut: usize = ((src.count / 4) * 3) - finalPad
        var out = Array<u8>(capacity: exactOut)
        var chunk = Span<u8>(stack: 192)
        var pos: usize = 0
        while pos < src.count limit (src.count / 256) + 2 {
            let rem: usize = src.count -% pos
            let take: usize = rem > 256 ? 256 : rem
            let n: usize = do {
                try Base64.decode(src[pos..(pos +% take)], &chunk, url: url)
            } catch err {
                out.release()
                throw err
            }
            for i in 0..n { out.append(chunk[i]) }
            pos +%= take
        }
        out
    }
}

/// Lowercase hexadecimal.
pub struct Hex: Sendable {
    /// Encoded length (`2 * n` hex digits) of `n` input bytes.
    pub static fun encodedLength(_ n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires n <= 1_000_000_000; ensures result == n * 2 } { n * 2 }

    /// Encodes 8-byte blocks into 16 lowercase ASCII hex digits via `@target(simd)` `Simd16<u8>.tbl` LUT.
    private @target(simd) static fun encodeBulk(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= src.count * 2 } {
        let count: usize = src.count
        let lut = Simd16<u8>.make(48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 97, 98, 99, 100, 101, 102)
        let hiIdx = Simd16<u8>.make(0, 255, 1, 255, 2, 255, 3, 255, 4, 255, 5, 255, 6, 255, 7, 255)
        let loIdx = Simd16<u8>.make(255, 0, 255, 1, 255, 2, 255, 3, 255, 4, 255, 5, 255, 6, 255, 7)
        let lowMask = Simd16<u8>.splat(15)
        var i: usize = 0
        while i + 16 <= count && (i * 2) + 16 <= out.count
        invariant i <= count
        limit count - i {
            let inp = Simd16<u8>.load(src, at: i)
            let nibs: Simd16<u8> = inp.tbl(hiIdx).shr(4) | (inp.tbl(loIdx) & lowMask)
            lut.tbl(nibs).store(&out, at: i * 2)
            i += 8
        }
        i
    }

    /// Scalar single-proxy fallback for `Hex.encodeBulk` (`@target(scalar)`).
    private @target(scalar) static fun encodeBulk(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= src.count * 2 } { 0 }

    /// Writes the 2 hex digits of each byte in `src` into `out` via single-proxy `@target(simd|scalar)` `Simd16<u8>.tbl`.
    pub static fun encode(_ src: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= src.count * 2 } {
        let count: usize = src.count
        let bulk: usize = Hex.encodeBulk(src, &out)
        let start: usize = bulk <= count ? bulk : 0
        for i in start..count {
            out[2 * i] = Hex.digit((src[i] >> 4) & 15)
            out[2 * i + 1] = Hex.digit(src[i] & 15)
        }
    }

    /// Lowercase ASCII hex character for a 4-bit nibble (`0..15`).
    pub static fun digit(_ v: u8) -> u8
    spec { effects no_alloc, no_recursion; requires v < 16 } { v < 10 ? ('0' +% v) : ('a' +% (v -% 10)) }

    /// Value of a hex digit (either case), or 16 when `c` is not one.
    pub static fun value(_ c: u8) -> u8
    spec { effects no_alloc, no_recursion; ensures result <= 16 } {
        if c >= '0' && c <= '9' { return c - '0' }
        if c >= 'a' && c <= 'f' { return c - 'a' + 10 }
        if c >= 'A' && c <= 'F' { return c - 'A' + 10 }
        16
    }

    /// Decodes `src` (even length) into `out`; returns the number of bytes written.
    pub static fun decode(_ src: Span<u8>, out: inout Span<u8>) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        let count: usize = src.count
        if count % 2 != 0 { throw .badLength }
        if out.count < count / 2 { throw .outputTooSmall }
        for i in 0..(count / 2) {
            let hi: u8 = Hex.value(src[2 * i])
            let lo: u8 = Hex.value(src[2 * i + 1])
            if hi == 16 || lo == 16 { throw .badCharacter }
            out[i] = (hi << 4) | lo
        }
        count / 2
    }

    /// Buffer-free lowercase hex encoder returning an owned `String` (inline SSO for `<= 8` input bytes, `0` heap allocs!).
    pub static fun encodeString(_ src: Span<u8>) -> String {
        if src.count == 0 { return String() }
        var out = String(capacity: src.count *% 2)
        var chunk = Span<u8>(stack: 256)
        var pos: usize = 0
        while pos < src.count limit (src.count / 128) + 2 {
            let rem: usize = src.count -% pos
            let take: usize = rem > 128 ? 128 : rem
            Hex.encode(src[pos..(pos +% take)], &chunk)
            out.appendBytes(chunk[0..(take *% 2)])
            pos +%= take
        }
        out
    }

    /// Buffer-free hex decoder (even length, case-insensitive) returning an owned `Array<u8>` (`0` leaks on error).
    pub static fun decodeBytes(_ src: Span<u8>) throws(EncodingError) -> Array<u8> {
        if src.count % 2 != 0 { throw .badLength }
        if src.count == 0 { return Array<u8>() }
        var out = Array<u8>(capacity: src.count / 2)
        var chunk = Span<u8>(stack: 128)
        var pos: usize = 0
        while pos < src.count limit (src.count / 256) + 2 {
            let rem: usize = src.count -% pos
            let take: usize = rem > 256 ? 256 : rem
            let n: usize = do {
                try Hex.decode(src[pos..(pos +% take)], &chunk)
            } catch err {
                out.release()
                throw err
            }
            for i in 0..n { out.append(chunk[i]) }
            pos +%= take
        }
        out
    }
}

suite "RFC 4648 Base64 and hex" {
    throws test "RFC 4648 section 10 + SIMD multi-block round trip (std & URL-safe) and buffer-free companions" {
        let src: Span<u8> = "foobar"
        var enc = Span<u8>(stack: 8)
        var dec = Span<u8>(stack: 6)
        var ok = true
        for n in 0..7 {
            let e: usize = Base64.encode(src[0..n], &enc)
            let d: usize = try Base64.decode(enc[0..e], &dec, url: false)
            if e != Base64.encodedLength(n) || d != n { ok = false }
            for k in 0..n { if dec[k] != src[k] { ok = false } }
        }
        var big = Span<u8>(stack: 65)
        for k in 0..65 { big[k] = (k * 37 + 13) as u8 }
        var bigEnc = Span<u8>(stack: 92)
        var bigDec = Span<u8>(stack: 65)
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65]
        for li in 0..lens.count {
            let n: usize = lens[li]
            let be: usize = Base64.encode(big[0..n], &bigEnc)
            let bd: usize = try Base64.decode(bigEnc[0..be], &bigDec, url: false)
            if be != Base64.encodedLength(n) || bd != n { ok = false }
            for k in 0..n { if bigDec[k] != big[k] { ok = false } }
        }
        let beUrl: usize = Base64.encode(big, &bigEnc, url: true)
        let bdUrl: usize = try Base64.decode(bigEnc[0..beUrl], &bigDec, url: true)
        if bdUrl != 65 { ok = false }
        for k in 0..65 { if bigDec[k] != big[k] { ok = false } }
        let e4: usize = Base64.encode(src[0..4], &enc)
        expect(ok && e4 == 8 && enc[0] == 'Z' && enc[1] == 'm' && enc[5] == 'g' && enc[6] == '=' && enc[7] == '=')
        var sB64: String = Base64.encodeString(src)
        let arrB64: Array<u8> = try Base64.decodeBytes(sB64.asSpan())
        expect(sB64.equalsString("Zm9vYmFy", count: 8) && arrB64.count == 6 && arrB64[0] == 'f' && arrB64[5] == 'r')
    }

    test "malformed Base64 is rejected (scalar & SIMD paths)" {
        let bad: Span<u8> = "Zm=v"
        let badSimd: Span<u8> = "QUJDREVGR0hJSktMTU5PUFFSU1R!VWXYZ"
        var out = Span<u8>(stack: 32)
        let r1: bool = do { let _n: usize = try Base64.decode(bad, &out, url: false)
            false } catch _ { true }
        let r2: bool = do { let _n: usize = try Base64.decode(badSimd[0..32], &out, url: false)
            false } catch _ { true }
        let r3: bool = do { let _n: usize = try Base64.decode(bad[0..3], &out, url: false)
            false } catch _ { true }
        expect(r1 && r2 && r3)
    }

    throws test "hex round trip, buffer-free companions, and URL-safe empty/non-empty Base64" {
        let src: Span<u8> = [0, 171, 255]
        var enc = Span<u8>(stack: 6)
        Hex.encode(src, &enc)
        var dec = Span<u8>(stack: 3)
        let n: usize = try Hex.decode(enc, &dec)
        var hs: String = Hex.encodeString(src)
        let hd: Array<u8> = try Hex.decodeBytes(hs.asSpan())
        enc[2] = 'x'
        let rejected: bool = do { let _m: usize = try Hex.decode(enc, &dec)
            false } catch _ { true }
        expect(n == 3 && dec[1] == 171 && dec[2] == 255 && hs.equalsString("00abff", count: 6) && hd.count == 3 && hd[2] == 255 && rejected)
        let uSrc: Span<u8> = [0xFB, 0xEF, 0xFF, 0x3E, 0x3F]
        var uEnc = Span<u8>(stack: 16)
        let nEnc: usize = Base64.encode(uSrc, &uEnc, url: true)
        var uDec = Span<u8>(stack: 16)
        let nDec: usize = try Base64.decode(uEnc[0..nEnc], &uDec, url: true)
        let empty: Span<u8> = ""
        expect(Base64.encode(empty, &uEnc) == 0 && try Base64.decode(empty, &uDec, url: false) == 0 && nEnc == 8 && nDec == 5 && uDec[4] == 0x3F)
    }
}
