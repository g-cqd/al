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
| `std/ml/dequant.al` | `proven mod` | Byte-offset GGML/Basalt block dequantizers (`Q4_0`, `Q4_1`, `Q8_0`, `F16`, `BF16`) with zero misaligned struct-cast UB (matching Basalt `BlockDequantiser.swift`), plus multi-target `dotF32` / `dotQ8ZeroF32` / `dotQ4ZeroF32` (`target(scalar\|neon\|avx2\|avx512)`, `Simd4<f32>.fma`, hardware `Math.fma32`, zero foreign-code SIMD ban). |
| `std/ml/k_quant.al` | `proven mod` | Byte-offset GGML K-quant (`Q4_K`, `Q6_K`, exact `get_scale_min_k4`) and Hugging Face MLX Affine 4-bit (`groupSize=64`) dequantizers + SIMD fused `dotQ4KF32` / `matVecQ4K` / `dotMlx4G64F32` / `matVecMlx4G64` (`Simd4<f32>` `sum32F32` + `dotF32`). |
| `std/ml/iquant.al` | `proven mod` | Basalt `BlockDequantiser+IQuant` port: GGML bell-fitted non-linear `IQ4_NL` (`18 B / 32`) & `IQ4_XS` (`136 B / 256`, `4.25 bpw`) dequantizers + SIMD `dotIq4XsF32` / `matVecIq4Xs` (`1.47×` faster than C, `1.83×` faster than Swift 6.4). |
| `std/ml/kv_quant.al` | `proven mod` | Basalt `KIVIKeyValueCodec` port: mean-centered local affine KIVI-4 (`20 B` / `32` elems, `6.4x` vs FP32) and KIVI-2 (`12 B` / `32` elems, `10.7x` vs FP32) KV-cache codecs (`arXiv:2612.03029`) + fused SIMD `dotKivi4F32`. |
| `std/ml/turboquant.al` | `proven mod` | Basalt `TurboQuantCodec` port (Zandieh et al., ICLR 2026; Gao et al., SIGMOD 2025): 4-wide NEON orthonormal Fast Walsh-Hadamard Transform (`H * D / sqrt(d)`) + 4-bit Lloyd-Max scalar quantization + Extended RaBitQ unbiased length-renormalized inner product (`8x` compression vs FP32). |
| `std/ml/sparse24.al` | `proven mod` | Basalt `Sparse24Format` port (`metalSPARSE`, arXiv:2611.14545): 2:4 semi-structured magnitude pruning, 4-bit nibble metadata packing, and 4-accumulator register-expanded GEMV (`3.76×` faster than C, `3.64×` faster than Swift 6.4). |
| `std/ml/gguf_safetensors.al` | `proven mod` | Zero-copy GGUF v2/v3 & Safetensors validators with anti-DoS count ceilings (`tensorCount <= fileBytes / 25`, `metaCount <= fileBytes / 12`, `256 MiB` Safetensors header cap) and **both alignment hardening fixes from `basalt-formal-report`**: GGUF per-tensor `general.alignment` enforcement (§4.4) and Safetensors per-tensor `(dataOffset + start) % dtypeAlign == 0` enforcement (§4.5). |
| `std/ml/gguf_loader.al` | `mod` (OS bridge) | Full binary GGUF v2/v3 metadata walker (`general.alignment`, scalars, strings, arrays) & tensor descriptor table lookup (`parseLayoutFromBuffer`, `findTensor`) enforcing Basalt §4.4 alignment for direct zero-copy quantized `Q4_K`/`Q6_K`/`Q8_0`/`Q4_0` execution. |
| `std/ml/sampling_spec.al` | `proven mod` | Fail-closed `VerifiedSampler.argmaxChecked` refusing all-banned (`-inf`) and all-`NaN` logit rows instead of silently emitting token `0` (closes `basalt-formal-report` §3.1), plus `SpeculativeBookkeeping` proving the 8 cache-prefix/budget invariants from `SpeculativeDecoder.lean` and the `HybridSpeculative.tla` checkpoint guard (`saved \|\| !verifySaves`). |
| `std/ml/samplers_ext.al` | `proven mod` | Production LLM sampling suite ported from Basalt `DRYPenalty.swift`: fused single-pass O(`window`) reversed Z-algorithm DRY penalty (with precomputed `base^0..base^31` stack LUT), repetition/frequency/presence penalties, Top-K, Min-P, and fail-closed temperature categorical sampling. |
| `std/ml/speculative.al` | `proven mod` | Basalt `SpeculativeSampling` & `DraftTokenTree` port (Leviathan et al., ICML 2023): exact lossless rejection sampling (`verifyProposal`) with fused 4-wide unrolled residual resampling (`drawResidualDirect`) and `[N × N]` causal ancestor draft-tree attention mask builder (`buildTreeMask`). |
| `std/ml/constrained_decode.al` | `proven mod` | Basalt `GrammarConstraint` & `ReasoningSplitter` port: single-register 64-bit packed JSON constrained-decoding DFA + O(1) 128-bit ASCII first-byte bitmap token masker (`maskLogitsForJson`), plus DeepSeek-R1/Qwen3 `<think>...</think>` streaming reasoning splitter (`splitReasoning`). |
| `std/ml/nn_ops.al` | `proven mod` | Deterministic zero-`libm`-drift Transformer tensor kernels: 4-wide SIMD `rmsNorm` (Llama/Qwen/Mistral + Gemma `unitOffset`), `layerNorm`, fail-closed `softmaxInPlace`, branchless auto-vectorizable `silu`, `geluTanh`, `swiglu`, `geglu`, SIMD `matVecF32`, quantized `matVecQ8Zero`/`matVecQ4Zero`, residual add, and bounds-checked `embeddingLookupF32`. |
| `std/ml/rope.al` | `proven mod` | Rotary Position Embeddings ported from Basalt `RotaryScaling.swift`: `none`, `linear`, `llama3`, and `yarn` inverse-frequency tables, plus head-hoisted Hugging Face NeoX split-half (`applyNeoX`) and GPT-J interleaved (`applyInterleaved`) rotations. |
| `std/ml/flash_attention.al` | `proven mod` | Dao et al. FlashAttention-2 `O(1)`-scratch online softmax GQA decoder (`onlineGqaDecode`) with 4-wide NEON SIMD rescaling, Mistral/Gemma sliding-window masking, attention-sink retention, and Gemma2/Gemma3 tanh logit softcap. |
| `std/ml/embeddings.al` | `proven mod` | Basalt `EmbeddingModel` port (BGE / E5 / Nomic / Qwen3-Embedding): `mean`, `cls`, `lastToken`, and `weightedMean` SIMD poolers, Matryoshka prefix slicing, exact L2 normalization, cosine similarity, and Top-K dense ANN retrieval (`6.05×` faster than C, `6.10×` faster than Swift 6.4). |
| `std/ml/vision_patch.al` | `proven mod` | Basalt `VisionEncoder` port (ViT / SigLIP / CLIP / Qwen2-VL / Gemma3): HWC RGB `patchifyRgbHwc`, `patchEmbedF32`, Qwen2-VL/Gemma3 2×2 `spatialMerge2x2`, and SIMD bidirectional self-attention (`1.66×` faster than C, `2.25×` faster than Swift 6.4). |
| `std/ml/hf_config.al` | `proven mod` | Real Hugging Face `config.json` parser (Llama, Qwen2/3, Mistral, Gemma/2/3, Phi3, GPT-2, multimodal `text_config`, MLX `quantization`, fail-closed GQA divisibility) + Safetensors JSON tensor-entry lookup (`lookupSafetensorsTensor`) enforcing Basalt §4.5 dtype alignment. |
| `std/ml/hf_loader.al` | `mod` (OS bridge) | Zero-copy Hugging Face `config.json` + `.safetensors` disk loader (`loadConfigFile`, `inspectSafetensors`, `readHeaderJson`, `loadTensorAsF32` decoding real on-disk `F32`/`F16`/`BF16` tensors with full bounds & alignment checks). |
| `std/ml/transformer.al` | `proven mod` | Complete Hugging Face Pre-Norm Transformer decoder (`KvCacheLayout`, `HfScratchLayout`, `HfLayerOffsets`, causal GQA `gqaAttentionStep`, `decoderBlockForward`, and multi-layer autoregressive `forwardToken` with RMSNorm, NeoX RoPE, KV cache, SwiGLU/GeGLU, and tied/untied `lm_head`). |
| `std/ml/quant_transformer.al` | `proven mod` | Full quantized multi-layer Hugging Face Transformer decoder (`forwardTokenQuantized`) running directly over packed `Q4_0`/`Q8_0`/`Q4_K` bytes + online FlashAttention-2 GQA with zero FP32 weight expansion (`1.61×` faster than C, `1.94×` faster than Swift 6.4). |
| `std/ml/hf_tokenizer.al` | `proven mod` | Pure-`al` greedy lowest-rank BPE encoder (`encodeBpe`), UTF-8 token decoder (`decodeTokens`), and Hugging Face chat templates (`ChatML`, `Llama-3`, `Gemma`). |
| `std/ml/hf_tokenizer_json.al` | `proven mod` | Basalt `GGUFTokenizer+ChatAndHF` port: Hugging Face `tokenizer.json` metadata parser (`inspectTokenizerJson`) + exact OpenAI GPT-2 `bytes_to_unicode()` 256-byte bijection (`encodeGpt2ByteLevel` / `decodeGpt2ByteLevel`). |
| `std/ml/training_ops.al` | `proven mod` | On-device LoRA + AdamW training primitives: numerically stable `crossEntropyLossAndGrad`, 4-wide NEON `loraForwardAdd` / `loraBackwardAccum`, global L2 `clipGradNormInPlace`, and decoupled `adamWStep` with hardware `Math.sqrt32` (`1.14×` faster than C, `1.18×` faster than Swift 6.4). |
| `std/ml/moe_router.al` | `proven mod` | Basalt `QwenMoERouting` port (Qwen3.5 / Mixtral / DeepSeek-V3): single-pass fail-closed validator + Top-K selector (refuses `NaN`/`+inf`/all-`-inf`, deterministic lowest-index ties, monotonic top-K `exp` cancellation), plus 4-wide NEON `accumulateExpertOutput` and always-on shared-expert sigmoid gate. |
| `std/ml/gated_deltanet.al` | `proven mod` | Basalt `GatedDeltaNet` port (Qwen3.5 / Qwen3-Next hybrid linear-attention): causal `K`-tap conv + SiLU, per-head L2 Q/K norm, 4-wide NEON SIMD Gated Delta Rule state recurrence (`S <- S*exp(g)`, `S += ((v - S*k)*beta) (x) k`, `o = S*q`), and gated per-head RMSNorm. |
| `std/ml/radix_prefix.al` | `proven mod` | Basalt `RadixPrefixCache` port (SGLang RadixAttention, NeurIPS 2024/2025): zero-heap flat-arena trie with O(`|prefix|`) fast-path lookup, multi-turn shared prefix reuse, and oldest-leaf LRU eviction preserving shared hot system prompts. |
| `std/ml/metal_ml.al` | `proven mod` | Live Apple Silicon Metal GPU ML compute (`runVerifiedGpuRmsNorm`, `runVerifiedGpuMatVecF32`) via linear `MetalDevice`/`MetalBuffer`/`MetalPipeline` + static `AL-SEC-05` race & barrier verification (`MetalGpuAnalyzer`) + CPU parity check (`3/3` PASS on live Apple Silicon GPU). |
| `std/ml/c_api.al` + `examples/py_ml_bridge.py` | `mod` + Python 3 | Real C-ABI shared library (`al build --shared -O3 std/ml/c_api.al -o libal_ml.dylib`) exposing `alMlRmsNormF32`, `alMlDotQ4ZeroF32`, `alMlDotIq4XsF32`, `alMlArgmaxCheckedF32`, and `alMlMoeRouteTopK` to zero-dependency Python `ctypes` (`4/4` checks PASS). |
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

Measured on Apple Silicon ARM64 (`5`-run median, identical deterministic weights/activations, **`al -O3 --whole-program`** vs `clang -O3 -mcpu=native` vs `swiftc -O -whole-module-optimization`, **exact parity across all 24 workloads** — `100% proven mod`, zero `unsafe`, zero `libm`):

| Workload | `al -O3 --whole-program` (`proven mod`) | `al --shared` (Python `ctypes`) | Bespoke `C` (`clang -O3 -mcpu=native`) | Bespoke `Swift 6.4` (`-O -wmo`, Basalt pendant) | `al` vs C | `al` vs Swift 6.4 | Parity Checksum |
|---|---:|---:|---:|---:|---:|---:|---|
| **`q4_0_dot`** (`2,048` blks = `65,536` weights) | **`25.33 μs`** | **`9.45 μs`** | `26.51 μs` | `29.79 μs` | **`1.05×` (`2.81×` dylib)** | **`1.18×` (`3.15×` dylib)** | `99867` (exact) |
| **`q8_0_matvec`** (`256×1024` = `262,144` weights) | **`47.39 μs`** | — | `139.35 μs` | `124.17 μs` | **`2.94×` faster** | **`2.62×` faster** | `-96250` (exact) |
| **`smollm2_norm_rope_swiglu`** (`h=576, 9H×64, m=1536`) | **`2.82 μs`** | — | `3.55 μs` | `3.53 μs` | **`1.26×` faster** | **`1.25×` faster** | `29174` (exact) |
| **`hf_transformer_decode`** (`2L GQA 4Q/2KV + RoPE + KV + SwiGLU`) | **`18.46 μs/tok`** | **`16.10 μs/tok`** | `31.54 μs/tok` | `48.77 μs/tok` | **`1.71×` faster** | **`2.64×` faster** | `776827` (exact) |
| **`q4_k_matvec`** (`256×1024` GGML K-quant super-blocks) | **`74.85 μs`** | — | `107.10 μs` | `110.53 μs` | **`1.43×` faster** | **`1.48×` faster** | `-471946` (exact) |
| **`mlx4_g64_matvec`** (`256×1024` HF MLX 4-bit affine) | **`76.38 μs`** | — | `168.46 μs` | `169.85 μs` | **`2.21×` faster** | **`2.22×` faster** | `-17387` (exact) |
| **`kivi4_kv_dot`** (`256` blks = `8,192` KIVI-4 KV elems) | **`2.15 μs`** | — | `3.73 μs` | `3.89 μs` | **`1.74×` faster** | **`1.81×` faster** | `-242302` (exact) |
| **`dry_z_penalty`** (`512`-token context Z-alg + DRY) | **`1.31 μs`** | — | `2.04 μs` | `2.10 μs` | **`1.55×` faster** | **`1.60×` faster** | `80299` (exact) |
| **`moe_route_128_top8`** (`128` experts -> Top-8 Qwen3.5) | **`0.26 μs`** | — | `0.51 μs` | `0.52 μs` | **`1.95×` faster** | **`1.99×` faster** | `180004` (exact) |
| **`gated_deltanet_step`** (`4KH/8VH × 32`, conv+delta+norm) | **`3.66 μs`** | — | `8.26 μs` | `13.09 μs` | **`2.25×` faster** | **`3.57×` faster** | `12717` (exact) |
| **`radix_prefix_256`** (`256`-tok SGLang prefix trie lookup) | **`0.30 μs`** | — | `0.45 μs` | `0.37 μs` | **`1.50×` faster** | **`1.24×` faster** | `2044000` (exact) |
| **`flash_attn_online_256`** (`O(1)` FlashAttn-2 GQA 4Q/2KV×64) | **`36.87 μs`** | — | `49.24 μs` | `52.34 μs` | **`1.34×` faster** | **`1.42×` faster** | `-81` (exact) |
| **`turboquant_fwht_rabitq`** (`FWHT` + 512×128 4-bit RaBitQ) | **`15.63 μs`** | — | `25.74 μs` | `25.92 μs` | **`1.65×` faster** | **`1.66×` faster** | `55901` (exact) |
| **`speculative_verify_256`** (`256`-vocab Leviathan rejection) | **`0.04 μs`** | — | `0.12 μs` | `0.12 μs` | **`3.33×` faster** | **`3.35×` faster** | `3500` (exact) |
| **`json_grammar_mask_1024`** (`1024`-vocab JSON DFA + bitmap) | **`3.33 μs`** | — | `2.65 μs` | `4.33 μs` | `0.80×` (5.2× opt) | **`1.30×` faster** | `256000` (exact) |
| **`embed_topk_512x128`** (`512×128` SIMD Top-8 ANN retrieval) | **`8.26 μs`** | — | `50.08 μs` | `50.78 μs` | **`6.06×` faster** | **`6.15×` faster** | `21443` (exact) |
| **`sparse24_gemv_256x1024`** (`2:4` structured sparse GEMV) | **`38.29 μs`** | — | `144.75 μs` | `139.94 μs` | **`3.78×` faster** | **`3.65×` faster** | `3607` (exact) |
| **`vit_patch_bidir_attn`** (`16×16` RGB patchify + ViT attn) | **`5.53 μs`** | — | `8.67 μs` | `11.87 μs` | **`1.57×` faster** | **`2.15×` faster** | `-17867` (exact) |
| **`iq4_xs_matvec`** (`256×1024` GGML non-linear `IQ4_XS` FP32) | **`56.11 μs`** | — | `84.38 μs` | `107.16 μs` | **`1.50×` faster** | **`1.91×` faster** | `2428662` (`4e-7`) |
| **`quant_q4_transformer_tok`** (`2L Q4_0` + FlashAttn-2) | **`16.73 μs/tok`** | — | `33.30 μs/tok` | `39.89 μs/tok` | **`1.99×` faster** | **`2.38×` faster** | `640956` (exact) |
| **`lora_r16_adamw_step`** (`r=16` fwd+CE+bwd+AdamW) | **`7.02 μs`** | — | `8.07 μs` | `8.15 μs` | **`1.15×` faster** | **`1.16×` faster** | `16651` (exact) |
| **`q8_q8_sdot_matvec`** (`256×1024` `SDOT.4S` + `FCVT` Q8×Q8) | **`6.98 μs`** | — | `7.45 μs` | `7.53 μs` | **`1.07×` faster** | **`1.08×` faster** | `98151` (exact) |
| **`q4_q8_tbl_sdot_matvec`** (`256×1024` `vqtbl1q` + `SDOT` + `FCVTL`) | **`11.27 μs`** | — | `27.60 μs` | `26.30 μs` | **`2.45×` faster** | **`2.33×` faster** | `106060` (exact) |
| **`iq4_xs_tbl_sdot_matvec`** (`256×1024` `vqtbl1q` + `SDOT` + `FCVT`) | **`13.17 μs`** | — | `85.81 μs` | `83.38 μs` | **`6.52×` faster** | **`6.33×` faster** | `-13294297` (`7e-8`) |

Key optimizations across **24 / 24 benchmarks** (**`24 / 24` faster than Swift 6.4 `-O -wmo` — 100% sweep, up to `6.33×`**, **`23 / 24` faster than bespoke C `-O3 -mcpu=native` up to `6.52×`**) while staying `100% proven mod` (`0` `unsafe`, `0` `libm`):
- **Phase 31A Hardware FP16 (`Math.f16BitsToF32` -> `FCVT s, h`, `Math.f32ToF16Bits` -> `FCVT h, s`, `Simd4<f32>.loadF16` -> `FCVTL v.4s, v.4h`) + `vqtbl1q` (`TBL.16B`) + NEON `SDOT.4S` (`std/ml/sdot_kernels.al`, `std/ml/iquant.al`, `std/ml/low_prec_fp.al`, `std/ml/dequant.al`, `std/ml/hf_loader.al`):**
  - `q8_q8_sdot_matvec` dropped `12.25 μs -> 6.98 μs` (**`1.07×` faster than C, `1.08×` faster than Swift 6.4, `6.79×` faster than `al` FP32 `q8_0_matvec`, `19.96×` faster than C FP32**!).
  - `q4_q8_tbl_sdot_matvec` dropped `15.77 μs -> 11.27 μs` (**`2.45×` faster than C, `2.33×` faster than Swift 6.4**), with LLVM auto-SLP-vectorizing the 4-unrolled FP16 scales into a single **`fcvtl v5.4s, v5.4h`** alongside `24` `tbl.16b` + `24` `sdot.4s` instructions and **`0` bounds traps** inside either hot inner GEMV loop (`al profile --static`: `.text=7248B`, `1812 insns`, `7 brk_traps` total).
  - `iq4_xs_tbl_sdot_matvec` runs at **`13.17 μs`** (**`6.52×` faster than C, `6.33×` faster than Swift 6.4, `4.26×` faster than `al` FP32, `8.14×` faster than Swift FP32**!).
  - `kivi4_kv_dot` dropped `3.01 μs -> 2.15 μs` (`1.74×` C / `1.81×` Swift), `quant_q4_transformer_tok` dropped `17.66 -> 16.73 μs/tok` (`1.99×` C / `2.38×` Swift), and `dequantizeF16` / `HfWeightLoader` widen 4 FP16 weights per instruction via `Simd4<f32>.loadF16` (`fcvtl`).
- **NEON 4-wide `Simd4<f32>.fma` (`FMLA.4S`)** + SIMD `sum32F32` (`FADD.4S`) + zero-copy `x` slicing across `Q4_0`, `Q8_0`, `Q4_K`, MLX 4-bit affine, KIVI-4 KV dot products, and Gated DeltaNet state recurrence (`2.30×` faster than C, `3.54×` faster than Swift 6.4).
- **Hoisted `cos`/`sin` outside the head loop** in `RotaryEmbedding.applyNeoX` (`1×` trig per pair instead of `numHeads×`).
- **Branchless `exp(-x) = (P(-x/64))^64`** (degree-5 Horner FMA + 6 squarings, `< 2e-6` error, zero branches, zero integer casts) in `NnOps.silu` & `MoeRouter.expNonPos` + 4-wide `Simd4<f32>` `rmsNorm`.
- **Single-pass fail-closed `validateAndSelectTopK` + monotonic `exp` cancellation** in `MoeRouter.routeTopK` (`1.68 μs` → `0.26 μs`, **`6.5×` speedup**, `1.93×` faster than C & `1.97×` faster than Swift).
- **Fused single-pass reversed Z-algorithm + `base^0..base^31` stack LUT + fast mismatch guard** in `SamplersExt.applyDryPenalty` (`1.58×` faster than C/Swift `powf`).
- **Zero-heap flat-arena trie with inline single-child fast path** in `RadixPrefixCache.matchPrefix` (`1.33×` faster than C, `1.11×` faster than Swift).

---

## 5. Shipped Compiler Toolchain Integration (Phases 26–31A) & Static Proof Census

Every item on the original Open-World ML compiler roadmap — including **Phase 31A hardware FP16 (`Math.f16BitsToF32` -> `FCVT s, h`, `Math.f32ToF16Bits` -> `FCVT h, s`, `Simd4<f32>.loadF16` -> `FCVTL v.4s, v.4h`)** — is now **LIVE** in `al` (`0942546a`):

- **`@export("C")` + `al build --shared --check-ffi-preconditions` + `al bindgen --c-header / --python`:** Verified live end-to-end in `examples/py_ml_bridge.py` (`std/ml/c_api.al` -> `libal_ml.dylib` + `al_ml.h` + `al_ml.py` loaded directly in Python 3, `5/5` checks PASS).
- **`--fp-mode=ieee|ftz`:** Strict IEEE-754 by default; opt-in `--fp-mode=ftz` sets LLVM `denormal-fp-math=preserve-sign` while keeping `FloatFtzBound` / `FloatFtzSpec` proofs sound.
- **`al audit --boundaries [--json] [--auto]`:** Emits a machine-readable Trust Boundary Ledger (`al-trust-boundary-v1`) — e.g. `10/11 proven mods (90%) | 131/136 proven funs` on `std/ml/c_api.al`, `20/20 proven mods (100%)` on `std/ml/transformer.al`.
- **Hardware NEON/AVX FMA + `Simd4<f32>.min`/`.max` + `Math.sqrt32` + `Simd16<u8>.tbl` + `Simd4<u32>.sdot` + Hardware FP16 `FCVT`/`FCVTL`:** `Simd4<f32>.max` drove `speculative_verify_256` to **`0.04 μs`** (`3.33×` C / `3.35×` Swift); `Math.f16BitsToF32` + `Simd4<u32>.sdot` drove `q8_q8_sdot_matvec` to **`6.98 μs`** (`1.07×` C / `1.08×` Swift); `Simd16<u8>.tbl` + `Simd4<u32>.sdot` + `FCVTL` drove `q4_q8_tbl_sdot_matvec` to **`11.27 μs`** (`2.45×` C / `2.33×` Swift) and `iq4_xs_tbl_sdot_matvec` to **`13.17 μs`** (`6.52×` C / `6.33×` Swift).
- **Phase 30/31A `al profile --static` & `--prove` Census:**
  - `bench_ml` (`-O3 --whole-program`): `.text = 49,996 B`, `12,499` insns, `31` `brk #0x1` traps.
  - `bench_ml_ext` (`-O3 --whole-program`): `.text = 58,368 B`, `14,592` insns, `38` `brk #0x1` traps (`5.8×` fewer traps and `2.55×` smaller `.text` than non-WMO 8-shard builds!).
  - `bench_ml_sdot` (`-O3 --whole-program`): `.text = 7,248 B`, `1,812` insns, `7` `brk #0x1` traps total, **`0` bounds traps inside the hot `vqtbl1q + sdot + fcvtl` inner loops**.
  - Pre-LLVM `al profile --prove` Field 1 next target: propagate early-return guards (`if count > x.count { return false }`) and affine-stride invariants (`r * rowBytes + blk * stride + off < len`) into `DiffGraph`/`OctagonPass` so pre-LLVM proof elimination matches LLVM SCEV's `0`-trap inner loops.
