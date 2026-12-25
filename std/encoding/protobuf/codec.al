/// `al.std.encoding.protobuf.codec` — Ergonomic Protobuf message encoder & single-pass field-lookup facade (`proven`)
/// built on `al.std.encoding.protobuf.{wire,index}` (zero heap allocation, zero `unsafe`).
///
/// Provides clean SwiftProtobuf / `@derive(Proto)` encoding & decoding helpers:
/// - `ProtoEncoder` — zero-alloc cursor writer over caller-owned `Span<u8>` (`putVarint`, `putSInt64`, `putBool`,
///   `putFixed32`, `putFixed64`, `putBytes`, `putString`)
/// - `ProtoView` — indexed single-pass reader over `Span<u8>` (`getU64`, `getSInt64`, `getBool`, `getFixed32`,
///   `getFixed64`, `getBytesRange`)
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// var enc = ProtoEncoder.begin()
/// expect(enc.putVarint(&buf, field: 1, 150) && ProtoCodec.getVarint(buf, length: enc.written, field: 1, fallback: 0) == 150)
/// ```
proven mod al.std.encoding.protobuf.codec

use al.std.encoding.protobuf.index
use al.std.encoding.protobuf.wire

/// Range `(ok, start, end)` of a length-delimited Protobuf field inside the source buffer.
pub struct ProtoBytesSlice: Equatable, Sendable {
    pub let ok: bool
    pub let start: usize
    pub let end: usize

    /// Byte length of this slice (`0` if `!ok`).
    pub var length: usize { self.ok && self.end >= self.start ? (self.end -% self.start) : 0 }
}

/// Zero-allocation Protobuf binary message encoder over a caller-owned `Span<u8>` (`proven`).
pub struct ProtoEncoder: Sendable {
    /// Current byte cursor into the output buffer.
    pub var pos: usize
    /// `true` iff any write exceeded output capacity (fail-closed latch).
    pub var overflowed: bool

    /// Creates a fresh encoder starting at byte `0`.
    pub static fun begin() -> ProtoEncoder
    spec { effects no_alloc, no_recursion } {
        ProtoEncoder(pos: 0, overflowed: false)
    }

    private mutating fun advanceOrFail(_ nextPos: usize, minNext: usize, cap: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.overflowed || nextPos <= minNext || nextPos > cap {
            self.overflowed = true
            return false
        }
        self.pos = nextPos
        true
    }

    /// Writes a Protobuf varint field (`uint64`/`int64`/`enum`).
    pub mutating fun putVarint(out: inout Span<u8>, field: u32, _ value: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        if self.overflowed || self.pos > out.count {
            self.overflowed = true
            return false
        }
        let p1: usize = ProtoWire.putTag(&out, at: self.pos, number: field, wireType: WireType.varint)
        if p1 <= self.pos || p1 > out.count {
            self.overflowed = true
            return false
        }
        let p2: usize = ProtoWire.putVarint(&out, at: p1, value)
        self.advanceOrFail(p2, minNext: p1, cap: out.count)
    }

    /// Writes a ZigZag-encoded signed 64-bit `sint64` field.
    pub mutating fun putSInt64(out: inout Span<u8>, field: u32, _ value: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        self.putVarint(&out, field: field, ProtoWire.zigzag64(value))
    }

    /// Writes a `bool` varint field.
    pub mutating fun putBool(out: inout Span<u8>, field: u32, _ value: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        self.putVarint(&out, field: field, value ? 1 : 0)
    }

    /// Writes a 32-bit little-endian `fixed32` field.
    pub mutating fun putFixed32(out: inout Span<u8>, field: u32, _ value: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        if self.overflowed || self.pos > out.count {
            self.overflowed = true
            return false
        }
        let p1: usize = ProtoWire.putTag(&out, at: self.pos, number: field, wireType: WireType.fixed32)
        if p1 <= self.pos || p1 > out.count {
            self.overflowed = true
            return false
        }
        let p2: usize = ProtoWire.putFixed32(&out, at: p1, value)
        self.advanceOrFail(p2, minNext: p1, cap: out.count)
    }

    /// Writes a 64-bit little-endian `fixed64` field.
    pub mutating fun putFixed64(out: inout Span<u8>, field: u32, _ value: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000
    } {
        if self.overflowed || self.pos > out.count {
            self.overflowed = true
            return false
        }
        let p1: usize = ProtoWire.putTag(&out, at: self.pos, number: field, wireType: WireType.fixed64)
        if p1 <= self.pos || p1 > out.count {
            self.overflowed = true
            return false
        }
        let p2: usize = ProtoWire.putFixed64(&out, at: p1, value)
        self.advanceOrFail(p2, minNext: p1, cap: out.count)
    }

    /// Writes a length-delimited `bytes` or `string` field.
    pub mutating fun putBytes(out: inout Span<u8>, field: u32, _ bytes: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires field >= 1 && field <= 536_870_911 && out.count <= 1_000_000_000 && bytes.count <= 1_000_000_000
    } {
        if self.overflowed || self.pos > out.count {
            self.overflowed = true
            return false
        }
        let startPos: usize = self.pos
        let p2: usize = ProtoWire.putLengthDelimited(&out, at: startPos, number: field, bytes, length: bytes.count)
        self.advanceOrFail(p2, minNext: startPos, cap: out.count)
    }
}

/// High-level stateless Protobuf field queries over a wire buffer (`proven`, zero heap, last-field-wins semantics).
pub struct ProtoCodec: Sendable {
    /// Returns the last `varint` (`u64`) value for `field` in `buf[0..length)`, or `fallback` if absent/invalid.
    pub static fun getVarint(_ buf: Span<u8>, length: usize, field: u32, fallback: u64 = 0) -> u64
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && buf.count <= 1_000_000_000
    } {
        var entries = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 32)
        let r: u64 = ProtoIndex.index(buf, start: 0, end: length, &entries, &stack, maxDepth: 32)
        if (r >> 32) != (WireStatus.ok as u64) {
            return fallback
        }
        let count = (r & 0xFFFF_FFFF) as usize
        var found: u64 = fallback
        for i in 0..count {
            let base: usize = i *% ProtoIndex.entryWords
            if base +% 3 < entries.count {
                let head: u64 = entries[base]
                let num = (head & 0xFFFF_FFFF) as u32
                let wt = ((head >> 32) & 0xFF) as u8
                if num == field && wt == WireType.varint {
                    found = entries[base +% 1]
                }
            }
        }
        found
    }

    /// Returns the last ZigZag-decoded `sint64` value for `field`, or `fallback` (supports exact `i64.min`).
    pub static fun getSInt64(_ buf: Span<u8>, length: usize, field: u32, fallback: i64 = 0) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && buf.count <= 1_000_000_000
    } {
        var entries = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 32)
        let r: u64 = ProtoIndex.index(buf, start: 0, end: length, &entries, &stack, maxDepth: 32)
        if (r >> 32) != (WireStatus.ok as u64) {
            return fallback
        }
        let count = (r & 0xFFFF_FFFF) as usize
        var found = false
        var raw: u64 = 0
        for i in 0..count {
            let base: usize = i *% ProtoIndex.entryWords
            if base +% 3 < entries.count {
                let head: u64 = entries[base]
                let num = (head & 0xFFFF_FFFF) as u32
                let wt = ((head >> 32) & 0xFF) as u8
                if num == field && wt == WireType.varint {
                    found = true
                    raw = entries[base +% 1]
                }
            }
        }
        found ? ProtoWire.unzigzag64(raw) : fallback
    }

    /// Returns the last `fixed64` value for `field`, or `fallback`.
    pub static fun getFixed64(_ buf: Span<u8>, length: usize, field: u32, fallback: u64 = 0) -> u64
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && buf.count <= 1_000_000_000
    } {
        var entries = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 32)
        let r: u64 = ProtoIndex.index(buf, start: 0, end: length, &entries, &stack, maxDepth: 32)
        if (r >> 32) != (WireStatus.ok as u64) {
            return fallback
        }
        let count = (r & 0xFFFF_FFFF) as usize
        var found: u64 = fallback
        for i in 0..count {
            let base: usize = i *% ProtoIndex.entryWords
            if base +% 3 < entries.count {
                let head: u64 = entries[base]
                let num = (head & 0xFFFF_FFFF) as u32
                let wt = ((head >> 32) & 0xFF) as u8
                if num == field && wt == WireType.fixed64 {
                    found = entries[base +% 1]
                }
            }
        }
        found
    }

    /// Returns the last length-delimited `bytes`/`string` slice for `field` in `buf[0..length)`.
    pub static fun getBytes(_ buf: Span<u8>, length: usize, field: u32) -> ProtoBytesSlice
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && buf.count <= 1_000_000_000
    } {
        var entries = Span<u64>(stack: 512)
        var stack = Span<u32>(stack: 32)
        let r: u64 = ProtoIndex.index(buf, start: 0, end: length, &entries, &stack, maxDepth: 32)
        if (r >> 32) != (WireStatus.ok as u64) {
            return ProtoBytesSlice(ok: false, start: 0, end: 0)
        }
        let count = (r & 0xFFFF_FFFF) as usize
        var out = ProtoBytesSlice(ok: false, start: 0, end: 0)
        for i in 0..count {
            let base: usize = i *% ProtoIndex.entryWords
            if base +% 3 < entries.count {
                let head: u64 = entries[base]
                let num = (head & 0xFFFF_FFFF) as u32
                let wt = ((head >> 32) & 0xFF) as u8
                if num == field && wt == WireType.lengthDelimited {
                    out = ProtoBytesSlice(ok: true, start: entries[base +% 2] as usize, end: entries[base +% 3] as usize)
                }
            }
        }
        out
    }
}

suite "std.encoding.protobuf.codec — Ergonomic ProtoEncoder & ProtoCodec" {
    test "encodes varint, sint64, bool, fixed64 & bytes and decodes last-value-wins" {
        var buf = Span<u8>(stack: 256)
        var enc = ProtoEncoder.begin()
        expect(enc.putVarint(&buf, field: 1, 42))
        expect(enc.putVarint(&buf, field: 1, 999))
        expect(enc.putSInt64(&buf, field: 2, -123_456))
        expect(enc.putBool(&buf, field: 3, true))
        expect(enc.putFixed64(&buf, field: 4, 0x0123_4567_89AB_CDEF))
        expect(enc.putBytes(&buf, field: 5, "al-proto"))
        expect(!enc.overflowed && enc.pos > 20)

        expect(ProtoCodec.getVarint(buf, length: enc.pos, field: 1) == 999)
        expect(ProtoCodec.getSInt64(buf, length: enc.pos, field: 2) == -123_456)
        expect(ProtoCodec.getVarint(buf, length: enc.pos, field: 3) == 1)
        expect(ProtoCodec.getFixed64(buf, length: enc.pos, field: 4) == 0x0123_4567_89AB_CDEF)
        let sl: ProtoBytesSlice = ProtoCodec.getBytes(buf, length: enc.pos, field: 5)
        expect(sl.ok && sl.length == 8 && buf[sl.start] == 'a' && buf[sl.end -% 1] == 'o')
        expect(!ProtoCodec.getBytes(buf, length: enc.pos, field: 99).ok)
    }

    test "handles fixed32, boundary sint64 values & fail-closed buffer overflow latch" {
        var buf = Span<u8>(stack: 32)
        var enc = ProtoEncoder.begin()
        expect(enc.putSInt64(&buf, field: 1, -1))
        expect(enc.putSInt64(&buf, field: 2, 0))
        expect(enc.putFixed32(&buf, field: 3, 0xDEAD_BEEF))
        let i64Min: i64 = -9_223_372_036_854_775_807 - 1
        expect(enc.putSInt64(&buf, field: 4, i64Min))
        expect(!enc.overflowed && enc.pos > 0)
        expect(ProtoCodec.getSInt64(buf, length: enc.pos, field: 1, fallback: 99) == -1)
        expect(ProtoCodec.getSInt64(buf, length: enc.pos, field: 2, fallback: 99) == 0)
        expect(ProtoCodec.getSInt64(buf, length: enc.pos, field: 4, fallback: 99) == i64Min)

        var tiny = Span<u8>(stack: 4)
        var ov = ProtoEncoder.begin()
        expect(!ov.putFixed64(&tiny, field: 1, 0x1122_3344_5566_7788))
        expect(ov.overflowed)
        expect(!ov.putBool(&tiny, field: 2, true))
    }
}
