/// RFC 9204 QPACK Complete 99-Entry Static Table, Blocked-Stream Cap & Field Section Codec (`proven`, `no_alloc`, `no_recursion`).
///
/// Implements RFC 9204 QPACK (`Required Insert Count == 0` zero-HOL mode + `SETTINGS_QPACK_BLOCKED_STREAMS` tracking):
/// - All **99/99 RFC 9204 Appendix A static table entries** (`0..98`, via `QPACKStaticTable`).
/// - Indexed Field Line (`§4.5.2`, `11xxxxxx` static), Literal Field Line with Static Name Reference (`§4.5.4`, `01N1xxxx`),
///   and Literal Field Line with Literal Name (`§4.5.6`, `001NHxxx`) with RFC 7541 Huffman support.
/// - Strict anti-bomb `maxHeaderListSize`, `SETTINGS_QPACK_BLOCKED_STREAMS` admission/release cap (`QPACKBlockedTracker`),
///   and non-zero Required Insert Count rejection when dynamic table is disabled (`§4.5.1`).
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
use al.std.http.h3.qpack_static
use al.std.text.string
use al.std.text.text_stream

/// RFC 9204 §5 / §2.1.2 QPACK `SETTINGS_QPACK_BLOCKED_STREAMS` connection-level admission tracker (`proven`, `TextOutputStreamable`, zero heap).
pub struct QPACKBlockedTracker: TextOutputStreamable, Sendable {
    /// Maximum concurrently blocked streams negotiated via `SETTINGS_QPACK_BLOCKED_STREAMS` (`0x07`).
    pub let maxBlockedStreams: u32
    /// Number of currently blocked streams (`0..=maxBlockedStreams`).
    pub var currentBlocked: u32

    /// Creates a blocked-stream tracker enforcing `SETTINGS_QPACK_BLOCKED_STREAMS`.
    pub static fun init(maxBlockedStreams: u32) -> QPACKBlockedTracker
    spec {
        effects no_alloc, no_recursion
        ensures result.maxBlockedStreams == maxBlockedStreams && result.currentBlocked == 0
    } {
        QPACKBlockedTracker(maxBlockedStreams: maxBlockedStreams, currentBlocked: 0)
    }

    /// Admits a stream requiring `requiredInsertCount > knownReceivedCount` if under `maxBlockedStreams`.
    /// Returns `true` if admitted (incrementing `currentBlocked` when blocked), or `false` (QPACK_DECOMPRESSION_FAILED) if cap exceeded.
    pub mutating fun admitStream(requiredInsertCount: u64, knownReceivedCount: u64) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if requiredInsertCount <= knownReceivedCount {
            return true
        }
        if self.currentBlocked >= self.maxBlockedStreams {
            return false
        }
        self.currentBlocked +%= 1
        true
    }

    /// Releases one previously blocked stream once `knownReceivedCount >= requiredInsertCount` (saturates at `0`).
    pub mutating fun unblockOne()
    spec { effects no_alloc, no_recursion } {
        if self.currentBlocked > 0 {
            self.currentBlocked -%= 1
        }
    }

    /// `TextOutputStreamable`: formats `"QPACKBlocked(<current>/<max>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        let n0: usize = TextFormatBuf.formatU64(self.currentBlocked as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.maxBlockedStreams as u64, into: &b1)
        out.write(text: b"QPACKBlocked(") && out.write(text: b0[0..n0]) && out.write(text: b"/") && out.write(text: b1[0..n1]) && out.write(text: b")")
    }

    /// Formats this blocked-stream tracker into an owned `String` (inline SSO for small caps).
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Result of decoding an RFC 9204 QPACK field section into `outHeaderMeta` (5 `u32` words/header) & `arena` (`TextOutputStreamable`, `Sendable`).
pub struct QPACKDecodeResult: TextOutputStreamable, Sendable {
    /// `true` when the RFC 9204 QPACK header block decoded cleanly.
    pub let ok: bool
    /// Number of decoded header entries written into the output index span.
    pub let headerCount: usize
    /// Number of decoded bytes written into the output arena.
    pub let arenaUsed: usize
    /// Cumulative RFC 9114 header list size in octets (`name + value + 32` per field).
    pub let headerListBytes: u64

    /// `TextOutputStreamable`: formats `"QPACKDecode(headers=..., arena=..., listBytes=...)"` or `"QPACKDecode(invalid)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"QPACKDecode(invalid)") }
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        var b2 = Span<u8>(stack: 24)
        let n0: usize = TextFormatBuf.formatU64(self.headerCount as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.arenaUsed as u64, into: &b1)
        let n2: usize = TextFormatBuf.formatU64(self.headerListBytes, into: &b2)
        out.write(text: b"QPACKDecode(headers=") && out.write(text: b0[0..n0])
            && out.write(text: b", arena=") && out.write(text: b1[0..n1])
            && out.write(text: b", listBytes=") && out.write(text: b2[0..n2]) && out.write(text: b")")
    }

    /// Formats this QPACK decode result into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

private struct QPACKCursor {
    var pos: usize
    var arenaUsed: usize
    var headerCount: usize
    var headerListBytes: u64
}

/// RFC 9204 QPACK complete 99-entry static table + field section codec (`proven`, zero heap, zero recursion).
pub struct QPACKCodec: Sendable {
    /// Writes RFC 9204 Appendix A static table header name for all 99 indices (`0..98`).
    pub static fun writeStaticName(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        QPACKStaticTable.writeName(idx, &out, at: off)
    }

    /// Writes RFC 9204 Appendix A static table header value for all 99 indices (`0..98`).
    pub static fun writeStaticValue(_ idx: u32, out: inout Span<u8>, at off: usize) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off <= out.count
    } {
        QPACKStaticTable.writeValue(idx, &out, at: off)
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
    /// Decodes an RFC 9204 QPACK field section while enforcing `SETTINGS_QPACK_BLOCKED_STREAMS` via `tracker`.
    /// When dynamic table is disabled (`knownReceivedCount == 0`), any non-zero Required Insert Count is checked against
    /// `tracker.admitStream(...)` and fails closed when the blocked-stream cap is exhausted (`SETTINGS_QPACK_BLOCKED_STREAMS == 0`).
    pub static fun decodeWithBlockedCap(
        _ wire: Span<u8>,
        length wireLen: usize,
        maxHeaderListSize: u64,
        knownReceivedCount: u64,
        tracker: inout QPACKBlockedTracker,
        outMeta: inout Span<u32>,
        arena: inout Span<u8>
    ) -> QPACKDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires wireLen <= 65_536 && wireLen <= wire.count && outMeta.count <= 65_536 && arena.count <= 1_000_000
    } {
        if wireLen < 2 {
            return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
        }
        let ricRes: HPACKIntegerResult = HPACK.decodeInteger(wire, at: 0, limit: wireLen, prefixBits: 8)
        if !ricRes.ok {
            return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
        }
        if ricRes.value > knownReceivedCount {
            let _admitted: bool = tracker.admitStream(requiredInsertCount: ricRes.value, knownReceivedCount: knownReceivedCount)
            return QPACKDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0)
        }
        QPACKCodec.decodeFieldSection(wire, length: wireLen, maxHeaderListSize: maxHeaderListSize, &outMeta, &arena)
    }
}

test "QPACKCodec encodes & decodes all 99 RFC 9204 static entries, Huffman literals & enforces blocked-stream cap" {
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

    expect(res.ok && res.headerCount == 4 && meta[3 * 5 + 3] == 16 && !bomb.ok && !badRic.ok)

    // Verify ALL 99 static entries round-trip through QPACKCodec.encodeStaticIndexed -> decodeFieldSection!
    for idx in 0..99 {
        var w1 = Span<u8>(stack: 16)
        var n1: usize = QPACKCodec.encodePrefixZero(&w1, at: 0)
        n1 +%= QPACKCodec.encodeStaticIndexed(&w1, at: n1, staticIndex: idx as u32)
        let r1: QPACKDecodeResult = QPACKCodec.decodeFieldSection(w1, length: n1, maxHeaderListSize: 4096, &meta, &arena)
        expect(r1.ok && r1.headerCount == 1 && meta[1] > 0)
    }

    // Verify SETTINGS_QPACK_BLOCKED_STREAMS admission/eviction cap enforcement!
    var tracker = QPACKBlockedTracker.init(maxBlockedStreams: 2)
    expect(tracker.admitStream(requiredInsertCount: 0, knownReceivedCount: 0) && tracker.currentBlocked == 0)
    expect(tracker.admitStream(requiredInsertCount: 3, knownReceivedCount: 1) && tracker.currentBlocked == 1)
    expect(tracker.admitStream(requiredInsertCount: 4, knownReceivedCount: 1) && tracker.currentBlocked == 2)
    expect(!tracker.admitStream(requiredInsertCount: 5, knownReceivedCount: 1) && tracker.currentBlocked == 2)
    tracker.unblockOne()
    expect(tracker.currentBlocked == 1 && tracker.admitStream(requiredInsertCount: 5, knownReceivedCount: 1))
    expect(!QPACKCodec.decodeWithBlockedCap(wire, length: p, maxHeaderListSize: 4096, knownReceivedCount: 0, &tracker, &meta, &arena).ok)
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
