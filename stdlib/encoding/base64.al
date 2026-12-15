/// RFC 4648 Base64 (standard and URL-safe alphabets) and lowercase hexadecimal, encoding into and decoding
/// from caller-provided buffers (no allocation). Decoding rejects malformed input with a typed error.
proven mod al.std.encoding.base64

/// Why decoding failed.
pub enum EncodingError {
    case badLength
    case badCharacter
    case outputTooSmall
}

/// Common protocol for deterministic binary-to-text byte encoders (`Base64`, `Hex`).
pub protocol ByteEncoder {
    fun encodedLength(_ n: usize) -> usize
}

/// Base64 encoding and decoding.
pub struct Base64: ByteEncoder {
    /// Encoded length (with padding) of `n` input bytes.
    pub fun encodedLength(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 1_000_000_000
        ensures  result == ((n + 2) / 3) * 4
    } {
        ((n + 2) / 3) * 4
    }

    /// Alphabet character for a 6-bit value; `url` selects `-_` instead of `+/`.
    pub fun symbol(_ v: u32, url: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        requires v < 64
    } {
        if v < 26 { return (v + 65) as u8 }
        if v < 52 { return (v - 26 + 97) as u8 }
        if v < 62 { return (v - 52 + 48) as u8 }
        if v == 62 { return url ? 45 : 43 }
        url ? 95 : 47
    }

    /// 6-bit value of an alphabet character, or 64 when `c` is not in the alphabet.
    pub fun value(_ c: u8, url: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures  result <= 64
    } {
        if c >= 65 && c <= 90 { return (c as u32) - 65 }
        if c >= 97 && c <= 122 { return (c as u32) - 97 + 26 }
        if c >= 48 && c <= 57 { return (c as u32) - 48 + 52 }
        if c == (url ? 45 : 43) { return 62 }
        if c == (url ? 95 : 47) { return 63 }
        64
    }

    /// Encodes `src[0..len]` into `out` with `=` padding; returns the number of bytes written.
    pub fun encode(_ src: Span<u8>, len count: usize, mut out: Span<u8>, url: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000
        requires out.count >= ((count + 2) / 3) * 4
    } {
        var i: usize = 0
        var o: usize = 0
        for i + 3 <= count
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
        out[o + 2] = rest == 2 ? Base64.symbol((w >> 6) & 63, url: url) : 61
        out[o + 3] = 61
        o + 4
    }

    /// Number of `=` padding bytes ending the 4-byte group at `i` (0 unless it is the last group).
    private fun padding(_ src: Span<u8>, at i: usize, len count: usize) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && count <= src.count && i + 4 <= count
        ensures  result <= 2
    } {
        if i + 4 != count { return 0 }
        let pad2: bool = src[i + 2] == 61
        let pad3: bool = src[i + 3] == 61
        if pad2 && !pad3 { throw .badCharacter }
        pad2 ? 2 : (pad3 ? 1 : 0)
    }

    /// The 24-bit word encoded by the 4-byte group at `i`, given its padding.
    /// Enforces RFC 4648 §3.5 canonical zero pad-bits (prevents Base64 signature/token malleability!).
    private fun quad(_ src: Span<u8>, at i: usize, pad: usize, url: bool) throws(EncodingError) -> u32
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && i + 4 <= src.count && pad <= 2
        ensures  result < 16777216
    } {
        let v0: u32 = Base64.value(src[i], url: url)
        let v1: u32 = Base64.value(src[i + 1], url: url)
        let v2: u32 = pad == 2 ? 0 : Base64.value(src[i + 2], url: url)
        let v3: u32 = pad >= 1 ? 0 : Base64.value(src[i + 3], url: url)
        if v0 == 64 || v1 == 64 || v2 == 64 || v3 == 64 { throw .badCharacter }
        if pad == 2 && (v1 & 0x0F) != 0 { throw .badCharacter }
        if pad == 1 && (v2 & 0x03) != 0 { throw .badCharacter }
        (v0 << 18) | (v1 << 12) | (v2 << 6) | v3
    }

    /// Decodes canonical padded Base64 `src[0..len]` into `out`; returns the exact number of bytes written
    /// and never writes past the decoded output length.
    pub fun decode(_ src: Span<u8>, len count: usize, mut out: Span<u8>, url: bool) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000
    } {
        if count % 4 != 0 { throw .badLength }
        if count == 0 { return 0 }
        let finalPad: usize = try Base64.padding(src, at: count - 4, len: count)
        let exactOut: usize = ((count / 4) * 3) - finalPad
        if out.count < exactOut { throw .outputTooSmall }
        var i: usize = 0
        var o: usize = 0
        for i < count
        invariant i <= count && i % 4 == 0 && o == (i / 4) * 3 - (i == count ? finalPad : 0)
        limit count - i {
            let pad: usize = (i + 4 == count) ? finalPad : 0
            let w: u32 = try Base64.quad(src, at: i, pad: pad, url: url)
            out[o] = ((w >> 16) & 255) as u8
            if pad < 2 { out[o + 1] = ((w >> 8) & 255) as u8 }
            if pad == 0 { out[o + 2] = (w & 255) as u8 }
            i += 4
            o += 3 - pad
        }
        o
    }
}

/// Lowercase hexadecimal.
pub struct Hex: ByteEncoder {
    /// Encoded length (`2 * n` hex digits) of `n` input bytes.
    pub fun encodedLength(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 1_000_000_000
        ensures  result == n * 2
    } { n * 2 }

    /// Writes the 2 hex digits of each of `src[0..len]` into `out`.
    pub fun encode(_ src: Span<u8>, len count: usize, mut out: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000 && out.count >= count * 2
    } {
        for i in 0..count {
            out[2 * i] = Hex.digit((src[i] >> 4) & 15)
            out[2 * i + 1] = Hex.digit(src[i] & 15)
        }
    }

    pub fun digit(_ v: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires v < 16
    } {
        v < 10 ? v + 48 : v - 10 + 97
    }

    /// Value of a hex digit (either case), or 16 when `c` is not one.
    pub fun value(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures  result <= 16
    } {
        if c >= 48 && c <= 57 { return c - 48 }
        if c >= 97 && c <= 102 { return c - 97 + 10 }
        if c >= 65 && c <= 70 { return c - 65 + 10 }
        16
    }

    /// Decodes `src[0..len]` (even length) into `out`; returns the number of bytes written.
    pub fun decode(_ src: Span<u8>, len count: usize, mut out: Span<u8>) throws(EncodingError) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000
    } {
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
}

suite "RFC 4648 Base64 and hex" {
    throws test "RFC 4648 section 10 test vectors round trip" {
        let src: Span<u8> = "foobar"
        var enc = Span<u8>(capacity: 8)
        var dec = Span<u8>(capacity: 6)
        var ok: bool = true
        for n in 0..7 {
            let e: usize = Base64.encode(src, len: n, mut enc, url: false)
            let d: usize = try Base64.decode(enc, len: e, mut dec, url: false)
            if e != Base64.encodedLength(n) || d != n { ok = false }
            for k in 0..n { if dec[k] != src[k] { ok = false } }
        }
        // "foob" -> "Zm9vYg=="
        let e4: usize = Base64.encode(src, len: 4, mut enc, url: false)
        ok && e4 == 8 && enc[0] == 90 && enc[1] == 109 && enc[2] == 57 && enc[3] == 118
            && enc[4] == 89 && enc[5] == 103 && enc[6] == 61 && enc[7] == 61
    }

    test "malformed Base64 is rejected" {
        let bad: Span<u8> = "Zm=v"  // padding before data
        var out = Span<u8>(capacity: 3)
        let rejected: bool = do {
            let _n: usize = try Base64.decode(bad, len: 4, mut out, url: false)
            false
        } catch _ {
            true
        }
        let short: bool = do {
            let _n: usize = try Base64.decode(bad, len: 3, mut out, url: false)
            false
        } catch _ {
            true
        }
        rejected && short
    }

    throws test "hex round trip and rejects non-hex digits" {
        let src: Span<u8> = [0, 171, 255]
        var enc = Span<u8>(capacity: 6)
        Hex.encode(src, len: 3, mut enc)
        var dec = Span<u8>(capacity: 3)
        let n: usize = try Hex.decode(enc, len: 6, mut dec)
        enc[2] = 120  // 'x'
        let rejected: bool = do {
            let _m: usize = try Hex.decode(enc, len: 6, mut dec)
            false
        } catch _ {
            true
        }
        n == 3 && dec[1] == 171 && dec[2] == 255 && enc[0] == 48 && enc[3] == 98 && rejected
    }
}
