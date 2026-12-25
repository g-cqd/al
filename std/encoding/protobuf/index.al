/// Single-pass index of a protobuf message: every top-level field becomes one 4-word entry; a group's extent is found (and its
/// nesting and end-group tags validated) iteratively with an explicit stack bounded by `maxDepth`, so hostile input cannot
/// overflow the call stack.
///
/// ```al
/// let msg: Span<u8> = [0x08, 0x96, 0x01]
/// var entries = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 8)
/// let r: u64 = ProtoIndex.index(msg, start: 0, end: msg.count, &entries, &stk, maxDepth: 4)
/// expect((r >> 32) == 0 && (r & 0xFFFF_FFFF) == 1)
/// ```
proven mod al.std.encoding.protobuf.index

use al.std.core.endian
use al.std.encoding.protobuf.wire

/// Decoded single field step produced while indexing a protobuf message.
private struct ProtoFieldStep: Sendable {
    let status: u32
    let nextPosition: usize
    let value: u64
    let payloadFrom: u64
    let payloadTo: u64
}

/// Layout of one index entry (4 `u64` words): `[number | wireType << 32, value, payloadStart, payloadEnd]`.
/// `value` is the varint, `fixed32` or `fixed64` value; length-delimited and group fields carry the payload range
/// (a group's range excludes its end-group tag), and scalar types carry the empty range `0..0`.
pub struct ProtoIndex: Sendable {
    /// Words per entry.
    pub static let entryWords: usize = 4

    /// Skips one non-group field body of `wireType` at `position`; returns the position after it, or `end + 1` on truncation/overrun.
    private static fun skipBody(_ buf: Span<u8>, wireType: u8, at position: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= position && result <= limit + 1
    } {
        if wireType == WireType.varint {
            let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
            return n == 0 ? limit + 1 : position + n
        }
        if wireType == WireType.fixed64 {
            return position + 8 <= limit ? position + 8 : limit + 1
        }
        if wireType == WireType.fixed32 {
            return position + 4 <= limit ? position + 4 : limit + 1
        }
        let span: u64 = ProtoWire.payloadSpan(buf, at: position, end: limit)
        if (span >> 32) > (position as u64) {
            return (span & 0xFFFF_FFFF) as usize
        }
        limit + 1
    }

    /// Processes one tag inside `groupExtent`, updating `openBuf[0]` and returning `(status << 32) | offset`.
    /// When `openBuf[0]` reaches `0`, the group is closed and `offset` is the closing end-group tag offset.
    private static fun stepGroupTag(
        _ buf: Span<u8>,
        at tagOffset: usize,
        end limit: usize,
        room: usize,
        stack: inout Span<u32>,
        openBuf: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires tagOffset <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires room <= stack.count && openBuf.count >= 1
    } {
        let packed: u64 = ProtoWire.readTagPacked(buf, at: tagOffset, end: limit)
        let tagStatus = (packed >> 48) as u32
        if tagStatus != WireStatus.ok {
            return ((tagStatus as u64) << 32) | (tagOffset as u64)
        }
        let tagNumber = (packed & 0xFFFF_FFFF) as u32
        let tagWire = ((packed >> 32) & 0xFF) as u8
        let bodyPos: usize = tagOffset + (((packed >> 40) & 0xFF) as usize)
        let open: usize = openBuf[0]
        if open == 0 || open > room {
            return ((WireStatus.truncated as u64) << 32) | (tagOffset as u64)
        }
        if tagWire == WireType.startGroup {
            if open >= room {
                return ((WireStatus.depthExceeded as u64) << 32) | (tagOffset as u64)
            }
            stack[open] = tagNumber
            openBuf[0] = open + 1
            return ((WireStatus.ok as u64) << 32) | (bodyPos as u64)
        }
        if tagWire == WireType.endGroup {
            if stack[open - 1] != tagNumber {
                return ((WireStatus.endGroupMismatch as u64) << 32) | (tagOffset as u64)
            }
            openBuf[0] = open - 1
            return ((WireStatus.ok as u64) << 32) | (open == 1 ? (tagOffset as u64) : (bodyPos as u64))
        }
        let next: usize = ProtoIndex.skipBody(buf, wireType: tagWire, at: bodyPos, end: limit)
        if next > limit {
            return ((WireStatus.truncated as u64) << 32) | (tagOffset as u64)
        }
        ((WireStatus.ok as u64) << 32) | (next as u64)
    }

    /// Finds the end of the group opened with field `opened` whose body starts at `start`. Returns `(status << 32) | endTagOffset`
    /// (the offset of the closing end-group tag); `status` is `WireStatus.ok` or the failure. `stack` holds the open group numbers
    /// and must have `maxDepth` words; `depth` is the nesting already open around this message (0 at top level).
    private static fun groupExtent(
        _ buf: Span<u8>,
        opened: u32,
        start: usize,
        end limit: usize,
        depth: usize,
        maxDepth: usize,
        stack: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires stack.count >= maxDepth && maxDepth <= 1_000_000 && depth <= maxDepth
    } {
        if depth >= maxDepth {
            return ((WireStatus.depthExceeded as u64) << 32) | (start as u64)
        }
        let room: usize = maxDepth - depth
        var openBuf = Span<usize>(stack: 1)
        openBuf[0] = 1
        stack[0] = opened
        var position: usize = start
        for _ in 0..(limit - start) + 2 invariant position >= start && position <= limit {
            let res: u64 = ProtoIndex.stepGroupTag(buf, at: position, end: limit, room: room, &stack, &openBuf)
            let st = (res >> 32) as u32
            let off = (res & 0xFFFF_FFFF) as usize
            if st != WireStatus.ok || openBuf[0] == 0 {
                return res
            }
            if off >= limit {
                return ((WireStatus.truncated as u64) << 32) | (off as u64)
            }
            position = off
        }
        ((WireStatus.truncated as u64) << 32) | (position as u64)
    }

    /// Reads one group field body and advances past its closing end-group tag.
    private static fun readGroupField(
        _ buf: Span<u8>,
        tagNumber: u32,
        at position: usize,
        end limit: usize,
        stack: inout Span<u32>,
        maxDepth: usize
    ) -> ProtoFieldStep
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires stack.count >= maxDepth && maxDepth <= 1_000_000
    } {
        let extent: u64 = ProtoIndex.groupExtent(buf, opened: tagNumber, start: position, end: limit, depth: 0, maxDepth: maxDepth, &stack)
        let status = (extent >> 32) as u32
        if status != WireStatus.ok {
            return ProtoFieldStep(status: status, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
        }
        let endTag = (extent & 0xFFFF_FFFF) as usize
        if endTag < position || endTag > limit {
            return ProtoFieldStep(status: WireStatus.truncated, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
        }
        let closing: u64 = ProtoWire.readTagPacked(buf, at: endTag, end: limit)
        if (closing >> 48) != 0 {
            return ProtoFieldStep(status: WireStatus.truncated, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
        }
        let nextPos: usize = endTag + (((closing >> 40) & 0xFF) as usize)
        ProtoFieldStep(status: WireStatus.ok, nextPosition: nextPos, value: 0, payloadFrom: position as u64, payloadTo: endTag as u64)
    }

    /// Reads one non-group field body (`varint`, `fixed64`, `fixed32`, or length-delimited).
    @inline(always)
    private static fun readBodyField(
        _ buf: Span<u8>,
        tagWire: u8,
        at position: usize,
        end limit: usize
    ) -> ProtoFieldStep
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        if tagWire == WireType.varint {
            let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
            if n == 0 {
                let st: u32 = ProtoWire.readVarint(buf, at: position, end: limit).status
                return ProtoFieldStep(status: st, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
            }
            let v: u64 = ProtoWire.varintValue(buf, at: position, length: n)
            return ProtoFieldStep(status: WireStatus.ok, nextPosition: position + n, value: v, payloadFrom: 0, payloadTo: 0)
        }
        if tagWire == WireType.fixed64 {
            if position + 8 > limit {
                return ProtoFieldStep(status: WireStatus.truncated, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
            }
            return ProtoFieldStep(status: WireStatus.ok, nextPosition: position + 8, value: Endian.loadLE64(buf, at: position), payloadFrom: 0, payloadTo: 0)
        }
        if tagWire == WireType.fixed32 {
            if position + 4 > limit {
                return ProtoFieldStep(status: WireStatus.truncated, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
            }
            return ProtoFieldStep(status: WireStatus.ok, nextPosition: position + 4, value: Endian.loadLE32(buf, at: position) as u64, payloadFrom: 0, payloadTo: 0)
        }
        let span: u64 = ProtoWire.payloadSpan(buf, at: position, end: limit)
        if (span >> 32) <= (position as u64) {
            return ProtoFieldStep(status: WireStatus.lengthOutOfBounds, nextPosition: position, value: 0, payloadFrom: 0, payloadTo: 0)
        }
        ProtoFieldStep(status: WireStatus.ok, nextPosition: (span & 0xFFFF_FFFF) as usize, value: 0, payloadFrom: span >> 32, payloadTo: span & 0xFFFF_FFFF)
    }

    /// Indexes one field at `position` into `entries[base..base+4)`.
    /// Returns `(status << 32) | nextPosition`.
    @inline(always)
    private static fun indexOneField(
        _ buf: Span<u8>,
        at position: usize,
        end limit: usize,
        base: usize,
        entries: inout Span<u64>,
        stack: inout Span<u32>,
        maxDepth: usize
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires base <= entries.count && entries.count <= 1_000_000_000
        requires stack.count >= maxDepth && maxDepth <= 1_000_000
    } {
        let packed: u64 = ProtoWire.readTagPacked(buf, at: position, end: limit)
        let tagStatus = (packed >> 48) as u32
        if tagStatus != WireStatus.ok {
            return (tagStatus as u64) << 32
        }
        let tagNumber = (packed & 0xFFFF_FFFF) as u32
        let tagWire = ((packed >> 32) & 0xFF) as u8
        let bodyPos: usize = position + (((packed >> 40) & 0xFF) as usize)
        if tagWire == WireType.endGroup {
            return (WireStatus.unexpectedEndGroup as u64) << 32
        }
        let step: ProtoFieldStep = tagWire == WireType.startGroup
            ? ProtoIndex.readGroupField(buf, tagNumber: tagNumber, at: bodyPos, end: limit, &stack, maxDepth: maxDepth)
            : ProtoIndex.readBodyField(buf, tagWire: tagWire, at: bodyPos, end: limit)
        if step.status != WireStatus.ok {
            return (step.status as u64) << 32
        }
        if step.nextPosition <= position || step.nextPosition > limit {
            return (WireStatus.truncated as u64) << 32
        }
        if base + 4 > entries.count {
            return (WireStatus.indexFull as u64) << 32
        }
        entries[base] = (tagNumber as u64) | ((tagWire as u64) << 32)
        entries[base + 1] = step.value
        entries[base + 2] = step.payloadFrom
        entries[base + 3] = step.payloadTo
        ((WireStatus.ok as u64) << 32) | (step.nextPosition as u64)
    }

    /// Indexes `buf[start..end)` as one message into `entries` (4 words per field, in wire order, repeated fields repeated).
    /// Returns `(status << 32) | entryCount`. Refuses malformed varints/tags, unterminated or mismatched groups, groups nested deeper than
    /// `maxDepth`, a stray end-group tag, and input with more fields than `entries.count / 4`.
    pub static fun index(
        _ buf: Span<u8>,
        start: usize,
        end limit: usize,
        entries: inout Span<u64>,
        stack: inout Span<u32>,
        maxDepth: usize
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && entries.count <= 1_000_000_000
        requires stack.count >= maxDepth && maxDepth <= 1_000_000
    } {
        var position: usize = start
        var count: usize = 0
        var base: usize = 0
        for k in 0..(limit - start) + 1 invariant position >= start && position <= limit && base <= entries.count && count <= k {
            if position >= limit {
                return ((WireStatus.ok as u64) << 32) | (count as u64)
            }
            let res: u64 = ProtoIndex.indexOneField(
                buf, at: position, end: limit, base: base, &entries, &stack, maxDepth: maxDepth
            )
            let st = (res >> 32) as u32
            if st != WireStatus.ok {
                return ((st as u64) << 32) | (count as u64)
            }
            position = (res & 0xFFFF_FFFF) as usize
            count += 1
            base += 4
        }
        ((WireStatus.ok as u64) << 32) | (count as u64)
    }
}

test "ProtoIndex indexes every wire type, repeated fields and a group, in wire order" {
    // 1: varint 150 | 2: "testing" | 3: fixed32 | 4: fixed64 | 5: group{1: varint 1} | 1: varint 1 (repeated)
    let msg: Span<u8> = [0x08, 0x96, 0x01, 0x12, 0x07, 0x74, 0x65, 0x73, 0x74, 0x69, 0x6E, 0x67, 0x1D, 0x01, 0x02, 0x03, 0x04,
        0x21, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x2B, 0x08, 0x01, 0x2C, 0x08, 0x01]
    var entries = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 8)
    let r: u64 = ProtoIndex.index(msg, start: 0, end: msg.count, &entries, &stack, maxDepth: 4)
    var ok: bool = (r >> 32) == 0 && (r & 0xFFFF_FFFF) == 6
    ok = ok && (entries[0] & 0xFFFF_FFFF) == 1 && (entries[0] >> 32) == 0 && entries[1] == 150
    ok = ok && (entries[4] & 0xFFFF_FFFF) == 2 && (entries[4] >> 32) == 2 && entries[6] == 5 && entries[7] == 12
    ok = ok && (entries[8] & 0xFFFF_FFFF) == 3 && (entries[8] >> 32) == 5 && entries[9] == 0x0403_0201
    ok = ok && (entries[12] & 0xFFFF_FFFF) == 4 && (entries[12] >> 32) == 1 && entries[13] == 0x0807_0605_0403_0201
    ok = ok && (entries[16] & 0xFFFF_FFFF) == 5 && (entries[16] >> 32) == 3 && entries[18] == 27 && entries[19] == 29
    expect(ok)
    expect((entries[20] & 0xFFFF_FFFF) == 1)
    expect(entries[21] == 1)
}

test "ProtoIndex refuses stray/mismatched/unterminated groups, overrunning lengths, bad tags and depth beyond the limit" {
    var entries = Span<u64>(stack: 16)
    var stack = Span<u32>(stack: 8)
    let strayEnd: Span<u8> = [0x0C]
    let mismatch: Span<u8> = [0x0B, 0x14]
    let unterminated: Span<u8> = [0x0B, 0x10, 0x01]
    let overrun: Span<u8> = [0x0A, 0x05, 0x61, 0x62]
    let tagZero: Span<u8> = [0x00, 0x01]
    let wire6: Span<u8> = [0x0E, 0x00]
    let truncatedFixed: Span<u8> = [0x0D, 0x01, 0x02]
    let nested: Span<u8> = [0x0B, 0x13, 0x1B, 0x1C, 0x14, 0x0C]
    var ok: bool = (ProtoIndex.index(strayEnd, start: 0, end: 1, &entries, &stack, maxDepth: 4) >> 32) == WireStatus.unexpectedEndGroup as u64
    ok = ok && (ProtoIndex.index(mismatch, start: 0, end: 2, &entries, &stack, maxDepth: 4) >> 32) != 0
    ok = ok && (ProtoIndex.index(unterminated, start: 0, end: 3, &entries, &stack, maxDepth: 4) >> 32) != 0
    ok = ok && (ProtoIndex.index(overrun, start: 0, end: 4, &entries, &stack, maxDepth: 4) >> 32) == WireStatus.lengthOutOfBounds as u64
    ok = ok && (ProtoIndex.index(tagZero, start: 0, end: 2, &entries, &stack, maxDepth: 4) >> 32) == WireStatus.invalidTag as u64
    ok = ok && (ProtoIndex.index(wire6, start: 0, end: 2, &entries, &stack, maxDepth: 4) >> 32) == WireStatus.invalidWireType as u64
    ok = ok && (ProtoIndex.index(truncatedFixed, start: 0, end: 3, &entries, &stack, maxDepth: 4) >> 32) == WireStatus.truncated as u64
    // groups 1 > 2 > 3 nest three deep: allowed at maxDepth 3, refused at 2
    ok = ok && (ProtoIndex.index(nested, start: 0, end: 6, &entries, &stack, maxDepth: 3) >> 32) == 0
    expect(ok)
    expect(
        (ProtoIndex.index(nested, start: 0, end: 6, &entries, &stack, maxDepth: 2) >> 32) == WireStatus.depthExceeded as u64
    )
}
