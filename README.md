# `al`

[![CI](https://github.com/g-cqd/al/actions/workflows/ci.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/ci.yml)
[![Benchmarks](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml)
[![Docs](https://github.com/g-cqd/al/actions/workflows/docs.yml/badge.svg)](https://g-cqd.github.io/al/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**A compiled, 100% self-hosted systems programming language** targeting ARM64, x86-64, and WebAssembly via LLVM 23 — combining deterministic value ownership, linear types, built-in SAT/RUP formal verification, post-RA constant-time binary certification, explicit hardware SIMD, and an integrated standard library.

<!-- al:snippet docs/snippets/hero_score.al#clamp_score -->
```al
proven mod app.score

/// Keeps `value` within `0...max`, checked against its `spec` contract at compile time.
pub fun clampScore(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}

test "clampScore enforces bounds" {
    expect(clampScore(-5, max: 100) == 0)
    expect(clampScore(42, max: 100) == 42)
    expect(clampScore(150, max: 100) == 100)
}
```

```sh
./build/al verify --certify-rup score.al   # RUP-certified compile-time proof
./build/al test score.al                   # In-process LLVM 23 ORC LLJIT test run
./build/al build -O3 score.al -o score     # Zero-text LLVMBuild* + ld_prime native binary
```

---

## Start Building *With* `al`

### Prerequisites & Bootstrap (macOS ARM64 & Linux x86-64)

Requires a POSIX C11 compiler (`cc`/`clang`), `gzip`, and LLVM (`llvm@23` on macOS via Homebrew; `llvm-18` on Ubuntu 24.04). **Zero Swift or external build plugins required.**

```sh
git clone https://github.com/g-cqd/al.git
cd al
bash seed/bootstrap.sh build/al            # Reproducible Stage-1 == Stage-2 bootstrap from seed/al_seed.c.gz
```

### Everyday Commands

```sh
# Evaluate expressions or start an interactive ORC LLJIT REPL (~25 ms cold)
./build/al -e 'Console.println("6 * 7 = \(6 * 7)")'
./build/al repl

# Type-check, formally verify, test, format, and lint with automatic import resolution
./build/al check --auto app.al
./build/al verify --auto --certify-rup app.al
./build/al test --auto app.al
./build/al format -i app.al
./build/al lint app.al

# Compile native binaries, cross-target objects, LLVM IR, or ANSI C11
./build/al build -O3 --auto app.al -o app
./build/al build-obj -O3 --target x86_64 --auto app.al -o app.x64.o
./build/al build-obj -O3 --target wasm32 --auto app.al -o app.wasm.o
./build/al build-obj -O3 --cert-ct --split-secrets-dmp --auto std/crypto/sha256.al -o sha256.o
./build/al emit-llvm --auto app.al -o app.ll
./build/al emit-c --auto app.al -o app.c

# Scientific benchmarking via built-in al-bench (std/bench/cli.al)
./build/al bench-suite self --rounds 11 --min-ms 20 --md
```

### Standard Library Highlights (`std/` — 463 modules, 100% `proven mod`)

| Domain | Modules & Highlights |
| --- | --- |
| **Core & Collections** | `Span<T>`, `Array<T>`, `Deque<T>`, SwissTable `Dictionary<K, V>` & `Set<T>`, `OrderedSet`/`OrderedDictionary`, `BitSet256`, 4-ary `MinHeap`/`MinMaxHeap`, 128 B `BTreeMap`/`BTreeSet`, zero-copy `VerifiedView`, `Mmap` |
| **Cryptography (`effects constant_time`)** | `SHA-256` (ARMv8 SHA2), `BLAKE2b`, `ChaCha20-Poly1305`, `AES-GCM`, `X25519`, `Argon2`, `ML-KEM-768`, `ConstantTime` wipe/select/barrier |
| **Networking & HTTP** | POSIX sockets, `kqueue`/`io_uring`, HTTP/1.1, HTTP/2 + HPACK, HTTP/3 + QPACK, QUIC v1, TLS 1.3, WebSocket, SSE |
| **Encodings & Text** | Strict RFC 8259 JSON (+ Pointer/Patch/Path/Schema/SIMD), Protobuf (+ ProtoJSON & schema), TOML, YAML, KDL, CSV, Base64, UTF-8, `String`/`StringBuilder` |
| **Concurrency, OS & Tooling** | `actor`, `async`/`await`, `async let`, `TaskGroup`, `for await`, `Atomic<T>`, `Mutex`/`Semaphore`, `Process`/`ProcessPipeline`, `al-bench` (`std/bench/`), formal proof kernels (`std/formal/`) |
| **Verified ML & Quantization (`std/ml/`)** | Transformer & Hugging Face config/tokenizer/loader, Safetensors & GGUF, GGML `Q4_K`/`Q6_K`, MLX 4-bit affine, KIVI-4/2 KV cache, RoPE, FP16/BF16, and verified DRY/top-p/top-k samplers |
| **Graphics & UI** | `ColorRGB`/`OKLCH`, vector/font rasterizer, SDF, Metal/Window bridges, reactive `ObservationRegistrar` (`@derive(Observable)`) |

Browse the full [Language Book](https://g-cqd.github.io/al/book/01-get-started/), [Standard Library API](https://g-cqd.github.io/al/api/), and [CLI & Language Reference](https://g-cqd.github.io/al/reference/01-cli-reference/).

---

## Start Working *On* `al`

### Architecture at a Glance

| Directory | Role |
| --- | --- |
| `compiler/` | 100% pure-`al` self-hosting compiler (`261` files across `lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/`, `emit/`, `lint/`, `driver/`). Every file is `<= 500` lines with `0` lint violations. |
| `seed/` | Reproducible timestamp-free ANSI C11 seed (`al_seed.c.gz`, `439 KiB`, pinned in `al_seed.sha256`), `bootstrap.sh`, and 3-compiler Wheeler DDC (`verify_ddc.sh`). |
| `std/` | Pure-`al` standard library (`463` files, all `<= 500` lines), including `std/bench/` (`al-bench`), `std/ml/` (verified Transformer & quantization), and `std/formal/` (CDCL, 10 GiB streaming LRAT+RAT, RUP, MLTT kernel, `QF_ABV` SMT, `DiffGraph`, `Octagon`, TLA+ liveness, RC11 weak memory). |
| `al_tests/` & `conformance/` | Regression & stdlib test suite (`al_tests/run_all.sh`) and 100% pure-`al` RFC/wire conformance gate (`conformance/run-all.sh`, 21/21). |
| `Benchmarks/` | Cross-language real-world suite (`Benchmarks/cross_lang/`), NEON/crypto kernels (`Benchmarks/kernels.al`), and IDA* Taquin benchmarks. |
| `editors/` | VS Code (`editors/vscode-al/`) and Zed (`editors/zed-al/`) language extensions backed by `al lsp`. |
| `docs/` & `docs-site/` | Engineering journal, roadmap, research registry, threat model, soundness record, implementation gaps, and Esperluette documentation site. |

### Verification & Contributor Workflow

```sh
# 1. Verify 3-compiler Wheeler Diverse Double-Compiling (Apple Clang == LLVM Clang == GCC == Stage-2)
bash seed/verify_ddc.sh

# 2. Run full self-host verification (RUP proofs, x86_64/wasm32 cross-targets, ORC LLJIT)
bash compiler/selfhost_verify.sh

# 3. Run all regression & stdlib suites + 21/21 RFC conformance
bash al_tests/run_all.sh build/al
bash conformance/run-all.sh

# 4. Run the complete 14-step local CI mirror
bash scripts/gate.sh
```

Read [`CONTRIBUTING.md`](CONTRIBUTING.md), [`AGENTS.md`](AGENTS.md), [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md), and [`docs/IMPLEMENTATION_GAPS.md`](docs/IMPLEMENTATION_GAPS.md) before opening a PR.

---

## Benchmarks Excerpt (`al` vs C, C++, Rust, Go, Zig, Swift, Blood & Rattle)

Bundled in CI ([`.github/workflows/benchmarks.yml`](.github/workflows/benchmarks.yml) & [`.github/workflows/ci.yml`](.github/workflows/ci.yml)) and driven by **`al-bench`** (`std/bench/cli.al`). Every language runs identical algorithms on identical SplitMix64-seeded datasets with **100% bit-exact 64-bit checksum parity enforced**.

### Real-World Systems Workloads — Apple M2 Pro (macOS 27.2, `arm64`, 8 languages bit-exact parity)

| Real-World Workload | `al` (`proven mod`, Phase 31) | C (`clang -O3`) | C++ (`clang++ -O3`) | Rust (`rustc -O3`) | Go (`1.27.3`) | Zig (`0.17.1`) | Swift (`6.4 -O -wmo`) | Blood (`v0.0.19 --opt 3`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB, 524k lines + 5xx) | **20.02 ms** (1.68 GB/s) | 22.27 ms | 19.45 ms | 19.32 ms | 23.70 ms | 22.41 ms | 19.79 ms | 21.91 ms |
| **JSON Structural Scan** (16 MiB stateful) | **16.75 ms** *(SIMD `tbl+PMULL`: **4.28 ms**)* | 17.13 ms | 16.88 ms | 16.22 ms | 27.27 ms | 16.87 ms | 14.50 ms | 15.89 ms |
| **Streaming FNV-1a Digest** (32 MiB) | **38.84 ms** (0.86 GB/s) | 38.62 ms | 39.26 ms | 39.04 ms | 40.46 ms | 39.10 ms | 38.80 ms | 40.42 ms |
| **Time-Series Binary Search** (2M queries) | **96.58 ms** (**20.7 Mq/s, #1 of 8**) | 99.42 ms | 99.27 ms | 104.74 ms | 233.64 ms | 102.22 ms | 99.49 ms | 102.91 ms |
| **End-to-End Suite (`al-bench cmd`, 95% CI)** | **1,426.2 ms** (**67.0 MiB** RSS, **1.00×**) | 1,456.6 ms (`1.03×`) | 1,390.5 ms (`1.01×`) | 1,503.6 ms (`1.05×`) | 2,692.3 ms (`1.83×`) | 1,418.4 ms (`1.02×`) | 1,454.5 ms (`1.05×`) | 1,517.2 ms (67.2 MiB, `1.06×`) |

### Verified Systems Languages (`al` vs. Blood `v0.0.19` vs. Rattle)

Source: [`Benchmarks/verified_langs/`](Benchmarks/verified_langs/) (`6/6` bit-exact parity) · [Study 35 (`al` vs. Blood)](docs/research/35-al-vs-blood-benchmark-and-architecture.md) · [Study 36 (7-Field Beyond-bSOTA)](docs/research/36-beyond-bsota-7-fields.md) · [Study 02 (`anthropics/rattle` 3-Pass Audit)](docs/research/02-rattle-3-pass-audit.md).

| Verified-Systems Benchmark / Dev-Loop Metric | `al` (`build/al`, `1.5 MiB`) | Blood (`v0.0.19`, `212 MiB`) | C (`clang -O3`) / Notes |
| --- | ---: | ---: | --- |
| **`BSEARCH_CLAMP`** (0-trap DiffGraph/Octagon) | **112.40 ms** | 120.82 ms | C: 114.53 ms (`al` beats both C & Blood) |
| **`BARRETT_DIV9`** (proven `[0, 80]/9`, `0 udiv`) | **24.54 ms** | 26.97 ms | C: 26.07 ms (`al` beats both C & Blood) |
| **`DIFF_REPLAY`** (100k Farkas proof checks) | **0.09 ms** (`0.9 ns/proof`) | 0.35 ms | **`al` `3.89×` faster** (zero-alloc `DiffGraph`) |
| **`LINCAP`** (10M linear handle steps) | **9.91 ms** | 9.88 ms | C: 9.85 ms (zero abstraction overhead) |
| **Standalone Release Binary / Python `.dylib`** | **33.6 KiB** / **16.4 KiB** (`58.4 ms`) | 181.4 KiB / 99.2 KiB (`717.3 ms`) | **`al` `5.4×` smaller** binary, **`12.3×` faster** dylib build |
| **Developer-Loop & 101-File Sweep (`9 / 9` wins)** | Verify **4.6 ms** · Dev **51.0 ms** · Warm seal **2.8 ms** · 101-file 1-edit **52.8 ms** | Verify 159.4 ms · Dev 232.4 ms · Warm seal 5.4 ms · 101-file 1-edit 152.9 ms | **`34.7×` verify**, **`4.56×` dev**, **`1.93×` seal**, **`2.90×` 101-file** |
| **Rattle (`anthropics/rattle`)** | Native ARM64 + x86-64 + WASM32 + Metal AIR; `439 KiB` seed; safe dev mode; `mmap`/FFI | macOS ARM64 + Linux | `.rt` ports live in [`bench.rt`](Benchmarks/cross_lang/bench.rt) & [`verified_langs/rattle/`](Benchmarks/verified_langs/rattle/) — skipped on macOS ARM64 (**x86-64 Linux AVX2 only**, 0 prebuilt releases, 4–6 h Bazel+AnTT build, `--unproved` drops memory safety; AnTT offers the deepest functional proof ceiling) |

### Explicit Hardware SIMD & Constant-Time Crypto Highlights (Apple Silicon, `-O3`)

| Kernel | `al` | C (`clang -O3 -mcpu=native`) | Rust (`rustc -O3 native`) |
| --- | ---: | ---: | ---: |
| `find_byte` NEON scan (16 MiB x 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB x 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| `SHA256.hashSimd` / `ChaCha20.xorStreamSimd` | **1.97 GB/s** / **1.88 GB/s** | — | — |
| `JsonBitmaskScanner` (16 MiB escaped JSON, NEON `tbl`+`PMULL`) | **4.28 ms / 3.9 GB/s** (`4.56×` scalar) | 17.50 ms (`4.09×` faster) | Blood `v0.0.19`: 15.65 ms (`3.66×` faster) |
| `iq4_xs_tbl_sdot_matvec` / `q4_q8` / `q8_q8` (`24/24` vs Swift ML) | **13.17 μs** / **11.27 μs** / **6.98 μs** (`proven mod`) | `6.52×` / `2.45×` / `1.07×` faster | Swift 6.4: `6.33×` / `2.33×` / `1.08×` faster |
| `Deque<u64>` / `VerifiedView` / `SwissTable` | **1,889M** / **603M** / **165.8M** ops/s | — | — |
| 10 GiB Streaming LRAT+RAT Verifier (`php_9_8` / `101.7 MB`) | **174.0 MB/s** (`4.23x` C) / **318.6 MB/s** (`37.3x` C) | `lrat-check`: 130.0 ms / 11.92 s | — |

Full tables, parity hashes, compiler versions, and reproduction steps: [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) · [`Benchmarks/cross_lang/`](Benchmarks/cross_lang/) · [`std/bench/README.md`](std/bench/README.md).

---

## Scope, Stated Plainly

- **Platform support:** First-class CI on **macOS ARM64** (LLVM 23, full self-host + Wheeler DDC + 600+ test suites) and **Linux x86-64** (LLVM 18, 3-stage bit-identical bootstrap + lint + 21/21 conformance + soundness suite). Cross-target emission supports `arm64`, `x86_64`, `wasm32`, and `metal-air` (`air64`).
- **Verification honesty:** Explicit `requires`/`ensures` proofs with concrete counterexample witnesses (`verify-witness`), implicit `div/0`/narrow & wide wraparound/call-site `requires`/loop `invariant` checks (`spec_safety.al`), `UnsafeEffectAudit`, cross-module `proven mod` trust boundaries (`TrustBoundary`), `local struct` & linear `defer`/`throw` safety, protocol axioms, RUP/10 GiB streaming LRAT+RAT/MLTT/TLA+ checkers cross-verified against **5 external official oracles** (`Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, `TLA+ TLC 2.19` — **`25/25` PASS**, `126+` checks, `0` soundness bugs), Beat-CompCert translation validation CLI (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde` — **`4/4` `--strict`**), and post-RA constant-time certification (`al cert-ct`) are active today — **all `57/57` Wave-1 & Wave-2 tracked adversarial soundness gaps are CLOSED (`170/170` PASS, `0` XFAILs)**, **all `18/18` SOTA/PCO & Theory waves (`W1–W18 --strict`) are locked GREEN**, and **all `15/15` P0/P1/P2 language & CLI backlog items are CLOSED** (see [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md), [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md), and [`docs/IMPLEMENTATION_GAPS.md`](docs/IMPLEMENTATION_GAPS.md) for exact scope boundaries).

---

## Documentation, Security & Privacy

- **Docs Site:** https://g-cqd.github.io/al/ ([Book](https://g-cqd.github.io/al/book/01-get-started/) · [API](https://g-cqd.github.io/al/api/) · [Journal & Research](https://g-cqd.github.io/al/journal/))
- **Engineering References:** [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) · [`docs/LLVM_IR_EMISSION.md`](docs/LLVM_IR_EMISSION.md) · [`docs/conformance.md`](docs/conformance.md) · [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md)
- **Trust & Assurance:** [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) · [`docs/IMPLEMENTATION_GAPS.md`](docs/IMPLEMENTATION_GAPS.md)
- **Community & Governance:** [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`SECURITY.md`](SECURITY.md) · [`PRIVACY.md`](PRIVACY.md) · [`AGENTS.md`](AGENTS.md)
- **Privacy:** `al` runs 100% offline with zero network calls, zero telemetry, and zero personal data collection.
- **License:** [MIT](LICENSE)
