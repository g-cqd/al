/// Verified TurboQuant + Extended RaBitQ Codec (Zandieh et al., ICLR 2026; Gao et al., SIGMOD 2025)
/// (`proven mod`, zero `unsafe`, SIMD-accelerated).
///
/// Ported from Basalt's `TurboQuantCodec.swift`:
/// 1. Deterministic Rademacher diagonal signs `D` (`+1` / `-1` from SplitMix64 seed) + in-place
///    orthonormal Fast Walsh-Hadamard Transform (`H * D / sqrt(d)`) in O(`d log d`) butterfly stages.
/// 2. 4-bit Gaussian/Beta Lloyd-Max scalar quantization over rotated unit-sphere coordinates (`16` centroids).
/// 3. Extended RaBitQ unbiased length-renormalization (`renormScale = ||x|| / max(<u, x_hat>, 1e-6)`)
///    giving unbiased inner products `<q, x> ≈ renormScale * <H*D*q, x_hat>` with zero extra bit-plane.
///
/// ```al
/// var signs = Span<f32>(stack: 16)
/// expect(TurboQuant.isPowerOfTwoDim(64) && !TurboQuant.isPowerOfTwoDim(12))
/// expect(TurboQuant.fillRademacherSigns(dim: 16, seed: 42, &signs) && (signs[0] == 1.0 || signs[0] == -1.0))
/// ```
proven mod al.std.ml.turboquant

use al.std.intrinsics.accel
use al.std.math.float_math
use al.std.math.random
use al.std.ml.dequant

/// Packed TurboQuant-4 RaBitQ vector header (`norm` + `renormScale`) paired with caller's `d / 2` nibble bytes.
pub struct TurboQuantHeader: Sendable {
    /// Original L2 norm `||x||_2`.
    pub let norm: f32
    /// Unbiased RaBitQ length-renormalization scale `||x||_2 / <u, x_hat>`.
    pub let renormScale: f32
    /// Vector dimension `d` (power of two `>= 8`).
    pub let dim: usize
}

/// `al` TurboQuant-4 / Extended RaBitQ orthogonal rotation, Lloyd-Max quantizer & unbiased inner product.
pub struct TurboQuant: Sendable {
    /// Non-recursive magnitude lookup for 4-bit standard-normal Lloyd-Max half-codebook (`idx` in `0..7`).
    private static fun unitGaussianNegHalf(_ idx: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if idx < 4 {
            if idx == 0 {
                return -2.7326
            }
            if idx == 1 {
                return -2.0690
            }
            return idx == 2 ? -1.6180 : -1.2562
        }
        if idx == 4 {
            return -0.9424
        }
        if idx == 5 {
            return -0.6568
        }
        idx == 6 ? -0.3881 : -0.1284
    }

    /// 4-bit standard-normal Lloyd-Max centroid `idx` (`0..15`, Max 1960 / Lloyd 1982, scaled by `1 / sqrt(d)`).
    pub static fun unitGaussianCentroid(_ idx: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if idx < 8 {
            return TurboQuant.unitGaussianNegHalf(idx)
        }
        0.0 - TurboQuant.unitGaussianNegHalf(15 -% idx)
    }

    /// Fills `signs[0..dim)` with deterministic Rademacher `+1.0` / `-1.0` values from `seed` (canonical `SplitMix64`).
    pub static fun fillRademacherSigns(dim: usize, seed: u64, signs: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if dim == 0 || dim > signs.count {
            return false
        }
        var rng = SplitMix64(seed: seed)
        for i in 0..dim {
            signs[i] = (rng.next() & 1) == 0 ? 1.0 : -1.0
        }
        true
    }

    /// Returns `true` iff `d >= 8` and `d` is a power of two (`(d & (d - 1)) == 0`).
    pub static fun isPowerOfTwoDim(_ d: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        d >= 8 && (d & (d -% 1)) == 0
    }

    /// Applies an in-place orthonormal Fast Walsh-Hadamard Transform (`H / sqrt(d)`) on `buf[0..dim)`.
    /// Uses 4-wide NEON SIMD for all butterfly stages with stride `>= 4`.
    pub static fun fwhtInPlace(buf: inout Span<f32>, dim: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TurboQuant.isPowerOfTwoDim(dim) || dim > buf.count {
            return false
        }
        // Stage h=1 and h=2 (small-stride scalar butterflies)
        var i: usize = 0
        while i < dim limit 65_536 {
            let a0: f32 = buf[i]
            let a1: f32 = buf[i +% 1]
            let a2: f32 = buf[i +% 2]
            let a3: f32 = buf[i +% 3]
            let b0: f32 = a0 + a1
            let b1: f32 = a0 - a1
            let b2: f32 = a2 + a3
            let b3: f32 = a2 - a3
            buf[i] = b0 + b2
            buf[i +% 1] = b1 + b3
            buf[i +% 2] = b0 - b2
            buf[i +% 3] = b1 - b3
            i +%= 4
        }
        // Stage h = 4 via 4-wide Simd4<f32>
        var base4: usize = 0
        while base4 < dim limit 65_536 {
            let lo4 = Simd4<f32>.load(buf, at: base4)
            let hi4 = Simd4<f32>.load(buf, at: base4 +% 4)
            (lo4 + hi4).store(&buf, at: base4)
            (lo4 - hi4).store(&buf, at: base4 +% 4)
            base4 +%= 8
        }
        // Stages h = 8, 16, ..., dim/2 via 256-bit Simd8<f32> (AVX2 %ymm / RVV / 2xNEON)
        var h: usize = 8
        while h < dim limit 20 {
            let step: usize = h << 1
            var base: usize = 0
            while base < dim limit 65_536 {
                var j: usize = 0
                while j < h limit 32_768 {
                    let lo: Simd8<f32> = Simd8<f32>.load(buf, base +% j)
                    let hi: Simd8<f32> = Simd8<f32>.load(buf, base +% j +% h)
                    (lo + hi).store(&buf, base +% j)
                    (lo - hi).store(&buf, base +% j +% h)
                    j +%= 8
                }
                base +%= step
            }
            h = step
        }
        let invSqrt8: Simd8<f32> = Simd8<f32>.splat(1.0 / FloatMath.sqrt(dim as f32))
        var k: usize = 0
        while k < dim limit 32_768 {
            (Simd8<f32>.load(buf, k) * invSqrt8).store(&buf, k)
            k +%= 8
        }
        true
    }

    /// Applies randomized orthogonal preconditioning `out = (H * D / sqrt(d)) * src` via 256-bit `Simd8<f32>`.
    pub static fun rotateOrthogonal(_ src: Span<f32>, _ signs: Span<f32>, dim: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TurboQuant.isPowerOfTwoDim(dim) || dim > src.count || dim > signs.count || dim > out.count {
            return false
        }
        var k: usize = 0
        while k < dim limit 32_768 {
            (Simd8<f32>.load(src, k) * Simd8<f32>.load(signs, k)).store(&out, k)
            k +%= 8
        }
        TurboQuant.fwhtInPlace(&out, dim: dim)
    }

    /// Finds nearest 4-bit centroid index `0..15` via 4-step binary search over scaled Lloyd-Max centroids.
    private static fun nearestCode4(_ v: f32, _ cents: Span<f32>) -> u8
    spec { effects no_alloc, no_recursion } {
        var lo: usize = 0
        var hi: usize = 15
        for _step in 0..4 {
            let mid: usize = (lo +% hi) >> 1
            let boundary: f32 = 0.5 * (cents[mid] + cents[mid +% 1])
            if v > boundary {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        lo as u8
    }

    /// Fills `cents[0..16)` with the dimension-scaled `1 / sqrt(dim)` 4-bit Lloyd-Max codebook.
    pub static fun fillCodebook4(dim: usize, cents: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if dim == 0 || cents.count < 16 {
            return false
        }
        let invSqrt: f32 = 1.0 / FloatMath.sqrt(dim as f32)
        for i in 0..16 {
            cents[i] = TurboQuant.unitGaussianCentroid(i) * invSqrt
        }
        true
    }

    /// Quantizes `vec[0..dim)` using `H * D / sqrt(d)` + 4-bit Lloyd-Max + Extended RaBitQ length-renormalization.
    /// Writes `dim / 2` packed nibble bytes into `outCodes` and returns `TurboQuantHeader`.
    pub static fun quantizeRenorm4(
        _ vec: Span<f32>,
        _ signs: Span<f32>,
        _ cents: Span<f32>,
        dim: usize,
        rotScratch: inout Span<f32>,
        outCodes: inout Span<u8>
    ) -> TurboQuantHeader
    spec { effects no_alloc, no_recursion } {
        if !TurboQuant.isPowerOfTwoDim(dim) || dim > vec.count || dim > rotScratch.count || dim / 2 > outCodes.count || cents.count < 16 {
            return TurboQuantHeader(norm: 0.0, renormScale: 0.0, dim: 0)
        }
        let norm: f32 = FloatMath.sqrt(AlAccel.dotF32(vec, vec, count: dim))
        if norm <= 0.0000001 || !FloatMath.isFinite(norm) {
            for j in 0..(dim / 2) {
                outCodes[j] = 0
            }
            return TurboQuantHeader(norm: 0.0, renormScale: 0.0, dim: dim)
        }
        let invNorm: f32 = 1.0 / norm
        var k: usize = 0
        let vInv8: Simd8<f32> = Simd8<f32>.splat(invNorm)
        while k < dim limit 32_768 {
            (Simd8<f32>.load(vec, k) * vInv8 * Simd8<f32>.load(signs, k)).store(&rotScratch, k)
            k +%= 8
        }
        let _ok: bool = TurboQuant.fwhtInPlace(&rotScratch, dim: dim)
        var vDotUX = Simd4<f32>.splat(0.0)
        let pairs: usize = dim / 2
        var j: usize = 0
        while j +% 2 <= pairs limit 32_768 {
            let qOff: usize = j *% 2
            let c0: u8 = TurboQuant.nearestCode4(rotScratch[qOff], cents)
            let c1: u8 = TurboQuant.nearestCode4(rotScratch[qOff +% 1], cents)
            let c2: u8 = TurboQuant.nearestCode4(rotScratch[qOff +% 2], cents)
            let c3: u8 = TurboQuant.nearestCode4(rotScratch[qOff +% 3], cents)
            outCodes[j] = c0 | (c1 << 4)
            outCodes[j +% 1] = c2 | (c3 << 4)
            let vC = Simd4<f32>.make(cents[c0 as usize], cents[c1 as usize], cents[c2 as usize], cents[c3 as usize])
            vDotUX = Simd4<f32>.load(rotScratch, at: qOff).fma(vC, vDotUX)
            j +%= 2
        }
        let dotUX: f32 = vDotUX.reduceAdd()
        let denom: f32 = dotUX > 0.000001 ? dotUX : 0.000001
        TurboQuantHeader(norm: norm, renormScale: norm / denom, dim: dim)
    }

    /// Computes unbiased Extended RaBitQ inner product `<q, x> ≈ hdr.renormScale * <rotQ, x_hat>`
    /// given pre-rotated query `rotQ = (H * D / sqrt(d)) * q` and packed 4-bit codes `codes[0..dim/2)`.
    /// Unrolls 4 bytes (8 dims) per iteration into dual 4-wide NEON `Simd4<f32>.fma` (`FMLA.4S`) accumulators.
    pub static fun innerProductRenorm4(
        _ rotQ: Span<f32>,
        _ codes: Span<u8>,
        _ cents: Span<f32>,
        hdr: TurboQuantHeader
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        let dim: usize = hdr.dim
        if dim == 0 || dim > rotQ.count || dim / 2 > codes.count || cents.count < 16 {
            return 0.0
        }
        var vAcc0 = Simd4<f32>.splat(0.0)
        var vAcc1 = vAcc0
        let pairs: usize = dim / 2
        var j: usize = 0
        while j +% 4 <= pairs limit 16_384 {
            let b0: u8 = codes[j]
            let b1: u8 = codes[j +% 1]
            let b2: u8 = codes[j +% 2]
            let b3: u8 = codes[j +% 3]
            let qOff: usize = j *% 2
            let vC0 = Simd4<f32>.make(cents[(b0 & 0x0F) as usize], cents[(b0 >> 4) as usize], cents[(b1 & 0x0F) as usize], cents[(b1 >> 4) as usize])
            let vC1 = Simd4<f32>.make(cents[(b2 & 0x0F) as usize], cents[(b2 >> 4) as usize], cents[(b3 & 0x0F) as usize], cents[(b3 >> 4) as usize])
            vAcc0 = Simd4<f32>.load(rotQ, at: qOff).fma(vC0, vAcc0)
            vAcc1 = Simd4<f32>.load(rotQ, at: qOff +% 4).fma(vC1, vAcc1)
            j +%= 4
        }
        while j +% 2 <= pairs limit 2 {
            let b0: u8 = codes[j]
            let b1: u8 = codes[j +% 1]
            let qOff: usize = j *% 2
            let vC = Simd4<f32>.make(cents[(b0 & 0x0F) as usize], cents[(b0 >> 4) as usize], cents[(b1 & 0x0F) as usize], cents[(b1 >> 4) as usize])
            vAcc0 = Simd4<f32>.load(rotQ, at: qOff).fma(vC, vAcc0)
            j +%= 2
        }
        var acc: f32 = vAcc0.add(vAcc1).reduceAdd()
        while j < pairs limit 2 {
            let b: u8 = codes[j]
            acc = Math.fma32(rotQ[j *% 2], cents[(b & 0x0F) as usize], acc)
            acc = Math.fma32(rotQ[j *% 2 +% 1], cents[(b >> 4) as usize], acc)
            j +%= 1
        }
        acc * hdr.renormScale
    }
}

test "TurboQuant FWHT orthogonality and Extended RaBitQ 4-bit unbiased inner product accuracy" {
    let dim: usize = 64
    var signs = Span<f32>(stack: 64)
    var cents = Span<f32>(stack: 16)
    expect(TurboQuant.fillRademacherSigns(dim: dim, seed: 0x5455_5242_4F51_5541, &signs))
    expect(TurboQuant.fillCodebook4(dim: dim, &cents))

    var x = Span<f32>(stack: 64)
    var q = Span<f32>(stack: 64)
    for i in 0..dim {
        x[i] = (((i *% 7) % 13) as f32 - 6.0) * 0.25
        q[i] = (((i *% 5 +% 3) % 11) as f32 - 5.0) * 0.2
    }
    let exactDot: f32 = dotF32(q, x, count: dim)

    // 1. Orthonormal FWHT preserves inner product exactly: <H*D*q, H*D*x> == <q, x>
    var rotQ = Span<f32>(stack: 64)
    var rotX = Span<f32>(stack: 64)
    expect(TurboQuant.rotateOrthogonal(q, signs, dim: dim, &rotQ))
    expect(TurboQuant.rotateOrthogonal(x, signs, dim: dim, &rotX))
    expect(FloatMath.abs(dotF32(rotQ, rotX, count: dim) - exactDot) < 0.001)

    // 2. 4-bit Extended RaBitQ quantization (8x compression vs FP32) preserves inner product accurately
    var codes = Span<u8>(stack: 32)
    let hdr: TurboQuantHeader = TurboQuant.quantizeRenorm4(x, signs, cents, dim: dim, &rotX, &codes)
    expect(hdr.dim == dim && hdr.norm > 0.0 && hdr.renormScale > 0.0)
    let approxDot: f32 = TurboQuant.innerProductRenorm4(rotQ, codes, cents, hdr: hdr)
    // Relative inner-product error vs ||q||*||x|| (~38.2) is < 3% at 4 bits/dim (8x compression)
    expect(FloatMath.abs(approxDot - exactDot) < 1.2)
}
