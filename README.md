# `al` — 100% Self-Hosted, Formally Verified, SIMD & WebAssembly-Native Systems Language

- **Documentation & Guides:** https://g-cqd.github.io/al/
- **Standard Library API Reference:** https://g-cqd.github.io/al/api/
- **Live Engineering Journal, Roadmap & Cited Research:** https://g-cqd.github.io/al/journal/ ([guidelines](docs/journal/GUIDELINES.md) · [evidence matrix](docs/research/EVIDENCE_MATRIX.md))
- **Threat Model & Soundness Record:** [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md)
- **Project & Agent Rules:** [`AGENTS.md`](AGENTS.md)

## Pure-`al` Self-Hosted Architecture (ZERO Swift, ZERO C Compiler Source!)

| Directory | Role |
| --- | --- |
| `compiler/` | **100% pure-`al` self-hosting compiler** (116 transitive modules, all `<= 500` lines, 0 lint violations): `lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/` (ownership, invariants, protocol axioms, RUP/LRAT spec verifier), `emit/` (zero-text binary LLVM IR, C11, ARM64), `lint/`, `graph/`, `driver/` (direct `LLVMBuild*` C-API, parallel 8-core sharded build, 128-bit content-addressed object cache, in-process LLVM 23 ORC LLJIT) |
| `seed/` | Reproducible zero-Swift bootstrap seed (`seed/al_seed.c.gz` `232 KB` + `seed/al_seed.sha256` + `seed/bootstrap.sh` + `seed/verify_ddc.sh`), verified via **3-Compiler Wheeler Diverse Double-Compiling (DDC)** across Apple Clang 21, Homebrew LLVM Clang 23, GNU GCC 16, and Stage-2 pure-`al` self-host |
| `std/` | First-class pure-`al` standard library (`<= 500` lines/file): `core`, `collections`, `concurrency`, `crypto` (SHA-256, ChaCha20, Poly1305, AES-GCM, X25519, Argon2, ML-KEM), `formal` (CDCL, LRAT, IC3/PDR, TLA+ liveness, GenMC RC11/ARMv8 weak memory, CDCL(T) EUF/LRA/LIA, QF_FP IEEE-754, MLTT proof kernel & tactics), `compiler` (EGraph, Wasm/SIMD128, Metal MSL & GPU race checker, ARM64 TPDE & Seam), `meta` (token-aware hygienic macros & sandbox VM), `diagnostics` (SARIF 2.1.0 & analyzer), `tools` (`audit`, `pkg`, `doc`, `mutate`, `lsp`, `harness`, `bindgen`), `bench`, `http`, `net` (QUIC, TLS 1.3, `io_uring`), `graphics`, `ui` |
| `al_tests/` | Pure-`al` zero-Swift test suites & runner (`al_tests/run_all.sh`) |

## Quick Start (ZERO Swift Required!)

```sh
# 1. Bootstrap native pure-al compiler from reproducible ANSI C11 seed -> build/al
bash seed/bootstrap.sh build/al

# 2. Verify 3-compiler Wheeler Diverse Double-Compiling (Apple Clang == LLVM Clang == GCC == Stage-2)
bash seed/verify_ddc.sh

# 3. Run full pure-al self-host verification (116 modules, RUP proofs, x86_64/wasm32, ORC LLJIT)
bash compiler/selfhost_verify.sh

# 4. Run pure-al regression & stdlib suites
bash al_tests/run_all.sh build/al

# 5. Run full local CI gate
bash scripts/gate.sh
```

## Measured Apple Silicon Throughput (`./Benchmarks/run_benchmarks.sh`, Median of 7)

| Workload | `al` (Direct ARM64+NEON / Self-Hosted) | C (`clang -O3 -mcpu=native`) | Rust (`rustc 1.100 -O3 -C target-cpu=native`) |
| --- | ---: | ---: | ---: |
| `find_byte` (16 MiB × 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB × 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| Self-hosted `al` compiler (116 files, zero-text bin-IR) | **~9.9 ms / pass** | — | — |
