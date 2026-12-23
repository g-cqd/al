/// Open-world formally verified ML & Hugging Face Transformer standard library (`std/ml`).
///
/// Re-exports verified low-precision floating-point codecs (`f16`, `bf16`, OCP `fp8`), GGML/KIVI/TurboQuant
/// block geometry & `FloatFtzSpec`, byte-offset dequantizers & multi-target SIMD dot products, zero-copy
/// GGUF/Safetensors validators, fail-closed sampling & speculative-decoding proofs, deterministic NN ops
/// (RMSNorm/LayerNorm/Softmax/SwiGLU/GeGLU/MatVec), RoPE (Linear/Llama-3/YaRN), Hugging Face `config.json`
/// & Safetensors metadata parser, full GQA Transformer decoder with KV cache, and BPE tokenizer + chat templates.
proven mod al.std.ml

pub use al.std.ml.quant_types
pub use al.std.ml.low_prec_fp
pub use al.std.ml.dequant
pub use al.std.ml.gguf_safetensors
pub use al.std.ml.sampling_spec
pub use al.std.ml.nn_ops
pub use al.std.ml.rope
pub use al.std.ml.hf_config
pub use al.std.ml.transformer
pub use al.std.ml.hf_tokenizer
