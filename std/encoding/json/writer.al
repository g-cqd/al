// style:disable:file lint cyclomatic_complexity -- RFC 8259 escaping JSON serializer; split tracked
/// Compact JSON serializer for a parsed `JSONTape` document: the encode half of the JSON pipeline (parse -> inspect -> re-emit) that
/// `AemiSerialization`'s JSON adapter provides over `AemiJSON`. Output is RFC 8259 with minimal string escaping (`"`, `\`, controls as
/// `\n \r \t \u00XX`; non-ASCII passes through), number tokens copied verbatim, no insignificant whitespace.
proven mod al.std.encoding.json.writer

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string

/// Writes the value tree rooted at tape index 0.
pub struct JSONTapeWriter: Sendable {
    /// Stack word: `[ itemCount << 33 | isObject << 32 | endIndex ]` — `endIndex` is the tape index just past the container.
    private static fun frame(isObject: bool, end: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires end <= 4_294_967_295
    } {
        (isObject ? (1 << 32) : 0) | end
    }

    /// Appends `literal` at `at`; returns the new cursor or `out.count + 1` when it does not fit.
    private static fun emit(out: inout Span<u8>, at position: usize, _ literal: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if position > out.count || literal.count > 1_000_000_000 {
            return out.count + 1
        }
        let next: usize = Bytes.put(&out, at: position, literal)
        if next == position && literal.count > 0 {
            return out.count + 1
        }
        next
    }

    /// Serializes `tape[0..count)` (the slot count from `JSONTape.parse`) over source bytes `buf` into `out`. `scratch` receives each
    /// decoded string (needs the longest string's decoded size + 4), `stack` holds one word per open container (`maxDepth` words).
    /// Returns the bytes written, or `out.count + 1` if `out`, `scratch` or `stack` is too small.
    // style:disable:next lint function_body_length -- multiline formatted
    pub static fun write(_ buf: Span<u8>, _ tape: Span<u64>, count: usize, out: inout Span<u8>, scratch: inout Span<u8>, stack: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= tape.count && tape.count <= 1_000_000 && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        requires scratch.count <= 1_000_000_000 && stack.count <= 1_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var sp: usize = 0
        var i: usize = 0
        for k in 0..(count + 1) * 2 invariant o <= out.count + 1 && sp <= stack.count && i <= count {
            // close every container that ends at the current index
            for sp > 0 && (stack[sp - 1] & 0xFFFF_FFFF) == (i as u64) invariant sp <= stack.count && o <= out.count + 1 limit sp + 1 {
                if ((stack[sp - 1] >> 32) & 1) == 1 { o = JSONTapeWriter.emit(&out, at: o, "}") } else {
                    o = JSONTapeWriter.emit(&out, at: o, "]")
                }
                sp = sp - 1
            }
            if o > out.count {
                return out.count + 1
            }
            if i >= count {
                break
            }
            if sp > 0 {
                let top: u64 = stack[sp - 1]
                let item: u64 = top >> 33
                if ((top >> 32) & 1) == 1 {
                    // object: even slots are keys (comma before), odd slots are values (colon before)
                    if (item & 1) == 0 {
                        if item > 0 {
                            o = JSONTapeWriter.emit(&out, at: o, ",")
                        }
                    } else {
                        o = JSONTapeWriter.emit(&out, at: o, ":")
                    }
                } else if item > 0 {
                    o = JSONTapeWriter.emit(&out, at: o, ",")
                }
                if item >= 2_147_483_647 {
                    return out.count + 1
                }
                stack[sp - 1] = top + (1 << 33)
            }
            let slot: u64 = tape[i]
            let tag: u64 = TapeSlot.tag(slot)
            if tag == 5 || tag == 6 {
                if sp >= stack.count {
                    return out.count + 1
                }
                if tag == 5 { o = JSONTapeWriter.emit(&out, at: o, "{") } else {
                    o = JSONTapeWriter.emit(&out, at: o, "[")
                }
                stack[sp] = JSONTapeWriter.frame(tag == 5, TapeSlot.low(slot))
                sp = sp + 1
            } else if tag == 4 {
                let start: usize = TapeSlot.low(slot) as usize
                let length: usize = TapeSlot.length(slot) as usize
                if start > buf.count || length > buf.count - start {
                    return out.count + 1
                }
                let decoded: usize = JSONString.unescape(buf, start: start, end: start + length, &scratch)
                if decoded > scratch.count {
                    return out.count + 1
                }
                o = JSONTapeWriter.emit(&out, at: o, "\"")
                if o > out.count {
                    return out.count + 1
                }
                o = JSONString.appendEscaped(&out, at: o, scratch, length: decoded)
                o = JSONTapeWriter.emit(&out, at: o, "\"")
            } else if tag == 3 {
                let start: usize = TapeSlot.low(slot) as usize
                let length: usize = TapeSlot.length(slot) as usize
                if start > buf.count || length > buf.count - start || o > out.count || length > out.count - o {
                    return out.count + 1
                }
                for j in 0..length invariant o + length <= out.count {
                    out[o + j] = buf[start + j]
                }
                o = o + length
            } else if tag == 2 {
                o = JSONTapeWriter.emit(&out, at: o, "true")
            } else if tag == 1 {
                o = JSONTapeWriter.emit(&out, at: o, "false")
            } else {
                o = JSONTapeWriter.emit(&out, at: o, "null")
            }
            if o > out.count {
                return out.count + 1
            }
            i = i + 1
        }
        if o > out.count {
            return out.count + 1
        }
        o
    }
}

test "JSONTapeWriter re-emits a document compactly with canonical escaping" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    let doc: Span<u8> = " { \"a\" : [ 1 , 2.5e3 , \"x\\n\\u00e9\\u0001\" , true , null , { \"b\" : { } } ] , \"e\" : [ ] , \"f\" : false } "
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    var out = Span<u8>(capacity: 256)
    var scratch = Span<u8>(capacity: 64)
    var frames = Span<u64>(capacity: 16)
    let n: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &out, &scratch, &frames)
    let want: Span<u8> = "{\"a\":[1,2.5e3,\"x\\né\\u0001\",true,null,{\"b\":{}}],\"e\":[],\"f\":false}"
    expect((r >> 32) == 0)
    expect(n == want.count)
    expect(Bytes.equals(out, at: 0, len: n, want))
}

test "JSONTapeWriter reports overflow instead of writing past its buffers" {
    var tape = Span<u64>(capacity: 16)
    var stack = Span<u32>(capacity: 8)
    let doc: Span<u8> = "[\"abcdef\",[1,2]]"
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 4)
    var small = Span<u8>(capacity: 6)
    var scratch = Span<u8>(capacity: 32)
    var frames = Span<u64>(capacity: 4)
    let overflowOut: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &small, &scratch, &frames)
    var big = Span<u8>(capacity: 64)
    var oneFrame = Span<u64>(capacity: 1)
    let overflowStack: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &big, &scratch, &oneFrame)
    var tinyScratch = Span<u8>(capacity: 2)
    let overflowScratch: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &big, &tinyScratch, &frames)
    expect(overflowOut == small.count + 1)
    expect(overflowStack == big.count + 1)
    expect(overflowScratch == big.count + 1)
}
