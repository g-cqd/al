// style:disable:file lint file_length -- multiline formatted
/// RFC 7541 §6 Complete HPACK Header Block Decoder (`proven`, `no_alloc`, `no_recursion`).
///
/// Supports Indexed (`§6.1`), Literal Incremental/Without/Never (`§6.2`), and Dynamic Table Size Updates
/// (`§6.3`, strictly at block start & `<= protocolMaxTableSize`), with anti-HPACK-bomb `maxHeaderListSize`.
proven mod al.std.http.h2.hpack_codec

use al.std.http.h2.hpack
use al.std.http.h2.hpack_encode
use al.std.http.h2.hpack_huffman
use al.std.http.h2.hpack_store

/// Configuration limits for decoding an RFC 7541 header block.
pub struct HPACKDecodeLimits: Sendable {
    /// Length in bytes of the incoming HPACK header block fragment.
    pub let wireLength: usize
    /// Negotiated `SETTINGS_HEADER_TABLE_SIZE` upper bound in octets.
    pub let protocolMaxTableSize: u32
    /// Maximum decoded header list byte budget (`SETTINGS_MAX_HEADER_LIST_SIZE`).
    pub let maxHeaderListSize: u64
    /// Current write cursor into the caller's dynamic table byte arena.
    pub let dynByteCursorIn: usize
}

/// Result of decoding a complete RFC 7541 header block (`outHeaderMeta` = 5 `u32` words/header).
pub struct HPACKBlockDecodeResult: Sendable {
    /// `true` when the entire header block decoded cleanly within RFC 7541 limits.
    pub let ok: bool
    /// Number of decoded header entries written into the output index span.
    pub let headerCount: usize
    /// Number of bytes written into the output decoded-string arena.
    pub let arenaUsed: usize
    /// Total uncompressed RFC 9113 header list size (`name + value + 32` per field).
    pub let headerListBytes: u64
    /// Updated dynamic table byte arena cursor after any insertions.
    pub let dynByteCursor: usize
}

/// Mutable cursor state carried across RFC 7541 field decodes inside `decodeHeaderBlock`.
private struct HPACKDecodeCursor {
    var pos: usize
    var arenaUsed: usize
    var headerCount: usize
    var headerListBytes: u64
    var dynByteCursor: usize
    var seenHeader: bool
    var sizeUpdates: usize
}

/// Complete RFC 7541 header block decoder (`proven`, zero heap, zero recursion).
pub struct HPACKCodec: Sendable {
    private static fun fail(_ dynByteCursor: usize) -> HPACKBlockDecodeResult
    spec { effects no_alloc, no_recursion } {
        HPACKBlockDecodeResult(ok: false, headerCount: 0, arenaUsed: 0, headerListBytes: 0, dynByteCursor: dynByteCursor)
    }

    private static fun recordHeader(cur: inout HPACKDecodeCursor, nameStart: usize, nameLen: usize, valStart: usize, valLen: usize, neverIndexed: bool, maxHeaderListSize: u64, outHeaderMeta: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cur.headerCount < outHeaderMeta.count / 5 && outHeaderMeta.count <= 65_536
    } {
        let fieldCost: u64 = (nameLen as u64) +% (valLen as u64) +% 32
        if cur.headerListBytes +% fieldCost > maxHeaderListSize {
            return false
        }
        cur.headerListBytes = cur.headerListBytes +% fieldCost
        cur.arenaUsed = valStart +% valLen
        let outBase: usize = cur.headerCount * 5
        outHeaderMeta[outBase] = nameStart as u32
        outHeaderMeta[outBase + 1] = nameLen as u32
        outHeaderMeta[outBase + 2] = valStart as u32
        outHeaderMeta[outBase + 3] = valLen as u32
        outHeaderMeta[outBase + 4] = neverIndexed ? 1 : 0
        cur.headerCount = cur.headerCount +% 1
        true
    }

    private static fun decodeIndexedField(
        _ wire: Span<u8>, _ lim: HPACKDecodeLimits, _ dynTable: HPACKDynamicTable, _ dynMeta: Span<u32>,
        _ dynBytes: Span<u8>, cur: inout HPACKDecodeCursor, outHeaderMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count && cur.pos < lim.wireLength
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && arena.count <= 1_000_000
        requires cur.headerCount < outHeaderMeta.count / 5 && outHeaderMeta.count <= 65_536
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
    } {
        let idxRes: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: lim.wireLength, prefixBits: 7)
        if !idxRes.ok || idxRes.value == 0 || idxRes.value > 1_000_000 {
            return false
        }
        let idx: u32 = idxRes.value as u32
        cur.pos = cur.pos +% idxRes.consumed
        let nameStart: usize = cur.arenaUsed
        let nr: HPACKHuffmanResult = HPACKStore.writeTableField(idx, wantValue: false, dynTable, dynMeta, dynBytes, inout arena, at: nameStart)
        if !nr.ok {
            return false
        }
        let valStart: usize = nameStart +% nr.written
        if valStart > arena.count || valStart > 1_000_000 {
            return false
        }
        let vr: HPACKHuffmanResult = HPACKStore.writeTableField(idx, wantValue: true, dynTable, dynMeta, dynBytes, inout arena, at: valStart)
        if !vr.ok {
            return false
        }
        HPACKCodec.recordHeader(
            inout cur, nameStart: nameStart, nameLen: nr.written, valStart: valStart, valLen: vr.written,
            neverIndexed: false, maxHeaderListSize: lim.maxHeaderListSize, inout outHeaderMeta
        )
    }

    private static fun decodeLiteralName(
        _ wire: Span<u8>, wireLength: usize, prefixBits: u8, _ dynTable: HPACKDynamicTable,
        _ dynMeta: Span<u32>, _ dynBytes: Span<u8>, cur: inout HPACKDecodeCursor, arena: inout Span<u8>
    ) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires wireLength <= 65_536 && wireLength <= wire.count && cur.pos < wireLength
        requires prefixBits >= 1 && prefixBits <= 8
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && arena.count <= 1_000_000
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
    } {
        let nIdxRes: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: wireLength, prefixBits: prefixBits)
        if !nIdxRes.ok || nIdxRes.value > 1_000_000 || nIdxRes.consumed > wireLength -% cur.pos {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        cur.pos = cur.pos +% nIdxRes.consumed
        if nIdxRes.value == 0 {
            let ns: HPACKStringResult = HPACKStore.decodeString(wire, at: cur.pos, limit: wireLength, inout arena, at: cur.arenaUsed)
            if !ns.ok || ns.consumed > wireLength -% cur.pos {
                return HPACKHuffmanResult(ok: false, written: 0)
            }
            cur.pos = cur.pos +% ns.consumed
            return HPACKHuffmanResult(ok: true, written: ns.written)
        }
        HPACKStore.writeTableField(nIdxRes.value as u32, wantValue: false, dynTable, dynMeta, dynBytes, inout arena, at: cur.arenaUsed)
    }

    private static fun decodeLiteralField(
        _ wire: Span<u8>, _ lim: HPACKDecodeLimits, dynTable: inout HPACKDynamicTable, dynSizes: inout Span<u32>,
        dynMeta: inout Span<u32>, dynBytes: inout Span<u8>, cur: inout HPACKDecodeCursor, outHeaderMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count && cur.pos < lim.wireLength
        requires cur.arenaUsed <= 1_000_000 && cur.arenaUsed <= arena.count && arena.count <= 1_000_000
        requires cur.headerCount < outHeaderMeta.count / 5 && outHeaderMeta.count <= 65_536
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= dynSizes.count && dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity && dynTable.usedBytes <= dynTable.maximumBytes
        requires dynTable.maximumBytes <= 1_048_576 && dynBytes.count <= 1_048_576 && cur.dynByteCursor <= dynBytes.count
    } {
        let isIncremental: bool = (wire[cur.pos] & 0xC0) == 0x40
        let isNeverIndexed: bool = (wire[cur.pos] & 0xF0) == 0x10
        let nameStart: usize = cur.arenaUsed
        let pBits: u8 = isIncremental ? 6 : 4
        let nr: HPACKHuffmanResult = HPACKCodec.decodeLiteralName(
            wire, wireLength: lim.wireLength, prefixBits: pBits, dynTable, dynMeta, dynBytes, inout cur, inout arena
        )
        let valStart: usize = nameStart +% nr.written
        if !nr.ok || nr.written > 65_536 || valStart > arena.count || valStart > 1_000_000 {
            return false
        }
        let vr: HPACKHuffmanResult = HPACKCodec.decodeVal(wire, lim, valStart: valStart, inout cur, inout arena)
        if !vr.ok || vr.written > 65_536 || valStart +% vr.written > arena.count {
            return false
        }
        let recorded: bool = HPACKCodec.recordHeader(
            inout cur, nameStart: nameStart, nameLen: nr.written, valStart: valStart, valLen: vr.written,
            neverIndexed: isNeverIndexed, maxHeaderListSize: lim.maxHeaderListSize, inout outHeaderMeta
        )
        if !recorded {
            return false
        }
        if isIncremental {
            cur.dynByteCursor = HPACKStore.insertDynamicEntry(
                inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, dynByteCursor: cur.dynByteCursor,
                arena: arena, nameOffset: nameStart, nameLength: nr.written, valueOffset: valStart, valueLength: vr.written
            )
        }
        true
    }

    private static fun decodeVal(_ wire: Span<u8>, _ lim: HPACKDecodeLimits, valStart: usize, cur: inout HPACKDecodeCursor, arena: inout Span<u8>) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count && valStart <= 1_000_000 && valStart <= arena.count
    } {
        if cur.pos > lim.wireLength {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        let vs: HPACKStringResult = HPACKStore.decodeString(wire, at: cur.pos, limit: lim.wireLength, inout arena, at: valStart)
        if !vs.ok || vs.consumed > lim.wireLength -% cur.pos {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        cur.pos = cur.pos +% vs.consumed
        HPACKHuffmanResult(ok: true, written: vs.written)
    }

    private static fun decodeStep(
        _ wire: Span<u8>, _ lim: HPACKDecodeLimits, dynTable: inout HPACKDynamicTable, dynSizes: inout Span<u32>,
        dynMeta: inout Span<u32>, dynBytes: inout Span<u8>, cur: inout HPACKDecodeCursor, outHeaderMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count && cur.pos < lim.wireLength
        requires lim.protocolMaxTableSize <= 1_048_576 && dynBytes.count <= 1_048_576
        requires outHeaderMeta.count <= 65_536 && arena.count <= 1_000_000
    } {
        let lead: u8 = wire[cur.pos]
        if (lead & 0xE0) == 0x20 {
            return HPACKCodec.applyTableUpdate(wire, lim, inout dynTable, dynSizes, inout cur)
        }
        cur.seenHeader = true
        if !HPACKCodec.checkDynInvariants(dynTable, dynSizes, dynMeta) {
            return false
        }
        if cur.headerCount >= outHeaderMeta.count / 5 || cur.arenaUsed > 1_000_000 || cur.arenaUsed > arena.count || cur.dynByteCursor > dynBytes.count {
            return false
        }
        if (lead & 0x80) != 0 {
            return HPACKCodec.decodeIndexedField(wire, lim, dynTable, dynMeta, dynBytes, inout cur, inout outHeaderMeta, inout arena)
        }
        HPACKCodec.decodeLiteralField(wire, lim, inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout cur, inout outHeaderMeta, inout arena)
    }

    private static fun checkDynInvariants(_ t: HPACKDynamicTable, _ sizes: Span<u32>, _ meta: Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (t.capacity > 0 && (t.capacity & (t.capacity -% 1)) == 0
            && t.capacity <= sizes.count && t.capacity <= 4096 && t.capacity * 4 <= meta.count
            && (t.tail -% t.head) <= t.capacity && t.usedBytes <= t.maximumBytes && t.maximumBytes <= 1_048_576)
    } {
        t.capacity > 0 && (t.capacity & (t.capacity -% 1)) == 0 && t.capacity <= sizes.count && t.capacity <= 4096
            && t.capacity * 4 <= meta.count && (t.tail -% t.head) <= t.capacity
            && t.usedBytes <= t.maximumBytes && t.maximumBytes <= 1_048_576
    }

    private static fun applyTableUpdate(
        _ wire: Span<u8>, _ lim: HPACKDecodeLimits, dynTable: inout HPACKDynamicTable, _ dynSizes: Span<u32>, cur: inout HPACKDecodeCursor
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count && cur.pos < lim.wireLength
        requires lim.protocolMaxTableSize <= 1_048_576
    } {
        // RFC 7541 §4.2 has an encoder emit at most two updates per block (smallest, then final); a longer run is an
        // eviction-churn vector, so it is refused (as AemiHTTP does).
        if cur.seenHeader || cur.sizeUpdates >= 2 || dynTable.capacity == 0 || (dynTable.capacity & (dynTable.capacity -% 1)) != 0 {
            return false
        }
        cur.sizeUpdates = cur.sizeUpdates +% 1
        let upd: HPACKIntegerResult = HPACK.decodeInteger(wire, at: cur.pos, limit: lim.wireLength, prefixBits: 5)
        if !upd.ok || upd.value > (lim.protocolMaxTableSize as u64) {
            return false
        }
        dynTable.maximumBytes = upd.value as u32
        if dynTable.capacity <= dynSizes.count && (dynTable.tail -% dynTable.head) <= dynTable.capacity && dynTable.usedBytes <= 1_048_576 {
            dynTable.evictFor(dynSizes, needed: 0)
        } else {
            dynTable.head = dynTable.tail
            dynTable.usedBytes = 0
        }
        cur.pos = cur.pos +% upd.consumed
        true
    }

    /// Decodes a complete RFC 7541 header block from `wire[0..lim.wireLength)` into `outHeaderMeta` and `arena`.
    pub static fun decodeHeaderBlock(
        _ wire: Span<u8>, _ lim: HPACKDecodeLimits, dynTable: inout HPACKDynamicTable, dynSizes: inout Span<u32>,
        dynMeta: inout Span<u32>, dynBytes: inout Span<u8>, outHeaderMeta: inout Span<u32>, arena: inout Span<u8>
    ) -> HPACKBlockDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires lim.wireLength <= 65_536 && lim.wireLength <= wire.count
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= dynSizes.count && dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity && dynTable.usedBytes <= dynTable.maximumBytes
        requires dynTable.maximumBytes <= 1_048_576 && lim.protocolMaxTableSize <= 1_048_576
        requires dynBytes.count <= 1_048_576 && lim.dynByteCursorIn <= dynBytes.count
        requires outHeaderMeta.count <= 65_536 && arena.count <= 1_000_000
    } {
        var cur: HPACKDecodeCursor = HPACKDecodeCursor(
            pos: 0, arenaUsed: 0, headerCount: 0, headerListBytes: 0, dynByteCursor: lim.dynByteCursorIn, seenHeader: false, sizeUpdates: 0
        )
        for _ in 0..lim.wireLength {
            if cur.pos >= lim.wireLength {
                break
            }
            if !HPACKCodec.decodeStep(wire, lim, inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout cur, inout outHeaderMeta, inout arena) {
                return HPACKCodec.fail(cur.dynByteCursor)
            }
        }
        if cur.pos != lim.wireLength {
            return HPACKCodec.fail(cur.dynByteCursor)
        }
        HPACKBlockDecodeResult(
            ok: true, headerCount: cur.headerCount, arenaUsed: cur.arenaUsed,
            headerListBytes: cur.headerListBytes, dynByteCursor: cur.dynByteCursor
        )
    }
}

test "HPACKCodec decodes RFC 7541 Appendix C.4.1 Huffman GET request, indexes into dynamic table & blocks HPACK bombs" {
    var wire = Span<u8>(capacity: 64)
    var wPos: usize = HPACKEncoder.encodeIndexed(inout wire, at: 0, index: 2)
    wPos = wPos +% HPACKEncoder.encodeIndexed(inout wire, at: wPos, index: 6)
    wPos = wPos +% HPACKEncoder.encodeIndexed(inout wire, at: wPos, index: 4)
    wPos = wPos +% HPACKEncoder.encodeLiteralIndexedName(inout wire, at: wPos, mode: 0, nameIndex: 1, value: "www.example.com", useHuffman: true)
    wPos = wPos +% HPACKEncoder.encodeIndexed(inout wire, at: wPos, index: 62)

    var dynTable: HPACKDynamicTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
    var dynSizes = Span<u32>(capacity: 16)
    var dynMeta = Span<u32>(capacity: 64)
    var dynBytes = Span<u8>(capacity: 1024)
    var headerMeta = Span<u32>(capacity: 80)
    var arena = Span<u8>(capacity: 512)
    let limOk: HPACKDecodeLimits = HPACKDecodeLimits(wireLength: wPos, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0)
    let res: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(wire, limOk, inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    let h4ValOff: usize = headerMeta[4 * 5 + 2] as usize
    let authValOk: bool = headerMeta[4 * 5 + 1] == 10 && headerMeta[4 * 5 + 3] == 15
        && arena[h4ValOff] == 119 && arena[h4ValOff + 4] == 101 && arena[h4ValOff + 14] == 109
    var dynTable2: HPACKDynamicTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
    let bombBlocked: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(wire, HPACKDecodeLimits(wireLength: wPos, protocolMaxTableSize: 4096, maxHeaderListSize: 128, dynByteCursorIn: 0), inout dynTable2, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    var badUpd = Span<u8>(capacity: 8)
    badUpd[0] = 0x82
    badUpd[1] = 0x20
    let badUpdRes: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(badUpd, HPACKDecodeLimits(wireLength: 2, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0), inout dynTable2, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    var overUpd = Span<u8>(capacity: 8)
    let overLen: usize = HPACK.encodeInteger(inout overUpd, at: 0, prefixByte: 0x20, prefixBits: 5, value: 8192)
    let overUpdRes: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(overUpd, HPACKDecodeLimits(wireLength: overLen, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0), inout dynTable2, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    res.ok && res.headerCount == 5 && authValOk && !bombBlocked.ok && !badUpdRes.ok && !overUpdRes.ok
}

test "regression: at most two dynamic table size updates per block, only before the first field" {
    var dynTable: HPACKDynamicTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
    var dynSizes = Span<u32>(capacity: 16)
    var dynMeta = Span<u32>(capacity: 64)
    var dynBytes = Span<u8>(capacity: 1024)
    var headerMeta = Span<u32>(capacity: 80)
    var arena = Span<u8>(capacity: 512)
    var two = Span<u8>(capacity: 8)
    two[0] = 0x20
    two[1] = 0x3F
    two[2] = 0x01
    two[3] = 0x82
    var three = Span<u8>(capacity: 8)
    three[0] = 0x20
    three[1] = 0x21
    three[2] = 0x22
    three[3] = 0x82
    var late = Span<u8>(capacity: 8)
    late[0] = 0x82
    late[1] = 0x20
    let ok2: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(two, HPACKDecodeLimits(wireLength: 4, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0), inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    let bad3: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(three, HPACKDecodeLimits(wireLength: 4, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0), inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    let badLate: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(late, HPACKDecodeLimits(wireLength: 2, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0), inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout headerMeta, inout arena)
    ok2.ok && ok2.headerCount == 1 && !bad3.ok && !badLate.ok
}
