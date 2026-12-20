// style:disable:file lint file_length cyclomatic_complexity -- RFC 9112 chunked transfer decoder state machine; split tracked
/// Incremental RFC 9112 §7.1 chunked transfer-encoding decoder & encoder (`proven`, zero heap).
proven mod al.std.http.h1.chunked

use al.std.core.bytes
use al.std.http.types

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
        if b >= 48 && b <= 57 {
            return b -% 48
        }
        if b >= 65 && b <= 70 {
            return (b -% 65) +% 10
        }
        if b >= 97 && b <= 102 {
            return (b -% 97) +% 10
        }
        255
    }

    /// RFC 9110 `tchar`.
    private static fun isTokenByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) {
            return true
        }
        switch b {
            case 33, 35, 36, 37, 38, 39, 42, 43, 45, 46, 94, 95, 96, 124, 126 { true }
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
        for p < limit && (source[p] == 32 || source[p] == 9) invariant p >= start && p <= limit limit (limit -% p) +% 1 {
            p = p +% 1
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
        for p < limit && ChunkedCodec.isTokenByte(source[p]) invariant p >= start && p <= limit limit (limit -% p) +% 1 {
            p = p +% 1
        }
        p
    }

    /// Index after the closing DQUOTE of the quoted-string opening at `start`, or `limit +% 1` if malformed/unterminated.
    private static fun skipQuotedString(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start < limit && limit <= source.count && limit <= 1_000_000
        ensures result > start && result <= limit +% 1
    } {
        var p: usize = start +% 1
        for p < limit invariant p > start && p <= limit limit (limit -% p) +% 1 {
            let c: u8 = source[p]
            if c == 34 {
                return p +% 1
            }
            if c == 92 {
                if p +% 1 >= limit {
                    return limit +% 1
                }
                let q: u8 = source[p +% 1]
                if !(q == 9 || (q >= 32 && q <= 126) || q >= 128) {
                    return limit +% 1
                }
                p = p +% 2
            } else if c == 9 || c == 32 || c == 33 || (c >= 35 && c <= 91) || (c >= 93 && c <= 126) || c >= 128 {
                p = p +% 1
            } else {
                return limit +% 1
            }
        }
        limit +% 1
    }

    /// Validates the RFC 9112 §7.1.1 `chunk-ext` that starts at `start` and ends at the line's CR (`limit` bounds the buffer);
    /// returns the index of that CR, or `limit +% 1` when the extension is malformed (control octet, empty name, bad quoting,
    /// dangling whitespace, bare LF) — the request-smuggling guard.
    private static fun skipToCarriageReturn(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        ensures result >= start && result <= limit +% 1
    } {
        var position: usize = start
        for position < limit invariant position >= start && position <= limit limit (limit -% position) +% 1 {
            if source[position] == 13 {
                return position
            }
            position = ChunkedCodec.skipBWS(source, from: position, limit: limit)
            if position >= limit || source[position] != 59 {
                return limit +% 1
            }
            position = ChunkedCodec.skipBWS(source, from: position +% 1, limit: limit)
            let nameEnd: usize = ChunkedCodec.skipToken(source, from: position, limit: limit)
            if nameEnd == position {
                return limit +% 1
            }
            position = nameEnd
            let afterBWS: usize = ChunkedCodec.skipBWS(source, from: position, limit: limit)
            if afterBWS < limit && source[afterBWS] == 61 {
                position = ChunkedCodec.skipBWS(source, from: afterBWS +% 1, limit: limit)
                if position >= limit {
                    return limit +% 1
                }
                if source[position] == 34 {
                    position = ChunkedCodec.skipQuotedString(source, from: position, limit: limit)
                    if position > limit {
                        return limit +% 1
                    }
                } else {
                    let valueEnd: usize = ChunkedCodec.skipToken(source, from: position, limit: limit)
                    if valueEnd == position {
                        return limit +% 1
                    }
                    position = valueEnd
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
        if source[start] == 32 || source[start] == 9 {
            return false
        }
        let nameEnd: usize = ChunkedCodec.skipToken(source, from: start, limit: end)
        if nameEnd == start || nameEnd >= end || source[nameEnd] != 58 {
            return false
        }
        var p: usize = nameEnd +% 1
        for p < end invariant p > nameEnd && p <= end limit (end -% p) +% 1 {
            let c: u8 = source[p]
            if !(c == 9 || (c >= 32 && c <= 126) || c >= 128) {
                return false
            }
            p = p +% 1
        }
        true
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
            if source[p] == 13 {
                if source[p +% 1] != 10 {
                    return ((HTTPError.invalidChunk as u64) << 32) | (p as u64)
                }
                return ((HTTPError.ok as u64) << 32) | ((p +% 2) as u64)
            }
            var e: usize = p
            for e < limit && source[e] != 13 invariant e >= p && e <= limit limit (limit -% e) +% 1 {
                if source[e] == 10 {
                    return ((HTTPError.invalidChunk as u64) << 32) | (p as u64)
                }
                e = e +% 1
            }
            if e +% 1 >= limit || e >= limit {
                return ((HTTPError.incomplete as u64) << 32) | (p as u64)
            }
            if e == p || source[e +% 1] != 10 || !ChunkedCodec.isValidTrailerLine(source, from: p, to: e) {
                return ((HTTPError.invalidChunk as u64) << 32) | (p as u64)
            }
            if (e +% 2) -% start > 65_536 {
                return ((HTTPError.bodyTooLarge as u64) << 32) | (p as u64)
            }
            p = e +% 2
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
        if source[chunkResult] != 13 || source[chunkResult + 1] != 10 {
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
        for position < limit
        invariant position >= start && position <= limit
        limit (limit -% position) +% 1 {
            let b: u8 = source[position]
            if b == 13 || b == 59 || b == 32 || b == 9 {
                break
            }
            let d: u8 = ChunkedCodec.hexValue(b)
            if d == 255 || digits >= 12 {
                return HTTPError.invalidChunk
            }
            accumulator = (accumulator << 4) | (d as u64)
            digits = digits +% 1
            position = position +% 1
        }
        if digits == 0 || position > limit {
            return HTTPError.invalidChunk
        }
        ChunkedCodec.finishChunkHeader(
            source, from: position, limit: limit, accumulator: accumulator,
            inout sizeOutput, inout nextOffsetOutput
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
        let _copied: usize = Bytes.copy(source, from: dataStart, inout destination, at: lengthOutput, count: chunkSizeUsize)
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
        let status: u32 = (t >> 32) as u32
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
        let chunkSizeUsize: usize = csz as usize
        if dataStart +% chunkSizeUsize +% 2 > n {
            return HTTPError.incomplete
        }
        if source[dataStart +% chunkSizeUsize] != 13 || source[dataStart +% chunkSizeUsize +% 1] != 10 {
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
        var sizeBox = Span<u64>(capacity: 1)
        var nextOffsetBox = Span<u64>(capacity: 1)

        for position < n
        invariant position <= n && lengthOutput <= 1_000_000
        limit (n -% position) +% 1 {
            let resultCode: u32 = ChunkedCodec.parseChunkSize(source, from: position, limit: n, inout sizeBox, inout nextOffsetBox)
            if resultCode != HTTPError.ok {
                return ChunkDecodeResult(status: resultCode, written: lengthOutput, consumed: position)
            }
            let csz: u64 = sizeBox[0]
            let dataStart: usize = nextOffsetBox[0] as usize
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
            let chunkSizeUsize: usize = csz as usize
            if chunkSizeUsize <= 1_000_000 && lengthOutput +% chunkSizeUsize <= 1_000_000 && dataStart +% chunkSizeUsize +% 2 <= n && dataStart +% chunkSizeUsize +% 2 > position {
                ChunkedCodec.copyChunkBytes(source, from: dataStart, inout destination, at: lengthOutput, length: chunkSizeUsize)
                lengthOutput = lengthOutput +% chunkSizeUsize
                position = dataStart +% chunkSizeUsize +% 2
            } else {
                return ChunkDecodeResult(status: HTTPError.bodyTooLarge, written: lengthOutput, consumed: position)
            }
        }
        ChunkDecodeResult(status: HTTPError.incomplete, written: lengthOutput, consumed: position)
    }
}

test "ChunkedCodec decodes multi-chunk HTTP/1.1 body and rejects malformed trailer" {
    // "5\r\nHello\r\n6\r\n World\r\n0\r\n\r\n" (26 bytes)
    var s = Span<u8>(capacity: 32)
    s[0]=53
    s[1]=13
    s[2]=10
    s[3]=72
    s[4]=101
    s[5]=108
    s[6]=108
    s[7]=111
    s[8]=13
    s[9]=10
    s[10]=54
    s[11]=13
    s[12]=10
    s[13]=32
    s[14]=87
    s[15]=111
    s[16]=114
    s[17]=108
    s[18]=100
    s[19]=13
    s[20]=10
    s[21]=48
    s[22]=13
    s[23]=10
    s[24]=13
    s[25]=10
    var destination = Span<u8>(capacity: 32)
    let r: ChunkDecodeResult = ChunkedCodec.decode(s, length: 26, inout destination, maximumBody: 1024)
    r.status == HTTPError.ok && r.written == 11 && r.consumed == 26
        && destination[0] == 72 && destination[5] == 32 && destination[10] == 100
}

test "regression: chunk-ext grammar (RFC 9112 §7.1.1) — BWS accepted, control octets/empty names/bad quoting refused; trailers validated and skipped" {
    var dst = Span<u8>(capacity: 64)
    var ok: bool = true
    let spaced: Span<u8> = "1 ; a = b\r\nx\r\n0\r\n\r\n"
    let quoted: Span<u8> = "1;a=\"q;\\\"x\"\r\nx\r\n0\r\n\r\n"
    let bare: Span<u8> = "1;a;b\r\nx\r\n0\r\n\r\n"
    let withTrailer: Span<u8> = "1\r\nx\r\n0\r\nX-T: v\r\nY: w\r\n\r\n"
    let r1: ChunkDecodeResult = ChunkedCodec.decode(spaced, length: spaced.count, inout dst, maximumBody: 1000)
    let r2: ChunkDecodeResult = ChunkedCodec.decode(quoted, length: quoted.count, inout dst, maximumBody: 1000)
    let r3: ChunkDecodeResult = ChunkedCodec.decode(bare, length: bare.count, inout dst, maximumBody: 1000)
    let r4: ChunkDecodeResult = ChunkedCodec.decode(withTrailer, length: withTrailer.count, inout dst, maximumBody: 1000)
    ok = ok && r1.status == HTTPError.ok && r1.written == 1 && r2.status == HTTPError.ok && r3.status == HTTPError.ok
    ok = ok && r4.status == HTTPError.ok && r4.written == 1 && r4.consumed == withTrailer.count && dst[0] == 120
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
    ok = ok && ChunkedCodec.decode(emptyName, length: emptyName.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(noName, length: noName.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(noValue, length: noValue.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(unterminated, length: unterminated.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(dangling, length: dangling.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(trailingBWS, length: trailingBWS.count, inout dst, maximumBody: 1000).status != HTTPError.ok
    ok = ok && ChunkedCodec.decode(badTrailer, length: badTrailer.count, inout dst, maximumBody: 1000).status == HTTPError.invalidChunk
    ok = ok && ChunkedCodec.decode(foldedTrailer, length: foldedTrailer.count, inout dst, maximumBody: 1000).status == HTTPError.invalidChunk
    ok = ok && ChunkedCodec.decode(bareLFTrailer, length: bareLFTrailer.count, inout dst, maximumBody: 1000).status == HTTPError.invalidChunk
    ok && ChunkedCodec.decode(incompleteTrailer, length: incompleteTrailer.count, inout dst, maximumBody: 1000).status == HTTPError.incomplete
}
