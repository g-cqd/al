/// `al.std.encoding.json.codec` — High-level ergonomic JSON encoder & decoder facade (`proven`, zero `unsafe`)
/// built on `al.std.encoding.json.{json,query,json_string}` and `al.std.text.string_builder`.
///
/// Designed for clean scripting & `@derive(Codable)` usage:
/// - `JSONEncoder` — streaming `StringBuilder`-backed RFC 8259 encoder (`beginObject`/`endObject`,
///   `beginArray`/`endArray`, `fieldString`, `fieldI64`, `fieldU64`, `fieldF64`, `fieldBool`, `fieldNull`)
/// - `JSONDecoder` — ergonomic `JSONTape`-backed reader (`getI64`, `getBool`, `getString`, `pointerI64`, `pointerString`)
///
/// ```al
/// let doc: Span<u8> = #"{"count":42}"#
/// expect(JSONCodec.pointerI64(doc, "/count", fallback: -1) == 42)
/// ```
proven mod al.std.encoding.json.codec

use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.text.string_builder
use al.std.text.substring

/// Streaming RFC 8259 JSON encoder backed by a RAII `StringBuilder` (auto-comma tracking via depth bitset, fail-closed at depth `>= 64`).
pub linear struct JSONEncoder {
    /// Underlying string builder accumulating UTF-8 JSON bytes.
    pub var out: StringBuilder
    /// `true` iff nesting exceeded 64 levels (fail-closed latch preventing corrupt commas).
    pub var overflowed: bool
    private var depth: u32
    private var hasItemMask: u64

    invariant { self.depth <= 64 }

    /// Creates a new JSON encoder with `capacity` initial bytes.
    pub init(capacity: usize = 256) {
        JSONEncoder(out: StringBuilder(capacity: capacity), overflowed: false, depth: 0, hasItemMask: 0)
    }

    /// Consumes and frees the underlying `StringBuilder`.
    pub consuming fun release() {
        self.out.release()
    }

    /// Borrowed `Substring` view of the encoded JSON output.
    pub fun asSubstring() -> Substring { self.out.asSubstring() }

    private mutating fun beforeItem() {
        if self.overflowed || self.depth == 0 || self.depth > 64 {
            return
        }
        let bit: u64 = (1 as u64) << ((self.depth -% 1) as u64)
        if (self.hasItemMask & bit) != 0 {
            self.out.appendByte(',')
        } else {
            self.hasItemMask |= bit
        }
    }

    private mutating fun pushContainer(_ openByte: u8) {
        if !self.overflowed && self.depth < 64 {
            self.beforeItem()
            self.out.appendByte(openByte)
            let bit: u64 = (1 as u64) << (self.depth as u64)
            self.hasItemMask &= ~bit
            self.depth +%= 1
        } else {
            self.overflowed = true
        }
    }

    private mutating fun popContainer(_ closeByte: u8) {
        if !self.overflowed && self.depth > 0 {
            self.depth -%= 1
            self.out.appendByte(closeByte)
        } else {
            self.overflowed = true
        }
    }

    /// Starts a JSON object `{`.
    pub mutating fun beginObject() { self.pushContainer('{') }

    /// Closes a JSON object `}`.
    pub mutating fun endObject() { self.popContainer('}') }

    /// Starts a JSON array `[`.
    pub mutating fun beginArray() { self.pushContainer('[') }

    /// Closes a JSON array `]`.
    pub mutating fun endArray() { self.popContainer(']') }

    private mutating fun writeKey(_ key: Span<u8>) {
        self.beforeItem()
        self.out.appendByte('"')
        self.out.appendJsonEscaped(Substring.fromSpan(key))
        self.out.append("\":")
    }

    /// Emits a named string field `"key":"escaped-value"`.
    pub mutating fun fieldString(_ key: Span<u8>, _ value: Span<u8>) {
        self.writeKey(key)
        self.out.appendByte('"')
        self.out.appendJsonEscaped(Substring.fromSpan(value))
        self.out.appendByte('"')
    }

    /// Emits a named signed integer field `"key":123`.
    pub mutating fun fieldI64(_ key: Span<u8>, _ value: i64) {
        self.writeKey(key)
        self.out.appendI64(value)
    }

    /// Emits a named unsigned integer field `"key":123`.
    pub mutating fun fieldU64(_ key: Span<u8>, _ value: u64) {
        self.writeKey(key)
        self.out.appendU64(value)
    }

    /// Emits a named fixed-precision floating-point field `"key":12.34`.
    pub mutating fun fieldF64(_ key: Span<u8>, _ value: f64, decimals: u32 = 2) {
        self.writeKey(key)
        self.out.appendFixed(value, decimals: decimals)
    }

    /// Emits a named boolean field `"key":true|false`.
    pub mutating fun fieldBool(_ key: Span<u8>, _ value: bool) {
        self.writeKey(key)
        self.out.appendBool(value)
    }

    /// Emits a named `null` field `"key":null`.
    pub mutating fun fieldNull(_ key: Span<u8>) {
        self.writeKey(key)
        self.out.append("null")
    }

    /// Emits a named nested object header `"key":{` (pair with `endObject()`).
    pub mutating fun beginFieldObject(_ key: Span<u8>) {
        if !self.overflowed && self.depth < 64 {
            self.writeKey(key)
            self.out.appendByte('{')
            let bit: u64 = (1 as u64) << (self.depth as u64)
            self.hasItemMask &= ~bit
            self.depth +%= 1
        } else {
            self.overflowed = true
        }
    }

    /// Emits a named nested array header `"key":[` (pair with `endArray()`).
    pub mutating fun beginFieldArray(_ key: Span<u8>) {
        if !self.overflowed && self.depth < 64 {
            self.writeKey(key)
            self.out.appendByte('[')
            let bit: u64 = (1 as u64) << (self.depth as u64)
            self.hasItemMask &= ~bit
            self.depth +%= 1
        } else {
            self.overflowed = true
        }
    }

    /// Appends a signed integer element to the current JSON array.
    pub mutating fun pushI64(_ value: i64) {
        self.beforeItem()
        self.out.appendI64(value)
    }

    /// Appends a string element to the current JSON array.
    pub mutating fun pushString(_ value: Span<u8>) {
        self.beforeItem()
        self.out.appendByte('"')
        self.out.appendJsonEscaped(Substring.fromSpan(value))
        self.out.appendByte('"')
    }
}

/// High-level stateless helper queries over a JSON UTF-8 byte buffer (`proven`, zero heap).
pub struct JSONCodec: Sendable {
    /// Parses `doc` and extracts an exact `i64` at RFC 6901 JSON Pointer `ptr` (e.g. `"/user/age"`), or `fallback`.
    pub static fun pointerI64(_ doc: Span<u8>, _ ptr: Span<u8>, fallback: i64 = 0) -> i64
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && ptr.count <= 1_000_000_000
    } {
        var tape = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 64)
        var scratch = Span<u8>(stack: 512)
        let parsed: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 32)
        if (parsed >> 32) != 0 {
            return fallback
        }
        let res: u64 = JSONQuery.pointer(doc, tape, ptr, length: ptr.count, &scratch)
        if (res >> 32) != (JSONQueryStatus.ok as u64) {
            return fallback
        }
        let idx = (res & 0xFFFF_FFFF) as usize
        if JSONQuery.integerStatus(doc, tape, index: idx) != 0 {
            return fallback
        }
        JSONQuery.integerValue(doc, tape, index: idx)
    }

    /// Parses `doc` and extracts a `bool` at RFC 6901 JSON Pointer `ptr` (e.g. `"/active"`), or `fallback`.
    pub static fun pointerBool(_ doc: Span<u8>, _ ptr: Span<u8>, fallback: bool = false) -> bool
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && ptr.count <= 1_000_000_000
    } {
        var tape = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 64)
        var scratch = Span<u8>(stack: 512)
        let parsed: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 32)
        if (parsed >> 32) != 0 {
            return fallback
        }
        let res: u64 = JSONQuery.pointer(doc, tape, ptr, length: ptr.count, &scratch)
        if (res >> 32) != (JSONQueryStatus.ok as u64) {
            return fallback
        }
        let idx = (res & 0xFFFF_FFFF) as usize
        if idx >= tape.count {
            return fallback
        }
        let tag: u64 = TapeSlot.tag(tape[idx])
        if tag == (JSONKind.boolTrue as u64) {
            return true
        }
        if tag == (JSONKind.boolFalse as u64) {
            return false
        }
        fallback
    }

    /// Parses `doc` and decodes a string at RFC 6901 JSON Pointer `ptr` into `out`, returning length (`0` on miss/error).
    pub static fun pointerString(_ doc: Span<u8>, _ ptr: Span<u8>, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && ptr.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        var tape = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 64)
        var scratch = Span<u8>(stack: 512)
        let parsed: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 32)
        if (parsed >> 32) != 0 {
            return 0
        }
        let res: u64 = JSONQuery.pointer(doc, tape, ptr, length: ptr.count, &scratch)
        if (res >> 32) != (JSONQueryStatus.ok as u64) {
            return 0
        }
        let idx = (res & 0xFFFF_FFFF) as usize
        if idx >= tape.count {
            return 0
        }
        let slot: u64 = tape[idx]
        if TapeSlot.tag(slot) != 4 {
            return 0
        }
        let start = TapeSlot.low(slot) as usize
        let length = TapeSlot.length(slot) as usize
        if start > doc.count || length > doc.count - start {
            return 0
        }
        let decoded: usize = JSONString.unescape(doc, start: start, end: start + length, &out)
        decoded <= out.count ? decoded : 0
    }
}

suite "std.encoding.json.codec — Ergonomic JSONEncoder & JSONCodec Pointer Queries" {
    test "encodes nested JSON with auto-commas & round-trips through JSONCodec pointers" {
        var enc = JSONEncoder(capacity: 256)
        enc.beginObject()
        enc.fieldString("name", "al-compiler")
        enc.fieldI64("version", 2026)
        enc.fieldBool("verified", true)
        enc.beginFieldArray("scores")
        enc.pushI64(10)
        enc.pushI64(42)
        enc.endArray()
        enc.beginFieldObject("meta")
        enc.fieldString("arch", "arm64")
        enc.endObject()
        enc.endObject()

        let json: Substring = enc.asSubstring()
        let expected: Span<u8> = #"{"name":"al-compiler","version":2026,"verified":true,"scores":[10,42],"meta":{"arch":"arm64"}}"#
        expect(json == expected)

        expect(JSONCodec.pointerI64(expected, "/version", fallback: -1) == 2026)
        expect(JSONCodec.pointerI64(expected, "/scores/1", fallback: -1) == 42)
        expect(JSONCodec.pointerBool(expected, "/verified", fallback: false))
        var strBuf = Span<u8>(stack: 64)
        let n: usize = JSONCodec.pointerString(expected, "/meta/arch", &strBuf)
        expect(n == 5 && strBuf[0] == 'a' && strBuf[4] == '4')
        enc.release()
    }

    test "encodes empty containers, null, u64 & escaped strings cleanly" {
        var enc = JSONEncoder(capacity: 128)
        enc.beginObject()
        enc.fieldNull("opt")
        enc.fieldU64("count", 123_456)
        enc.fieldString("quote", "a\"b\\c")
        enc.beginFieldArray("empty")
        enc.endArray()
        enc.endObject()

        let expected: Span<u8> = #"{"opt":null,"count":123456,"quote":"a\"b\\c","empty":[]}"#
        expect(enc.asSubstring() == expected)
        expect(JSONCodec.pointerI64(expected, "/count", fallback: -1) == 123_456)
        expect(JSONCodec.pointerI64(expected, "/missing", fallback: -7) == -7)
        enc.release()
    }
}
