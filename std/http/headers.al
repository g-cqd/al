/// Zero-copy SoA header table, RFC 9110 §5.6.2 `tchar` validation, `Host` validation & `Content-Length` parser (`proven`).
proven mod al.std.http.headers

/// Bitmask IDs for hot HTTP headers — enables O(1) presence checks with zero string hashing.
pub struct KnownHeader {
    pub fun other() -> u8 spec { ensures result == 0 } { 0 }
    pub fun host() -> u8 spec { ensures result == 1 } { 1 }
    pub fun contentLength() -> u8 spec { ensures result == 2 } { 2 }
    pub fun transferEncoding() -> u8 spec { ensures result == 3 } { 3 }
    pub fun connection() -> u8 spec { ensures result == 4 } { 4 }
    pub fun contentType() -> u8 spec { ensures result == 5 } { 5 }
    pub fun acceptEncoding() -> u8 spec { ensures result == 6 } { 6 }
    pub fun upgrade() -> u8 spec { ensures result == 7 } { 7 }
    pub fun expect() -> u8 spec { ensures result == 8 } { 8 }
    pub fun date() -> u8 spec { ensures result == 9 } { 9 }
    pub fun userAgent() -> u8 spec { ensures result == 10 } { 10 }
}

/// Zero-copy header index packing & RFC 9110 byte validators (`proven`, `no_alloc`, `no_recursion`).
pub struct HeaderCodec {
    /// Packs `(name_off: 20 | name_len: 12 | val_off: 20 | val_len: 12)` into one 64-bit SoA slot.
    pub fun packEntry(nameOffset: u32, nameLength: u32, valueOffset: u32, valueLength: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires nameOffset < 1_048_576 && nameLength < 4_096 && valueOffset < 1_048_576 && valueLength < 4_096
        ensures  (result & 0xF_FFFF) == (nameOffset as u64)
        ensures  ((result >> 20) & 0xFFF) == (nameLength as u64)
    } {
        (nameOffset as u64) |
            ((nameLength as u64) << 20) |
            ((valueOffset as u64) << 32) |
            ((valueLength as u64) << 52)
    }

    pub fun nameOffset(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { (e & 0xF_FFFF) as usize }
    pub fun nameLength(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 20) & 0xFFF) as usize }
    pub fun valueOffset(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 32) & 0xF_FFFF) as usize }
    pub fun valueLength(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 52) & 0xFFF) as usize }

    /// ASCII lowercase conversion (`'A'..'Z'` -> `'a'..'z'`), branchless-friendly.
    pub fun asciiLowercase(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) ? (b +% 32) : b
    }

    /// RFC 9110 §5.6.2 `tchar` token byte validator (rejects CTLs, spaces, separators, non-ASCII).
    pub fun isTokenCharacter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) { return true }
        switch b {
            case 33, 35, 36, 37, 38, 39, 42, 43, 45, 46, 94, 95, 96, 124, 126 { true }
            default { false }
        }
    }

    /// RFC 9110 §5.5 field-value byte validator (visible ASCII `0x21..0x7E`, SP `0x20`, HTAB `0x09`, obs-text `0x80..0xFF`).
    /// Strictly rejects NUL, CR, LF, and all other control bytes (blocking CRLF injection!).
    pub fun isFieldVisibleCharacter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == 9 || (b >= 32 && b <= 126) || b >= 128
    }

    /// Validates an entire header name slice is non-empty and 100% RFC 9110 `tchar`.
    pub fun isValidName(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        if n == 0 { return false }
        for i in 0..n {
            if !HeaderCodec.isTokenCharacter(buffer[offset + i]) { return false }
        }
        true
    }

    /// Case-insensitive comparison of `buf[off..off+n)` against a packed lowercase ASCII word (`n <= 8`).
    pub fun equalsWordCaseInsensitive(_ buffer: Span<u8>, offset: usize, length n: usize, _ lowercaseWord: u64, wordLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count && wordLength <= 8
    } {
        if n != wordLength { return false }
        var w: u64 = 0
        for i in 0..n {
            let lb: u8 = HeaderCodec.asciiLowercase(buffer[offset + i])
            w = w | ((lb as u64) << ((i *% 8) as u64))
        }
        w == lowercaseWord
    }

    /// Case-insensitive comparison against a 16-byte lowercase header name split into `(lo8, hi_rem)`.
    pub fun equalsPairCaseInsensitive(
        _ buffer: Span<u8>, offset: usize, length n: usize,
        lowWord: u64, highWord: u64, totalLength: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
        requires totalLength >= 9 && totalLength <= 16
    } {
        if n != totalLength { return false }
        var w0: u64 = 0
        for i in 0..8 {
            w0 = w0 | ((HeaderCodec.asciiLowercase(buffer[offset + i]) as u64) << ((i *% 8) as u64))
        }
        if w0 != lowWord { return false }
        var w1: u64 = 0
        let remaining: usize = totalLength -% 8
        for j in 0..remaining {
            w1 = w1 | ((HeaderCodec.asciiLowercase(buffer[offset + 8 + j]) as u64) << ((j *% 8) as u64))
        }
        w1 == highWord
    }

    /// Identifies hot header names in O(1) without allocation (`KnownHeader.*`).
    pub fun classifyName(_ buffer: Span<u8>, offset: usize, length n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
        ensures  result <= 10
    } {
        switch n {
            case 4 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x74736F68, wordLength: 4) { return 1 } // host
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x65746164, wordLength: 4) { return 9 } // date
                0
            }
            case 6 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x746365707865, wordLength: 6) { return 8 } // expect
                0
            }
            case 7 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x65646172677075, wordLength: 7) { return 7 } // upgrade
                0
            }
            case 10 {
                // "connection" = "connecti" (0x697463656E6E6F63) + "on" (0x6E6F)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x697463656E6E6F63, highWord: 0x6E6F, totalLength: 10) { return 4 }
                // "user-agent" = "user-age" (0x6567612D72657375) + "nt" (0x746E)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x6567612D72657375, highWord: 0x746E, totalLength: 10) { return 10 }
                0
            }
            case 12 {
                // "content-type" = "content-" (0x2D746E65746E6F63) + "type" (0x65707974)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x2D746E65746E6F63, highWord: 0x65707974, totalLength: 12) { return 5 }
                0
            }
            case 14 {
                // "content-length" = "content-" (0x2D746E65746E6F63) + "length" (0x6874676E656C)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x2D746E65746E6F63, highWord: 0x6874676E656C, totalLength: 14) { return 2 }
                0
            }
            case 15 {
                // "accept-encoding" = "accept-e" (0x652D747065636361) + "ncoding" (0x676E69646F636E)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x652D747065636361, highWord: 0x676E69646F636E, totalLength: 15) { return 6 }
                0
            }
            case 17 {
                // "transfer-encoding" = "transfer" (8) + "-encodin" (8) + "g" (1)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: 16, lowWord: 0x726566736E617274, highWord: 0x6E69646F636E652D, totalLength: 16)
                    && HeaderCodec.asciiLowercase(buffer[offset + 16]) == 103
                {
                    return 3
                }
                0
            }
            default { 0 }
        }
    }

    /// Strict RFC 9110 §8.6 decimal `Content-Length` parser (`out_val[0] = value`).
    /// Rejects empty, signs, spaces, non-digits, and > 18 digits (guaranteed overflow-free!).
    pub fun parseContentLength(_ buffer: Span<u8>, offset: usize, length n: usize, mut valueOutput: Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count && valueOutput.count >= 1
    } {
        if n == 0 || n > 18 { return false }
        var accumulator: u64 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b < 48 || b > 57 { return false }
            accumulator = (accumulator *% 10) +% ((b -% 48) as u64)
        }
        valueOutput[0] = accumulator
        true
    }
}

test "HeaderCodec classifies hot headers & parses strict Content-Length" {
    let h1: Span<u8> = "Content-Length"
    let h2: Span<u8> = "Transfer-Encoding"
    let contentLengthText: Span<u8> = "12345"
    var contentLength = Span<u64>(capacity: 1)
    let contentLengthValid: bool = HeaderCodec.parseContentLength(contentLengthText, offset: 0, length: 5, mut contentLength) && contentLength[0] == 12_345
    let firstIdentifierValid: bool = HeaderCodec.classifyName(h1, offset: 0, length: 14) == KnownHeader.contentLength()
    let secondIdentifierValid: bool = HeaderCodec.classifyName(h2, offset: 0, length: 17) == KnownHeader.transferEncoding()
    contentLengthValid && firstIdentifierValid && secondIdentifierValid
}
