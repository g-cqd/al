# Comprehensive `al` Benchmark Report

- **Date:** 2026-12-25 18:41 UTC
- **Host:** Apple M2 Pro · Darwin 27.2.0 (arm64)
- **`al` HEAD:** `ca6e805e` (`al 0.52.0`)
- **Benchmarker:** `al-bench 0.4.0` (`matrix -i --sort --chart`, rotated N-way round-robin interleaving, `rounds=7`, `warmup=2`)
- **Bit-exact 64-bit checksum parity:** 100% verified across all `7` languages × `8` workloads

## 1. Cross-Language 8-Scenario End-to-End Matrix (Powered by `al-bench 0.4.0`)

Workloads: `LOG` (32 MiB), `JSON` (16 MiB), `HASH` (32 MiB), `BSEARCH` (2M queries), `PROTO` (500k varint/zigzag/fixed64), `SORT` (500k 64-bit radix), `MATMUL` (160×160×8 `f64`), `CHACHA` (16 MiB RFC 8439).

| Rank | Language | Wall (ms ± 95% CI) | vs `al` | Energy (mJ) | Power (mW) | Instr (M) | IPC | Max Phys (MiB) | RSS (MiB) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | C | 238.49 ± 2.03 | 0.98× | 580.88 | 2436 | 1797.6 | 2.22 | 100.4 | 100.8 |
| 2 | C++20 | 239.50 ± 3.17 | 0.98× | 594.24 | 2481 | 1853.9 | 2.28 | 106.8 | 107.3 |
| 3 | **al** | 244.12 ± 2.40 | **1.00× (base)** | 621.91 | 2548 | 2028.5 | 2.45 | 100.4 | 100.8 |
| 4 | Rust | 247.23 ± 3.23 | 1.01× | 616.80 | 2495 | 1924.5 | 2.28 | 100.4 | 101.1 |
| 5 | Zig | 252.94 ± 3.35 | 1.04× | 662.02 | 2617 | 2118.1 | 2.45 | 100.4 | 100.9 |
| 6 | Go | 436.50 ± 0.82 | 1.79× | 1553.29 | 3558 | 3641.5 | 2.44 | 102.6 | 104.0 |
| 7 | Swift | 463.66 ± 1.39 | 1.90× | 1619.86 | 3494 | 4098.0 | 2.59 | 107.5 | 111.3 |

### Per-Scenario Median Compute Time (ms, interleaved 3×, bit-exact parity)

| Language | LOG | JSON | HASH | BSEARCH | PROTO | SORT | MATMUL | CHACHA | Sum (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| C | 20.71 | 18.86 | 39.17 | 97.88 | 7.34 | 4.24 | 4.72 | 24.93 | 217.85 |
| C++20 | 19.30 | 18.76 | 39.72 | 97.88 | 6.74 | 4.28 | 4.71 | 23.94 | 215.32 |
| **al** | 20.43 | 19.81 | 39.43 | 96.52 | 7.92 | 4.32 | 4.73 | 27.19 | 220.36 |
| Rust | 19.69 | 18.86 | 39.81 | 110.17 | 7.74 | 4.45 | 4.77 | 23.82 | 229.31 |
| Zig | 20.25 | 18.94 | 39.62 | 101.24 | 7.04 | 4.20 | 11.31 | 25.28 | 227.89 |
| Go | 25.02 | 27.06 | 39.45 | 232.46 | 9.86 | 5.21 | 17.06 | 52.82 | 408.95 |
| Swift | 20.10 | 12.34 | 39.39 | 229.66 | 6.05 | 4.65 | 15.89 | 25.47 | 353.56 |

_Skipped optional toolchains on this host: Blood (blood not installed, optional), Rattle (rattle not installed, optional)_

### Toolchains

- **al:** `al 0.52.0`
- **C:** `Apple clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git 903b9faaae5c43ecc9b7e33f8db9c94c7429374a)`
- **C++20:** `Apple clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git 903b9faaae5c43ecc9b7e33f8db9c94c7429374a)`
- **Rust:** `rustc 1.100.1 (20ddd0171 2026-11-25)`
- **Zig:** `0.17.1`
- **Swift:** `Apple Swift version 6.4 (swift-6.4-RELEASE)`
- **Go:** `go version go1.27.3 darwin/arm64`

## 2. `al` Evolution: `al v0.52.0` (`093973af`) vs `al HEAD` (`ca6e805e`)

### 2A. End-to-End 8-Scenario Suite (`suite.al`) & 8-Kernel Verified Stdlib (`stdlib_evo.al`)

| Suite | `al v0.52.0` Wall (ms) | `HEAD` Wall (ms) | Speedup | `al v0.52.0` Energy (mJ) | `HEAD` Energy (mJ) | `al v0.52.0` Instr (M) | `HEAD` Instr (M) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8-Scenario Systems (`suite.al`) | 246.17 ± 1.50 | 246.40 ± 2.57 | **1.00×** | 631.12 | 629.01 | 2027.4 | 2024.8 |
| 8-Kernel Verified Stdlib (`stdlib_evo.al`) | 121.15 ± 1.10 | 126.05 ± 1.16 | **0.96×** | 422.89 | 437.53 | 1746.9 | 1724.8 |

### 2B. Per-Kernel Verified Stdlib Comparison (`stdlib_evo.al`, bit-exact parity)

| Kernel | `al v0.52.0` (ms) | `HEAD` (ms) | Speedup |
|---|---:|---:|---:|
| `PROTO_INDEX` | 12.51 | 10.24 | **1.22×** |
| `JSON_TAPE` | 13.99 | 14.74 | **0.95×** |
| `TOML_SCAN` | 7.95 | 15.66 | **0.51×** |
| `SHA256_64K` | 40.31 | 40.57 | **0.99×** |
| `CHACHA_POLY_16K` | 6.85 | 6.67 | **1.03×** |
| `TLS13_16K` | 16.88 | 15.14 | **1.12×** |
| `X25519` | 5.17 | 5.10 | **1.01×** |
| `ARGON2_1M` | 10.45 | 10.41 | **1.00×** |

### 2C. Compiler & Toolchain Evolution (`al-bench matrix -i`)

| Toolchain Scenario | `al v0.52.0` (ms) | `HEAD` (ms) | Speedup | `al v0.52.0` Energy (mJ) | `HEAD` Energy (mJ) | `al v0.52.0` Phys (MiB) | `HEAD` Phys (MiB) |
|---|---:|---:|---:|---:|---:|---:|---:|
| build --fast (self-host al_cli, 228 files) | 772.74 ± 4.83 | 361.94 ± 1.07 | **2.13×** | 4962.52 | 5478.80 | 119.2 | 144.8 |
| build -O3 cold (stdlib_evo, 32 files) | 664.03 ± 3.26 | 678.31 ± 5.45 | **0.98×** | 4934.93 | 5103.69 | 63.3 | 56.7 |
| build --cache warm via $PATH (al_cli, Merkle seal) | 163.79 ± 1.77 | 16.32 ± 0.91 | **10.04×** | 2324.30 | 34.02 | 44.3 | 3.2 |
| verify --auto (self-host al_cli) | 152.70 ± 2.21 | 198.77 ± 1.43 | **0.77×** | 2189.18 | 2811.61 | 31.8 | 32.6 |
| lint compiler/ (all compiler .al files) | 4.71 ± 0.23 | 4.82 ± 0.09 | **0.98×** | 4.18 | 4.13 | 1.3 | 1.3 |

## 3. New Post-`al v0.52.0` Capabilities on `HEAD` (`ca6e805e`)

| Capability | Median Latency | Throughput / Notes |
|---|---:|---|
| `Codable.encodeJsonBytes` | 178 ns | **4.29× faster** than legacy `JSONEncoder` (0 heap allocs) |
| `Legacy.JSONEncoder` | 764 ns | ns/op |
| `Codable.decodeJson` | 583 ns | ns/op |
| `Codable.encodeProto` | 158 ns | ns/op |
| `Codable.decodeProto` | 86 ns | ns/op |
| `Codable.encodeToml` | 190 ns | ns/op |
| `SmtSolver.freshAlloc` | 160.59 µs | ns/query |
| `SmtSolver.reuseSlabs` | 54.37 µs | **2.95× faster** than fresh-alloc `checkScript` |
| `Ed25519.sign` | 64.76 µs | 15,442 signs/s (verified CT) |
| `ECDSA.P256.sign` | 58.90 µs | 16,978 signs/s (verified CT) |
| `Blake2s.64KiB` | 124.49 µs | 502 MiB/s |
| `SHA512.64KiB` | 122.99 µs | 508 MiB/s |
| `XChaCha20Poly1305.16KiB` | 16.96 µs | 921 MiB/s |
| `LPM.extractIPv4` | 1 ns | ns/op |
