/// RFC 9204 QPACK Static Table & Field Section Encoder/Decoder (`proven`, `no_alloc`, `no_recursion`).
///
/// Implements zero-head-of-line-blocking QPACK (Required Insert Count = 0, Delta Base = 0):
/// - RFC 9204 Appendix A core static entries (`:authority`, `:path=/`, `:method=GET/POST/HEAD/OPTIONS/PUT/DELETE`,
///   `:scheme=http/https`, `:status=200/204/206/304/400/403/404/500/503`, `content-type`, `content-length`,
///   `accept`, `authorization`, `cookie`, `user-agent`, `server`, `cache-control`, etc.).
/// - Indexed Field Line (`§4.5.2`, `11xxxxxx` static), Literal Field Line with Static Name Reference (`§4.5.4`, `01N1xxxx`),
///   and Literal Field Line with Literal Name (`§4.5.6`, `001NHxxx`) with RFC 7541 Huffman support.
/// - Strict anti-bomb `maxHeaderListSize` & rejects non-zero Required Insert Count when dynamic table is disabled (`§4.5.1`).
///
/// ```al
/// var wire = Span<u8>(stack: 32)
/// var p: usize = QPACKCodec.encodePrefixZero(&wire, at: 0)
/// p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 17)
/// var meta = Span<u32>(stack: 16)
/// var arena = Span<u8>(stack: 64)
/// let res: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 256, &meta, &arena)
/// expect(res.ok && res.headerCount == 1)
/// ```
proven mod al.std.http.h3.qpack

use al.std.http.h2.hpack
use al.std.http.h2.hpack_encode
use al.std.http.h2.hpack_huffman
use al.std.http.h2.hpack_store

/// Result of decoding an RFC 9204 QPACK field section into `outHeaderMeta` (5 `u32` words/header) & `arena`.
pub struct QPACKDecodeResult: Sendable {
    /// `true` when the RFC 9204 QPACK header block decoded cleanly.
    pub let ok: bool
    /// Number of decoded header entries written into the output index span.
    pub let headerCount: usize
    /// Number of decoded bytes written into the output arena.
    pub let arenaUsed: usize
    /// Cumulative RFC 9114 header list size in octets (`name + value + 32` per field).
    pub let headerListBytes: u64
}

private struct QPACKCursor {
    var pos: usize
    var arenaUsed: usize
    var headerCount: usize
    var headerListBytes: u64
}

/// RFC 9204 QPACK static table + field section codec (`proven`, zero heap, zero recursion).
pub struct QPACKCodec: Sendable {
    private static fun copyLiteral(_ src: Span<u8>, dst: inout Span<u8>, at dstOffset: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires dstOffset <= 1_000_000 && dstOffset <= dst.count
    } {
        if src.count > (dst.count -% dstOffset) {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        for i in 0..src.count {
            dst[dstOffset +% i] = src[i]
        }
        HPACKHuffmanResult(ok: true, written: src.count)
    }

    /// Writes RFC 9204 Appendix A static table header name for key HTTP/3 indices `0..98`.
    pub static fun writeStaticName(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        switch idx {
            case 0 { QPACKCodec.copyLiteral(":authority", &out, at: off) }
            case 1 { QPACKCodec.copyLiteral(":path", &out, at: off) }
            case 4 { QPACKCodec.copyLiteral("content-length", &out, at: off) }
            case 5 { QPACKCodec.copyLiteral("cookie", &out, at: off) }
            case 6 { QPACKCodec.copyLiteral("date", &out, at: off) }
            case 15, 16, 17, 18, 19, 20, 21 { QPACKCodec.copyLiteral(":method", &out, at: off) }
            case 22, 23 { QPACKCodec.copyLiteral(":scheme", &out, at: off) }
            case 24, 25, 26, 27, 28, 63, 64, 65, 66, 67, 68, 69, 70, 71 { QPACKCodec.copyLiteral(":status", &out, at: off) }
            case 29, 30 { QPACKCodec.copyLiteral("accept", &out, at: off) }
            case 31 { QPACKCodec.copyLiteral("accept-encoding", &out, at: off) }
            case 36, 37, 38, 39, 40, 41 { QPACKCodec.copyLiteral("cache-control", &out, at: off) }
            case 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54 { QPACKCodec.copyLiteral("content-type", &out, at: off) }
            case 84 { QPACKCodec.copyLiteral("authorization", &out, at: off) }
            case 92 { QPACKCodec.copyLiteral("server", &out, at: off) }
            case 95 { QPACKCodec.copyLiteral("user-agent", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun writeStaticValueLow(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        switch idx {
            case 0, 5, 6 { HPACKHuffmanResult(ok: true, written: 0) }
            case 1 { QPACKCodec.copyLiteral("/", &out, at: off) }
            case 4 { QPACKCodec.copyLiteral("0", &out, at: off) }
            case 15 { QPACKCodec.copyLiteral("CONNECT", &out, at: off) }
            case 16 { QPACKCodec.copyLiteral("DELETE", &out, at: off) }
            case 17 { QPACKCodec.copyLiteral("GET", &out, at: off) }
            case 18 { QPACKCodec.copyLiteral("HEAD", &out, at: off) }
            case 19 { QPACKCodec.copyLiteral("OPTIONS", &out, at: off) }
            case 20 { QPACKCodec.copyLiteral("POST", &out, at: off) }
            case 21 { QPACKCodec.copyLiteral("PUT", &out, at: off) }
            case 22 { QPACKCodec.copyLiteral("http", &out, at: off) }
            case 23 { QPACKCodec.copyLiteral("https", &out, at: off) }
            case 24 { QPACKCodec.copyLiteral("103", &out, at: off) }
            case 25 { QPACKCodec.copyLiteral("200", &out, at: off) }
            case 26 { QPACKCodec.copyLiteral("304", &out, at: off) }
            case 27 { QPACKCodec.copyLiteral("404", &out, at: off) }
            case 28 { QPACKCodec.copyLiteral("503", &out, at: off) }
            case 29 { QPACKCodec.copyLiteral("*/*", &out, at: off) }
            case 30 { QPACKCodec.copyLiteral("application/dns-message", &out, at: off) }
            case 31 { QPACKCodec.copyLiteral("gzip, deflate, br", &out, at: off) }
            case 36 { QPACKCodec.copyLiteral("max-age=0", &out, at: off) }
            case 37 { QPACKCodec.copyLiteral("max-age=2592000", &out, at: off) }
            case 38 { QPACKCodec.copyLiteral("max-age=604800", &out, at: off) }
            case 39 { QPACKCodec.copyLiteral("no-cache", &out, at: off) }
            case 40 { QPACKCodec.copyLiteral("no-store", &out, at: off) }
            case 41 { QPACKCodec.copyLiteral("public, max-age=31536000", &out, at: off) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    private static fun writeStaticValueHigh(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        switch idx {
            case 44 { QPACKCodec.copyLiteral("application/dns-message", &out, at: off) }
            case 45 { QPACKCodec.copyLiteral("application/javascript", &out, at: off) }
            case 46 { QPACKCodec.copyLiteral("application/json", &out, at: off) }
            case 47 { QPACKCodec.copyLiteral("application/x-www-form-urlencoded", &out, at: off) }
            case 48 { QPACKCodec.copyLiteral("image/gif", &out, at: off) }
            case 49 { QPACKCodec.copyLiteral("image/jpeg", &out, at: off) }
            case 50 { QPACKCodec.copyLiteral("image/png", &out, at: off) }
            case 51 { QPACKCodec.copyLiteral("text/css", &out, at: off) }
            case 52 { QPACKCodec.copyLiteral("text/html; charset=utf-8", &out, at: off) }
            case 53 { QPACKCodec.copyLiteral("text/plain", &out, at: off) }
            case 54 { QPACKCodec.copyLiteral("text/plain;charset=utf-8", &out, at: off) }
            case 63 { QPACKCodec.copyLiteral("100", &out, at: off) }
            case 64 { QPACKCodec.copyLiteral("204", &out, at: off) }
            case 65 { QPACKCodec.copyLiteral("206", &out, at: off) }
            case 66 { QPACKCodec.copyLiteral("302", &out, at: off) }
            case 67 { QPACKCodec.copyLiteral("400", &out, at: off) }
            case 68 { QPACKCodec.copyLiteral("403", &out, at: off) }
            case 69 { QPACKCodec.copyLiteral("421", &out, at: off) }
            case 70 { QPACKCodec.copyLiteral("425", &out, at: off) }
            case 71 { QPACKCodec.copyLiteral("500", &out, at: off) }
            case 84, 92, 95 { HPACKHuffmanResult(ok: true, written: 0) }
            default { HPACKHuffmanResult(ok: false, written: 0) }
        }
    }

    /// Writes RFC 9204 Appendix A static table header value for every supported static index (never silences unknown entries).
    pub static fun writeStaticValue(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        idx <= 41
        ? QPACKCodec.writeStaticValueLow(idx, &out, at: off)
        : QPACKCodec.writeStaticValueHigh(idx, &out, at: off)
    }

    /// Writes the 2-byte zero-dynamic-table QPACK Field Section Prefix (`RIC=0, DeltaBase=0`).
    pub static fun encodePrefixZero(out: inout Span<u8>, at offset: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 2 <= out.count
        ensures result == 2
    } {
        out[offset] = 0
        out[offset + 1] = 0
        2
    }

    /// Encodes a Static Indexed Field Line (`§4.5.2`, `11xxxxxx`, 6-bit prefix).
    pub static fun encodeStaticIndexed(out: inout Span<u8>, at offset: usize, staticIndex: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires staticIndex <= 98 && offset <= 1_000_000 && offset + 8 <= out.count
    } {
        HPACK.encodeInteger(&out, at: offset, prefixByte: 0xC0, prefixBits: 6, value: staticIndex as u64)
    }

    /// Encodes a Literal Field Line with Static Name Reference (`§4.5.4`, `01N1xxxx`, 4-bit name index + Huffman/raw value).
    pub static fun encodeStaticNameLiteral(
        out: inout Span<u8>, at offset: usize, staticIndex: u32, value: Span<u8>, useHuffman: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires staticIndex <= 98 && value.count <= 65_536 && offset <= 800_000 && offset + 16 <= out.count
    } {
        let nBytes: usize = HPACK.encodeInteger(&out, at: offset, prefixByte: 0x50, prefixBits: 4, value: staticIndex as u64)
        let valOff: usize = offset +% nBytes
        if valOff > 900_000 || valOff + 8 > out.count {
            return 0
        }
        let vBytes: usize = HPACKEncoder.encodeString(value, at: 0, length: value.count, useHuffman: useHuffman, &out, at: valOff)
        vBytes == 0 ? 0 : (nBytes +% vBytes)
    }

    private static fun recordField(
        cur: inout QPACKCursor, nameStart: usize, nameLen: usize, valStart: usize, valLen: usize,
        maxHeaderListSize: u64, outHeaderMeta: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cur.headerCount < outHeaderMeta.count / 5 && outHeaderMeta.count <= 65_536
    } {
        let cost: u64 = (nameLen as u64) +% (valLen as u64) +% 32
        if cur.headerListBytes +% cost > maxHeaderListSize {
            return false
        }
        cur.headerListBytes = cur.headerListBytes +% cost
        cur.arenaUsed = valStart +% valLen
        let b: usize = cur.headerCount * 5
        outHeaderMeta[b] = nameStart as u32
        outHeaderMeta[b + 1] = nameLen as u32
        outHeaderMeta[b + 2] = valStart as u32
        outHeaderMeta[b + 3] = valLen as u32
        outHeaderMeta[b + 4] = 0
        cur.headerCount = cur.headerCount +% 1
        true
    }

    private static fun decodeIndexedStatic(
        _ wire: Span<u8>, wireLen: usize, maxList: u64, cur: inout QPACKCursor, outMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && cur.pos < wireLen
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && cur.headerCount < outMeta.count / 5 && outMeta.count <= 65_536
    } {
        if (wire[cur.pos] & 0x40) == 0 { // Dynamic index forbidden when RIC == 0.
            return false
        }
        let ir: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: wireLen, prefixBits: 6)
        if !ir.ok || ir.value > 98 || ir.consumed > wireLen -% cur.pos {
            return false
        }
        cur.pos = cur.pos +% ir.consumed
        let nStart: usize = cur.arenaUsed
        let nr: HPACKHuffmanResult = QPACKCodec.writeStaticName(ir.value as u32, &arena, at: nStart)
        let vStart: usize = nStart +% nr.written
        if !nr.ok || vStart > arena.count || vStart > 1_000_000 {
            return false
        }
        let vr: HPACKHuffmanResult = QPACKCodec.writeStaticValue(ir.value as u32, &arena, at: vStart)
        if !vr.ok {
            return false
        }
        QPACKCodec.recordField(&cur, nameStart: nStart, nameLen: nr.written, valStart: vStart, valLen: vr.written, maxHeaderListSize: maxList, &outMeta)
    }

    private static fun decodeLiteralStaticName(
        _ wire: Span<u8>, wireLen: usize, maxList: u64, cur: inout QPACKCursor, outMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && cur.pos < wireLen
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && cur.headerCount < outMeta.count / 5 && outMeta.count <= 65_536
    } {
        if (wire[cur.pos] & 0x10) == 0 { // T=1 required for static name ref when RIC == 0
            return false
        }
        let ir: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: wireLen, prefixBits: 4)
        if !ir.ok || ir.value > 98 || ir.consumed > wireLen -% cur.pos {
            return false
        }
        cur.pos = cur.pos +% ir.consumed
        let nStart: usize = cur.arenaUsed
        let nr: HPACKHuffmanResult = QPACKCodec.writeStaticName(ir.value as u32, &arena, at: nStart)
        let vStart: usize = nStart +% nr.written
        if !nr.ok || vStart > arena.count || vStart > 1_000_000 || cur.pos > wireLen {
            return false
        }
        let vr: HPACKStringResult = HPACKStore.decodeString(wire, at: cur.pos, limit: wireLen, &arena, at: vStart)
        if !vr.ok || vr.consumed > wireLen -% cur.pos {
            return false
        }
        cur.pos = cur.pos +% vr.consumed
        QPACKCodec.recordField(&cur, nameStart: nStart, nameLen: nr.written, valStart: vStart, valLen: vr.written, maxHeaderListSize: maxList, &outMeta)
    }

    private static fun decodeRawOrHuffName(_ wire: Span<u8>, wireLen: usize, cur: inout QPACKCursor, arena: inout Span<u8>) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && cur.pos < wireLen
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count
    } {
        let isHuff: bool = (wire[cur.pos] & 0x08) != 0
        let nlRes: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: wireLen, prefixBits: 3)
        if !nlRes.ok || nlRes.value > 65_536 || nlRes.consumed > wireLen -% cur.pos {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        let nWireLen = nlRes.value as usize
        let nWireStart: usize = cur.pos +% nlRes.consumed
        if nWireLen > wireLen -% nWireStart {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        cur.pos = nWireStart +% nWireLen
        if isHuff {
            return HPACKHuffman.decode(wire, at: nWireStart, length: nWireLen, &arena, at: cur.arenaUsed)
        }
        if nWireLen > (arena.count -% cur.arenaUsed) {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        for i in 0..nWireLen {
            arena[cur.arenaUsed +% i] = wire[nWireStart +% i]
        }
        HPACKHuffmanResult(ok: true, written: nWireLen)
    }

    private static fun decodeLiteralNameVal(
        _ wire: Span<u8>, wireLen: usize, maxList: u64, cur: inout QPACKCursor, outMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && cur.pos < wireLen
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && cur.headerCount < outMeta.count / 5 && outMeta.count <= 65_536
    } {
        let nStart: usize = cur.arenaUsed
        let nr: HPACKHuffmanResult = QPACKCodec.decodeRawOrHuffName(wire, wireLen: wireLen, &cur, &arena)
        let vStart: usize = nStart +% nr.written
        if !nr.ok || vStart > arena.count || vStart > 1_000_000 || cur.pos > wireLen {
            return false
        }
        let vr: HPACKStringResult = HPACKStore.decodeString(wire, at: cur.pos, limit: wireLen, &arena, at: vStart)
        if !vr.ok || vr.consumed > wireLen -% cur.pos {
            return false
        }
        cur.pos = cur.pos +% vr.consumed
        QPACKCodec.recordField(&cur, nameStart: nStart, nameLen: nr.written, valStart: vStart, valLen: vr.written, maxHeaderListSize: maxList, &outMeta)
    }

    private static fun decodeFieldLine(
        _ wire: Span<u8>, wireLen: usize, maxList: u64, cur: inout QPACKCursor, outMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && cur.pos < wireLen
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && cur.headerCount < outMeta.count / 5 && outMeta.count <= 65_536
    } {
        let lead: u8 = wire[cur.pos]
        if (lead & 0x80) != 0 {
            return QPACKCodec.decodeIndexedStatic(wire, wireLen: wireLen, maxList: maxList, &cur, &outMeta, &arena)
        }
        if (lead & 0xC0) == 0x40 {
            return QPACKCodec.decodeLiteralStaticName(wire, wireLen: wireLen, maxList: maxList, &cur, &outMeta, &arena)
        }
        if (lead & 0xE0) == 0x20 {
            return QPACKCodec.decodeLiteralNameVal(wire, wireLen: wireLen, maxList: maxList, &cur, &outMeta, &arena)
        }
        false
    }

    /// Decodes an RFC 9204 QPACK field section (requiring `RIC == 0`, `S == 0`, `DeltaBase == 0`) into `outMeta` & `arena`.
    pub static fun decodeFieldSection(
        _ wire: Span<u8>, length wireLen: usize, maxHeaderListSize: u64, outMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> QPACKDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && outMeta.count <= 65_536 && arena.count <= 1_000_000
    } {
        // RFC 9204 §4.5.1: when Required Insert Count == 0, Sign bit MUST be 0 and Delta Base MUST be 0 (wire[1] == 0).
        if wireLen < 2 || wire[0] != 0 || wire[1] != 0 {
            return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
        }
        var cur = QPACKCursor(pos: 2, arenaUsed: 0, headerCount: 0, headerListBytes: 0)
        let maxHeaders: usize = outMeta.count / 5
        for _ in 0..wireLen {
            if cur.pos >= wireLen {
                break
            }
            if cur.headerCount >= maxHeaders || cur.arenaUsed > 1_000_000 || cur.arenaUsed > arena.count {
                return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
            }
            if !QPACKCodec.decodeFieldLine(wire, wireLen: wireLen, maxList: maxHeaderListSize, &cur, &outMeta, &arena) {
                return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
            }
        }
        if cur.pos != wireLen {
            return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
        }
        QPACKDecodeResult(ok: true, headerCount: cur.headerCount, arenaUsed: cur.arenaUsed, headerListBytes: cur.headerListBytes)
    }
}

test "QPACKCodec encodes & decodes RFC 9204 static + Huffman literal request and blocks non-zero RIC & header bombs" {
    var wire = Span<u8>(stack: 64)
    var p: usize = QPACKCodec.encodePrefixZero(&wire, at: 0)
    p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 17) // :method: GET
    p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 23) // :scheme: https
    p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 1) // :path: /
    p +%= QPACKCodec.encodeStaticNameLiteral(&wire, at: p, staticIndex: 0, value: "quic.example.com", useHuffman: true)

    var meta = Span<u32>(stack: 40)
    var arena = Span<u8>(stack: 256)
    let res: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 4096, &meta, &arena)
    let bomb: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 64, &meta, &arena)
    wire[0] = 1 // Non-zero Required Insert Count MUST fail when dynamic table disabled.
    let badRic: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 4096, &meta, &arena)

    expect(res.ok)
    expect(res.headerCount == 4)
    expect(meta[3 * 5 + 3] == 16)
    expect(!bomb.ok)
    expect(!badRic.ok)
}

test "QPACKCodec rejects truncated wire, non-zero DeltaBase & supports plain non-Huffman literals" {
    var wire = Span<u8>(stack: 64)
    var p: usize = QPACKCodec.encodePrefixZero(&wire, at: 0)
    p +%= QPACKCodec.encodeStaticNameLiteral(&wire, at: p, staticIndex: 0, value: "api.al.dev", useHuffman: false)
    var meta = Span<u32>(stack: 20)
    var arena = Span<u8>(stack: 128)
    let okRes: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 1024, &meta, &arena)
    expect(okRes.ok && okRes.headerCount == 1 && meta[3] == 10)
    expect(!QPACKCodec.decodeFieldSection(wire, length: 1, maxHeaderListSize: 1024, &meta, &arena).ok)
    expect(!QPACKCodec.decodeFieldSection(wire, length: p -% 2, maxHeaderListSize: 1024, &meta, &arena).ok)
    wire[1] = 1 // Non-zero DeltaBase MUST fail when RIC == 0.
    expect(!QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 1024, &meta, &arena).ok)
}
