# Open-World Verified ML & Systems Architecture in `al`

> **Design Principle:** Formal verification should **not** force a language to ban `mmap`, low-precision quantization (`f16`/`bf16`/`fp8`), AVX-512/NEON SIMD with foreign code, GPUs, or Python interop. Instead of closed-world exclusions, `al` isolates OS/DMA/FFI boundaries explicitly and proves every pure kernel, format validator, numeric bound, and state-machine invariant modulo those documented boundaries.

This architecture brings battle-tested Apple Silicon ML inference knowledge from **Basalt** (`g-cqd/Basalt` and `basalt-formal-report`) into `al`'s pure-`al` standard library (`std/ml/`, `std/io/mmap.al`) and defines the compiler roadmap for open-world ML workloads.

---

## 1. Open-World vs. Closed-World Verification

Closed-world single-process machine-code verifiers break the moment a GPU writes via DMA, a weight file is `mmap`'d, or a compiled library is loaded into Python (`.so`/`.dylib`). Blocking syscalls (`mmap`, `madvise`, `ioctl`, `mlock`) or forbidding wide SIMD with external linking preserves a closed-world proof at the cost of making the language unusable for ML.

`al` uses a **strict two-tier open-world split** enforced by `compiler/verify/trust_boundary.al`:

| Layer | Module Policy | What Is Verified | Explicit Boundary Assumption |
|---|---|---|---|
| **Pure ML Core** (`std/ml/*`, `std/formal/ieee_fp.al`, `std/compiler/metal_emit.al`) | `proven mod` (`0` `unsafe`) | Bit-exact `f16`/`bf16`/`fp8` codecs, overflow/alignment-checked GGUF & Safetensors validation, byte-offset dequantizers, multi-target SIMD kernels, `FloatFtzSpec` error budgets, fail-closed sampling, speculative-decoding cache arithmetic, GPU race/barrier freedom (`AL-SEC-05`) | Operates only on validated `Span<T>` slices & caller preconditions |
| **OS / DMA / GPU / FFI Shell** (`std/io/mmap.al`, `std/platform/gpu/metal.al`) | `mod` (explicit `unsafe` + `linear` handles) | Linear resource non-leak (`MappedWeightFile.unmap()`), bounds-checked byte reads, no silent COW copies (`PROT_READ \| MAP_SHARED`) | Host OS kernel, filesystem immutability during read-only mapping, GPU/FFI fence discipline |

Every assumption is visible in code (`mod` vs `proven mod`, `unsafe { }`, `native fun`) and auditable via `al audit` / `al sarif` — **zero hidden refusals**.

---

## 2. Shipped Modules (Ported from Basalt + `basalt-formal-report`)

| Module | Policy | Key Capabilities & Proven Guarantees |
|---|---|---|
| `std/ml/quant_types.al` | `proven mod` | `TensorDType` (`f32`/`f16`/`bf16`/`fp8E4M3`/`fp8E5M2`/`i32`/`i8`/`u8`), `QuantSchemeId` (GGML `Q4_0`..`Q6_K`, KIVI-4/2, TurboQuant-4/2, MLX affine), overflow- & block-alignment-checked `checkedTensorBytes` / `checkedMlxAffineBytes`, and `FloatFtzSpec` outward-rounded error budgets for both strict IEEE-754 and `--ftz` flush-to-zero modes. |
| `std/ml/low_prec_fp.al` | `proven mod` | Bit-exact IEEE-754 `f16` (`binary16`), `bf16` (`bfloat16`), OCP `fp8_e4m3` (`E4M3FN`, max `448.0`, no Inf, `0x7F`/`0xFF` NaN), and OCP `fp8_e5m2` conversions to/from `f32` bit patterns and `f32` values (handles normals, subnormals, signed zero, Inf, NaN with RNE rounding). |
| `std/ml/dequant.al` | `proven mod` | Byte-offset GGML/Basalt block dequantizers (`Q4_0`, `Q4_1`, `Q8_0`, `F16`, `BF16`) with zero misaligned struct-cast UB (matching Basalt `BlockDequantiser.swift`), plus multi-target `dotF32` / `dotQ8ZeroF32` / `dotQ4ZeroF32` (`target(scalar\|neon\|avx2\|avx512)`, `Simd4<f32>.fma`, zero foreign-code SIMD ban). |
| `std/ml/gguf_safetensors.al` | `proven mod` | Zero-copy GGUF v2/v3 & Safetensors validators with anti-DoS count ceilings (`tensorCount <= fileBytes / 25`, `metaCount <= fileBytes / 12`, `256 MiB` Safetensors header cap) and **both alignment hardening fixes from `basalt-formal-report`**: GGUF per-tensor `general.alignment` enforcement (§4.4) and Safetensors per-tensor `(dataOffset + start) % dtypeAlign == 0` enforcement (§4.5). |
| `std/ml/sampling_spec.al` | `proven mod` | Fail-closed `VerifiedSampler.argmaxChecked` refusing all-banned (`-inf`) and all-`NaN` logit rows instead of silently emitting token `0` (closes `basalt-formal-report` §3.1), plus `SpeculativeBookkeeping` proving the 8 cache-prefix/budget invariants from `SpeculativeDecoder.lean` and the `HybridSpeculative.tla` checkpoint guard (`saved \|\| !verifySaves`). |
| `std/ml/nn_ops.al` | `proven mod` | Deterministic zero-`libm`-drift Transformer tensor kernels: `rmsNorm` (Llama/Qwen/Mistral + Gemma `unitOffset`), `layerNorm`, fail-closed `softmaxInPlace`, `silu`, `geluTanh`, `swiglu`, `geglu`, SIMD `matVecF32`, quantized `matVecQ8Zero`/`matVecQ4Zero`, residual add, and bounds-checked `embeddingLookupF32`. |
| `std/ml/rope.al` | `proven mod` | Rotary Position Embeddings ported from Basalt `RotaryScaling.swift`: `none`, `linear`, `llama3`, and `yarn` inverse-frequency tables, plus Hugging Face NeoX split-half (`applyNeoX`) and GPT-J interleaved (`applyInterleaved`) rotations. |
| `std/ml/hf_config.al` | `proven mod` | Real Hugging Face `config.json` parser (Llama, Qwen2/3, Mistral, Gemma/2/3, Phi3, GPT-2, multimodal `text_config`, MLX `quantization`, fail-closed GQA divisibility) + Safetensors JSON tensor-entry lookup (`lookupSafetensorsTensor`) enforcing Basalt §4.5 dtype alignment. |
| `std/ml/transformer.al` | `proven mod` | Complete Hugging Face Pre-Norm Transformer decoder (`KvCacheLayout`, `HfScratchLayout`, `HfLayerOffsets`, causal GQA `gqaAttentionStep`, `decoderBlockForward`, and multi-layer autoregressive `forwardToken` with RMSNorm, NeoX RoPE, KV cache, SwiGLU/GeGLU, and tied/untied `lm_head`). |
| `std/ml/hf_tokenizer.al` | `proven mod` | Pure-`al` greedy lowest-rank BPE encoder (`encodeBpe`), UTF-8 token decoder (`decodeTokens`), and Hugging Face chat templates (`ChatML`, `Llama-3`, `Gemma`). |
| `std/io/mmap.al` | `mod` (`linear`) | Basalt's `MappedFile` discipline: **`PROT_READ \| MAP_SHARED`** (never `MAP_PRIVATE`, preventing unified-memory GPU copy-on-write page duplication), `madvise(MADV_WILLNEED / MADV_DONTNEED / MADV_SEQUENTIAL)` for MoE expert streaming, `mlock`/`munlock` resident pinning, and OS-aware direct-I/O flags (`O_DIRECT` / `F_NOCACHE`). |
| `examples/ml_verified_demo.al` | E2E binary | Live end-to-end GGUF + `mmap` + `Q4_0` NEON FMA + `FloatFtzSpec` + fail-closed `argmax` + speculative bookkeeping demo (`12` RUP-certified proofs, `0` errors). |
| `examples/hf_transformer_demo.al` | E2E binary | Live end-to-end Hugging Face Transformer demo: `config.json` + Safetensors (`mmap`) + ChatML + BPE + 2-layer GQA (`4Q/2KV`) + NeoX RoPE + KV cache + SwiGLU + fail-closed `argmax` (`28` RUP-certified proofs, `0` errors). |

---

## 3. Why `PROT_READ | MAP_SHARED` Matters on Unified-Memory Silicon

Basalt measured a critical unified-memory pitfall on Apple M3: mapping weights with `MAP_PRIVATE` (the default of `Foundation.Data(.alwaysMapped)`) and binding them `bytesNoCopy` into a GPU buffer causes the first GPU read to copy every file page into a private, anonymous, modified page (`6.6 GB` of duplicated anonymous RAM on a 9B model while evicting the clean file cache).

`MappedWeightFile.openReadOnlyShared` maps strictly `PROT_READ | MAP_SHARED`:
- The GPU wires the kernel's clean file-backed page-cache pages directly with zero page copies.
- Any accidental write to a weight page faults immediately instead of silently creating a dirty COW copy.
- `prefetch(offset:count:)` (`MADV_WILLNEED`) and `releasePages(offset:count:)` (`MADV_DONTNEED`) give MoE and multi-model schedulers deterministic memory control.

---

## 4. Head-to-Head ML & Transformer Benchmarks (`Benchmarks/ml_transformers/run_ml_bench.py`)

Measured on Apple Silicon ARM64 (`5`-run median, identical deterministic weights/activations, exact numerical parity verified across all 4 implementations — zero `unsafe` and zero `libm` in `al` `proven mod`):

| Workload | `al -O3` (`proven mod`) | `al --shared` (Python `ctypes`) | Bespoke `C` (`clang -O3 -mcpu=native`) | Bespoke `Swift 6.4` (`-O -wmo`, Basalt pendant) | `al` vs C | `al` vs Swift 6.4 | Parity Checksum |
|---|---:|---:|---:|---:|---:|---:|---|
| **`q4_0_dot`** (`2,048` blks = `65,536` weights) | **`13.97 μs`** | **`13.88 μs`** | `26.00 μs` | `29.14 μs` | **`1.86×` faster** | **`2.09×` faster** | `99867` (exact) |
| **`q8_0_matvec`** (`256×1024` = `262,144` weights) | **`56.94 μs`** | — | `137.30 μs` | `120.84 μs` | **`2.41×` faster** | **`2.12×` faster** | `-96250` (exact) |
| **`smollm2_norm_rope_swiglu`** (`h=576, 9H×64, m=1536`) | **`2.76 μs`** | — | `3.54 μs` | `3.46 μs` | **`1.28×` faster** | **`1.25×` faster** | `29174` (exact) |
| **`hf_transformer_decode`** (`2L GQA 4Q/2KV + RoPE + KV + SwiGLU`) | **`18.41 μs/tok`** | **`15.68 μs/tok`** | `31.57 μs/tok` | `48.88 μs/tok` | **`1.71×` faster** | **`2.66×` faster** | `776827` (exact) |

Key optimizations that produced this clean sweep while staying `100% proven mod` (`0` `unsafe`, `0` `libm`):
- **NEON 4-wide `Simd4<f32>.fma` (`FMLA.4S`)** in `dotF32` + zero-copy `x` slicing in `dotQ4ZeroF32` / `dotQ8ZeroF32`.
- **Hoisted `cos`/`sin` outside the head loop** in `RotaryEmbedding.applyNeoX` (`1×` trig per pair instead of `numHeads×`).
- **Branchless `exp(-x) = (P(-x/64))^64`** (degree-5 Horner FMA + 6 squarings, `< 2e-6` error on `[-10.5, 10.5]`, zero branches, zero integer casts) in `NnOps.silu` + 4-wide `Simd4<f32>` `rmsNorm` — cutting `smollm2_norm_rope_swiglu` from `15.58 μs` down to `2.76 μs` (`5.64×` speedup).

---

## 5. Next Compiler Milestones (Open-World ML Toolchain)

Phase 26 (`2eeda2e4`) already shipped **`al build --shared`** (verified live above via Python `ctypes.CDLL`) and hardware **`Math.fma32` / `Math.fma64`**. Remaining milestones in `compiler/`:

1. **`@export("C")` + `--check-ffi-preconditions` + `al bindgen --python`:** Auto-generate C headers & Python `ctypes`/`cffi` wrappers with optional runtime `requires` guards at FFI entry points.
2. **CLI `--fp-mode=ieee|ftz`:** Keep strict IEEE-754 as the default; opt-in `--fp-mode=ftz` sets LLVM `denormal-fp-math=preserve-sign` while automatically switching `compiler/verify/proof_token.al`'s `FloatFtzBound` to the sound FTZ error floor.
3. **Hardware ML SIMD intrinsics:** Vectorized int→float casts + `Simd16<i8>.sdot` (`NEON SDOT` / `AVX-VNNI VPDPBUSD`) and native LLVM `half`/`bfloat` vector lowering.
4. **`al audit --boundaries`:** Emit a machine-readable Trust Boundary Ledger listing the exact ratio of `proven mod` RUP-certified functions vs. explicit `unsafe`/`native fun`/`mmap`/GPU boundary calls.
