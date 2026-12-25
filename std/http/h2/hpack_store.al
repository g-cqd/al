/// RFC 7541 Dynamic Table Arena & String/Field Helpers (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var wire = Span<u8>(stack: 4)
/// wire[0] = 2
/// wire[1] = 'o'
/// wire[2] = 'k'
/// var out = Span<u8>(stack: 16)
/// let r: HPACKStringResult = HPACKStore.decodeString(wire, at: 0, limit: 3, &out, at: 0)
/// expect(r.ok && r.written == 2 && out[0] == 'o' && out[1] == 'k')
/// ```
proven mod al.std.http.h2.hpack_store

use al.std.collections.ring
use al.std.http.h2.hpack
use al.std.http.h2.hpack_huffman
use al.std.http.h2.hpack_static

/// Result of decoding an RFC 7541 §5.2 string literal.
pub struct HPACKStringResult: Sendable {
    /// `true` when the HPACK string literal decoded cleanly.
    pub let ok: bool
    /// Number of wire bytes consumed from the input buffer.
    pub let consumed: usize
    /// Number of decoded octets written into the output arena.
    pub let written: usize
}

/// Zero-allocation RFC 7541 dynamic table backing store + string literal decoder (`proven`).
pub struct HPACKStore: Sendable {
    private static fun copyRange(
        _ src: Span<u8>,
        from srcOffset: usize,
        length: usize,
        dst: inout Span<u8>,
        at dstOffset: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcOffset <= 1_000_000 && length <= 65_536 && srcOffset + length <= src.count
        requires dstOffset <= 1_000_000 && dstOffset <= dst.count
    } {
        if length > (dst.count -% dstOffset) {
            return false
        }
        for i in 0..length {
            dst[dstOffset +% i] = src[srcOffset +% i]
        }
        true
    }

    /// Decodes an RFC 7541 §5.2 string literal (raw or Huffman) from `wire[offset..limit)` into `arena[arenaOffset..)`.
    pub static fun decodeString(
        _ wire: Span<u8>,
        at offset: usize,
        limit: usize,
        arena: inout Span<u8>,
        at arenaOffset: usize
    ) -> HPACKStringResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && limit <= 1_000_000 && offset <= limit && limit <= wire.count
        requires arenaOffset <= 1_000_000 && arenaOffset <= arena.count
    } {
        if offset >= limit {
            return HPACKStringResult(ok: false, consumed: 0, written: 0)
        }
        let isHuffman: bool = (wire[offset] & 0x80) != 0
        let lenRes: HPACKIntegerResult = HPACK.decodeInteger(wire, at: offset, limit: limit, prefixBits: 7)
        if !lenRes.ok {
            return HPACKStringResult(ok: false, consumed: 0, written: 0)
        }
        let strLen = lenRes.value as usize
        let dataStart: usize = offset +% lenRes.consumed
        if strLen > 65_536 || dataStart > limit || strLen > (limit -% dataStart) {
            return HPACKStringResult(ok: false, consumed: 0, written: 0)
        }
        let totalConsumed: usize = lenRes.consumed +% strLen
        if isHuffman {
            let hRes: HPACKHuffmanResult = HPACKHuffman.decode(wire, at: dataStart, length: strLen, &arena, at: arenaOffset)
            return hRes.ok
            ? HPACKStringResult(ok: true, consumed: totalConsumed, written: hRes.written)
            : HPACKStringResult(ok: false, consumed: 0, written: 0)
        }
        if strLen > (arena.count -% arenaOffset) {
            return HPACKStringResult(ok: false, consumed: 0, written: 0)
        }
        for i in 0..strLen {
            arena[arenaOffset +% i] = wire[dataStart +% i]
        }
        HPACKStringResult(ok: true, consumed: totalConsumed, written: strLen)
    }

    /// Writes table entry `idx` (`1..=61` static, `>= 62` dynamic) name or value into `arena[dstOff..)`.
    pub static fun writeTableField(
        _ idx: u32,
        wantValue: bool,
        _ dynTable: HPACKDynamicTable,
        _ dynMeta: Span<u32>,
        _ dynBytes: Span<u8>,
        arena: inout Span<u8>,
        at dstOff: usize
    ) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires idx >= 1 && dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires dstOff <= 1_000_000 && dstOff <= arena.count
    } {
        if idx <= 61 {
            return wantValue
            ? HPACKStaticTable.writeValue(idx, &arena, at: dstOff)
            : HPACKStaticTable.writeName(idx, &arena, at: dstOff)
        }
        let dynOffset = (idx -% 62) as usize
        if dynOffset >= (dynTable.tail -% dynTable.head) {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        let slot: usize = RingMath.slot((dynTable.tail -% 1) -% dynOffset, capacity: dynTable.capacity)
        let mBase: usize = slot * 4
        let dOff = (wantValue ? dynMeta[mBase + 2] : dynMeta[mBase]) as usize
        let dLen = (wantValue ? dynMeta[mBase + 3] : dynMeta[mBase + 1]) as usize
        if dOff > 1_000_000 || dLen > 65_536 || dOff +% dLen > dynBytes.count {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        let ok: bool = HPACKStore.copyRange(dynBytes, from: dOff, length: dLen, &arena, at: dstOff)
        HPACKHuffmanResult(ok: ok, written: ok ? dLen : 0)
    }

    private static fun evictOverlapping(
        dynTable: inout HPACKDynamicTable,
        _ dynSizes: Span<u32>,
        _ dynMeta: Span<u32>,
        writeOff: usize,
        writeEnd: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= dynSizes.count && dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity
    } {
        let cap: usize = dynTable.capacity
        let liveBefore: usize = dynTable.tail > dynTable.head ? ((dynTable.tail -% dynTable.head) -% 1) : 0
        // Pass 1: find the newest live entry whose backing bytes overlap `[writeOff, writeEnd)`.
        // HPACK eviction MUST be strictly FIFO from `head` so no gaps or overwritten bytes can ever survive wrap-around.
        var evictCount: usize = 0
        for step in 0..liveBefore {
            let hSlot: usize = RingMath.slot(dynTable.head +% step, capacity: cap)
            let hmBase: usize = hSlot * 4
            let hStart = dynMeta[hmBase] as usize
            let hEnd: usize = hStart +% (dynMeta[hmBase + 1] as usize) +% (dynMeta[hmBase + 3] as usize)
            if hEnd > writeOff && hStart < writeEnd {
                evictCount = step +% 1
            }
        }
        // Pass 2: evict `evictCount` entries strictly in FIFO order from `dynTable.head`.
        for _ in 0..evictCount {
            if dynTable.head >= dynTable.tail -% 1 {
                break
            }
            let hSlot: usize = RingMath.slot(dynTable.head, capacity: cap)
            let oldSz: u32 = dynSizes[hSlot]
            dynTable.usedBytes = oldSz <= dynTable.usedBytes ? (dynTable.usedBytes -% oldSz) : 0
            dynTable.head = dynTable.head +% 1
        }
    }

    /// Returns `true` iff `dynBytes` is large enough to hold the entire active dynamic table without circular overlap eviction.
    /// When `dynBytes.count >= dynTable.maximumBytes` (and every live entry is stored sequentially in `[0..dynBytes.count)`),
    /// wrap-around can never overwrite an entry that RFC 7541 still considers live.
    private static fun hasContiguousRingSpace(
        _ dynTable: HPACKDynamicTable, _ dynMeta: Span<u32>, _ dynBytes: Span<u8>, writeOff: usize, writeEnd: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity
    } {
        let cap: usize = dynTable.capacity
        let liveBefore: usize = dynTable.tail > dynTable.head ? ((dynTable.tail -% dynTable.head) -% 1) : 0
        for step in 0..liveBefore {
            let hSlot: usize = RingMath.slot(dynTable.head +% step, capacity: cap)
            let hmBase: usize = hSlot * 4
            let hStart = dynMeta[hmBase] as usize
            let hEnd: usize = hStart +% (dynMeta[hmBase + 1] as usize) +% (dynMeta[hmBase + 3] as usize)
            if hEnd > writeOff && hStart < writeEnd {
                return false
            }
        }
        writeEnd <= dynBytes.count
    }

    /// Compacts live dynamic table backing bytes down to offset `0` (preserving exact RFC 7541 FIFO order
    /// without evicting ANY live entry!) whenever `dynBytes.count >= dynTable.maximumBytes` and wrap-around
    /// would collide with a live entry. Returns the compacted write cursor.
    private static fun compactBackingBytes(
        _ dynTable: HPACKDynamicTable,
        dynMeta: inout Span<u32>,
        dynBytes: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity
        requires dynBytes.count <= 1_048_576
        ensures result <= dynBytes.count
    } {
        let cap: usize = dynTable.capacity
        let liveBefore: usize = dynTable.tail > dynTable.head ? ((dynTable.tail -% dynTable.head) -% 1) : 0
        var cursor: usize = 0
        for step in 0..liveBefore invariant cursor <= dynBytes.count {
            let hSlot: usize = RingMath.slot(dynTable.head +% step, capacity: cap)
            let hmBase: usize = hSlot * 4
            let oldStart = dynMeta[hmBase] as usize
            let nLen = dynMeta[hmBase + 1] as usize
            let vLen = dynMeta[hmBase + 3] as usize
            let entryLen: usize = nLen +% vLen
            if oldStart <= dynBytes.count && entryLen <= dynBytes.count -% oldStart && entryLen <= dynBytes.count -% cursor {
                if cursor < oldStart {
                    for k in 0..entryLen {
                        dynBytes[cursor +% k] = dynBytes[oldStart +% k]
                    }
                }
                dynMeta[hmBase] = cursor as u32
                dynMeta[hmBase + 2] = (cursor +% nLen) as u32
                cursor = cursor +% entryLen
            }
        }
        cursor
    }

    /// Inserts `(name, value)` into the dynamic table ring; compacts backing bytes in-place instead of
    /// silently evicting live RFC 7541 entries when `dynBytes.count >= dynTable.maximumBytes`.
    pub static fun insertDynamicEntry(
        dynTable: inout HPACKDynamicTable,
        dynSizes: inout Span<u32>,
        dynMeta: inout Span<u32>,
        dynBytes: inout Span<u8>,
        dynByteCursor: usize,
        arena: Span<u8>,
        nameOffset: usize,
        nameLength: usize,
        valueOffset: usize,
        valueLength: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires dynTable.capacity > 0 && (dynTable.capacity & (dynTable.capacity -% 1)) == 0
        requires dynTable.capacity <= dynSizes.count && dynTable.capacity <= 4096 && dynTable.capacity * 4 <= dynMeta.count
        requires (dynTable.tail -% dynTable.head) <= dynTable.capacity && dynTable.usedBytes <= dynTable.maximumBytes
        requires dynTable.maximumBytes <= 1_048_576 && dynBytes.count <= 1_048_576 && dynByteCursor <= dynBytes.count
        requires nameOffset <= 1_000_000 && nameLength <= 65_536 && nameOffset + nameLength <= arena.count
        requires valueOffset <= 1_000_000 && valueLength <= 65_536 && valueOffset + valueLength <= arena.count
    } {
        let totalLen: usize = nameLength +% valueLength
        if totalLen > dynBytes.count {
            dynTable.head = dynTable.tail
            dynTable.usedBytes = 0
            return 0
        }
        let slotBefore: usize = RingMath.slot(dynTable.tail, capacity: dynTable.capacity)
        if !dynTable.insert(&dynSizes, entrySize: (nameLength as u32) +% (valueLength as u32) +% 32) {
            return 0
        }
        var writeOff: usize = dynByteCursor > (dynBytes.count -% totalLen) ? 0 : dynByteCursor
        var writeEnd: usize = writeOff +% totalLen
        if !HPACKStore.hasContiguousRingSpace(dynTable, dynMeta, dynBytes, writeOff: writeOff, writeEnd: writeEnd) {
            let compacted: usize = HPACKStore.compactBackingBytes(dynTable, &dynMeta, &dynBytes)
            if totalLen <= dynBytes.count -% compacted {
                writeOff = compacted
                writeEnd = writeOff +% totalLen
            } else {
                writeOff = 0
                writeEnd = totalLen
                HPACKStore.evictOverlapping(&dynTable, dynSizes, dynMeta, writeOff: writeOff, writeEnd: writeEnd)
            }
        }
        for i in 0..nameLength {
            dynBytes[writeOff +% i] = arena[nameOffset +% i]
        }
        let valOff: usize = writeOff +% nameLength
        for j in 0..valueLength {
            dynBytes[valOff +% j] = arena[valueOffset +% j]
        }
        let mBase: usize = slotBefore * 4
        dynMeta[mBase] = writeOff as u32
        dynMeta[mBase + 1] = nameLength as u32
        dynMeta[mBase + 2] = valOff as u32
        dynMeta[mBase + 3] = valueLength as u32
        writeEnd
    }
}

test "HPACKStore inserts dynamic entry, wraps without evicting live RFC 7541 entries & reads back cleanly" {
    var tbl = HPACKDynamicTable(capacity: 8, maximumBytes: 512)
    var sizes = Span<u32>(capacity: 8)
    var meta = Span<u32>(capacity: 32)
    var bytes = Span<u8>(capacity: 512)
    var arena = Span<u8>(capacity: 64)
    let src: Span<u8> = "x-keyhello"
    for i in 0..src.count {
        arena[i] = src[i]
    }
    let nextCur: usize = HPACKStore.insertDynamicEntry(
        &tbl, &sizes, &meta, &bytes, dynByteCursor: 0,
        arena: arena, nameOffset: 0, nameLength: 5, valueOffset: 5, valueLength: 5
    )
    var out = Span<u8>(capacity: 32)
    let nr: HPACKHuffmanResult = HPACKStore.writeTableField(62, wantValue: false, tbl, meta, bytes, &out, at: 0)
    let vr: HPACKHuffmanResult = HPACKStore.writeTableField(62, wantValue: true, tbl, meta, bytes, &out, at: 8)
    expect(nextCur == 10 && nr.ok && nr.written == 5 && vr.ok && vr.written == 5 && out[0] == 'x' && out[8] == 'h')

    // Regression: when dynBytes.count >= maximumBytes, wrapping across the end of dynBytes MUST compact,
    // NOT evict entries that RFC 7541 still considers live!
    var tblW = HPACKDynamicTable(capacity: 16, maximumBytes: 256)
    var sizesW = Span<u32>(capacity: 16)
    var metaW = Span<u32>(capacity: 64)
    var bytesW = Span<u8>(capacity: 256)
    var curW: usize = 0
    for _ in 0..40 {
        curW = HPACKStore.insertDynamicEntry(
            &tblW, &sizesW, &metaW, &bytesW, dynByteCursor: curW,
            arena: arena, nameOffset: 0, nameLength: 5, valueOffset: 5, valueLength: 5
        )
    }
    // Each entry costs 5 + 5 + 32 = 42 bytes -> floor(256 / 42) = 6 live entries MUST all remain valid!
    expect((tblW.tail -% tblW.head) == 6 && tblW.usedBytes == 252)
    let oldest: HPACKHuffmanResult = HPACKStore.writeTableField(67, wantValue: true, tblW, metaW, bytesW, &out, at: 0)
    expect(oldest.ok && oldest.written == 5 && out[0] == 'h' && out[4] == 'o')
}
