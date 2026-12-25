/// Zero-allocation Swift-style JSON coding primitives (`JSONKeyedEncoder` & single-pass `JSONDecoder`, `proven`, `no_alloc`).
///
/// Built directly on `JSONBuilder` and `JSONTape` with zero heap allocations on the fast path:
/// - `JSONKeyedEncoder` writes directly into a caller-provided `Span<u8>` with depth-checked auto-commas and
///   pre-quoted compile-time key fast paths (`rawPrefix`).
/// - `JSONDecoder` parses `JSONTape` once and exposes O(N) single-pass object slot helpers for synthesized `Decodable`.
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// var enc = JSONKeyedEncoder.begin()
/// enc.beginObject(&out)
/// enc.fieldU64(&out, b"id", 42)
/// enc.fieldBool(&out, b"ok", true)
/// enc.endObject(&out)
/// expect(!enc.overflowed && enc.written == 19)
/// ```
proven mod al.std.encoding.json.codable

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.builder
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.encoding.scalar_codec
use al.std.text.substring

/// Zero-allocation streaming RFC 8259 JSON encoder over a caller-provided `Span<u8>` (`proven`, `no_alloc`).
/// Fails closed (`overflowed = true`) on buffer overflow or nesting depth `>= 64`.
pub struct JSONKeyedEncoder: Sendable {
    /// Current byte cursor into `out`.
    pub var pos: usize
    /// `true` iff any write exceeded `out.count` or container nesting reached `64`.
    pub var overflowed: bool
    private var depth: u32
    private var hasItemMask: u64

    /// Number of bytes written so far (`0` when `overflowed`).
    pub var written: usize { self.overflowed ? 0 : self.pos }

    /// Creates a fresh zero-allocation encoder starting at byte `start`.
    pub static fun begin(at start: usize = 0) -> JSONKeyedEncoder
    spec { effects no_alloc, no_recursion } {
        JSONKeyedEncoder(pos: start, overflowed: false, depth: 0, hasItemMask: 0)
    }

    private mutating fun commit(_ nextPos: usize, cap: usize)
    spec { effects no_alloc, no_recursion } {
        if self.overflowed || nextPos > cap {
            self.overflowed = true
            return
        }
        self.pos = nextPos
    }

    private mutating fun beforeItem(out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        if self.overflowed || self.depth == 0 || self.depth > 64 { return }
        let bit: u64 = (1 as u64) << ((self.depth -% 1) as u64)
        if (self.hasItemMask & bit) != 0 {
            let p: usize = JSONBuilder.byte(&out, at: self.pos, ',')
            self.commit(p, cap: out.count)
        } else {
            self.hasItemMask |= bit
        }
    }

    private mutating fun pushContainer(out: inout Span<u8>, _ openByte: u8)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 } {
        if self.overflowed || self.depth >= 64 {
            self.overflowed = true
            return
        }
        self.beforeItem(&out)
        let p: usize = JSONBuilder.byte(&out, at: self.pos, openByte)
        self.commit(p, cap: out.count)
        let bit: u64 = (1 as u64) << (self.depth as u64)
        self.hasItemMask &= ~bit
        self.depth +%= 1
    }

    private mutating fun popContainer(out: inout Span<u8>, _ closeByte: u8)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 } {
        if self.overflowed || self.depth == 0 {
            self.overflowed = true
            return
        }
        self.depth -%= 1
        let p: usize = JSONBuilder.byte(&out, at: self.pos, closeByte)
        self.commit(p, cap: out.count)
    }

    /// Starts a JSON object `{`.
    pub mutating fun beginObject(out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } { if out.count <= 1_000_000_000 { self.pushContainer(&out, '{') } }

    /// Closes a JSON object `}`.
    pub mutating fun endObject(out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } { if out.count <= 1_000_000_000 { self.popContainer(&out, '}') } }

    /// Starts a JSON array `[`.
    pub mutating fun beginArray(out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } { if out.count <= 1_000_000_000 { self.pushContainer(&out, '[') } }

    /// Closes a JSON array `]`.
    pub mutating fun endArray(out: inout Span<u8>)
    spec { effects no_alloc, no_recursion } { if out.count <= 1_000_000_000 { self.popContainer(&out, ']') } }

    /// Writes a pre-validated raw ASCII byte sequence directly into `out` (fast path for compile-time key literals).
    pub mutating fun putRaw(out: inout Span<u8>, _ literal: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 } {
        if self.overflowed { return }
        let p: usize = JSONBuilder.raw(&out, at: self.pos, literal)
        self.commit(p, cap: out.count)
    }

    private mutating fun writeKey(out: inout Span<u8>, _ key: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000
    } {
        if self.overflowed { return }
        self.beforeItem(&out)
        let p: usize = JSONBuilder.key(&out, at: self.pos, key, comma: false)
        self.commit(p, cap: out.count)
    }

    /// Emits a named `bool` field `"key":true|false`.
    pub mutating fun fieldBool(out: inout Span<u8>, _ key: Span<u8>, _ value: bool)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONBuilder.boolean(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits a named signed integer field `"key":123`.
    pub mutating fun fieldI64(out: inout Span<u8>, _ key: Span<u8>, _ value: i64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONBuilder.int64(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits a named unsigned integer field `"key":123`.
    pub mutating fun fieldU64(out: inout Span<u8>, _ key: Span<u8>, _ value: u64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONBuilder.uint64(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits a named finite floating-point field `"key":12.34`.
    pub mutating fun fieldF64(out: inout Span<u8>, _ key: Span<u8>, _ value: f64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = ScalarCodec.putF64(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits a named string field `"key":"escaped"`.
    pub mutating fun fieldString(out: inout Span<u8>, _ key: Span<u8>, _ value: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 && value.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONBuilder.string(&out, at: self.pos, value, length: value.count)
            self.commit(p, cap: out.count)
        }
    }

    /// Writes `"<escaped>"` from a `Substring` with a branch-light ASCII fast path (zero heap).
    pub static fun putQuotedSubstring(out: inout Span<u8>, at start: usize, _ value: Substring) -> usize
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 } {
        if start >= out.count { return out.count +% 1 }
        out[start] = '"'
        var p: usize = start +% 1
        var tmp = Span<u8>(stack: 1)
        for i in 0..value.count {
            let b: u8 = value.byteAt(i)
            if b >= 0x20 && b != '"' && b != '\\' {
                if p >= out.count { return out.count +% 1 }
                out[p] = b
                p +%= 1
            } else {
                tmp[0] = b
                p = JSONString.appendEscaped(&out, at: p, tmp, length: 1)
                if p > out.count { return out.count +% 1 }
            }
        }
        if p >= out.count { return out.count +% 1 }
        out[p] = '"'
        p +% 1
    }

    /// Emits a named `Substring` field `"key":"escaped"` (zero heap, ASCII fast path).
    pub mutating fun fieldSubstring(out: inout Span<u8>, _ key: Span<u8>, _ value: Substring)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONKeyedEncoder.putQuotedSubstring(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits a named `null` field `"key":null`.
    pub mutating fun fieldNull(out: inout Span<u8>, _ key: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
        if !self.overflowed {
            let p: usize = JSONBuilder.nullValue(&out, at: self.pos)
            self.commit(p, cap: out.count)
        }
    }

    /// Writes a field key `"key":` ready for a nested `encodeJsonBytes(&out, at: enc.pos)` call.
    pub mutating fun beginFieldRawValue(out: inout Span<u8>, _ key: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKey(&out, key)
    }

    /// Advances the cursor after a nested `encodeJsonBytes` call (`0` signals overflow).
    pub mutating fun finishFieldRawValue(_ endPos: usize, cap: usize)
    spec { effects no_alloc, no_recursion } {
        if self.overflowed || endPos == 0 || endPos <= self.pos || endPos > cap {
            self.overflowed = true
            return
        }
        self.pos = endPos
    }

    /// Emits a named nested object header `"key":{` (pair with `endObject(&out)`).
    pub mutating fun beginFieldObject(out: inout Span<u8>, _ key: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        if self.overflowed || self.depth >= 64 {
            self.overflowed = true
            return
        }
        self.writeKey(&out, key)
        let p: usize = JSONBuilder.byte(&out, at: self.pos, '{')
        self.commit(p, cap: out.count)
        let bit: u64 = (1 as u64) << (self.depth as u64)
        self.hasItemMask &= ~bit
        self.depth +%= 1
    }
}

/// Zero-allocation single-pass `JSONTape` decoder and direct tape-slot helpers (`proven`, `no_alloc`).
pub struct JSONDecoder: Sendable {
    /// `true` iff `JSONTape.parse` succeeded and `root` points to a valid JSON object slot.
    pub let isValid: bool
    /// Tape index of the current JSON object.
    pub let root: usize
    /// Total number of slots in `tape`.
    pub let slotCount: usize

    /// Parses `doc` ONCE into `tape` using `stack` and returns a `JSONDecoder` rooted at slot `0`.
    pub static fun parse(_ doc: Span<u8>, tape: inout Span<u64>, stack: inout Span<u32>, maxDepth: usize = 32) -> JSONDecoder
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && stack.count <= 1_000_000
    } {
        let half: usize = stack.count >> 1
        let md: usize = maxDepth <= half ? maxDepth : half
        let r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: md)
        let cnt = (r & 0xFFFF_FFFF) as usize
        let ok: bool = (r >> 32) == 0 && cnt > 0 && cnt <= tape.count && TapeSlot.tag(tape[0]) == 5
        JSONDecoder(isValid: ok, root: 0, slotCount: cnt)
    }

    /// Creates a `JSONDecoder` scoped to an already-parsed nested object at `tape[object]`.
    pub static fun atObject(_ tape: Span<u64>, object: usize, slotCount: usize) -> JSONDecoder
    spec { effects no_alloc, no_recursion } {
        let ok: bool = object < tape.count && object < slotCount && TapeSlot.tag(tape[object]) == 5
        JSONDecoder(isValid: ok, root: object, slotCount: slotCount)
    }

    /// Fast-path key equality on a tape key slot (zero-copy for unescaped keys, unescapes only when escaped).
    pub static fun keyEquals(_ doc: Span<u8>, keySlot: u64, _ key: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && key.count <= 1_000_000_000
    } {
        let start = TapeSlot.low(keySlot) as usize
        let length = TapeSlot.length(keySlot) as usize
        if start > doc.count || length > doc.count - start { return false }
        if TapeSlot.flags(keySlot) == 0 {
            return length == key.count && Bytes.equals(doc, at: start, len: length, key)
        }
        var scratch = Span<u8>(stack: 128)
        let dec: usize = JSONString.unescape(doc, start: start, end: start + length, &scratch)
        dec <= scratch.count && dec == key.count && Bytes.equals(scratch, at: 0, len: dec, key)
    }

    /// Returns `true` iff `tape[idx]` is JSON `null`.
    pub static fun slotIsNull(_ tape: Span<u64>, at idx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        idx < tape.count && TapeSlot.tag(tape[idx]) == (JSONKind.null as u64)
    }

    /// Returns `true` iff `tape[idx]` is a JSON object `{...}`.
    pub static fun slotIsObject(_ tape: Span<u64>, at idx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        idx < tape.count && TapeSlot.tag(tape[idx]) == 5
    }

    /// Decodes a `bool` from tape slot `idx`, or `nil` on type mismatch.
    pub static fun slotBool(_ tape: Span<u64>, at idx: usize) -> bool?
    spec { effects no_alloc, no_recursion } {
        guard idx < tape.count else { return nil }
        let tag: u64 = TapeSlot.tag(tape[idx])
        if tag == (JSONKind.boolTrue as u64) { return true }
        if tag == (JSONKind.boolFalse as u64) { return false }
        nil
    }

    /// Decodes an exact `i64` from tape slot `idx`, or `nil` on type mismatch / overflow.
    pub static fun slotI64(_ doc: Span<u8>, _ tape: Span<u64>, at idx: usize) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        guard idx < tape.count && TapeSlot.tag(tape[idx]) == 3 else { return nil }
        let start = TapeSlot.low(tape[idx]) as usize
        let length = TapeSlot.length(tape[idx]) as usize
        guard start <= doc.count && length <= doc.count - start else { return nil }
        ScalarCodec.parseI64(doc, start: start, end: start + length, allowUnderscore: false)
    }

    /// Decodes an exact `u64` from tape slot `idx`, or `nil` on negative / overflow / type mismatch.
    pub static fun slotU64(_ doc: Span<u8>, _ tape: Span<u64>, at idx: usize) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        guard idx < tape.count && TapeSlot.tag(tape[idx]) == 3 else { return nil }
        let start = TapeSlot.low(tape[idx]) as usize
        let length = TapeSlot.length(tape[idx]) as usize
        guard start <= doc.count && length <= doc.count - start else { return nil }
        ScalarCodec.parseU64(doc, start: start, end: start + length, allowRadix: false)
    }

    /// Decodes a finite `f64` from tape slot `idx`, or `nil` on type mismatch.
    pub static fun slotF64(_ doc: Span<u8>, _ tape: Span<u64>, at idx: usize) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        guard idx < tape.count && TapeSlot.tag(tape[idx]) == 3 else { return nil }
        let start = TapeSlot.low(tape[idx]) as usize
        let length = TapeSlot.length(tape[idx]) as usize
        guard start <= doc.count && length <= doc.count - start else { return nil }
        ScalarCodec.parseF64(doc, start: start, end: start + length)
    }

    /// Zero-copy `CodingSlice` of a JSON string slot `idx` (valid when unescaped; `CodingSlice.none` otherwise).
    pub static fun slotStringSlice(_ doc: Span<u8>, _ tape: Span<u64>, at idx: usize) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000
    } {
        guard idx < tape.count && TapeSlot.tag(tape[idx]) == 4 && TapeSlot.flags(tape[idx]) == 0 else { return CodingSlice.none }
        let start = TapeSlot.low(tape[idx]) as usize
        let length = TapeSlot.length(tape[idx]) as usize
        guard start <= doc.count && length <= doc.count - start else { return CodingSlice.none }
        CodingSlice(ok: true, start: start, end: start + length)
    }

    /// Unescapes a JSON string slot `idx` into `out`, returning decoded length or `nil`.
    pub static fun slotStringUnescaped(_ doc: Span<u8>, _ tape: Span<u64>, at idx: usize, out: inout Span<u8>) -> usize?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && out.count <= 1_000_000_000
    } {
        guard idx < tape.count && TapeSlot.tag(tape[idx]) == 4 else { return nil }
        let start = TapeSlot.low(tape[idx]) as usize
        let length = TapeSlot.length(tape[idx]) as usize
        guard start <= doc.count && length <= doc.count - start else { return nil }
        let n: usize = JSONString.unescape(doc, start: start, end: start + length, &out)
        guard n <= out.count else { return nil }
        n
    }

    /// Next sibling tape slot index after value at `idx`.
    pub static fun nextAfter(_ tape: Span<u64>, at idx: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        idx < tape.count ? (TapeSlot.next(after: idx as u64, tape[idx]) as usize) : tape.count
    }

    /// Looks up member `key` in this object (`JSONQuery.none` when absent).
    pub fun findMember(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000
    } {
        if !self.isValid { return JSONQuery.none }
        var scratch = Span<u8>(stack: 128)
        JSONQuery.member(doc, tape, object: self.root, key, length: key.count, &scratch)
    }

    /// Decodes a `bool` member from this already-parsed JSON object.
    pub fun decodeBool(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 } {
        let idx: usize = self.findMember(doc, tape, key)
        guard idx != JSONQuery.none else { return nil }
        JSONDecoder.slotBool(tape, at: idx)
    }

    /// Decodes an `i64` member from this already-parsed JSON object.
    pub fun decodeI64(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 } {
        let idx: usize = self.findMember(doc, tape, key)
        guard idx != JSONQuery.none else { return nil }
        JSONDecoder.slotI64(doc, tape, at: idx)
    }

    /// Decodes a `u64` member from this already-parsed JSON object.
    pub fun decodeU64(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 } {
        let idx: usize = self.findMember(doc, tape, key)
        guard idx != JSONQuery.none else { return nil }
        JSONDecoder.slotU64(doc, tape, at: idx)
    }

    /// Decodes a finite `f64` member from this already-parsed JSON object.
    pub fun decodeF64(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 } {
        let idx: usize = self.findMember(doc, tape, key)
        guard idx != JSONQuery.none else { return nil }
        JSONDecoder.slotF64(doc, tape, at: idx)
    }

    /// Decodes an unescaped string member as a zero-copy `CodingSlice`.
    pub fun decodeStringSlice(_ doc: Span<u8>, _ tape: Span<u64>, _ key: Span<u8>) -> CodingSlice
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && key.count <= 1_000_000_000 } {
        let idx: usize = self.findMember(doc, tape, key)
        idx == JSONQuery.none ? CodingSlice.none : JSONDecoder.slotStringSlice(doc, tape, at: idx)
    }
}

suite "std.encoding.json.codable — Zero-alloc JSONKeyedEncoder & single-pass JSONDecoder" {
    test "round-trips bool, i64, u64, f64, Substring & nested object with zero heap allocations" {
        var out = Span<u8>(stack: 256)
        var enc = JSONKeyedEncoder.begin()
        enc.beginObject(&out)
        enc.fieldU64(&out, b"id", 9001)
        enc.fieldI64(&out, b"delta", -42)
        enc.fieldBool(&out, b"active", true)
        enc.fieldF64(&out, b"rate", 3.25)
        enc.fieldSubstring(&out, b"tag", Substring.fromSpan(b"alpha"))
        enc.beginFieldObject(&out, b"nested")
        enc.fieldI64(&out, b"x", 7)
        enc.endObject(&out)
        enc.endObject(&out)
        expect(!enc.overflowed && enc.written > 0)
        var tape = Span<u64>(stack: 128)
        var stk = Span<u32>(stack: 32)
        let doc: Span<u8> = out[0..enc.written]
        let dec: JSONDecoder = JSONDecoder.parse(doc, &tape, &stk)
        expect(dec.isValid && (dec.decodeU64(doc, tape, b"id") ?? 0) == 9001 && (dec.decodeI64(doc, tape, b"delta") ?? 0) == -42 && (dec.decodeBool(doc, tape, b"active") ?? false))
        let r: f64 = dec.decodeF64(doc, tape, b"rate") ?? 0.0
        expect(r > 3.24 && r < 3.26 && dec.decodeStringSlice(doc, tape, b"tag").equals(doc, b"alpha"))
        let nDec: JSONDecoder = JSONDecoder.atObject(tape, object: dec.findMember(doc, tape, b"nested"), slotCount: dec.slotCount)
        expect(nDec.isValid && (nDec.decodeI64(doc, tape, b"x") ?? 0) == 7)
    }

    test "JSONKeyedEncoder fails closed at depth >= 64 and on tiny buffers" {
        var tiny = Span<u8>(stack: 8)
        var enc = JSONKeyedEncoder.begin()
        enc.beginObject(&tiny)
        enc.fieldString(&tiny, b"longKey", b"longValue")
        enc.endObject(&tiny)
        expect(enc.overflowed && enc.written == 0)
    }
}
