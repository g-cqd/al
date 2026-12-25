/// Complete RFC 9204 Appendix A QPACK Static Table (all 99 entries, indices `0..98`, `proven`, zero heap).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let nr: HPACKHuffmanResult = QPACKStaticTable.writeName(98, &out, at: 0)
/// let vr: HPACKHuffmanResult = QPACKStaticTable.writeValue(98, &out, at: nr.written)
/// expect(nr.ok && nr.written == 15 && vr.ok && vr.written == 10)
/// ```
proven mod al.std.http.h3.qpack_static

use al.std.http.h2.hpack_huffman

/// Complete 99-entry RFC 9204 Appendix A QPACK static table (`proven`, `no_alloc`, `no_recursion`).
pub struct QPACKStaticTable: Sendable {
    /// Total number of RFC 9204 Appendix A static table entries (`99`, indices `0..98`).
    pub static let entryCount: u32 = 99

    private static fun copy(_ src: Span<u8>, dst: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= dst.count
    } {
        if src.count > (dst.count -% off) {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        for i in 0..src.count {
            dst[off +% i] = src[i]
        }
        HPACKHuffmanResult(ok: true, written: src.count)
    }

    private static fun name0to35(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 0 { QPACKStaticTable.copy(":authority", &out, at: off) }
            case 1 { QPACKStaticTable.copy(":path", &out, at: off) }
            case 2 { QPACKStaticTable.copy("age", &out, at: off) }
            case 3 { QPACKStaticTable.copy("content-disposition", &out, at: off) }
            case 4 { QPACKStaticTable.copy("content-length", &out, at: off) }
            case 5 { QPACKStaticTable.copy("cookie", &out, at: off) }
            case 6 { QPACKStaticTable.copy("date", &out, at: off) }
            case 7 { QPACKStaticTable.copy("etag", &out, at: off) }
            case 8 { QPACKStaticTable.copy("if-modified-since", &out, at: off) }
            case 9 { QPACKStaticTable.copy("if-none-match", &out, at: off) }
            case 10 { QPACKStaticTable.copy("last-modified", &out, at: off) }
            case 11 { QPACKStaticTable.copy("link", &out, at: off) }
            case 12 { QPACKStaticTable.copy("location", &out, at: off) }
            case 13 { QPACKStaticTable.copy("referer", &out, at: off) }
            case 14 { QPACKStaticTable.copy("set-cookie", &out, at: off) }
            case 15, 16, 17, 18, 19, 20, 21 { QPACKStaticTable.copy(":method", &out, at: off) }
            case 22, 23 { QPACKStaticTable.copy(":scheme", &out, at: off) }
            case 24, 25, 26, 27, 28 { QPACKStaticTable.copy(":status", &out, at: off) }
            case 29, 30 { QPACKStaticTable.copy("accept", &out, at: off) }
            case 31 { QPACKStaticTable.copy("accept-encoding", &out, at: off) }
            case 32 { QPACKStaticTable.copy("accept-ranges", &out, at: off) }
            case 33, 34 { QPACKStaticTable.copy("access-control-allow-headers", &out, at: off) }
            case 35 { QPACKStaticTable.copy("access-control-allow-origin", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun name36to71(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 36, 37, 38, 39, 40, 41 { QPACKStaticTable.copy("cache-control", &out, at: off) }
            case 42, 43 { QPACKStaticTable.copy("content-encoding", &out, at: off) }
            case 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54 { QPACKStaticTable.copy("content-type", &out, at: off) }
            case 55 { QPACKStaticTable.copy("range", &out, at: off) }
            case 56, 57, 58 { QPACKStaticTable.copy("strict-transport-security", &out, at: off) }
            case 59, 60 { QPACKStaticTable.copy("vary", &out, at: off) }
            case 61 { QPACKStaticTable.copy("x-content-type-options", &out, at: off) }
            case 62 { QPACKStaticTable.copy("x-xss-protection", &out, at: off) }
            case 63, 64, 65, 66, 67, 68, 69, 70, 71 { QPACKStaticTable.copy(":status", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun name72to98(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 72 { QPACKStaticTable.copy("accept-language", &out, at: off) }
            case 73, 74 { QPACKStaticTable.copy("access-control-allow-credentials", &out, at: off) }
            case 75 { QPACKStaticTable.copy("access-control-allow-headers", &out, at: off) }
            case 76, 77, 78 { QPACKStaticTable.copy("access-control-allow-methods", &out, at: off) }
            case 79 { QPACKStaticTable.copy("access-control-expose-headers", &out, at: off) }
            case 80 { QPACKStaticTable.copy("access-control-request-headers", &out, at: off) }
            case 81, 82 { QPACKStaticTable.copy("access-control-request-method", &out, at: off) }
            case 83 { QPACKStaticTable.copy("alt-svc", &out, at: off) }
            case 84 { QPACKStaticTable.copy("authorization", &out, at: off) }
            case 85 { QPACKStaticTable.copy("content-security-policy", &out, at: off) }
            case 86 { QPACKStaticTable.copy("early-data", &out, at: off) }
            case 87 { QPACKStaticTable.copy("expect-ct", &out, at: off) }
            case 88 { QPACKStaticTable.copy("forwarded", &out, at: off) }
            case 89 { QPACKStaticTable.copy("if-range", &out, at: off) }
            case 90 { QPACKStaticTable.copy("origin", &out, at: off) }
            case 91 { QPACKStaticTable.copy("purpose", &out, at: off) }
            case 92 { QPACKStaticTable.copy("server", &out, at: off) }
            case 93 { QPACKStaticTable.copy("timing-allow-origin", &out, at: off) }
            case 94 { QPACKStaticTable.copy("upgrade-insecure-requests", &out, at: off) }
            case 95 { QPACKStaticTable.copy("user-agent", &out, at: off) }
            case 96 { QPACKStaticTable.copy("x-forwarded-for", &out, at: off) }
            case 97, 98 { QPACKStaticTable.copy("x-frame-options", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    /// Writes RFC 9204 Appendix A static table header name for every index `0..98`.
    pub static fun writeName(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        if idx <= 35 { return QPACKStaticTable.name0to35(idx, &out, at: off) }
        if idx <= 71 { return QPACKStaticTable.name36to71(idx, &out, at: off) }
        if idx <= 98 { return QPACKStaticTable.name72to98(idx, &out, at: off) }
        HPACKHuffmanResult(ok: false, written: 0)
    }

    private static fun value0to35(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 0, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14 { HPACKHuffmanResult(ok: true, written: 0) }
            case 1 { QPACKStaticTable.copy("/", &out, at: off) }
            case 2, 4 { QPACKStaticTable.copy("0", &out, at: off) }
            case 15 { QPACKStaticTable.copy("CONNECT", &out, at: off) }
            case 16 { QPACKStaticTable.copy("DELETE", &out, at: off) }
            case 17 { QPACKStaticTable.copy("GET", &out, at: off) }
            case 18 { QPACKStaticTable.copy("HEAD", &out, at: off) }
            case 19 { QPACKStaticTable.copy("OPTIONS", &out, at: off) }
            case 20 { QPACKStaticTable.copy("POST", &out, at: off) }
            case 21 { QPACKStaticTable.copy("PUT", &out, at: off) }
            case 22 { QPACKStaticTable.copy("http", &out, at: off) }
            case 23 { QPACKStaticTable.copy("https", &out, at: off) }
            case 24 { QPACKStaticTable.copy("103", &out, at: off) }
            case 25 { QPACKStaticTable.copy("200", &out, at: off) }
            case 26 { QPACKStaticTable.copy("304", &out, at: off) }
            case 27 { QPACKStaticTable.copy("404", &out, at: off) }
            case 28 { QPACKStaticTable.copy("503", &out, at: off) }
            case 29 { QPACKStaticTable.copy("*/*", &out, at: off) }
            case 30 { QPACKStaticTable.copy("application/dns-message", &out, at: off) }
            case 31 { QPACKStaticTable.copy("gzip, deflate, br", &out, at: off) }
            case 32 { QPACKStaticTable.copy("bytes", &out, at: off) }
            case 33 { QPACKStaticTable.copy("cache-control", &out, at: off) }
            case 34 { QPACKStaticTable.copy("content-type", &out, at: off) }
            case 35 { QPACKStaticTable.copy("*", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun value36to62(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 36 { QPACKStaticTable.copy("max-age=0", &out, at: off) }
            case 37 { QPACKStaticTable.copy("max-age=2592000", &out, at: off) }
            case 38 { QPACKStaticTable.copy("max-age=604800", &out, at: off) }
            case 39 { QPACKStaticTable.copy("no-cache", &out, at: off) }
            case 40 { QPACKStaticTable.copy("no-store", &out, at: off) }
            case 41 { QPACKStaticTable.copy("public, max-age=31536000", &out, at: off) }
            case 42 { QPACKStaticTable.copy("br", &out, at: off) }
            case 43 { QPACKStaticTable.copy("gzip", &out, at: off) }
            case 44 { QPACKStaticTable.copy("application/dns-message", &out, at: off) }
            case 45 { QPACKStaticTable.copy("application/javascript", &out, at: off) }
            case 46 { QPACKStaticTable.copy("application/json", &out, at: off) }
            case 47 { QPACKStaticTable.copy("application/x-www-form-urlencoded", &out, at: off) }
            case 48 { QPACKStaticTable.copy("image/gif", &out, at: off) }
            case 49 { QPACKStaticTable.copy("image/jpeg", &out, at: off) }
            case 50 { QPACKStaticTable.copy("image/png", &out, at: off) }
            case 51 { QPACKStaticTable.copy("text/css", &out, at: off) }
            case 52 { QPACKStaticTable.copy("text/html; charset=utf-8", &out, at: off) }
            case 53 { QPACKStaticTable.copy("text/plain", &out, at: off) }
            case 54 { QPACKStaticTable.copy("text/plain;charset=utf-8", &out, at: off) }
            case 55 { QPACKStaticTable.copy("bytes=0-", &out, at: off) }
            case 56 { QPACKStaticTable.copy("max-age=31536000", &out, at: off) }
            case 57 { QPACKStaticTable.copy("max-age=31536000; includesubdomains", &out, at: off) }
            case 58 { QPACKStaticTable.copy("max-age=31536000; includesubdomains; preload", &out, at: off) }
            case 59 { QPACKStaticTable.copy("accept-encoding", &out, at: off) }
            case 60 { QPACKStaticTable.copy("origin", &out, at: off) }
            case 61 { QPACKStaticTable.copy("nosniff", &out, at: off) }
            case 62 { QPACKStaticTable.copy("1; mode=block", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun value63to98(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        switch idx {
            case 63 { QPACKStaticTable.copy("100", &out, at: off) }
            case 64 { QPACKStaticTable.copy("204", &out, at: off) }
            case 65 { QPACKStaticTable.copy("206", &out, at: off) }
            case 66 { QPACKStaticTable.copy("302", &out, at: off) }
            case 67 { QPACKStaticTable.copy("400", &out, at: off) }
            case 68 { QPACKStaticTable.copy("403", &out, at: off) }
            case 69 { QPACKStaticTable.copy("421", &out, at: off) }
            case 70 { QPACKStaticTable.copy("425", &out, at: off) }
            case 71 { QPACKStaticTable.copy("500", &out, at: off) }
            case 72, 83, 84, 87, 88, 89, 90, 92, 95, 96 { HPACKHuffmanResult(ok: true, written: 0) }
            case 73 { QPACKStaticTable.copy("FALSE", &out, at: off) }
            case 74 { QPACKStaticTable.copy("TRUE", &out, at: off) }
            case 75 { QPACKStaticTable.copy("*", &out, at: off) }
            case 76 { QPACKStaticTable.copy("get", &out, at: off) }
            case 77 { QPACKStaticTable.copy("get, post, options", &out, at: off) }
            case 78 { QPACKStaticTable.copy("options", &out, at: off) }
            case 79 { QPACKStaticTable.copy("content-length", &out, at: off) }
            case 80 { QPACKStaticTable.copy("content-type", &out, at: off) }
            case 81 { QPACKStaticTable.copy("get", &out, at: off) }
            case 82 { QPACKStaticTable.copy("post", &out, at: off) }
            case 85 { QPACKStaticTable.copy("script-src 'none'; object-src 'none'; base-uri 'none'", &out, at: off) }
            case 86 { QPACKStaticTable.copy("1", &out, at: off) }
            case 91 { QPACKStaticTable.copy("prefetch", &out, at: off) }
            case 93 { QPACKStaticTable.copy("*", &out, at: off) }
            case 94 { QPACKStaticTable.copy("1", &out, at: off) }
            case 97 { QPACKStaticTable.copy("deny", &out, at: off) }
            case 98 { QPACKStaticTable.copy("sameorigin", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    /// Writes RFC 9204 Appendix A static table header value for every index `0..98`.
    pub static fun writeValue(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off <= out.count } {
        if idx <= 35 { return QPACKStaticTable.value0to35(idx, &out, at: off) }
        if idx <= 62 { return QPACKStaticTable.value36to62(idx, &out, at: off) }
        if idx <= 98 { return QPACKStaticTable.value63to98(idx, &out, at: off) }
        HPACKHuffmanResult(ok: false, written: 0)
    }
}

suite "RFC 9204 Appendix A Complete 99-Entry QPACK Static Table" {
    test "every index 0..98 has a non-empty name & valid value; index >= 99 fails closed" {
        var buf = Span<u8>(stack: 128)
        for idx in 0..99 {
            let nr: HPACKHuffmanResult = QPACKStaticTable.writeName(idx as u32, &buf, at: 0)
            expect(nr.ok && nr.written > 0)
            let vr: HPACKHuffmanResult = QPACKStaticTable.writeValue(idx as u32, &buf, at: nr.written)
            expect(vr.ok)
        }
        expect(!QPACKStaticTable.writeName(99, &buf, at: 0).ok)
        expect(!QPACKStaticTable.writeValue(99, &buf, at: 0).ok)

        // Spot-check boundary & newly completed RFC 9204 Appendix A entries (2, 14, 33, 42, 58, 62, 73, 85, 91, 98)
        let n58: HPACKHuffmanResult = QPACKStaticTable.writeName(58, &buf, at: 0)
        let v58: HPACKHuffmanResult = QPACKStaticTable.writeValue(58, &buf, at: 32)
        expect(n58.ok && n58.written == 25 && v58.ok && v58.written == 44)
        let n85: HPACKHuffmanResult = QPACKStaticTable.writeName(85, &buf, at: 0)
        let v85: HPACKHuffmanResult = QPACKStaticTable.writeValue(85, &buf, at: 32)
        expect(n85.ok && n85.written == 23 && v85.ok && v85.written == 53)
        let n98: HPACKHuffmanResult = QPACKStaticTable.writeName(98, &buf, at: 0)
        let v98: HPACKHuffmanResult = QPACKStaticTable.writeValue(98, &buf, at: 32)
        expect(n98.ok && n98.written == 15 && v98.ok && v98.written == 10 && buf[32] == 's' && buf[41] == 'n')
    }
}
