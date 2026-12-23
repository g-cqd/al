/// Typed access to the fields of an indexed protobuf message: a singular field is its LAST occurrence (proto3 merge rule), a packed
/// repeated field is decoded from its length-delimited payload into caller storage. Port of `ProtoMessageView.last` and
/// `WireReader.readPackedVarints`/`readPackedLittleEndian`; widths follow the reference implementations (a plain `int32` keeps the
/// low 32 bits, a `sint32` zig-zag decodes the low 32 bits).
///
/// ```al
/// let words: Span<u8> = [1, 0, 0, 0, 2, 0, 0, 0]
/// var out = Span<u64>(stack: 4)
/// let r: u64 = ProtoFields.readPackedWords(words, start: 0, end: 8, width: 4, &out)
/// expect((r >> 32) == 0 && (r & 0xFFFF_FFFF) == 2 && out[0] == 1 && out[1] == 2)
/// ```
proven mod al.std.encoding.protobuf.fields

use al.std.core.endian
use al.std.encoding.protobuf.index
use al.std.encoding.protobuf.wire

/// Field lookup and packed-run decoding over `ProtoIndex` entries.
pub struct ProtoFields: Sendable {
    /// Returned by ``last`` when the field does not occur.
    pub static let none: usize = 0xFFFF_FFFF

    /// Index of the last entry whose field number is `number` (any wire type), or ``none``.
    pub static fun last(_ entries: Span<u64>, count: usize, number: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= 100_000_000 && count * 4 <= entries.count && entries.count <= 400_000_000
        ensures result == 4_294_967_295 || result < count
    } {
        var found: usize = ProtoFields.none
        for i in 0..count invariant found == 4_294_967_295 || found < count {
            if (entries[i * 4] & 0xFFFF_FFFF) == (number as u64) {
                found = i
            }
        }
        found
    }

    /// Wire type (0...5) of entry `index`.
    pub static fun wireType(_ entries: Span<u64>, index: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires index <= 100_000_000 && index * 4 + 4 <= entries.count
        ensures result <= 255
    } {
        (entries[index * 4] >> 32) as u8
    }

    /// Payload start offset of entry `index` (length-delimited and group fields).
    pub static fun payloadStart(_ entries: Span<u64>, index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index <= 100_000_000 && index * 4 + 4 <= entries.count
    } {
        entries[index * 4 + 2] as usize
    }

    /// Payload end offset (exclusive) of entry `index`.
    pub static fun payloadEnd(_ entries: Span<u64>, index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index <= 100_000_000 && index * 4 + 4 <= entries.count
    } {
        entries[index * 4 + 3] as usize
    }

    /// Decodes the packed varints in `buf[start..end)` into `out` as raw `u64` values. Returns `(status << 32) | count`: `WireStatus.ok`,
    /// `truncated`/`malformedVarint` for a bad element (the first bad one stops the run), or `indexFull` when `out` is too small.
    pub static fun readPackedVarints(_ buf: Span<u8>, start: usize, end limit: usize, out: inout Span<u64>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures (result & 0xFFFF_FFFF) <= (out.count as u64)
    } {
        var position: usize = start
        var count: usize = 0
        for _ in 0..(limit - start) + 1 invariant position >= start && position <= limit && count <= out.count {
            if position >= limit {
                return (count as u64)
            }
            let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
            if n == 0 {
                let status: u32 = ProtoWire.readVarint(buf, at: position, end: limit).status
                return ((status as u64) << 32) | (count as u64)
            }
            if count >= out.count {
                return ((WireStatus.indexFull as u64) << 32) | (count as u64)
            }
            out[count] = ProtoWire.varintValue(buf, at: position, length: n)
            count += 1
            position += n
        }
        (count as u64)
    }

    /// Decodes the packed little-endian words of `width` (4 or 8) bytes in `buf[start..end)` into `out` (zero-extended). A payload that is
    /// not a whole number of words is `WireStatus.truncated` (as the reference implementation reports it).
    pub static fun readPackedWords(_ buf: Span<u8>, start: usize, end limit: usize, width: usize, out: inout Span<u64>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000 && (width == 4 || width == 8)
        ensures (result & 0xFFFF_FFFF) <= (out.count as u64)
    } {
        let bytes: usize = limit - start
        if bytes % width != 0 {
            return (WireStatus.truncated as u64) << 32
        }
        let words: usize = bytes / width
        if words > out.count {
            return (WireStatus.indexFull as u64) << 32
        }
        for i in 0..words invariant i <= out.count {
            let at: usize = start + i * width
            out[i] = width == 4 ? (Endian.loadLE32(buf, at: at) as u64) : Endian.loadLE64(buf, at: at)
        }
        (words as u64)
    }

    /// `int32`: the low 32 bits, sign-interpreted.
    pub static fun asInt32(_ raw: u64) -> i32
    spec { effects no_alloc, no_recursion } { ((raw & 0xFFFF_FFFF) as u32) as i32 }

    /// `sint32`: zig-zag decode of the low 32 bits.
    pub static fun asSint32(_ raw: u64) -> i32
    spec { effects no_alloc, no_recursion } { ProtoWire.unzigzag32((raw & 0xFFFF_FFFF) as u32) }

    /// `sint64`: zig-zag decode.
    pub static fun asSint64(_ raw: u64) -> i64
    spec { effects no_alloc, no_recursion } { ProtoWire.unzigzag64(raw) }
}

test "ProtoFields: last occurrence wins, wire type is reported, absent is none" {
    // 1: varint 5 | 2: packed [1,2,3] | 1: varint 9 | 3: fixed32
    let msg: Span<u8> = [0x08, 0x05, 0x12, 0x03, 0x01, 0x02, 0x03, 0x08, 0x09, 0x1D, 0x01, 0x00, 0x00, 0x00]
    var entries = Span<u64>(stack: 32)
    var stack = Span<u32>(stack: 8)
    let r: u64 = ProtoIndex.index(msg, start: 0, end: msg.count, &entries, &stack, maxDepth: 4)
    let count = (r & 0xFFFF_FFFF) as usize
    var ok: bool = (r >> 32) == 0 && count == 4
    let one: usize = ProtoFields.last(entries, count: count, number: 1)
    ok = ok && one == 2 && ProtoFields.wireType(entries, index: one) == 0 && entries[one * 4 + 1] == 9
    let two: usize = ProtoFields.last(entries, count: count, number: 2)
    ok = ok && two == 1 && ProtoFields.wireType(entries, index: two) == 2
    ok = ok && ProtoFields.last(entries, count: count, number: 77) == ProtoFields.none
    var out = Span<u64>(stack: 8)
    let packed: u64 = ProtoFields.readPackedVarints(msg, start: ProtoFields.payloadStart(entries, index: two), end: ProtoFields.payloadEnd(entries, index: two), &out)
    expect(ok)
    expect((packed >> 32) == 0)
    expect((packed & 0xFFFF_FFFF) == 3)
    expect(out[0] == 1)
    expect(out[1] == 2)
    expect(out[2] == 3)
}

test "ProtoFields packed decoding: truncated run, full output, int32/sint widths, fixed words" {
    var out = Span<u64>(stack: 4)
    let cut: Span<u8> = [0x01, 0x80]
    let run: u64 = ProtoFields.readPackedVarints(cut, start: 0, end: 2, &out)
    var ok: bool = (run >> 32) == WireStatus.truncated as u64 && (run & 0xFFFF_FFFF) == 1 && out[0] == 1
    let five: Span<u8> = [1, 2, 3, 4, 5]
    let full: u64 = ProtoFields.readPackedVarints(five, start: 0, end: 5, &out)
    ok = ok && (full >> 32) == WireStatus.indexFull as u64 && (full & 0xFFFF_FFFF) == 4
    ok = ok && ProtoFields.asInt32(0xFFFF_FFFF) == -1 && ProtoFields.asInt32(0x1_0000_0005) == 5 && ProtoFields.asInt32(0xFFFF_FFFF_FFFF_FFFF) == -1
    ok = ok && ProtoFields.asSint32(3) == -2 && ProtoFields.asSint32(0x1_0000_0002) == 1 && ProtoFields.asSint64(0xFFFF_FFFF_FFFF_FFFF) == -9_223_372_036_854_775_807 - 1
    let words: Span<u8> = [1, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF]
    let w: u64 = ProtoFields.readPackedWords(words, start: 0, end: 8, width: 4, &out)
    ok = ok && (w >> 32) == 0 && (w & 0xFFFF_FFFF) == 2 && out[0] == 1 && out[1] == 0xFFFF_FFFF
    let w8: u64 = ProtoFields.readPackedWords(words, start: 0, end: 8, width: 8, &out)
    ok = ok && (w8 & 0xFFFF_FFFF) == 1 && out[0] == 0xFFFF_FFFF_0000_0001
    expect(ok)
    expect((ProtoFields.readPackedWords(words, start: 0, end: 7, width: 4, &out) >> 32) == WireStatus.truncated as u64)
}
