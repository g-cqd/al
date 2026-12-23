# `al` Benchmarks & Cross-Language Comparison

All benchmarks in `al` are reproducible from source, driven by `al`'s pure-`al` scientific benchmarking tool **`al-bench`** (`std/bench/cli.al`), bundled in GitHub Actions CI ([`.github/workflows/benchmarks.yml`](../.github/workflows/benchmarks.yml) and [`.github/workflows/ci.yml`](../.github/workflows/ci.yml)), and enforce **100% bit-for-bit output checksum parity** across every compared language.

---

## 1. Real-World Systems Workloads (`al` vs C, C++, Rust, Go, Zig, Swift)

Source: [`Benchmarks/cross_lang/`](../Benchmarks/cross_lang/) (`bench.al`, `bench.c`, `bench.cpp`, `bench.rs`, `bench.go`, `bench.zig`, `bench.swift`, plus optional `bench.blood`, orchestrated by `run_cross_lang.py` + `al-bench cmd`). For the dedicated head-to-head benchmark and architectural comparison against `anomalyco/blood v0.0.19` (runtime, 270-LOC dev loop, 101-file workspace scaling, and Phase 30 adoption plan), see [Study 35](research/35-al-vs-blood-benchmark-and-architecture.md).

Every language runs the exact same algorithm on the exact same in-memory dataset (SplitMix64 seed `0x123456789ABCDEF0`), with 1 warmup pass + 7 timed passes, per-iteration anti-LICM salt, and strict 64-bit checksum parity across all languages. `bench.al` is a `proven mod` using 100% safe `Span<T>` loops (`al lint`: 0 violations, `al verify --auto`: 0 errors).

### Per-Workload Kernel Throughput — Apple M2 Pro (macOS 27.2, `arm64`, all 7 compilers local, `--require-all`)

| Real-World Workload | `al` (`-O3`, `proven mod`, `7eb612bd`) | C (`clang -O3`) | C++ (`clang++ -O3`) | Rust (`rustc -O3`) | Go (`1.27.3`) | Zig (`0.17.1 -OReleaseFast`) | Swift (`6.4 -O -wmo`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB, 524k lines + 5xx scan) | **22.53 ms** (1.49 GB/s) | 22.16 ms (1.51 GB/s) | 19.65 ms (1.71 GB/s) | 19.53 ms (1.72 GB/s) | 23.73 ms (1.41 GB/s) | 23.07 ms (1.45 GB/s) | 19.63 ms (1.71 GB/s) |
| **JSON Structural Scan** (16 MiB stateful classifier) | **16.46 ms** (1,019.3 MB/s) | 17.16 ms (978.0 MB/s) | 16.99 ms (987.7 MB/s) | 16.29 ms (1,030.1 MB/s) | 27.13 ms (618.4 MB/s) | 17.00 ms (986.6 MB/s) | 14.52 ms (1,155.5 MB/s) |
| **Streaming FNV-1a Digest** (32 MiB content hash) | **38.77 ms** (0.87 GB/s) | 39.06 ms (0.86 GB/s) | 38.83 ms (0.86 GB/s) | 38.90 ms (0.86 GB/s) | 38.83 ms (0.86 GB/s) | 39.00 ms (0.86 GB/s) | 38.87 ms (0.86 GB/s) |
| **Time-Series Binary Search** (2M queries / 262k timestamps) | **107.04 ms** (18.7 Mq/s) | 98.20 ms (20.4 Mq/s) | 97.07 ms (20.6 Mq/s) | 105.14 ms (19.0 Mq/s) | 229.44 ms (8.7 Mq/s) | 96.09 ms (20.8 Mq/s) | 98.06 ms (20.4 Mq/s) |

### End-to-End Execution & Peak RSS (`al-bench cmd`, Paired SplitMix64 Bootstrap 95% CI)

Measured by `./build/al-bench cmd --warmup 1 --rounds 3` pairing each compiled binary directly against `al` (32 MiB log buffer + 16 MiB JSON buffer + 262k timestamps + 2M queries, 1 warmup + 7 iterations per process):

| Language | Wall Median ± MoE95 | 95% Bootstrap CI (ms) | Peak RSS | Ratio vs `al` (95% CI) |
| --- | ---: | ---: | ---: | ---: |
| **`al`** (`proven mod`, `-O3`, 14/14 SOTA waves) | **1,490.2 ± 5.3 ms** | [1,482.8, 1,493.3] | **67.0 MiB** | **1.00x** (baseline) |
| C (`clang -O3 -mcpu=native`) | 1,430.7 ± 5.5 ms | [1,421.4, 1,432.5] | 67.0 MiB | 0.96x [0.94, 0.96] |
| C++ (`clang++ -std=c++20 -O3`) | 1,411.3 ± 8.2 ms | [1,398.3, 1,414.7] | 67.0 MiB | 0.93x [0.92, 0.95] |
| Zig (`0.17.1 -OReleaseFast -mcpu=native`) | 1,421.5 ± 30.1 ms | [1,407.5, 1,467.6] | 67.1 MiB | 0.96x [0.95, 0.97] |
| Swift (`6.4 -O -wmo`) | 1,454.6 ± 6.8 ms | [1,445.5, 1,459.2] | 70.9 MiB | 0.98x [0.98, 1.00] |
| Rust (`rustc 1.99.1 -O3 native`) | 1,459.6 ± 4.7 ms | [1,454.1, 1,463.5] | 67.2 MiB | 0.98x [0.97, 0.99] |
| Go (`1.27.3`) | 2,549.7 ± 5.3 ms | [2,543.0, 2,553.6] | 70.3 MiB | 1.72x [1.70, 1.72] |

- **Bit-exact parity verified across all 7 languages:**
  `LOG=0x000000009244dd24` · `JSON=0x0000000004000064` · `HASH=0xa7d24ddc625c9644` · `TS=0xc511d8ee0b3c9a3c`
- **Toolchains measured locally (`--require-all`):** `al` pure-`al` Stage-2 (`7eb612bd`, `-O3`, LLVM 23 C-API, all 14/14 SOTA/PCO waves active), Apple Clang `21.0.0`, `rustc 1.99.1`, `go 1.27.3`, `zig 0.17.1`, Apple Swift `6.4`.

### Key Takeaways (`al` vs. All 6 Systems Compilers)

- **Fastest of all 7 languages on Streaming FNV-1a (`38.77 ms`, `0.87 GB/s`)** and **beats C, C++, Zig, and Go on JSON Structural Scan (`16.46 ms`, `1,019.3 MB/s`)**.
- **Beats Zig `0.17.1` (`-OReleaseFast`, unchecked!) on 3 of 4 workloads** (`LOG` `22.53` vs `23.07 ms`, `JSON` `16.46` vs `17.00 ms`, `HASH` `38.77` vs `39.00 ms`) with matching memory footprint (`67.0 MiB` vs `67.1 MiB` RSS).
- **End-to-end within `2%` of Rust & Swift (`0.98x`), `4%` of C & Zig (`0.96x`), and `1.72x` faster than Go**, while shrinking `build/al-bench` `__text` by **`-50.1%`** (`122,976 B → 61,328 B` under `--lto=thin`).

---

## 2. Explicit Hardware SIMD, Constant-Time Crypto & Data Structures

Measured on Apple Silicon (`-O3`, median across repeated runs via `./Benchmarks/run_benchmarks.sh` and `scripts/bench_runtime.sh`):

| Workload | `al` | C (`clang -O3 -mcpu=native`) | Rust (`rustc -O3 -C target-cpu=native`) |
| --- | ---: | ---: | ---: |
| `find_byte` SIMD scan (16 MiB x 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB x 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| `SHA256.hashSimd` / `ChaCha20.xorStreamSimd` | **1.97 GB/s** / **1.88 GB/s** | — | — |
| `JsonBitmaskScanner.scanBitmask64` (16 MiB escaped JSON, `9af9f439`) | **4.28 ms / 3.9 GB/s** (NEON `tbl`+`PMULL`+carry-add) | 17.50 ms (**`4.09×` faster**) | Blood `v0.0.19`: 15.65 ms (**`3.66×` faster**) |
| `iq4_xs_tbl_sdot_matvec` (256×1024, `proven mod`, `6978385d`) | **13.17 μs** (`tbl.16b` + `sdot.4s` + `fcvtl`, 0 inner traps) | 85.81 μs (**`6.52×` faster**) | Swift 6.4: 83.38 μs (**`6.33×` faster**) |
| `q4_q8_tbl_sdot_matvec` (256×1024, `proven mod`, `6978385d`) | **11.27 μs** (`fcvtl` + `24 tbl` + `24 sdot`) | 27.60 μs (**`2.45×` faster**) | Swift 6.4: 26.30 μs (**`2.33×` faster**) |
| `q8_q8_sdot_matvec` (256×1024, `proven mod`, `6978385d`) | **6.98 μs** (**`19.96×` faster than C FP32**) | 7.45 μs (**`1.07×` faster**) | Swift 6.4: 7.53 μs (**`1.08×` faster**) |
| `quant_q4_transformer_tok` / `kivi4_kv_dot` (`24/24` vs Swift) | **16.73 μs/tok** / **2.15 μs** (`23/24` vs C) | `1.99×` / `1.74×` faster | Swift 6.4: `2.38×` / `1.81×` faster |
| `Deque<u64>` push + pop | **1,889 M ops/s** | — | — |
| `VerifiedView` O(1) `readU64` (`proven`) | **603 M ops/s** | — | — |
| `BitSet256` insert/remove + `popcnt`/`ctz` | **557 M ops/s** | — | — |
| 4-ary `MinHeap` insert + `popMin` | **532 M ops/s** | — | — |
| `SwissTable Dictionary` lookup | **165.8 M ops/s** | — | — |
| 128 B `BTreeMap` lookup (1,024 keys) | **56.3 M ops/s** | — | — |

---

## 3. Formal Proof Verifier: Pure-`al` 10 GiB Streaming LRAT+RAT vs. Official C `lrat-check`

Measured live on Apple M2 Pro (macOS 27.2, `arm64`, `fee1b106`) via `AL_BIN=build/al bash scripts/bench_proof_checkers.sh`, comparing `al`'s `proven mod` streaming General LRAT + Extended-Resolution RAT verifier (`std/formal/lrat_stream{,_io,_rat}.al`, `-O3`) directly against official C [`marijnheule/lrat-check`](https://github.com/marijnheule/drat-trim) on real Kissat 4.0.5 proofs and heavy streaming compaction:

| SAT Competition / Stress Proof | Proof Size | Steps (RAT) | Official C `lrat-check` | `al` `LratStreamChecker` (`-O3`, `proven mod`) | Speedup vs. C | `al` Throughput |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `php_9_8_DEFAULT` (Kissat full inprocessing + ER) | 1.70 MB | 9,707 (160 RAT) | 43.1 ms | **11.2 ms** | **3.85x faster** | **151.6 MB/s** |
| `php_9_8_RUP` (pure RUP, 1.51M words) | 5.35 MB | 38,647 (0 RAT) | 130.0 ms | **30.7 ms** | **4.23x faster** | **174.0 MB/s** |
| `clique_K8_DEFAULT` (Kissat full + ER) | 440 KB | 2,720 (126 RAT) | 15.0 ms | **5.2 ms** | **2.87x faster** | **82.5 MB/s** |
| `php_8_7_DEFAULT` (Kissat full + ER) | 441 KB | 2,720 (126 RAT) | 15.0 ms | **5.3 ms** | **2.84x faster** | **81.3 MB/s** |
| `tseitin_7x6_DEFAULT` | 142 KB | 2,459 (0 RAT) | 8.2 ms | **2.9 ms** | **2.79x faster** | **47.3 MB/s** |
| **101.7 MB Streaming Compaction** (`2.2M` derive+delete) | **101.7 MB** | **2,200,000** | 11.92 s (8.5 MB/s) | **0.32 s** *(10 GiB proj: `32.1 s`)* | **37.32x faster** | **318.6 MB/s** |

Every benchmark above is verified bit-for-bit against official `lrat-check` and accompanied by the **5-oracle external differential suite** (`scripts/test_proof_differential.sh`, **`25/25` PASS**, `126+` checks, `0` soundness bugs across `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19`, where `al`'s `LivenessChecker` matches `TLC 2.19` `12/12` in `2.8–6.6 ms` vs. `~605 ms` and scales to `10,000` states / `20,000` edges in `116.6 ms`).

---

## 4. Reproducing Locally with `al-bench` & In CI

```sh
# 1. Build standalone al-bench (~215 ms)
./build/al build --auto -O3 -o build/al-bench std/bench/cli.al

# 2. Run al-bench hardware-counter showcase (IPC, instr/op, allocs, Apple Silicon energy)
./build/al-bench self --rounds 11 --min-ms 20 --md

# 3. Run cross-language real-world suite via al-bench cmd (al, C, C++, Rust, Go, Zig, Swift)
python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin build/al --al-bench build/al-bench --al-bench-rounds 3

# 4. Run explicit NEON SIMD & constant-time crypto benchmark harness
bash Benchmarks/run_benchmarks.sh

# 5. Run heavy-proof LRAT+RAT benchmark vs official C lrat-check & 5-oracle differential suite
AL_BIN=build/al bash scripts/bench_proof_checkers.sh
bash scripts/test_proof_differential.sh build/al
```

See [`std/bench/README.md`](../std/bench/README.md) for `al-bench`'s `cmd`, `http`, `compare`, and allocation-interposer workflows.
