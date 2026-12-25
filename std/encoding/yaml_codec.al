/// Zero-allocation Swift-style YAML encoder & single-pass mapping decoder (`proven`, `no_alloc`).
///
/// Built on `al.std.encoding.yaml` (`YAML.nextEntry`) and `ScalarCodec`:
/// - `YAMLEncoder` validates keys and escapes strings cleanly (closing raw newline/key injection).
/// - `YAMLDecoder` decodes typed `bool`/`i64`/`u64`/`f64`/string mappings with zero heap allocations.
///
/// ```al
/// var out = Span<u8>(stack: 128)
/// var enc = YAMLEncoder.begin()
/// enc.fieldU64(&out, b"port", 8080)
/// enc.fieldBool(&out, b"tls", true)
/// expect(!enc.overflowed && (YAMLDecoder.root().decodeU64(out[0..enc.written], b"port") ?? 0) == 8080)
/// ```
proven mod al.std.encoding.yaml_codec

use al.std.core.bytes
use al.std.encoding.json.builder
use al.std.encoding.json.json_string
use al.std.encoding.scalar_codec
use al.std.encoding.toml_codec
use al.std.encoding.yaml
use al.std.text.substring

/// Zero-allocation indentation-aware YAML encoder over a caller-provided `Span<u8>` (`proven`, `no_alloc`).
pub struct YAMLEncoder: Sendable {
    /// Current byte cursor into `out`.
    pub var pos: usize
    /// Current indentation depth (2 spaces per level).
    pub var depth: usize
    /// `true` iff any write exceeded capacity or received an invalid key.
    pub var overflowed: bool

    /// Number of bytes written (`0` when `overflowed`).
    pub var written: usize { self.overflowed ? 0 : self.pos }

    /// Creates a fresh YAML encoder starting at `start` with indentation `depth`.
    pub static fun begin(at start: usize = 0, depth: usize = 0) -> YAMLEncoder
    spec { effects no_alloc, no_recursion } {
        YAMLEncoder(pos: start, depth: depth, overflowed: false)
    }

    private mutating fun commit(_ nextPos: usize, cap: usize)
    spec { effects no_alloc, no_recursion } {
        if self.overflowed || nextPos > cap {
            self.overflowed = true
            return
        }
        self.pos = nextPos
    }

    private mutating fun writeKeyPrefix(out: inout Span<u8>, _ key: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000
    } {
        if self.overflowed || self.depth > 64 || !TOMLEncoder.isSafeKey(key) {
            self.overflowed = true
            return
        }
        var o: usize = JSONBuilder.indent(&out, at: self.pos, depth: self.depth)
        o = JSONBuilder.raw(&out, at: o, key)
        o = JSONBuilder.raw(&out, at: o, b": ")
        self.commit(o, cap: out.count)
    }

    /// Starts a nested mapping block `key:\n` and increments indentation depth.
    pub mutating fun beginMapping(out: inout Span<u8>, _ key: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        if self.overflowed || self.depth >= 64 || !TOMLEncoder.isSafeKey(key) {
            self.overflowed = true
            return
        }
        var o: usize = JSONBuilder.indent(&out, at: self.pos, depth: self.depth)
        o = JSONBuilder.raw(&out, at: o, key)
        o = JSONBuilder.raw(&out, at: o, b":\n")
        self.commit(o, cap: out.count)
        self.depth +%= 1
    }

    /// Decrements indentation depth after a nested mapping block.
    pub mutating fun endMapping()
    spec { effects no_alloc, no_recursion } {
        if self.depth > 0 { self.depth -%= 1 }
    }

    /// Emits `<indent>key: true|false\n`.
    pub mutating fun fieldBool(out: inout Span<u8>, _ key: Span<u8>, _ value: bool)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        var o: usize = JSONBuilder.boolean(&out, at: self.pos, value)
        o = JSONBuilder.byte(&out, at: o, '\n')
        self.commit(o, cap: out.count)
    }

    /// Emits `<indent>key: -123\n`.
    pub mutating fun fieldI64(out: inout Span<u8>, _ key: Span<u8>, _ value: i64)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        var o: usize = JSONBuilder.int64(&out, at: self.pos, value)
        o = JSONBuilder.byte(&out, at: o, '\n')
        self.commit(o, cap: out.count)
    }

    /// Emits `<indent>key: 123\n`.
    pub mutating fun fieldU64(out: inout Span<u8>, _ key: Span<u8>, _ value: u64)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        var o: usize = JSONBuilder.uint64(&out, at: self.pos, value)
        o = JSONBuilder.byte(&out, at: o, '\n')
        self.commit(o, cap: out.count)
    }

    /// Emits `<indent>key: 12.34\n`.
    pub mutating fun fieldF64(out: inout Span<u8>, _ key: Span<u8>, _ value: f64)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        var o: usize = ScalarCodec.putF64(&out, at: self.pos, value)
        o = JSONBuilder.byte(&out, at: o, '\n')
        self.commit(o, cap: out.count)
    }

    /// Emits `<indent>key: "escaped"\n` (JSON-quoted YAML double-quoted scalar prevents newline/key injection).
    pub mutating fun fieldString(out: inout Span<u8>, _ key: Span<u8>, _ value: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 && value.count <= 1_000_000_000
    } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        var o: usize = JSONBuilder.string(&out, at: self.pos, value, length: value.count)
        o = JSONBuilder.byte(&out, at: o, '\n')
        self.commit(o, cap: out.count)
    }

    /// Emits `<indent>key: "escaped"\n` from a borrowed `Substring` (zero heap).
    pub mutating fun fieldSubstring(out: inout Span<u8>, _ key: Span<u8>, _ value: Substring)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if self.overflowed { return }
        self.commit(JSONBuilder.byte(&out, at: self.pos, '"'), cap: out.count)
        var tmp = Span<u8>(stack: 1)
        for i in 0..value.count {
            if self.overflowed { return }
            tmp[0] = value.byteAt(i)
            self.commit(JSONString.appendEscaped(&out, at: self.pos, tmp, length: 1), cap: out.count)
        }
        if !self.overflowed { self.commit(JSONBuilder.raw(&out, at: self.pos, b"\"\n"), cap: out.count) }
    }
}

/// Zero-allocation single-pass YAML mapping decoder and entry helpers (`proven`, `no_alloc`).
pub struct YAMLDecoder: Sendable {
    /// Required indentation column (`0` for root mapping).
    pub let targetIndent: usize

    /// Creates a decoder scoped to indentation column `indent` (`0` = root).
    pub static fun root(indent: usize = 0) -> YAMLDecoder
    spec { effects no_alloc, no_recursion } {
        YAMLDecoder(targetIndent: indent)
    }

    /// Returns `true` iff `e`'s key equals `key` (stripping outer quotes if quoted).
    pub static fun entryKeyEquals(_ doc: Span<u8>, _ e: YAMLEntry, _ key: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.keyStart <= e.keyEnd && e.keyEnd <= doc.count
    } {
        ScalarCodec.unquotedSlice(doc, start: e.keyStart, end: e.keyEnd).equals(doc, key)
    }

    /// Decodes `e`'s value as a `bool` (`true`/`false`), or `nil`.
    pub static fun entryBool(_ doc: Span<u8>, _ e: YAMLEntry) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseBool(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s value as an `i64`, or `nil`.
    pub static fun entryI64(_ doc: Span<u8>, _ e: YAMLEntry) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseI64(doc, start: e.valueStart, end: e.valueEnd, allowUnderscore: false)
    }

    /// Decodes `e`'s value as a `u64`, or `nil`.
    pub static fun entryU64(_ doc: Span<u8>, _ e: YAMLEntry) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseU64(doc, start: e.valueStart, end: e.valueEnd, allowRadix: false)
    }

    /// Decodes `e`'s value as a finite `f64`, or `nil`.
    pub static fun entryF64(_ doc: Span<u8>, _ e: YAMLEntry) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseF64(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s plain or quoted string value as a zero-copy `CodingSlice`.
    pub static fun entryStringSlice(_ doc: Span<u8>, _ e: YAMLEntry) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        if e.valueStart >= e.valueEnd { return CodingSlice.none }
        ScalarCodec.unquotedSlice(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Finds the last mapping entry matching `key` at `self.targetIndent`.
    pub fun findEntry(_ doc: Span<u8>, _ key: Span<u8>) -> YAMLEntry
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000
    } {
        var pos: usize = 0
        var found = YAMLEntry(kind: YAMLLineKind.eof, indent: 0, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: 0)
        for pos < doc.count limit 65_536 {
            let e: YAMLEntry = YAML.nextEntry(doc, from: pos, end: doc.count)
            if e.kind == YAMLLineKind.eof { break }
            if e.kind == YAMLLineKind.invalid {
                return YAMLEntry(kind: YAMLLineKind.invalid, indent: 0, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: e.nextOffset)
            }
            if e.kind == YAMLLineKind.mapping && e.indent == self.targetIndent && YAMLDecoder.entryKeyEquals(doc, e, key) {
                found = e
            }
            pos = e.nextOffset
        }
        found
    }

    /// Decodes a `bool` key at `self.targetIndent`, or `nil`.
    pub fun decodeBool(_ doc: Span<u8>, _ key: Span<u8>) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        YAMLDecoder.entryBool(doc, e)
    }

    /// Decodes an `i64` key at `self.targetIndent`, or `nil`.
    pub fun decodeI64(_ doc: Span<u8>, _ key: Span<u8>) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        YAMLDecoder.entryI64(doc, e)
    }

    /// Decodes a `u64` key at `self.targetIndent`, or `nil`.
    pub fun decodeU64(_ doc: Span<u8>, _ key: Span<u8>) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        YAMLDecoder.entryU64(doc, e)
    }

    /// Decodes a finite `f64` key at `self.targetIndent`, or `nil`.
    pub fun decodeF64(_ doc: Span<u8>, _ key: Span<u8>) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        YAMLDecoder.entryF64(doc, e)
    }

    /// Decodes a string key at `self.targetIndent` as a zero-copy `CodingSlice`.
    pub fun decodeStringSlice(_ doc: Span<u8>, _ key: Span<u8>) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return CodingSlice.none }
        YAMLDecoder.entryStringSlice(doc, e)
    }
}

suite "std.encoding.yaml_codec — Zero-alloc YAMLEncoder & YAMLDecoder" {
    test "round-trips bool, i64, u64, f64 & escaped strings without newline injection" {
        var out = Span<u8>(stack: 256)
        var enc = YAMLEncoder.begin()
        enc.fieldU64(&out, b"port", 9090)
        enc.fieldI64(&out, b"drift", -7)
        enc.fieldBool(&out, b"enabled", true)
        enc.fieldF64(&out, b"ratio", 1.75)
        enc.fieldString(&out, b"msg", b"safe\nadmin: true")
        expect(!enc.overflowed && enc.written > 0)

        let doc: Span<u8> = out[0..enc.written]
        let dec: YAMLDecoder = YAMLDecoder.root()
        expect((dec.decodeU64(doc, b"port") ?? 0) == 9090)
        expect((dec.decodeI64(doc, b"drift") ?? 0) == -7)
        expect(dec.decodeBool(doc, b"enabled") ?? false)
        let r: f64 = dec.decodeF64(doc, b"ratio") ?? 0.0
        expect(r > 1.74 && r < 1.76)
        // Newline inside value was escaped, so "admin" was NOT injected as a top-level mapping!
        expect(dec.decodeBool(doc, b"admin") == nil)
    }
}
