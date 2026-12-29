/// Zero-allocation strict UTF-8 scalar decoder (`al.std.text.utf8_decoder`) —
/// primary type `UTF8Decoder` plus support type `UTF8Scalar`.
///
/// ```al
/// let bytes: Span<u8> = "Az"
/// let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: 0)
/// expect(sc.codePoint == 65 && sc.byteLength == 1 && sc.isAscii)
/// ```
proven mod al.std.text.utf8_decoder

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream
use al.std.text.utf8

/// Decoded Unicode scalar value plus byte advance (`1..4`).
/// `Equatable` is compiler-synthesized directly from the protocol conformance.
pub struct UTF8Scalar: Equatable, TextOutputStreamable, Sendable {
    /// Decoded Unicode scalar value (`0xFFFD` on invalid UTF-8).
    pub let codePoint: u32
    /// Number of UTF-8 source bytes consumed (`0..4`; `0` only at EOF/null).
    pub let byteLength: u32

    invariant { self.byteLength <= 4 }

    /// Canonical byte-count alias matching `std/io` and `std/text` sizing conventions.
    pub var byteCount: usize { self.byteLength as usize }

    /// `true` iff this scalar is the Unicode replacement character (`U+FFFD`).
    pub var isReplacement: bool { self.codePoint == 0xFFFD }

    /// `true` iff this scalar is an ASCII code point (`< 0x80`).
    pub var isAscii: bool { self.codePoint < 0x80 }

    /// `TextOutputStreamable`: writes the UTF-8 bytes of `self.codePoint` into `stream` (`no_alloc`, emits 0 bytes on EOF `byteLength == 0`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.byteLength == 0 { return true }
        UTF8.writeCodePoint(to: &stream, self.codePoint)
    }

    /// Streams canonical uppercase Unicode notation (`"U+0041"`, `"U+1F600"`) into `stream` (`no_alloc`).
    pub fun writeCodePointTag(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let hex: Span<u8> = b"0123456789ABCDEF"
        var buf = Span<u8>(stack: 8)
        buf[0] = 'U'
        buf[1] = '+'
        let cp: u32 = self.codePoint
        let digits: usize = cp > 0xFFFF ? (cp > 0xF_FFFF ? 6 : 5) : 4
        for i in 0..digits {
            let sh = ((digits -% 1 -% i) *% 4) as u32
            buf[2 +% i] = hex[((cp >> sh) & 0xF) as usize]
        }
        TextStreamFmt.writeText(to: &stream, buf[0..(2 +% digits)])
    }

    /// Encodes this scalar as a 100% inline SSO `String` (`<= 4 B`, `capacity == 16`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Zero-allocation strict UTF-8 scalar decoder over raw memory or `Span<u8>`.
/// Rejects overlong sequences, UTF-16 surrogates (`U+D800..U+DFFF`), and code points `> U+10FFFF`.
pub struct UTF8Decoder: Sendable {
    private static fun isCont(_ b: u32) -> bool { (b & 0xC0) == 0x80 }

    private static fun isValid3(_ cp: u32) -> bool { cp >= 0x0800 && (cp < 0xD800 || cp > 0xDFFF) }

    private static fun decode3(_ b0: u32, _ b1: u32, _ b2: u32) -> UTF8Scalar {
        if !UTF8Decoder.isCont(b1) || !UTF8Decoder.isCont(b2) {
            return UTF8Scalar(codePoint: 0xFFFD, byteLength: 1)
        }
        let cp: u32 = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
        UTF8Decoder.isValid3(cp) ? UTF8Scalar(codePoint: cp, byteLength: 3) : UTF8Scalar(codePoint: 0xFFFD, byteLength: 1)
    }

    private static fun decode3Or4(_ b0: u32, _ b1: u32, _ b2: u32, _ b3: u32, avail: u32) -> UTF8Scalar {
        if avail >= 3 && b0 >= 0xE0 && b0 <= 0xEF {
            return UTF8Decoder.decode3(b0, b1, b2)
        }
        if avail >= 4 && b0 >= 0xF0 && b0 <= 0xF4 && UTF8Decoder.isCont(b1) && UTF8Decoder.isCont(b2) && UTF8Decoder.isCont(b3) {
            let cp: u32 = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
            if cp >= 0x1_0000 && cp <= 0x10_FFFF {
                return UTF8Scalar(codePoint: cp, byteLength: 4)
            }
        }
        UTF8Scalar(codePoint: 0xFFFD, byteLength: 1)
    }

    private static fun decode4(_ b0: u32, _ b1: u32, _ b2: u32, _ b3: u32, avail: u32) -> UTF8Scalar {
        if b0 < 0x80 {
            return UTF8Scalar(codePoint: b0, byteLength: 1)
        }
        if b0 >= 0xC2 && b0 <= 0xDF && avail >= 2 && (b1 & 0xC0) == 0x80 {
            return UTF8Scalar(codePoint: ((b0 & 0x1F) << 6) | (b1 & 0x3F), byteLength: 2)
        }
        UTF8Decoder.decode3Or4(b0, b1, b2, b3, avail: avail)
    }

    /// Decodes one UTF-8 scalar from raw buffer `buf[offset..limit]`; invalid bytes yield `U+FFFD`.
    pub static fun nextRaw(_ buf: u64, _ offset: u32, _ limit: u32) -> UTF8Scalar
    spec { effects unsafe } {
        if buf == 0 || offset >= limit {
            return UTF8Scalar(codePoint: 0, byteLength: 0)
        }
        let p: *u8 = buf
        let avail: u32 = limit - offset
        let b0 = p[offset as u64] as u32
        let b1: u32 = avail >= 2 ? (p[(offset + 1) as u64] as u32) : 0
        let b2: u32 = avail >= 3 ? (p[(offset + 2) as u64] as u32) : 0
        let b3: u32 = avail >= 4 ? (p[(offset + 3) as u64] as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail)
    }

    /// Decodes one UTF-8 scalar from a safe `Span<u8>` at `offset`.
    pub static fun nextSpan(_ bytes: Span<u8>, at offset: usize) -> UTF8Scalar {
        if offset >= bytes.count {
            return UTF8Scalar(codePoint: 0, byteLength: 0)
        }
        let avail: usize = bytes.count - offset
        let b0 = bytes[offset] as u32
        let b1: u32 = avail >= 2 ? (bytes[offset + 1] as u32) : 0
        let b2: u32 = avail >= 3 ? (bytes[offset + 2] as u32) : 0
        let b3: u32 = avail >= 4 ? (bytes[offset + 3] as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail > 4 ? 4 : (avail as u32))
    }
}

suite "UTF8Decoder Strict Scalar Decoding & Security Rejections" {
    test "decodes 1..4-byte UTF-8 scalars and rejects overlongs and surrogates with U+FFFD" {
        let ascii: Span<u8> = "A"
        let s1: UTF8Scalar = UTF8Decoder.nextSpan(ascii, at: 0)
        expect(s1.codePoint == ('A' as u32) && s1.byteLength == 1 && s1.isAscii && !s1.isReplacement)

        let eAcute: Span<u8> = [0xC3, 0xA9] // U+00E9 'é'
        let s2: UTF8Scalar = UTF8Decoder.nextSpan(eAcute, at: 0)
        expect(s2.codePoint == 0x00E9 && s2.byteLength == 2 && !s2.isAscii)

        let euro: Span<u8> = [0xE2, 0x82, 0xAC] // U+20AC '€'
        let s3: UTF8Scalar = UTF8Decoder.nextSpan(euro, at: 0)
        expect(s3.codePoint == 0x20AC && s3.byteLength == 3)

        let emoji: Span<u8> = [0xF0, 0x9F, 0x98, 0x80] // U+1F600
        let s4: UTF8Scalar = UTF8Decoder.nextSpan(emoji, at: 0)
        expect(s4.codePoint == 0x1F600 && s4.byteLength == 4)

        let overlong: Span<u8> = [0xC0, 0xAF] // overlong '/'
        let sBad1: UTF8Scalar = UTF8Decoder.nextSpan(overlong, at: 0)
        expect(sBad1.isReplacement && sBad1.byteLength == 1)

        let surrogate: Span<u8> = [0xED, 0xA0, 0x80] // U+D800 surrogate
        let sBad2: UTF8Scalar = UTF8Decoder.nextSpan(surrogate, at: 0)
        expect(sBad2.isReplacement && sBad2.byteLength == 1)
    }
}
