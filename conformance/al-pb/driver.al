draft mod conf.pbdriver
use al.std.core.bytes
use al.std.serialization.protobuf.wire
use al.std.serialization.protobuf.fields
use al.std.serialization.protobuf.index

/// Index a message; output `ok` then one `number wire value pstart pend` line per entry, or `err`.
pub fun al_pb_index(_ buf: Span<u8>, length n: usize, entries: inout Span<u64>, stack: inout Span<u32>, out: inout Span<u8>) -> usize {
    let r: u64 = ProtoIndex.index(buf, start: 0, end: n, inout entries, inout stack, maxDepth: 100)
    if (r >> 32) != 0 { return Bytes.put(inout out, at: 0, "err\n") }
    var o: usize = Bytes.put(inout out, at: 0, "ok\n")
    let count: usize = (r & 0xFFFF_FFFF) as usize
    for i in 0..count {
        let b: usize = i * 4
        o = Bytes.putDecimal(inout out, at: o, entries[b] & 0xFFFF_FFFF)
        o = Bytes.put(inout out, at: o, " ")
        o = Bytes.putDecimal(inout out, at: o, entries[b] >> 32)
        o = Bytes.put(inout out, at: o, " ")
        o = Bytes.putDecimal(inout out, at: o, entries[b + 1])
        o = Bytes.put(inout out, at: o, " ")
        o = Bytes.putDecimal(inout out, at: o, entries[b + 2])
        o = Bytes.put(inout out, at: o, " ")
        o = Bytes.putDecimal(inout out, at: o, entries[b + 3])
        o = Bytes.put(inout out, at: o, "\n")
    }
    Bytes.put(inout out, at: o, ".\n")
}

/// Encode spec lines (`<kind> <number> <value hex or decimal>`) into wire bytes; see enc.c for the parser. kinds: 0 varint, 1 fixed64,
/// 2 bytes (hex payload), 5 fixed32, 10 sint32, 11 sint64, 12 start-group, 13 end-group.
pub fun al_pb_encode_one(out: inout Span<u8>, at pos: usize, kind: u32, number: u32, value: u64, _ payload: Span<u8>, payloadLength: usize) -> usize {
    if kind == 0 {
        let a: usize = ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.varint)
        return ProtoWire.putVarint(inout out, at: a, value)
    }
    if kind == 1 {
        let a: usize = ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.fixed64)
        return ProtoWire.putFixed64(inout out, at: a, value)
    }
    if kind == 5 {
        let a: usize = ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.fixed32)
        return ProtoWire.putFixed32(inout out, at: a, (value & 0xFFFF_FFFF) as u32)
    }
    if kind == 2 { return ProtoWire.putLengthDelimited(inout out, at: pos, number: number, payload, length: payloadLength) }
    if kind == 10 {
        let a: usize = ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.varint)
        return ProtoWire.putVarint(inout out, at: a, ProtoWire.zigzag32((value & 0xFFFF_FFFF) as u32 as i32) as u64)
    }
    if kind == 11 {
        let a: usize = ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.varint)
        return ProtoWire.putVarint(inout out, at: a, ProtoWire.zigzag64(value as i64))
    }
    if kind == 12 { return ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.startGroup) }
    ProtoWire.putTag(inout out, at: pos, number: number, wireType: WireType.endGroup)
}

/// Indexes the same message `iters` times; returns a checksum.
pub fun al_pb_bench(_ buf: Span<u8>, length n: usize, iters: usize, entries: inout Span<u64>, stack: inout Span<u32>) -> u64 {
    var sum: u64 = 0
    for _ in 0..iters {
        let r: u64 = ProtoIndex.index(buf, start: 0, end: n, inout entries, inout stack, maxDepth: 100)
        sum = sum +% (r & 0xFFFF_FFFF) +% (r >> 32)
    }
    sum
}

private fun putSigned(out: inout Span<u8>, at pos: usize, _ v: i64) -> usize {
    var o: usize = pos
    if v < 0 {
        o = Bytes.put(inout out, at: o, "-")
        if v == -9_223_372_036_854_775_807 - 1 { return Bytes.put(inout out, at: o, "9223372036854775808") }
        return Bytes.putDecimal(inout out, at: o, (0 - v) as u64)
    }
    Bytes.putDecimal(inout out, at: o, v as u64)
}

/// `absent` | `wrongtype` | `err` | `list:v1,v2,...` for the last occurrence of `number`. Modes: 0 u64, 1 u32, 2 i64, 3 i32, 4 sint64, 5 sint32,
/// 6 fixed32, 7 fixed64, 8 sfixed32, 9 sfixed64.
pub fun al_pb_field(_ buf: Span<u8>, length n: usize, number: u32, mode: u32, entries: inout Span<u64>, stack: inout Span<u32>, values: inout Span<u64>, out: inout Span<u8>) -> usize {
    let r: u64 = ProtoIndex.index(buf, start: 0, end: n, inout entries, inout stack, maxDepth: 100)
    if (r >> 32) != 0 { return Bytes.put(inout out, at: 0, "err") }
    let count: usize = (r & 0xFFFF_FFFF) as usize
    let at: usize = ProtoFields.last(entries, count: count, number: number)
    if at == ProtoFields.none { return Bytes.put(inout out, at: 0, "absent") }
    if ProtoFields.wireType(entries, index: at) != 2 { return Bytes.put(inout out, at: 0, "wrongtype") }
    let from: usize = ProtoFields.payloadStart(entries, index: at)
    let to: usize = ProtoFields.payloadEnd(entries, index: at)
    var got: u64 = 0
    if mode >= 6 { got = ProtoFields.readPackedWords(buf, start: from, end: to, width: (mode == 6 || mode == 8) ? 4 : 8, inout values) }
    else { got = ProtoFields.readPackedVarints(buf, start: from, end: to, inout values) }
    if (got >> 32) != 0 { return Bytes.put(inout out, at: 0, "err") }
    var o: usize = Bytes.put(inout out, at: 0, "list:")
    let total: usize = (got & 0xFFFF_FFFF) as usize
    for i in 0..total {
        if i > 0 { o = Bytes.put(inout out, at: o, ",") }
        let raw: u64 = values[i]
        if mode == 0 || mode == 7 { o = Bytes.putDecimal(inout out, at: o, raw) }
        else if mode == 1 || mode == 6 { o = Bytes.putDecimal(inout out, at: o, raw & 0xFFFF_FFFF) }
        else if mode == 2 || mode == 9 { o = putSigned(inout out, at: o, raw as i64) }
        else if mode == 3 { o = putSigned(inout out, at: o, ProtoFields.asInt32(raw) as i64) }
        else if mode == 4 { o = putSigned(inout out, at: o, ProtoFields.asSint64(raw)) }
        else if mode == 5 { o = putSigned(inout out, at: o, ProtoFields.asSint32(raw) as i64) }
        else { o = putSigned(inout out, at: o, ProtoFields.asInt32(raw) as i64) }
    }
    o
}
