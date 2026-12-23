/// `al.std.encoding.binary.verified_view` — Zero-copy, `O(N)` bounds-verified aligned binary view
/// (`rkyv` / Cap'n Proto / FlatBuffers-inspired, 100% `proven`, zero heap allocation, zero `unsafe`).
///
/// ```al
/// let short: Span<u8> = [0, 1, 2, 3]
/// expect(VerifiedView.validate(short, length: short.count).status == .frameTooShort)
/// ```
///
/// Binary wire layout (`little-endian`, deterministic, self-describing, fail-closed):
/// ```
/// [0.4)   magic        : u32 = 0x3156_4C41 ("ALV1")
/// [4.6)   version      : u16 = 1
/// [6.8)   fieldCount   : u16 (0.4096)
/// [8.12)  totalBytes   : u32 (== actual buffer length, 16.67_108_864)
/// [12.16) crc32        : u32 (FNV-1a-32 over header[0.12) + table + payload)
/// [16 . 16 + 12*N)     : field directory, each 12-byte entry:
///                           +0 tag    : u16
///                           +2 kind   : u8  (1=u64, 2=i64, 3=f64, 4=bool, 5=bytes/utf8)
///                           +3 flags  : u8  (0)
///                           +4 offset : u32 (byte offset into payload; >= payloadStart; aligned to kind)
///                           +8 length : u32 (exact byte length: 8 for u64/i64/f64, 1 for bool, any for bytes)
/// [16 + 12*N . total)  : payload region (non-overlapping, monotonic offsets)
/// ```
///
/// Security & Safety Invariants (`proven`):
/// - Single `O(N)` linear pass validates magic, version, total length, checksum, monotonic non-overlapping
///   field spans, kind-specific alignment (`8`-byte aligned for `u64`/`i64`/`f64`), and exact scalar lengths.
/// - Once `VerifiedView.validate` succeeds, every field read (`readU64`, `readI64`, `readBool`, `readBytesBounds`)
///   is **`O(1)`**, zero-copy directly on `Span<u8>` (or `mmap` buffer), with zero deserialization allocation.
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

suite "std.encoding.binary.verified_view — Zero-Copy Aligned Frame Validator" {
    test "validates empty zero-field frame & rejects short, bad-magic, bad-version & bad-checksum frames" {
        var frame = Span<u8>(stack: 32)
        // ALV1 magic (0x31564C41), version=1, fieldCount=0, totalBytes=16
        frame[0] = 0x41
        frame[1] = 0x4C
        frame[2] = 0x56
        frame[3] = 0x31
        frame[4] = 1
        frame[8] = 16
        let sum: u32 = VerifiedView.frameChecksum(frame, totalBytes: 16)
        frame[12] = (sum & 0xFF) as u8
        frame[13] = ((sum >> 8) & 0xFF) as u8
        frame[14] = ((sum >> 16) & 0xFF) as u8
        frame[15] = ((sum >> 24) & 0xFF) as u8

        let okView: VerifiedView = VerifiedView.validate(frame, length: 16)
        expect(okView.isValid && okView.fieldCount == 0 && okView.totalBytes == 16)
        expect(VerifiedView.validate(frame, length: 8).status == .frameTooShort)
        expect(VerifiedView.validate(frame, length: 17).status == .lengthMismatch)

        frame[15] ^= 1
        expect(VerifiedView.validate(frame, length: 16).status == .badChecksum)
        frame[4] = 2
        expect(VerifiedView.validate(frame, length: 16).status == .invalidVersion)
        frame[0] = 0
        expect(VerifiedView.validate(frame, length: 16).status == .invalidMagic)
    }
}
