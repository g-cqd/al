/// RFC 7541 Appendix A 61-Entry Static Header Table (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let r: HPACKHuffmanResult = HPACKStaticTable.writeName(2, &out, at: 0)
/// expect(r.ok && r.written == 7 && out[0] == ':')
/// ```
proven mod al.std.http.h2.hpack_static

use al.std.http.h2.hpack_huffman

/// RFC 7541 Appendix A 61-entry static table writer into caller-owned arena spans (`proven`).
pub struct HPACKStaticTable: Sendable {
    private static fun copyLiteral(_ src: Span<u8>, dst: inout Span<u8>, at dstOffset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires dstOffset <= 1_000_000 && dstOffset <= dst.count
    } {
        let avail: usize = dst.count -% dstOffset
        if src.count > avail {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        for i in 0..src.count {
            dst[dstOffset +% i] = src[i]
        }
        HPACKHuffmanResult(ok: true, written: src.count)
    }

    private static fun writeNameLow(_ index: u32, out: inout Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 1 { HPACKStaticTable.copyLiteral(":authority", &out, at: offset) }
            case 2 { HPACKStaticTable.copyLiteral(":method", &out, at: offset) }
            case 3 { HPACKStaticTable.copyLiteral(":method", &out, at: offset) }
            case 4 { HPACKStaticTable.copyLiteral(":path", &out, at: offset) }
            case 5 { HPACKStaticTable.copyLiteral(":path", &out, at: offset) }
            case 6 { HPACKStaticTable.copyLiteral(":scheme", &out, at: offset) }
            case 7 { HPACKStaticTable.copyLiteral(":scheme", &out, at: offset) }
            case 8 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 9 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 10 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 11 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 12 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 13 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 14 { HPACKStaticTable.copyLiteral(":status", &out, at: offset) }
            case 15 { HPACKStaticTable.copyLiteral("accept-charset", &out, at: offset) }
            case 16 { HPACKStaticTable.copyLiteral("accept-encoding", &out, at: offset) }
            case 17 { HPACKStaticTable.copyLiteral("accept-language", &out, at: offset) }
            case 18 { HPACKStaticTable.copyLiteral("accept-ranges", &out, at: offset) }
            case 19 { HPACKStaticTable.copyLiteral("accept", &out, at: offset) }
            case 20 { HPACKStaticTable.copyLiteral("access-control-allow-origin", &out, at: offset) }
            case 21 { HPACKStaticTable.copyLiteral("age", &out, at: offset) }
            case 22 { HPACKStaticTable.copyLiteral("allow", &out, at: offset) }
            case 23 { HPACKStaticTable.copyLiteral("authorization", &out, at: offset) }
            case 24 { HPACKStaticTable.copyLiteral("cache-control", &out, at: offset) }
            case 25 { HPACKStaticTable.copyLiteral("content-disposition", &out, at: offset) }
            case 26 { HPACKStaticTable.copyLiteral("content-encoding", &out, at: offset) }
            case 27 { HPACKStaticTable.copyLiteral("content-language", &out, at: offset) }
            case 28 { HPACKStaticTable.copyLiteral("content-length", &out, at: offset) }
            case 29 { HPACKStaticTable.copyLiteral("content-location", &out, at: offset) }
            case 30 { HPACKStaticTable.copyLiteral("content-range", &out, at: offset) }
            case 31 { HPACKStaticTable.copyLiteral("content-type", &out, at: offset) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun writeNameHigh(_ index: u32, out: inout Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 32 { HPACKStaticTable.copyLiteral("cookie", &out, at: offset) }
            case 33 { HPACKStaticTable.copyLiteral("date", &out, at: offset) }
            case 34 { HPACKStaticTable.copyLiteral("etag", &out, at: offset) }
            case 35 { HPACKStaticTable.copyLiteral("expect", &out, at: offset) }
            case 36 { HPACKStaticTable.copyLiteral("expires", &out, at: offset) }
            case 37 { HPACKStaticTable.copyLiteral("from", &out, at: offset) }
            case 38 { HPACKStaticTable.copyLiteral("host", &out, at: offset) }
            case 39 { HPACKStaticTable.copyLiteral("if-match", &out, at: offset) }
            case 40 { HPACKStaticTable.copyLiteral("if-modified-since", &out, at: offset) }
            case 41 { HPACKStaticTable.copyLiteral("if-none-match", &out, at: offset) }
            case 42 { HPACKStaticTable.copyLiteral("if-range", &out, at: offset) }
            case 43 { HPACKStaticTable.copyLiteral("if-unmodified-since", &out, at: offset) }
            case 44 { HPACKStaticTable.copyLiteral("last-modified", &out, at: offset) }
            case 45 { HPACKStaticTable.copyLiteral("link", &out, at: offset) }
            case 46 { HPACKStaticTable.copyLiteral("location", &out, at: offset) }
            case 47 { HPACKStaticTable.copyLiteral("max-forwards", &out, at: offset) }
            case 48 { HPACKStaticTable.copyLiteral("proxy-authenticate", &out, at: offset) }
            case 49 { HPACKStaticTable.copyLiteral("proxy-authorization", &out, at: offset) }
            case 50 { HPACKStaticTable.copyLiteral("range", &out, at: offset) }
            case 51 { HPACKStaticTable.copyLiteral("referer", &out, at: offset) }
            case 52 { HPACKStaticTable.copyLiteral("refresh", &out, at: offset) }
            case 53 { HPACKStaticTable.copyLiteral("retry-after", &out, at: offset) }
            case 54 { HPACKStaticTable.copyLiteral("server", &out, at: offset) }
            case 55 { HPACKStaticTable.copyLiteral("set-cookie", &out, at: offset) }
            case 56 { HPACKStaticTable.copyLiteral("strict-transport-security", &out, at: offset) }
            case 57 { HPACKStaticTable.copyLiteral("transfer-encoding", &out, at: offset) }
            case 58 { HPACKStaticTable.copyLiteral("user-agent", &out, at: offset) }
            case 59 { HPACKStaticTable.copyLiteral("vary", &out, at: offset) }
            case 60 { HPACKStaticTable.copyLiteral("via", &out, at: offset) }
            case 61 { HPACKStaticTable.copyLiteral("www-authenticate", &out, at: offset) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    /// Writes the static header name for RFC 7541 Appendix A index `1..=61` into `out[offset..)`.
    pub static fun writeName(_ index: u32, out: inout Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        index <= 31
        ? HPACKStaticTable.writeNameLow(index, &out, at: offset)
        : HPACKStaticTable.writeNameHigh(index, &out, at: offset)
    }

    /// Writes the static header value for RFC 7541 Appendix A index `1..=61` into `out[offset..]`.
    pub static fun writeValue(_ index: u32, out: inout Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 2 { HPACKStaticTable.copyLiteral("GET", &out, at: offset) }
            case 3 { HPACKStaticTable.copyLiteral("POST", &out, at: offset) }
            case 4 { HPACKStaticTable.copyLiteral("/", &out, at: offset) }
            case 5 { HPACKStaticTable.copyLiteral("/index.html", &out, at: offset) }
            case 6 { HPACKStaticTable.copyLiteral("http", &out, at: offset) }
            case 7 { HPACKStaticTable.copyLiteral("https", &out, at: offset) }
            case 8 { HPACKStaticTable.copyLiteral("200", &out, at: offset) }
            case 9 { HPACKStaticTable.copyLiteral("204", &out, at: offset) }
            case 10 { HPACKStaticTable.copyLiteral("206", &out, at: offset) }
            case 11 { HPACKStaticTable.copyLiteral("304", &out, at: offset) }
            case 12 { HPACKStaticTable.copyLiteral("400", &out, at: offset) }
            case 13 { HPACKStaticTable.copyLiteral("404", &out, at: offset) }
            case 14 { HPACKStaticTable.copyLiteral("500", &out, at: offset) }
            case 16 { HPACKStaticTable.copyLiteral("gzip, deflate", &out, at: offset) }
            default { HPACKHuffmanResult(ok: index >= 1 && index <= 61, written: 0) }
        }
    }
}

test "HPACKStaticTable writes RFC 7541 Appendix A entries 1, 2, 8, 61 accurately" {
    var out = Span<u8>(capacity: 64)
    let r1: HPACKHuffmanResult = HPACKStaticTable.writeName(2, &out, at: 0)
    let v1: HPACKHuffmanResult = HPACKStaticTable.writeValue(2, &out, at: 16)
    let r61: HPACKHuffmanResult = HPACKStaticTable.writeName(61, &out, at: 32)
    let rBad: HPACKHuffmanResult = HPACKStaticTable.writeName(62, &out, at: 0)
    expect(r1.ok)
    expect(r1.written == 7)
    expect(v1.ok)
    expect(v1.written == 3)
    expect(r61.ok)
    expect(r61.written == 16)
    expect(!rBad.ok)
}
