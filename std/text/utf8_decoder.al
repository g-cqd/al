/// Zero-allocation strict UTF-8 scalar decoder (`al.std.text.utf8_decoder`) —
/// primary type `UTF8Decoder` plus support type `UTF8Scalar`.
mod al.std.text.utf8_decoder

/// Decoded Unicode scalar value plus byte advance (`1..4`).
pub struct UTF8Scalar: Sendable {
    /// Decoded Unicode scalar value (`0xFFFD` on invalid UTF-8).
    pub let codePoint: u32
    /// Number of UTF-8 source bytes consumed (`1..4`).
    pub let byteLength: u32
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
        let avail: u32 = limit - offset
        let b0: u32 = UnsafeRawBuffer.load<u8>(buf, at: offset as u64) as u32
        let b1: u32 = avail >= 2 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 1) as u64) as u32) : 0
        let b2: u32 = avail >= 3 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 2) as u64) as u32) : 0
        let b3: u32 = avail >= 4 ? (UnsafeRawBuffer.load<u8>(buf, at: (offset + 3) as u64) as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail)
    }

    /// Decodes one UTF-8 scalar from a safe `Span<u8>` at `offset`.
    pub static fun nextSpan(_ bytes: Span<u8>, at offset: usize) -> UTF8Scalar {
        if offset >= bytes.count {
            return UTF8Scalar(codePoint: 0, byteLength: 0)
        }
        let avail: usize = bytes.count - offset
        let b0: u32 = bytes[offset] as u32
        let b1: u32 = avail >= 2 ? (bytes[offset + 1] as u32) : 0
        let b2: u32 = avail >= 3 ? (bytes[offset + 2] as u32) : 0
        let b3: u32 = avail >= 4 ? (bytes[offset + 3] as u32) : 0
        UTF8Decoder.decode4(b0, b1, b2, b3, avail: avail > 4 ? 4 : (avail as u32))
    }
}
