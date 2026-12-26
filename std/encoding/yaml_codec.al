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
use al.std.encoding.config_codec
use al.std.encoding.json.builder
use al.std.encoding.scalar_codec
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
        if self.overflowed || self.depth > 64 || !ConfigScalarEmit.isSafeKey(key) {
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
        if self.overflowed || self.depth >= 64 || !ConfigScalarEmit.isSafeKey(key) {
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
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendBoolLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits `<indent>key: -123\n`.
    pub mutating fun fieldI64(out: inout Span<u8>, _ key: Span<u8>, _ value: i64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendI64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits `<indent>key: 123\n`.
    pub mutating fun fieldU64(out: inout Span<u8>, _ key: Span<u8>, _ value: u64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendU64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits `<indent>key: 12.34\n`.
    pub mutating fun fieldF64(out: inout Span<u8>, _ key: Span<u8>, _ value: f64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendF64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits `<indent>key: "escaped"\n` (JSON-quoted YAML double-quoted scalar prevents newline/key injection).
    pub mutating fun fieldString(out: inout Span<u8>, _ key: Span<u8>, _ value: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 && value.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendStringLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }

    /// Emits `<indent>key: "escaped"\n` from a borrowed `Substring` (zero heap).
    pub mutating fun fieldSubstring(out: inout Span<u8>, _ key: Span<u8>, _ value: Substring)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed {
            let p: usize = ConfigScalarEmit.appendSubstringLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count)
        }
    }
}

/// Zero-allocation single-pass YAML mapping decoder and entry helpers (`proven`, `no_alloc`).
pub struct YAMLDecoder: Sendable {
    /// Required indentation column (`0` for root mapping).
    pub let targetIndent: usize
    /// Optional parent mapping key scoping nested indentation blocks (`Substring.empty` = root).
    pub let targetSection: Substring

    /// Creates a decoder scoped to indentation column `indent` (`0` = root).
    pub static fun root(indent: usize = 0) -> YAMLDecoder
    spec { effects no_alloc, no_recursion } {
        YAMLDecoder(targetIndent: indent, targetSection: Substring.empty)
    }

    /// Creates a decoder scoped strictly to entries nested directly under top-level mapping `section:`
    /// (prevents cross-section leakage between sibling indented blocks like `a:\n  port: 1\nb:\n  port: 2`).
    pub static fun section(_ name: Span<u8>, indent: usize = 2) -> YAMLDecoder
    spec { effects no_alloc, no_recursion } {
        YAMLDecoder(targetIndent: indent, targetSection: Substring.fromSpan(name))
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

    /// Decodes `e`'s plain or quoted string value into `out` (unescaping `"a\nb"` cleanly);
    /// returns decoded length or `out.count +% 1` on syntax/capacity error.
    pub static fun entryUnescapedString(_ doc: Span<u8>, _ e: YAMLEntry, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        if e.valueStart >= e.valueEnd { return out.count +% 1 }
        let first: u8 = doc[e.valueStart]
        if first == '"' || first == '\'' {
            return ConfigScalarEmit.decodeQuotedString(doc, start: e.valueStart, end: e.valueEnd, &out)
        }
        let n: usize = e.valueEnd -% e.valueStart
        if n > out.count { return out.count +% 1 }
        for i in 0..n { out[i] = doc[e.valueStart +% i] }
        n
    }

    /// Decodes `e`'s plain or quoted string value as a zero-copy `CodingSlice`.
    pub static fun entryStringSlice(_ doc: Span<u8>, _ e: YAMLEntry) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        if e.valueStart >= e.valueEnd { return CodingSlice.none }
        let first: u8 = doc[e.valueStart]
        if first == '"' || first == '\'' {
            if ConfigScalarEmit.validateQuotedString(doc, start: e.valueStart, end: e.valueEnd) == 0 {
                return CodingSlice.none
            }
            return CodingSlice(ok: true, start: e.valueStart +% 1, end: e.valueEnd -% 1)
        }
        CodingSlice(ok: true, start: e.valueStart, end: e.valueEnd)
    }

    private static fun updateSectionScope(
        _ doc: Span<u8>, _ e: YAMLEntry, targetIndent: usize, targetSection: Substring,
        inSec: inout Span<u8>, parentIndent: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && inSec.count >= 1 && parentIndent.count >= 1 } {
        if targetSection.isEmpty { return }
        if e.kind == YAMLLineKind.mapping && e.indent < targetIndent {
            let matches: bool = e.valueStart == e.valueEnd
                && Substring.fromRange(doc, from: e.keyStart, to: e.keyEnd) == targetSection
            inSec[0] = matches ? 1 : 0
            parentIndent[0] = e.indent
        } else if inSec[0] != 0 && e.indent <= parentIndent[0] {
            inSec[0] = 0
        }
    }

    /// Finds the last mapping entry matching `key` within `self.targetSection` (or root at `self.targetIndent`),
    /// enforcing strict parent-mapping scope isolation when descending into nested blocks.
    pub fun findEntry(_ doc: Span<u8>, _ key: Span<u8>) -> YAMLEntry
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000
    } {
        var pos: usize = 0
        var inSec = Span<u8>(stack: 1)
        inSec[0] = self.targetSection.isEmpty ? 1 : 0
        var secParentIndent = Span<usize>(stack: 1)
        secParentIndent[0] = 0
        var found = YAMLEntry(kind: YAMLLineKind.eof, indent: 0, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: 0)
        while pos < doc.count limit 65_536 {
            let e: YAMLEntry = YAML.nextEntry(doc, from: pos, end: doc.count)
            if e.kind == YAMLLineKind.eof { break }
            if e.kind == YAMLLineKind.invalid {
                return YAMLEntry(kind: YAMLLineKind.invalid, indent: 0, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: e.nextOffset)
            }
            YAMLDecoder.updateSectionScope(doc, e, targetIndent: self.targetIndent, targetSection: self.targetSection, &inSec, &secParentIndent)
            if inSec[0] != 0 && e.kind == YAMLLineKind.mapping && e.indent == self.targetIndent && YAMLDecoder.entryKeyEquals(doc, e, key) {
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

    /// Decodes a string key into `out` (unescaping `"a\nb"` cleanly); returns decoded length or `out.count +% 1`.
    pub fun decodeString(_ doc: Span<u8>, _ key: Span<u8>, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        let e: YAMLEntry = self.findEntry(doc, key)
        guard e.kind == YAMLLineKind.mapping && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return out.count +% 1 }
        YAMLDecoder.entryUnescapedString(doc, e, &out)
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
    test "round-trips bool, i64, u64, f64, escaped strings & parent-mapping scope isolation" {
        var out = Span<u8>(stack: 256)
        var enc = YAMLEncoder.begin()
        enc.fieldU64(&out, b"port", 9090)
        enc.fieldI64(&out, b"drift", -7)
        enc.fieldBool(&out, b"enabled", true)
        enc.fieldF64(&out, b"ratio", 1.75)
        enc.fieldString(&out, b"msg", b"safe\nadmin: true")
        enc.beginMapping(&out, b"alpha")
        enc.fieldU64(&out, b"port", 1111)
        enc.endMapping()
        enc.beginMapping(&out, b"beta")
        enc.fieldU64(&out, b"port", 2222)
        enc.endMapping()
        expect(!enc.overflowed && enc.written > 0)

        let doc: Span<u8> = out[0..enc.written]
        let dec: YAMLDecoder = YAMLDecoder.root()
        expect((dec.decodeU64(doc, b"port") ?? 0) == 9090)
        expect((dec.decodeI64(doc, b"drift") ?? 0) == -7)
        expect(dec.decodeBool(doc, b"enabled") ?? false)
        let r: f64 = dec.decodeF64(doc, b"ratio") ?? 0.0
        expect(r > 1.74 && r < 1.76)
        // Escaped string round-trips verbatim and does NOT inject top-level keys!
        var msgOut = Span<u8>(stack: 32)
        let msgLen: usize = dec.decodeString(doc, b"msg", &msgOut)
        expect(msgLen == 16 && msgOut[0] == 's' && msgOut[4] == '\n' && msgOut[5] == 'a')
        expect(dec.decodeBool(doc, b"admin") == nil)
        // Parent-mapping scope isolation: alpha.port == 1111, beta.port == 2222!
        expect((YAMLDecoder.section(b"alpha").decodeU64(doc, b"port") ?? 0) == 1111)
        expect((YAMLDecoder.section(b"beta").decodeU64(doc, b"port") ?? 0) == 2222)
        expect(YAMLDecoder.section(b"gamma").decodeU64(doc, b"port") == nil)
    }
}
