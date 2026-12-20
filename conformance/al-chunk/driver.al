draft mod conf.chunkdriver
use al.std.core.bytes
use al.std.http.types
use al.std.http.h1.chunked

private fun putHex(out: inout Span<u8>, at pos: usize, _ src: Span<u8>, length: usize) -> usize {
    let digits: Span<u8> = "0123456789abcdef"
    var o: usize = pos
    for i in 0..length {
        out[o] = digits[(src[i] >> 4) as usize]
        out[o + 1] = digits[(src[i] & 15) as usize]
        o = o + 2
    }
    o
}

/// `ok <consumed> <body hex>` | `inc` | `err`.
pub fun al_chunk_decode(_ src: Span<u8>, length n: usize, dst: inout Span<u8>, out: inout Span<u8>) -> usize {
    let r: ChunkDecodeResult = ChunkedCodec.decode(src, length: n, inout dst, maximumBody: 8_000_000)
    if r.status == HTTPError.incomplete { return Bytes.put(inout out, at: 0, "inc\n") }
    if r.status != HTTPError.ok { return Bytes.put(inout out, at: 0, "err\n") }
    var o: usize = Bytes.put(inout out, at: 0, "ok ")
    o = Bytes.putDecimal(inout out, at: o, r.consumed as u64)
    o = Bytes.put(inout out, at: o, " ")
    o = putHex(inout out, at: o, dst, length: r.written)
    Bytes.put(inout out, at: o, "\n")
}

/// Decodes the same chunked body `iters` times; returns a checksum.
pub fun al_chunk_bench(_ src: Span<u8>, length n: usize, iters: usize, dst: inout Span<u8>) -> u64 {
    var sum: u64 = 0
    for _ in 0..iters {
        let r: ChunkDecodeResult = ChunkedCodec.decode(src, length: n, inout dst, maximumBody: 8_000_000)
        sum = sum +% (r.written as u64) +% (r.consumed as u64)
    }
    sum
}
