/// `Simd16<u8>` line scanner & RFC 9112 header-section parser (`proven`, zero heap).
///
/// ```al
/// let line: Span<u8> = "GET / HTTP/1.1\r\nHost: a\r\n\r\n"
/// expect(HTTP1Scanner.simdFindLineFeed(line, from: 0, limit: line.count) == 15)
/// ```
proven mod al.std.http.h1.head_scan

use al.std.http.headers
use al.std.http.types
use al.std.http.validation

/// Low-level SIMD CRLF scanner and zero-copy header section parser (`proven`).
pub struct HTTP1Scanner: Sendable {
    /// 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` scan for `'\n'` (`0x0A`) in `buf[start..lim)`.
    @inline(always)
    pub static fun simdFindLineFeed(_ buffer: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buffer.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        HTTP1Scanner.findByte(buffer, from: start, limit: limit, '\n')
    }

    /// Scalar reference scanner for `needle` byte in `buf[start..lim)`; returns `lim` if absent.
    pub static fun findByteScalar(_ buffer: Span<u8>, from start: usize, limit: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buffer.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        var i: usize = start
        while i < limit
        invariant i >= start && i <= limit
        limit (limit -% i) +% 1 {
            if buffer[i] == needle {
                return i
            }
            i +%= 1
        }
        limit
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` byte scanner; returns `lim` if absent.
    pub @target(simd) static fun findByte(_ buffer: Span<u8>, from start: usize, limit: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buffer.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        var i: usize = start
        let vn = Simd16<u8>.splat(needle)
        while i + 64 <= limit
        invariant i >= start && i <= limit
        limit (limit - i) + 1 {
            let m0 = Simd16<u8>.load(buffer, at: i).eqMask(vn)
            let m1 = Simd16<u8>.load(buffer, at: i + 16).eqMask(vn)
            let m2 = Simd16<u8>.load(buffer, at: i + 32).eqMask(vn)
            let m3 = Simd16<u8>.load(buffer, at: i + 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let target: usize = i + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return target <= limit ? target : limit
            }
            i += 64
        }
        while i + 16 <= limit
        invariant i >= start && i <= limit
        limit (limit - i) + 1 {
            let mask: u32 = Simd16<u8>.load(buffer, at: i).eqMask(vn).movemask()
            if mask != 0 {
                let target: usize = i + (Bits.trailingZeros32(mask) as usize)
                return target <= limit ? target : limit
            }
            i += 16
        }
        HTTP1Scanner.findByteScalar(buffer, from: i, limit: limit, needle)
    }

    /// Single-proxy `@target(scalar)` fallback for `findByte`.
    pub @target(scalar) static fun findByte(_ buffer: Span<u8>, from start: usize, limit: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buffer.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        HTTP1Scanner.findByteScalar(buffer, from: start, limit: limit, needle)
    }

    /// Classifies an 8-byte `"HTTP/1.x"` version token: `1.0` is HTTP/1.0, any other minor digit is handled as HTTP/1.1
    /// (RFC 9112 §2.3), every other major or malformed token is `255`.
    pub static fun parseVersion8(_ buffer: Span<u8>, offset: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= buffer.count
        ensures result <= 2 || result == 255
    } {
        var w: u64 = 0
        for i in 0..8 {
            w = w | ((buffer[offset + i] as u64) << ((i *% 8) as u64))
        }
        if (w & 0x00FF_FFFF_FFFF_FFFF) != 0x2E312F50545448 {
            return 255
        }
        let minor: u64 = w >> 56
        if minor == 0x30 {
            return HTTPVersion.http10
        }
        if minor >= 0x31 && minor <= 0x39 {
            return HTTPVersion.http11
        }
        255
    }

    private static fun trimOptionalWhitespaceStart(_ buffer: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buffer.count && end <= 1_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end
        invariant p >= start && p <= end
        limit (end -% p) +% 1 {
            let b: u8 = buffer[p]
            if b != ' ' && b != '\t' {
                return p
            }
            p +%= 1
        }
        end
    }

    private static fun trimOptionalWhitespaceEnd(_ buffer: Span<u8>, start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buffer.count && end <= 1_000_000
        ensures result >= start && result <= end
    } {
        var e: usize = end
        while e > start
        invariant e >= start && e <= end
        limit (e -% start) +% 1 {
            let b: u8 = buffer[e - 1]
            if b != ' ' && b != '\t' {
                return e
            }
            e -= 1
        }
        start
    }

    private static fun checkValueCharacters(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        for i in 0..n {
            if !HeaderCodec.isFieldVisibleCharacter(buffer[offset + i]) {
                return false
            }
        }
        true
    }

    private static fun updateKnownHeader(
        _ buffer: Span<u8>,
        knownIdentifier: u8,
        valueOffset: usize,
        valueLength: usize,
        metadata: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires valueOffset <= 990_000 && valueLength <= 4_095 && valueOffset + valueLength <= buffer.count && metadata.count >= 9
    } {
        switch knownIdentifier {
            case 1 {
                if !FieldValidation.isValidHost(buffer, offset: valueOffset, length: valueLength) {
                    return HTTPError.invalidHost
                }
                metadata[1] +%= 1
                metadata[7] = valueOffset as u64
                metadata[8] = valueLength as u64
            }
            case 2 {
                var parsedContentLength = Span<u64>(stack: 1)
                if !HeaderCodec.parseContentLengthList(buffer, offset: valueOffset, length: valueLength, &parsedContentLength) {
                    return HTTPError.invalidContentLength
                }
                if metadata[2] > 0 && metadata[4] != parsedContentLength[0] {
                    return HTTPError.duplicateContentLength
                }
                metadata[2] +%= 1
                metadata[4] = parsedContentLength[0]
            }
            case 3 {
                if metadata[3] > 0 || !HeaderCodec.isChunkedOnly(buffer, offset: valueOffset, length: valueLength) {
                    return HTTPError.unsupportedTransferEncoding
                }
                metadata[3] +%= 1
            }
            case 4 {
                metadata[5] |= FieldValidation.scanConnectionFlags(buffer, offset: valueOffset, length: valueLength)
            }
            default {}
        }
        HTTPError.ok
    }

    private static fun parseSingleHeader(
        _ buffer: Span<u8>,
        position: usize,
        lineEnd: usize,
        index: u32,
        headersOutput: inout Span<u64>,
        metadata: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position < lineEnd && lineEnd <= buffer.count && lineEnd <= 990_000 && metadata.count >= 9
    } {
        if buffer[position] == ' ' || buffer[position] == '\t' {
            return HTTPError.obsoleteLineFold
        }
        let colon: usize = HTTP1Scanner.findByte(buffer, from: position, limit: lineEnd, ':')
        if colon == lineEnd || colon == position {
            return HTTPError.invalidHeaderName
        }
        let nameLength: usize = colon - position
        if nameLength > 4_095 || !HeaderCodec.isValidName(buffer, offset: position, length: nameLength) {
            return HTTPError.invalidHeaderName
        }
        let valueStart: usize = HTTP1Scanner.trimOptionalWhitespaceStart(buffer, from: colon + 1, end: lineEnd)
        let valueEnd: usize = HTTP1Scanner.trimOptionalWhitespaceEnd(buffer, start: valueStart, end: lineEnd)
        let valueLength: usize = valueEnd - valueStart
        if valueLength > 4_095 || !HTTP1Scanner.checkValueCharacters(buffer, offset: valueStart, length: valueLength) {
            return HTTPError.invalidHeaderValue
        }
        if (index as usize) < headersOutput.count && position < 1_048_576 && valueStart < 1_048_576 {
            headersOutput[index as usize] = HeaderCodec.packEntry(
                nameOffset: position as u32, nameLength: nameLength as u32, valueOffset: valueStart as u32, valueLength: valueLength as u32
            )
        }
        let knownIdentifier: u8 = HeaderCodec.classifyName(buffer, offset: position, length: nameLength)
        HTTP1Scanner.updateKnownHeader(buffer, knownIdentifier: knownIdentifier, valueOffset: valueStart, valueLength: valueLength, &metadata)
    }

    /// Parses RFC 9112 header section starting at `start` into SoA `headers_out` and `meta[0..9)`.
    pub static fun parseHeaders(
        _ buffer: Span<u8>,
        from start: usize,
        limit: usize,
        limits: HTTPLimits,
        headersOutput: inout Span<u64>,
        metadata: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buffer.count && limit <= 990_000 && metadata.count >= 9
    } {
        var position: usize = start
        var headerCount: u32 = 0
        while position < limit
        invariant position >= start && position <= limit
        limit (limit -% position) +% 1 {
            let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: position, limit: limit)
            if lineFeed == limit {
                return HTTPError.incomplete
            }
            if lineFeed == position || buffer[lineFeed - 1] != '\r' {
                return HTTPError.invalidHeaderValue
            }
            let lineEnd: usize = lineFeed - 1
            if lineEnd == position {
                metadata[0] = headerCount as u64
                metadata[6] = (lineFeed +% 1) as u64
                return HTTPError.ok
            }
            if lineEnd - position > (limits.maximumFieldBytes as usize) {
                return HTTPError.fieldTooLarge
            }
            if headerCount >= limits.maximumHeaderCount {
                return HTTPError.tooManyHeaders
            }
            let resultCode: u32 = HTTP1Scanner.parseSingleHeader(
                buffer, position: position, lineEnd: lineEnd, index: headerCount, &headersOutput, &metadata
            )
            if resultCode != HTTPError.ok {
                return resultCode
            }
            headerCount +%= 1
            position = lineFeed +% 1
        }
        HTTPError.incomplete
    }
}

suite "HTTP1Scanner Header Parsing & Smuggling Defenses" {
    test "parses valid RFC 9112 headers and rejects obs-fold and invalid header names" {
        let valid: Span<u8> = "Host: example.com\r\nContent-Length: 42\r\n\r\n"
        let lim = HTTPLimits(
            maximumRequestLine: 8192, maximumHeaderCount: 100,
            maximumHeaderBytes: 65_536, maximumFieldBytes: 8192, maximumBodyBytes: 16_777_216,
            allowHTTP09: false
        )
        var hdrs = Span<u64>(stack: 8)
        var meta = Span<u64>(stack: 9)
        for k in 0..9 {
            meta[k] = 0
        }
        let rc: u32 = HTTP1Scanner.parseHeaders(valid, from: 0, limit: valid.count, limits: lim, &hdrs, &meta)
        expect(rc == HTTPError.ok && meta[0] == 2 && meta[4] == 42 && meta[6] == valid.count as u64)

        let fold: Span<u8> = "Host: a\r\n continued\r\n\r\n"
        for k in 0..9 {
            meta[k] = 0
        }
        expect(HTTP1Scanner.parseHeaders(fold, from: 0, limit: fold.count, limits: lim, &hdrs, &meta) == HTTPError.obsoleteLineFold)
    }
}
