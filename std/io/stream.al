/// Unified Zero-Alloc Streaming Byte I/O (`ByteReader` / `ByteWriter`) — Go / Zig-0.15 Style (`proven mod`, `no_alloc`).
///
/// Defines the canonical byte-stream protocols (`ByteReader`, `ByteWriter`), zero-allocation concrete conformers
/// (`SpanReader`, `OutputSpanWriter`), and `StreamOps.copy` (accepting 2-word borrowed `inout any ByteReader` /
/// `inout any ByteWriter` at stream boundaries while keeping inner CT crypto 100% concrete and vtable-free!).
///
/// ```al
/// var r = SpanReader(b"hello")
/// var dst = Span<u8>(stack: 16)
/// var w = OutputSpanWriter(dst)
/// var scratch = Span<u8>(stack: 4)
/// var rRef: &any ByteReader = any ByteReader(&r)
/// var wRef: &any ByteWriter = any ByteWriter(&w)
/// let n: usize = StreamOps.copy(from: &rRef, to: &wRef, scratch: &scratch)
/// expect(n == 5 && w.writtenCount == 5 && w.written[0] == 'h')
/// ```
proven mod al.std.io.stream

/// Canonical streaming byte reader protocol (Go `io.Reader` / Zig 0.15 `Io.Reader` style, zero-alloc).
pub protocol ByteReader {
    /// Reads up to `dst.count` bytes into `dst`, returning the number of bytes read (`0` on EOF).
    mutating fun read(into dst: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion }
}

/// Canonical streaming byte writer protocol (Go `io.Writer` / Zig 0.15 `Io.Writer` style, zero-alloc).
pub protocol ByteWriter {
    /// Writes up to `src.count` bytes from `src`, returning the number of bytes written (`0` when full).
    mutating fun write(_ src: Span<u8>) -> usize spec { effects no_alloc, no_recursion }
}

/// Zero-allocation in-memory `ByteReader` over a borrowed `Span<u8>`.
pub local struct SpanReader: ByteReader {
    pub let source: Span<u8>
    pub var cursor: usize

    /// Creates a `SpanReader` positioned at byte `0` of `source`.
    pub init(_ source: Span<u8>) spec { effects no_alloc, no_recursion } {
        SpanReader(source: source, cursor: 0)
    }

    /// Number of unread bytes remaining in `source`.
    pub var remaining: usize spec { effects no_alloc, no_recursion } {
        self.cursor <= self.source.count ? (self.source.count -% self.cursor) : 0
    }

    /// `true` iff all bytes in `source` have been consumed.
    pub var isAtEnd: bool spec { effects no_alloc, no_recursion } {
        self.cursor >= self.source.count
    }

    /// Copies up to `dst.count` unread bytes into `dst`, advancing `cursor` and returning the byte count read.
    pub mutating fun read(into dst: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.cursor >= self.source.count || dst.count == 0 { return 0 }
        let avail: usize = self.source.count -% self.cursor
        let n: usize = dst.count < avail ? dst.count : avail
        for i in 0..n {
            dst[i] = self.source[self.cursor +% i]
        }
        self.cursor +%= n
        n
    }
}

/// Zero-allocation in-memory `ByteWriter` cursor over a caller-owned `Span<u8>` buffer.
pub local struct OutputSpanWriter: ByteWriter {
    pub var buffer: Span<u8>
    pub var writtenCount: usize

    /// Creates an `OutputSpanWriter` writing from offset `0` into `buffer`.
    pub init(_ buffer: Span<u8>) spec { effects no_alloc, no_recursion } {
        OutputSpanWriter(buffer: buffer, writtenCount: 0)
    }

    /// Remaining free capacity in bytes.
    pub var remainingCapacity: usize spec { effects no_alloc, no_recursion } {
        self.writtenCount <= self.buffer.count ? (self.buffer.count -% self.writtenCount) : 0
    }

    /// Slice of all bytes written so far (`buffer[0..writtenCount]`).
    pub var written: Span<u8> spec { effects no_alloc, no_recursion } {
        let n: usize = self.writtenCount <= self.buffer.count ? self.writtenCount : self.buffer.count
        self.buffer[0..n]
    }

    /// Appends up to `remainingCapacity` bytes from `src`, returning the exact byte count written.
    pub mutating fun write(_ src: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.writtenCount >= self.buffer.count || src.count == 0 { return 0 }
        let free: usize = self.buffer.count -% self.writtenCount
        let n: usize = src.count < free ? src.count : free
        for i in 0..n {
            self.buffer[self.writtenCount +% i] = src[i]
        }
        self.writtenCount +%= n
        n
    }
}

/// Zero-allocation streaming byte copy helpers (`no_alloc`, `no_recursion`, 2-word borrowed `inout any` + concrete fast path).
pub struct StreamOps {
    /// Streams all bytes from any `ByteReader` into any `ByteWriter` via caller-supplied `scratch`, returning total bytes copied.
    pub static fun copy(
        from reader: inout any ByteReader,
        to writer: inout any ByteWriter,
        scratch: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if scratch.count == 0 { return 0 }
        var total: usize = 0
        for _ in 0..1_048_576 {
            let nRead: usize = reader.read(into: &scratch)
            if nRead == 0 { break }
            var off: usize = 0
            while off < nRead limit 1_048_576 {
                let nWrote: usize = writer.write(scratch[off..nRead])
                if nWrote == 0 { return total }
                off +%= nWrote
                total +%= nWrote
            }
        }
        total
    }

    /// Writes `data` completely into `writer`, returning `true` iff every byte was accepted.
    pub static fun writeAll(to writer: inout any ByteWriter, _ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var off: usize = 0
        while off < data.count limit 1_048_576 {
            let n: usize = writer.write(data[off..data.count])
            if n == 0 { return false }
            off +%= n
        }
        true
    }

    /// Concrete vtable-free `SpanReader` -> `OutputSpanWriter` fast path (100% static, CT-safe boundary!).
    pub static fun copySpan(
        from reader: inout SpanReader,
        to writer: inout OutputSpanWriter,
        scratch: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if scratch.count == 0 { return 0 }
        var total: usize = 0
        for _ in 0..1_048_576 {
            let nRead: usize = reader.read(into: &scratch)
            if nRead == 0 { break }
            var off: usize = 0
            while off < nRead limit 1_048_576 {
                let nWrote: usize = writer.write(scratch[off..nRead])
                if nWrote == 0 { return total }
                off +%= nWrote
                total +%= nWrote
            }
        }
        total
    }
}

test "SpanReader -> OutputSpanWriter StreamOps.copy streams bytes via 2-word inout any with 0 heap allocations" {
    let payload: Span<u8> = b"al-stream-zero-alloc-2026"
    var reader = SpanReader(payload)
    var outBuf = Span<u8>(stack: 64)
    var writer = OutputSpanWriter(outBuf)
    var scratch = Span<u8>(stack: 4)
    var rRef: &any ByteReader = any ByteReader(&reader)
    var wRef: &any ByteWriter = any ByteWriter(&writer)
    let copied: usize = StreamOps.copy(from: &rRef, to: &wRef, scratch: &scratch)
    expect(copied == payload.count && reader.isAtEnd && reader.remaining == 0)
    expect(writer.writtenCount == payload.count && writer.remainingCapacity == 64 -% payload.count)
    let got: Span<u8> = writer.written
    for i in 0..payload.count {
        expect(got[i] == payload[i])
    }

    // Verify concrete fast path + short-write truncation safety when destination buffer is smaller than source
    var r2 = SpanReader(payload)
    var smallBuf = Span<u8>(stack: 6)
    var smallW = OutputSpanWriter(smallBuf)
    let c2: usize = StreamOps.copySpan(from: &r2, to: &smallW, scratch: &scratch)
    expect(c2 == 6 && smallW.writtenCount == 6 && smallW.written[0] == 'a' && smallW.written[5] == 'r')

    var smallBuf2 = Span<u8>(stack: 6)
    var smallW2 = OutputSpanWriter(smallBuf2)
    var sw2Ref: &any ByteWriter = any ByteWriter(&smallW2)
    expect(!StreamOps.writeAll(to: &sw2Ref, payload) && smallW2.writtenCount == 6)
}
