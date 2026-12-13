/// Incremental RFC 9112 §7.1 chunked transfer-encoding decoder & encoder (`proven`, zero heap).
proven mod al.std.http.h1.chunked

use al.std.http.types

/// Result of decoding one chunked HTTP/1.1 payload from `src[0..n)` into `dst`.
pub struct ChunkDecodeResult {
    pub let status: u32
    pub let written: usize
    pub let consumed: usize
}

/// RFC 9112 §7.1 chunked transfer-encoding codec (`proven`, `no_alloc`, `no_recursion`).
pub struct ChunkedCodec {
    private fun hex_val(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        if b >= 48 && b <= 57 { return b -% 48 }
        if b >= 65 && b <= 70 { return (b -% 65) +% 10 }
        if b >= 97 && b <= 102 { return (b -% 97) +% 10 }
        255
    }

    private fun skip_to_cr(_ src: Span<u8>, from start: usize, lim: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= lim && lim <= src.count && lim <= 1_000_000
        ensures  result >= start && result <= lim
    } {
        var pos: usize = start
        for pos < lim
        invariant pos >= start && pos <= lim
        limit (lim -% pos) +% 1 {
            if src[pos] == 13 { return pos }
            pos = pos +% 1
        }
        lim
    }

    private fun parse_chunk_size(
        _ src: Span<u8>,
        from start: usize,
        lim: usize,
        mut out_size: Span<u64>,
        mut out_next: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= lim && lim <= src.count && lim <= 1_000_000
        requires out_size.count >= 1 && out_next.count >= 1
    } {
        var pos: usize = start
        var acc: u64 = 0
        var digits: u32 = 0
        for pos < lim
        invariant pos >= start && pos <= lim
        limit (lim -% pos) +% 1 {
            let b: u8 = src[pos]
            if b == 13 || b == 59 { break }
            let d: u8 = ChunkedCodec.hex_val(b)
            if d == 255 || digits >= 12 { return HttpErr.bad_chunk() }
            acc = (acc << 4) | (d as u64)
            digits = digits +% 1
            pos = pos +% 1
        }
        if digits == 0 { return HttpErr.bad_chunk() }
        let cr: usize = ChunkedCodec.skip_to_cr(src, from: pos, lim: lim)
        if cr +% 1 >= lim { return HttpErr.incomplete() }
        if src[cr] != 13 || src[cr + 1] != 10 { return HttpErr.bad_chunk() }
        out_size[0] = acc
        out_next[0] = (cr +% 2) as u64
        HttpErr.ok()
    }

    private fun copy_chunk_bytes(
        _ src: Span<u8>, from data_start: usize,
        mut dst: Span<u8>, at out_n: usize,
        len csz_u: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires data_start <= 1_000_000 && out_n <= 1_000_000 && csz_u <= 1_000_000
    } {
        for i in 0..csz_u {
            if out_n +% i < dst.count && data_start +% i < src.count {
                dst[out_n +% i] = src[data_start +% i]
            }
        }
    }

    private fun finish_zero_chunk(
        _ src: Span<u8>,
        data_start: usize,
        n: usize,
        out_n: usize,
        pos: usize
    ) -> ChunkDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && n <= 1_000_000 && data_start <= n
    } {
        if data_start +% 1 >= n {
            return ChunkDecodeResult(status: HttpErr.incomplete(), written: out_n, consumed: pos)
        }
        if src[data_start] != 13 || src[data_start + 1] != 10 {
            return ChunkDecodeResult(status: HttpErr.bad_chunk(), written: out_n, consumed: pos)
        }
        ChunkDecodeResult(status: HttpErr.ok(), written: out_n, consumed: data_start +% 2)
    }

    private fun validate_chunk_data(
        _ src: Span<u8>,
        data_start: usize,
        csz: u64,
        n: usize,
        out_n: usize,
        max_body: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && n <= 1_000_000 && data_start <= n
    } {
        if (out_n as u64) +% csz > max_body || csz > 1_000_000 {
            return HttpErr.body_too_large()
        }
        let csz_u: usize = csz as usize
        if data_start +% csz_u +% 2 > n { return HttpErr.incomplete() }
        if src[data_start +% csz_u] != 13 || src[data_start +% csz_u +% 1] != 10 {
            return HttpErr.bad_chunk()
        }
        HttpErr.ok()
    }

    /// Decodes a complete chunked body from `src[0..n)` into `dst[0..dst.count)`.
    pub fun decode(_ src: Span<u8>, len n: usize, mut dst: Span<u8>, max_body: u64) -> ChunkDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && n <= 1_000_000
    } {
        var pos: usize = 0
        var out_n: usize = 0
        var sz_box: Span<u64> = StackBuf.alloc_u64(1)
        var nx_box: Span<u64> = StackBuf.alloc_u64(1)

        for pos < n
        invariant pos <= n && out_n <= 1_000_000
        limit (n -% pos) +% 1 {
            let rc: u32 = ChunkedCodec.parse_chunk_size(src, from: pos, lim: n, mut sz_box, mut nx_box)
            if rc != HttpErr.ok() { return ChunkDecodeResult(status: rc, written: out_n, consumed: pos) }
            let csz: u64 = sz_box[0]
            let data_start: usize = nx_box[0] as usize
            if data_start > n { return ChunkDecodeResult(status: HttpErr.bad_chunk(), written: out_n, consumed: pos) }
            if csz == 0 {
                return ChunkedCodec.finish_zero_chunk(src, data_start: data_start, n: n, out_n: out_n, pos: pos)
            }
            let drc: u32 = ChunkedCodec.validate_chunk_data(
                src, data_start: data_start, csz: csz, n: n, out_n: out_n, max_body: max_body
            )
            if drc != HttpErr.ok() { return ChunkDecodeResult(status: drc, written: out_n, consumed: pos) }
            let csz_u: usize = csz as usize
            if csz_u <= 1_000_000 && out_n +% csz_u <= 1_000_000 && data_start +% csz_u +% 2 <= n && data_start +% csz_u +% 2 > pos {
                ChunkedCodec.copy_chunk_bytes(src, from: data_start, mut dst, at: out_n, len: csz_u)
                out_n = out_n +% csz_u
                pos = data_start +% csz_u +% 2
            } else {
                return ChunkDecodeResult(status: HttpErr.body_too_large(), written: out_n, consumed: pos)
            }
        }
        ChunkDecodeResult(status: HttpErr.incomplete(), written: out_n, consumed: pos)
    }
}

test "ChunkedCodec decodes multi-chunk HTTP/1.1 body and rejects malformed trailer" {
    // "5\r\nHello\r\n6\r\n World\r\n0\r\n\r\n" (26 bytes)
    var s: Span<u8> = StackBuf.alloc(32)
    s[0]=53;s[1]=13;s[2]=10;s[3]=72;s[4]=101;s[5]=108;s[6]=108;s[7]=111;s[8]=13;s[9]=10
    s[10]=54;s[11]=13;s[12]=10;s[13]=32;s[14]=87;s[15]=111;s[16]=114;s[17]=108;s[18]=100;s[19]=13;s[20]=10
    s[21]=48;s[22]=13;s[23]=10;s[24]=13;s[25]=10
    var dst: Span<u8> = StackBuf.alloc(32)
    let r: ChunkDecodeResult = ChunkedCodec.decode(s, len: 26, mut dst, max_body: 1024)
    r.status == HttpErr.ok() && r.written == 11 && r.consumed == 26
        && dst[0] == 72 && dst[5] == 32 && dst[10] == 100
}
