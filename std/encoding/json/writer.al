/// Compact JSON serializer for a parsed `JSONTape` document: the encode half of the JSON pipeline (parse -> inspect -> re-emit).
/// Output is RFC 8259 with minimal string escaping (`"`, `\`, controls as `\n \r \t \u00XX`; non-ASCII passes through),
/// number tokens copied verbatim, and no insignificant whitespace.
///
/// ```al
/// let doc: Span<u8> = "[ 1 , 2 ]"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 8)
/// let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 4)
/// var out = Span<u8>(stack: 32)
/// var scratch = Span<u8>(stack: 16)
/// var frames = Span<u32>(stack: 16)
/// let n: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &out, &scratch, &frames)
/// expect(n == 5 && Bytes.equals(out, at: 0, len: n, "[1,2]"))
/// ```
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

    /// Emits a comma or colon separator before the next child of the container on top of `stack`.
    private static fun emitSeparator(out: inout Span<u8>, at position: usize, top: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let item: u64 = top >> 33
        if ((top >> 32) & 1) == 1 && (item & 1) == 1 {
            return JSONTapeWriter.emit(&out, at: position, ":")
        }
        if item > 0 {
            return JSONTapeWriter.emit(&out, at: position, ",")
        }
        position
    }

    /// Closes every open container on `stack` whose end index equals `tapeIndex`, updating `spOut[0]`.
    private static fun closeContainers(
        out: inout Span<u8>,
        at position: usize,
        tapeIndex: usize,
        _ stack: Span<u64>,
        spOut: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && out.count <= 1_000_000_000
        requires stack.count <= 1_000_000 && spOut.count >= 1
        ensures result <= out.count + 1
    } {
        var o: usize = position
        var sp: usize = spOut[0]
        if sp > stack.count {
            return out.count + 1
        }
        while sp > 0 && (stack[sp - 1] & 0xFFFF_FFFF) == (tapeIndex as u64) invariant sp <= stack.count && o <= out.count + 1 limit sp + 1 {
            let closeTok: Span<u8> = ((stack[sp - 1] >> 32) & 1) == 1 ? "}" : "]"
            o = JSONTapeWriter.emit(&out, at: o, closeTok)
            sp -= 1
        }
        spOut[0] = sp
        o
    }

    /// Unescapes and re-emits a quoted JSON string token from `buf` using `scratch`.
    private static fun emitString(
        out: inout Span<u8>,
        at position: usize,
        _ buf: Span<u8>,
        slot: u64,
        scratch: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && buf.count <= 1_000_000_000
        requires out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start {
            return out.count + 1
        }
        let decoded: usize = JSONString.unescape(buf, start: start, end: start + length, &scratch)
        if decoded > scratch.count {
            return out.count + 1
        }
        var o: usize = JSONTapeWriter.emit(&out, at: position, "\"")
        if o > out.count {
            return out.count + 1
        }
        o = JSONString.appendEscaped(&out, at: o, scratch, length: decoded)
        JSONTapeWriter.emit(&out, at: o, "\"")
    }

    /// Emits a verbatim JSON number token from `buf`.
    private static fun emitNumber(out: inout Span<u8>, at position: usize, _ buf: Span<u8>, slot: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > buf.count || length > buf.count - start || position > out.count || length > out.count - position {
            return out.count + 1
        }
        for j in 0..length invariant position + length <= out.count {
            out[position + j] = buf[start + j]
        }
        position + length
    }

    /// Emits one non-container scalar tape slot (`string`, `number`, `true`, `false`, or `null`).
    private static fun emitScalar(
        out: inout Span<u8>,
        at position: usize,
        _ buf: Span<u8>,
        slot: u64,
        tag: u64,
        scratch: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && buf.count <= 1_000_000_000
        requires out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if tag == 4 {
            return JSONTapeWriter.emitString(&out, at: position, buf, slot: slot, &scratch)
        }
        if tag == 3 {
            return JSONTapeWriter.emitNumber(&out, at: position, buf, slot: slot)
        }
        if tag == 2 {
            return JSONTapeWriter.emit(&out, at: position, "true")
        }
        if tag == 1 {
            return JSONTapeWriter.emit(&out, at: position, "false")
        }
        JSONTapeWriter.emit(&out, at: position, "null")
    }

    /// Opens a container or emits a scalar at `slot`, advancing the output cursor and updating `spBuf[0]`.
    private static fun emitNode(
        out: inout Span<u8>,
        at position: usize,
        _ buf: Span<u8>,
        slot: u64,
        scratch: inout Span<u8>,
        stack: inout Span<u64>,
        spBuf: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count + 1 && buf.count <= 1_000_000_000
        requires out.count <= 1_000_000_000 && scratch.count <= 1_000_000_000
        requires stack.count <= 1_000_000 && spBuf.count >= 1
        ensures result <= out.count + 1
    } {
        let tag: u64 = TapeSlot.tag(slot)
        if tag == 5 || tag == 6 {
            let sp: usize = spBuf[0]
            if sp >= stack.count {
                return out.count + 1
            }
            let o: usize = JSONTapeWriter.emit(&out, at: position, tag == 5 ? "{" : "[")
            stack[sp] = JSONTapeWriter.frame(tag == 5, TapeSlot.low(slot))
            spBuf[0] = sp + 1
            return o
        }
        JSONTapeWriter.emitScalar(&out, at: position, buf, slot: slot, tag: tag, &scratch)
    }

    /// Serializes `tape[0..count)` (the slot count from `JSONTape.parse`) over source bytes `buf` into `out`.
    /// `scratch` receives each decoded string (needs the longest string's decoded size + 4), and `stack` holds one word
    /// per open container (`maxDepth` words). Returns the bytes written, or `out.count + 1` if any buffer is too small.
    pub static fun write(
        _ buf: Span<u8>,
        _ tape: Span<u64>,
        count: usize,
        out: inout Span<u8>,
        scratch: inout Span<u8>,
        stack: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= tape.count && tape.count <= 1_000_000 && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        requires scratch.count <= 1_000_000_000 && stack.count <= 1_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var spBuf = Span<usize>(stack: 1)
        spBuf[0] = 0
        var i: usize = 0
        for _ in 0..(count + 1) * 2 invariant o <= out.count + 1 && i <= count {
            o = JSONTapeWriter.closeContainers(&out, at: o, tapeIndex: i, stack, &spBuf)
            if o > out.count {
                return out.count + 1
            }
            if i >= count {
                break
            }
            let sp: usize = spBuf[0]
            if sp > stack.count {
                return out.count + 1
            }
            if sp > 0 {
                let top: u64 = stack[sp - 1]
                if (top >> 33) >= 2_147_483_647 {
                    return out.count + 1
                }
                o = JSONTapeWriter.emitSeparator(&out, at: o, top: top)
                stack[sp - 1] = top + (1 << 33)
            }
            o = JSONTapeWriter.emitNode(&out, at: o, buf, slot: tape[i], &scratch, &stack, &spBuf)
            if o > out.count {
                return out.count + 1
            }
            i += 1
        }
        o > out.count ? out.count + 1 : o
    }
}

test "JSONTapeWriter re-emits a document compactly with canonical escaping" {
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let doc: Span<u8> = " { \"a\" : [ 1 , 2.5e3 , \"x\\n\\u00e9\\u0001\" , true , null , { \"b\" : { } } ] , \"e\" : [ ] , \"f\" : false } "
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    var out = Span<u8>(stack: 256)
    var scratch = Span<u8>(stack: 64)
    var frames = Span<u64>(stack: 16)
    let n: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &out, &scratch, &frames)
    let want: Span<u8> = "{\"a\":[1,2.5e3,\"x\\né\\u0001\",true,null,{\"b\":{}}],\"e\":[],\"f\":false}"
    expect((r >> 32) == 0)
    expect(n == want.count)
    expect(Bytes.equals(out, at: 0, len: n, want))
}

test "JSONTapeWriter reports overflow instead of writing past its buffers" {
    var tape = Span<u64>(stack: 16)
    var stack = Span<u32>(stack: 8)
    let doc: Span<u8> = "[\"abcdef\",[1,2]]"
    let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 4)
    var small = Span<u8>(stack: 6)
    var scratch = Span<u8>(stack: 32)
    var frames = Span<u64>(stack: 4)
    let overflowOut: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &small, &scratch, &frames)
    var big = Span<u8>(stack: 64)
    var oneFrame = Span<u64>(stack: 1)
    let overflowStack: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &big, &scratch, &oneFrame)
    var tinyScratch = Span<u8>(stack: 2)
    let overflowScratch: usize = JSONTapeWriter.write(doc, tape, count: (r & 0xFFFF_FFFF) as usize, &big, &tinyScratch, &frames)
    expect(overflowOut == small.count + 1)
    expect(overflowStack == big.count + 1)
    expect(overflowScratch == big.count + 1)
}
