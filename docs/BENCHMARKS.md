# `al` Benchmarks & Cross-Language Comparison

All benchmarks in `al` are reproducible from source, driven by `al`'s pure-`al` scientific benchmarking tool **`al-bench`** (`std/bench/cli.al`), bundled in GitHub Actions CI ([`.github/workflows/benchmarks.yml`](../.github/workflows/benchmarks.yml) and [`.github/workflows/ci.yml`](../.github/workflows/ci.yml)), and enforce **100% bit-for-bit output checksum parity** across every compared language.

---

## 1. Real-World Systems Workloads (`al` vs C, C++, Rust, Go, Zig, Swift)

Source: [`Benchmarks/cross_lang/`](../Benchmarks/cross_lang/) (`bench.al`, `bench.c`, `bench.cpp`, `bench.rs`, `bench.go`, `bench.zig`, `bench.swift`, orchestrated by `run_cross_lang.py` + `al-bench cmd`).

Every language runs the exact same algorithm on the exact same in-memory dataset (SplitMix64 seed `0x123456789ABCDEF0`), with 1 warmup pass + 7 timed passes, per-iteration anti-LICM salt, and strict 64-bit checksum parity across all languages. `bench.al` is a `proven mod` using 100% safe `Span<T>` loops (`al lint`: 0 violations, `al verify --auto`: 0 errors).

### Per-Workload Kernel Throughput — Apple M2 Pro (macOS 27.2, `arm64`)

| Real-World Workload | `al` (`-O3`, `proven mod`) | C (`clang -O3`) | C++ (`clang++ -O3`) | Rust (`rustc -O3`) | Go (`1.27.3`) | Swift (`6.4 -O -wmo`) | Zig (`-OReleaseFast`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB, 524k lines + 5xx scan) | **23.04 ms** (1.46 GB/s) | 22.87 ms (1.47 GB/s) | 19.97 ms (1.68 GB/s) | 19.94 ms (1.68 GB/s) | 23.70 ms (1.42 GB/s) | 20.19 ms (1.66 GB/s) | Run in CI (`benchmarks.yml`) |
| **JSON Structural Scan** (16 MiB stateful classifier) | **16.81 ms** (998.1 MB/s) | 17.56 ms (955.3 MB/s) | 17.07 ms (982.8 MB/s) | 16.27 ms (1,031.5 MB/s) | 28.07 ms (597.6 MB/s) | 14.75 ms (1,137.3 MB/s) | Run in CI (`benchmarks.yml`) |
| **Streaming FNV-1a Digest** (32 MiB content hash) | **40.02 ms** (0.84 GB/s) | 39.61 ms (0.85 GB/s) | 39.38 ms (0.85 GB/s) | 40.28 ms (0.83 GB/s) | 39.95 ms (0.84 GB/s) | 39.87 ms (0.84 GB/s) | Run in CI (`benchmarks.yml`) |
| **Time-Series Binary Search** (2M queries / 262k timestamps) | **106.84 ms** (18.7 Mq/s) | 97.63 ms (20.5 Mq/s) | 97.93 ms (20.4 Mq/s) | 106.16 ms (18.8 Mq/s) | 232.68 ms (8.6 Mq/s) | 98.65 ms (20.3 Mq/s) | Run in CI (`benchmarks.yml`) |

### End-to-End Execution & Peak RSS (`al-bench cmd`, Paired SplitMix64 Bootstrap 95% CI)

Measured by `./build/al-bench cmd --warmup 1 --rounds 3` pairing each compiled binary directly against `al` (32 MiB log buffer + 16 MiB JSON buffer + 262k timestamps + 2M queries, 1 warmup + 7 iterations per process):

| Language | Wall Median ± MoE95 | 95% Bootstrap CI (ms) | Peak RSS | Ratio vs `al` (95% CI) |
| --- | ---: | ---: | ---: | ---: |
| **`al`** (`proven mod`, `-O3`) | **1,515.9 ± 15.3 ms** | [1,505.2, 1,535.7] | **67.0 MiB** | **1.00x** (baseline) |
| C (`clang -O3 -mcpu=native`) | 1,401.0 ± 16.2 ms | [1,393.5, 1,425.8] | 67.0 MiB | 0.97x [0.96, 0.98] |
| C++ (`clang++ -std=c++20 -O3`) | 1,441.3 ± 30.1 ms | [1,390.5, 1,450.5] | 67.0 MiB | 0.92x [0.91, 0.94] |
| Rust (`rustc -O3 native`) | 1,500.2 ± 16.9 ms | [1,476.2, 1,510.1] | 67.2 MiB | 0.99x [0.99, 1.01] |
| Swift (`6.4 -O -wmo`) | 1,488.1 ± 5.8 ms | [1,483.7, 1,495.3] | 70.9 MiB | 0.98x [0.98, 0.98] |
| Go (`1.27.3`) | 2,632.2 ± 4.8 ms | [2,627.6, 2,637.1] | 70.2 MiB | 1.70x [1.68, 1.72] |
| Zig (`-OReleaseFast`) | Run in CI (`benchmarks.yml`) | — | — | Run in CI |

- **Bit-exact parity verified across all executed languages:**
  `LOG=0x000000009244dd24` · `JSON=0x0000000004000064` · `HASH=0xa7d24ddc625c9644` · `TS=0xc511d8ee0b3c9a3c`
- **Toolchains measured locally:** `al` pure-`al` Stage-2 (`-O3`, LLVM 23 C-API, compiled in `~97 ms`), Apple Clang `21.0.0`, `rustc 1.100.1`, `go 1.27.3`, Apple Swift `6.4`. Zig (`bench.zig`) is executed on every `Benchmarks` CI run on both macOS ARM64 (`--require-all`) and Linux x86-64.

---

## 2. Explicit Hardware SIMD, Constant-Time Crypto & Data Structures

Measured on Apple Silicon (`-O3`, median across repeated runs via `./Benchmarks/run_benchmarks.sh` and `scripts/bench_runtime.sh`):

| Workload | `al` | C (`clang -O3 -mcpu=native`) | Rust (`rustc -O3 -C target-cpu=native`) |
| --- | ---: | ---: | ---: |
| `find_byte` SIMD scan (16 MiB x 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB x 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| `SHA256.hashSimd` / `ChaCha20.xorStreamSimd` | **1.97 GB/s** / **1.88 GB/s** | — | — |
| `Deque<u64>` push + pop | **1,889 M ops/s** | — | — |
| `VerifiedView` O(1) `readU64` (`proven`) | **603 M ops/s** | — | — |
| `BitSet256` insert/remove + `popcnt`/`ctz` | **557 M ops/s** | — | — |
| 4-ary `MinHeap` insert + `popMin` | **532 M ops/s** | — | — |
| `SwissTable Dictionary` lookup | **165.8 M ops/s** | — | — |
| 128 B `BTreeMap` lookup (1,024 keys) | **56.3 M ops/s** | — | — |

---

## 3. Reproducing Locally with `al-bench` & In CI

```sh
# 1. Build standalone al-bench (~215 ms)
./build/al build --auto -O3 -o build/al-bench std/bench/cli.al

# 2. Run al-bench hardware-counter showcase (IPC, instr/op, allocs, Apple Silicon energy)
./build/al-bench self --rounds 11 --min-ms 20 --md

# 3. Run cross-language real-world suite via al-bench cmd (al, C, C++, Rust, Go, Zig, Swift)
python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin build/al --al-bench build/al-bench --al-bench-rounds 3

# 4. Run explicit NEON SIMD & constant-time crypto benchmark harness
bash Benchmarks/run_benchmarks.sh
```

See [`std/bench/README.md`](../std/bench/README.md) for `al-bench`'s `cmd`, `http`, `compare`, and allocation-interposer workflows.
