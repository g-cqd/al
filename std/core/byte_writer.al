/// Poison-latched zero-allocation byte writer for deterministic wire, text, JSON, SARIF, SBOM, lockfile,
/// and SMT-LIB2 emission (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Replaces dozens of ad-hoc `putB`/`putSlice`/`putU32`/`putU64` helpers across `std/tools/`, `std/formal/`,
/// `std/diagnostics/`, `std/bench/`, and `std/text/` with one verified writer:
/// - **Sticky overflow latch (`poisoned`):** never silently truncates; once any write exceeds `out.count`,
///   `poisoned` stays `true` until reset so callers fail closed instead of emitting partial wire payloads.
/// - **Single hoisted bounds check per batch** (`putSlice`, `putU64`, `putI64`, `putHexU64`) with `@budget(0, 0)`.
///
/// ```al
/// var buf = Span<u8>(stack: 16)
/// var w = CheckedByteWriter()
/// expect(w.putSlice(&buf, b"id=") && w.putU64(&buf, 42) && w.isHealthy && w.len == 5)
/// expect(buf[0] == 'i' && buf[3] == '4' && buf[4] == '2')
/// ```
proven mod al.std.core.byte_writer

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Poison-latched cursor for writing bytes, slices, decimal/hex integers, and JSON-escaped text into `Span<u8>`.
pub struct CheckedByteWriter: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Number of valid bytes written so far (`0 <= len <= out.count`).
    pub var len: usize
    /// Sticky overflow latch: once `true`, the buffer is truncated and callers MUST reject or grow the buffer.
    pub var poisoned: bool

    /// Creates a fresh byte writer at cursor `0` with `poisoned == false`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.len == 0 && !result.poisoned
    } {
        CheckedByteWriter(len: 0, poisoned: false)
    }

    /// Creates a byte writer starting at `offset` (or already `poisoned` if `poisoned == true`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun at(_ offset: usize, poisoned: bool) -> CheckedByteWriter
    spec { effects no_alloc, no_recursion } {
        CheckedByteWriter(len: offset, poisoned: poisoned)
    }

    /// `true` iff no write has overflowed.
    pub var isHealthy: bool { !self.poisoned }

    /// Remaining writable byte capacity inside `out` (`0` if poisoned or full).
    pub fun remaining(_ out: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        (!self.poisoned && self.len <= out.count) ? (out.count -% self.len) : 0
    }

    /// Resets cursor to `0` and clears the sticky poison latch in `O(1)`.
    pub mutating fun reset()
    spec { effects no_alloc, no_recursion } {
        self.len = 0
        self.poisoned = false
    }

    /// `TextOutputStreamable`: streams `"CheckedByteWriter(len=<n>, healthy=<true|false>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"CheckedByteWriter(len=")
            && TextStreamFmt.writeU64(to: &out, self.len as u64)
            && TextStreamFmt.writeText(to: &out, self.poisoned ? b", healthy=false)" : b", healthy=true)")
    }

    /// Formats this writer's cursor/health state into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }

    /// Appends one byte `b`; latches `poisoned = true` and returns `false` if full.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putByte(out: inout Span<u8>, _ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || self.len >= out.count {
            self.poisoned = true
            return false
        }
        out[self.len] = b
        self.len = self.len +% 1
        true
    }

    /// Appends `src[start .. start + count)` with one hoisted capacity check; latches `poisoned` on overflow or OOB `src`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putRange(out: inout Span<u8>, _ src: Span<u8>, start: usize, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || start > src.count || count > src.count -% start {
            self.poisoned = true
            return false
        }
        if self.len > out.count || count > out.count -% self.len {
            self.poisoned = true
            return false
        }
        let base: usize = self.len
        for i in 0..count {
            out[base +% i] = src[start +% i]
        }
        self.len = base +% count
        true
    }

    /// Appends the entire `src` span with one hoisted capacity check.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putSlice(out: inout Span<u8>, _ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        self.putRange(&out, src, start: 0, count: src.count)
    }

    /// Appends unsigned decimal representation of `value` (`0` .. `18446744073709551615`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putU64(out: inout Span<u8>, _ value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned {
            return false
        }
        if value == 0 {
            return self.putByte(&out, '0')
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = value
        for _ in 0..20 invariant n <= 20 {
            if v == 0 {
                break
            }
            digits[n] = ('0' as u8) +% ((v % 10) as u8)
            n +%= 1
            v = v / 10
        }
        if self.len > out.count || n > out.count -% self.len {
            self.poisoned = true
            return false
        }
        let base: usize = self.len
        for i in 0..n {
            out[base +% i] = digits[n -% 1 -% i]
        }
        self.len = base +% n
        true
    }

    /// Appends signed decimal representation of `value` (exact at `i64.min`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putI64(out: inout Span<u8>, _ value: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        if value < 0 {
            if !self.putByte(&out, '-') {
                return false
            }
            let mag: u64 = 0 -% (value as u64)
            return self.putU64(&out, mag)
        }
        self.putU64(&out, value as u64)
    }

    /// Appends lowercase hexadecimal representation of `value` (without `0x` prefix, minimum 1 digit).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun putHexU64(out: inout Span<u8>, _ value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned {
            return false
        }
        if value == 0 {
            return self.putByte(&out, '0')
        }
        let hex: Span<u8> = b"0123456789abcdef"
        var digits = Span<u8>(stack: 16)
        var n: usize = 0
        var v: u64 = value
        for _ in 0..16 invariant n <= 16 {
            if v == 0 {
                break
            }
            digits[n] = hex[(v & 0xF) as usize]
            n +%= 1
            v = v >> 4
        }
        if self.len > out.count || n > out.count -% self.len {
            self.poisoned = true
            return false
        }
        let base: usize = self.len
        for i in 0..n {
            out[base +% i] = digits[n -% 1 -% i]
        }
        self.len = base +% n
        true
    }

    /// Appends JSON-escaped text from `src[start .. start + count)` (escapes `"`, `\`, `\n`, `\r`, `\t`; skips `< 0x20`).
    pub mutating fun putJsonEscapedRange(out: inout Span<u8>, _ src: Span<u8>, start: usize, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || start > src.count || count > src.count -% start {
            self.poisoned = true
            return false
        }
        for i in 0..count {
            let b: u8 = src[start +% i]
            let ok: bool = switch b {
                case '"' { self.putSlice(&out, b"\\\"") }
                case '\\' { self.putSlice(&out, b"\\\\") }
                case '\n' { self.putSlice(&out, b"\\n") }
                case '\r' { self.putSlice(&out, b"\\r") }
                case '\t' { self.putSlice(&out, b"\\t") }
                default { b >= ' ' ? self.putByte(&out, b) : true }
            }
            if !ok {
                return false
            }
        }
        true
    }

    /// Appends HTML-escaped text from `src` (`&`, `<`, `>`, `"`) to prevent XSS in generated HTML.
    pub mutating fun putHtmlEscaped(out: inout Span<u8>, _ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned {
            return false
        }
        for i in 0..src.count {
            let b: u8 = src[i]
            let ok: bool = switch b {
                case '&' { self.putSlice(&out, b"&amp;") }
                case '<' { self.putSlice(&out, b"&lt;") }
                case '>' { self.putSlice(&out, b"&gt;") }
                case '"' { self.putSlice(&out, b"&quot;") }
                default { self.putByte(&out, b) }
            }
            if !ok {
                return false
            }
        }
        true
    }
}

#assert(reflect.sizeOf(CheckedByteWriter) == 16)
#assert(reflect.alignOf(CheckedByteWriter) == 8)
#assert(reflect.hasField(CheckedByteWriter, "len"))
#assert(reflect.hasField(CheckedByteWriter, "poisoned"))
#assert(reflect.isValueType(CheckedByteWriter))
#assert(!reflect.isLinear(CheckedByteWriter))

suite "al.std.core.byte_writer — Poison-Latched Zero-Alloc CheckedByteWriter" {
    test "writes slices, decimal u64/i64 (incl i64.min), hex, JSON/HTML escapes & latches poisoned on overflow" {
        var buf = Span<u8>(stack: 64)
        var w = CheckedByteWriter()
        expect(w.putSlice(&buf, b"v=") && w.putI64(&buf, -9_223_372_036_854_775_807 -% 1))
        expect(w.putSlice(&buf, b" 0x") && w.putHexU64(&buf, 0xDEAD))
        // "v=-9223372036854775808 0xdead" -> 2 + 20 + 3 + 4 = 29 bytes (indices: 2='-', 21='8', 25='d', 28='d')
        expect(w.isHealthy && w.len == 29 && buf[2] == '-' && buf[21] == '8' && buf[25] == 'd' && buf[28] == 'd')

        var jBuf = Span<u8>(stack: 32)
        var jw = CheckedByteWriter()
        // "a\"b\nc" (5 bytes: a, ", b, LF, c) -> "a\"b\nc" escaped = 7 bytes (a, \, ", b, \, n, c)
        expect(jw.putJsonEscapedRange(&jBuf, b"a\"b\nc", start: 0, count: 5) && jw.len == 7)

        var hBuf = Span<u8>(stack: 32)
        var hw = CheckedByteWriter()
        // "<a>&\"" -> "&lt;a&gt;&amp;&quot;" = 4 + 1 + 4 + 5 + 6 = 20 bytes
        expect(hw.putHtmlEscaped(&hBuf, b"<a>&\"") && hw.len == 20)

        // Sticky poison latch: once full, even a 0-byte or small write stays poisoned
        var tiny = Span<u8>(stack: 3)
        var tw = CheckedByteWriter()
        expect(tw.putSlice(&tiny, b"ab") && !tw.putSlice(&tiny, b"cd") && tw.poisoned && tw.len == 2)
        expect(!tw.putByte(&tiny, 'x') && tw.poisoned && tw.len == 2)
    }
}
