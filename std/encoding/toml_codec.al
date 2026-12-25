/// Zero-allocation Swift-style TOML v1.0 encoder & single-pass section-aware decoder (`proven`, `no_alloc`).
///
/// Built on `al.std.encoding.toml` (`TOML.nextEntry`) and `ScalarCodec`:
/// - `TOMLEncoder` validates keys (rejecting newline/injection payloads) and writes directly into `Span<u8>`.
/// - `TOMLDecoder` decodes root or `[section]` key-value entries with exact `bool`/`i64`/`u64` (incl. hex/oct/bin & `_`),
///   `f64`, and basic/literal string support, plus direct single-pass helpers for synthesized `Decodable`.
///
/// ```al
/// var out = Span<u8>(stack: 128)
/// var enc = TOMLEncoder.begin()
/// enc.table(&out, b"server")
/// enc.fieldU64(&out, b"port", 8080)
/// enc.fieldBool(&out, b"tls", true)
/// expect(!enc.overflowed && (TOMLDecoder.section(b"server").decodeU64(out[0..enc.written], b"port") ?? 0) == 8080)
/// ```
proven mod al.std.encoding.toml_codec

use al.std.core.bytes
use al.std.encoding.json.builder
use al.std.encoding.json.json_string
use al.std.encoding.scalar_codec
use al.std.encoding.toml
use al.std.text.substring

/// Zero-allocation streaming TOML v1.0 writer over a caller-provided `Span<u8>` (`proven`, `no_alloc`).
/// Validates bare keys and fails closed (`overflowed = true`) on injection characters or buffer overflow.
pub struct TOMLEncoder: Sendable {
    /// Current byte cursor into `out`.
    pub var pos: usize
    /// `true` iff any write exceeded capacity or received an invalid key/table name.
    pub var overflowed: bool

    /// Number of bytes written (`0` if `overflowed`).
    pub var written: usize { self.overflowed ? 0 : self.pos }

    /// Creates a fresh TOML encoder starting at `start`.
    pub static fun begin(at start: usize = 0) -> TOMLEncoder
    spec { effects no_alloc, no_recursion } {
        TOMLEncoder(pos: start, overflowed: false)
    }

    /// Returns `true` iff `name` is a safe non-empty bare TOML key / dotted table name (`[A-Za-z0-9_.-]+`).
    pub static fun isSafeKey(_ name: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if name.count == 0 { return false }
        for i in 0..name.count {
            let c: u8 = name[i]
            let ok: bool = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
                || c == '_' || c == '-' || c == '.'
            if !ok { return false }
        }
        true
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
        if self.overflowed || !TOMLEncoder.isSafeKey(key) {
            self.overflowed = true
            return
        }
        var o: usize = JSONBuilder.raw(&out, at: self.pos, key)
        o = JSONBuilder.raw(&out, at: o, b" = ")
        self.commit(o, cap: out.count)
    }

    /// Writes a TOML `[name]\n` table header (fails closed if `name` contains unsafe characters).
    pub mutating fun table(out: inout Span<u8>, _ name: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && name.count <= 1_000_000_000 } {
        if self.overflowed || !TOMLEncoder.isSafeKey(name) {
            self.overflowed = true
            return
        }
        var o: usize = JSONBuilder.byte(&out, at: self.pos, '[')
        o = JSONBuilder.raw(&out, at: o, name)
        o = JSONBuilder.raw(&out, at: o, b"]\n")
        self.commit(o, cap: out.count)
    }

    /// Writes a TOML `[[name]]\n` array-of-tables header.
    pub mutating fun arrayTable(out: inout Span<u8>, _ name: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && name.count <= 1_000_000_000 } {
        if self.overflowed || !TOMLEncoder.isSafeKey(name) {
            self.overflowed = true
            return
        }
        var o: usize = JSONBuilder.raw(&out, at: self.pos, b"[[")
        o = JSONBuilder.raw(&out, at: o, name)
        o = JSONBuilder.raw(&out, at: o, b"]]\n")
        self.commit(o, cap: out.count)
    }

    /// Emits `key = true|false\n`.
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

    /// Emits `key = -123\n`.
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

    /// Emits `key = 123\n`.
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

    /// Emits `key = 12.34\n`.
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

    /// Emits `key = "escaped"\n`.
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

    /// Emits `key = "escaped"\n` from a borrowed `Substring` (zero heap).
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

/// Zero-allocation, section-aware TOML v1.0 decoder and single-pass entry helpers (`proven`, `no_alloc`).
pub struct TOMLDecoder: Sendable {
    /// Target `[section]` name (`Substring.empty` = root table before any `[section]`).
    pub let targetSection: Substring

    /// Creates a decoder scoped to the root TOML table.
    pub static fun root() -> TOMLDecoder
    spec { effects no_alloc, no_recursion } {
        TOMLDecoder(targetSection: Substring.empty)
    }

    /// Creates a decoder scoped to `[name]`.
    pub static fun section(_ name: Span<u8>) -> TOMLDecoder
    spec { effects no_alloc, no_recursion } {
        TOMLDecoder(targetSection: Substring.fromSpan(name))
    }

    /// Returns `true` iff `e`'s key equals `key` (stripping outer quotes if quoted).
    pub static fun entryKeyEquals(_ doc: Span<u8>, _ e: TOMLEntry, _ key: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.keyStart <= e.keyEnd && e.keyEnd <= doc.count
    } {
        let sl: CodingSlice = ScalarCodec.unquotedSlice(doc, start: e.keyStart, end: e.keyEnd)
        sl.equals(doc, key)
    }

    /// Returns `true` iff table header `e` matches `sectionName`.
    pub static fun tableMatches(_ doc: Span<u8>, _ e: TOMLEntry, _ sectionName: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.keyStart <= e.keyEnd && e.keyEnd <= doc.count
    } {
        Bytes.equals(doc, at: e.keyStart, len: e.keyEnd -% e.keyStart, sectionName)
    }

    /// Decodes `e`'s value as a `bool` (`true`/`false`), or `nil`.
    pub static fun entryBool(_ doc: Span<u8>, _ e: TOMLEntry) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseBool(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s value as a signed `i64` (supports `_` separators & optional `+`/`-`), or `nil`.
    pub static fun entryI64(_ doc: Span<u8>, _ e: TOMLEntry) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseI64(doc, start: e.valueStart, end: e.valueEnd, allowUnderscore: true)
    }

    /// Decodes `e`'s value as an unsigned `u64` (supports `0x`/`0o`/`0b` & `_` separators), or `nil`.
    pub static fun entryU64(_ doc: Span<u8>, _ e: TOMLEntry) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseU64(doc, start: e.valueStart, end: e.valueEnd, allowRadix: true)
    }

    /// Decodes `e`'s value as a finite `f64`, or `nil`.
    pub static fun entryF64(_ doc: Span<u8>, _ e: TOMLEntry) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        ScalarCodec.parseF64(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s quoted string value as a zero-copy `CodingSlice` (`CodingSlice.none` if not quoted).
    pub static fun entryStringSlice(_ doc: Span<u8>, _ e: TOMLEntry) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count
    } {
        if e.valueEnd < e.valueStart +% 2 { return CodingSlice.none }
        let q: u8 = doc[e.valueStart]
        if (q != '"' && q != '\'') || doc[e.valueEnd -% 1] != q { return CodingSlice.none }
        CodingSlice(ok: true, start: e.valueStart +% 1, end: e.valueEnd -% 1)
    }

    /// Finds the last `key = value` entry in `self.targetSection` (returns invalid entry on syntax error or miss).
    pub fun findEntry(_ doc: Span<u8>, _ key: Span<u8>) -> TOMLEntry
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000
    } {
        var inSec: bool = self.targetSection.isEmpty
        var pos: usize = 0
        var found = TOMLEntry(kind: TOMLLineKind.eof, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: 0)
        for pos < doc.count limit 65_536 {
            let e: TOMLEntry = TOML.nextEntry(doc, from: pos, end: doc.count)
            if e.kind == TOMLLineKind.eof { break }
            if e.kind == TOMLLineKind.invalid {
                return TOMLEntry(kind: TOMLLineKind.invalid, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: e.nextOffset)
            }
            if e.kind == TOMLLineKind.table || e.kind == TOMLLineKind.arrayTable {
                inSec = !self.targetSection.isEmpty && Substring.fromRange(doc, from: e.keyStart, to: e.keyEnd) == self.targetSection
            } else if inSec && e.kind == TOMLLineKind.keyValue && TOMLDecoder.entryKeyEquals(doc, e, key) {
                found = e
            }
            pos = e.nextOffset
        }
        found
    }

    /// Decodes a `bool` key from this section, or `nil`.
    pub fun decodeBool(_ doc: Span<u8>, _ key: Span<u8>) -> bool?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryBool(doc, e)
    }

    /// Decodes an `i64` key from this section, or `nil`.
    pub fun decodeI64(_ doc: Span<u8>, _ key: Span<u8>) -> i64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryI64(doc, e)
    }

    /// Decodes a `u64` key from this section, or `nil`.
    pub fun decodeU64(_ doc: Span<u8>, _ key: Span<u8>) -> u64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryU64(doc, e)
    }

    /// Decodes a finite `f64` key from this section, or `nil`.
    pub fun decodeF64(_ doc: Span<u8>, _ key: Span<u8>) -> f64?
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryF64(doc, e)
    }

    /// Decodes a quoted string key as a zero-copy `CodingSlice`.
    pub fun decodeStringSlice(_ doc: Span<u8>, _ key: Span<u8>) -> CodingSlice
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count else { return CodingSlice.none }
        TOMLDecoder.entryStringSlice(doc, e)
    }
}

suite "std.encoding.toml_codec — Zero-alloc TOMLEncoder & section-aware TOMLDecoder" {
    test "round-trips root & [section] entries and rejects key injection payloads" {
        var out = Span<u8>(stack: 256)
        var enc = TOMLEncoder.begin()
        enc.fieldU64(&out, b"version", 2)
        enc.table(&out, b"server")
        enc.fieldU64(&out, b"port", 8443)
        enc.fieldI64(&out, b"offset", -15)
        enc.fieldBool(&out, b"tls", true)
        enc.fieldF64(&out, b"timeout", 2.5)
        enc.fieldSubstring(&out, b"host", "127.0.0.1")
        expect(!enc.overflowed && enc.written > 0)

        let doc: Span<u8> = out[0..enc.written]
        expect((TOMLDecoder.root().decodeU64(doc, b"version") ?? 0) == 2)
        let srv: TOMLDecoder = TOMLDecoder.section(b"server")
        expect((srv.decodeU64(doc, b"port") ?? 0) == 8443)
        expect((srv.decodeI64(doc, b"offset") ?? 0) == -15)
        expect(srv.decodeBool(doc, b"tls") ?? false)
        let t: f64 = srv.decodeF64(doc, b"timeout") ?? 0.0
        expect(t > 2.49 && t < 2.51)
        expect(srv.decodeStringSlice(doc, b"host").equals(doc, b"127.0.0.1"))

        // Key injection attempt fails closed!
        var bad = TOMLEncoder.begin()
        bad.fieldString(&out, b"k = 1\n[evil]\nx", b"v")
        expect(bad.overflowed && bad.written == 0)
    }
}
