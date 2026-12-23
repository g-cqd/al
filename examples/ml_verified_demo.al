/// End-to-End Open-World Verified ML Inference Demo (`examples/ml_verified_demo.al`).
///
/// Demonstrates all four pillars directly answering closed-world verification limits:
/// 1. Zero-copy `PROT_READ | MAP_SHARED` `mmap` + `madvise(MADV_WILLNEED)` weight loading (`std/io/mmap.al`).
/// 2. `proven mod` GGUF v3 header + `general.alignment` tensor-span validation (`std/ml/gguf_safetensors.al`).
/// 3. `f16`/`bf16`/`fp8` + `Q4_0` dequantization & multi-target SIMD `dotQ4ZeroF32` (`std/ml/dequant.al`)
///    paired with sound IEEE-754 vs `--ftz` `FloatFtzSpec` error tracking (`std/ml/quant_types.al`).
/// 4. Fail-closed `VerifiedSampler.argmaxChecked` (never emits banned token `0`) + Lean-derived
///    `SpeculativeBookkeeping` invariants (`std/ml/sampling_spec.al`).
mod examples.ml_verified_demo

use al.std.io.mmap
use al.std.ml.dequant
use al.std.ml.gguf_safetensors
use al.std.ml.low_prec_fp
use al.std.ml.quant_types
use al.std.ml.sampling_spec

native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64

fun printLine(_ s: Str, len: usize) {
    let _w: i64 = write(1, s, len)
}

fun buildSyntheticGgufFile(_ path: Str) -> bool {
    var img = Span<u8>(stack: 128)
    // GGUF v3 magic "GGUF", version=3, tensorCount=1, metadataCount=1
    img[0] = 0x47
    img[1] = 0x47
    img[2] = 0x55
    img[3] = 0x46
    img[4] = 3
    img[8] = 1
    img[16] = 1
    // Data section starts at 32-byte aligned offset 64: one Q4_0 block (18 bytes)
    // f16 scale = 0.5 (0x3800), nibble byte 0xA9 => lo=+1 (+0.5), hi=+2 (+1.0)
    img[64] = 0x00
    img[65] = 0x38
    for j in 0..16 {
        img[66 +% j] = 0xA9
    }
    MappedWeightFile.writeRawFile(path, img)
}

pub fun main() -> i32 {
    let path: Str = "/tmp/al_ml_verified_demo.gguf"
    if !buildSyntheticGgufFile(path) {
        return 1
    }

    // 1. Explicit OS/DMA boundary: zero-copy PROT_READ | MAP_SHARED mmap + madvise prefetch
    let mapped: MappedWeightFile = MappedWeightFile.openReadOnlyShared(path)
    if !mapped.isMapped() {
        let _u: bool = mapped.unmap()
        return 2
    }
    let _pf: bool = mapped.prefetch(offset: 0, count: 128)

    // 2. Pure proven-mod validation of header, block geometry & 32-byte alignment
    var hdr = Span<u8>(stack: 24)
    let _rh: bool = mapped.readInto(offset: 0, &hdr, count: 24)
    let gh: GgufHeaderCheck = WeightFormatValidator.validateGgufHeader(hdr, fileBytes: mapped.byteCount() as u64)
    let q4Size: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: 10, elements: 32)
    let tSpan: VerifiedTensorSpan = WeightFormatValidator.validateGgufTensorSpan(
        dataOffset: 64, tensorOffset: 0, byteCount: q4Size.bytes, alignment: 32, fileBytes: mapped.byteCount() as u64
    )
    if !gh.ok || !q4Size.ok || !tSpan.ok {
        let _u: bool = mapped.unmap()
        return 3
    }

    // 3. Verified Q4_0 SIMD dot product + IEEE-754 vs --ftz error budget
    var q4Blk = Span<u8>(stack: 18)
    let _rb: bool = mapped.readInto(offset: tSpan.fileOffset as usize, &q4Blk, count: 18)
    var x = Span<f32>(stack: 32)
    for j in 0..32 {
        x[j] = 2.0
    }
    let dot: f32 = BlockDequant.dotQ4ZeroF32(q4Blk, x, blocks: 1)
    let ftzBudget: FloatFtzSpec = FloatFtzSpec.advance(FloatFtzSpec.initial(dtypeTag: 0, ftzEnabled: true), steps: 32)

    // 4. Fail-closed sampling & speculative bookkeeping check
    var logits = Span<f32>(stack: 4)
    logits[0] = -1.0 / 0.0
    logits[1] = LowPrecFp.fp8E4M3ToF32(0x38)
    logits[2] = dot
    logits[3] = LowPrecFp.bf16ToF32(0x4060)
    let sampled: SampledToken = VerifiedSampler.argmaxChecked(logits, count: 4)
    let tgtCov: u64 = SpeculativeBookkeeping.targetCoveredAfter(n: 8, draftLen: 4, accepted: 2, emittedInRound: 3)
    let drfCov: u64 = SpeculativeBookkeeping.draftCoveredAfter(n: 8, draftLen: 4, accepted: 2, emittedInRound: 3)

    let _unm: bool = mapped.unmap()
    let _rm: bool = MappedWeightFile.removeFile(path)

    if !sampled.hasToken || sampled.tokenId != 2 || dot != 48.0 || ftzBudget.errorUnits != 96 || drfCov > tgtCov {
        return 4
    }
    printLine("al open-world verified ML demo: GGUF+mmap+Q4_0(NEON)+FTZ+argmax+speculative OK\n", len: 79)
    0
}
