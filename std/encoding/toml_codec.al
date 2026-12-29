/// Zero-allocation Swift-style TOML v1.0 encoder & single-pass section-aware decoder (`proven`, `no_alloc`).
///
/// Built on `al.std.encoding.toml` (`TOML.nextEntry`, `TOML.unquoteSlice`, `TOML.unquoteString`) and `ScalarCodec`:
/// - `TOMLEncoder` validates keys (rejecting newline/injection payloads) and writes directly into `Span<u8>`.
/// - `TOMLDecoder` decodes root or `[section]` key-value entries with exact `bool`/`i64`/`u64` (incl. hex/oct/bin & `_`),
///   `f64`, zero-copy `Substring?` (`decodeSubstring`), and full TOML v1.0 escape-decoded `String?` (`decodeOwnedString`).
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

use al.std.encoding.config_codec
use al.std.encoding.json.builder
use al.std.encoding.scalar_codec
use al.std.encoding.toml
use al.std.text.string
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
    spec { effects no_alloc, no_recursion } { TOMLEncoder(pos: start, overflowed: false) }

    /// Returns `true` iff `name` is a safe non-empty bare TOML key / dotted table name (`[A-Za-z0-9_.-]+`).
    pub static fun isSafeKey(_ name: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } { ConfigScalarEmit.isSafeKey(name) }

    private mutating fun commit(_ nextPos: usize, cap: usize)
    spec { effects no_alloc, no_recursion } {
        guard !self.overflowed, nextPos <= cap else { self.overflowed = true
            return }
        self.pos = nextPos
    }

    private mutating fun writeKeyPrefix(out: inout Span<u8>, _ key: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        guard !self.overflowed, TOMLEncoder.isSafeKey(key) else { self.overflowed = true
            return }
        var o: usize = JSONBuilder.raw(&out, at: self.pos, key)
        o = JSONBuilder.raw(&out, at: o, b" = ")
        self.commit(o, cap: out.count)
    }

    /// Writes a TOML `[name]\n` table header (fails closed if `name` contains unsafe characters).
    pub mutating fun table(out: inout Span<u8>, _ name: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && name.count <= 1_000_000_000 } {
        guard !self.overflowed, TOMLEncoder.isSafeKey(name) else { self.overflowed = true
            return }
        var o: usize = JSONBuilder.byte(&out, at: self.pos, '[')
        o = JSONBuilder.raw(&out, at: o, name)
        o = JSONBuilder.raw(&out, at: o, b"]\n")
        self.commit(o, cap: out.count)
    }

    /// Writes a TOML `[[name]]\n` array-of-tables header.
    pub mutating fun arrayTable(out: inout Span<u8>, _ name: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && name.count <= 1_000_000_000 } {
        guard !self.overflowed, TOMLEncoder.isSafeKey(name) else { self.overflowed = true
            return }
        var o: usize = JSONBuilder.raw(&out, at: self.pos, b"[[")
        o = JSONBuilder.raw(&out, at: o, name)
        o = JSONBuilder.raw(&out, at: o, b"]]\n")
        self.commit(o, cap: out.count)
    }

    /// Emits `key = true|false\n`.
    pub mutating fun fieldBool(out: inout Span<u8>, _ key: Span<u8>, _ value: bool)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendBoolLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }

    /// Emits `key = -123\n`.
    pub mutating fun fieldI64(out: inout Span<u8>, _ key: Span<u8>, _ value: i64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendI64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }

    /// Emits `key = 123\n`.
    pub mutating fun fieldU64(out: inout Span<u8>, _ key: Span<u8>, _ value: u64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendU64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }

    /// Emits `key = 12.34\n`.
    pub mutating fun fieldF64(out: inout Span<u8>, _ key: Span<u8>, _ value: f64)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendF64Line(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }

    /// Emits `key = "escaped"\n`.
    pub mutating fun fieldString(out: inout Span<u8>, _ key: Span<u8>, _ value: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 && value.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendStringLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }

    /// Emits `key = "escaped"\n` from a borrowed `Substring` (zero heap).
    pub mutating fun fieldSubstring(out: inout Span<u8>, _ key: Span<u8>, _ value: Substring)
    spec { effects no_alloc, no_recursion; requires out.count <= 1_000_000_000 && key.count <= 1_000_000_000 } {
        self.writeKeyPrefix(&out, key)
        if !self.overflowed { let p: usize = ConfigScalarEmit.appendSubstringLine(&out, at: self.pos, value)
            self.commit(p, cap: out.count) }
    }
}

/// Zero-allocation, section-aware TOML v1.0 decoder and single-pass entry helpers (`proven`, `no_alloc`).
pub struct TOMLDecoder: Sendable {
    /// Target `[section]` name (`Substring.empty` = root table before any `[section]`).
    pub let targetSection: Substring

    /// Decoder scoped to the root TOML table.
    pub static var root: TOMLDecoder spec { effects no_alloc, no_recursion } { TOMLDecoder(targetSection: Substring.empty) }

    /// Creates a decoder scoped to `[name]`.
    pub static fun section(_ name: Span<u8>) -> TOMLDecoder
    spec { effects no_alloc, no_recursion } { TOMLDecoder(targetSection: Substring(name)) }

    /// Returns `true` iff `e`'s key equals `key` (stripping outer quotes if quoted).
    pub static fun entryKeyEquals(_ doc: Span<u8>, _ e: TOMLEntry, _ key: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.keyStart <= e.keyEnd && e.keyEnd <= doc.count } {
        ScalarCodec.unquotedSlice(doc, start: e.keyStart, end: e.keyEnd).equals(doc, key)
    }

    /// Returns `true` iff table header `e` matches `sectionName`.
    pub static fun tableMatches(_ doc: Span<u8>, _ e: TOMLEntry, _ sectionName: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.keyStart <= e.keyEnd && e.keyEnd <= doc.count } {
        doc[e.keyStart..e.keyEnd] == sectionName
    }

    /// Decodes `e`'s value as a `bool` (`true`/`false`), or `nil`.
    pub static fun entryBool(_ doc: Span<u8>, _ e: TOMLEntry) -> bool?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        ScalarCodec.parseBool(doc, start: e.valueStart, end: e.valueEnd)
    }

    private static fun isValidZeroPrefixInt(_ doc: Span<u8>, at p: usize, end limit: usize, signed: bool, allowRadix: bool) -> bool
    spec { effects no_alloc, no_recursion; requires p +% 1 < limit && limit <= doc.count && doc.count <= 1_000_000_000 } {
        switch doc[p +% 1] {
            case 'x', 'o', 'b' { allowRadix && !signed && p +% 2 < limit && doc[p +% 2] != '_' && doc[limit -% 1] != '_' }
            default { false }
        }
    }

    /// Validates TOML v1.0 integer syntax: rejects leading zeros (`01`, `-01`), uppercase radix (`0X1`, `0B1`, `0O1`),
    /// signed radix (`+0x1`, `-0x1`), and invalid underscore placement (`_1`, `1_`).
    private static fun isValidTOMLInt(_ doc: Span<u8>, start: usize, end limit: usize, allowSign: bool, allowRadix: bool) -> bool
    spec { effects no_alloc, no_recursion; requires start <= limit && limit <= doc.count && doc.count <= 1_000_000_000 } {
        guard start < limit else { return false }
        var p: usize = start
        let signed: bool = doc[p] == '+' || doc[p] == '-'
        if signed {
            guard allowSign, p +% 1 < limit else { return false }
            p +%= 1
        }
        if p +% 1 < limit && doc[p] == '0' {
            return TOMLDecoder.isValidZeroPrefixInt(doc, at: p, end: limit, signed: signed, allowRadix: allowRadix)
        }
        doc[p] != '_' && doc[limit -% 1] != '_'
    }

    /// Strips valid TOML v1.0 float `_` separators (strictly between two ASCII digits) into `dst`, returning length or `dst.count +% 1`.
    private static fun normalizeTOMLFloat(_ doc: Span<u8>, start: usize, end limit: usize, dst: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= doc.count && doc.count <= 1_000_000_000 && dst.count <= 128
        ensures result <= dst.count +% 1
    } {
        guard start < limit, limit -% start <= dst.count else { return dst.count +% 1 }
        var o: usize = 0
        for i in start..limit {
            let c: u8 = doc[i]
            if c == '_' {
                guard i > start, i +% 1 < limit else { return dst.count +% 1 }
                let prev: u8 = doc[i -% 1]
                let next: u8 = doc[i +% 1]
                guard prev >= '0', prev <= '9', next >= '0', next <= '9' else { return dst.count +% 1 }
            } else {
                dst[o] = c
                o +%= 1
            }
        }
        o
    }

    /// Decodes `e`'s value as a signed `i64` (TOML v1.0: supports `_` & `+`/`-`, rejects leading zeros / signed radix / uppercase radix), or `nil`.
    pub static fun entryI64(_ doc: Span<u8>, _ e: TOMLEntry) -> i64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        guard TOMLDecoder.isValidTOMLInt(doc, start: e.valueStart, end: e.valueEnd, allowSign: true, allowRadix: false) else { return nil }
        ScalarCodec.parseI64(doc, start: e.valueStart, end: e.valueEnd, allowUnderscore: true)
    }

    /// Decodes `e`'s value as an unsigned `u64` (TOML v1.0: supports lowercase `0x`/`0o`/`0b` & `_`, rejects leading zeros / uppercase or signed radix), or `nil`.
    pub static fun entryU64(_ doc: Span<u8>, _ e: TOMLEntry) -> u64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        guard TOMLDecoder.isValidTOMLInt(doc, start: e.valueStart, end: e.valueEnd, allowSign: false, allowRadix: true) else { return nil }
        ScalarCodec.parseU64(doc, start: e.valueStart, end: e.valueEnd, allowRadix: true)
    }

    /// Decodes `e`'s value as a finite `f64` (supporting TOML v1.0 `_` digit separators like `1_000.5`), or `nil`.
    pub static fun entryF64(_ doc: Span<u8>, _ e: TOMLEntry) -> f64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        var buf = Span<u8>(stack: 128)
        let n: usize = TOMLDecoder.normalizeTOMLFloat(doc, start: e.valueStart, end: e.valueEnd, &buf)
        guard n <= buf.count else { return nil }
        ScalarCodec.parseF64(buf, start: 0, end: n)
    }

    /// Zero-copy unescaped TOML string slice via `TOML.unquoteSlice` (`nil` if malformed or contains escapes).
    pub static fun entrySubstring(_ doc: Span<u8>, _ e: TOMLEntry) -> Substring?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        TOML.unquoteSlice(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s TOML string (supporting all v1.0 escapes incl. `\uXXXX`/`\UXXXXXXXX`) into a 24B SSO `String`, or `nil`.
    pub static fun entryOwnedString(_ doc: Span<u8>, _ e: TOMLEntry) -> String? {
        TOML.unquoteString(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes `e`'s quoted string value into `out` (unescaping basic `"..."` strings like `"a\nb"` and rejecting `"a" junk "b"`).
    /// Returns decoded byte length, or `out.count +% 1` if malformed or `out` is too small.
    pub static fun entryUnescapedString(_ doc: Span<u8>, _ e: TOMLEntry, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        ConfigScalarEmit.decodeQuotedString(doc, start: e.valueStart, end: e.valueEnd, &out)
    }

    /// Decodes `e`'s quoted string value as a zero-copy `CodingSlice` (`CodingSlice.none` if malformed or contains junk `"a" junk "b"`).
    pub static fun entryStringSlice(_ doc: Span<u8>, _ e: TOMLEntry) -> CodingSlice
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 && e.valueStart <= e.valueEnd && e.valueEnd <= doc.count } {
        guard ConfigScalarEmit.validateQuotedString(doc, start: e.valueStart, end: e.valueEnd) != 0 else { return CodingSlice.none }
        CodingSlice(ok: true, start: e.valueStart +% 1, end: e.valueEnd -% 1)
    }

    /// Finds the last `key = value` entry in `self.targetSection` (returns invalid entry on syntax error or miss).
    pub fun findEntry(_ doc: Span<u8>, _ key: Span<u8>) -> TOMLEntry
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        var inSec: bool = self.targetSection.isEmpty
        var pos: usize = 0
        var found = TOMLEntry(kind: TOMLLineKind.eof, keyStart: 0, keyEnd: 0, valueStart: 0, valueEnd: 0, nextOffset: 0)
        while pos < doc.count limit 65_536 {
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
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryBool(doc, e)
    }

    /// Decodes an `i64` key from this section, or `nil`.
    pub fun decodeI64(_ doc: Span<u8>, _ key: Span<u8>) -> i64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryI64(doc, e)
    }

    /// Decodes a `u64` key from this section, or `nil`.
    pub fun decodeU64(_ doc: Span<u8>, _ key: Span<u8>) -> u64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryU64(doc, e)
    }

    /// Decodes a finite `f64` key from this section, or `nil`.
    pub fun decodeF64(_ doc: Span<u8>, _ key: Span<u8>) -> f64?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOMLDecoder.entryF64(doc, e)
    }

    /// Decodes an unescaped quoted string key as a zero-copy `Substring?` via `TOML.unquoteSlice` (zero scratch buffer!).
    pub fun decodeSubstring(_ doc: Span<u8>, _ key: Span<u8>) -> Substring?
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOML.unquoteSlice(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes a quoted string key (including all TOML v1.0 escapes) into a 24B SSO `String?` via `TOML.unquoteString` (zero caller scratch!).
    pub fun decodeOwnedString(_ doc: Span<u8>, _ key: Span<u8>) -> String? {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return nil }
        TOML.unquoteString(doc, start: e.valueStart, end: e.valueEnd)
    }

    /// Decodes a quoted string key into `out` (unescaping `"a\nb"` cleanly); returns decoded length or `out.count +% 1`.
    pub fun decodeString(_ doc: Span<u8>, _ key: Span<u8>, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count +% 1
    } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return out.count +% 1 }
        TOMLDecoder.entryUnescapedString(doc, e, &out)
    }

    /// Decodes a quoted string key as a zero-copy `CodingSlice`.
    pub fun decodeStringSlice(_ doc: Span<u8>, _ key: Span<u8>) -> CodingSlice
    spec { effects no_alloc, no_recursion; requires doc.count <= 1_000_000_000 } {
        let e: TOMLEntry = self.findEntry(doc, key)
        guard e.kind == TOMLLineKind.keyValue, e.valueStart <= e.valueEnd, e.valueEnd <= doc.count else { return CodingSlice.none }
        TOMLDecoder.entryStringSlice(doc, e)
    }
}

suite "std.encoding.toml_codec — Zero-alloc TOMLEncoder & section-aware TOMLDecoder" {
    test "round-trips root & [section] entries, zero-copy Substring/SSO String, float underscores & rejects TOML v1.0 violations" {
        var out = Span<u8>(stack: 256)
        var enc = TOMLEncoder.begin()
        enc.fieldU64(&out, b"version", 2)
        enc.table(&out, b"server")
        enc.fieldU64(&out, b"port", 8443)
        enc.fieldI64(&out, b"offset", -15)
        enc.fieldBool(&out, b"tls", true)
        enc.fieldF64(&out, b"timeout", 2.5)
        enc.fieldSubstring(&out, b"host", "127.0.0.1")
        enc.fieldString(&out, b"note", b"a\nb")
        expect(!enc.overflowed && enc.written > 0)

        let doc: Span<u8> = out[0..enc.written]
        expect((TOMLDecoder.root.decodeU64(doc, b"version") ?? 0) == 2)
        let srv: TOMLDecoder = TOMLDecoder.section(b"server")
        expect((srv.decodeU64(doc, b"port") ?? 0) == 8443 && (srv.decodeI64(doc, b"offset") ?? 0) == -15 && (srv.decodeBool(doc, b"tls") ?? false))
        let t: f64 = srv.decodeF64(doc, b"timeout") ?? 0.0
        expect(t > 2.49 && t < 2.51)
        expect(srv.decodeStringSlice(doc, b"host").equals(doc, b"127.0.0.1"))
        if let hSub = srv.decodeSubstring(doc, b"host") { expect(hSub == "127.0.0.1") } else { expect(false) }
        if let nStr = srv.decodeOwnedString(doc, b"note") {
            expect(nStr.count == 3 && nStr.byteAt(0) == 'a' && nStr.byteAt(1) == '\n' && nStr.byteAt(2) == 'b')
            nStr.release()
        } else { expect(false) }
        var noteOut = Span<u8>(stack: 16)
        let noteLen: usize = srv.decodeString(doc, b"note", &noteOut)
        expect(noteLen == 3 && noteOut[0..noteLen] == b"a\nb")

        // Regression: float underscores (`1_000.5`), reject two-quote junk, leading-zero/uppercase/signed radix ints, and `..` keys!
        let extra: Span<u8> = "f = 1_000.5\njunk = \"a\" junk \"b\"\nlead = 01\nuphex = 0X10\nsignhex = -0x10\nokhex = 0x1_0\n"
        let rootDec: TOMLDecoder = TOMLDecoder.root
        let fVal: f64 = rootDec.decodeF64(extra, b"f") ?? 0.0
        expect(fVal > 1000.4 && fVal < 1000.6 && !rootDec.decodeStringSlice(extra, b"junk").ok)
        expect(rootDec.decodeI64(extra, b"lead") == nil && rootDec.decodeU64(extra, b"lead") == nil)
        expect(rootDec.decodeU64(extra, b"uphex") == nil && rootDec.decodeI64(extra, b"signhex") == nil && (rootDec.decodeU64(extra, b"okhex") ?? 0) == 16)

        // Key injection & invalid dotted key attempts fail closed!
        var bad = TOMLEncoder.begin()
        bad.fieldString(&out, b"k = 1\n[evil]\nx", b"v")
        expect(bad.overflowed && bad.written == 0)
        var badDot = TOMLEncoder.begin()
        badDot.table(&out, b"a..b")
        expect(badDot.overflowed && badDot.written == 0)
    }
}
