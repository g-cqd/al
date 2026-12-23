/// Open-World Verified C-ABI Shared Library Bridge for Python / C / NumPy / PyTorch (`std/ml/c_api.al`).
///
/// Compiled via `al build --shared -O3 --check-ffi-preconditions --fp-mode=ftz --auto std/ml/c_api.al -o libal_ml.dylib`
/// with auto-generated C header (`al bindgen --c-header std/ml/c_api.al -o al_ml.h`) and Python `ctypes` wrapper
/// (`al bindgen --python std/ml/c_api.al -o al_ml.py`).
///
/// Uses `@export("C")` + `spec { requires ... }` so `--check-ffi-preconditions` enforces runtime FFI boundary
/// preconditions automatically before entering `proven mod` `std/ml/*` kernels.
///
/// ```al
/// expect(alMlRmsNormF32(xPtr: 0, wPtr: 0, outPtr: 0, count: 4, eps: 0.00001) == 0)
/// expect(alMlArgmaxCheckedF32(logitsPtr: 0, count: 4) == -1)
/// ```
mod al.std.ml.c_api

use al.std.ml.dequant
use al.std.ml.iquant
use al.std.ml.k_quant
use al.std.ml.moe_router
use al.std.ml.nn_ops
use al.std.ml.sampling_spec
use al.std.ml.sparse24

/// C-ABI `RMSNorm`: normalizes `xPtr[0..count)` with `wPtr[0..count)` into `outPtr[0..count)`.
/// Returns `1` on success, `0` on invalid pointer/count/eps.
@export("C")
pub fun alMlRmsNormF32(xPtr: u64, wPtr: u64, outPtr: u64, count: u64, eps: f32) -> i32
spec { requires count <= 1_048_576 } {
    if xPtr == 0 || wPtr == 0 || outPtr == 0 || count == 0 {
        return 0
    }
    let n = count as usize
    var x = Span<f32>(heap: n)
    var w = Span<f32>(heap: n)
    var out = Span<f32>(heap: n)
    for i in 0..n {
        x[i] = unsafe { UnsafeRawBuffer.load<f32>(xPtr, at: i as u64) }
        w[i] = unsafe { UnsafeRawBuffer.load<f32>(wPtr, at: i as u64) }
    }
    let ok: bool = NnOps.rmsNorm(x, w, count: n, eps: eps, unitOffset: false, &out)
    if !ok {
        return 0
    }
    for i in 0..n {
        unsafe { UnsafeRawBuffer.store<f32>(outPtr, at: i as u64, out[i]) }
    }
    1
}

/// C-ABI `Q4_0` dot product (`blocks` GGML 18-byte blocks against `f32` activations `xPtr`).
@export("C")
pub fun alMlDotQ4ZeroF32(wQ4Ptr: u64, xPtr: u64, blocks: u64) -> f32
spec { requires blocks <= 262_144 } {
    if wQ4Ptr == 0 || xPtr == 0 || blocks == 0 {
        return 0.0
    }
    let b = blocks as usize
    var w = Span<u8>(heap: b *% 18)
    var x = Span<f32>(heap: b *% 32)
    for i in 0..(b *% 18) {
        w[i] = unsafe { UnsafeRawBuffer.load<u8>(wQ4Ptr, at: i as u64) }
    }
    for i in 0..(b *% 32) {
        x[i] = unsafe { UnsafeRawBuffer.load<f32>(xPtr, at: i as u64) }
    }
    BlockDequant.dotQ4ZeroF32(w, x, blocks: b)
}

/// C-ABI `IQ4_XS` dot product (`blocks` GGML 136-byte super-blocks = `256` non-linear weights each).
@export("C")
pub fun alMlDotIq4XsF32(wIq4Ptr: u64, xPtr: u64, blocks: u64) -> f32
spec { requires blocks <= 65_536 } {
    if wIq4Ptr == 0 || xPtr == 0 || blocks == 0 {
        return 0.0
    }
    let b = blocks as usize
    var w = Span<u8>(heap: b *% 136)
    var x = Span<f32>(heap: b *% 256)
    for i in 0..(b *% 136) {
        w[i] = unsafe { UnsafeRawBuffer.load<u8>(wIq4Ptr, at: i as u64) }
    }
    for i in 0..(b *% 256) {
        x[i] = unsafe { UnsafeRawBuffer.load<f32>(xPtr, at: i as u64) }
    }
    IQuant.dotIq4XsF32(w, x, blocks: b)
}

/// C-ABI fail-closed greedy `argmax` (`-1` if every logit is `-inf` or `NaN` — never silently emits `0`).
@export("C")
pub fun alMlArgmaxCheckedF32(logitsPtr: u64, count: u64) -> i64
spec { requires count <= 1_048_576 } {
    if logitsPtr == 0 || count == 0 {
        return -1
    }
    let n = count as usize
    var logits = Span<f32>(heap: n)
    for i in 0..n {
        logits[i] = unsafe { UnsafeRawBuffer.load<f32>(logitsPtr, at: i as u64) }
    }
    let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: n)
    pick.hasToken ? (pick.tokenId as i64) : -1
}

/// C-ABI Qwen3.5/Mixtral MoE Top-K router: writes winning expert IDs to `outExpertsPtr` & normalized weights to `outWeightsPtr`.
/// Returns `1` on success, `0` on `NaN`/`+inf`/all-`-inf`/invalid shape refusal.
@export("C")
pub fun alMlMoeRouteTopK(
    logitsPtr: u64,
    expertCount: u64,
    topK: u64,
    outExpertsPtr: u64,
    outWeightsPtr: u64
) -> i32
spec { requires expertCount <= 4096 && topK <= 64 } {
    if logitsPtr == 0 || outExpertsPtr == 0 || outWeightsPtr == 0 || expertCount == 0 || topK == 0 {
        return 0
    }
    let eCnt = expertCount as usize
    let k = topK as usize
    var logits = Span<f32>(heap: eCnt)
    var expBuf = Span<f32>(heap: eCnt)
    var outE = Span<u32>(stack: 64)
    var outW = Span<f32>(stack: 64)
    for i in 0..eCnt {
        logits[i] = unsafe { UnsafeRawBuffer.load<f32>(logitsPtr, at: i as u64) }
    }
    if !MoeRouter.routeTopK(logits, expertCount: eCnt, topK: k, normalizeTopK: true, &expBuf, &outE, &outW) {
        return 0
    }
    for i in 0..k {
        unsafe { UnsafeRawBuffer.store<u32>(outExpertsPtr, at: i as u64, outE[i]) }
        unsafe { UnsafeRawBuffer.store<f32>(outWeightsPtr, at: i as u64, outW[i]) }
    }
    1
}

test "C-ABI @export(\"C\") ML shared library exports compile cleanly and guard null/degenerate inputs" {
    expect(alMlRmsNormF32(xPtr: 0, wPtr: 0, outPtr: 0, count: 4, eps: 0.00001) == 0)
    expect(alMlArgmaxCheckedF32(logitsPtr: 0, count: 4) == -1)
    expect(alMlMoeRouteTopK(logitsPtr: 0, expertCount: 8, topK: 2, outExpertsPtr: 0, outWeightsPtr: 0) == 0)
    expect(alMlDotQ4ZeroF32(wQ4Ptr: 0, xPtr: 0, blocks: 1) == 0.0)
    expect(alMlDotIq4XsF32(wIq4Ptr: 0, xPtr: 0, blocks: 1) == 0.0)
}
