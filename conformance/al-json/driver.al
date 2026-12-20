draft mod conf.jsondriver
use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.writer
use al.std.encoding.json.query

/// C-ABI: JSONStatus code in the high 32 bits, tape slot count in the low 32 (0 status = valid). Caller allocates tape/stack.
pub fun al_json_parse(_ buf: Span<u8>, length n: usize, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize) -> u64 {
    JSONTape.parse(buf, length: n, inout tape, inout stack, maxDepth: maxDepth)
}

/// Compact re-serialization of a parsed tape via `al.std.encoding.json.writer`; returns its byte length (`out.count + 1` on overflow).
pub fun al_json_dump(_ buf: Span<u8>, _ tape: Span<u64>, count: usize, out: inout Span<u8>, tmp: inout Span<u8>, stack: inout Span<u64>) -> usize {
    JSONTapeWriter.write(buf, tape, count: count, inout out, inout tmp, inout stack)
}

/// Validates the buffer as UTF-8 `iters` times (isolates the validation share of a parse).
pub fun al_utf8_bench(_ buf: Span<u8>, length n: usize, iters: usize) -> u64 {
    var sum: u64 = 0
    let whole: Span<u8> = buf[0..n]
    for _ in 0..iters { if UTF8.isValid(whole) { sum = sum +% 1 } }
    sum
}

private fun putHexByte(out: inout Span<u8>, at pos: usize, _ b: u8) -> usize {
    let digits: Span<u8> = "0123456789abcdef"
    out[pos] = digits[(b >> 4) as usize]
    out[pos + 1] = digits[(b & 15) as usize]
    pos + 2
}

/// Parses `doc`, resolves `pointer`, and writes the description the Swift reference prints. Returns the byte count.
pub fun al_json_query(_ doc: Span<u8>, length n: usize, _ pointer: Span<u8>, pointerLength: usize, tape: inout Span<u64>, stack: inout Span<u32>, scratch: inout Span<u8>, out: inout Span<u8>) -> usize {
    let r: u64 = JSONTape.parse(doc, length: n, inout tape, inout stack, maxDepth: 512)
    if (r >> 32) != 0 { return Bytes.put(inout out, at: 0, "parse-error") }
    if pointerLength > 0 && pointer[0] != 47 { return Bytes.put(inout out, at: 0, "invalid-pointer") }
    let q: u64 = JSONQuery.pointer(doc, tape, pointer, length: pointerLength, inout scratch)
    if (q >> 32) == (JSONQueryStatus.invalidSyntax as u64) { return Bytes.put(inout out, at: 0, "invalid-pointer") }
    if (q >> 32) != 0 { return Bytes.put(inout out, at: 0, "missing") }
    let node: usize = (q & 0xFFFF_FFFF) as usize
    let slot: u64 = tape[node]
    let tag: u64 = TapeSlot.tag(slot)
    var o: usize = 0
    if tag == 0 { return Bytes.put(inout out, at: 0, "null") }
    if tag == 1 { return Bytes.put(inout out, at: 0, "bool:false") }
    if tag == 2 { return Bytes.put(inout out, at: 0, "bool:true") }
    if tag == 5 || tag == 6 {
        o = Bytes.put(inout out, at: 0, tag == 5 ? "object:" : "array:")
        return Bytes.putDecimal(inout out, at: o, TapeSlot.aux(slot))
    }
    if tag == 4 {
        let start: usize = TapeSlot.low(slot) as usize
        let len: usize = TapeSlot.length(slot) as usize
        let decoded: usize = JSONString.unescape(doc, start: start, end: start + len, inout scratch)
        o = Bytes.put(inout out, at: 0, "string:")
        for i in 0..decoded { o = putHexByte(inout out, at: o, scratch[i]) }
        return o
    }
    if JSONQuery.integerStatus(doc, tape, index: node) == 0 {
        o = Bytes.put(inout out, at: 0, "int:")
        let v: i64 = JSONQuery.integerValue(doc, tape, index: node)
        if v < 0 {
            o = Bytes.put(inout out, at: o, "-")
            if v == -9_223_372_036_854_775_807 - 1 { return Bytes.put(inout out, at: o, "9223372036854775808") }
            return Bytes.putDecimal(inout out, at: o, (0 - v) as u64)
        }
        return Bytes.putDecimal(inout out, at: o, v as u64)
    }
    Bytes.put(inout out, at: 0, "number")
}
