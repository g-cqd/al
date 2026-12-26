# `al`

[![CI](https://github.com/g-cqd/al/actions/workflows/ci.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/ci.yml)
[![Benchmarks](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/g-cqd/al/actions/workflows/benchmarks.yml)
[![Docs](https://github.com/g-cqd/al/actions/workflows/docs.yml/badge.svg)](https://g-cqd.github.io/al/)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A compiled, self-hosted systems language targeting ARM64 (macOS, iOS, iOS Simulator, Linux), x86-64 (`x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`), 32-bit x86 (`x86`/`i686`), RISC-V (`riscv64`, `riscv64-rvv` with `Zbb`/`Zbc`/`Zicond`/`RVV`), WebAssembly (`wasm32`), and Metal AIR. `al` combines value ownership, linear types, and compile-time SAT/RUP contract verification with constant-time binary certification, explicit `lowerCamelCase` SIMD intrinsics, zero-LLVM TPDE `--fast` compilation (`arm64`, `x86_64`, `riscv64`), and a 100% `proven mod` standard library written in `al`.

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
./build/al build -O3 score.al -o score     # Native binary via direct LLVM C-API + system linker
```

---

## Quick Start

Requires a C11 compiler (`cc` or `clang`), `gzip`, and LLVM (`llvm@23` on macOS; `llvm-18` on Ubuntu 24.04).

```sh
# Install relocatable toolchain (al, al-bench, share/al/std) into ~/.local (or PREFIX=/path)
git clone https://github.com/g-cqd/al.git && cd al
bash install.sh                          # Bootstrap Stage-0 -> Stage-2 + install + run `al doctor`

# Or start a new project directly from al.toml
al new myapp && cd myapp
al verify && al test && al build --release
al bundle --xcframework -o dist          # Also supports --static-lib, --shared-lib, --app, --tarball
al release                               # Lint -> verify -> test -> bundle
```

Single-file workflows also work directly:

```sh
./build/al -e 'IO.println("6 * 7 = \(6 * 7)")'
./build/al verify --auto --message-format=human app.al   # Also supports short | json | xcode
./build/al test --auto --sandbox=strict app.al           # Run inline tests via ORC LLJIT inside OS sandbox
./build/al build -O3 --auto --emit-header app.h app.al -o app  # --target arm64|arm64-ios|arm64-iossim|x86_64|x86_64-avx512|x86_64-zen4|x86_64-zen5|x86|riscv64|riscv64-rvv|wasm32|metal-air
./build/al build-obj --emit-bc -O3 app.al -o app.bc      # LLVM bitcode for zero-call-overhead C++/al ThinLTO
./build/al import-c header.h -o bindings.al              # Generate extern "C" { ... } bindings from a C header
./build/al format -i app.al && ./build/al lint app.al    # 13 active default lint rules (W0001..W0213) via al.toml
```

---

## Standard Library (`std/` — 535 `proven mod` modules)

| Domain | Modules & Capabilities |
| --- | --- |
| **Core & Collections** | 3-primitive buffer model (`Span<T>` / `Span(ptr, count:)` / `unsafe { ptr[lo..hi] }`, `OutputRawSpan` / `OutputSpan<T>`, `Array<T>(inline: scratch)` — zero legacy `UnsafeRawBuffer.makeSpan`), overloaded `init(...)` constructors (`Box<T>(v)`, generational `ObjectPool<T>(capacity:)`, `Shared<T>(v)`, `Range(lower:upper:)`), zero-import primitive properties (`leadingZeros`, `trailingZeros`, `popcount`, `byteSwapped`, `bitPattern`, `abs` in both LLVM and ISO C11 `_Generic`), first-class 128-bit & 256-bit SIMD (`Simd2`, `Simd4`, `Simd8<f32>`, `Simd8<u32>`, `Simd16<u8>` with strict `lowerCamelCase` intrinsics `zipLo`, `reduceAdd`, `asSimd4`, `eqMask`, `rotateLanes`), `Deque<T>`, SwissTable `Dictionary` / `Set`, `BTreeMap`, `MinMaxHeap`, `VerifiedView`, `Mmap` |
| **Cryptography (`constant_time`)** | `SHA-256` (ARMv8 SHA2 `2.2 GiB/s` + x86-64 SHA-NI `sha256rnds2`/`sha256msg1`/`sha256msg2`), `SHA-512` / `SHA-384`, `SHA-3` / `Keccak` (ARMv8.2 EOR3/XAR), `BLAKE2b`, `BLAKE2s`, 4-way NEON & 4-way AVX2 (`vpmuludq`/`vpaddq`) `ChaCha20-Poly1305` (fused Block-0 OTK), `XChaCha20`, `AES-GCM`, `X25519`, `Ed25519`, `ECDSA` P-256 / P-384, FIPS 204 `ML-DSA-44/65/87`, `ML-KEM-768`, `Argon2`, `ReplayWindow`, `TAI64N`, `DNSSEC`, `ConstantTime` (inline ARMv8.4+ `PSTATE.DIT` + `csdb`) |
| **Network, OS, Sandbox & Encodings** | POSIX TCP/UDP (loopback & arbitrary remote IPv4/IPv6 with `poll(2)` timeouts), Darwin `UtunDevice: Releasable` (`std/net/utun.al`), IPv4/IPv6 `LpmTable`, `ProcessArgs`, `kqueue` / `io_uring`, HTTP/1.1, HTTP/2 (zero-copy exchange), HTTP/3, QUIC v1, TLS 1.3 (zero-copy), WebSocket, `std/lisp/` (`SExpr`) & `std/sandbox/` (`SandboxPolicy` — macOS Seatbelt SBPL + Linux Landlock/seccomp-bpf), Swift-style zero-alloc `Codable` across RFC 8259 JSON, Protobuf, TOML, and YAML |
| **Concurrency & Formal** | `actor`, `async`/`await`, `TaskGroup`, `Atomic<T>`, `Sendable` / `~Sendable` / `@unchecked Sendable`, `al-bench` (N-way `matrix`, `watch`, Apple Silicon hardware energy & PMU IPC), CDCL SAT, streaming LRAT+RAT, `DiffGraph`, `Octagon` (Farkas dual witness replay), `SmtWorkspace` (6-theory differential oracle), MLTT kernel, TLA+ liveness |
| **ML (`std/ml/`)** | Transformer decoder, Safetensors & GGUF loaders, `Q4_0` / `Q4_K` / `IQ4_XS` / `MLX4` NEON `SDOT`+FP16 kernels, KIVI KV-cache, FlashAttention-2, Metal GPU |
| **Graphics & UI** | `ColorRGB` / `OKLCH`, SDF, vector/font rasterizer, Metal/Window bridges, reactive `@derive(Observable)` |

---

## Measured Benchmarks (Apple M2 Pro, macOS ARM64, Bit-Exact Output Parity)

### 1. Cross-Language Systems Suite (`Benchmarks/cross_lang/` via `al-bench`)

| Workload | `al` | C | C++ | Rust | Go | Zig | Swift 6.4 | Blood `0.0.19` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB) | 20.02 ms | 22.27 | 19.45 | 19.32 | 23.70 | 22.41 | 19.79 | 21.91 ms |
| **JSON Scan** (16 MiB) | 16.75 ms *(SIMD: 4.28)* | 17.13 | 16.88 | 16.22 | 27.27 | 16.87 | 14.50 | 15.89 ms |
| **FNV-1a Digest** (32 MiB) | 38.84 ms | 38.62 | 39.26 | 39.04 | 40.46 | 39.10 | 38.80 | 40.42 ms |
| **Binary Search** (2M queries) | 96.58 ms | 99.42 | 99.27 | 104.74 | 233.64 | 102.22 | 99.49 | 102.91 ms |
| **End-to-End Wall (67 MiB RSS)** | 1,426 ms (1.00×) | 1,457 | 1,391 | 1,504 | 2,692 | 1,418 | 1,455 | 1,517 ms (1.06×) |

### 2. Verified Kernels & SIMD Highlights

| Workload | `al` | Reference |
| --- | ---: | --- |
| `ChaCha20-Poly1305` AEAD (1280 B MTU, NEON) | 1,608 ns (759 MiB/s) | C11 NEON: 1,917 ns · Apple CryptoKit: 2,833 ns |
| `X25519` / `Ed25519` / `ECDSA` P-256 & P-384 / `ML-DSA` (`constant_time`) | `X25519`: 24.8 µs · 14/14 crypto suite | C11 `X25519`: 30.3 µs · Apple CryptoKit: 1.24×–4.57× slower across 14/14 workloads |
| `find_byte` / constant-time `ct_eq` (NEON) | 57.3 GB/s / 29.4 GB/s | C `memchr`: 58.0 / `arm_neon.h`: 28.6 GB/s |
| `JsonBitmaskScanner` (16 MiB escaped JSON, `tbl`+`PMULL`) | 4.28 ms (3.9 GB/s) | C scalar: 17.50 ms · Blood: 15.65 ms |
| `std/ml/` Quantized MatVec (`IQ4_XS` `SDOT`) | 13.17 µs | C scalar: 85.9 µs · Swift 6.4: 83.4 µs |
| Streaming LRAT+RAT Proof Checker | 174–319 MB/s | C `lrat-check`: 4.2×–37.3× slower on tested proofs |

Reproduction details: [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) · [`Benchmarks/cross_lang/`](Benchmarks/cross_lang/) · [`Benchmarks/verified_langs/`](Benchmarks/verified_langs/).

---

## Repository Layout & Verification

| Path | Role |
| --- | --- |
| `compiler/` · `seed/` | Self-hosted compiler (`<= 500` lines per file, `0` lint across all 13 default rules `W0001..W0213`, multi-arch zero-LLVM TPDE `--fast` backend for `arm64`/`x86_64`/`riscv64`, hygienic declarative `#macro` expansion, up to 24 C-ABI `@export("C")` parameters) + ANSI C11 bootstrap seed verified by 3-compiler Wheeler Diverse Double-Compiling (Apple Clang, Homebrew LLVM Clang, GCC 16, Stage-2). |
| `std/` · `al_tests/` · `conformance/` | `535` 100% `proven mod` stdlib modules, `735+` regression suites, `50/50` DevTools/CT/audit E2E tests, `18/18` native examples, `21/21` wire conformance tests. |
| `Benchmarks/` · `editors/` · `docs-site/` | Cross-language & ML benchmarks (`al-bench`), VS Code & Zed LSP extensions (UTF-16 emoji positions + span-free `H_iface`/`H_body` early-cutoff), Homebrew `Formula/al.rb`, `install.sh`, `scripts/release.sh`, Esperluette documentation site, and 10 KB zero-import browser WASM playground (`docs-site/playground/`). |

```sh
bash seed/verify_ddc.sh    # 3-compiler Wheeler DDC fixed-point verification
bash scripts/gate.sh       # Full 12-step local verification gate
bash scripts/release.sh    # Canonical reproducible release packaging + SHA-256
```

---

## Documentation, Assurance & License

- **Documentation & Playground:** https://g-cqd.github.io/al/ ([Book](https://g-cqd.github.io/al/book/01-get-started/) · [Standard Library API](https://g-cqd.github.io/al/api/) · [CLI & Language Reference](https://g-cqd.github.io/al/reference/01-cli-reference/) · [WASM Playground](https://g-cqd.github.io/al/playground/))
- **Verification Suite:** `242/242` formal verification soundness checks (`0` XFAIL), `7/7` ISO C11 vs LLVM `-O2` differential parity tests (arithmetic, structs/RAII, control flow, floats, `while`/`while let` + nested lvalues, hygienic macros, `_Generic` primitive properties), `6/6` `-O0`/`-O3` differential checks, `25/25` 5-oracle differential proof checks (`Kissat`, `drat-trim`, `lrat-check`, `Z3`, `TLA+ TLC`) + 6-theory SMT differential oracle, `4/4` translation-validation CLI gates (`al cert-llvm`, `al cert-asm`, `al build --cert-tpde`), byte-for-byte idempotent `al format` across modern syntax, human-readable `al test --filter <pat>` (JIT & `--sanitize=all` AOT), and verified executable doc snippets (`al doc --sync-check` and `al doc --verify`).
- **Policies:** [`CONTRIBUTING.md`](CONTRIBUTING.md) · [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) · [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md) · [`CHANGELOG.md`](CHANGELOG.md) · [`SECURITY.md`](SECURITY.md) · [`PRIVACY.md`](PRIVACY.md) · [MIT License](LICENSE).
