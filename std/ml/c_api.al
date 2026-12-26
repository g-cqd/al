/// Zero-Copy Verified C-ABI Shared Library Bridge for Python / C / Swift / NumPy (`std/ml/c_api.al`, `t637`).
///
/// Compiled via `al build --shared --emit-header=al_ml.h -O3 --auto std/ml/c_api.al -o libal_ml.dylib`.
/// Uses Wave 17 zero-copy `@export("...")` `Span<T>` / `inout Span<T>` trampolines (automatic NULL, alignment,
/// overflow/wraparound, and wraparound-proof pairwise subtraction disjointness guards + portable `AL_COUNTED_BY(n)`
/// headers) so every exported ML kernel runs with **0 heap allocations, 0 copies, and 0 `unsafe` in its body**.
///
/// ```al
/// var x = Span<f32>(stack: 4)
/// var w = Span<f32>(stack: 4)
/// var out = Span<f32>(stack: 4)
/// x[0] = 3.0
/// x[1] = 4.0
/// w[0] = 1.0
/// w[1] = 1.0
/// expect(mlRmsNormF32(x, w, &out, eps: 0.00001) == 1)
/// expect(mlArgmaxCheckedF32(x) == 1)
/// ```
proven mod al.std.ml.c_api

use al.std.ml.dequant
use al.std.ml.iquant
use al.std.ml.k_quant
use al.std.ml.moe_router
use al.std.ml.nn_ops
use al.std.ml.sampling_spec
use al.std.ml.sparse24

/// Zero-copy C-ABI `RMSNorm`: normalizes `x[0..n)` with weights `w[0..n)` directly into `out[0..n)`.
/// Returns `1` on success, `0` on invalid shapes or non-finite inputs (`0` heap allocs, `0` copies, `0` `unsafe`).
@export("al_ml_rms_norm_f32")
pub fun mlRmsNormF32(_ x: Span<f32>, _ w: Span<f32>, _ out: inout Span<f32>, eps: f32) -> i32
spec { effects no_alloc, no_recursion } {
    let n: usize = x.count
    if n == 0 || n > 1_048_576 || w.count < n || out.count < n {
        return 0
    }
    NnOps.rmsNorm(x, w, count: n, eps: eps, unitOffset: false, &out) ? 1 : 0
}

/// Zero-copy C-ABI `Q4_0` dot product (`blocks` GGML 18-byte blocks against `f32` activations `x`).
@export("al_ml_dot_q4_0_f32")
pub fun mlDotQ4ZeroF32(_ w: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
spec { effects no_alloc, no_recursion } {
    if blocks == 0 || blocks > 262_144 || w.count < blocks *% 18 || x.count < blocks *% 32 {
        return 0.0
    }
    BlockDequant.dotQ4ZeroF32(w, x, blocks: blocks)
}

/// Zero-copy C-ABI `IQ4_XS` dot product (`blocks` GGML 136-byte super-blocks = `256` weights each).
@export("al_ml_dot_iq4_xs_f32")
pub fun mlDotIq4XsF32(_ w: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
spec { effects no_alloc, no_recursion } {
    if blocks == 0 || blocks > 65_536 || w.count < blocks *% 136 || x.count < blocks *% 256 {
        return 0.0
    }
    IQuant.dotIq4XsF32(w, x, blocks: blocks)
}

/// Zero-copy C-ABI fail-closed greedy `argmax` (`-1` on empty input or all-`-inf`/`NaN` logits).
@export("al_ml_argmax_checked_f32")
pub fun mlArgmaxCheckedF32(_ logits: Span<f32>) -> i64
spec { effects no_alloc, no_recursion } {
    if logits.count == 0 || logits.count > 1_048_576 {
        return -1
    }
    let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: logits.count)
    pick.hasToken ? (pick.tokenId as i64) : -1
}

/// Zero-copy C-ABI Qwen3.5/Mixtral MoE Top-K router: writes winning expert IDs into `outExperts`
/// and normalized weights into `outWeights` (`0` heap allocs for `<= 1024` experts, `0` copies, `0` `unsafe`).
/// Returns `1` on success, `0` on `NaN`/`+inf`/all-`-inf`/invalid shape refusal.
@export("al_ml_moe_route_topk")
pub fun mlMoeRouteTopK(
    _ logits: Span<f32>,
    topK: usize,
    _ outExperts: inout Span<u32>,
    _ outWeights: inout Span<f32>
) -> i32
spec { effects no_alloc, no_recursion } {
    let eCnt: usize = logits.count
    if eCnt == 0 || eCnt > 1024 || topK == 0 || topK > 64 || topK > eCnt
        || outExperts.count < topK || outWeights.count < topK {
        return 0
    }
    var expBuf = Span<f32>(stack: 1024)
    MoeRouter.routeTopK(
        logits, expertCount: eCnt, topK: topK, normalizeTopK: true, &expBuf, &outExperts, &outWeights
    ) ? 1 : 0
}

suite "Zero-Copy @export(\"C\") ML Shared Library Bridge" {
    test "mlRmsNormF32, mlArgmaxCheckedF32, mlMoeRouteTopK & quantized dot products run 0-alloc zero-copy" {
        var x = Span<f32>(stack: 4)
        var w = Span<f32>(stack: 4)
        var out = Span<f32>(stack: 4)
        x[0] = 1.0
        x[1] = 2.0
        x[2] = 5.0
        x[3] = 3.0
        w[0] = 1.0
        w[1] = 1.0
        w[2] = 1.0
        w[3] = 1.0
        expect(mlRmsNormF32(x, w, &out, eps: 0.00001) == 1 && out[2] > out[3] && out[3] > out[1])
        expect(mlArgmaxCheckedF32(x) == 2)

        // MoE Top-2 router: experts 2 (5.0) and 3 (3.0) win with normalized weights summing to ~1.0
        var outE = Span<u32>(stack: 2)
        var outW = Span<f32>(stack: 2)
        expect(mlMoeRouteTopK(x, topK: 2, &outE, &outW) == 1)
        expect(outE[0] == 2 && outE[1] == 3 && outW[0] > outW[1] && outW[0] + outW[1] > 0.99)

        // Empty / mismatched shapes cleanly fail closed
        var emptyF = Span<f32>(stack: 1)
        var emptyU = Span<u8>(stack: 1)
        expect(mlRmsNormF32(emptyF[0..0], w, &out, eps: 0.00001) == 0)
        expect(mlArgmaxCheckedF32(emptyF[0..0]) == -1)
        expect(mlDotQ4ZeroF32(emptyU, emptyF, blocks: 1) == 0.0)
        expect(mlDotIq4XsF32(emptyU, emptyF, blocks: 1) == 0.0)
        expect(mlMoeRouteTopK(x, topK: 0, &outE, &outW) == 0)
    }
}
