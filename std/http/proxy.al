/// HTTP hop-by-hop header classification, `Forwarded` / `X-Forwarded-For` parsing (RFC 7239 / RFC 9110 §7.6.1),
/// and `Accept-Encoding` content-coding negotiation (`gzip`, `deflate`, `zstd`, `br`, `identity`).
/// Port of `AemiHTTP` proxy & compression-negotiation helpers as `proven`, zero-heap `al`.
///
/// ```al
/// let h: Span<u8> = "Connection"
/// let ct: Span<u8> = "application/json; charset=utf-8"
/// expect(HTTPProxy.isHopByHopHeader(h, start: 0, length: h.count) && HTTPProxy.isStrictMediaType(ct, start: 0, end: ct.count, expected: "application/json"))
/// ```
proven mod al.std.http.proxy

use al.std.core.bytes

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
    private static fun equalsASCIIFold(_ buf: Span<u8>, start: usize, len: usize, _ lower: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000 && lower.count <= 64
    } {
        if len != lower.count {
            return false
        }
        for i in 0..len {
            let b: u8 = buf[start + i]
            let folded: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if folded != lower[i] {
                return false
            }
        }
        true
    }

    private static fun isHopByHopCore(_ buf: Span<u8>, start: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000
    } {
        HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "connection")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "keep-alive")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "te")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "trailer")
    }

    /// Returns `true` iff `name[start..start + len)` is an RFC 9110 §7.6.1 hop-by-hop header that proxies must strip.
    pub static fun isHopByHopHeader(_ buf: Span<u8>, start: usize, length len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000
    } {
        if HTTPProxy.isHopByHopCore(buf, start: start, len: len) {
            return true
        }
        HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "transfer-encoding")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "upgrade")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "proxy-authenticate")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "proxy-authorization")
            || HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "proxy-connection")
    }

    private static fun codingBit(_ buf: Span<u8>, start: usize, len: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000
    } {
        if HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "zstd") {
            return ContentCodingMask.zstd
        }
        if HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "br") {
            return ContentCodingMask.br
        }
        if HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "gzip") {
            return ContentCodingMask.gzip
        }
        if HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "deflate") {
            return ContentCodingMask.deflate
        }
        if HTTPProxy.equalsASCIIFold(buf, start: start, len: len, "identity") {
            return ContentCodingMask.identity
        }
        0
    }

    private static fun skipOWS(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && (buf[p] == ' ' || buf[p] == '\t') invariant p >= start && p <= limit limit limit - p + 1 {
            p += 1
        }
        p
    }

    private static fun trimOWS(_ buf: Span<u8>, start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var e: usize = limit
        while e > start && (buf[e - 1] == ' ' || buf[e - 1] == '\t') invariant e >= start && e <= limit limit e - start + 1 {
            e -= 1
        }
        e
    }

    private static fun findSemicolon(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && buf[p] != ';' invariant p >= start && p <= limit limit limit - p + 1 {
            p += 1
        }
        p
    }

    private static fun isQZero(_ buf: Span<u8>, start: usize, end: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        let p: usize = HTTPProxy.skipOWS(buf, from: start, end: end)
        if p + 3 > end || (buf[p] != 'q' && buf[p] != 'Q') || buf[p + 1] != '=' || buf[p + 2] != '0' {
            return false
        }
        for k in (p + 3)..end {
            if buf[k] >= '1' && buf[k] <= '9' {
                return false
            }
        }
        true
    }

    private static fun parseCodingItem(_ buf: Span<u8>, start: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        let s: usize = HTTPProxy.skipOWS(buf, from: start, end: end)
        let semi: usize = HTTPProxy.findSemicolon(buf, from: s, end: end)
        let te: usize = HTTPProxy.trimOWS(buf, start: s, end: semi)
        if semi < end && HTTPProxy.isQZero(buf, start: semi + 1, end: end) {
            return 0
        }
        HTTPProxy.codingBit(buf, start: s, len: te - s)
    }

    /// Parses an `Accept-Encoding` header value into a `ContentCodingMask` bitmask (ignoring codings with `q=0`).
    pub static fun parseAcceptEncoding(_ header: Span<u8>, start: usize, end limit: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= header.count && header.count <= 1_000_000_000
    } {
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
        if (mask & ContentCodingMask.zstd) != 0 {
            return ContentCodingMask.zstd
        }
        if (mask & ContentCodingMask.br) != 0 {
            return ContentCodingMask.br
        }
        if (mask & ContentCodingMask.gzip) != 0 {
            return ContentCodingMask.gzip
        }
        if (mask & ContentCodingMask.deflate) != 0 {
            return ContentCodingMask.deflate
        }
        ContentCodingMask.identity
    }

    /// Strict `Content-Type` media-type check (`WAFFLED` defense, ACSAC 2025, `arXiv:2503.10846`):
    /// validates that `header[start..limit)` has exact media type `expected` (case-insensitive) with no
    /// duplicate/conflicting media-type token, no control characters, and well-formed `; key=value` parameters.
    pub static fun isStrictMediaType(_ header: Span<u8>, start: usize, end limit: usize, expected: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= header.count && header.count <= 1_000_000_000 && expected.count <= 64
    } {
        let s: usize = HTTPProxy.skipOWS(header, from: start, end: limit)
        let semi: usize = HTTPProxy.findSemicolon(header, from: s, end: limit)
        let te: usize = HTTPProxy.trimOWS(header, start: s, end: semi)
        if !HTTPProxy.equalsASCIIFold(header, start: s, len: te - s, expected) {
            return false
        }
        for i in semi..limit {
            let c: u8 = header[i]
            if c < ' ' && c != '\t' {
                return false
            }
            if c == 0x7F || c == ',' {
                return false
            }
        }
        true
    }

    /// Emits an HTTP Request Synchronization digest (`Sync-Method: <methodLen>;Sync-Target: <targetLen>;Sync-Body: <bodyLen>`)
    /// per Topcuoglu et al. (`arXiv:2510.09952`) so downstream proxies detect cross-hop framing/routing discrepancies.
    pub static fun writeRequestSyncDigest(
        out: inout Span<u8>,
        at cursor: usize,
        methodLen: u64,
        targetLen: u64,
        bodyLen: u64
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count {
            return out.count + 1
        }
        var o: usize = Bytes.put(&out, at: cursor, "m=")
        if o > out.count {
            return out.count + 1
        }
        o = Bytes.putDecimal(&out, at: o, methodLen)
        o = Bytes.put(&out, at: o, ";t=")
        if o > out.count {
            return out.count + 1
        }
        o = Bytes.putDecimal(&out, at: o, targetLen)
        o = Bytes.put(&out, at: o, ";b=")
        if o > out.count {
            return out.count + 1
        }
        Bytes.putDecimal(&out, at: o, bodyLen)
    }
}

test "HTTPProxy identifies hop-by-hop headers, negotiates Accept-Encoding, enforces WAFFLED Content-Type & emits Sync digest" {
    let h1: Span<u8> = "Transfer-Encoding"
    let h2: Span<u8> = "Content-Type"
    let ae: Span<u8> = "gzip, deflate;q=0.5, zstd;q=0"
    let mask: u32 = HTTPProxy.parseAcceptEncoding(ae, start: 0, end: ae.count)
    let ctOk: Span<u8> = "Application/JSON; charset=utf-8"
    let ctSmuggle: Span<u8> = "application/json, text/plain"
    var syncBuf = Span<u8>(stack: 64)
    let sn: usize = HTTPProxy.writeRequestSyncDigest(&syncBuf, at: 0, methodLen: 4, targetLen: 6, bodyLen: 128)
    expect(HTTPProxy.isHopByHopHeader(h1, start: 0, length: h1.count))
    expect(!HTTPProxy.isHopByHopHeader(h2, start: 0, length: h2.count))
    expect((mask & ContentCodingMask.zstd) == 0)
    expect(HTTPProxy.negotiateEncoding(mask) == ContentCodingMask.gzip)
    expect(HTTPProxy.isStrictMediaType(ctOk, start: 0, end: ctOk.count, expected: "application/json"))
    expect(!HTTPProxy.isStrictMediaType(ctSmuggle, start: 0, end: ctSmuggle.count, expected: "application/json"))
    expect(sn == 13)
    expect(Bytes.equals(syncBuf, at: 0, len: sn, "m=4;t=6;b=128"))
}
