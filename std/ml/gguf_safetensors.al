/// Verified zero-copy GGUF (v2/v3) & Safetensors header/tensor-bounds validators (`proven mod`, zero `unsafe`).
///
/// Directly incorporates Basalt's hardened file-format checks PLUS closes both alignment findings
/// identified in `basalt-formal-report/REPORT.md`:
/// - **GGUF (§4.4):** enforces BOTH section `dataOffset % alignment == 0` AND per-tensor `tensorOffset % alignment == 0`.
/// - **Safetensors (§4.5):** enforces BOTH `dataOffset % 2 == 0` AND per-tensor `(dataOffset + start) % dtypeAlign == 0`.
/// - Anti-DoS count ceilings and overflow-checked 64-bit slice arithmetic reject hostile model files before any read.
///
/// ```al
/// let okSpan: VerifiedTensorSpan = WeightFormatValidator.validateGgufTensorSpan(
///     dataOffset: 128, tensorOffset: 64, byteCount: 256, alignment: 32, fileBytes: 4096
/// )
/// expect(okSpan.ok && okSpan.fileOffset == 192 && WeightFormatValidator.alignUpChecked(offset: 100, alignment: 32) == 128)
/// ```
proven mod al.std.ml.gguf_safetensors

use al.std.ml.quant_types

/// Parsed & verified 24-byte GGUF v2/v3 file preamble.
pub struct GgufHeaderCheck: Sendable {
    /// `true` iff magic, version (`2..=3`), and anti-DoS tensor/metadata count ceilings all hold.
    pub let ok: bool
    /// GGUF format version (`2` or `3` when `ok == true`).
    pub let version: u32
    /// Number of tensors declared in the header.
    pub let tensorCount: u64
    /// Number of key-value metadata entries declared in the header.
    pub let metadataCount: u64
    /// Error code (`0` ok, `1` truncated, `2` bad magic, `3` unsupported version, `4` hostile count DoS).
    pub let errCode: u32
}

/// Verified Safetensors 8-byte length prefix and data-section offset.
pub struct SafetensorsHeaderCheck: Sendable {
    /// `true` iff header length is within `[2, 256 MiB]`, fits in `fileBytes`, starts with `{`, and `dataOffset` is even.
    pub let ok: bool
    /// Exact JSON header length in bytes.
    pub let headerBytes: u64
    /// Exact byte offset where the tensor data section begins (`8 + headerBytes`, guaranteed even).
    pub let dataOffset: u64
    /// Error code (`0` ok, `1` truncated, `2` header too large/empty, `3` not JSON object, `4` odd `dataOffset`).
    pub let errCode: u32
}

/// Verified byte-range slice descriptor inside a mapped GGUF or Safetensors weight file.
pub struct VerifiedTensorSpan: Sendable {
    /// `true` iff offset + byteCount does not overflow, fits within `fileBytes`, and satisfies alignment.
    pub let ok: bool
    /// Absolute byte offset from start of file (`dataOffset + relativeOffset`).
    pub let fileOffset: u64
    /// Exact byte length of the tensor payload.
    pub let byteCount: u64
    /// Error code (`0` ok, `1` bad alignment, `2` overflow, `3` out of file bounds, `4` inverted/empty range).
    pub let errCode: u32
}

/// Pure-`al` zero-copy GGUF & Safetensors format validators (zero heap, zero `unsafe`).
pub struct WeightFormatValidator: Sendable {
    /// Reads a little-endian `u32` from `buf[off..off+4)`.
    private static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off +% 4 <= buf.count
    } {
        (buf[off] as u32)
        | ((buf[off +% 1] as u32) << 8)
        | ((buf[off +% 2] as u32) << 16)
        | ((buf[off +% 3] as u32) << 24)
    }

    /// Reads a little-endian `u64` from `buf[off..off+8)`.
    private static fun readU64LE(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off +% 8 <= buf.count
    } {
        let lo = WeightFormatValidator.readU32LE(buf, at: off) as u64
        let hi = WeightFormatValidator.readU32LE(buf, at: off +% 4) as u64
        lo | (hi << 32)
    }

    /// Aligns `offset` upward to `alignment` (must be `> 0` and a multiple of `8`); returns `0` on overflow/invalid alignment.
    pub static fun alignUpChecked(offset: u64, alignment: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if alignment == 0 || (alignment % 8) != 0 {
            return 0
        }
        let rem: u64 = offset % alignment
        if rem == 0 {
            return offset
        }
        let pad: u64 = alignment -% rem
        if offset > 0xFFFF_FFFF_FFFF_FFFF -% pad {
            return 0
        }
        offset +% pad
    }

    /// Validates a 24-byte GGUF v2/v3 header prefix against total `fileBytes`.
    /// Enforces Basalt's anti-DoS bounds: each tensor descriptor is >= 25 B and each metadata pair >= 12 B.
    pub static fun validateGgufHeader(_ prefix: Span<u8>, fileBytes: u64) -> GgufHeaderCheck
    spec { effects no_alloc, no_recursion } {
        if prefix.count < 24 || fileBytes < 24 {
            return GgufHeaderCheck(ok: false, version: 0, tensorCount: 0, metadataCount: 0, errCode: 1)
        }
        let magic: u32 = WeightFormatValidator.readU32LE(prefix, at: 0)
        if magic != 0x4655_4747 {
            return GgufHeaderCheck(ok: false, version: 0, tensorCount: 0, metadataCount: 0, errCode: 2)
        }
        let ver: u32 = WeightFormatValidator.readU32LE(prefix, at: 4)
        if ver < 2 || ver > 3 {
            return GgufHeaderCheck(ok: false, version: ver, tensorCount: 0, metadataCount: 0, errCode: 3)
        }
        let tCnt: u64 = WeightFormatValidator.readU64LE(prefix, at: 8)
        let mCnt: u64 = WeightFormatValidator.readU64LE(prefix, at: 16)
        if tCnt > fileBytes / 25 || mCnt > fileBytes / 12 {
            return GgufHeaderCheck(ok: false, version: ver, tensorCount: tCnt, metadataCount: mCnt, errCode: 4)
        }
        GgufHeaderCheck(ok: true, version: ver, tensorCount: tCnt, metadataCount: mCnt, errCode: 0)
    }

    /// Validates one GGUF tensor placement with strict `general.alignment` enforcement (closes Basalt §4.4).
    pub static fun validateGgufTensorSpan(
        dataOffset: u64,
        tensorOffset: u64,
        byteCount: u64,
        alignment: u64,
        fileBytes: u64
    ) -> VerifiedTensorSpan
    spec { effects no_alloc, no_recursion } {
        if alignment == 0 || (alignment % 8) != 0 {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 1)
        }
        if (dataOffset % alignment) != 0 || (tensorOffset % alignment) != 0 {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 1)
        }
        if dataOffset > 0xFFFF_FFFF_FFFF_FFFF -% tensorOffset {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 2)
        }
        let absStart: u64 = dataOffset +% tensorOffset
        if absStart > 0xFFFF_FFFF_FFFF_FFFF -% byteCount {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 2)
        }
        let absEnd: u64 = absStart +% byteCount
        if absEnd > fileBytes {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 3)
        }
        VerifiedTensorSpan(ok: true, fileOffset: absStart, byteCount: byteCount, errCode: 0)
    }

    /// Validates a Safetensors 9-byte prefix against `fileBytes` (`<= 256 MiB` header cap, JSON `{`, even `dataOffset`).
    pub static fun validateSafetensorsHeader(_ prefix: Span<u8>, fileBytes: u64) -> SafetensorsHeaderCheck
    spec { effects no_alloc, no_recursion } {
        if prefix.count < 9 || fileBytes < 10 {
            return SafetensorsHeaderCheck(ok: false, headerBytes: 0, dataOffset: 0, errCode: 1)
        }
        let hLen: u64 = WeightFormatValidator.readU64LE(prefix, at: 0)
        let maxHeader: u64 = 268_435_456
        if hLen < 2 || hLen > maxHeader || hLen > fileBytes -% 8 {
            return SafetensorsHeaderCheck(ok: false, headerBytes: hLen, dataOffset: 0, errCode: 2)
        }
        if prefix[8] != 123 {
            return SafetensorsHeaderCheck(ok: false, headerBytes: hLen, dataOffset: 0, errCode: 3)
        }
        let dOff: u64 = 8 +% hLen
        if (dOff % 2) != 0 {
            return SafetensorsHeaderCheck(ok: false, headerBytes: hLen, dataOffset: dOff, errCode: 4)
        }
        SafetensorsHeaderCheck(ok: true, headerBytes: hLen, dataOffset: dOff, errCode: 0)
    }

    /// Validates one Safetensors `[start, end)` range with strict per-tensor dtype alignment (closes Basalt §4.5).
    pub static fun validateSafetensorsTensorSpan(
        dataOffset: u64,
        startOffset: u64,
        endOffset: u64,
        dtype: u32,
        fileBytes: u64
    ) -> VerifiedTensorSpan
    spec { effects no_alloc, no_recursion } {
        if endOffset < startOffset {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 4)
        }
        let len: u64 = endOffset -% startOffset
        let align: u64 = QuantTypes.dtypeAlignment(dtype)
        if dataOffset > 0xFFFF_FFFF_FFFF_FFFF -% startOffset {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 2)
        }
        let absStart: u64 = dataOffset +% startOffset
        if (absStart % align) != 0 || (len % align) != 0 {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 1)
        }
        if absStart > 0xFFFF_FFFF_FFFF_FFFF -% len {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 2)
        }
        if absStart +% len > fileBytes {
            return VerifiedTensorSpan(ok: false, fileOffset: 0, byteCount: 0, errCode: 3)
        }
        VerifiedTensorSpan(ok: true, fileOffset: absStart, byteCount: len, errCode: 0)
    }
}

test "WeightFormatValidator validates GGUF & Safetensors and rejects Basalt §4.4/§4.5 misaligned tensors" {
    // 1. Valid GGUF v3 header (2 tensors, 4 metadata pairs in 4096-byte file)
    var gguf = Span<u8>(stack: 24)
    gguf[0] = 0x47
    gguf[1] = 0x47
    gguf[2] = 0x55
    gguf[3] = 0x46
    gguf[4] = 3
    gguf[8] = 2
    gguf[16] = 4
    let gh: GgufHeaderCheck = WeightFormatValidator.validateGgufHeader(gguf, fileBytes: 4096)
    expect(gh.ok && gh.version == 3 && gh.tensorCount == 2 && gh.metadataCount == 4)

    // Hostile count DoS rejected (claims 1000 tensors in 4096 bytes)
    gguf[8] = 0xE8
    gguf[9] = 0x03
    expect(WeightFormatValidator.validateGgufHeader(gguf, fileBytes: 4096).errCode == 4)

    // Basalt §4.4 fix: GGUF per-tensor offset MUST be aligned to general.alignment (32)
    let gGood: VerifiedTensorSpan = WeightFormatValidator.validateGgufTensorSpan(
        dataOffset: 128, tensorOffset: 64, byteCount: 256, alignment: 32, fileBytes: 4096
    )
    expect(gGood.ok && gGood.fileOffset == 192 && gGood.byteCount == 256)
    let gMisalign: VerifiedTensorSpan = WeightFormatValidator.validateGgufTensorSpan(
        dataOffset: 128, tensorOffset: 12, byteCount: 256, alignment: 32, fileBytes: 4096
    )
    expect(!gMisalign.ok && gMisalign.errCode == 1)

    // 2. Valid Safetensors header (64-byte JSON starting with '{', even dataOffset = 72)
    var st = Span<u8>(stack: 16)
    st[0] = 64
    st[8] = 123
    let sh: SafetensorsHeaderCheck = WeightFormatValidator.validateSafetensorsHeader(st, fileBytes: 4096)
    expect(sh.ok && sh.headerBytes == 64 && sh.dataOffset == 72)

    // Odd dataOffset rejected
    st[0] = 63
    expect(WeightFormatValidator.validateSafetensorsHeader(st, fileBytes: 4096).errCode == 4)

    // Basalt §4.5 fix: individual F16 tensor starting at odd offset inside even data section is REJECTED
    let sGood: VerifiedTensorSpan = WeightFormatValidator.validateSafetensorsTensorSpan(
        dataOffset: 72, startOffset: 16, endOffset: 144, dtype: 1, fileBytes: 4096
    )
    expect(sGood.ok && sGood.fileOffset == 88 && sGood.byteCount == 128)
    let sOddF16: VerifiedTensorSpan = WeightFormatValidator.validateSafetensorsTensorSpan(
        dataOffset: 72, startOffset: 17, endOffset: 145, dtype: 1, fileBytes: 4096
    )
    expect(!sOddF16.ok && sOddF16.errCode == 1)
    let sOddF32: VerifiedTensorSpan = WeightFormatValidator.validateSafetensorsTensorSpan(
        dataOffset: 72, startOffset: 2, endOffset: 18, dtype: 0, fileBytes: 4096
    )
    expect(!sOddF32.ok && sOddF32.errCode == 1)
}
