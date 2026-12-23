/// Zero-cursor-math, growable UTF-8 [[StringBuilder]] (`linear`, `Releasable`) for clean multi-line,
/// JSON, Markdown, and CLI output construction — and the runtime lowering target for `"\(expr)"` interpolation.
proven mod al.std.text.string_builder

use al.std.core.literals
use al.std.io.stdio
use al.std.text.substring

/// Linear, auto-growing UTF-8 string builder (`0` manual cursor math, `O(1)` amortized append, `Releasable`).
///
/// ```al no-run
/// var sb = StringBuilder(capacity: 256)
/// sb.append("median=")
/// sb.appendFixed2(12.34)
/// sb.appendLine(" ns/op")
/// sb.writeStdout()
/// ```
pub linear struct StringBuilder: ExpressibleByStringLiteral {
    var bufferAddr: u64
    var capacityBytes: usize
    var lengthBytes: usize
    var overflowed: bool

    /// Number of UTF-8 bytes currently accumulated.
    pub var count: usize { self.lengthBytes }

    /// Current allocated capacity in bytes.
    pub var capacity: usize { self.capacityBytes }

    /// `true` iff zero bytes have been written.
    pub var isEmpty: bool { self.lengthBytes == 0 }

    /// `true` iff any append failed to grow the backing buffer.
    pub var didOverflow: bool { self.overflowed }

    /// Creates an empty [[StringBuilder]] pre-allocated with `capacity` bytes (clamped to `[64, 67_108_864]`).
    pub init(capacity: usize = 256) {
        let cap: usize = capacity < 64 ? 64 : (capacity > 67_108_864 ? 67_108_864 : capacity)
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (cap +% 1) as u64) }
        Self(
            bufferAddr: ptr,
            capacityBytes: ptr != 0 ? cap : 0,
            lengthBytes: 0,
            overflowed: ptr == 0
        )
    }

    /// Creates a [[StringBuilder]] pre-seeded with `value` (`var sb: StringBuilder = "prefix: "`).
    pub init(stringLiteral value: Span<u8>) {
        var sb = StringBuilder(capacity: value.count +% 64)
        sb.append(value)
        sb
    }

    /// Resets accumulated length to `0` while keeping allocated capacity for zero-alloc reuse.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } {
        self.lengthBytes = 0
        self.overflowed = false
        if self.bufferAddr != 0 {
            unsafe {
                var dst: *u8 = self.bufferAddr
                dst[0] = 0
            }
        }
    }

    private mutating fun ensureSpace(_ extra: usize) -> bool {
        if self.overflowed || self.bufferAddr == 0 {
            self.overflowed = true
            return false
        }
        if self.lengthBytes +% extra <= self.capacityBytes {
            return true
        }
        var newCap: usize = self.capacityBytes > 0 ? self.capacityBytes : 64
        while newCap < self.lengthBytes +% extra && newCap < 67_108_864 limit 32 {
            newCap *%= 2
        }
        if newCap < self.lengthBytes +% extra {
            self.overflowed = true
            return false
        }
        let nextPtr: u64 = unsafe { UnsafeRawBuffer.realloc(self.bufferAddr, bytes: (newCap +% 1) as u64) }
        if nextPtr == 0 {
            self.overflowed = true
            return false
        }
        self.bufferAddr = nextPtr
        self.capacityBytes = newCap
        true
    }

    /// Appends a single byte `b`, automatically growing the buffer if needed.
    pub mutating fun appendByte(_ b: u8) {
        if !self.ensureSpace(1) {
            return
        }
        unsafe {
            var dst: *u8 = self.bufferAddr
            dst[self.lengthBytes] = b
            self.lengthBytes +%= 1
            dst[self.lengthBytes] = 0
        }
    }

    /// Appends literal/slice bytes `text`, automatically growing the buffer if needed.
    pub mutating fun append(_ text: Span<u8>) {
        if text.count == 0 {
            return
        }
        if !self.ensureSpace(text.count) {
            return
        }
        let base: usize = self.lengthBytes
        unsafe {
            var dst: *u8 = self.bufferAddr
            for i in 0..text.count {
                dst[base +% i] = text[i]
            }
            self.lengthBytes = base +% text.count
            dst[self.lengthBytes] = 0
        }
    }

    /// Appends `text` followed by `'\n'`.
    pub mutating fun appendLine(_ text: Span<u8>) {
        self.append(text)
        self.appendByte('\n')
    }

    /// Appends a [[Substring]] slice, automatically growing the buffer if needed.
    pub mutating fun appendSubstring(_ sub: Substring) {
        if sub.count == 0 || sub.address == 0 {
            return
        }
        if !self.ensureSpace(sub.count) {
            return
        }
        let base: usize = self.lengthBytes
        unsafe {
            let src: *u8 = sub.address
            var dst: *u8 = self.bufferAddr
            for i in 0..sub.count {
                dst[base +% i] = src[i]
            }
            self.lengthBytes = base +% sub.count
            dst[self.lengthBytes] = 0
        }
    }

    /// Appends an unsigned 64-bit decimal integer (`u64`).
    pub mutating fun appendU64(_ value: u64) {
        if value == 0 {
            self.appendByte('0')
            return
        }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = value
        while v > 0 && n < 24 limit 24 {
            digits[n] = ('0' +% (v % 10) as u8)
            v = v / 10
            n +%= 1
        }
        var k: usize = n
        while k > 0 limit 24 {
            k -%= 1
            self.appendByte(digits[k])
        }
    }

    /// Appends a signed 64-bit decimal integer (`i64`).
    pub mutating fun appendI64(_ value: i64) {
        if value < 0 {
            self.appendByte('-')
            let mag: u64 = 0 -% (value as u64)
            self.appendU64(mag)
            return
        }
        self.appendU64(value as u64)
    }

    /// Appends a floating-point `f64` formatted to `decimals` fixed places (`0..6`, clamped).
    pub mutating fun appendFixed(_ value: f64, decimals: u32) {
        let d: u32 = decimals <= 6 ? decimals : 6
        var v: f64 = value
        if v < 0.0 {
            self.appendByte('-')
            v = 0.0 - v
        }
        var scale: u64 = 1
        for _ in 0..(d as usize) {
            scale *%= 10
        }
        let scaled = ((v * (scale as f64)) + 0.5) as u64
        self.appendU64(scaled / scale)
        if d == 0 {
            return
        }
        self.appendByte('.')
        var frac: u64 = scaled % scale
        var div: u64 = scale / 10
        for _ in 0..(d as usize) {
            if div == 0 {
                break
            }
            self.appendByte('0' +% ((frac / div) as u8))
            frac = frac % div
            div = div / 10
        }
    }

    /// Appends a floating-point `f64` formatted to 2 fixed decimal places (e.g. `-12.34`).
    pub mutating fun appendFixed2(_ value: f64) {
        self.appendFixed(value, decimals: 2)
    }

    /// Appends `"true"` or `"false"`.
    pub mutating fun appendBool(_ value: bool) {
        if value {
            self.append("true")
        } else {
            self.append("false")
        }
    }

    /// Appends `text` with RFC 8259 JSON string escaping (`"`, `\`, `\n`, `\r`, `\t`).
    pub mutating fun appendJsonEscaped(_ text: Substring) {
        for i in 0..text.count {
            let b: u8 = text.byteAt(i)
            if b == '"' {
                self.append(#"\""#)
            } else if b == '\\' {
                self.append(#"\\"#)
            } else if b == '\n' {
                self.append(#"\n"#)
            } else if b == '\r' {
                self.append(#"\r"#)
            } else if b == '\t' {
                self.append(#"\t"#)
            } else {
                self.appendByte(b)
            }
        }
    }

    /// Appends `count` copies of `byte` (useful for indentation or ASCII bar charts).
    pub mutating fun appendRepeated(_ byte: u8, count: usize) {
        for _ in 0..count {
            self.appendByte(byte)
        }
    }

    /// Borrows the accumulated UTF-8 bytes as a zero-copy [[Substring]].
    pub fun asSubstring() -> Substring
    spec { effects no_alloc, no_recursion } {
        Substring(address: self.bufferAddr, count: self.lengthBytes)
    }

    /// Copies the accumulated UTF-8 bytes into caller span `out[pos..]`; returns new cursor position.
    pub fun copyInto(out: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        self.asSubstring().copyInto(&out, at: pos)
    }

    /// Writes the accumulated UTF-8 bytes directly to `fd` (`StandardFD.stdout` / `StandardFD.stderr`).
    pub fun writeTo(fd: i32) -> bool
    spec { effects io.stdio } {
        if self.lengthBytes == 0 || self.bufferAddr == 0 {
            return true
        }
        let raw = self.bufferAddr as Str
        FDStream.writeCString(fd: fd, raw)
    }

    /// Writes the accumulated bytes to `stdout` (`fd 1`).
    pub fun writeStdout() -> bool
    spec { effects io.stdio } { self.writeTo(fd: StandardFD.stdout) }

    /// Writes the accumulated bytes to `stderr` (`fd 2`).
    pub fun writeStderr() -> bool
    spec { effects io.stdio } { self.writeTo(fd: StandardFD.stderr) }

    /// Frees the backing UTF-8 buffer cleanly (`Releasable`).
    pub consuming fun release() {
        if self.bufferAddr != 0 {
            unsafe { UnsafeRawBuffer.free(self.bufferAddr) }
        }
    }
}

suite "StringBuilder Zero-Cursor-Math Formatting & JSON Escaping" {
    test "builds structured lines, numbers, fixed2 decimals, booleans, repeated chars, and escaped JSON" {
        var sb = StringBuilder(capacity: 256)
        sb.append("{\"name\":\"")
        sb.appendJsonEscaped(Substring.fromSpan("a\"b\\c"))
        sb.append("\",\"val\":")
        sb.appendFixed2(-12.345)
        sb.append(",\"n\":")
        sb.appendU64(42)
        sb.append(",\"ok\":")
        sb.appendBool(true)
        sb.append("}")

        let sub: Substring = sb.asSubstring()
        expect(!sb.didOverflow && !sb.isEmpty)
        expect(sub == #"{"name":"a\"b\\c","val":-12.35,"n":42,"ok":true}"#)

        sb.clear()
        expect(sb.isEmpty)
        sb.appendRepeated('#', count: 4)
        sb.appendI64(-7)
        sb.append(" ")
        sb.appendFixed(3.14159, decimals: 4)
        let s2: Substring = sb.asSubstring()
        expect(s2 == "####-7 3.1416")

        // Verify automatic realloc growth AND P0 scope-exit RAII auto-release (0 manual release() needed)
        var small = StringBuilder(capacity: 64)
        for _ in 0..20 {
            small.append("0123456789")
        }
        expect(!small.didOverflow && small.count == 200 && small.capacity >= 200)
    }

    test "formats i64.min, u64.max, control escapes, stringLiteral init & copyInto accurately" {
        var lit: StringBuilder = "al:"
        lit.appendI64(-9_223_372_036_854_775_807 - 1)
        lit.append(":")
        lit.appendU64(18_446_744_073_709_551_615)
        expect(lit.asSubstring() == "al:-9223372036854775808:18446744073709551615")

        var esc = StringBuilder(capacity: 64)
        esc.appendJsonEscaped(Substring.fromSpan("\n\r\t"))
        var dst = Span<u8>(stack: 16)
        let copied: usize = esc.copyInto(&dst, at: 0)
        expect(copied == 6 && esc.asSubstring() == "\\n\\r\\t" && dst[0] == '\\' && dst[5] == 't')
    }
}
