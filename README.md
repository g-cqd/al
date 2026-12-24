# `al`

[![CI](https://github.com/g-cqd/al/actions/workflows/ci.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/ci.yml)
[![Benchmarks](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml)
[![Docs](https://github.com/g-cqd/al/actions/workflows/docs.yml/badge.svg)](https://g-cqd.github.io/al/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**A compiled, 100% self-hosted systems language** for ARM64, x86-64, WebAssembly, and Metal AIR — pairing deterministic value ownership and linear types with built-in SAT/RUP formal verification, constant-time binary certification, explicit hardware SIMD, and a batteries-included standard library.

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
./build/al test score.al                   # In-process LLVM ORC LLJIT test run
./build/al build -O3 score.al -o score     # Native binary (direct LLVMBuild* + ld_prime)
```

---

## Quick Start

Requires a C11 compiler (`cc`/`clang`), `gzip`, and LLVM (`llvm@23` on macOS; `llvm-18` on Ubuntu 24.04). **Zero external runtimes or build plugins.**

```sh
git clone https://github.com/g-cqd/al.git && cd al
bash seed/bootstrap.sh build/al            # Reproducible Stage-1 == Stage-2 bootstrap (439 KiB C11 seed)

./build/al -e 'IO.println("6 * 7 = \(6 * 7)")'
./build/al verify --auto app.al            # Type-check + SMT/RUP proof check
./build/al test --auto app.al              # Run inline tests via ORC LLJIT
./build/al build -O3 --auto app.al -o app  # Native binary (--fast TPDE, --shared, --target x86_64|wasm32|metal-air)
./build/al profile --prove --auto app.al   # Bounds-check elimination & static ARM64 trap census
./build/al format -i app.al && ./build/al lint app.al
```

---

## Standard Library (`std/` — 472 modules, `99.1%` `proven mod`, `442/442` verified doctests)

| Domain | Highlights |
| --- | --- |
| **Core & Collections** | `Span<T>` (`u8`/`u16` subscripts, `SpanOps` + inline closures), `OutputRawSpan`/`OutputSpan<T>` (0 upfront `_bzero`, `wipeAndReset()`), `Range`/`ClosedRange`, `BidirectionalCollection`, `SetAlgebra`/`OptionSet` (28 hardware/CT-6 members), `BitSet256`, `Box<T>`, generational `ObjectPool<T>`/`ObjectHandle`, cycle-free `Shared<T>`, `Array<T>`, `Deque<T>`, SwissTable `Dictionary`/`Set` (`O(min(|A|,|B|))` set algebra), `BTreeMap`, `MinMaxHeap`, `VerifiedView`, `Mmap` |
| **Crypto (`constant_time`)** | `SHA-256` (ARMv8 SHA2), `BLAKE2b`, 4-way NEON `ChaCha20-Poly1305` (**1,608 ns / 759 MiB/s** at 1280 B MTU, `+19%` vs C11 / `+76%` vs CryptoKit), `AES-GCM`, `X25519` (**24.8 µs**, `+18%` vs C11), `Argon2`, `ML-KEM-768`, `ConstantTime` |
| **Network & Encodings** | Sockets, `kqueue`/`io_uring`, HTTP/1.1–3, QUIC v1, TLS 1.3, WebSocket, RFC 8259 JSON (+ NEON/PMULL SIMD), Protobuf, TOML, YAML |
| **Concurrency & Formal** | `actor`, `async`/`await`, `TaskGroup`, `Atomic<T>`, `al-bench`, CDCL, 10 GiB streaming LRAT+RAT, `DiffGraph`, `Octagon`, MLTT, TLA+ |
| **Verified ML (`std/ml/`)** | Transformer decoder, Safetensors & GGUF loaders, `Q4_0`/`Q4_K`/`IQ4_XS`/`MLX4` NEON `SDOT`+FP16, KIVI KV-cache, FlashAttention-2, Metal GPU |
| **Graphics & UI** | `ColorRGB`/`OKLCH`, SDF, vector/font rasterizer, Metal/Window bridges, reactive `@derive(Observable)` |

---

## Benchmarks (Apple M2 Pro, macOS ARM64, Bit-Exact Checksum Parity)

### 1. Real-World Systems Suite (`Benchmarks/cross_lang/` via `al-bench`)

| Workload | `al` | C | C++ | Rust | Go | Zig | Swift 6.4 | Blood `0.0.19` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB) | **20.02 ms** | 22.27 | 19.45 | 19.32 | 23.70 | 22.41 | 19.79 | 21.91 ms |
| **JSON Scan** (16 MiB) | **16.75 ms** *(SIMD: **4.28**)* | 17.13 | 16.88 | 16.22 | 27.27 | 16.87 | 14.50 | 15.89 ms |
| **FNV-1a Digest** (32 MiB) | **38.84 ms** | 38.62 | 39.26 | 39.04 | 40.46 | 39.10 | 38.80 | 40.42 ms |
| **Binary Search** (2M queries) | **96.58 ms (#1)** | 99.42 | 99.27 | 104.74 | 233.64 | 102.22 | 99.49 | 102.91 ms |
| **End-to-End Wall (67 MiB RSS)** | **1,426 ms (1.00×)** | 1,457 | 1,391 | 1,504 | 2,692 | 1,418 | 1,455 | 1,517 ms (`1.06×`) |

### 2. Verified Systems Comparison (`al` vs. Blood `v0.0.19` vs. Rattle)

Source: [`Benchmarks/verified_langs/`](Benchmarks/verified_langs/) (`6/6` parity) · [Study 35](docs/research/35-al-vs-blood-benchmark-and-architecture.md) · [Study 36](docs/research/36-beyond-bsota-7-fields.md) · [Study 02 (Rattle)](docs/research/02-rattle-3-pass-audit.md).

| Metric | `al` (`1.5 MiB` compiler) | Blood `v0.0.19` (`212 MiB`) | Notes |
| --- | ---: | ---: | --- |
| **0-Trap BSearch / Barrett `[0,80]/9`** | **112.4 ms** / **24.5 ms** | 120.8 / 27.0 ms | `al` beats C (`114.5` / `26.1 ms`) & Blood |
| **100k Farkas Proof Replays** | **0.09 ms** (`0.9 ns/proof`) | 0.35 ms | **`3.89×` faster** (`std.formal.diff_graph`) |
| **Binary / Python `.dylib` Size** | **33.6 KiB** / **16.4 KiB** | 181.4 / 99.2 KiB | **`5.4×` smaller** exe, **`12.3×` faster** dylib build |
| **Dev Loop & 101-File Scale (`9/9` wins)** | Verify **4.6 ms** · Seal **2.8 ms** · 1-edit **52.8 ms** | 159.4 / 5.4 / 152.9 ms | **`34.7×` verify**, **`1.93×` seal**, **`2.90×` 1-edit** |
| **Rattle (`anthropics/rattle`)** | ARM64 + x86-64 + WASM + Metal; safe dev; `mmap`/FFI | ARM64 + x86-64 | `.rt` ports in [`bench.rt`](Benchmarks/cross_lang/bench.rt) & [`verified_langs/rattle/`](Benchmarks/verified_langs/rattle/) (x86-64 Linux AVX2 only, 4–6 h Bazel+AnTT build; deepest cubical proof ceiling) |

### 3. Hardware SIMD, Verified ML & Formal Kernel Highlights

| Workload | `al` | Reference |
| --- | ---: | --- |
| `find_byte` / constant-time `ct_eq` (NEON) | **57.3 GB/s** / **29.4 GB/s** | C `memchr`: 58.0 / `arm_neon.h`: 28.6 GB/s |
| `JsonBitmaskScanner` (16 MiB escaped JSON, `tbl`+`PMULL`) | **4.28 ms (3.9 GB/s)** | C scalar: 17.50 ms (`4.09×`) · Blood: 15.65 ms (`3.66×`) |
| `std/ml/` Quantized Transformer (`24/24` vs Swift, `23/24` vs C) | **13.17 μs** (`IQ4_XS` `SDOT`) | **`6.52×` faster** than C · **`6.33×` faster** than Swift 6.4 |
| 10 GiB Streaming LRAT+RAT Proof Verifier | **174–319 MB/s** | **`4.2×–37.3×` faster** than official C `lrat-check` |

Full results & reproduction: [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) · [`Benchmarks/cross_lang/`](Benchmarks/cross_lang/) · [`Benchmarks/verified_langs/`](Benchmarks/verified_langs/).

---

## Contributing & Architecture

| Path | Role |
| --- | --- |
| `compiler/` · `seed/` | Self-hosted compiler (`203` self-host modules, `<= 500` lines, `810/810` files `0` lint; inline ARMv8.4+ DIT + coalescing, `@unroll`, `@inline(always)`, `target(neon)`, `arm64-ios`/`arm64-iossim`) + timestamp-free ANSI C11 seed & 3-compiler Wheeler DDC. |
| `std/` · `al_tests/` · `conformance/` | `472` stdlib modules (`99.1%` `proven mod`, incl. `OutputRawSpan`/`OutputSpan<T>` & `al-bench v0.3.0`), `724/724` regression suites, `49/49` DevTools E2E, `18/18` examples (incl. `examples/verigate/`), and `21/21` pure-`al` RFC wire conformance tests. |
| `Benchmarks/` · `editors/` · `docs-site/` | Cross-language & ML benchmarks (`al-bench v0.3.0` `matrix`/`watch`/Apple Silicon HW energy), VS Code & Zed LSP extensions, and executable Esperluette docs. |

```sh
bash seed/verify_ddc.sh    # 3-compiler Wheeler DDC (Apple Clang == LLVM Clang == GCC == Stage-2)
bash scripts/gate.sh       # Full 14-step local CI mirror in ~2m (lint, self-host, tests, soundness, -O0/-O3 diff, PCO, CompCert, docs)
```

---

## Trust, Docs & License

- **Docs Site:** https://g-cqd.github.io/al/ ([5-Stop VeriGate Guided Tour & Book](https://g-cqd.github.io/al/book/01-get-started/) · [API](https://g-cqd.github.io/al/api/) · [CLI, Language, Feature Atlas & Syntax Rules](https://g-cqd.github.io/al/reference/01-cli-reference/) · [Journal (`63` entries)](https://g-cqd.github.io/al/journal/))
- **Assurance:** First-class CI on macOS ARM64 & Linux x86-64 (**`~2m`** full 14-step gate, `810/810` `0` lint); `92/92` adversarial soundness gaps closed + Round-2 transitive `SendableCheck` (return-escape + mutable `var` write races + `extend Actor` + sticky `~Sendable`), recursive CT-6 `secret` firewall, manual-`==`/auto-`Hashable` contract check, multi-hop cross-module `effects io.*` & `@budget` enforced (**`208/208`, `0` XFAIL**); `6/6` `-O0` vs `-O3` optimizer differential soundness; `25/25` 5-oracle differential checks (`Kissat`, `drat-trim`, `lrat-check`, `Z3`, `TLA+ TLC`); `4/4` Beat-CompCert CLI gates (`al cert-llvm`/`cert-asm`/`--cert-tpde`); `442/442` (`100%`) verified `std/` doctests. Details: [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`SECURITY.md`](SECURITY.md).
- **Project:** [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) · [`PRIVACY.md`](PRIVACY.md) (100% offline, zero telemetry) · [MIT License](LICENSE).
