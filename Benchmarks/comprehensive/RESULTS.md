# Comprehensive `al` Benchmark Report

- **Date:** 2026-12-25 18:53 UTC
- **Host:** Apple M2 Pro · Darwin 27.2.0 (arm64)
- **`al` HEAD:** `436b5232` (`al 0.52.0`)
- **Benchmarker:** `al-bench 0.4.0` (`matrix -i --sort --chart`, rotated N-way round-robin interleaving, `rounds=7`, `warmup=2`)
- **Bit-exact 64-bit checksum parity:** 100% verified across all `8` languages × `8` workloads

## 1. Cross-Language 8-Scenario End-to-End Matrix (Powered by `al-bench 0.4.0`)

Workloads: `LOG` (32 MiB), `JSON` (16 MiB), `HASH` (32 MiB), `BSEARCH` (2M queries), `PROTO` (500k varint/zigzag/fixed64), `SORT` (500k 64-bit radix), `MATMUL` (160×160×8 `f64`), `CHACHA` (16 MiB RFC 8439).

| Rank | Language | Wall (ms ± 95% CI) | vs `al` | Energy (mJ) | Power (mW) | Instr (M) | IPC | Max Phys (MiB) | RSS (MiB) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | C | 245.21 ± 2.06 | 0.98× | 585.84 | 2389 | 1795.9 | 2.23 | 100.4 | 100.8 |
| 2 | C++20 | 245.53 ± 6.32 | 0.98× | 618.27 | 2518 | 1854.2 | 2.28 | 106.8 | 107.3 |
| 3 | **al** | 249.79 ± 3.43 | **1.00× (base)** | 624.33 | 2499 | 2028.2 | 2.46 | 100.4 | 100.8 |
| 4 | Rust | 255.59 ± 4.36 | 1.02× | 620.72 | 2429 | 1924.4 | 2.29 | 100.4 | 101.1 |
| 5 | Zig | 261.88 ± 4.06 | 1.05× | 670.70 | 2561 | 2120.0 | 2.47 | 100.4 | 100.9 |
| 6 | Blood | 303.17 ± 6.61 | 1.21× | 840.59 | 2773 | 2937.1 | 2.92 | 106.9 | 107.5 |
| 7 | Go | 450.56 ± 7.67 | 1.80× | 1568.69 | 3482 | 3642.1 | 2.45 | 102.6 | 104.0 |
| 8 | Swift | 469.70 ± 6.76 | 1.88× | 1632.50 | 3476 | 4100.7 | 2.63 | 107.5 | 111.4 |

### Per-Scenario Median Compute Time (ms, interleaved 3×, bit-exact parity)

| Language | LOG | JSON | HASH | BSEARCH | PROTO | SORT | MATMUL | CHACHA | Sum (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| C | 21.22 | 19.87 | 40.76 | 101.02 | 7.59 | 4.95 | 4.98 | 25.93 | 226.34 |
| C++20 | 20.12 | 19.54 | 40.88 | 103.40 | 7.18 | 5.14 | 5.01 | 24.65 | 225.91 |
| **al** | 20.81 | 20.04 | 40.56 | 102.01 | 7.98 | 4.52 | 4.89 | 28.87 | 229.69 |
| Rust | 20.37 | 19.55 | 40.46 | 108.35 | 8.18 | 4.61 | 4.93 | 25.30 | 231.74 |
| Zig | 21.08 | 19.66 | 41.02 | 102.37 | 7.16 | 4.36 | 11.92 | 26.29 | 233.85 |
| Blood | 20.05 | 17.34 | 40.51 | 109.45 | 8.21 | 4.79 | 5.58 | 26.69 | 232.61 |
| Go | 26.69 | 28.33 | 40.47 | 237.64 | 10.00 | 5.53 | 17.69 | 53.53 | 419.88 |
| Swift | 21.20 | 13.15 | 40.24 | 230.21 | 6.37 | 4.74 | 16.69 | 26.69 | 359.29 |

_Skipped optional toolchains on this host: Rattle (x86-64 Linux + AVX2 only; run via benchmarks-x86_64.yml)_

### Toolchains

- **al:** `al 0.52.0`
- **C:** `Apple clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git 903b9faaae5c43ecc9b7e33f8db9c94c7429374a)`
- **C++20:** `Apple clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git 903b9faaae5c43ecc9b7e33f8db9c94c7429374a)`
- **Rust:** `rustc 1.100.1 (20ddd0171 2026-11-25)`
- **Zig:** `0.17.1`
- **Swift:** `Apple Swift version 6.4 (swift-6.4-RELEASE)`
- **Go:** `go version go1.27.3 darwin/arm64`
- **Blood:** `blood 0.0.23 (#d1b78d0b, store vintage #ce5d0f30)`

## 2. `al` Evolution: `al v0.52.0` (`093973af`) vs `al HEAD` (`436b5232`)

### 2A. End-to-End 8-Scenario Suite (`suite.al`) & 8-Kernel Verified Stdlib (`stdlib_evo.al`)

| Suite | `al v0.52.0` Wall (ms) | `HEAD` Wall (ms) | Speedup | `al v0.52.0` Energy (mJ) | `HEAD` Energy (mJ) | `al v0.52.0` Instr (M) | `HEAD` Instr (M) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8-Scenario Systems (`suite.al`) | 253.54 ± 10.16 | 253.94 ± 3.09 | **1.00×** | 657.87 | 656.69 | 2024.5 | 2025.2 |
| 8-Kernel Verified Stdlib (`stdlib_evo.al`) | 124.67 ± 0.71 | 130.06 ± 0.47 | **0.96×** | 458.56 | 445.27 | 1747.1 | 1724.8 |

### 2B. Per-Kernel Verified Stdlib Comparison (`stdlib_evo.al`, bit-exact parity)

| Kernel | `al v0.52.0` (ms) | `HEAD` (ms) | Speedup |
|---|---:|---:|---:|
| `PROTO_INDEX` | 12.37 | 10.53 | **1.17×** |
| `JSON_TAPE` | 14.08 | 15.24 | **0.92×** |
| `TOML_SCAN` | 8.14 | 16.17 | **0.50×** |
| `SHA256_64K` | 40.77 | 42.01 | **0.97×** |
| `CHACHA_POLY_16K` | 6.91 | 6.87 | **1.01×** |
| `TLS13_16K` | 17.54 | 15.46 | **1.13×** |
| `X25519` | 5.19 | 5.08 | **1.02×** |
| `ARGON2_1M` | 10.81 | 10.93 | **0.99×** |

### 2C. Compiler & Toolchain Evolution (`al-bench matrix -i`)

| Toolchain Scenario | `al v0.52.0` (ms) | `HEAD` (ms) | Speedup | `al v0.52.0` Energy (mJ) | `HEAD` Energy (mJ) | `al v0.52.0` Phys (MiB) | `HEAD` Phys (MiB) |
|---|---:|---:|---:|---:|---:|---:|---:|
| build --fast (self-host al_cli, 230 files) | 813.04 ± 10.52 | 396.65 ± 14.15 | **2.05×** | 5169.92 | 5786.30 | 119.0 | 143.1 |
| build -O3 cold (stdlib_evo, 32 files) | 713.00 ± 7.49 | 726.58 ± 9.23 | **0.98×** | 5286.76 | 5438.90 | 63.4 | 57.6 |
| build --cache warm via $PATH (al_cli, Merkle seal) | 174.08 ± 1.06 | 17.56 ± 0.33 | **9.91×** | 2442.12 | 39.37 | 44.4 | 3.2 |
| verify --auto (self-host al_cli) | 157.70 ± 2.90 | 206.79 ± 2.92 | **0.76×** | 2282.16 | 2939.86 | 31.8 | 32.6 |
| lint compiler/ (all compiler .al files) | 5.96 ± 0.22 | 6.52 ± 0.32 | **0.91×** | 5.84 | 6.72 | 1.3 | 1.3 |

## 3. New Post-`al v0.52.0` Capabilities on `HEAD` (`436b5232`)

| Capability | Median Latency | Throughput / Notes |
|---|---:|---|
| `Codable.encodeJsonBytes` | 183 ns | **4.22× faster** than legacy `JSONEncoder` (0 heap allocs) |
| `Legacy.JSONEncoder` | 772 ns | ns/op |
| `Codable.decodeJson` | 592 ns | ns/op |
| `Codable.encodeProto` | 162 ns | ns/op |
| `Codable.decodeProto` | 90 ns | ns/op |
| `Codable.encodeToml` | 196 ns | ns/op |
| `SmtSolver.freshAlloc` | 161.12 µs | ns/query |
| `SmtSolver.reuseSlabs` | 56.11 µs | **2.87× faster** than fresh-alloc `checkScript` |
| `Ed25519.sign` | 65.03 µs | 15,379 signs/s (verified CT) |
| `ECDSA.P256.sign` | 59.79 µs | 16,724 signs/s (verified CT) |
| `Blake2s.64KiB` | 129.08 µs | 484 MiB/s |
| `SHA512.64KiB` | 126.99 µs | 492 MiB/s |
| `XChaCha20Poly1305.16KiB` | 17.53 µs | 891 MiB/s |
| `LPM.extractIPv4` | 1 ns | ns/op |
