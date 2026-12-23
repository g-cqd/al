/// `al.std.encoding.binary.writer` — Zero-allocation frame builder for `VerifiedView` (`proven`).
///
/// Writes deterministic little-endian `ALV1` binary frames into a caller-owned `Span<u8>` buffer:
/// 16-byte header (magic, version, field count, total length, FNV-1a-32 checksum), followed by a
/// fixed 12-byte-per-field directory and a non-overlapping, kind-aligned payload region.
///
/// ```al
/// var buf = Span<u8>(stack: 64)
/// var w = BinaryViewWriter.begin(maxFields: 1)
/// expect(w.putBool(&buf, tag: 1, true))
/// let n: usize = w.finish(&buf)
/// let view: VerifiedView = VerifiedView.validate(buf, length: n)
/// expect(view.isValid && view.fieldCount == 1 && view.readBool(buf, index: 0))
/// ```
proven mod al.std.encoding.binary.writer

use al.std.encoding.binary.verified_view

/// Zero-allocation builder for `VerifiedView` binary frames (`proven`, `no_alloc`, `no_recursion`).
pub struct BinaryViewWriter: Sendable {
    /// Number of field directory entries written so far.
    pub var fieldCount: usize
    /// Reserved capacity of the field directory (`0..=4096`).
    pub let maxFields: usize
    /// Current byte cursor into the payload region.
    pub var payloadPos: usize

    invariant { self.maxFields <= 4096 }

    /// Initializes a writer reserving directory space for `maxFields` entries inside the target buffer.
    pub static fun begin(maxFields: usize) -> BinaryViewWriter
    spec {
        effects no_alloc, no_recursion
        requires maxFields <= 4096
        ensures result.fieldCount == 0 && result.maxFields == maxFields
    } {
        BinaryViewWriter(fieldCount: 0, maxFields: maxFields, payloadPos: 16 +% (maxFields *% 12))
    }

    private static fun writeLE16(out: inout Span<u8>, at: usize, _ v: u16)
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 2 <= out.count
    } {
        out[at] = (v & 0xFF) as u8
        out[at +% 1] = ((v >> 8) & 0xFF) as u8
    }

    private static fun writeLE32(out: inout Span<u8>, at: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 4 <= out.count
    } {
        out[at] = (v & 0xFF) as u8
        out[at +% 1] = ((v >> 8) & 0xFF) as u8
        out[at +% 2] = ((v >> 16) & 0xFF) as u8
        out[at +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun writeLE64(out: inout Span<u8>, at: usize, _ v: u64)
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 8 <= out.count
    } {
        BinaryViewWriter.writeLE32(&out, at: at, (v & 0xFFFF_FFFF) as u32)
        BinaryViewWriter.writeLE32(&out, at: at +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    private mutating fun writeEntry(out: inout Span<u8>, tag: u16, kind: u8, off: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 67_108_864
    } {
        if self.fieldCount >= self.maxFields {
            return false
        }
        let e: usize = 16 +% (self.fieldCount *% 12)
        if e +% 12 > out.count {
            return false
        }
        BinaryViewWriter.writeLE16(&out, at: e, tag)
        out[e +% 2] = kind
        out[e +% 3] = 0
        BinaryViewWriter.writeLE32(&out, at: e +% 4, off as u32)
        BinaryViewWriter.writeLE32(&out, at: e +% 8, len as u32)
        self.fieldCount +%= 1
        true
    }

    /// Appends an 8-byte aligned `u64` field, zero-filling any alignment padding bytes.
    /// Returns `false` if the directory or output buffer lacks space.
    pub mutating fun putU64(out: inout Span<u8>, tag: u16, _ value: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 67_108_864
    } {
        let rem: usize = self.payloadPos & 7
        let pad: usize = rem == 0 ? 0 : (8 -% rem)
        let aligned: usize = self.payloadPos +% pad
        if aligned > out.count || out.count -% aligned < 8 {
            return false
        }
        for z in self.payloadPos..aligned {
            out[z] = 0
        }
        BinaryViewWriter.writeLE64(&out, at: aligned, value)
        if !self.writeEntry(&out, tag: tag, kind: BinaryFieldKind.u64Val, off: aligned, len: 8) {
            return false
        }
        self.payloadPos = aligned +% 8
        true
    }

    /// Appends a 1-byte `bool` field (`0` or `1`). Returns `false` if space is insufficient.
    pub mutating fun putBool(out: inout Span<u8>, tag: u16, _ value: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 67_108_864
    } {
        if self.payloadPos >= out.count {
            return false
        }
        let off: usize = self.payloadPos
        out[off] = value ? 1 : 0
        if !self.writeEntry(&out, tag: tag, kind: BinaryFieldKind.boolVal, off: off, len: 1) {
            return false
        }
        self.payloadPos = off +% 1
        true
    }

    /// Appends a raw byte-slice field copied verbatim into the payload region.
    /// Returns `false` if the directory or output buffer lacks space.
    pub mutating fun putBytes(out: inout Span<u8>, tag: u16, _ bytes: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 67_108_864 && bytes.count <= 67_108_864
    } {
        if self.payloadPos > out.count || out.count -% self.payloadPos < bytes.count {
            return false
        }
        let off: usize = self.payloadPos
        for i in 0..bytes.count {
            out[off +% i] = bytes[i]
        }
        if !self.writeEntry(&out, tag: tag, kind: BinaryFieldKind.bytesVal, off: off, len: bytes.count) {
            return false
        }
        self.payloadPos = off +% bytes.count
        true
    }

    /// Finalizes the 16-byte header and FNV-1a-32 checksum.
    /// Returns the total serialized frame length in bytes, or `0` if `fieldCount != maxFields` or `out` is too small.
    pub fun finish(out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 67_108_864
    } {
        if self.fieldCount != self.maxFields || self.payloadPos < 16 || self.payloadPos > out.count {
            return 0
        }
        BinaryViewWriter.writeLE32(&out, at: 0, 0x3156_4C41)
        BinaryViewWriter.writeLE16(&out, at: 4, 1)
        BinaryViewWriter.writeLE16(&out, at: 6, self.fieldCount as u16)
        BinaryViewWriter.writeLE32(&out, at: 8, self.payloadPos as u32)
        let sum: u32 = VerifiedView.frameChecksum(out, totalBytes: self.payloadPos)
        BinaryViewWriter.writeLE32(&out, at: 12, sum)
        self.payloadPos
    }
}

suite "std.encoding.binary.writer — Zero-Alloc VerifiedView Frame Builder" {
    test "round-trips aligned u64, bool & bytes zero-copy through VerifiedView" {
        var buf = Span<u8>(stack: 256)
        var w = BinaryViewWriter.begin(maxFields: 3)
        expect(w.putU64(&buf, tag: 1, 0xDEAD_BEEF_CAFE_BABE))
        expect(w.putBool(&buf, tag: 2, true))
        expect(w.putBytes(&buf, tag: 3, "al-zero-copy"))
        let frameLen: usize = w.finish(&buf)
        expect(frameLen > 52)

        let view: VerifiedView = VerifiedView.validate(buf, length: frameLen)
        expect(view.isValid)
        expect(view.fieldCount == 3)
        expect(view.totalBytes == frameLen)
        expect(view.readU64(buf, index: 0) == 0xDEAD_BEEF_CAFE_BABE)
        expect(view.readBool(buf, index: 1))
        let sl: VerifiedSlice = view.readSlice(buf, index: 2)
        expect(sl.ok && sl.length == 12 && buf[sl.offset] == 'a' && buf[sl.offset +% 11] == 'y')
    }

    test "rejects tampered checksum, excess fields & incomplete finish fail-closed" {
        var buf = Span<u8>(stack: 256)
        var w = BinaryViewWriter.begin(maxFields: 1)
        expect(w.finish(&buf) == 0)
        expect(w.putBytes(&buf, tag: 3, "al-zero-copy"))
        expect(!w.putBool(&buf, tag: 4, false))
        let frameLen: usize = w.finish(&buf)
        let sl: VerifiedSlice = VerifiedView.validate(buf, length: frameLen).readSlice(buf, index: 0)
        buf[sl.offset] = 'X'
        let badSum: VerifiedView = VerifiedView.validate(buf, length: frameLen)
        expect(!badSum.isValid && badSum.status == .badChecksum)
        expect(VerifiedView.validate(buf, length: 8).status == .frameTooShort)
        buf[0] = 0
        expect(VerifiedView.validate(buf, length: frameLen).status == .invalidMagic)
    }
}
