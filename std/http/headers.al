/// Zero-copy SoA header table, RFC 9110 §5.6.2 `tchar` validation, `Host` validation & `Content-Length` parser (`proven`).
///
/// ```al
/// var val = Span<u64>(stack: 1)
/// let cl: Span<u8> = "42, 42"
/// expect(HeaderCodec.parseContentLengthList(cl, offset: 0, length: cl.count, &val) && val[0] == 42)
/// ```
proven mod al.std.http.headers

use al.std.text.substring

/// Bitmask IDs for hot HTTP headers — enables O(1) presence checks with zero string hashing.
pub struct KnownHeader: Sendable {
    /// Unclassified / extension header (`0`).
    pub static let other: u8 = 0
    /// `Host` header (`1`).
    pub static let host: u8 = 1
    /// `Content-Length` header (`2`).
    pub static let contentLength: u8 = 2
    /// `Transfer-Encoding` header (`3`).
    pub static let transferEncoding: u8 = 3
    /// `Connection` header (`4`).
    pub static let connection: u8 = 4
    /// `Content-Type` header (`5`).
    pub static let contentType: u8 = 5
    /// `Accept-Encoding` header (`6`).
    pub static let acceptEncoding: u8 = 6
    /// `Upgrade` header (`7`).
    pub static let upgrade: u8 = 7
    /// `Expect` header (`8`).
    pub static let expect: u8 = 8
    /// `Date` header (`9`).
    pub static let date: u8 = 9
    /// `User-Agent` header (`10`).
    pub static let userAgent: u8 = 10
}

/// Zero-copy header index packing & RFC 9110 byte validators (`proven`, `no_alloc`, `no_recursion`).
pub struct HeaderCodec: Sendable {
    /// Packs `(name_off: 20 | name_len: 12 | val_off: 20 | val_len: 12)` into one 64-bit SoA slot.
    pub static fun packEntry(nameOffset: u32, nameLength: u32, valueOffset: u32, valueLength: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires nameOffset < 1_048_576 && nameLength < 4_096 && valueOffset < 1_048_576 && valueLength < 4_096
        ensures (result & 0xF_FFFF) == (nameOffset as u64)
        ensures ((result >> 20) & 0xFFF) == (nameLength as u64)
    } {
        (nameOffset as u64) |
        ((nameLength as u64) << 20) |
        ((valueOffset as u64) << 32) |
        ((valueLength as u64) << 52)
    }

    /// Extracts the 20-bit header name byte offset from a packed 64-bit header entry.
    pub static fun nameOffset(_ e: u64) -> usize spec { effects no_alloc, no_recursion } {
        (e & 0xF_FFFF) as usize
    }
    /// Extracts the 12-bit header name byte length from a packed 64-bit header entry.
    pub static fun nameLength(_ e: u64) -> usize spec { effects no_alloc, no_recursion } {
        ((e >> 20) & 0xFFF) as usize
    }
    /// Extracts the 20-bit header value byte offset from a packed 64-bit header entry.
    pub static fun valueOffset(_ e: u64) -> usize spec { effects no_alloc, no_recursion } {
        ((e >> 32) & 0xF_FFFF) as usize
    }
    /// Extracts the 12-bit header value byte length from a packed 64-bit header entry.
    pub static fun valueLength(_ e: u64) -> usize spec { effects no_alloc, no_recursion } {
        ((e >> 52) & 0xFFF) as usize
    }

    /// Zero-copy `Substring` of a packed header entry's name in `buffer` (returns `Substring.empty` if out of bounds).
    pub static fun nameSlice(_ buffer: Span<u8>, entry: u64) -> Substring
    spec { effects no_alloc, no_recursion } {
        let off: usize = HeaderCodec.nameOffset(entry)
        let len: usize = HeaderCodec.nameLength(entry)
        (off <= buffer.count && len <= buffer.count -% off)
            ? Substring.fromRange(buffer, from: off, to: off +% len)
            : Substring.empty
    }

    /// Zero-copy `Substring` of a packed header entry's value in `buffer` (returns `Substring.empty` if out of bounds).
    pub static fun valueSlice(_ buffer: Span<u8>, entry: u64) -> Substring
    spec { effects no_alloc, no_recursion } {
        let off: usize = HeaderCodec.valueOffset(entry)
        let len: usize = HeaderCodec.valueLength(entry)
        (off <= buffer.count && len <= buffer.count -% off)
            ? Substring.fromRange(buffer, from: off, to: off +% len)
            : Substring.empty
    }

    /// ASCII lowercase conversion (`'A'..'Z'` -> `'a'..'z'`), branchless-friendly.
    pub static fun asciiLowercase(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 'A' && b <= 'Z') ? (b +% 32) : b
    }

    /// RFC 9110 §5.6.2 `tchar` token byte validator (rejects CTLs, spaces, separators, non-ASCII).
    pub static fun isTokenCharacter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= '0' && b <= '9') || (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') {
            return true
        }
        switch b {
            case '!', '#', '$', '%', '&', '\'', '*', '+', '-', '.', '^', '_', '`', '|', '~' { true }
            default { false }
        }
    }

    /// RFC 9110 §5.5 field-value byte validator (visible ASCII `0x21..0x7E`, SP `0x20`, HTAB `0x09`, obs-text `0x80..0xFF`).
    /// Strictly rejects NUL, CR, LF, and all other control bytes (blocking CRLF injection).
    pub static fun isFieldVisibleCharacter(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '\t' || (b >= ' ' && b <= '~') || b >= 0x80
    }

    /// Validates an entire header name slice is non-empty and 100% RFC 9110 `tchar`.
    pub static fun isValidName(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        if n == 0 {
            return false
        }
        for i in 0..n {
            if !HeaderCodec.isTokenCharacter(buffer[offset + i]) {
                return false
            }
        }
        true
    }

    /// Case-insensitive comparison of `buf[off..off+n)` against a packed lowercase ASCII word (`n <= 8`).
    pub static fun equalsWordCaseInsensitive(_ buffer: Span<u8>, offset: usize, length n: usize, _ lowercaseWord: u64, wordLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count && wordLength <= 8
    } {
        if n != wordLength {
            return false
        }
        var w: u64 = 0
        for i in 0..n {
            let lb: u8 = HeaderCodec.asciiLowercase(buffer[offset + i])
            w = w | ((lb as u64) << ((i *% 8) as u64))
        }
        w == lowercaseWord
    }

    /// Case-insensitive comparison against a 16-byte lowercase header name split into `(lo8, hi_rem)`.
    pub static fun equalsPairCaseInsensitive(
        _ buffer: Span<u8>, offset: usize, length n: usize,
        lowWord: u64, highWord: u64, totalLength: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
        requires totalLength >= 9 && totalLength <= 16
    } {
        if n != totalLength {
            return false
        }
        var w0: u64 = 0
        for i in 0..8 {
            w0 = w0 | ((HeaderCodec.asciiLowercase(buffer[offset + i]) as u64) << ((i *% 8) as u64))
        }
        if w0 != lowWord {
            return false
        }
        var w1: u64 = 0
        let remaining: usize = totalLength -% 8
        for j in 0..remaining {
            w1 = w1 | ((HeaderCodec.asciiLowercase(buffer[offset + 8 + j]) as u64) << ((j *% 8) as u64))
        }
        w1 == highWord
    }

    /// Identifies hot header names in O(1) without allocation (`KnownHeader.*`).
    pub static fun classifyName(_ buffer: Span<u8>, offset: usize, length n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
        ensures result <= 10
    } {
        switch n {
            case 4 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x74736F68, wordLength: 4) { // host
                    return 1
                }
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x65746164, wordLength: 4) { // date
                    return 9
                }
                0
            }
            case 6 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x746365707865, wordLength: 6) { // expect
                    return 8
                }
                0
            }
            case 7 {
                if HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset, length: n, 0x65646172677075, wordLength: 7) { // upgrade
                    return 7
                }
                0
            }
            case 10 {
                // "connection" = "connecti" (0x697463656E6E6F63) + "on" (0x6E6F)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x697463656E6E6F63, highWord: 0x6E6F, totalLength: 10) {
                    return 4
                }
                // "user-agent" = "user-age" (0x6567612D72657375) + "nt" (0x746E)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x6567612D72657375, highWord: 0x746E, totalLength: 10) {
                    return 10
                }
                0
            }
            case 12 {
                // "content-type" = "content-" (0x2D746E65746E6F63) + "type" (0x65707974)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x2D746E65746E6F63, highWord: 0x65707974, totalLength: 12) {
                    return 5
                }
                0
            }
            case 14 {
                // "content-length" = "content-" (0x2D746E65746E6F63) + "length" (0x6874676E656C)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x2D746E65746E6F63, highWord: 0x6874676E656C, totalLength: 14) {
                    return 2
                }
                0
            }
            case 15 {
                // "accept-encoding" = "accept-e" (0x652D747065636361) + "ncoding" (0x676E69646F636E)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: n, lowWord: 0x652D747065636361, highWord: 0x676E69646F636E, totalLength: 15) {
                    return 6
                }
                0
            }
            case 17 {
                // "transfer-encoding" = "transfer" (8) + "-encodin" (8) + "g" (1)
                if HeaderCodec.equalsPairCaseInsensitive(buffer, offset: offset, length: 16, lowWord: 0x726566736E617274, highWord: 0x6E69646F636E652D, totalLength: 16)
                    && HeaderCodec.asciiLowercase(buffer[offset + 16]) == 'g'
                {
                    return 3
                }
                0
            }
            default { 0 }
        }
    }

    /// Strict RFC 9110 §8.6 decimal `Content-Length` parser (`out_val[0] = value`).
    /// Rejects empty, signs, spaces, non-digits, and > 18 digits (guaranteed overflow-free).
    pub static fun parseContentLength(_ buffer: Span<u8>, offset: usize, length n: usize, valueOutput: inout Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count && valueOutput.count >= 1
    } {
        if n == 0 || n > 18 {
            return false
        }
        var accumulator: u64 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            if b < '0' || b > '9' {
                return false
            }
            accumulator = (accumulator *% 10) +% ((b -% '0') as u64)
        }
        valueOutput[0] = accumulator
        true
    }

    /// Scratch-free RFC 9110 §8.6 decimal `Content-Length` parser returning `u64?` (`nil` on empty, non-digit, or > 18 digits).
    pub static fun parseContentLengthValue(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count
    } {
        guard n > 0, n <= 18 else { return nil }
        var accumulator: u64 = 0
        for i in 0..n {
            let b: u8 = buffer[offset + i]
            guard b >= '0', b <= '9' else { return nil }
            accumulator = (accumulator *% 10) +% ((b -% '0') as u64)
        }
        accumulator
    }

    /// Advances `start` past leading HTTP optional whitespace (`SP` / `HTAB`) within `buffer[offset + start .. offset + end)`.
    private static fun trimOwsStart(_ buffer: Span<u8>, offset: usize, start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && start <= end && end <= 4_096 && offset + end <= buffer.count
        ensures result >= start && result <= end
    } {
        var s: usize = start
        while s < end && (buffer[offset + s] == ' ' || buffer[offset + s] == '\t') invariant s >= start && s <= end limit end - s {
            s += 1
        }
        s
    }

    /// Retreats `end` past trailing HTTP optional whitespace (`SP` / `HTAB`) within `buffer[offset + start .. offset + end)`.
    private static fun trimOwsEnd(_ buffer: Span<u8>, offset: usize, start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && start <= end && end <= 4_096 && offset + end <= buffer.count
        ensures result >= start && result <= end
    } {
        var e: usize = end
        while e > start && (buffer[offset + e - 1] == ' ' || buffer[offset + e - 1] == '\t') invariant e >= start && e <= end limit e - start {
            e -= 1
        }
        e
    }

    /// Parses a `Content-Length` field value that is a single number or a comma-separated list of numbers that are all
    /// identical (`5, 5`), which RFC 9110 §8.6 / RFC 9112 §6.3 let a recipient collapse to one value. Differing values, empty
    /// elements, signs and non-digits are refused.
    pub static fun parseContentLengthList(_ buffer: Span<u8>, offset: usize, length n: usize, valueOutput: inout Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && n <= 4_095 && offset + n <= buffer.count && valueOutput.count >= 1
    } {
        var start: usize = 0
        var have = false
        var value: u64 = 0
        for i in 0..(n + 1) invariant start <= i {
            if i == n || buffer[offset + i] == ',' {
                let s: usize = HeaderCodec.trimOwsStart(buffer, offset: offset, start: start, end: i)
                let e: usize = HeaderCodec.trimOwsEnd(buffer, offset: offset, start: s, end: i)
                var one = Span<u64>(stack: 1)
                if !HeaderCodec.parseContentLength(buffer, offset: offset + s, length: e - s, &one) {
                    return false
                }
                if have && one[0] != value {
                    return false
                }
                have = true
                value = one[0]
                start = i + 1
            }
        }
        valueOutput[0] = value
        have
    }

    /// Whether a `Transfer-Encoding` field value lists exactly one coding and it is `chunked` (case-insensitive); empty list
    /// elements and optional whitespace are ignored (RFC 9110 §5.6.1.2), a second coding of any kind is refused (RFC 9112 §6.1).
    pub static fun isChunkedOnly(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && n <= 4_095 && offset + n <= buffer.count
    } {
        var start: usize = 0
        var codings: u32 = 0
        for i in 0..(n + 1) invariant start <= i && codings <= 1 {
            if i == n || buffer[offset + i] == ',' {
                let s: usize = HeaderCodec.trimOwsStart(buffer, offset: offset, start: start, end: i)
                let e: usize = HeaderCodec.trimOwsEnd(buffer, offset: offset, start: s, end: i)
                if e > s {
                    if codings > 0 {
                        return false
                    }
                    if !HeaderCodec.equalsWordCaseInsensitive(buffer, offset: offset + s, length: e - s, 0x64656B6E756863, wordLength: 7) {
                        return false
                    }
                    codings = 1
                }
                start = i + 1
            }
        }
        codings == 1
    }
}

/// Concise scratch-free header field view & `Content-Length` helpers (`HeaderField.*`).
pub struct HeaderField: Sendable {
    /// Scratch-free RFC 9110 §8.6 decimal `Content-Length` parser returning `u64?` (`nil` on empty, non-digit, or > 18 digits).
    @inline(always) pub static fun parseContentLengthValue(_ buffer: Span<u8>, offset: usize, length n: usize) -> u64?
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000 && n <= 4_096 && offset + n <= buffer.count } {
        HeaderCodec.parseContentLengthValue(buffer, offset: offset, length: n)
    }

    /// Zero-copy `Substring` of a packed header entry's name in `buffer`.
    @inline(always) pub static fun nameSlice(_ buffer: Span<u8>, entry: u64) -> Substring
    spec { effects no_alloc, no_recursion } { HeaderCodec.nameSlice(buffer, entry: entry) }

    /// Zero-copy `Substring` of a packed header entry's value in `buffer`.
    @inline(always) pub static fun valueSlice(_ buffer: Span<u8>, entry: u64) -> Substring
    spec { effects no_alloc, no_recursion } { HeaderCodec.valueSlice(buffer, entry: entry) }
}

test "HeaderCodec classifies hot headers & parses strict Content-Length" {
    let h1: Span<u8> = "Content-Length"
    let h2: Span<u8> = "Transfer-Encoding"
    let contentLengthText: Span<u8> = "12345"
    var contentLength = Span<u64>(stack: 1)
    let contentLengthValid: bool = HeaderCodec.parseContentLength(contentLengthText, offset: 0, length: 5, &contentLength) && contentLength[0] == 12_345
    let firstIdentifierValid: bool = HeaderCodec.classifyName(h1, offset: 0, length: 14) == KnownHeader.contentLength
    let secondIdentifierValid: bool = HeaderCodec.classifyName(h2, offset: 0, length: 17) == KnownHeader.transferEncoding
    expect(contentLengthValid)
    expect(firstIdentifierValid)
    expect(secondIdentifierValid)
}

test "HeaderCodec collapses identical Content-Length lists & validates Transfer-Encoding chunked-only" {
    var val = Span<u64>(stack: 1)
    let sameList: Span<u8> = " 42 , 42 "
    let diffList: Span<u8> = "42, 43"
    let teOk: Span<u8> = " , CHUNKED , "
    let teDup: Span<u8> = "gzip, chunked"
    expect(HeaderCodec.parseContentLengthList(sameList, offset: 0, length: sameList.count, &val) && val[0] == 42)
    expect(!HeaderCodec.parseContentLengthList(diffList, offset: 0, length: diffList.count, &val))
    expect(HeaderCodec.isChunkedOnly(teOk, offset: 0, length: teOk.count))
    expect(!HeaderCodec.isChunkedOnly(teDup, offset: 0, length: teDup.count))
}
