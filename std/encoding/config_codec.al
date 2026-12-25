/// Shared Zero-Allocation Line-Based Config Scalar Encoder Helpers (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Consolidates the identical bare-key validator and scalar value-line emitters (`bool`, `i64`, `u64`, `f64`,
/// JSON-escaped `Span<u8>` & `Substring`) shared by [[TOMLEncoder]] and [[YAMLEncoder]], eliminating
/// `66` duplicated code windows while preserving zero heap allocation and injection resistance.
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// let n: usize = ConfigScalarEmit.appendU64Line(&out, at: 0, 8080)
/// expect(n == 5 && out[0] == '8' && out[4] == '\n')
/// ```
proven mod al.std.encoding.config_codec

use al.std.encoding.json.builder
use al.std.encoding.json.json_string
use al.std.encoding.scalar_codec
use al.std.text.substring

/// Stateless zero-allocation scalar line emitters shared by `TOMLEncoder` and `YAMLEncoder`.
pub struct ConfigScalarEmit: Sendable {
    /// Returns `true` iff `name` is a safe non-empty bare config key / dotted section name (`[A-Za-z0-9_.-]+`).
    pub static fun isSafeKey(_ name: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if name.count == 0 {
            return false
        }
        for i in 0..name.count {
            let c: u8 = name[i]
            let ok: bool = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
                || c == '_' || c == '-' || c == '.'
            if !ok {
                return false
            }
        }
        true
    }

    /// Appends `true\n` or `false\n` at `out[pos..)`; returns `> out.count` on overflow.
    @inline(always)
    pub static fun appendBoolLine(out: inout Span<u8>, at pos: usize, _ value: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        let o: usize = JSONBuilder.boolean(&out, at: pos, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Appends `<i64>\n` at `out[pos..)`; returns `> out.count` on overflow.
    @inline(always)
    pub static fun appendI64Line(out: inout Span<u8>, at pos: usize, _ value: i64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        let o: usize = JSONBuilder.int64(&out, at: pos, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Appends `<u64>\n` at `out[pos..)`; returns `> out.count` on overflow.
    @inline(always)
    pub static fun appendU64Line(out: inout Span<u8>, at pos: usize, _ value: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        let o: usize = JSONBuilder.uint64(&out, at: pos, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Appends `<f64>\n` at `out[pos..)`; returns `> out.count` on overflow.
    @inline(always)
    pub static fun appendF64Line(out: inout Span<u8>, at pos: usize, _ value: f64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        let o: usize = ScalarCodec.putF64(&out, at: pos, value)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Appends `"escaped"\n` at `out[pos..)`; returns `> out.count` on overflow.
    @inline(always)
    pub static fun appendStringLine(out: inout Span<u8>, at pos: usize, _ value: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000 && value.count <= 1_000_000_000
    } {
        let o: usize = JSONBuilder.string(&out, at: pos, value, length: value.count)
        JSONBuilder.byte(&out, at: o, '\n')
    }

    /// Appends `"escaped"\n` from a borrowed `Substring` at `out[pos..)`; returns `> out.count` on overflow.
    pub static fun appendSubstringLine(out: inout Span<u8>, at pos: usize, _ value: Substring) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 1_000_000_000
    } {
        var o: usize = JSONBuilder.byte(&out, at: pos, '"')
        if o > out.count {
            return o
        }
        var tmp = Span<u8>(stack: 1)
        for i in 0..value.count {
            tmp[0] = value.byteAt(i)
            o = JSONString.appendEscaped(&out, at: o, tmp, length: 1)
            if o > out.count {
                return o
            }
        }
        JSONBuilder.raw(&out, at: o, b"\"\n")
    }
}

suite "al.std.encoding.config_codec — Shared Zero-Alloc Config Scalar Emitters" {
    test "validates safe keys and emits escaped bool/i64/u64/f64/string/substring lines" {
        expect(ConfigScalarEmit.isSafeKey(b"server.port_1-a") && !ConfigScalarEmit.isSafeKey(b"bad\nkey") && !ConfigScalarEmit.isSafeKey(b""))
        var out = Span<u8>(stack: 64)
        let n1: usize = ConfigScalarEmit.appendBoolLine(&out, at: 0, true)
        let n2: usize = ConfigScalarEmit.appendI64Line(&out, at: n1, -42)
        let n3: usize = ConfigScalarEmit.appendStringLine(&out, at: n2, b"a\nb")
        expect(n1 == 5 && n2 == 9 && n3 == 16 && out[n3 -% 1] == '\n')
        var subOut = Span<u8>(stack: 32)
        let ns: usize = ConfigScalarEmit.appendSubstringLine(&subOut, at: 0, Substring.fromSpan(b"hi\"x"))
        expect(ns == 8 && subOut[0] == '"' && subOut[7] == '\n')
    }
}
