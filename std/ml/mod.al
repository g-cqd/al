/// Open-world formally verified ML & Hugging Face Transformer standard library (`std/ml`).
///
/// Re-exports verified low-precision floating-point codecs (`f16`, `bf16`, OCP `fp8`), GGML/KIVI/TurboQuant
/// block geometry & `FloatFtzSpec`, byte-offset dequantizers (`Q4_0`/`Q4_1`/`Q8_0`/`Q4_K`/`Q6_K`/MLX-4/`IQ4_NL`/`IQ4_XS`)
/// & multi-target SIMD dot products, KIVI-4/KIVI-2 mean-centered KV-cache codecs, TurboQuant + Extended RaBitQ
/// orthogonal FWHT 4-bit codec, 2:4 structured sparsity (`Sparse24`), zero-copy GGUF/Safetensors validators,
/// fail-closed sampling (`argmax`, Top-K, Min-P, DRY Z-algorithm, temperature), lossless speculative sampling
/// & draft-tree masks, JSON grammar constrained decoding & `<think>` reasoning splitter, deterministic NN ops,
/// RoPE (Linear/Llama-3/YaRN), FlashAttention-2 online GQA (sliding window + sinks + Gemma softcap), dense
/// text/multimodal embeddings & Top-K ANN retrieval, ViT/SigLIP/Qwen2-VL vision patch & 2x2 merge primitives,
/// Hugging Face `config.json`, `tokenizer.json` + GPT-2 byte-level bijection & Safetensors metadata parser,
/// full dense & quantized (`Q4_0`/`Q8_0`/`Q4_K` + FlashAttention-2) GQA Transformer decoders, BPE tokenizer +
/// chat templates, Qwen3.5/Mixtral MoE Top-K router, Gated DeltaNet linear-attention recurrence, SGLang
/// Radix-Tree KV prefix cache, on-device LoRA + AdamW + Cross-Entropy training ops, and live Apple Silicon
/// Metal GPU ML kernels (`AL-SEC-05`).
proven mod al.std.ml

pub use al.std.ml.quant_types
pub use al.std.ml.low_prec_fp
pub use al.std.ml.dequant
pub use al.std.ml.sdot_kernels
pub use al.std.ml.k_quant
pub use al.std.ml.iquant
pub use al.std.ml.kv_quant
pub use al.std.ml.turboquant
pub use al.std.ml.sparse24
pub use al.std.ml.gguf_safetensors
pub use al.std.ml.sampling_spec
pub use al.std.ml.samplers_ext
pub use al.std.ml.speculative
pub use al.std.ml.constrained_decode
pub use al.std.ml.nn_ops
pub use al.std.ml.rope
pub use al.std.ml.flash_attention
pub use al.std.ml.embeddings
pub use al.std.ml.vision_patch
pub use al.std.ml.hf_config
pub use al.std.ml.transformer
pub use al.std.ml.quant_transformer
pub use al.std.ml.hf_tokenizer
pub use al.std.ml.hf_tokenizer_json
pub use al.std.ml.moe_router
pub use al.std.ml.gated_deltanet
pub use al.std.ml.radix_prefix
pub use al.std.ml.training_ops
pub use al.std.ml.metal_ml
