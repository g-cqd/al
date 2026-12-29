/// Unified Zero-Alloc Streaming Byte I/O (`ByteReader` / `ByteWriter`) — Swift `some P` × Go × Zig 0.15 (`proven mod`, `no_alloc`).
///
/// Defines the canonical byte-stream protocols (`ByteReader`, `ByteWriter`), zero-allocation conformers
/// (`SpanReader`, `OutputSpanWriter`, `LimitedReader<R>`), static-monomorphized `Stream` algorithms
/// (`Stream.copyAll`, `Stream.writeAll`, `Stream.readExact` — zero vtables, zero heap allocs!),
/// and `StreamOps` for dynamic `inout any` stream boundaries.
///
/// ```al
/// var r = SpanReader(b"hello")
/// var dst = Span<u8>(stack: 16)
/// var w = OutputSpanWriter(dst)
/// let n: usize = Stream.copyAll(from: &r, to: &w)
/// expect(n == 5 && w.writtenCount == 5 && w.written[0] == 'h')
/// ```
proven mod al.std.io.stream

use al.std.text.text_stream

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

/// Zero-allocation in-memory `ByteReader` over a borrowed `Span<u8>` (`TextOutputStreamable`).
pub local struct SpanReader: ByteReader, TextOutputStreamable {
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

    /// `TextOutputStreamable`: writes `"SpanReader(cursor=<c>/<len>, remaining=<r>)"` (`no_alloc`, zero heap).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let rem: usize = self.cursor <= self.source.count ? (self.source.count -% self.cursor) : 0
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"SpanReader(cursor=")
            && TextStreamFmt.writeU64(to: &stream, self.cursor as u64)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.source.count as u64)
        okHead
            && TextStreamFmt.writeText(to: &stream, b", remaining=")
            && TextStreamFmt.writeU64(to: &stream, rem as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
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

    /// Streams `"OutputSpanWriter(written=<w>/<cap>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"OutputSpanWriter(written=")
            && TextStreamFmt.writeU64(to: &stream, self.writtenCount as u64)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.buffer.count as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }
}

/// Immutable diagnostic summary for a byte-stream transfer (`Equatable`, `TextOutputStreamable`, `Sendable`).
pub struct StreamProgress: Equatable, TextOutputStreamable, Sendable {
    /// Total bytes transferred so far.
    pub let bytesTransferred: usize
    /// Remaining bytes expected (`0` when complete or unknown).
    pub let remaining: usize
    /// `true` iff the transfer reached completion/EOF.
    pub let isComplete: bool

    /// `TextOutputStreamable`: writes `"StreamProgress(transferred=<n>, remaining=<r>, complete=<bool>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"StreamProgress(transferred=")
            && TextStreamFmt.writeU64(to: &stream, self.bytesTransferred as u64)
            && TextStreamFmt.writeText(to: &stream, b", remaining=")
            && TextStreamFmt.writeU64(to: &stream, self.remaining as u64)
        okHead && TextStreamFmt.writeText(to: &stream, self.isComplete ? b", complete=true)" : b", complete=false)")
    }
}

/// Zero-allocation bounded `ByteReader` adapter capping reads from `inner` to at most `remaining` bytes.
pub local struct LimitedReader<R: ByteReader>: ByteReader
{
    pub var remaining: usize
    pub var inner: R

    /// `true` iff the byte cap has been exhausted.
    pub fun isExhausted() -> bool spec { effects no_alloc, no_recursion } {
        self.remaining == 0
    }

    /// Reads up to `min(dst.count, remaining)` bytes from `inner`, decrementing `remaining`.
    pub mutating fun read(into dst: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.remaining == 0 || dst.count == 0 { return 0 }
        let cap: usize = dst.count < self.remaining ? dst.count : self.remaining
        var sub: Span<u8> = dst[0..cap]
        let got: usize = self.inner.read(into: &sub)
        self.remaining = got <= self.remaining ? (self.remaining -% got) : 0
        got
    }
}

/// Static-monomorphized zero-alloc streaming byte algorithms (`some ByteReader` / `some ByteWriter`, 0 vtables).
pub struct Stream {
    /// Streams all bytes from `reader` into `writer` using an internal 4 KiB stack buffer, returning total bytes copied.
    pub static fun copyAll(from reader: inout some ByteReader, to writer: inout some ByteWriter) -> usize
    spec { effects no_alloc, no_recursion } {
        var scratch = Span<u8>(stack: 4096)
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

    /// Streams at most `maxBytes` bytes from `reader` into `writer` using an internal 4 KiB stack buffer, returning total bytes copied.
    pub static fun copyLimited(from reader: inout some ByteReader, to writer: inout some ByteWriter, maxBytes: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if maxBytes == 0 { return 0 }
        var scratch = Span<u8>(stack: 4096)
        var left: usize = maxBytes
        var total: usize = 0
        for _ in 0..1_048_576 {
            if left == 0 { break }
            let cap: usize = scratch.count < left ? scratch.count : left
            var sub: Span<u8> = scratch[0..cap]
            let nRead: usize = reader.read(into: &sub)
            if nRead == 0 { break }
            left = nRead <= left ? (left -% nRead) : 0
            var off: usize = 0
            while off < nRead limit 1_048_576 {
                let nWrote: usize = writer.write(sub[off..nRead])
                if nWrote == 0 { return total }
                off +%= nWrote
                total +%= nWrote
            }
        }
        total
    }

    /// Writes `data` completely into `writer`, returning `true` iff every byte was accepted.
    pub static fun writeAll(to writer: inout some ByteWriter, _ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var off: usize = 0
        while off < data.count limit 1_048_576 {
            let n: usize = writer.write(data[off..data.count])
            if n == 0 { return false }
            off +%= n
        }
        true
    }

    /// Reads exactly `dst.count` bytes from `reader` into `dst`, returning `false` on premature EOF.
    pub static fun readExact(from reader: inout some ByteReader, into dst: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var off: usize = 0
        while off < dst.count limit 1_048_576 {
            var tail: Span<u8> = dst[off..dst.count]
            let n: usize = reader.read(into: &tail)
            if n == 0 { return false }
            off +%= n
        }
        true
    }
}

/// Dynamic existential stream boundary helpers (`inout any ByteReader` / `inout any ByteWriter`).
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
}

suite "std.io.stream — Static some ByteReader/ByteWriter, LimitedReader<R> & StreamOps" {
    test "Stream.copyAll + LimitedReader<SpanReader> + copyLimited + readExact + writeAll stream with 0 heap allocs & 0 vtables" {
        let payload: Span<u8> = b"al-stream-zero-alloc-2026"
        var reader = SpanReader(payload)
        var outBuf = Span<u8>(stack: 64)
        var writer = OutputSpanWriter(outBuf)
        let copied: usize = Stream.copyAll(from: &reader, to: &writer)
        expect(copied == payload.count && reader.isAtEnd && reader.remaining == 0)
        expect(writer.writtenCount == payload.count && writer.remainingCapacity == 64 -% payload.count)
        let got: Span<u8> = writer.written
        for i in 0..payload.count { expect(got[i] == payload[i]) }

        var lim = LimitedReader<SpanReader>(remaining: 9, inner: SpanReader(payload))
        var limBuf = Span<u8>(stack: 16)
        var limW = OutputSpanWriter(limBuf)
        let nLim: usize = Stream.copyAll(from: &lim, to: &limW)
        expect(nLim == 9 && lim.isExhausted() && limW.writtenCount == 9 && limW.written[0] == 'a' && limW.written[8] == 'm')

        var rLim2 = SpanReader(payload)
        var limBuf2 = Span<u8>(stack: 16)
        var limW2 = OutputSpanWriter(limBuf2)
        expect(Stream.copyLimited(from: &rLim2, to: &limW2, maxBytes: 6) == 6 && limW2.written[0] == 'a' && limW2.written[5] == 'r')

        var rExact = SpanReader(payload)
        var exactBuf = Span<u8>(stack: 5)
        expect(Stream.readExact(from: &rExact, into: &exactBuf) && exactBuf[0] == 'a' && exactBuf[4] == 't')
        var smallBuf2 = Span<u8>(stack: 6)
        var smallW2 = OutputSpanWriter(smallBuf2)
        expect(!Stream.writeAll(to: &smallW2, payload) && smallW2.writtenCount == 6)
    }

    test "StreamOps.copy & StreamOps.writeAll work via 2-word borrowed inout any ByteReader/ByteWriter" {
        let payload: Span<u8> = b"al-stream-zero-alloc-2026"
        var scratch = Span<u8>(stack: 4)
        var rDyn = SpanReader(payload)
        var dynBuf = Span<u8>(stack: 6)
        var dynW = OutputSpanWriter(dynBuf)
        var rRef: any ByteReader = any ByteReader(&rDyn)
        var wRef: any ByteWriter = any ByteWriter(&dynW)
        expect(StreamOps.copy(from: &rRef, to: &wRef, scratch: &scratch) == 6 && dynW.writtenCount == 6)
        var smallBuf3 = Span<u8>(stack: 6)
        var smallW3 = OutputSpanWriter(smallBuf3)
        var sw3Ref: any ByteWriter = any ByteWriter(&smallW3)
        expect(!StreamOps.writeAll(to: &sw3Ref, payload) && smallW3.writtenCount == 6)
    }
}
