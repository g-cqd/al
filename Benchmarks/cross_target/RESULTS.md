# Cross-Target Benchmarks: `wasm32` (SIMD128 / V8) & `x86_64` (AVX2 / `x86-64-v3`)

- **Host:** `Darwin arm64`
- **WASM32 Runtime:** `Node.js v26.12.1 (V8)`
- **x86_64 Execution Mode:** macOS Apple Silicon Rosetta 2 (`arch -x86_64`) + Skylake `llvm-mca` Static
- **Checksum Verification:** **100% EXACT BIT-FOR-BIT PARITY** across all languages on all 7 workloads.

## 1. WebAssembly SIMD128 (`wasm32`) — Live Node.js V8 Execution

### `.wasm` Binary Size

| Language | Build Flags | `.wasm` Size (bytes) |
|---|---|---:|
| **al** | `--target wasm32 -O3` | `18,394` |
| **C** | `--target=wasm32 -O3 -msimd128` | `6,722` |
| **Rust** | `--target wasm32-wasip1 -O3 +simd128` | `186,178` |
| **Zig** | `-target wasm32-freestanding -O ReleaseFast +simd128` | `88,212` |

### Throughput & Median Latency (higher rate = faster)

| Workload | Unit | **al** | **C** | **Rust** | **Zig** | `al` vs C |
|---|---|---:|---:|---:|---:|---:|
| `JSON_SIMD` | MiB/s | 1239.6 (9.45 ms) | 530.2 (22.10 ms) | 568.2 (20.62 ms) | 566.7 (20.68 ms) | **2.34×** |
| `CHACHA20` | MiB/s | 1211.0 (7.74 ms) | 663.6 (14.13 ms) | 657.7 (14.26 ms) | 441.2 (21.25 ms) | **1.82×** |
| `SHA512` | MiB/s | 549.9 (8.53 ms) | 348.3 (13.46 ms) | 299.8 (15.63 ms) | 343.4 (13.65 ms) | **1.58×** |
| `UTF8` | MiB/s | 5414.8 (2.16 ms) | 1340.3 (8.74 ms) | 1381.5 (8.48 ms) | 1217.3 (9.63 ms) | **4.04×** |
| `DOT_F32` | MiB/s | 85242.8 (2.75 ms) | 85012.1 (2.76 ms) | 85005.7 (2.76 ms) | 84259.6 (2.78 ms) | **1.00×** |
| `BSEARCH` | Mq/s | 116.4 (5.16 ms) | 112.2 (5.35 ms) | 113.0 (5.31 ms) | 112.2 (5.35 ms) | **1.04×** |
| `SUM_COMPUTE` | Mop/s | 497.0 (6.04 ms) | 496.1 (6.05 ms) | 497.2 (6.03 ms) | 496.2 (6.05 ms) | **1.00×** |

## 2. `x86_64` (`x86-64-v3` + `PCLMUL` + `AES`) — macOS Apple Silicon Rosetta 2 (`arch -x86_64`) + Skylake `llvm-mca` Static

> **Note on macOS ARM64 hosts:** Live execution runs under Apple Rosetta 2 (`arch -x86_64`, which translates x86-64 AVX2/SSE to ARM64 NEON); native hardware `x86_64` numbers are produced automatically by `.github/workflows/benchmarks-x86_64.yml` on `ubuntu-24.04`. Static `llvm-objdump` instruction counts and `llvm-mca -mcpu=skylake` IPC estimates below measure true Skylake `x86_64` codegen directly.

### Live Execution Throughput & Median Latency

| Workload | Unit | **al** | **C** | **Rust** | **Zig** | `al` vs C |
|---|---|---:|---:|---:|---:|---:|
| `JSON_SIMD` | MiB/s | 1778.5 (10.98 ms) | 811.0 (24.08 ms) | 806.0 (24.23 ms) | 821.1 (23.79 ms) | **2.19×** |
| `CHACHA20` | MiB/s | 933.3 (16.74 ms) | 502.7 (31.08 ms) | 548.9 (28.46 ms) | 386.6 (40.42 ms) | **1.86×** |
| `SHA512` | MiB/s | 598.8 (13.05 ms) | 385.8 (20.25 ms) | 409.5 (19.08 ms) | 433.3 (18.03 ms) | **1.55×** |
| `UTF8` | MiB/s | 4135.4 (4.72 ms) | 1840.8 (10.61 ms) | 1326.3 (14.73 ms) | 1714.3 (11.39 ms) | **2.25×** |
| `DOT_F32` | MiB/s | 52159.8 (7.49 ms) | 21235.4 (18.39 ms) | 38887.7 (10.04 ms) | 52616.5 (7.42 ms) | **2.46×** |
| `BSEARCH` | Mq/s | 24.7 (40.44 ms) | 24.6 (40.68 ms) | 24.6 (40.63 ms) | 24.7 (40.43 ms) | **1.01×** |
| `SUM_COMPUTE` | Mop/s | 652.0 (7.67 ms) | 653.2 (7.66 ms) | 649.0 (7.70 ms) | 654.2 (7.64 ms) | **1.00×** |

### Static `x86_64` Codegen (`llvm-objdump` Insns & `llvm-mca -mcpu=skylake` IPC)

| Workload | **al** (insns / Skylake IPC) | **C** (insns / Skylake IPC) | **Rust** (insns / Skylake IPC) | **Zig** (insns / Skylake IPC) |
|---|---:|---:|---:|---:|
| `JSON_SIMD` | 350 / 5.16 | 213 / 4.34 | 171 / 4.55 | 165 / 4.47 |
| `CHACHA20` | 383 / 2.65 | 303 / 4.13 | 314 / 4.34 | 129 / 4.52 |
| `SHA512` | 2398 / 4.05 | 393 / 3.91 | 347 / 4.32 | 2556 / 2.98 |
| `UTF8` | 253 / 5.10 | 142 / 3.75 | 60 / 3.21 | 163 / 4.34 |
| `DOT_F32` | 107 / 3.35 | 109 / 3.92 | 115 / 3.11 | 103 / 3.30 |
| `BSEARCH` | 140 / 4.55 | 144 / 4.43 | 149 / 4.52 | 124 / 5.02 |
| `SUM_COMPUTE` | 80 / 1.20 | 85 / 1.25 | 86 / 1.29 | 86 / 1.25 |
