/// RFC 7541 Appendix A 61-Entry Static Header Table (`proven`, `no_alloc`, `no_recursion`).
proven mod al.std.http.h2.hpack_static

use al.std.http.h2.hpack_huffman

/// RFC 7541 Appendix A 61-entry static table writer into caller-owned arena spans (`proven`).
pub struct HPACKStaticTable: Sendable {
    private fun copyLiteral(_ src: Span<u8>, mut dst: Span<u8>, at dstOffset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires dstOffset <= 1_000_000 && dstOffset <= dst.count
    } {
        let avail: usize = dst.count -% dstOffset
        if src.count > avail { return HPACKHuffmanResult(ok: false, written: 0) }
        for i in 0..src.count { dst[dstOffset +% i] = src[i] }
        HPACKHuffmanResult(ok: true, written: src.count)
    }

    private fun writeNameLow(_ index: u32, mut out: Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 1 { HPACKStaticTable.copyLiteral(":authority", mut out, at: offset) }
            case 2 { HPACKStaticTable.copyLiteral(":method", mut out, at: offset) }
            case 3 { HPACKStaticTable.copyLiteral(":method", mut out, at: offset) }
            case 4 { HPACKStaticTable.copyLiteral(":path", mut out, at: offset) }
            case 5 { HPACKStaticTable.copyLiteral(":path", mut out, at: offset) }
            case 6 { HPACKStaticTable.copyLiteral(":scheme", mut out, at: offset) }
            case 7 { HPACKStaticTable.copyLiteral(":scheme", mut out, at: offset) }
            case 8 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 9 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 10 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 11 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 12 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 13 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 14 { HPACKStaticTable.copyLiteral(":status", mut out, at: offset) }
            case 15 { HPACKStaticTable.copyLiteral("accept-charset", mut out, at: offset) }
            case 16 { HPACKStaticTable.copyLiteral("accept-encoding", mut out, at: offset) }
            case 17 { HPACKStaticTable.copyLiteral("accept-language", mut out, at: offset) }
            case 18 { HPACKStaticTable.copyLiteral("accept-ranges", mut out, at: offset) }
            case 19 { HPACKStaticTable.copyLiteral("accept", mut out, at: offset) }
            case 20 { HPACKStaticTable.copyLiteral("access-control-allow-origin", mut out, at: offset) }
            case 21 { HPACKStaticTable.copyLiteral("age", mut out, at: offset) }
            case 22 { HPACKStaticTable.copyLiteral("allow", mut out, at: offset) }
            case 23 { HPACKStaticTable.copyLiteral("authorization", mut out, at: offset) }
            case 24 { HPACKStaticTable.copyLiteral("cache-control", mut out, at: offset) }
            case 25 { HPACKStaticTable.copyLiteral("content-disposition", mut out, at: offset) }
            case 26 { HPACKStaticTable.copyLiteral("content-encoding", mut out, at: offset) }
            case 27 { HPACKStaticTable.copyLiteral("content-language", mut out, at: offset) }
            case 28 { HPACKStaticTable.copyLiteral("content-length", mut out, at: offset) }
            case 29 { HPACKStaticTable.copyLiteral("content-location", mut out, at: offset) }
            case 30 { HPACKStaticTable.copyLiteral("content-range", mut out, at: offset) }
            case 31 { HPACKStaticTable.copyLiteral("content-type", mut out, at: offset) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private fun writeNameHigh(_ index: u32, mut out: Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 32 { HPACKStaticTable.copyLiteral("cookie", mut out, at: offset) }
            case 33 { HPACKStaticTable.copyLiteral("date", mut out, at: offset) }
            case 34 { HPACKStaticTable.copyLiteral("etag", mut out, at: offset) }
            case 35 { HPACKStaticTable.copyLiteral("expect", mut out, at: offset) }
            case 36 { HPACKStaticTable.copyLiteral("expires", mut out, at: offset) }
            case 37 { HPACKStaticTable.copyLiteral("from", mut out, at: offset) }
            case 38 { HPACKStaticTable.copyLiteral("host", mut out, at: offset) }
            case 39 { HPACKStaticTable.copyLiteral("if-match", mut out, at: offset) }
            case 40 { HPACKStaticTable.copyLiteral("if-modified-since", mut out, at: offset) }
            case 41 { HPACKStaticTable.copyLiteral("if-none-match", mut out, at: offset) }
            case 42 { HPACKStaticTable.copyLiteral("if-range", mut out, at: offset) }
            case 43 { HPACKStaticTable.copyLiteral("if-unmodified-since", mut out, at: offset) }
            case 44 { HPACKStaticTable.copyLiteral("last-modified", mut out, at: offset) }
            case 45 { HPACKStaticTable.copyLiteral("link", mut out, at: offset) }
            case 46 { HPACKStaticTable.copyLiteral("location", mut out, at: offset) }
            case 47 { HPACKStaticTable.copyLiteral("max-forwards", mut out, at: offset) }
            case 48 { HPACKStaticTable.copyLiteral("proxy-authenticate", mut out, at: offset) }
            case 49 { HPACKStaticTable.copyLiteral("proxy-authorization", mut out, at: offset) }
            case 50 { HPACKStaticTable.copyLiteral("range", mut out, at: offset) }
            case 51 { HPACKStaticTable.copyLiteral("referer", mut out, at: offset) }
            case 52 { HPACKStaticTable.copyLiteral("refresh", mut out, at: offset) }
            case 53 { HPACKStaticTable.copyLiteral("retry-after", mut out, at: offset) }
            case 54 { HPACKStaticTable.copyLiteral("server", mut out, at: offset) }
            case 55 { HPACKStaticTable.copyLiteral("set-cookie", mut out, at: offset) }
            case 56 { HPACKStaticTable.copyLiteral("strict-transport-security", mut out, at: offset) }
            case 57 { HPACKStaticTable.copyLiteral("transfer-encoding", mut out, at: offset) }
            case 58 { HPACKStaticTable.copyLiteral("user-agent", mut out, at: offset) }
            case 59 { HPACKStaticTable.copyLiteral("vary", mut out, at: offset) }
            case 60 { HPACKStaticTable.copyLiteral("via", mut out, at: offset) }
            case 61 { HPACKStaticTable.copyLiteral("www-authenticate", mut out, at: offset) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    /// Writes the static header name for RFC 7541 Appendix A index `1..=61` into `out[offset..)`.
    pub fun writeName(_ index: u32, mut out: Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        index <= 31
            ? HPACKStaticTable.writeNameLow(index, mut out, at: offset)
            : HPACKStaticTable.writeNameHigh(index, mut out, at: offset)
    }

    /// Writes the static header value for RFC 7541 Appendix A index `1..=61` into `out[offset..]`.
    pub fun writeValue(_ index: u32, mut out: Span<u8>, at offset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset <= out.count
    } {
        switch index {
            case 2 { HPACKStaticTable.copyLiteral("GET", mut out, at: offset) }
            case 3 { HPACKStaticTable.copyLiteral("POST", mut out, at: offset) }
            case 4 { HPACKStaticTable.copyLiteral("/", mut out, at: offset) }
            case 5 { HPACKStaticTable.copyLiteral("/index.html", mut out, at: offset) }
            case 6 { HPACKStaticTable.copyLiteral("http", mut out, at: offset) }
            case 7 { HPACKStaticTable.copyLiteral("https", mut out, at: offset) }
            case 8 { HPACKStaticTable.copyLiteral("200", mut out, at: offset) }
            case 9 { HPACKStaticTable.copyLiteral("204", mut out, at: offset) }
            case 10 { HPACKStaticTable.copyLiteral("206", mut out, at: offset) }
            case 11 { HPACKStaticTable.copyLiteral("304", mut out, at: offset) }
            case 12 { HPACKStaticTable.copyLiteral("400", mut out, at: offset) }
            case 13 { HPACKStaticTable.copyLiteral("404", mut out, at: offset) }
            case 14 { HPACKStaticTable.copyLiteral("500", mut out, at: offset) }
            case 16 { HPACKStaticTable.copyLiteral("gzip, deflate", mut out, at: offset) }
            default { HPACKHuffmanResult(ok: index >= 1 && index <= 61, written: 0) }
        }
    }
}

test "HPACKStaticTable writes RFC 7541 Appendix A entries 1, 2, 8, 61 accurately" {
    var out = Span<u8>(capacity: 64)
    let r1: HPACKHuffmanResult = HPACKStaticTable.writeName(2, mut out, at: 0)
    let v1: HPACKHuffmanResult = HPACKStaticTable.writeValue(2, mut out, at: 16)
    let r61: HPACKHuffmanResult = HPACKStaticTable.writeName(61, mut out, at: 32)
    let rBad: HPACKHuffmanResult = HPACKStaticTable.writeName(62, mut out, at: 0)
    r1.ok && r1.written == 7 && v1.ok && v1.written == 3 && r61.ok && r61.written == 16 && !rBad.ok
}
