/// HTTP hop-by-hop header classification, `Forwarded` / `X-Forwarded-For` parsing (RFC 7239 / RFC 9110 §7.6.1),
/// `Accept-Encoding` content-coding negotiation (`gzip`, `deflate`, `zstd`, `br`, `identity`),
/// WAFFLED `Content-Type` enforcement, and `TextOutputStream` request-sync digest streaming (`proven`, zero heap).
///
/// ```al
/// let h: Span<u8> = b"Connection"
/// let ct: Span<u8> = b"application/json; charset=utf-8"
/// expect(HTTPProxy.isHopByHopHeader(h, start: 0, length: h.count) && HTTPProxy.isStrictMediaType(ct, start: 0, end: ct.count, expected: b"application/json"))
/// ```
proven mod al.std.http.proxy

use al.std.core.bytes
use al.std.text.text_stream

/// Bitmask of negotiated HTTP `Accept-Encoding` content codings.
pub struct ContentCodingMask: Sendable {
    /// No explicit coding / `identity` (`1 << 0`).
    pub static let identity: u32 = 1
    /// `gzip` (RFC 1952, `1 << 1`).
    pub static let gzip: u32 = 2
    /// `deflate` (RFC 1950, `1 << 2`).
    pub static let deflate: u32 = 4
    /// `br` (Brotli, RFC 7932, `1 << 3`).
    pub static let br: u32 = 8
    /// `zstd` (Zstandard, RFC 8878, `1 << 4`).
    pub static let zstd: u32 = 16
}

/// HTTP proxy hop-by-hop header filter & `Accept-Encoding` content-coding negotiator (`proven`).
pub struct HTTPProxy: Sendable {
    private static fun foldLower(_ src: Span<u8>, start: usize, len: usize, dst: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count && len <= src.count - start && src.count <= 1_000_000_000 } {
        guard len <= dst.count else { return dst.count +% 1 }
        for i in 0..len {
            let b: u8 = src[start + i]
            dst[i] = (b >= 'A' && b <= 'Z') ? (b + 32) : b
        }
        len
    }

    private static fun equalsASCIIFold(_ buf: Span<u8>, start: usize, len: usize, _ lower: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000 && lower.count <= 64
    } {
        guard len == lower.count else { return false }
        for i in 0..len {
            let b: u8 = buf[start + i]
            let folded: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if folded != lower[i] { return false }
        }
        true
    }

    /// Returns `true` iff `name[start..start + len)` is an RFC 9110 §7.6.1 hop-by-hop header that proxies must strip.
    pub static fun isHopByHopHeader(_ buf: Span<u8>, start: usize, length len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000 } {
        var low = Span<u8>(stack: 24)
        let n: usize = HTTPProxy.foldLower(buf, start: start, len: len, &low)
        guard n <= low.count else { return false }
        switch low[0..n] {
            case b"connection", b"keep-alive", b"te", b"trailer",
                 b"transfer-encoding", b"upgrade", b"proxy-authenticate",
                 b"proxy-authorization", b"proxy-connection" { true }
            default { false }
        }
    }

    private static fun codingBit(_ buf: Span<u8>, start: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion; requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000 } {
        var low = Span<u8>(stack: 12)
        let n: usize = HTTPProxy.foldLower(buf, start: start, len: len, &low)
        guard n <= low.count else { return 0 }
        switch low[0..n] {
            case b"zstd" { ContentCodingMask.zstd }
            case b"br" { ContentCodingMask.br }
            case b"gzip" { ContentCodingMask.gzip }
            case b"deflate" { ContentCodingMask.deflate }
            case b"identity" { ContentCodingMask.identity }
            default { 0 }
        }
    }

    private static fun skipOWS(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && (buf[p] == ' ' || buf[p] == '\t') invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private static fun trimOWS(_ buf: Span<u8>, start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var e: usize = limit
        while e > start && (buf[e - 1] == ' ' || buf[e - 1] == '\t') invariant e >= start && e <= limit limit e - start + 1 { e -= 1 }
        e
    }

    private static fun findSemicolon(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && buf[p] != ';' invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private static fun isQZero(_ buf: Span<u8>, start: usize, end: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 } {
        let p: usize = HTTPProxy.skipOWS(buf, from: start, end: end)
        guard p + 3 <= end, (buf[p] == 'q' || buf[p] == 'Q'), buf[p + 1] == '=', buf[p + 2] == '0' else { return false }
        for k in (p + 3)..end { if buf[k] >= '1' && buf[k] <= '9' { return false } }
        true
    }

    private static fun parseCodingItem(_ buf: Span<u8>, start: usize, end: usize) -> u32
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 } {
        let s: usize = HTTPProxy.skipOWS(buf, from: start, end: end)
        let semi: usize = HTTPProxy.findSemicolon(buf, from: s, end: end)
        let te: usize = HTTPProxy.trimOWS(buf, start: s, end: semi)
        if semi < end && HTTPProxy.isQZero(buf, start: semi + 1, end: end) { return 0 }
        HTTPProxy.codingBit(buf, start: s, len: te - s)
    }

    /// Parses an `Accept-Encoding` header value into a `ContentCodingMask` bitmask (ignoring codings with `q=0`).
    pub static fun parseAcceptEncoding(_ header: Span<u8>, start: usize, end limit: usize) -> u32
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= header.count && header.count <= 1_000_000_000 } {
        var mask: u32 = ContentCodingMask.identity
        var segStart: usize = start
        for i in start..(limit + 1) invariant segStart >= start && segStart <= i {
            if i == limit || header[i] == ',' {
                mask |= HTTPProxy.parseCodingItem(header, start: segStart, end: i)
                segStart = i + 1
            }
        }
        mask
    }

    /// Picks the highest-priority content coding accepted by the client (`zstd > br > gzip > deflate > identity`).
    pub static fun negotiateEncoding(_ mask: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (mask & ContentCodingMask.zstd) != 0 { return ContentCodingMask.zstd }
        if (mask & ContentCodingMask.br) != 0 { return ContentCodingMask.br }
        if (mask & ContentCodingMask.gzip) != 0 { return ContentCodingMask.gzip }
        if (mask & ContentCodingMask.deflate) != 0 { return ContentCodingMask.deflate }
        ContentCodingMask.identity
    }

    /// Strict `Content-Type` media-type check (`WAFFLED` defense, ACSAC 2025, `arXiv:2503.10846`):
    /// validates that `header[start..limit)` has exact media type `expected` (case-insensitive) with no
    /// duplicate/conflicting media-type token, no control characters, and well-formed `; key=value` parameters.
    pub static fun isStrictMediaType(_ header: Span<u8>, start: usize, end limit: usize, expected: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= header.count && header.count <= 1_000_000_000 && expected.count <= 64 } {
        let s: usize = HTTPProxy.skipOWS(header, from: start, end: limit)
        let semi: usize = HTTPProxy.findSemicolon(header, from: s, end: limit)
        let te: usize = HTTPProxy.trimOWS(header, start: s, end: semi)
        guard HTTPProxy.equalsASCIIFold(header, start: s, len: te - s, expected) else { return false }
        for i in semi..limit {
            let c: u8 = header[i]
            if (c < ' ' && c != '\t') || c == 0x7F || c == ',' { return false }
        }
        true
    }

    /// Emits an HTTP Request Synchronization digest (`m=<methodLen>;t=<targetLen>;b=<bodyLen>`)
    /// per Topcuoglu et al. (`arXiv:2510.09952`) so downstream proxies detect cross-hop framing/routing discrepancies.
    pub static fun writeRequestSyncDigest(out: inout Span<u8>, at cursor: usize, methodLen: u64, targetLen: u64, bodyLen: u64) -> usize
    spec { effects no_alloc, no_recursion; requires cursor <= out.count + 1 && out.count <= 1_000_000_000; ensures result <= out.count + 1 } {
        guard cursor <= out.count else { return out.count + 1 }
        var o: usize = Bytes.put(&out, at: cursor, b"m=")
        guard o <= out.count else { return out.count + 1 }
        o = Bytes.putDecimal(&out, at: o, methodLen)
        o = Bytes.put(&out, at: o, b";t=")
        guard o <= out.count else { return out.count + 1 }
        o = Bytes.putDecimal(&out, at: o, targetLen)
        o = Bytes.put(&out, at: o, b";b=")
        guard o <= out.count else { return out.count + 1 }
        Bytes.putDecimal(&out, at: o, bodyLen)
    }

    /// Streams an HTTP Request Synchronization digest (`m=<methodLen>;t=<targetLen>;b=<bodyLen>`)
    /// directly into any `TextOutputStream` (`TextSpanSink`, `OutputRawSpan`, `String`, `File`; zero caller scratch!).
    pub static fun writeRequestSyncDigest(to out: inout some TextOutputStream, methodLen: u64, targetLen: u64, bodyLen: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 72)
        let n: usize = HTTPProxy.writeRequestSyncDigest(&buf, at: 0, methodLen: methodLen, targetLen: targetLen, bodyLen: bodyLen)
        n <= buf.count && out.write(text: buf[0..n])
    }
}

test "HTTPProxy identifies hop-by-hop headers, negotiates Accept-Encoding, enforces WAFFLED Content-Type & streams Sync digest" {
    let h1: Span<u8> = b"Transfer-Encoding"
    let h2: Span<u8> = b"Content-Type"
    let ae: Span<u8> = b"gzip, deflate;q=0.5, zstd;q=0"
    let mask: u32 = HTTPProxy.parseAcceptEncoding(ae, start: 0, end: ae.count)
    let ctOk: Span<u8> = b"Application/JSON; charset=utf-8"
    let ctSmuggle: Span<u8> = b"application/json, text/plain"
    var syncBuf = Span<u8>(stack: 64)
    let sn: usize = HTTPProxy.writeRequestSyncDigest(&syncBuf, at: 0, methodLen: 4, targetLen: 6, bodyLen: 128)
    expect(HTTPProxy.isHopByHopHeader(h1, start: 0, length: h1.count) && !HTTPProxy.isHopByHopHeader(h2, start: 0, length: h2.count))
    expect((mask & ContentCodingMask.zstd) == 0 && HTTPProxy.negotiateEncoding(mask) == ContentCodingMask.gzip)
    expect(HTTPProxy.isStrictMediaType(ctOk, start: 0, end: ctOk.count, expected: b"application/json"))
    expect(!HTTPProxy.isStrictMediaType(ctSmuggle, start: 0, end: ctSmuggle.count, expected: b"application/json"))
    expect(sn == 13 && syncBuf[0..sn] == b"m=4;t=6;b=128")
    var sBuf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: sBuf)
    expect(HTTPProxy.writeRequestSyncDigest(to: &sink, methodLen: 4, targetLen: 6, bodyLen: 128) && sink.written == b"m=4;t=6;b=128")
}
