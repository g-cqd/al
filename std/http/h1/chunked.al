/// Incremental RFC 9112 §7.1 chunked transfer-encoding decoder & encoder (`proven`, zero heap).
///
/// ```al
/// let wire: Span<u8> = "5\r\nhello\r\n0\r\n\r\n"
/// var dst = Span<u8>(stack: 16)
/// let r: ChunkDecodeResult = ChunkedCodec.decode(wire, length: wire.count, &dst, maximumBody: 1024)
/// expect(r.status == HTTPError.ok && r.written == 5 && dst[0] == 'h')
/// ```
proven mod al.std.http.h1.chunked

use al.std.core.bytes
use al.std.http.types
use al.std.text.ascii_num

/// Result of decoding one chunked HTTP/1.1 payload from `src[0..n)` into `dst`.
pub struct ChunkDecodeResult: Sendable {
    /// Decode status code (`HTTPError.ok` on success, `HTTPError.incomplete` if truncated).
    pub let status: u32
    /// Decoded payload bytes written into the output buffer.
    pub let written: usize
    /// Total wire bytes consumed from the chunked input buffer.
    pub let consumed: usize
}

/// RFC 9112 §7.1 chunked transfer-encoding codec (`proven`, `no_alloc`, `no_recursion`).
pub struct ChunkedCodec: Sendable {
    private static fun hexValue(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        AsciiNum.hexNibble(b)
    }

    /// RFC 9110 `tchar`.
    private static fun isTokenByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= '0' && b <= '9') || (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') {
            return true
        }
        switch b {
            case '!', '#', '$', '%', '&', '\'', '*', '+', '-', '.', '^', '_', '`', '|', '~' { true }
            default { false }
        }
    }

    private static fun skipBWS(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && (source[p] == ' ' || source[p] == '\t') invariant p >= start && p <= limit limit (limit -% p) +% 1 {
            p +%= 1
        }
        p
    }

    private static fun skipToken(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && ChunkedCodec.isTokenByte(source[p]) invariant p >= start && p <= limit limit (limit -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// RFC 9110 `field-vchar` / `quoted-pair` allowed byte (`HTAB`, `SP..~`, `obs-text`).
    private static fun isFieldTextByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '\t' || (b >= ' ' && b <= '~') || b >= 0x80
    }

    /// RFC 9110 `qdtext` unescaped quoted-string byte.
    private static fun isQuotedTextByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        ChunkedCodec.isFieldTextByte(b) && b != '"' && b != '\\'
    }

    /// Index after the closing DQUOTE of the quoted-string opening at `start`, `limit` if truncated,
    /// or `limit +% 1` if malformed (control octet or invalid escape).
    private static fun skipQuotedString(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start < limit && limit <= source.count && limit <= 1_000_000
        ensures result > start && result <= limit +% 1
    } {
        var p: usize = start +% 1
        while p < limit invariant p > start && p <= limit limit (limit -% p) +% 1 {
            let c: u8 = source[p]
            if c == '"' {
                return p +% 1
            }
            if c == '\\' {
                if p +% 1 >= limit {
                    return limit
                }
                if !ChunkedCodec.isFieldTextByte(source[p +% 1]) {
                    return limit +% 1
                }
                p +%= 2
            } else if ChunkedCodec.isQuotedTextByte(c) {
                p +%= 1
            } else {
                return limit +% 1
            }
        }
        limit
    }

    /// Parses an optional `= (token / quoted-string)` chunk-extension value starting at `afterBWS` (`source[afterBWS] == '='`).
    /// Returns the end offset, `limit` when truncated inside a valid prefix, or `limit +% 1` when malformed.
    private static fun skipExtensionValue(_ source: Span<u8>, from afterBWS: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires afterBWS < limit && limit <= source.count && limit <= 1_000_000
        ensures result >= afterBWS && result <= limit +% 1
    } {
        let position: usize = ChunkedCodec.skipBWS(source, from: afterBWS +% 1, limit: limit)
        if position >= limit {
            return limit
        }
        if source[position] == '"' {
            return ChunkedCodec.skipQuotedString(source, from: position, limit: limit)
        }
        let valueEnd: usize = ChunkedCodec.skipToken(source, from: position, limit: limit)
        valueEnd == position ? limit +% 1 : valueEnd
    }

    /// Validates the RFC 9112 §7.1.1 `chunk-ext` that starts at `start` and ends at the line's CR (`limit` bounds the buffer);
    /// returns the index of that CR, `limit` when truncated mid-extension (valid prefix -> `HTTPError.incomplete`),
    /// or `limit +% 1` when malformed (control octet, empty name, bad quoting, dangling whitespace, bare LF).
    private static fun skipToCarriageReturn(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        ensures result >= start && result <= limit +% 1
    } {
        var position: usize = start
        while position < limit invariant position >= start && position <= limit limit (limit -% position) +% 1 {
            if source[position] == '\r' {
                return position
            }
            position = ChunkedCodec.skipBWS(source, from: position, limit: limit)
            if position >= limit {
                return limit
            }
            if source[position] != ';' {
                return limit +% 1
            }
            position = ChunkedCodec.skipBWS(source, from: position +% 1, limit: limit)
            if position >= limit {
                return limit
            }
            let nameEnd: usize = ChunkedCodec.skipToken(source, from: position, limit: limit)
            if nameEnd == position {
                return limit +% 1
            }
            position = nameEnd
            let afterBWS: usize = ChunkedCodec.skipBWS(source, from: position, limit: limit)
            if afterBWS >= limit {
                return limit
            }
            if source[afterBWS] == '=' {
                position = ChunkedCodec.skipExtensionValue(source, from: afterBWS, limit: limit)
                if position >= limit {
                    return position
                }
            }
        }
        limit
    }

    /// Validates one trailer field-line `source[start..end)` (RFC 9112 §7.1.2 / RFC 9110 §5): `token ":" field-value`, no
    /// obs-fold, no control octets in the value.
    private static fun isValidTrailerLine(_ source: Span<u8>, from start: usize, to end: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= source.count && end <= 1_000_000
    } {
        if source[start] == ' ' || source[start] == '\t' {
            return false
        }
        let nameEnd: usize = ChunkedCodec.skipToken(source, from: start, limit: end)
        if nameEnd == start || nameEnd >= end || source[nameEnd] != ':' {
            return false
        }
        var p: usize = nameEnd +% 1
        while p < end invariant p > nameEnd && p <= end limit (end -% p) +% 1 {
            let c: u8 = source[p]
            if !(c == '\t' || (c >= ' ' && c <= '~') || c >= 0x80) {
                return false
            }
            p +%= 1
        }
        true
    }

    /// Scans one trailer field line starting at `start` to its CR, returning `(status << 32) | crOffset`.
    private static fun scanTrailerLine(_ source: Span<u8>, from start: usize, limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < limit && limit <= source.count && limit <= 1_000_000
    } {
        var e: usize = start
        while e < limit && source[e] != '\r' invariant e >= start && e <= limit limit (limit -% e) +% 1 {
            if source[e] == '\n' {
                return ((HTTPError.invalidChunk as u64) << 32) | (start as u64)
            }
            e +%= 1
        }
        if e +% 1 >= limit {
            return ((HTTPError.incomplete as u64) << 32) | (start as u64)
        }
        if e == start || source[e +% 1] != '\n' || !ChunkedCodec.isValidTrailerLine(source, from: start, to: e) {
            return ((HTTPError.invalidChunk as u64) << 32) | (start as u64)
        }
        ((HTTPError.ok as u64) << 32) | (e as u64)
    }

    /// Consumes the trailer section starting at `start` (after the last-chunk line): zero or more valid field-lines, then the empty
    /// line. Returns `(status << 32) | endOffset`: `HTTPError.ok` with the offset after the final CRLF, `HTTPError.incomplete`, or
    /// `HTTPError.invalidChunk`. At most 64 KiB of trailers are accepted (`HTTPError.bodyTooLarge` beyond).
    private static fun consumeTrailers(_ source: Span<u8>, from start: usize, limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
    } {
        var p: usize = start
        for _ in 0..(limit -% start) +% 1 invariant p >= start && p <= limit {
            if p +% 1 >= limit {
                return ((HTTPError.incomplete as u64) << 32) | (p as u64)
            }
            if source[p] == '\r' {
                let st: u32 = source[p +% 1] == '\n' ? HTTPError.ok : HTTPError.invalidChunk
                return ((st as u64) << 32) | ((st == HTTPError.ok ? p +% 2 : p) as u64)
            }
            let line: u64 = ChunkedCodec.scanTrailerLine(source, from: p, limit: limit)
            let st = (line >> 32) as u32
            if st != HTTPError.ok {
                return line
            }
            let nextP: usize = ((line & 0xFFFF_FFFF) as usize) +% 2
            if nextP -% start > 65_536 {
                return ((HTTPError.bodyTooLarge as u64) << 32) | (p as u64)
            }
            if nextP > limit {
                return ((HTTPError.incomplete as u64) << 32) | (p as u64)
            }
            p = nextP
        }
        ((HTTPError.incomplete as u64) << 32) | (p as u64)
    }

    private static fun finishChunkHeader(
        _ source: Span<u8>,
        from position: usize,
        limit: usize,
        accumulator: u64,
        sizeOutput: inout Span<u64>,
        nextOffsetOutput: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= source.count && limit <= 1_000_000
        requires sizeOutput.count >= 1 && nextOffsetOutput.count >= 1
    } {
        let chunkResult: usize = ChunkedCodec.skipToCarriageReturn(source, from: position, limit: limit)
        if chunkResult > limit {
            return HTTPError.invalidChunk
        }
        if chunkResult +% 1 >= limit {
            return HTTPError.incomplete
        }
        if source[chunkResult] != '\r' || source[chunkResult + 1] != '\n' {
            return HTTPError.invalidChunk
        }
        sizeOutput[0] = accumulator
        nextOffsetOutput[0] = (chunkResult +% 2) as u64
        HTTPError.ok
    }

    private static fun parseChunkSize(
        _ source: Span<u8>,
        from start: usize,
        limit: usize,
        sizeOutput: inout Span<u64>,
        nextOffsetOutput: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        requires sizeOutput.count >= 1 && nextOffsetOutput.count >= 1
    } {
        var position: usize = start
        var accumulator: u64 = 0
        var digits: u32 = 0
        while position < limit
        invariant position >= start && position <= limit
        limit (limit -% position) +% 1 {
            let b: u8 = source[position]
            if b == '\r' || b == ';' || b == ' ' || b == '\t' {
                break
            }
            let d: u8 = ChunkedCodec.hexValue(b)
            if d == 255 || digits >= 12 {
                return HTTPError.invalidChunk
            }
            accumulator = (accumulator << 4) | (d as u64)
            digits +%= 1
            position +%= 1
        }
        if digits == 0 || position > limit {
            return HTTPError.invalidChunk
        }
        ChunkedCodec.finishChunkHeader(
            source, from: position, limit: limit, accumulator: accumulator,
            &sizeOutput, &nextOffsetOutput
        )
    }

    private static fun copyChunkBytes(
        _ source: Span<u8>, from dataStart: usize,
        destination: inout Span<u8>, at lengthOutput: usize,
        length chunkSizeUsize: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires dataStart <= 1_000_000 && lengthOutput <= 1_000_000 && chunkSizeUsize <= 1_000_000
        requires source.count <= 1_000_000_000 && destination.count <= 1_000_000_000
    } {
        let _copied: usize = Bytes.copy(source, from: dataStart, &destination, at: lengthOutput, count: chunkSizeUsize)
    }

    private static fun finishZeroChunk(
        _ source: Span<u8>,
        dataStart: usize,
        n: usize,
        lengthOutput: usize,
        position: usize
    ) -> ChunkDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires n <= source.count && n <= 1_000_000 && dataStart <= n
    } {
        let t: u64 = ChunkedCodec.consumeTrailers(source, from: dataStart, limit: n)
        let status = (t >> 32) as u32
        if status != HTTPError.ok {
            return ChunkDecodeResult(status: status, written: lengthOutput, consumed: position)
        }
        ChunkDecodeResult(status: HTTPError.ok, written: lengthOutput, consumed: (t & 0xFFFF_FFFF) as usize)
    }

    private static fun validateChunkData(
        _ source: Span<u8>,
        dataStart: usize,
        csz: u64,
        n: usize,
        lengthOutput: usize,
        destinationCapacity: usize,
        maximumBody: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n <= source.count && n <= 1_000_000 && dataStart <= n
    } {
        if (lengthOutput as u64) +% csz > maximumBody || (lengthOutput as u64) +% csz > (destinationCapacity as u64) || csz > 1_000_000 {
            return HTTPError.bodyTooLarge
        }
        let chunkSizeUsize = csz as usize
        if dataStart +% chunkSizeUsize +% 2 > n {
            return HTTPError.incomplete
        }
        if source[dataStart +% chunkSizeUsize] != '\r' || source[dataStart +% chunkSizeUsize +% 1] != '\n' {
            return HTTPError.invalidChunk
        }
        HTTPError.ok
    }

    /// Decodes a complete chunked body from `src[0..n)` into `dst[0..dst.count)`.
    pub static fun decode(_ source: Span<u8>, length n: usize, destination: inout Span<u8>, maximumBody: u64) -> ChunkDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires n <= source.count && n <= 1_000_000 && source.count <= 1_000_000_000 && destination.count <= 1_000_000_000
    } {
        var position: usize = 0
        var lengthOutput: usize = 0
        var sizeBox = Span<u64>(stack: 1)
        var nextOffsetBox = Span<u64>(stack: 1)

        while position < n
        invariant position <= n && lengthOutput <= 1_000_000
        limit (n -% position) +% 1 {
            let resultCode: u32 = ChunkedCodec.parseChunkSize(source, from: position, limit: n, &sizeBox, &nextOffsetBox)
            if resultCode != HTTPError.ok {
                return ChunkDecodeResult(status: resultCode, written: lengthOutput, consumed: position)
            }
            let csz: u64 = sizeBox[0]
            let dataStart = nextOffsetBox[0] as usize
            if dataStart > n {
                return ChunkDecodeResult(status: HTTPError.invalidChunk, written: lengthOutput, consumed: position)
            }
            if csz == 0 {
                return ChunkedCodec.finishZeroChunk(source, dataStart: dataStart, n: n, lengthOutput: lengthOutput, position: position)
            }
            let drc: u32 = ChunkedCodec.validateChunkData(
                source, dataStart: dataStart, csz: csz, n: n, lengthOutput: lengthOutput,
                destinationCapacity: destination.count, maximumBody: maximumBody
            )
            if drc != HTTPError.ok {
                return ChunkDecodeResult(status: drc, written: lengthOutput, consumed: position)
            }
            let chunkSizeUsize = csz as usize
            if chunkSizeUsize <= 1_000_000 && lengthOutput +% chunkSizeUsize <= 1_000_000 && dataStart +% chunkSizeUsize +% 2 <= n && dataStart +% chunkSizeUsize +% 2 > position {
                ChunkedCodec.copyChunkBytes(source, from: dataStart, &destination, at: lengthOutput, length: chunkSizeUsize)
                lengthOutput +%= chunkSizeUsize
                position = dataStart +% chunkSizeUsize +% 2
            } else {
                return ChunkDecodeResult(status: HTTPError.bodyTooLarge, written: lengthOutput, consumed: position)
            }
        }
        ChunkDecodeResult(status: HTTPError.incomplete, written: lengthOutput, consumed: position)
    }
}

test "ChunkedCodec decodes multi-chunk HTTP/1.1 body and rejects malformed trailer" {
    let s: Span<u8> = "5\r\nHello\r\n6\r\n World\r\n0\r\n\r\n"
    var destination = Span<u8>(stack: 32)
    let r: ChunkDecodeResult = ChunkedCodec.decode(s, length: s.count, &destination, maximumBody: 1024)
    expect(r.status == HTTPError.ok)
    expect(r.written == 11)
    expect(r.consumed == 26)
    expect(destination[0] == 'H')
    expect(destination[5] == ' ')
    expect(destination[10] == 'd')
}

test "regression: chunk-ext grammar (RFC 9112 §7.1.1) accepts BWS, quoted values & valid trailers" {
    var dst = Span<u8>(stack: 64)
    let spaced: Span<u8> = "1 ; a = b\r\nx\r\n0\r\n\r\n"
    let quoted: Span<u8> = "1;a=\"q;\\\"x\"\r\nx\r\n0\r\n\r\n"
    let bare: Span<u8> = "1;a;b\r\nx\r\n0\r\n\r\n"
    let withTrailer: Span<u8> = "1\r\nx\r\n0\r\nX-T: v\r\nY: w\r\n\r\n"
    let r1: ChunkDecodeResult = ChunkedCodec.decode(spaced, length: spaced.count, &dst, maximumBody: 1000)
    let r2: ChunkDecodeResult = ChunkedCodec.decode(quoted, length: quoted.count, &dst, maximumBody: 1000)
    let r3: ChunkDecodeResult = ChunkedCodec.decode(bare, length: bare.count, &dst, maximumBody: 1000)
    let r4: ChunkDecodeResult = ChunkedCodec.decode(withTrailer, length: withTrailer.count, &dst, maximumBody: 1000)
    expect(r1.status == HTTPError.ok && r1.written == 1)
    expect(r2.status == HTTPError.ok && r3.status == HTTPError.ok)
    expect(r4.status == HTTPError.ok && r4.written == 1 && r4.consumed == withTrailer.count && dst[0] == 'x')
}

test "regression: chunk-ext & trailer smuggling guards reject empty names, bad quoting, obs-fold & bare LF" {
    var dst = Span<u8>(stack: 64)
    let emptyName: Span<u8> = "1;\r\nx\r\n0\r\n\r\n"
    let noName: Span<u8> = "1;=b\r\nx\r\n0\r\n\r\n"
    let noValue: Span<u8> = "1;a=\r\nx\r\n0\r\n\r\n"
    let unterminated: Span<u8> = "1;a=\"b\r\nx\r\n0\r\n\r\n"
    let dangling: Span<u8> = "1 \r\nx\r\n0\r\n\r\n"
    let trailingBWS: Span<u8> = "1;a \r\nx\r\n0\r\n\r\n"
    let badTrailer: Span<u8> = "1\r\nx\r\n0\r\nbad trailer\r\n\r\n"
    let foldedTrailer: Span<u8> = "1\r\nx\r\n0\r\nX: a\r\n b\r\n\r\n"
    let bareLFTrailer: Span<u8> = "1\r\nx\r\n0\r\nX: a\n\r\n"
    let incompleteTrailer: Span<u8> = "1\r\nx\r\n0\r\nX: a\r\n"
    expect(ChunkedCodec.decode(emptyName, length: emptyName.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(noName, length: noName.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(noValue, length: noValue.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(unterminated, length: unterminated.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(dangling, length: dangling.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(trailingBWS, length: trailingBWS.count, &dst, maximumBody: 1000).status != HTTPError.ok)
    expect(ChunkedCodec.decode(badTrailer, length: badTrailer.count, &dst, maximumBody: 1000).status == HTTPError.invalidChunk)
    expect(ChunkedCodec.decode(foldedTrailer, length: foldedTrailer.count, &dst, maximumBody: 1000).status == HTTPError.invalidChunk)
    expect(ChunkedCodec.decode(bareLFTrailer, length: bareLFTrailer.count, &dst, maximumBody: 1000).status == HTTPError.invalidChunk)
    expect(ChunkedCodec.decode(incompleteTrailer, length: incompleteTrailer.count, &dst, maximumBody: 1000).status == HTTPError.incomplete)
}

test "regression: prefix-monotonicity holds for all truncated chunk-ext prefixes" {
    var dst = Span<u8>(stack: 64)
    let full: Span<u8> = "1 ; a = \"hi\\\"x\"; b=2\r\nx\r\n0\r\nX-T: 1\r\n\r\n"
    for prefixLen in 0..full.count {
        let r: ChunkDecodeResult = ChunkedCodec.decode(full, length: prefixLen, &dst, maximumBody: 1000)
        expect(r.status == HTTPError.incomplete)
    }
    let done: ChunkDecodeResult = ChunkedCodec.decode(full, length: full.count, &dst, maximumBody: 1000)
    expect(done.status == HTTPError.ok && done.written == 1 && dst[0] == 'x')
}
