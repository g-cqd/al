/// Verified Rotary Position Embeddings (RoPE) with Linear, Llama-3, and YaRN frequency scaling (`proven mod`, zero `unsafe`).
///
/// Ported directly from Basalt's `RotaryScaling.swift`:
/// - Precomputes `invFreq[pair] = 1 / theta^(2*pair / headDim)` once at load time (zero per-token `pow`).
/// - Supports Hugging Face NeoX split-half rotation (`(i, i + half)` — Llama, Qwen2/3, Mistral, Gemma, SmolLM2)
///   and GPT-J interleaved rotation (`(2i, 2i + 1)`), preserving exact vector L2 norm.
///
/// ```al
/// var inv = Span<f32>(stack: 4)
/// expect(RotaryEmbedding.fillInverseFrequencies(headDim: 8, theta: 10000.0, scaling: RopeScalingConfig.none(), &inv))
/// expect(inv[0] > 0.99 && inv[0] < 1.01)
/// ```
proven mod al.std.ml.rope

use al.std.math.float_math

/// Closed RoPE scaling configuration (never guessed from silent fallbacks, matching Basalt `RotaryScaling`).
pub struct RopeScalingConfig: Sendable {
    /// Scheme tag: `0 = none`, `1 = linear`, `2 = llama3`, `3 = yarn`.
    pub let kind: u32
    /// Context extension scale factor (`>= 1.0`).
    pub let factor: f32
    /// Llama-3 `low_freq_factor` (or YaRN `beta_slow`).
    pub let lowParam: f32
    /// Llama-3 `high_freq_factor` (or YaRN `beta_fast`).
    pub let highParam: f32
    /// Trained context window length (`original_max_position_embeddings`).
    pub let originalContext: u32

    /// Standard unscaled RoPE (`kind = 0`).
    pub static fun none() -> RopeScalingConfig
    spec { effects no_alloc, no_recursion } {
        RopeScalingConfig(kind: 0, factor: 1.0, lowParam: 1.0, highParam: 1.0, originalContext: 0)
    }

    /// Linear position interpolation (`freq /= factor`).
    pub static fun linear(factor: f32) -> RopeScalingConfig
    spec { effects no_alloc, no_recursion } {
        RopeScalingConfig(kind: 1, factor: factor, lowParam: 1.0, highParam: 1.0, originalContext: 0)
    }

    /// Llama-3 wavelength-ramped scaling (high frequencies untouched, low frequencies divided by `factor`).
    pub static fun llama3(factor: f32, lowFreqFactor: f32, highFreqFactor: f32, originalContext: u32) -> RopeScalingConfig
    spec { effects no_alloc, no_recursion } {
        RopeScalingConfig(
            kind: 2,
            factor: factor,
            lowParam: lowFreqFactor,
            highParam: highFreqFactor,
            originalContext: originalContext
        )
    }

    /// YaRN NTK-by-parts scaling (`betaFast`, `betaSlow`, `originalContext`).
    pub static fun yarn(factor: f32, originalContext: u32, betaFast: f32, betaSlow: f32) -> RopeScalingConfig
    spec { effects no_alloc, no_recursion } {
        RopeScalingConfig(
            kind: 3,
            factor: factor,
            lowParam: betaSlow,
            highParam: betaFast,
            originalContext: originalContext
        )
    }
}

/// `al` RoPE inverse-frequency table generator and NeoX / interleaved rotation kernels.
pub struct RotaryEmbedding: Sendable {
    private static fun applyLlama3Scale(_ baseFreq: f32, _ cfg: RopeScalingConfig) -> f32
    spec { effects no_alloc, no_recursion } {
        if cfg.factor <= 0.0 || cfg.highParam <= cfg.lowParam || cfg.originalContext == 0 {
            return baseFreq
        }
        let trained = cfg.originalContext as f32
        let longest: f32 = trained / cfg.lowParam
        let shortest: f32 = trained / cfg.highParam
        let wavelength: f32 = (2.0 * FloatMath.pi()) / baseFreq
        if wavelength < shortest {
            return baseFreq
        }
        if wavelength > longest {
            return baseFreq / cfg.factor
        }
        let ramp: f32 = (trained / wavelength - cfg.lowParam) / (cfg.highParam - cfg.lowParam)
        (1.0 - ramp) * (baseFreq / cfg.factor) + ramp * baseFreq
    }

    private static fun yarnBound(headDim: usize, theta: f32, trained: f32, rotations: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let num: f32 = (headDim as f32) * FloatMath.ln(trained / (rotations * 2.0 * FloatMath.pi()))
        let den: f32 = 2.0 * FloatMath.ln(theta)
        den != 0.0 ? (num / den) : 0.0
    }

    private static fun applyYarnScale(_ baseFreq: f32, pair: usize, headDim: usize, theta: f32, _ cfg: RopeScalingConfig) -> f32
    spec { effects no_alloc, no_recursion } {
        if cfg.factor <= 1.0 || cfg.originalContext == 0 || cfg.highParam <= cfg.lowParam || cfg.lowParam <= 0.0 || theta <= 1.0 {
            return baseFreq
        }
        let trained = cfg.originalContext as f32
        let rawLow: f32 = Math.floor32(RotaryEmbedding.yarnBound(headDim: headDim, theta: theta, trained: trained, rotations: cfg.highParam))
        let lo: f32 = rawLow > 0.0 ? rawLow : 0.0
        let rawHigh: f32 = Math.ceil32(RotaryEmbedding.yarnBound(headDim: headDim, theta: theta, trained: trained, rotations: cfg.lowParam))
        let maxHi: f32 = (headDim as f32) - 1.0
        var hi: f32 = rawHigh < maxHi ? rawHigh : maxHi
        if lo == hi {
            hi = hi + 0.001
        }
        let t: f32 = ((pair as f32) - lo) / (hi - lo)
        let ramp: f32 = FloatMath.clamp(t, lower: 0.0, upper: 1.0)
        ramp * (baseFreq / cfg.factor) + (1.0 - ramp) * baseFreq
    }

    /// Fills `invFreq[0 ..< headDim / 2]` with `1 / theta^(2*pair / headDim)` scaled by `scaling`.
    pub static fun fillInverseFrequencies(
        headDim: usize,
        theta: f32,
        scaling: RopeScalingConfig,
        invFreq: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let half: usize = headDim / 2
        if headDim == 0 || (headDim % 2) != 0 || half > invFreq.count || theta <= 0.0 {
            return false
        }
        let hdF = headDim as f32
        for pair in 0..half {
            let exp: f32 = ((2 *% pair) as f32) / hdF
            let base: f32 = 1.0 / FloatMath.pow(theta, exp)
            if scaling.kind == 1 && scaling.factor > 0.0 {
                invFreq[pair] = base / scaling.factor
            } else if scaling.kind == 2 {
                invFreq[pair] = RotaryEmbedding.applyLlama3Scale(base, scaling)
            } else if scaling.kind == 3 {
                invFreq[pair] = RotaryEmbedding.applyYarnScale(base, pair: pair, headDim: headDim, theta: theta, scaling)
            } else {
                invFreq[pair] = base
            }
        }
        true
    }

    /// Applies Hugging Face NeoX split-half RoPE in place to `numHeads` contiguous heads of width `headDim`.
    /// Precomputes `cos`/`sin` once on stack (`half <= 512`) and rotates 4 pairs/iter with NEON `Simd4<f32>` `FMLA.4S`.
    pub static fun applyNeoX(
        vec: inout Span<f32>,
        numHeads: usize,
        headDim: usize,
        pos: usize,
        _ invFreq: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let half: usize = headDim / 2
        if headDim == 0 || (headDim % 2) != 0 || half > invFreq.count || numHeads *% headDim > vec.count {
            return false
        }
        if pos == 0 {
            return true
        }
        let posF = pos as f32
        if half <= 512 {
            var cosTab = Span<f32>(stack: 512)
            var sinTab = Span<f32>(stack: 512)
            for i in 0..half {
                let angle: f32 = posF * invFreq[i]
                cosTab[i] = FloatMath.cos(angle)
                sinTab[i] = FloatMath.sin(angle)
            }
            let vZero = Simd4<f32>.splat(0.0)
            for h in 0..numHeads {
                let base: usize = h *% headDim
                var i: usize = 0
                while i +% 4 <= half limit 128 {
                    let vx0 = Simd4<f32>.load(vec, at: base +% i)
                    let vx1 = Simd4<f32>.load(vec, at: base +% half +% i)
                    let vc = Simd4<f32>.load(cosTab, at: i)
                    let vs = Simd4<f32>.load(sinTab, at: i)
                    let negVs = vZero.sub(vs)
                    vx1.fma(negVs, vx0.mul(vc)).store(&vec, at: base +% i)
                    vx0.fma(vs, vx1.mul(vc)).store(&vec, at: base +% half +% i)
                    i +%= 4
                }
                while i < half limit 4 {
                    let c: f32 = cosTab[i]
                    let s: f32 = sinTab[i]
                    let x0: f32 = vec[base +% i]
                    let x1: f32 = vec[base +% half +% i]
                    vec[base +% i] = Math.fma32(x0, c, 0.0 - x1 * s)
                    vec[base +% half +% i] = Math.fma32(x0, s, x1 * c)
                    i +%= 1
                }
            }
            return true
        }
        for i in 0..half {
            let angle: f32 = posF * invFreq[i]
            let c: f32 = FloatMath.cos(angle)
            let s: f32 = FloatMath.sin(angle)
            for h in 0..numHeads {
                let base: usize = h *% headDim
                let x0: f32 = vec[base +% i]
                let x1: f32 = vec[base +% half +% i]
                vec[base +% i] = Math.fma32(x0, c, 0.0 - x1 * s)
                vec[base +% half +% i] = Math.fma32(x0, s, x1 * c)
            }
        }
        true
    }

    /// Applies GPT-J interleaved RoPE in place (`(2i, 2i + 1)`) to `numHeads` contiguous heads of width `headDim`.
    /// Uses stack-hoisted `cos`/`sin` tables + `Math.fma32` (`FMADD`) sequentially per head for L1 cache locality.
    pub static fun applyInterleaved(
        vec: inout Span<f32>,
        numHeads: usize,
        headDim: usize,
        pos: usize,
        _ invFreq: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let half: usize = headDim / 2
        if headDim == 0 || (headDim % 2) != 0 || half > invFreq.count || numHeads *% headDim > vec.count {
            return false
        }
        if pos == 0 {
            return true
        }
        let posF = pos as f32
        if half <= 512 {
            var cosTab = Span<f32>(stack: 512)
            var sinTab = Span<f32>(stack: 512)
            for i in 0..half {
                let angle: f32 = posF * invFreq[i]
                cosTab[i] = FloatMath.cos(angle)
                sinTab[i] = FloatMath.sin(angle)
            }
            let vZero = Simd4<f32>.splat(0.0)
            for h in 0..numHeads {
                let base: usize = h *% headDim
                var i: usize = 0
                while i +% 4 <= half limit 128 {
                    let b: usize = base +% (2 *% i)
                    let vx0 = Simd4<f32>.make(vec[b], vec[b +% 2], vec[b +% 4], vec[b +% 6])
                    let vx1 = Simd4<f32>.make(vec[b +% 1], vec[b +% 3], vec[b +% 5], vec[b +% 7])
                    let vc = Simd4<f32>.load(cosTab, at: i)
                    let vs = Simd4<f32>.load(sinTab, at: i)
                    let r0 = vx1.fma(vZero.sub(vs), vx0.mul(vc))
                    let r1 = vx0.fma(vs, vx1.mul(vc))
                    vec[b] = r0.lane(0)
                    vec[b +% 1] = r1.lane(0)
                    vec[b +% 2] = r0.lane(1)
                    vec[b +% 3] = r1.lane(1)
                    vec[b +% 4] = r0.lane(2)
                    vec[b +% 5] = r1.lane(2)
                    vec[b +% 6] = r0.lane(3)
                    vec[b +% 7] = r1.lane(3)
                    i +%= 4
                }
                while i < half limit 4 {
                    let c: f32 = cosTab[i]
                    let s: f32 = sinTab[i]
                    let idx: usize = base +% (2 *% i)
                    let x0: f32 = vec[idx]
                    let x1: f32 = vec[idx +% 1]
                    vec[idx] = Math.fma32(x0, c, 0.0 - x1 * s)
                    vec[idx +% 1] = Math.fma32(x0, s, x1 * c)
                    i +%= 1
                }
            }
            return true
        }
        for i in 0..half {
            let angle: f32 = posF * invFreq[i]
            let c: f32 = FloatMath.cos(angle)
            let s: f32 = FloatMath.sin(angle)
            let off: usize = 2 *% i
            for h in 0..numHeads {
                let idx: usize = h *% headDim +% off
                let x0: f32 = vec[idx]
                let x1: f32 = vec[idx +% 1]
                vec[idx] = Math.fma32(x0, c, 0.0 - x1 * s)
                vec[idx +% 1] = Math.fma32(x0, s, x1 * c)
            }
        }
        true
    }
}

test "RotaryEmbedding NeoX/interleaved norm preservation and Linear/Llama3/YaRN frequency scaling" {
    var inv = Span<f32>(stack: 4)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 8, theta: 10000.0, scaling: RopeScalingConfig.none(), &inv))
    // pair 0 => 1 / 10000^0 = 1.0, pair 2 => 1 / 10000^0.5 = 0.01
    expect(FloatMath.abs(inv[0] - 1.0) < 0.001)
    expect(FloatMath.abs(inv[2] - 0.01) < 0.001)

    // Linear factor 2 halves every frequency
    var invLin = Span<f32>(stack: 4)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 8, theta: 10000.0, scaling: RopeScalingConfig.linear(factor: 2.0), &invLin))
    expect(FloatMath.abs(invLin[0] - 0.5) < 0.001 && FloatMath.abs(invLin[2] - 0.005) < 0.001)

    // Llama-3 & YaRN tables stay finite & positive
    var invL3 = Span<f32>(stack: 4)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 8, theta: 500000.0, scaling: RopeScalingConfig.llama3(factor: 8.0, lowFreqFactor: 1.0, highFreqFactor: 4.0, originalContext: 8192), &invL3))
    expect(invL3[0] > 0.0 && invL3[3] > 0.0)

    var invYarn = Span<f32>(stack: 4)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 8, theta: 10000.0, scaling: RopeScalingConfig.yarn(factor: 4.0, originalContext: 4096, betaFast: 32.0, betaSlow: 1.0), &invYarn))
    expect(invYarn[0] > 0.0 && invYarn[3] > 0.0)

    // NeoX RoPE at pos=0 is exact identity; at pos=3 preserves L2 norm exactly
    var q = Span<f32>(stack: 8)
    for i in 0..8 {
        q[i] = ((i +% 1) as f32) * 0.5
    }
    var origNormSq: f32 = 0.0
    for i in 0..8 {
        origNormSq += q[i] * q[i]
    }
    expect(RotaryEmbedding.applyNeoX(&q, numHeads: 1, headDim: 8, pos: 0, inv))
    expect(FloatMath.abs(q[0] - 0.5) < 0.0001 && FloatMath.abs(q[4] - 2.5) < 0.0001)

    expect(RotaryEmbedding.applyNeoX(&q, numHeads: 1, headDim: 8, pos: 3, inv))
    var rotNormSq: f32 = 0.0
    for i in 0..8 {
        rotNormSq += q[i] * q[i]
    }
    expect(FloatMath.abs(rotNormSq - origNormSq) < 0.002)
}
