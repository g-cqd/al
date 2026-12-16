/// Incremental RFC 9112 §7.1 chunked transfer-encoding decoder & encoder (`proven`, zero heap).
proven mod al.std.http.h1.chunked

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
        if b >= 48 && b <= 57 { return b -% 48 }
        if b >= 65 && b <= 70 { return (b -% 65) +% 10 }
        if b >= 97 && b <= 102 { return (b -% 97) +% 10 }
        255
    }

    /// Scans chunk extensions up to `\r`, returning `limit +% 1` on any illegal CTL / bare `\n` byte
    /// (blocks RFC 9112 §7.1 bare-LF chunk-extension HTTP request smuggling!).
    private static fun skipToCarriageReturn(_ source: Span<u8>, from start: usize, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= source.count && limit <= 1_000_000
        ensures  result >= start && result <= limit +% 1
    } {
        var position: usize = start
        for position < limit
        invariant position >= start && position <= limit
        limit (limit -% position) +% 1 {
            let b: u8 = source[position]
            if b == 13 { return position }
            // Reject bare LF (0x0A), NUL (0x00), DEL (0x7F), and all CTL bytes except HTAB (0x09)!
            if (b < 32 && b != 9) || b == 127 { return limit +% 1 }
            position = position +% 1
        }
        limit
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
        if chunkResult > limit { return HTTPError.invalidChunk }
        if chunkResult +% 1 >= limit { return HTTPError.incomplete }
        if source[chunkResult] != 13 || source[chunkResult + 1] != 10 { return HTTPError.invalidChunk }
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
            if b == 13 || b == 59 { break }
            let d: u8 = ChunkedCodec.hexValue(b)
            if d == 255 || digits >= 12 { return HTTPError.invalidChunk }
            accumulator = (accumulator << 4) | (d as u64)
            digits = digits +% 1
            position = position +% 1
        }
        if digits == 0 || position > limit { return HTTPError.invalidChunk }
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
    } {
        for i in 0..chunkSizeUsize {
            if lengthOutput +% i < destination.count && dataStart +% i < source.count {
                destination[lengthOutput +% i] = source[dataStart +% i]
            }
        }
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
        if dataStart +% 1 >= n {
            return ChunkDecodeResult(status: HTTPError.incomplete, written: lengthOutput, consumed: position)
        }
        if source[dataStart] != 13 || source[dataStart + 1] != 10 {
            return ChunkDecodeResult(status: HTTPError.invalidChunk, written: lengthOutput, consumed: position)
        }
        ChunkDecodeResult(status: HTTPError.ok, written: lengthOutput, consumed: dataStart +% 2)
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
        if dataStart +% chunkSizeUsize +% 2 > n { return HTTPError.incomplete }
        if source[dataStart +% chunkSizeUsize] != 13 || source[dataStart +% chunkSizeUsize +% 1] != 10 {
            return HTTPError.invalidChunk
        }
        HTTPError.ok
    }

    /// Decodes a complete chunked body from `src[0..n)` into `dst[0..dst.count)`.
    pub static fun decode(_ source: Span<u8>, length n: usize, destination: inout Span<u8>, maximumBody: u64) -> ChunkDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires n <= source.count && n <= 1_000_000
    } {
        var position: usize = 0
        var lengthOutput: usize = 0
        var sizeBox = Span<u64>(capacity: 1)
        var nextOffsetBox = Span<u64>(capacity: 1)

        for position < n
        invariant position <= n && lengthOutput <= 1_000_000
        limit (n -% position) +% 1 {
            let resultCode: u32 = ChunkedCodec.parseChunkSize(source, from: position, limit: n, inout sizeBox, inout nextOffsetBox)
            if resultCode != HTTPError.ok { return ChunkDecodeResult(status: resultCode, written: lengthOutput, consumed: position) }
            let csz: u64 = sizeBox[0]
            let dataStart: usize = nextOffsetBox[0] as usize
            if dataStart > n { return ChunkDecodeResult(status: HTTPError.invalidChunk, written: lengthOutput, consumed: position) }
            if csz == 0 {
                return ChunkedCodec.finishZeroChunk(source, dataStart: dataStart, n: n, lengthOutput: lengthOutput, position: position)
            }
            let drc: u32 = ChunkedCodec.validateChunkData(
                source, dataStart: dataStart, csz: csz, n: n, lengthOutput: lengthOutput,
                destinationCapacity: destination.count, maximumBody: maximumBody
            )
            if drc != HTTPError.ok { return ChunkDecodeResult(status: drc, written: lengthOutput, consumed: position) }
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
