/// `al.std.encoding.binary.verified_view` — Zero-copy, `O(N)` bounds-verified aligned binary view
/// (`rkyv` / Cap'n Proto / FlatBuffers-inspired, 100% `proven`, zero heap allocation, zero `unsafe`).
///
/// Binary wire layout (`little-endian`, deterministic, self-describing, fail-closed):
/// ```
/// [0..4)   magic        : u32 = 0x3156_4C41 ("ALV1")
/// [4..6)   version      : u16 = 1
/// [6..8)   fieldCount   : u16 (0..4096)
/// [8..12)  totalBytes   : u32 (== actual buffer length, 16..67_108_864)
/// [12..16) crc32        : u32 (FNV-1a-32 over header[0..12) + table + payload)
/// [16 .. 16 + 12*N)     : field directory, each 12-byte entry:
///                           +0 tag    : u16
///                           +2 kind   : u8  (1=u64, 2=i64, 3=f64, 4=bool, 5=bytes/utf8)
///                           +3 flags  : u8  (0)
///                           +4 offset : u32 (byte offset into payload; >= payloadStart; aligned to kind)
///                           +8 length : u32 (exact byte length: 8 for u64/i64/f64, 1 for bool, any for bytes)
/// [16 + 12*N .. total)  : payload region (non-overlapping, monotonic offsets!)
/// ```
///
/// Security & Safety Invariants (`proven`):
/// - Single `O(N)` linear pass validates magic, version, total length, checksum, monotonic non-overlapping
///   field spans, kind-specific alignment (`8`-byte aligned for `u64`/`i64`/`f64`), and exact scalar lengths.
/// - Once `VerifiedView.validate` succeeds, every field read (`readU64`, `readI64`, `readBool`, `readBytesBounds`)
///   is **`O(1)`**, zero-copy directly on `Span<u8>` (or `mmap` buffer), with zero deserialization allocation!
proven mod al.std.encoding.binary.verified_view

/// Field wire type tags for `VerifiedView`.
pub struct BinaryFieldKind: Sendable {
    pub static let u64Val: u8 = 1
    pub static let i64Val: u8 = 2
    pub static let f64Val: u8 = 3
    pub static let boolVal: u8 = 4
    pub static let bytesVal: u8 = 5
}

/// Validation status codes returned by `VerifiedView.validate`.
pub enum BinaryViewStatus: Equatable, Hashable, Sendable {
    case valid
    case frameTooShort
    case invalidMagic
    case invalidVersion
    case lengthMismatch
    case tooManyFields
    case badChecksum
    case badFieldKind
    case badAlignment
    case outOfBounds
    case overlappingFields
}

/// Verified slice coordinates for a zero-copy `bytes`/`utf8` field inside a `VerifiedView`.
pub struct VerifiedSlice: Equatable, Sendable {
    pub let ok: bool
    pub let offset: usize
    pub let length: usize
}

/// Verified zero-copy reader handle over an already-validated `Span<u8>` buffer (`proven`).
pub struct VerifiedView: Equatable, Sendable {
    /// Validation outcome (`.ok` iff every invariant was proven on the input bytes).
    pub let status: BinaryViewStatus
    /// Number of fields in the directory (`0..4096`).
    pub let fieldCount: usize
    /// Exact validated frame byte length.
    pub let totalBytes: usize
    /// Start offset of the payload region (`16 + 12 * fieldCount`).
    pub let payloadStart: usize

    invariant { self.fieldCount <= 4096 }

    /// `true` iff the underlying frame passed all structural, alignment, overlap, and checksum checks.
    pub var isValid: bool { self.status == .valid }

    private static fun fail(_ status: BinaryViewStatus) -> VerifiedView
    spec { effects no_alloc, no_recursion } {
        VerifiedView(status: status, fieldCount: 0, totalBytes: 0, payloadStart: 0)
    }

    private static fun makeOk(fieldCount: usize, totalBytes: usize, payloadStart: usize) -> VerifiedView
    spec {
        effects no_alloc, no_recursion
        requires fieldCount <= 4096 && payloadStart <= totalBytes
    } {
        VerifiedView(status: .valid, fieldCount: fieldCount, totalBytes: totalBytes, payloadStart: payloadStart)
    }

    /// Reads little-endian `u16` from `buf[at..at+2)`.
    pub static fun readLE16(_ buf: Span<u8>, at: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 2 <= buf.count
    } {
        (buf[at] as u16) | ((buf[at + 1] as u16) << 8)
    }

    /// Reads little-endian `u32` from `buf[at..at+4)`.
    pub static fun readLE32(_ buf: Span<u8>, at: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 4 <= buf.count
    } {
        (buf[at] as u32)
            | ((buf[at + 1] as u32) << 8)
            | ((buf[at + 2] as u32) << 16)
            | ((buf[at + 3] as u32) << 24)
    }

    /// Reads little-endian `u64` from `buf[at..at+8)`.
    pub static fun readLE64(_ buf: Span<u8>, at: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires at <= 67_108_864 && at + 8 <= buf.count
    } {
        let lo = VerifiedView.readLE32(buf, at: at) as u64
        let hi = VerifiedView.readLE32(buf, at: at + 4) as u64
        lo | (hi << 32)
    }

    /// Computes deterministic 32-bit FNV-1a integrity checksum over header `[0..12)` + body `[16..totalBytes)`.
    pub static fun frameChecksum(_ buf: Span<u8>, totalBytes: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires totalBytes >= 16 && totalBytes <= buf.count && totalBytes <= 67_108_864
    } {
        var h: u32 = 0x811C_9DC5
        for i in 0..12 {
            h = (h ^ (buf[i] as u32)) *% 0x0100_0193
        }
        for j in 16..totalBytes {
            h = (h ^ (buf[j] as u32)) *% 0x0100_0193
        }
        h
    }

    private static fun validateEntry(kind: u8, off: usize, len: usize, minOff: usize, totalBytes: usize) -> BinaryViewStatus
    spec { effects no_alloc, no_recursion } {
        if kind < 1 || kind > 5 {
            return .badFieldKind
        }
        let isScalar8: bool = kind <= BinaryFieldKind.f64Val
        if isScalar8 && ((off & 7) != 0 || len != 8) {
            return .badAlignment
        }
        if kind == BinaryFieldKind.boolVal && len != 1 {
            return .badAlignment
        }
        if off < minOff {
            return .overlappingFields
        }
        if off > totalBytes || len > totalBytes -% off {
            return .outOfBounds
        }
        .valid
    }

    private static fun validateHeader(_ buf: Span<u8>, length: usize) -> BinaryViewStatus
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && length <= 67_108_864
    } {
        if length < 16 {
            return .frameTooShort
        }
        if VerifiedView.readLE32(buf, at: 0) != 0x3156_4C41 {
            return .invalidMagic
        }
        if VerifiedView.readLE16(buf, at: 4) != 1 {
            return .invalidVersion
        }
        let fieldCount = VerifiedView.readLE16(buf, at: 6) as usize
        let total = VerifiedView.readLE32(buf, at: 8) as usize
        if fieldCount > 4096 {
            return .tooManyFields
        }
        if total != length {
            return .lengthMismatch
        }
        let payloadStart: usize = 16 +% (fieldCount *% 12)
        if payloadStart > total {
            return .outOfBounds
        }
        if VerifiedView.frameChecksum(buf, totalBytes: total) != VerifiedView.readLE32(buf, at: 12) {
            return .badChecksum
        }
        .valid
    }

    /// Performs single-pass `O(N)` validation of an untrusted binary frame in `buf[0..length)`.
    pub static fun validate(_ buf: Span<u8>, length: usize) -> VerifiedView
    spec {
        effects no_alloc, no_recursion
        requires length <= buf.count && length <= 67_108_864
    } {
        let hst: BinaryViewStatus = VerifiedView.validateHeader(buf, length: length)
        if hst != .valid {
            return VerifiedView.fail(hst)
        }
        let fieldCount = VerifiedView.readLE16(buf, at: 6) as usize
        let total = VerifiedView.readLE32(buf, at: 8) as usize
        let payloadStart: usize = 16 +% (fieldCount *% 12)
        if fieldCount > 4096 || payloadStart > total {
            return VerifiedView.fail(.outOfBounds)
        }
        var cursor: usize = payloadStart
        for i in 0..fieldCount {
            let entryAt: usize = 16 +% (i *% 12)
            let kind: u8 = buf[entryAt +% 2]
            let off = VerifiedView.readLE32(buf, at: entryAt +% 4) as usize
            let len = VerifiedView.readLE32(buf, at: entryAt +% 8) as usize
            let st: BinaryViewStatus = VerifiedView.validateEntry(
                kind: kind, off: off, len: len, minOff: cursor, totalBytes: total
            )
            if st != .valid {
                return VerifiedView.fail(st)
            }
            cursor = off +% len
        }
        VerifiedView.makeOk(fieldCount: fieldCount, totalBytes: total, payloadStart: payloadStart)
    }

    /// `O(1)` lookup of field `index` as `u64` (`0` if invalid/kind mismatch).
    pub fun readU64(_ buf: Span<u8>, index: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.totalBytes <= buf.count && self.totalBytes <= 67_108_864
    } {
        if !self.isValid || index >= self.fieldCount {
            return 0
        }
        let e: usize = 16 +% (index *% 12)
        if e +% 12 > self.totalBytes || buf[e +% 2] != BinaryFieldKind.u64Val {
            return 0
        }
        let off = VerifiedView.readLE32(buf, at: e +% 4) as usize
        if off +% 8 > self.totalBytes {
            return 0
        }
        VerifiedView.readLE64(buf, at: off)
    }

    /// `O(1)` lookup of field `index` as `bool` (`false` if invalid/kind mismatch).
    pub fun readBool(_ buf: Span<u8>, index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.totalBytes <= buf.count && self.totalBytes <= 67_108_864
    } {
        if !self.isValid || index >= self.fieldCount {
            return false
        }
        let e: usize = 16 +% (index *% 12)
        if e +% 12 > self.totalBytes || buf[e +% 2] != BinaryFieldKind.boolVal {
            return false
        }
        let off = VerifiedView.readLE32(buf, at: e +% 4) as usize
        off < self.totalBytes && buf[off] != 0
    }

    /// `O(1)` zero-copy slice lookup for `bytes`/`utf8` field `index`.
    pub fun readSlice(_ buf: Span<u8>, index: usize) -> VerifiedSlice
    spec {
        effects no_alloc, no_recursion
        requires self.totalBytes <= buf.count && self.totalBytes <= 67_108_864
    } {
        if !self.isValid || index >= self.fieldCount {
            return VerifiedSlice(ok: false, offset: 0, length: 0)
        }
        let e: usize = 16 +% (index *% 12)
        if e +% 12 > self.totalBytes || buf[e +% 2] != BinaryFieldKind.bytesVal {
            return VerifiedSlice(ok: false, offset: 0, length: 0)
        }
        let off = VerifiedView.readLE32(buf, at: e +% 4) as usize
        let len = VerifiedView.readLE32(buf, at: e +% 8) as usize
        if off > self.totalBytes || len > self.totalBytes -% off {
            return VerifiedSlice(ok: false, offset: 0, length: 0)
        }
        VerifiedSlice(ok: true, offset: off, length: len)
    }
}

/// Zero-allocation builder for `VerifiedView` binary frames (`proven`).
pub struct BinaryViewWriter: Sendable {
    pub var fieldCount: usize
    pub var maxFields: usize
    pub var payloadPos: usize

    /// Initializes a writer reserving directory space for `maxFields` entries inside `out`.
    pub static fun begin(maxFields: usize) -> BinaryViewWriter
    spec {
        effects no_alloc, no_recursion
        requires maxFields <= 4096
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
        self.fieldCount = self.fieldCount +% 1
        true
    }

    /// Appends an 8-byte aligned `u64` field.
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

    /// Appends a 1-byte `bool` field.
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

    /// Appends a zero-copy byte slice field.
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

    /// Finalizes the header + FNV-1a-32 checksum and returns total frame byte count (`0` on error).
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

suite "std.encoding.binary.verified_view — Zero-Copy Aligned Verified Binary Frame" {
    test "round-trips aligned u64, bool & bytes zero-copy" {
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
        expect(sl.ok)
        expect(sl.length == 12)
        expect(buf[sl.offset] == 'a')
        expect(buf[sl.offset +% 11] == 'y')
    }

    test "rejects tampered checksum, short frames & bad magic fail-closed" {
        var buf = Span<u8>(stack: 256)
        var w = BinaryViewWriter.begin(maxFields: 1)
        expect(w.putBytes(&buf, tag: 3, "al-zero-copy"))
        let frameLen: usize = w.finish(&buf)
        let sl: VerifiedSlice = VerifiedView.validate(buf, length: frameLen).readSlice(buf, index: 0)
        buf[sl.offset] = 'X'
        let badSum: VerifiedView = VerifiedView.validate(buf, length: frameLen)
        expect(!badSum.isValid)
        expect(badSum.status == .badChecksum)
        expect(VerifiedView.validate(buf, length: 8).status == .frameTooShort)
        buf[0] = 0
        expect(VerifiedView.validate(buf, length: frameLen).status == .invalidMagic)
    }
}
