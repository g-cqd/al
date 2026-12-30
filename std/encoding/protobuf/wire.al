/// Protocol Buffers wire format (proto2/proto3/editions): varints, zig-zag, tags, fixed-width values, length-delimited payloads, groups,
/// and a single-pass message index. Port of `AemiProtobufCore`'s `WireReader`/`WireWriter` (ADR-0003 varint rules) as `proven` code:
/// every read is bounds-contracted, no input traps, and every loop carries a decreasing `limit`.
///
/// ```al
/// expect(WireType.varint == 0 && WireType.fixed64 == 1 && WireType.lengthDelimited == 2)
/// ```
proven mod al.std.encoding.protobuf.wire

use al.std.core.endian
use al.std.intrinsics.simd

/// The six wire types (`tag & 7`); 6 and 7 are not valid.
pub struct WireType: Sendable {
    /// Variable-length base-128 integer wire type (`0`).
    pub static let varint: u8 = 0
    /// 64-bit little-endian fixed-width wire type (`1`).
    pub static let fixed64: u8 = 1
    /// Length-prefixed byte payload wire type (`2`).
    pub static let lengthDelimited: u8 = 2
    /// Legacy proto2 start-group marker wire type (`3`).
    pub static let startGroup: u8 = 3
    /// Legacy proto2 end-group marker wire type (`4`).
    pub static let endGroup: u8 = 4
    /// 32-bit little-endian fixed-width wire type (`5`).
    pub static let fixed32: u8 = 5
}

/// Outcome codes of the readers (`0` = ok). The numeric values are part of the differential-test contract.
pub struct WireStatus: Sendable {
    /// Operation succeeded (`0`).
    pub static let ok: u32 = 0
    /// Input ended before the field or varint completed (`1`).
    pub static let truncated: u32 = 1
    /// Varint exceeded 10 bytes or had an illegal 10th byte (`2`).
    pub static let malformedVarint: u32 = 2
    /// Tag decoded to field number 0 or exceeded 32 bits (`3`).
    pub static let invalidTag: u32 = 3
    /// Wire type was 6 or 7 (`4`).
    pub static let invalidWireType: u32 = 4
    /// Length-delimited payload exceeded remaining input (`5`).
    pub static let lengthOutOfBounds: u32 = 5
    /// Closing end-group tag number did not match the open group (`6`).
    pub static let endGroupMismatch: u32 = 6
    /// Encountered an end-group tag with no matching open group (`7`).
    pub static let unexpectedEndGroup: u32 = 7
    /// Group nesting exceeded caller-supplied `maxDepth` (`8`).
    pub static let depthExceeded: u32 = 8
    /// Caller-supplied entry buffer ran out of space (`9`).
    pub static let indexFull: u32 = 9
}

/// A varint read: `status` is `WireStatus.ok` or the reason, `consumed` the bytes taken.
pub struct VarintResult: Sendable {
    /// Decode status code (`WireStatus.ok` on success).
    pub let status: u32
    /// Decoded unsigned 64-bit varint value.
    pub let value: u64
    /// Number of input bytes consumed (`1..10`).
    pub let consumed: usize
}

/// A tag read: field number, wire type and the bytes the tag took.
pub struct TagResult: Sendable {
    /// Decode status code (`WireStatus.ok` on success).
    pub let status: u32
    /// Protobuf field number (`1..maximumFieldNumber`).
    pub let number: u32
    /// Three-bit wire type tag (`0..5`).
    pub let wireType: u8
    /// Number of input bytes consumed by the tag varint.
    pub let consumed: usize
}

/// A length-delimited payload located in the buffer: `[start, end)`; when not `ok` the range is empty at the field position.
pub struct PayloadRange: Sendable {
    /// `true` when the length-delimited payload fits cleanly within the buffer.
    pub let ok: bool
    /// Inclusive starting byte offset of the payload.
    pub let start: usize
    /// Exclusive ending byte offset of the payload.
    pub let end: usize
}

#assert(reflect.sizeOf(VarintResult) == 24)
#assert(reflect.sizeOf(TagResult) == 32)
#assert(reflect.sizeOf(PayloadRange) == 24)
#assert(reflect.hasField(TagResult, "wireType"))
#assert(reflect.isValueType(VarintResult))
#assert(reflect.isValueType(TagResult))
#assert(reflect.isValueType(PayloadRange))

/// Protobuf wire reader/writer primitives.
pub struct ProtoWire: Sendable {
    /// Largest legal field number (2^29 - 1).
    pub static let maximumFieldNumber: u32 = 536_870_911

    // MARK: Varints

    /// Bytes a varint needs for `value`: 1...10.
    pub static fun varintSize(_ value: u64) -> usize
    spec { effects no_alloc, no_recursion; ensures result >= 1 && result <= 10 } {
        var size: usize = 1
        if value >= 0x80 { size = 2 }
        if value >= 0x4000 { size = 3 }
        if value >= 0x20_0000 { size = 4 }
        if value >= 0x1000_0000 { size = 5 }
        if value >= 0x8_0000_0000 { size = 6 }
        if value >= 0x400_0000_0000 { size = 7 }
        if value >= 0x2_0000_0000_0000 { size = 8 }
        if value >= 0x100_0000_0000_0000 { size = 9 }
        if value >= 0x8000_0000_0000_0000 { size = 10 }
        size
    }

    /// Appends the minimal varint of `value` at `out[at..)`; returns the new cursor, or `at` unchanged if it does not fit.
    pub static fun putVarint(out: inout Span<u8>, at position: usize, _ value: u64) -> usize
    spec { effects no_alloc, no_recursion; requires position <= out.count && out.count <= 1_000_000_000; ensures result >= position && result <= out.count } {
        let size: usize = ProtoWire.varintSize(value)
        if position + size > out.count { return position }
        var rest: u64 = value
        for i in 0..size {
            let low = (rest & 0x7F) as u8
            rest >>= 7
            out[position + i] = (i + 1 < size) ? (low | 0x80) : low
        }
        position + size
    }

    /// Length in bytes of the varint at `buf[at..end)`: 1...10, or `0` if it is truncated or malformed (an eleventh byte, or a tenth byte
    /// above 1). Fast-paths single-byte varints (`< 0x80`); non-minimal encodings of up to ten bytes are accepted.
    @inline(always)
    pub static fun varintLength(_ buf: Span<u8>, at position: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result <= 10 && position + result <= limit
    } {
        if position < limit && buf[position] < 0x80 { return 1 }
        for i in 0..10 {
            if position + i >= limit { return 0 }
            let byte: u8 = buf[position + i]
            if i == 9 { return byte > 1 ? 0 : 10 }
            if byte < 0x80 { return i + 1 }
        }
        0
    }

    /// Value of the `length`-byte varint at `buf[at..)` (`length` as returned by `varintLength`).
    pub static fun varintValue(_ buf: Span<u8>, at position: usize, length n: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && n <= 10 && position + n <= buf.count && buf.count <= 1_000_000_000
    } {
        var value: u64 = 0
        for i in 0..n {
            let byte: u8 = buf[position + i]
            value = value | (((byte & 0x7F) as u64) << ((i * 7) as u64))
        }
        value
    }

    /// Reads a varint from `buf[at..end)` with 1-byte fast-path (`< 0x80`); `status` is `truncated` when input ended first, else `malformedVarint`.
    @inline(always)
    pub static fun readVarint(_ buf: Span<u8>, at position: usize, end limit: usize) -> VarintResult
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result.consumed <= 10 && position + result.consumed <= limit
    } {
        if position < limit && buf[position] < 0x80 {
            return VarintResult(status: WireStatus.ok, value: buf[position] as u64, consumed: 1)
        }
        let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
        if n == 0 {
            let reachedEnd: bool = position + 10 > limit
            return VarintResult(status: reachedEnd ? WireStatus.truncated : WireStatus.malformedVarint, value: 0, consumed: 0)
        }
        VarintResult(status: WireStatus.ok, value: ProtoWire.varintValue(buf, at: position, length: n), consumed: n)
    }

    /// Single-proxy `@target(simd)` 16B `Simd16<u8>` bulk payload copy (`putLengthDelimited` fast path).
    private @target(simd) static fun copyBytes(out: inout Span<u8>, at dstOff: usize, _ src: Span<u8>, length n: usize)
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && dstOff <= 1_000_000_000 && dstOff + n <= out.count
    } {
        var i: usize = 0
        while i + 16 <= n invariant i <= n limit n - i {
            Simd16<u8>.load(src, at: i).store(&out, at: dstOff + i)
            i += 16
        }
        while i < n invariant i <= n limit n - i {
            out[dstOff + i] = src[i]
            i += 1
        }
    }

    /// Single-proxy `@target(scalar)` fallback for `copyBytes`.
    private @target(scalar) static fun copyBytes(out: inout Span<u8>, at dstOff: usize, _ src: Span<u8>, length n: usize)
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && dstOff <= 1_000_000_000 && dstOff + n <= out.count
    } {
        for i in 0..n { out[dstOff + i] = src[i] }
    }

    /// Portable scalar packed-varint counter: counts terminated varints in `buf[start..limit)`, or `0` if empty or trailing byte is unterminated (`>= 0x80`).
    pub static fun countPackedVarintsScalar(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result <= limit - start
    } {
        if start == limit || buf[limit - 1] >= 0x80 { return 0 }
        var total: usize = 0
        var p: usize = start
        while p < limit invariant p >= start && p <= limit && total <= p - start limit limit - p {
            if buf[p] < 0x80 { total += 1 }
            p += 1
        }
        total
    }

    /// Single-proxy `@target(simd)` 16B `Simd16<u8>` packed-varint counter (`movemask` + `popcount32` over MSB continuation bits).
    pub @target(simd) static fun countPackedVarints(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result <= limit - start
    } {
        if start == limit || buf[limit - 1] >= 0x80 { return 0 }
        var p: usize = start
        var total: usize = 0
        let vAll = Simd16<u8>.splat(0xFF)
        while p + 16 <= limit invariant p >= start && p <= limit && total <= p - start limit limit - p {
            let termMask: u32 = (Simd16<u8>.load(buf, at: p) ^ vAll).movemask() & 0xFFFF
            let c = Bits.popcount32(termMask) as usize
            total += c <= 16 ? c : 16
            p += 16
        }
        while p < limit invariant p >= start && p <= limit && total <= p - start limit limit - p {
            if buf[p] < 0x80 { total += 1 }
            p += 1
        }
        total
    }

    /// Single-proxy `@target(scalar)` fallback for `countPackedVarints`.
    pub @target(scalar) static fun countPackedVarints(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result <= limit - start
    } {
        ProtoWire.countPackedVarintsScalar(buf, from: start, end: limit)
    }

    // MARK: Zig-zag

    /// ZigZag for `sint32`: small magnitudes become small unsigned values.
    pub static fun zigzag32(_ value: i32) -> u32
    spec { effects no_alloc, no_recursion } {
        (((value as i64) << 1) ^ ((value as i64) >> 31)) as u32
    }

    /// Inverse of `zigzag32`.
    pub static fun unzigzag32(_ value: u32) -> i32
    spec { effects no_alloc, no_recursion } {
        (((value >> 1) as i64) ^ (0 - ((value & 1) as i64))) as i32
    }

    /// ZigZag for `sint64`.
    pub static fun zigzag64(_ value: i64) -> u64
    spec { effects no_alloc, no_recursion } {
        ((value << 1) ^ (value >> 63)) as u64
    }

    /// Inverse of `zigzag64`.
    pub static fun unzigzag64(_ value: u64) -> i64
    spec { effects no_alloc, no_recursion } {
        ((value >> 1) as i64) ^ (0 - ((value & 1) as i64))
    }

    // MARK: Tags

    /// Appends the tag `(number << 3) | wireType` at `out[at..)`; returns the new cursor (unchanged if it does not fit or the tag is invalid).
    pub static fun putTag(out: inout Span<u8>, at position: usize, number: u32, wireType: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000
        ensures result >= position && result <= out.count
    } {
        if number == 0 || number > ProtoWire.maximumFieldNumber || wireType > 5 {
            return position
        }
        ProtoWire.putVarint(&out, at: position, (((number as u64) << 3) | (wireType as u64)))
    }

    /// Reads a tag as a packed word `(status << 48) | (consumed << 40) | (wireType << 32) | fieldNumber` (scalar contract, usable across
    /// modules). A tag is a 32-bit value in at most five bytes (a longer encoding is `invalidTag`, as C++ reads it), field number
    /// 1...2^29-1, wire type 0...5. On any failure `consumed`, `wireType` and `fieldNumber` are 0.
    pub static fun readTagPacked(_ buf: Span<u8>, at position: usize, end limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures ((result >> 40) & 0xFF) <= 5 && position + (((result >> 40) & 0xFF) as usize) <= limit
    } {
        let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
        if n == 0 {
            let status = (position + 10 > limit ? WireStatus.truncated : WireStatus.malformedVarint) as u64
            return status << 48
        }
        let raw: u64 = ProtoWire.varintValue(buf, at: position, length: n)
        if n > 5 || raw > 0xFFFF_FFFF {
            return (WireStatus.invalidTag as u64) << 48
        }
        let number: u64 = raw >> 3
        if number == 0 {
            return (WireStatus.invalidTag as u64) << 48
        }
        let wire: u64 = raw & 7
        if wire > 5 {
            return (WireStatus.invalidWireType as u64) << 48
        }
        ((n as u64) << 40) | (wire << 32) | number
    }

    /// Reads a tag (see `readTagPacked`).
    pub static fun readTag(_ buf: Span<u8>, at position: usize, end limit: usize) -> TagResult
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        let packed: u64 = ProtoWire.readTagPacked(buf, at: position, end: limit)
        TagResult(status: (packed >> 48) as u32, number: (packed & 0xFFFF_FFFF) as u32, wireType: ((packed >> 32) & 0xFF) as u8, consumed: ((packed >> 40) & 0xFF) as usize)
    }

    // MARK: Fixed-width

    /// Appends `value` as 4 little-endian bytes; returns the new cursor (unchanged if it does not fit).
    pub static fun putFixed32(out: inout Span<u8>, at position: usize, _ value: u32) -> usize
    spec { effects no_alloc, no_recursion; requires position <= out.count && out.count <= 1_000_000_000; ensures result >= position && result <= out.count } {
        position + 4 > out.count ? position : Endian.storeLE32(&out, at: position, value)
    }

    /// Appends `value` as 8 little-endian bytes; returns the new cursor (unchanged if it does not fit).
    pub static fun putFixed64(out: inout Span<u8>, at position: usize, _ value: u64) -> usize
    spec { effects no_alloc, no_recursion; requires position <= out.count && out.count <= 1_000_000_000; ensures result >= position && result <= out.count } {
        position + 8 > out.count ? position : Endian.storeLE64(&out, at: position, value)
    }

    // MARK: Length-delimited

    /// Locates a length-delimited payload as `(start << 32) | end`; malformed or overrunning length yields empty range at `position`.
    pub static fun payloadSpan(_ buf: Span<u8>, at position: usize, end limit: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures (result >> 32) >= (position as u64) && (result >> 32) <= (result & 0xFFFF_FFFF) && (result & 0xFFFF_FFFF) <= (limit as u64)
    } {
        let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
        if n == 0 { return ((position as u64) << 32) | (position as u64) }
        let length: u64 = ProtoWire.varintValue(buf, at: position, length: n)
        let start: usize = position + n
        if length > ((limit - start) as u64) { return ((position as u64) << 32) | (position as u64) }
        ((start as u64) << 32) | ((start as u64) + length)
    }

    /// Locates the payload of a length-delimited field whose length varint starts at `position`; always `position <= start <= end <= limit`.
    pub static fun readLengthDelimited(_ buf: Span<u8>, at position: usize, end limit: usize) -> PayloadRange
    spec {
        effects no_alloc, no_recursion
        requires position <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures position <= result.start && result.start <= result.end && result.end <= limit
    } {
        let n: usize = ProtoWire.varintLength(buf, at: position, end: limit)
        if n == 0 { return PayloadRange(ok: false, start: position, end: position) }
        let length: u64 = ProtoWire.varintValue(buf, at: position, length: n)
        let start: usize = position + n
        if length > ((limit - start) as u64) { return PayloadRange(ok: false, start: position, end: position) }
        PayloadRange(ok: true, start: start, end: start + (length as usize))
    }

    /// Appends `tag(number, 2) length bytes` where the payload is `payload[0..length)`; returns the new cursor (unchanged if it does not fit).
    pub static fun putLengthDelimited(out: inout Span<u8>, at position: usize, number: u32, _ payload: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000 && n <= payload.count && payload.count <= 1_000_000_000
        ensures result >= position && result <= out.count
    } {
        let afterTag: usize = ProtoWire.putTag(&out, at: position, number: number, wireType: WireType.lengthDelimited)
        if afterTag == position { return position }
        let afterLength: usize = ProtoWire.putVarint(&out, at: afterTag, n as u64)
        if afterLength == afterTag || afterLength + n > out.count { return position }
        ProtoWire.copyBytes(&out, at: afterLength, payload, length: n)
        afterLength + n
    }
}

test "varints: minimal encode, ten-byte maximum, non-minimal accepted, eleventh byte / tenth byte > 1 / truncation refused" {
    var out = Span<u8>(stack: 32)
    var ok: bool = ProtoWire.putVarint(&out, at: 0, 0) == 1 && out[0] == 0
    ok = ok && ProtoWire.putVarint(&out, at: 0, 300) == 2 && out[0] == 0xAC && out[1] == 0x02
    let end: usize = ProtoWire.putVarint(&out, at: 0, 18_446_744_073_709_551_615)
    ok = ok && end == 10 && out[8] == 0xFF && out[9] == 0x01 && ProtoWire.varintSize(18_446_744_073_709_551_615) == 10
    ok = ok && ProtoWire.varintSize(127) == 1 && ProtoWire.varintSize(128) == 2 && ProtoWire.varintSize(0x7FFF_FFFF_FFFF_FFFF) == 9
    let r: VarintResult = ProtoWire.readVarint(out, at: 0, end: 10)
    ok = ok && r.status == WireStatus.ok && r.value == 18_446_744_073_709_551_615 && r.consumed == 10
    let nonMinimal: Span<u8> = [0x81, 0x80, 0x80, 0x00]
    let nm: VarintResult = ProtoWire.readVarint(nonMinimal, at: 0, end: 4)
    ok = ok && nm.status == WireStatus.ok && nm.value == 1 && nm.consumed == 4
    let tenthTooBig: Span<u8> = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x02]
    let eleven: Span<u8> = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x81, 0x00]
    let cut: Span<u8> = [0x80, 0x80]
    ok = ok && ProtoWire.readVarint(tenthTooBig, at: 0, end: 10).status == WireStatus.malformedVarint
    ok = ok && ProtoWire.readVarint(eleven, at: 0, end: 11).status == WireStatus.malformedVarint
    ok = ok && ProtoWire.readVarint(cut, at: 0, end: 2).status == WireStatus.truncated && ProtoWire.readVarint(cut, at: 0, end: 0).status == WireStatus.truncated
    var tiny = Span<u8>(stack: 1)
    expect(ok)
    expect(ProtoWire.putVarint(&tiny, at: 0, 300) == 0)
}

test "zig-zag round-trips at the extremes and matches the spec table" {
    var ok: bool = ProtoWire.zigzag32(0) == 0 && ProtoWire.zigzag32(-1) == 1 && ProtoWire.zigzag32(1) == 2 && ProtoWire.zigzag32(-2) == 3
    ok = ok && ProtoWire.zigzag32(2_147_483_647) == 4_294_967_294 && ProtoWire.zigzag32(-2_147_483_648) == 4_294_967_295
    ok = ok && ProtoWire.unzigzag32(4_294_967_295) == -2_147_483_648 && ProtoWire.unzigzag32(4_294_967_294) == 2_147_483_647
    ok = ok && ProtoWire.zigzag64(0) == 0 && ProtoWire.zigzag64(-1) == 1 && ProtoWire.zigzag64(9_223_372_036_854_775_807) == 18_446_744_073_709_551_614
    ok = ok && ProtoWire.zigzag64(-9_223_372_036_854_775_807 - 1) == 18_446_744_073_709_551_615
    ok = ok && ProtoWire.unzigzag64(18_446_744_073_709_551_615) == -9_223_372_036_854_775_807 - 1
    for v in 0..2000 {
        let a: i32 = (v as i32) - 1000
        let b: i64 = ((v as i64) - 1000) * 1_000_003
        ok = ok && ProtoWire.unzigzag32(ProtoWire.zigzag32(a)) == a && ProtoWire.unzigzag64(ProtoWire.zigzag64(b)) == b
    }
    expect(ok)
}

test "tags: field/wire packing, field 0, wire types 6-7 and over-long tags are refused; fixed-width and length-delimited writers" {
    var out = Span<u8>(stack: 64)
    var ok: bool = ProtoWire.putTag(&out, at: 0, number: 1, wireType: WireType.varint) == 1 && out[0] == 0x08
    ok = ok && ProtoWire.putTag(&out, at: 0, number: 2, wireType: WireType.lengthDelimited) == 1 && out[0] == 0x12
    ok = ok && ProtoWire.putTag(&out, at: 0, number: 0, wireType: 0) == 0 && ProtoWire.putTag(&out, at: 0, number: 536_870_912, wireType: 0) == 0
    ok = ok && ProtoWire.putTag(&out, at: 0, number: 5, wireType: 7) == 0
    ok = ok && ProtoWire.putTag(&out, at: 0, number: 536_870_911, wireType: WireType.fixed32) == 5
    let t: TagResult = ProtoWire.readTag(out, at: 0, end: 5)
    ok = ok && t.status == WireStatus.ok && t.number == 536_870_911 && t.wireType == WireType.fixed32 && t.consumed == 5
    let zero: Span<u8> = [0x00]
    let wire6: Span<u8> = [0x0E]
    let wire7: Span<u8> = [0x0F]
    let long: Span<u8> = [0x88, 0x80, 0x80, 0x80, 0x80, 0x00]
    let over32: Span<u8> = [0xFF, 0xFF, 0xFF, 0xFF, 0x1F]
    ok = ok && ProtoWire.readTag(zero, at: 0, end: 1).status == WireStatus.invalidTag
    ok = ok && ProtoWire.readTag(wire6, at: 0, end: 1).status == WireStatus.invalidWireType && ProtoWire.readTag(wire7, at: 0, end: 1).status == WireStatus.invalidWireType
    ok = ok && ProtoWire.readTag(long, at: 0, end: 6).status == WireStatus.invalidTag && ProtoWire.readTag(over32, at: 0, end: 5).status == WireStatus.invalidTag
    var fx = Span<u8>(stack: 16)
    ok = ok && ProtoWire.putFixed32(&fx, at: 0, 0x0102_0304) == 4 && fx[0] == 4 && fx[3] == 1
    ok = ok && ProtoWire.putFixed64(&fx, at: 4, 0x0102_0304_0506_0708) == 12 && fx[4] == 8 && fx[11] == 1
    var small = Span<u8>(stack: 3)
    ok = ok && ProtoWire.putFixed32(&small, at: 0, 1) == 0
    let payload: Span<u8> = "testing"
    var ld = Span<u8>(stack: 32)
    let e: usize = ProtoWire.putLengthDelimited(&ld, at: 0, number: 2, payload, length: payload.count)
    ok = ok && e == 9 && ld[0] == 0x12 && ld[1] == 7 && ld[2] == 116
    let span: u64 = ProtoWire.payloadSpan(ld, at: 1, end: e)
    ok = ok && (span >> 32) == 2 && (span & 0xFFFF_FFFF) == 9
    let overrun: Span<u8> = [0x09, 0x01]
    let os: u64 = ProtoWire.payloadSpan(overrun, at: 0, end: 2)
    // SIMD copyBytes & countPackedVarints parity across 0, 1, 15, 16, 17, 31, 32, 33, 65 bytes + hostile truncated stream
    let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 65]
    var pBuf = Span<u8>(stack: 65)
    var wOut = Span<u8>(stack: 80)
    for li in 0..lens.count {
        let n: usize = lens[li]
        for i in 0..n { pBuf[i] = (i & 1) == 0 && i + 1 < n ? 0x81 : 0x05 }
        let e2: usize = ProtoWire.putLengthDelimited(&wOut, at: 0, number: 3, pBuf, length: n)
        let sp2: u64 = ProtoWire.payloadSpan(wOut, at: 1, end: e2)
        let s2 = (sp2 >> 32) as usize
        let end2 = (sp2 & 0xFFFF_FFFF) as usize
        ok = ok && end2 == e2 && end2 - s2 == n
        for i in 0..n { ok = ok && wOut[s2 + i] == pBuf[i] }
        ok = ok && ProtoWire.countPackedVarints(pBuf, from: 0, end: n) == ProtoWire.countPackedVarintsScalar(pBuf, from: 0, end: n)
        if n > 0 {
            pBuf[n - 1] = 0x80
            ok = ok && ProtoWire.countPackedVarints(pBuf, from: 0, end: n) == 0
        }
    }
    expect(ok)
    expect((os >> 32) == 0)
    expect((os & 0xFFFF_FFFF) == 0)
}
