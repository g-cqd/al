/// Zero-Allocation UTF-8 Text Output Protocols (`TextOutputStream`, `TextOutputStreamable`) & Formatting (`BSOTA-55`, `proven mod`).
///
/// Mirrors Swift's `TextOutputStream` / `TextOutputStreamable` and Rust's `core::fmt::Write`:
/// any sink (`String`, `OutputRawSpan`, `File`, custom buffers) conforms once via `write(text:) -> bool`,
/// unlocking zero-allocation formatting helpers (`TextStreamFmt.writeU64`, `writeI64`, `writeHex`, `writeLine`)
/// via static `inout some TextOutputStream` monomorphization (0 temp `String` allocations, 0 vtables).
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// var sink = TextSpanSink(buffer: buf)
/// expect(TextStreamFmt.writeU64(to: &sink, 42) && sink.count == 2 && sink.written[0] == '4')
/// ```
proven mod al.std.text.text_stream

/// Zero-allocation UTF-8 text output sink protocol (Swift `TextOutputStream` / Rust `fmt::Write`).
///
/// Returns `true` iff all `bytes.count` bytes were accepted; returns `false` on capacity exhaustion or I/O error.
pub protocol TextOutputStream {
    mutating fun write(text bytes: Span<u8>) -> bool spec { effects no_alloc, no_recursion }
}

/// A value that formats itself directly into any `TextOutputStream` without allocating temporary `String`s.
pub protocol TextOutputStreamable {
    fun write(to out: inout some TextOutputStream) -> bool
}

/// Zero-allocation stack-backed `TextOutputStream` over a caller-owned `Span<u8>`.
pub local struct TextSpanSink: TextOutputStream {
    pub var buffer: Span<u8>
    pub var count: usize

    /// Creates a `TextSpanSink` starting at offset `0` in `buffer`.
    pub init(buffer: Span<u8>) spec { effects no_alloc, no_recursion } {
        TextSpanSink(buffer: buffer, count: 0)
    }

    /// Borrowed slice of all UTF-8 bytes written so far (`buffer[0..count]`).
    pub var written: Span<u8> spec { effects no_alloc, no_recursion } {
        let n: usize = self.count <= self.buffer.count ? self.count : self.buffer.count
        self.buffer[0..n]
    }

    /// Free byte capacity remaining before `write(text:)` returns `false`.
    pub var remainingCapacity: usize spec { effects no_alloc, no_recursion } {
        self.count <= self.buffer.count ? (self.buffer.count -% self.count) : 0
    }

    /// `true` iff zero bytes have been written to this sink.
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.count == 0 }

    /// `true` iff `count >= buffer.count` (no free bytes remaining).
    pub var isFull: bool spec { effects no_alloc, no_recursion } { self.count >= self.buffer.count }

    /// Resets write cursor to `0` in `O(1)` for buffer reuse.
    pub mutating fun reset() spec { effects no_alloc, no_recursion } { self.count = 0 }

    /// Appends all bytes of `bytes` iff `bytes.count` fits in remaining capacity; otherwise writes nothing and returns `false`.
    pub mutating fun write(text bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let free: usize = self.count <= self.buffer.count ? (self.buffer.count -% self.count) : 0
        if bytes.count > free { return false }
        for i in 0..bytes.count {
            self.buffer[self.count +% i] = bytes[i]
        }
        self.count +%= bytes.count
        true
    }
}

/// Zero-allocation formatting helper routines shared across `TextOutputStream` conformers & `TextStreamFmt`.
pub struct TextFormatBuf {
    /// Formats unsigned 64-bit decimal `value` into `out[0..len)` and returns `len` (`1..20`, 0 heap allocs).
    pub static fun formatU64(_ value: u64, into out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if out.count == 0 { return 0 }
        if value == 0 {
            out[0] = 48
            return 1
        }
        var rev = Span<u8>(stack: 24)
        var len: usize = 0
        var v: u64 = value
        while v > 0 && len < 24 limit 24 {
            let rem: u64 = v % 10
            rev[len] = '0' +% (rem as u8)
            v = v / 10
            len +%= 1
        }
        let n: usize = len <= out.count ? len : out.count
        for i in 0..n { out[i] = rev[len -% 1 -% i] }
        n
    }

    /// Formats signed 64-bit decimal `value` (including `i64.min`) into `out[0..len)` and returns `len` (`1..20`, 0 heap allocs).
    pub static fun formatI64(_ value: i64, into out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if value >= 0 { return TextFormatBuf.formatU64(value as u64, into: &out) }
        if out.count < 2 { return 0 }
        let zero: u64 = 0
        var mag: u64 = zero -% (value as u64)
        var rev = Span<u8>(stack: 24)
        var len: usize = 0
        while mag > 0 && len < 23 limit 24 {
            let rem: u64 = mag % 10
            rev[len] = '0' +% (rem as u8)
            mag = mag / 10
            len +%= 1
        }
        out[0] = 45
        let cap: usize = out.count -% 1
        let n: usize = len <= cap ? len : cap
        for i in 0..n { out[1 +% i] = rev[len -% 1 -% i] }
        1 +% n
    }

    /// Formats unsigned 64-bit lowercase hex `value` into `out[0..len)` and returns `len` (`1..16`, 0 heap allocs).
    pub static fun formatHex(_ value: u64, into out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if out.count == 0 { return 0 }
        if value == 0 {
            out[0] = 48
            return 1
        }
        var rev = Span<u8>(stack: 16)
        var len: usize = 0
        var v: u64 = value
        while v > 0 && len < 16 limit 16 {
            let low: u64 = v & 0xF
            let nib = low as u8
            rev[len] = nib < 10 ? (48 +% nib) : (87 +% nib)
            v = v >> 4
            len +%= 1
        }
        let n: usize = len <= out.count ? len : out.count
        for i in 0..n { out[i] = rev[len -% 1 -% i] }
        n
    }
}

/// Zero-allocation static-dispatch text formatting helpers targeting ANY `inout some TextOutputStream`.
pub struct TextStreamFmt {
    /// Writes a UTF-8 byte slice into `out`.
    @inline(always)
    pub static fun writeText(to out: inout some TextOutputStream, _ bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } { out.write(text: bytes) }

    /// Writes a single byte into `out` with zero heap allocation.
    @inline(always)
    pub static fun writeByte(to out: inout some TextOutputStream, _ byte: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        var one = Span<u8>(stack: 1)
        one[0] = byte
        out.write(text: one)
    }

    /// Writes `bytes` followed by a single `\n` newline byte into `out`.
    @inline(always)
    pub static fun writeLine(to out: inout some TextOutputStream, _ bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if !out.write(text: bytes) { return false }
        var nl = Span<u8>(stack: 1)
        nl[0] = 10
        out.write(text: nl)
    }

    /// Formats unsigned 64-bit decimal `value` straight into `out` (0 heap allocs).
    pub static fun writeU64(to out: inout some TextOutputStream, _ value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(value, into: &buf)
        out.write(text: buf[0..n])
    }

    /// Formats signed 64-bit decimal `value` (including `i64.min`) straight into `out` (0 heap allocs).
    pub static fun writeI64(to out: inout some TextOutputStream, _ value: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatI64(value, into: &buf)
        out.write(text: buf[0..n])
    }

    /// Formats `value` as lowercase hexadecimal (`0` -> `"0"`, `255` -> `"ff"`) straight into `out` (0 heap allocs).
    pub static fun writeHex(to out: inout some TextOutputStream, _ value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 16)
        let n: usize = TextFormatBuf.formatHex(value, into: &buf)
        out.write(text: buf[0..n])
    }

    /// Formats any `TextOutputStreamable` value directly into `out` with static dispatch and 0 temp allocations.
    @inline(always)
    pub static fun writeValue(_ item: some TextOutputStreamable, to out: inout some TextOutputStream) -> bool {
        item.write(to: &out)
    }
}

private struct HostPortSample: TextOutputStreamable {
    pub let host: Span<u8>
    pub let port: u16
    pub fun write(to out: inout some TextOutputStream) -> bool {
        out.write(text: self.host) && TextStreamFmt.writeByte(to: &out, ':') && TextStreamFmt.writeU64(to: &out, self.port as u64)
    }
}

suite "std.text.text_stream — Zero-Alloc TextOutputStream & TextStreamFmt" {
    test "TextStreamFmt formats u64, i64 (incl i64.min), hex, lines & TextOutputStreamable with 0 heap allocs" {
        var buf = Span<u8>(stack: 96)
        var sink = TextSpanSink(buffer: buf)
        let ok: bool = TextStreamFmt.writeU64(to: &sink, 0)
            && TextStreamFmt.writeByte(to: &sink, ',')
            && TextStreamFmt.writeI64(to: &sink, -42)
            && TextStreamFmt.writeByte(to: &sink, ',')
            && TextStreamFmt.writeHex(to: &sink, 0xCAFE)
            && TextStreamFmt.writeByte(to: &sink, ',')
            && TextStreamFmt.writeLine(to: &sink, b"ok")
        let s: Span<u8> = sink.written
        expect(ok && s.count == 14 && s[0] == '0' && s[2] == '-' && s[3] == '4' && s[4] == '2' && s[6] == 'c' && s[9] == 'e' && s[13] == 10)

        var minBuf = Span<u8>(stack: 32)
        var minSink = TextSpanSink(buffer: minBuf)
        let i64MinBits: u64 = 0x8000_0000_0000_0000
        let i64Min = i64MinBits as i64
        expect(TextStreamFmt.writeI64(to: &minSink, i64Min) && minSink.count == 20 && minSink.written[0] == '-' && minSink.written[19] == '8')

        var epBuf = Span<u8>(stack: 32)
        var epSink = TextSpanSink(buffer: epBuf)
        let ep = HostPortSample(host: b"127.0.0.1", port: 8080)
        expect(TextStreamFmt.writeValue(ep, to: &epSink) && epSink.count == 14 && epSink.written[0] == '1' && epSink.written[13] == '0')
    }
}
