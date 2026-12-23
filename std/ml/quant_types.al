/// Verified ML numeric & quantization layout geometry (`TensorDType`, `QuantSchemeId`, `FloatFtzSpec`)
/// (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's Apple Silicon inference core (`TensorDataType`, `QuantisationScheme`) with
/// overflow-checked, block-alignment-checked tensor byte-count proofs and IEEE-754 vs `--ftz` error tracking.
///
/// ```al
/// let q4: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 10, elements: 4096)
/// let ftz: FloatFtzSpec = FloatFtzSpec.advance(FloatFtzSpec.initial(dtypeTag: 0, ftzEnabled: true), steps: 128)
/// expect(q4.ok && q4.bytes == 2304 && ftz.errorUnits == 384)
/// ```
proven mod al.std.ml.quant_types

/// Element type tag for unquantized tensors or dequantization targets.
pub enum TensorDType: u32 {
    case f32 = 0
    case f16 = 1
    case bf16 = 2
    case fp8E4M3 = 3
    case fp8E5M2 = 4
    case i32 = 5
    case i8 = 6
    case u8 = 7
}

/// Packing scheme tag matching GGML (`Q4_0`..`Q6_K`), KIVI-4/2, TurboQuant-4/2, and dense dtypes.
pub enum QuantSchemeId: u32 {
    case denseF32 = 0
    case denseF16 = 1
    case denseBf16 = 2
    case denseFp8E4M3 = 3
    case denseFp8E5M2 = 4
    case q4Zero = 10
    case q4One = 11
    case q5Zero = 12
    case q5One = 13
    case q8Zero = 14
    case q2K = 20
    case q3K = 21
    case q4K = 22
    case q5K = 23
    case q6K = 24
    case kivi4 = 30
    case kivi2 = 31
    case tq4 = 32
    case tq2 = 33
}

/// Result of an overflow- and block-alignment-checked tensor byte-count query.
pub struct TensorByteCheck: Sendable {
    /// `true` iff element count is divisible by block size and byte count does not overflow `u64`.
    pub let ok: bool
    /// Exact byte length of the packed tensor when `ok == true` (`0` otherwise).
    pub let bytes: u64
    /// Error code (`0` ok, `1` misaligned to block size, `2` byte-count overflow, `3` invalid scheme).
    pub let errCode: u32
}

/// Outward-rounded accumulation error budget tracking both strict IEEE-754 and GPU/CPU `--ftz` flush-to-zero modes.
pub struct FloatFtzSpec: Sendable {
    /// Unit roundoff scaled in units of `2^-24` (`1` for `f32`, `8_192` for `f16`, `65_536` for `bf16`).
    pub let unitRoundoff: u64
    /// Extra subnormal flush-to-zero floor per operation (`0` under strict IEEE-754, non-zero under `--ftz`).
    pub let ftzPenalty: u64
    /// Cumulative outward error bound after `opCount` FMA/add operations.
    pub let errorUnits: u64
    /// Number of operations accumulated so far.
    pub let opCount: u32
    /// `true` when `--ftz` (flush-to-zero / DAZ) mode is active.
    pub let ftzEnabled: bool

    /// Initializes a zero-error bound for dtype `dtypeTag` (`0=f32`, `1=f16`, `2=bf16`) with explicit IEEE vs `--ftz` mode.
    pub static fun initial(dtypeTag: u32, ftzEnabled: bool) -> FloatFtzSpec
    spec {
        effects no_alloc, no_recursion
        ensures result.opCount == 0 && result.errorUnits == 0 && result.unitRoundoff >= 1
    } {
        let ur: u64 = dtypeTag == 2 ? 65_536 : (dtypeTag == 1 ? 8_192 : 1)
        let pen: u64 = ftzEnabled ? (dtypeTag == 1 ? 16_384 : 2) : 0
        FloatFtzSpec(unitRoundoff: ur, ftzPenalty: pen, errorUnits: 0, opCount: 0, ftzEnabled: ftzEnabled)
    }

    /// Advances the outward error bound by `steps` FMA/add steps without overflow.
    pub static fun advance(_ cur: FloatFtzSpec, steps: u32) -> FloatFtzSpec
    spec {
        effects no_alloc, no_recursion
        requires steps <= 1_000_000 && cur.opCount <= 1_000_000 && cur.errorUnits <= 1_000_000_000_000 && cur.unitRoundoff <= 100_000 && cur.ftzPenalty <= 100_000
        ensures result.opCount == cur.opCount +% steps && result.errorUnits >= cur.errorUnits
    } {
        let stepErr: u64 = (cur.unitRoundoff +% cur.ftzPenalty) *% (steps as u64)
        FloatFtzSpec(
            unitRoundoff: cur.unitRoundoff,
            ftzPenalty: cur.ftzPenalty,
            errorUnits: cur.errorUnits +% stepErr,
            opCount: cur.opCount +% steps,
            ftzEnabled: cur.ftzEnabled
        )
    }
}

/// Verified GGML, K-quant, KIVI, TurboQuant, and MLX affine block geometry & byte-count calculator.
pub struct QuantTypes: Sendable {
    /// Byte width of one scalar element for `dtype` (`TensorDType` tag `0..7`).
    pub static fun dtypeByteWidth(_ dtype: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == 1 || result == 2 || result == 4
    } {
        if dtype == 0 || dtype == 5 {
            return 4
        }
        if dtype == 1 || dtype == 2 {
            return 2
        }
        1
    }

    /// Required byte alignment for typed loads of `dtype` (`4` for `f32`/`i32`, `2` for `f16`/`bf16`, `1` for 8-bit).
    pub static fun dtypeAlignment(_ dtype: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == 1 || result == 2 || result == 4
    } {
        QuantTypes.dtypeByteWidth(dtype)
    }

    /// Number of scalar weights sharing one quantization block header.
    pub static fun blockElements(_ scheme: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 256
    } {
        if scheme <= 4 {
            return 1
        }
        if scheme >= 20 && scheme <= 24 {
            return 256
        }
        32
    }

    private static fun kQuantBlockBytes(_ scheme: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 210
    } {
        if scheme == 20 {
            return 84
        }
        if scheme == 21 {
            return 110
        }
        if scheme == 22 {
            return 144
        }
        if scheme == 23 {
            return 176
        }
        scheme == 24 ? 210 : 1
    }

    private static fun legacyAndKvBlockBytes(_ scheme: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 34
    } {
        if scheme >= 10 && scheme <= 13 {
            return 18 +% ((scheme -% 10) as u64) *% 2
        }
        if scheme == 14 {
            return 34
        }
        if scheme == 30 {
            return 20
        }
        if scheme == 31 {
            return 12
        }
        scheme == 32 ? 17 : (scheme == 33 ? 9 : 1)
    }

    /// Exact byte size of one packed quantization block (header + payload, matching GGML & Basalt byte-for-byte).
    pub static fun blockBytes(_ scheme: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 210
    } {
        if scheme == 0 {
            return 4
        }
        if scheme == 1 || scheme == 2 {
            return 2
        }
        if scheme == 3 || scheme == 4 {
            return 1
        }
        if scheme >= 20 && scheme <= 24 {
            return QuantTypes.kQuantBlockBytes(scheme)
        }
        QuantTypes.legacyAndKvBlockBytes(scheme)
    }

    /// Overflow- and block-alignment-checked total byte size for `elements` packed under `scheme`.
    pub static fun checkedTensorBytes(scheme: u32, elements: u64) -> TensorByteCheck
    spec {
        effects no_alloc, no_recursion
    } {
        let blkElems: u64 = QuantTypes.blockElements(scheme)
        let blkBytes: u64 = QuantTypes.blockBytes(scheme)
        if blkElems == 0 || blkBytes == 0 {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 3)
        }
        if (elements % blkElems) != 0 {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 1)
        }
        let blocks: u64 = elements / blkElems
        let maxBlocks: u64 = 0xFFFF_FFFF_FFFF_FFFF / blkBytes
        if blocks > maxBlocks {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 2)
        }
        TensorByteCheck(ok: true, bytes: blocks *% blkBytes, errCode: 0)
    }

    /// Overflow-checked byte count for MLX affine group packing (`bits` in `1..8`, `(groupSize * bits) % 8 == 0`).
    pub static fun checkedMlxAffineBytes(elements: u64, bits: u64, groupSize: u64) -> TensorByteCheck
    spec {
        effects no_alloc, no_recursion
    } {
        if bits == 0 || bits > 8 || groupSize == 0 || groupSize > 4096 {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 3)
        }
        let packedBits: u64 = groupSize *% bits
        if (packedBits % 8) != 0 {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 3)
        }
        if (elements % groupSize) != 0 {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 1)
        }
        let blkBytes: u64 = packedBits / 8
        let blocks: u64 = elements / groupSize
        let maxBlocks: u64 = 0xFFFF_FFFF_FFFF_FFFF / blkBytes
        if blocks > maxBlocks {
            return TensorByteCheck(ok: false, bytes: 0, errCode: 2)
        }
        TensorByteCheck(ok: true, bytes: blocks *% blkBytes, errCode: 0)
    }
}

test "QuantTypes GGML/K-quant/KIVI/TurboQuant/MLX block geometry & FloatFtzSpec bounds" {
    let q4: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 10, elements: 4096)
    expect(q4.ok && q4.bytes == 2304)
    let q8: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 14, elements: 3200)
    expect(q8.ok && q8.bytes == 3400)
    let q4k: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 22, elements: 2560)
    expect(q4k.ok && q4k.bytes == 1440)
    let q6k: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 24, elements: 2560)
    expect(q6k.ok && q6k.bytes == 2100)
    let kivi4: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 30, elements: 64)
    expect(kivi4.ok && kivi4.bytes == 40)
    let tq4: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 32, elements: 64)
    expect(tq4.ok && tq4.bytes == 34)
    let mlx4: TensorByteCheck = QuantTypes.checkedMlxAffineBytes(elements: 4096, bits: 4, groupSize: 64)
    expect(mlx4.ok && mlx4.bytes == 2048)

    let badAlign: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 10, elements: 33)
    expect(!badAlign.ok && badAlign.errCode == 1)
    let ovf: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 14, elements: 0xFFFF_FFFF_FFFF_FFE0)
    expect(!ovf.ok && ovf.errCode == 2)

    let ieee0: FloatFtzSpec = FloatFtzSpec.initial(dtypeTag: 0, ftzEnabled: false)
    let ftz0: FloatFtzSpec = FloatFtzSpec.initial(dtypeTag: 0, ftzEnabled: true)
    let ieee128: FloatFtzSpec = FloatFtzSpec.advance(ieee0, steps: 128)
    let ftz128: FloatFtzSpec = FloatFtzSpec.advance(ftz0, steps: 128)
    expect(ieee128.errorUnits == 128 && ftz128.errorUnits == 384 && ftz128.errorUnits > ieee128.errorUnits)
}
