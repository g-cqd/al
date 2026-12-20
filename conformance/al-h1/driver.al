draft mod conf.h1driver
use al.std.core.bytes
use al.std.http.types
use al.std.http.h1.parser

private fun putHex(out: inout Span<u8>, at pos: usize, _ src: Span<u8>, start: usize, length: usize) -> usize {
    let digits: Span<u8> = "0123456789abcdef"
    var o: usize = pos
    for i in 0..length {
        out[o] = digits[(src[start + i] >> 4) as usize]
        out[o + 1] = digits[(src[start + i] & 15) as usize]
        o = o + 2
    }
    o
}

/// One request head -> `ok|inc|err <methodcode> <target hex> <version> <framing> <contentLength> <consumed> name=value,...` (hex), newline.
pub fun al_h1_parse(_ buf: Span<u8>, length n: usize, out: inout Span<u8>) -> usize {
    var headers = Span<u64>(capacity: 256)
    let h: HTTP1RequestHead = HTTP1Parser.parseRequest(buf, length: n, limits: HTTPLimits.defaults, inout headers)
    var o: usize = 0
    if h.status == HTTPError.incomplete { return Bytes.put(inout out, at: 0, "inc\n") }
    if h.status != HTTPError.ok { return Bytes.put(inout out, at: 0, "err\n") }
    o = Bytes.put(inout out, at: o, "ok ")
    o = Bytes.putDecimal(inout out, at: o, h.method as u64)
    o = Bytes.put(inout out, at: o, " ")
    o = putHex(inout out, at: o, buf, start: h.pathOffset, length: h.pathLength)
    o = Bytes.put(inout out, at: o, " ")
    o = Bytes.putDecimal(inout out, at: o, h.version as u64)
    o = Bytes.put(inout out, at: o, " ")
    o = Bytes.putDecimal(inout out, at: o, h.framing as u64)
    o = Bytes.put(inout out, at: o, " ")
    o = Bytes.putDecimal(inout out, at: o, h.contentLength)
    o = Bytes.put(inout out, at: o, " ")
    o = Bytes.putDecimal(inout out, at: o, h.consumed as u64)
    o = Bytes.put(inout out, at: o, " ")
    for i in 0..(h.headerCount as usize) {
        let e: u64 = headers[i]
        let nameOffset: usize = (e & 0xF_FFFF) as usize
        let nameLength: usize = ((e >> 20) & 0xFFF) as usize
        let valueOffset: usize = ((e >> 32) & 0xF_FFFF) as usize
        let valueLength: usize = ((e >> 52) & 0xFFF) as usize
        if i > 0 { o = Bytes.put(inout out, at: o, ",") }
        o = putHex(inout out, at: o, buf, start: nameOffset, length: nameLength)
        o = Bytes.put(inout out, at: o, "=")
        o = putHex(inout out, at: o, buf, start: valueOffset, length: valueLength)
    }
    Bytes.put(inout out, at: o, "\n")
}

/// Parses the same request head `iters` times; returns a checksum so the work cannot be elided.
pub fun al_h1_bench(_ buf: Span<u8>, length n: usize, iters: usize) -> u64 {
    var headers = Span<u64>(capacity: 256)
    var sum: u64 = 0
    for _ in 0..iters {
        let h: HTTP1RequestHead = HTTP1Parser.parseRequest(buf, length: n, limits: HTTPLimits.defaults, inout headers)
        sum = sum +% (h.consumed as u64) +% (h.headerCount as u64)
    }
    sum
}
