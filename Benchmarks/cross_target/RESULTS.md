# Cross-Target Benchmarks: `wasm32` (SIMD128 / V8) & `x86_64` (AVX2 / `x86-64-v3`)

- **Host:** `Darwin arm64`
- **WASM32 Runtime:** `Node.js v26.12.1 (V8)`
- **x86_64 Execution Mode:** macOS Apple Silicon Rosetta 2 (`arch -x86_64`) + Skylake `llvm-mca` Static
- **Checksum Verification:** **100% EXACT BIT-FOR-BIT PARITY** across all languages on all 7 workloads.

## 1. WebAssembly SIMD128 (`wasm32`) — Live Node.js V8 Execution

### `.wasm` Binary Size

| Language | Build Flags | `.wasm` Size (bytes) |
|---|---|---:|
| **al** | `--target wasm32 -O3` | `18,385` |
| **C** | `--target=wasm32 -O3 -msimd128` | `6,722` |
| **Rust** | `--target wasm32-wasip1 -O3 +simd128` | `186,178` |
| **Zig** | `-target wasm32-freestanding -O ReleaseFast +simd128` | `88,230` |

### Throughput & Median Latency (higher rate = faster)

| Workload | Unit | **al** | **C** | **Rust** | **Zig** | `al` vs C |
|---|---|---:|---:|---:|---:|---:|
| `JSON_SIMD` | MiB/s | 1247.4 (9.39 ms) | 516.8 (22.68 ms) | 555.2 (21.11 ms) | 503.6 (23.27 ms) | **2.41×** |
| `CHACHA20` | MiB/s | 1209.5 (7.75 ms) | 647.1 (14.49 ms) | 654.8 (14.32 ms) | 407.1 (23.03 ms) | **1.87×** |
| `SHA512` | MiB/s | 545.8 (8.59 ms) | 315.7 (14.85 ms) | 298.7 (15.69 ms) | 280.6 (16.70 ms) | **1.73×** |
| `UTF8` | MiB/s | 5384.2 (2.18 ms) | 1284.8 (9.12 ms) | 1379.2 (8.50 ms) | 1170.2 (10.01 ms) | **4.19×** |
| `DOT_F32` | MiB/s | 83970.2 (2.79 ms) | 82678.0 (2.83 ms) | 85021.2 (2.76 ms) | 82706.0 (2.83 ms) | **1.02×** |
| `BSEARCH` | Mq/s | 113.1 (5.30 ms) | 109.5 (5.48 ms) | 113.0 (5.31 ms) | 109.7 (5.47 ms) | **1.03×** |
| `SUM_COMPUTE` | Mop/s | 474.1 (6.33 ms) | 480.7 (6.24 ms) | 489.9 (6.12 ms) | 481.1 (6.24 ms) | **0.99×** |

## 2. `x86_64` (`x86-64-v3` + `PCLMUL` + `AES`) — macOS Apple Silicon Rosetta 2 (`arch -x86_64`) + Skylake `llvm-mca` Static

> **Note on macOS ARM64 hosts:** Live execution runs under Apple Rosetta 2 (`arch -x86_64`, which translates x86-64 AVX2/SSE to ARM64 NEON); native hardware `x86_64` numbers are produced automatically by `.github/workflows/benchmarks-x86_64.yml` on `ubuntu-24.04`. Static `llvm-objdump` instruction counts and `llvm-mca -mcpu=skylake` IPC estimates below measure true Skylake `x86_64` codegen directly.

### Live Execution Throughput & Median Latency

| Workload | Unit | **al** | **C** | **Rust** | **Zig** | `al` vs C |
|---|---|---:|---:|---:|---:|---:|
| `JSON_SIMD` | MiB/s | 1777.7 (10.99 ms) | 821.6 (23.77 ms) | 818.4 (23.86 ms) | 828.8 (23.57 ms) | **2.16×** |
| `CHACHA20` | MiB/s | 938.4 (16.65 ms) | 503.1 (31.05 ms) | 546.9 (28.57 ms) | 386.6 (40.42 ms) | **1.87×** |
| `SHA512` | MiB/s | 595.0 (13.13 ms) | 384.6 (20.32 ms) | 410.7 (19.02 ms) | 431.8 (18.09 ms) | **1.55×** |
| `UTF8` | MiB/s | 4182.3 (4.67 ms) | 1840.0 (10.62 ms) | 1332.3 (14.66 ms) | 1714.8 (11.39 ms) | **2.27×** |
| `DOT_F32` | MiB/s | 52145.9 (7.49 ms) | 21328.2 (18.32 ms) | 38935.2 (10.03 ms) | 52559.9 (7.43 ms) | **2.44×** |
| `BSEARCH` | Mq/s | 24.7 (40.44 ms) | 24.5 (40.84 ms) | 24.6 (40.64 ms) | 24.9 (40.19 ms) | **1.01×** |
| `SUM_COMPUTE` | Mop/s | 648.6 (7.71 ms) | 651.5 (7.67 ms) | 653.0 (7.66 ms) | 665.8 (7.51 ms) | **1.00×** |

### Static `x86_64` Codegen (`llvm-objdump` Insns & `llvm-mca -mcpu=skylake` IPC)

| Workload | **al** (insns / Skylake IPC) | **C** (insns / Skylake IPC) | **Rust** (insns / Skylake IPC) | **Zig** (insns / Skylake IPC) |
|---|---:|---:|---:|---:|
| `JSON_SIMD` | 350 / 5.16 | 213 / 4.34 | 171 / 4.55 | 165 / 4.47 |
| `CHACHA20` | 383 / 2.65 | 303 / 4.13 | 314 / 4.34 | 129 / 4.52 |
| `SHA512` | 2399 / 4.05 | 393 / 3.91 | 347 / 4.32 | 2556 / 2.98 |
| `UTF8` | 253 / 5.10 | 142 / 3.75 | 60 / 3.21 | 163 / 4.34 |
| `DOT_F32` | 107 / 3.52 | 109 / 3.92 | 115 / 3.11 | 103 / 3.30 |
| `BSEARCH` | 140 / 4.55 | 144 / 4.43 | 149 / 4.52 | 124 / 5.02 |
| `SUM_COMPUTE` | 80 / 1.20 | 85 / 1.25 | 86 / 1.29 | 86 / 1.25 |
