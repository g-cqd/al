/// RFC 4648 Base64 (standard and URL-safe alphabets) with Muła-Lemire `Simd16<u8>.tbl` NEON acceleration,
/// plus lowercase hexadecimal, encoding/decoding in caller-provided buffers (zero allocation).
///
/// ```al
/// let src: Span<u8> = "al!"
/// var enc = Span<u8>(stack: 8)
/// let n: usize = Base64.encode(src, len: src.count, &enc, url: false)
/// expect(n == 4 && enc[0] == 'Y' && enc[1] == 'W' && enc[2] == 'w' && enc[3] == 'h')
/// ```
proven mod al.std.encoding.base64

use al.std.core.protocols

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
    spec {
        effects no_alloc, no_recursion
        requires n <= 1_000_000_000
        ensures result == ((n + 2) / 3) * 4
    } { ((n + 2) / 3) * 4 }

    /// Alphabet character for a 6-bit value; `url` selects `-_` instead of `+/`.
    pub static fun symbol(_ v: u32, url: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        requires v < 64
    } {
        if v < 26 {
            return 'A' +% (v as u8)
        }
        if v < 52 {
            return 'a' +% ((v - 26) as u8)
        }
        if v < 62 {
            return '0' +% ((v - 52) as u8)
        }
        if v == 62 {
            return url ? '-' : '+'
        }
        url ? '_' : '/'
    }

    /// 6-bit value of an alphabet character, or 64 when `c` is not in the alphabet.
    pub static fun value(_ c: u8, url: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 64
    } {
        if c >= 'A' && c <= 'Z' {
            return (c - 'A') as u32
        }
        if c >= 'a' && c <= 'z' {
            return ((c - 'a') as u32) + 26
        }
        if c >= '0' && c <= '9' {
            return ((c - '0') as u32) + 52
        }
        if c == (url ? '-' : '+') {
            return 62
        }
        if c == (url ? '_' : '/') {
            return 63
        }
        64
    }

    /// Encodes 12 bytes at `src[i..i+16]` into 16 Base64 ASCII bytes at `out[o..o+16]` via `Simd16<u8>.tbl`.
    private static fun encodeSimdChunk(_ src: Span<u8>, at i: usize, out: inout Span<u8>, outAt o: usize, url: bool)
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && o <= 2_000_000_000 && i + 16 <= src.count && o + 16 <= out.count
    } {
        let inp = Simd16<u8>.load(src, at: i)
        let t0: Simd16<u8> = inp.tbl(Simd16<u8>.make(0, 255, 255, 255, 3, 255, 255, 255, 6, 255, 255, 255, 9, 255, 255, 255)).shr(2)
        let t1: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 0, 255, 255, 255, 3, 255, 255, 255, 6, 255, 255, 255, 9, 255, 255)).shl(4)
        let t2: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 1, 255, 255, 255, 4, 255, 255, 255, 7, 255, 255, 255, 10, 255, 255)).shr(4)
        let t3: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 1, 255, 255, 255, 4, 255, 255, 255, 7, 255, 255, 255, 10, 255)).shl(2)
        let t4: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 2, 255, 255, 255, 5, 255, 255, 255, 8, 255, 255, 255, 11, 255)).shr(6)
        let t5: Simd16<u8> = inp.tbl(Simd16<u8>.make(255, 255, 255, 2, 255, 255, 255, 5, 255, 255, 255, 8, 255, 255, 255, 11))
        let idx: Simd16<u8> = (t0 | t1 | t2 | t3 | t4 | t5) & Simd16<u8>.splat(63)
        let r0 = Simd16<u8>.make(65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80).tbl(idx)
        let r1 = Simd16<u8>.make(81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 97, 98, 99, 100, 101, 102).tbl(idx.sub(Simd16<u8>.splat(16)))
        let r2 = Simd16<u8>.make(103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118).tbl(idx.sub(Simd16<u8>.splat(32)))
        let lut3: Simd16<u8> = url
        ? Simd16<u8>.make(119, 120, 121, 122, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 45, 95)
        : Simd16<u8>.make(119, 120, 121, 122, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 43, 47)
        let res: Simd16<u8> = r0 | r1 | r2 | lut3.tbl(idx.sub(Simd16<u8>.splat(48)))
        res.store(&out, at: o)
    }

    /// Decodes 16 Base64 ASCII bytes at `src[i..i+16]` into 12 bytes at `out[o..o+16]`; returns `false` on bad char.
    @inline(always)
    private static fun decodeSimdChunk(_ src: Span<u8>, at i: usize, out: inout Span<u8>, outAt o: usize, url: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && o <= 1_000_000_000 && i + 16 <= src.count && o + 16 <= out.count
    } {
        let inp = Simd16<u8>.load(src, at: i)
        let l2: Simd16<u8> = url
        ? Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 190, 0, 0)
        : Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 190, 0, 0, 0, 191)
        let l5: Simd16<u8> = url
        ? Simd16<u8>.make(143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 0, 0, 0, 0, 191)
        : Simd16<u8>.make(143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 0, 0, 0, 0, 0)
        let m2: Simd16<u8> = l2.tbl(inp.sub(Simd16<u8>.splat(0x20)))
        let m3 = Simd16<u8>.make(180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 0, 0, 0, 0, 0, 0).tbl(inp.sub(Simd16<u8>.splat(0x30)))
        let m4 = Simd16<u8>.make(0, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142).tbl(inp.sub(Simd16<u8>.splat(0x40)))
        let m5: Simd16<u8> = l5.tbl(inp.sub(Simd16<u8>.splat(0x50)))
        let m6 = Simd16<u8>.make(0, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168).tbl(inp.sub(Simd16<u8>.splat(0x60)))
        let m7 = Simd16<u8>.make(169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 0, 0, 0, 0, 0).tbl(inp.sub(Simd16<u8>.splat(0x70)))
        let mapped: Simd16<u8> = m2 | m3 | m4 | m5 | m6 | m7
        let hiBit = Simd16<u8>.splat(0x80)
        if ((mapped & hiBit) ^ hiBit).anyNonzero() {
            return false
        }
        let v: Simd16<u8> = mapped & Simd16<u8>.splat(0x3F)
        let b0: Simd16<u8> = v.tbl(Simd16<u8>.make(0, 255, 255, 4, 255, 255, 8, 255, 255, 12, 255, 255, 255, 255, 255, 255)).shl(2)
        let b1: Simd16<u8> = v.tbl(Simd16<u8>.make(1, 255, 255, 5, 255, 255, 9, 255, 255, 13, 255, 255, 255, 255, 255, 255)).shr(4)
        let b2: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 1, 255, 255, 5, 255, 255, 9, 255, 255, 13, 255, 255, 255, 255, 255)).shl(4)
        let b3: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 2, 255, 255, 6, 255, 255, 10, 255, 255, 14, 255, 255, 255, 255, 255)).shr(2)
        let b4: Simd16<u8> = v.tbl(Simd16<u8>.make(255, 255, 2, 255, 255, 6, 255, 255, 10, 255, 255, 14, 255, 255, 255, 255)).shl(6)
        let res: Simd16<u8> = b0 | b1 | b2 | b3 | b4 | v.tbl(Simd16<u8>.make(255, 255, 3, 255, 255, 7, 255, 255, 11, 255, 255, 15, 255, 255, 255, 255))
        res.store(&out, at: o)
        true
    }

    /// Encodes `src[0..count]` into `out` with `=` padding using `Simd16<u8>.tbl` fast-path; returns bytes written.
    pub static fun encode(_ src: Span<u8>, len count: usize, out: inout Span<u8>, url: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000 && out.count >= ((count + 2) / 3) * 4
    } {
        var i: usize = 0
        var o: usize = 0
        while i + 16 <= count && o + 16 <= out.count
        invariant i <= count && o <= 2 * count && 4 *% i == 3 *% o
        limit count - i {
            Base64.encodeSimdChunk(src, at: i, &out, outAt: o, url: url)
            i += 12
            o += 16
        }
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
        if rest == 0 {
            return o
        }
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
        if pad2 && !pad3 {
            throw .badCharacter
        }
        pad2 ? 2 : (pad3 ? 1 : 0)
    }

    /// Enforces RFC 4648 §3.5 canonical zero pad-bits (prevents Base64 signature/token malleability).
    private static fun quad(_ src: Span<u8>, at i: usize, pad: usize, url: bool) throws(EncodingError) -> u32
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && i + 4 <= src.count && pad <= 2
        ensures result < 16777216
    } {
        let v0: u32 = Base64.value(src[i], url: url)
        let v1: u32 = Base64.value(src[i + 1], url: url)
        let v2: u32 = pad == 2 ? 0 : Base64.value(src[i + 2], url: url)
        let v3: u32 = pad >= 1 ? 0 : Base64.value(src[i + 3], url: url)
        if v0 == 64 || v1 == 64 || v2 == 64 || v3 == 64 {
            throw .badCharacter
        }
        if pad == 2 && (v1 & 0x0F) != 0 {
            throw .badCharacter
        }
        if pad == 1 && (v2 & 0x03) != 0 {
            throw .badCharacter
        }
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

    /// Decodes canonical padded Base64 `src[0..count]` into `out` via `Simd16<u8>.tbl` fast-path;
    /// returns the exact number of bytes written and never writes past the decoded output length.
    pub static fun decode(_ src: Span<u8>, len count: usize, out: inout Span<u8>, url: bool) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000
    } {
        if count % 4 != 0 {
            throw .badLength
        }
        if count == 0 {
            return 0
        }
        let finalPad: usize = try Base64.padding(src, at: count - 4, len: count)
        let exactOut: usize = ((count / 4) * 3) - finalPad
        if out.count < exactOut {
            throw .outputTooSmall
        }
        var i: usize = 0
        var o: usize = 0
        while i + 20 <= count && o + 16 <= exactOut
        invariant i < count && i % 4 == 0 && o <= exactOut && o == (i / 4) * 3
        limit count - i {
            if !Base64.decodeSimdChunk(src, at: i, &out, outAt: o, url: url) {
                throw .badCharacter
            }
            i += 16
            o += 12
        }
        try Base64.decodeTail(src, from: i, len: count, &out, outOffset: o, finalPad: finalPad, url: url)
    }

    /// Encodes all bytes of `src` into `out` (`url` selects `-_` alphabet); returns encoded byte count.
    pub static fun encodeSpan(_ src: Span<u8>, out: inout Span<u8>, url: bool = false) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= ((src.count + 2) / 3) * 4 } {
        Base64.encode(src, len: src.count, &out, url: url)
    }

    /// Decodes all bytes of `src` into `out` (`url` selects `-_` alphabet); returns decoded byte count.
    pub static fun decodeSpan(_ src: Span<u8>, out: inout Span<u8>, url: bool = false) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        try Base64.decode(src, len: src.count, &out, url: url)
    }
}

/// Lowercase hexadecimal.
pub struct Hex: Sendable {
    /// Writes `2 * src.count` lowercase hex characters for `src` into `out`.
    pub static fun encodeSpan(_ src: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && out.count >= src.count * 2 } {
        Hex.encode(src, len: src.count, &out)
    }

    /// Decodes all hex digits of `src` into `out`; returns the number of bytes written.
    pub static fun decodeSpan(_ src: Span<u8>, out: inout Span<u8>) throws(EncodingError) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        try Hex.decode(src, len: src.count, &out)
    }
    /// Encoded length (`2 * n` hex digits) of `n` input bytes.
    pub static fun encodedLength(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 1_000_000_000
        ensures result == n * 2
    } { n * 2 }

    /// Writes the 2 hex digits of each of `src[0..count]` into `out`.
    pub static fun encode(_ src: Span<u8>, len count: usize, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000 && out.count >= count * 2
    } {
        for i in 0..count {
            out[2 * i] = Hex.digit((src[i] >> 4) & 15)
            out[2 * i + 1] = Hex.digit(src[i] & 15)
        }
    }

    /// Lowercase ASCII hex character for a 4-bit nibble (`0..15`).
    pub static fun digit(_ v: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires v < 16
    } { v < 10 ? ('0' +% v) : ('a' +% (v -% 10)) }

    /// Value of a hex digit (either case), or 16 when `c` is not one.
    pub static fun value(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 16
    } {
        if c >= '0' && c <= '9' {
            return c - '0'
        }
        if c >= 'a' && c <= 'f' {
            return c - 'a' + 10
        }
        if c >= 'A' && c <= 'F' {
            return c - 'A' + 10
        }
        16
    }

    /// Decodes `src[0..count]` (even length) into `out`; returns the number of bytes written.
    pub static fun decode(_ src: Span<u8>, len count: usize, out: inout Span<u8>) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000
    } {
        if count % 2 != 0 {
            throw .badLength
        }
        if out.count < count / 2 {
            throw .outputTooSmall
        }
        for i in 0..(count / 2) {
            let hi: u8 = Hex.value(src[2 * i])
            let lo: u8 = Hex.value(src[2 * i + 1])
            if hi == 16 || lo == 16 {
                throw .badCharacter
            }
            out[i] = (hi << 4) | lo
        }
        count / 2
    }
}

suite "RFC 4648 Base64 and hex" {
    throws test "RFC 4648 section 10 + SIMD multi-block round trip (std & URL-safe)" {
        let src: Span<u8> = "foobar"
        var enc = Span<u8>(stack: 8)
        var dec = Span<u8>(stack: 6)
        var ok = true
        for n in 0..7 {
            let e: usize = Base64.encode(src, len: n, &enc, url: false)
            let d: usize = try Base64.decode(enc, len: e, &dec, url: false)
            if e != Base64.encodedLength(n) || d != n {
                ok = false
            }
            for k in 0..n {
                if dec[k] != src[k] {
                    ok = false
                }
            }
        }
        var big = Span<u8>(stack: 65)
        for k in 0..65 {
            big[k] = (k * 37 + 13) as u8
        }
        var bigEnc = Span<u8>(stack: 92)
        var bigDec = Span<u8>(stack: 65)
        let beStd: usize = Base64.encode(big, len: 65, &bigEnc, url: false)
        let bdStd: usize = try Base64.decode(bigEnc, len: beStd, &bigDec, url: false)
        let beUrl: usize = Base64.encode(big, len: 65, &bigEnc, url: true)
        let bdUrl: usize = try Base64.decode(bigEnc, len: beUrl, &bigDec, url: true)
        if bdStd != 65 || bdUrl != 65 {
            ok = false
        }
        for k in 0..65 {
            if bigDec[k] != big[k] {
                ok = false
            }
        }
        let e4: usize = Base64.encode(src, len: 4, &enc, url: false)
        expect(ok)
        expect(e4 == 8)
        expect(enc[0] == 'Z')
        expect(enc[1] == 'm')
        expect(enc[2] == '9')
        expect(enc[3] == 'v')
        expect(enc[4] == 'Y')
        expect(enc[5] == 'g')
        expect(enc[6] == '=')
        expect(enc[7] == '=')
    }

    test "malformed Base64 is rejected (scalar & SIMD paths)" {
        let bad: Span<u8> = "Zm=v"
        let badSimd: Span<u8> = "QUJDREVGR0hJSktMTU5PUFFSU1R!VWXYZ"
        var out = Span<u8>(stack: 32)
        let r1: bool = do {
            let _n: usize = try Base64.decode(bad, len: 4, &out, url: false)
            false
        } catch _ { true }
        let r2: bool = do {
            let _n: usize = try Base64.decode(badSimd, len: 32, &out, url: false)
            false
        } catch _ { true }
        let r3: bool = do {
            let _n: usize = try Base64.decode(bad, len: 3, &out, url: false)
            false
        } catch _ { true }
        expect(r1)
        expect(r2)
        expect(r3)
    }

    throws test "hex round trip and rejects non-hex digits" {
        let src: Span<u8> = [0, 171, 255]
        var enc = Span<u8>(stack: 6)
        Hex.encodeSpan(src, &enc)
        var dec = Span<u8>(stack: 3)
        let n: usize = try Hex.decodeSpan(enc, &dec)
        enc[2] = 'x'
        let rejected: bool = do {
            let _m: usize = try Hex.decode(enc, len: 6, &dec)
            false
        } catch _ { true }
        expect(n == 3)
        expect(dec[1] == 171)
        expect(dec[2] == 255)
        expect(enc[0] == '0')
        expect(enc[3] == 'b')
        expect(rejected)
    }

    throws test "Base64 URL-safe alphabet (-/_) round-trips & handles empty input cleanly" {
        let src: Span<u8> = [0xFB, 0xEF, 0xFF, 0x3E, 0x3F]
        var enc = Span<u8>(stack: 16)
        let nEnc: usize = Base64.encodeSpan(src, &enc, url: true)
        var dec = Span<u8>(stack: 16)
        let nDec: usize = try Base64.decodeSpan(enc[0..nEnc], &dec, url: true)
        let empty: Span<u8> = ""
        expect(Base64.encode(empty, len: 0, &enc, url: false) == 0)
        expect(try Base64.decode(empty, len: 0, &dec, url: false) == 0)
        expect(nEnc == 8 && nDec == 5 && dec[0] == 0xFB && dec[1] == 0xEF && dec[2] == 0xFF && dec[4] == 0x3F)
    }
}
