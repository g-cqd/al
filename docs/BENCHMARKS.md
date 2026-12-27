# `al` Benchmarks & Cross-Language Comparison

All benchmarks in `al` are reproducible from source, driven by `al`'s benchmarking tool **`al-bench`** (`std/bench/cli.al`), bundled in GitHub Actions CI ([`.github/workflows/benchmarks.yml`](../.github/workflows/benchmarks.yml) and [`.github/workflows/ci.yml`](../.github/workflows/ci.yml)), and enforce **100% bit-for-bit output checksum parity** across every compared language.

**Latest Live Refresh:** Wave 52 (`4345beae`, `al 0.52.0`, Apple M2 Pro 10-core / 16 GiB RAM, macOS 27.2 `arm64`, Apple `clang`/`clang++` `21.0.0`, `rustc 1.100.1`, `go 1.27.3`, `zig 0.17.1`, `Swift 6.4.4`, `blood 0.0.23`, `Node.js v26.12.1`).

---

## 1. Compiler, Verification, Cache & Zero-LLVM `--fast` Timings (`4345beae`)

Measured live on Apple M2 Pro (macOS 27.2 `arm64`, median of 7–11 runs; internal compiler time shown alongside process wall time):

| Operation | Scope | Internal Time | Process Wall | Notes |
| --- | --- | ---: | ---: | --- |
| **`al check --auto`** (default `--target all`) | `281` compiler files (`7,171` funs, `33,902` calls) | **78.61 ms** | 85.95 ms | Single-pass TypeChef multi-target check, `0` errors |
| **`al verify --auto`** (default `--target all`) | `281` compiler files (**`466` RUP proofs**) | **94.99 ms** | 100.10 ms | Full SAT/RUP + bounds + CT + capabilities, `0` errors |
| **`al lint`** (`ruleMask = 8191`, 13 rules) | `995` repo files (`compiler` + `std` + `examples` + `al_tests`) | **81.40 ms** | 87.35 ms | Native parallel directory walk, `0` violations |
| **`al build --cache` no-op rebuild** (`-O2` / `-O0`) | `281 / 281` compiler shards cached | **1.68 ms** / **2.55 ms** | — | Merkle content-hash early-cutoff |
| **`al build --cache` 1-line edit** (`comment` / `body -O0` / `body -O2`) | `281` compiler files (`281/281` or `280/281` cached) | **112.2 ms** / **218.7 ms** / **251.5 ms** | — | `scripts/bench_compiler.sh` isolated copy |
| **`al build --fast`** (ARM64 TPDE dev backend) | Single-pass native Mach-O executable (`-O0`) | **38.26 ms** | 42.45 ms | Zero LLVM invoke on dev loop |
| **`al build --fast --target wasm32`** | Zero-LLVM TPDE WebAssembly module (`104 B`) | **0.22 ms** | 3.47 ms | Freestanding core `.wasm` |
| **`al build --fast --target wasm32-component`** | Zero-LLVM TPDE WASI Preview 2 component (`198 B`) | **0.23 ms** | 3.43 ms | Native `@export("wit")` Component Model |
| **`al pipeline ci`** (warm SHA-256 step hit) | Declarative DAG pipeline (`al.toml`, `cache = true`) | **0.07 ms** | 3.15 ms | Content-addressed step cache |
| **Cold self-compile** (`-O0` / `-O3`) | `281` compiler files (`compiler/driver/al_cli.al`) | **2.11 s** / **10.10 s** | — | Full LLVM 22 native codegen |

---

## 2. Real-World Systems Workloads (`al` vs C, C++, Rust, Go, Zig, Swift, Blood)

Source: [`Benchmarks/cross_lang/`](../Benchmarks/cross_lang/) (`bench.al`, `bench.c`, `bench.cpp`, `bench.rs`, `bench.go`, `bench.zig`, `bench.swift`, `bench.blood`, orchestrated by `run_cross_lang.py` + `al-bench cmd`).

Every language runs the exact same algorithm on the exact same in-memory dataset (SplitMix64 seed `0x123456789ABCDEF0`), with 1 warmup pass + 7 timed passes, per-iteration anti-LICM salt, and strict 64-bit checksum parity across all 8 languages. `bench.al` is a `proven mod` using safe `Span<T>` loops (`al lint`: 0 violations, `al verify --auto`: 0 errors).

### Per-Workload Kernel Throughput — Apple M2 Pro (macOS 27.2 `arm64`, Wave 52 `4345beae`, 8 languages bit-exact parity)

| Real-World Workload | `al` (`-O3`, `proven mod`) | C (`clang 21 -O3`) | C++ (`clang++ 21 -O3`) | Rust (`1.100.1 -O3`) | Go (`1.27.3`) | Zig (`0.17.1 ReleaseFast`) | Swift (`6.4.4 -O -wmo`) | Blood (`0.0.23 --opt 3`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **HTTP Log Triage** (32 MiB, 524k lines + 5xx scan) | **22.30 ms** (1.50 GB/s) | 22.89 ms | 20.26 ms | 19.56 ms | 23.79 ms | 23.10 ms | 19.61 ms | 21.23 ms |
| **JSON Structural Scan** (16 MiB stateful classifier) | **16.86 ms** *(SIMD `tbl+PMULL`: **4.70 ms** / **3.57 GB/s**)* | 17.96 ms | 17.38 ms | 16.21 ms | 27.17 ms | 17.14 ms | 15.02 ms | 15.51 ms |
| **Streaming FNV-1a Digest** (32 MiB content hash) | **38.90 ms** (0.86 GB/s, **#1**) | 39.03 ms | 39.08 ms | 40.44 ms | 39.71 ms | 39.56 ms | 40.67 ms | 39.39 ms |
| **Time-Series Binary Search** (2M queries / 262k timestamps) | **95.49 ms** (20.9 Mq/s, **#1**) | 95.76 ms | 99.21 ms | 106.66 ms | 232.75 ms | 97.49 ms | 99.54 ms | 108.29 ms |

### End-to-End Execution, Hardware Energy & Peak RSS (`al-bench cmd`, Apple M2 Pro, `4345beae`)

Measured via `al-bench cmd` (32 MiB log buffer + 16 MiB JSON buffer + 262k timestamps + 2M queries, 1 warmup + 7 iterations per process; hardware energy via non-root `RUSAGE_INFO_V6` `ri_energy_nj`):

| Language | Wall Median | Energy (mJ) | IPC | Peak RSS | Ratio vs `al` |
| --- | ---: | ---: | ---: | ---: | ---: |
| **`al`** (`proven mod`, `-O3`, `4345beae`) | **1,424.9 ms** | **3,398 mJ** | **1.92** | **67.0 MiB** | **1.00×** (baseline) |
| C++ (`clang++ 21 -std=c++20 -O3`) | 1,416.7 ms | 3,388 mJ | 1.89 | 67.0 MiB | 0.99× |
| C (`clang 21 -O3 -mcpu=native`) | 1,433.8 ms | 3,430 mJ | 1.81 | 67.0 MiB | 1.01× |
| Zig (`0.17.1 -OReleaseFast -mcpu=native`) | 1,441.6 ms | 3,364 mJ | 1.81 | 67.1 MiB | 1.01× |
| Swift (`6.4.4 -O -wmo`) | 1,476.3 ms | 3,666 mJ | 2.08 | 70.9 MiB | 1.04× |
| Rust (`rustc 1.100.1 -O3 native`) | 1,485.1 ms | 3,451 mJ | 1.85 | 67.2 MiB | 1.04× |
| Go (`1.27.3`) | 2,592.0 ms | 8,037 mJ | 1.27 | 70.3 MiB | 1.82× |

- **Bit-exact parity verified across all 8 languages:**
  `LOG=0x000000009244dd24` · `JSON=0x0000000004000064` · `HASH=0xa7d24ddc625c9644` · `TS=0xc511d8ee0b3c9a3c`
- **Verified-systems reference snapshot (`Benchmarks/verified_langs/`, pre-Wave-52 baseline vs Blood `v0.0.19` / C):** `al` recorded `112.40 ms` on `BSEARCH_CLAMP` (C `114.53`, Blood `120.82`), `24.54 ms` on `BARRETT_DIV9` (`0 udiv`; C `26.07`, Blood `26.97`), `0.09 ms` (`0.9 ns/proof`) on `DIFF_REPLAY` (Blood `0.35 ms`, `3.89×` faster), and `9.91 ms` on `LINCAP`, with `33.6 KiB` binary size vs Blood `181.4 KiB` (`5.4×` smaller). Rattle `.rt` ports live in `Benchmarks/cross_lang/bench.rt` and `Benchmarks/verified_langs/rattle/` (x86-64 Linux AVX2 only).

---

## 3. Explicit Hardware SIMD, Constant-Time Crypto, PQC NTT & Data Structures (`4345beae`)

Measured live on Apple M2 Pro (macOS 27.2 `arm64`, `-O3`, Wave 52 `4345beae`, with `effects constant_time` + inline ARMv8.4 `PSTATE.DIT` active on all crypto entrypoints):

### Live Wave 52 (`4345beae`) Cryptography, PQC & SIMD Scorecard

| Workload | `al` (`-O3`, `proven mod`, `4345beae`) | Notes |
| --- | ---: | --- |
| **`AES128GCM.seal`** (64 KiB / 1280 B MTU) | **3,048.0 MiB/s** (`3.20 GB/s`) / **610.9 ns** (`1,998.1 MiB/s`) | ARMv8 AES (`aese`/`aesmc`) + 4-way Karatsuba `PMULL` + `PSTATE.DIT` |
| **`ChaCha20.xorStreamSimd`** (64 KiB) | **2,360.0 MiB/s** (`2.47 GB/s`) | 9-block + 4-block NEON SOA + `PSTATE.DIT` (`2,162.6 MB/s` in `bench_runtime`) |
| **`SHA256.hashSimd`** (64 KiB) | **2,144.6 MiB/s** (`2.25 GB/s`) | ARMv8 SHA2 hardware intrinsics + `PSTATE.DIT` (`2,204.7 MB/s` in `bench_runtime`) |
| **`SHA512.hash`** (64 KiB) | **1,464.6 MiB/s** (`1.54 GB/s`) | ARMv8.2 hardware SHA-512 intrinsics + `PSTATE.DIT` |
| **`ChaCha20Poly1305.seal`** (1280 B MTU) | **1,532.4 ns** (`796.6 MiB/s`) | Fused NEON ChaCha20 + 4-way Poly1305, exact `msr DIT == 2`, `0` PLT calls |
| **`X25519.publicKey`** | **22.80 µs** | Constant-time Montgomery ladder (`proven mod`) |
| **`MLKEMNtt16.ntt` / `invNtt`** (FIPS 203) | **329.6 ns** (`3.03 Mpoly/s`) / **392.9 ns** (`2.55 Mpoly/s`) | Signed 16-bit NEON Montgomery NTT (`2.60×` / `2.10×` faster than `0.52` baseline) |
| **`MLDSARing.ntt` / `invNttToMont`** (FIPS 204) | **701.5 ns** (`1.43 Mpoly/s`) / **638.9 ns** (`1.57 Mpoly/s`) | 4-lane NEON Montgomery NTT (`invNttToMont` `2.09×` faster than `0.52` baseline) |
| **`ByteScan.findByte`** (16 MiB × 32) | **46.92 GB/s** | Explicit `Simd16<u8>` scan (vs Rust `iter().position`: `3.28 GB/s`) |
| **`JsonBitmaskScanner.scanBitmask64`** (16 MiB escaped JSON) | **4.70 ms** (**3.57 GB/s**) | NEON `tbl` + `PMULL` + carry-add structural bitmask (`3.82×` faster than scalar C `17.96 ms`) |
| **`Base64.encode` / `Base64.decode`** (`proven -O3`) | **5,882.0 MB/s** / **5,758.0 MB/s** | Zero-alloc SIMD RFC 4648 codec |
| **`JSONTape.parse`** (`proven -O3`) | **929.9 MB/s** | Zero-alloc Stage-1/Stage-2 fused tape parser |
| **`HTTP1.parse`** (`proven -O3`) | **9.48 M req/s** (`1,422.1 MB/s`) | Zero-alloc SIMD HTTP/1.1 request parser |
| **`Simd4<f32>` NEON FMA** (`-O3`) | **20.6 GFLOP/s** | Explicit hardware FMA |
| **`Deque<u64>`** push + pop | **1,821.8 M ops/s** | Ring-buffer double-ended queue |
| **`VerifiedView`** O(1) `readU64` (`proven`) | **611.1 M ops/s** | Bounds-proven zero-copy binary view |
| **`BitSet256`** insert/remove + `popcnt`/`ctz` | **552.4 M ops/s** | Hardware bit-manipulation instructions |
| **`4-ary MinHeap`** insert + `popMin` | **272.7 M ops/s** | Cache-friendly 4-ary heap |
| **`SwissTable Dictionary`** lookup | **161.4 M ops/s** | NEON control-byte group probe + SipHash |
| **`BTreeMap`** 128 B lookup (1,024 keys) | **55.7 M ops/s** | Apple Silicon 128 B cache-line nodes |
| **`TaskGroup`** 8×2M LCG (8 pthreads) | **2.62 ms** | Structured multi-worker thread fan-out |

### Quantized ML Kernel Reference Snapshot (Apple M2 Pro, `6978385d`, `proven mod`)

| Workload (`256×1024` matvec / transformer) | `al` (`proven mod`) | C (`clang -O3`) | Swift (`6.4 -O`) |
| --- | ---: | ---: | ---: |
| `iq4_xs_tbl_sdot_matvec` (`tbl.16b` + `sdot.4s` + `fcvtl`, 0 inner traps) | **13.17 µs** | 85.81 µs (**6.52× faster**) | 83.38 µs (**6.33× faster**) |
| `q4_q8_tbl_sdot_matvec` (`fcvtl` + `24 tbl` + `24 sdot`) | **11.27 µs** | 27.60 µs (**2.45× faster**) | 26.30 µs (**2.33× faster**) |
| `q8_q8_sdot_matvec` | **6.98 µs** | 7.45 µs (**1.07× faster**) | 7.53 µs (**1.08× faster**) |
| `quant_q4_transformer_tok` / `kivi4_kv_dot` | **16.73 µs/tok** / **2.15 µs** | `1.99×` / `1.74×` faster (`23/24`) | `2.38×` / `1.81×` faster (`24/24`) |

---

## 4. Cross-Target Benchmarks (`wasm32` SIMD128 / V8 & `x86_64` `x86-64-v3`)

Source: [`Benchmarks/cross_target/`](../Benchmarks/cross_target/) (`RESULTS.md` / `results.json`, `al 0.52.0` cross-target snapshot, 100% bit-for-bit checksum parity across `al`, C, Rust, and Zig on all 7 workloads).

### WebAssembly SIMD128 (`wasm32`, Node.js v26.12.1 V8 — `.wasm`: `al` `18,385 B` vs C `6,722 B`, Zig `88,230 B`, Rust `186,178 B`)

| Workload | Unit | `al` (`--target wasm32 -O3`) | C (`clang -O3 -msimd128`) | Rust (`wasm32-wasip1 -O3 +simd128`) | Zig (`ReleaseFast +simd128`) | `al` vs C |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `JSON_SIMD` | MiB/s | **1,247.4** (`9.39 ms`) | 516.8 (`22.68 ms`) | 555.2 (`21.11 ms`) | 503.6 (`23.27 ms`) | **2.41×** |
| `CHACHA20` | MiB/s | **1,209.5** (`7.75 ms`) | 647.1 (`14.49 ms`) | 654.8 (`14.32 ms`) | 407.1 (`23.03 ms`) | **1.87×** |
| `SHA512` | MiB/s | **545.8** (`8.59 ms`) | 315.7 (`14.85 ms`) | 298.7 (`15.69 ms`) | 280.6 (`16.70 ms`) | **1.73×** |
| `UTF8` | MiB/s | **5,384.2** (`2.18 ms`) | 1,284.8 (`9.12 ms`) | 1,379.2 (`8.50 ms`) | 1,170.2 (`10.01 ms`) | **4.19×** |
| `DOT_F32` | MiB/s | **83,970.2** (`2.79 ms`) | 82,678.0 (`2.83 ms`) | 85,021.2 (`2.76 ms`) | 82,706.0 (`2.83 ms`) | **1.02×** |
| `BSEARCH` | Mq/s | **113.1** (`5.30 ms`) | 109.5 (`5.48 ms`) | 113.0 (`5.31 ms`) | 109.7 (`5.47 ms`) | **1.03×** |
| `SUM_COMPUTE` | Mop/s | **474.1** (`6.33 ms`) | 480.7 (`6.24 ms`) | 489.9 (`6.12 ms`) | 481.1 (`6.24 ms`) | **0.99×** |

### `x86_64` (`x86-64-v3` + `PCLMUL` + `AES`, macOS Rosetta 2 + Static Skylake `llvm-mca`)

| Workload | Unit | `al` (Throughput / Skylake IPC) | C (Throughput / IPC) | Rust (Throughput / IPC) | Zig (Throughput / IPC) | `al` vs C |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `JSON_SIMD` | MiB/s | **1,777.7** / `5.16` | 821.6 / `4.34` | 818.4 / `4.55` | 828.8 / `4.47` | **2.16×** |
| `CHACHA20` | MiB/s | **938.4** / `2.65` | 503.1 / `4.13` | 546.9 / `4.34` | 386.6 / `4.52` | **1.87×** |
| `SHA512` | MiB/s | **595.0** / `4.05` | 384.6 / `3.91` | 410.7 / `4.32` | 431.8 / `2.98` | **1.55×** |
| `UTF8` | MiB/s | **4,182.3** / `5.10` | 1,840.0 / `3.75` | 1,332.3 / `3.21` | 1,714.8 / `4.34` | **2.27×** |
| `DOT_F32` | MiB/s | **52,145.9** / `3.52` | 21,328.2 / `3.92` | 38,935.2 / `3.11` | 52,559.9 / `3.30` | **2.44×** |
| `BSEARCH` | Mq/s | **24.7** / `4.55` | 24.5 / `4.43` | 24.6 / `4.52` | 24.9 / `5.02` | **1.01×** |
| `SUM_COMPUTE` | Mop/s | **648.6** / `1.20` | 651.5 / `1.25` | 653.0 / `1.29` | 665.8 / `1.25` | **1.00×** |

---

## 5. Formal Proof Verifier: `al` 10 GiB Streaming LRAT+RAT vs. Official C `lrat-check` (`4345beae`)

Measured live on Apple M2 Pro (macOS 27.2 `arm64`, Wave 52 `4345beae`) via `AL_BIN=al bash scripts/bench_proof_checkers.sh`, comparing `al`'s `proven mod` streaming General LRAT + Extended-Resolution RAT verifier (`std/formal/lrat_stream{,_io,_rat}.al`, `-O3`) directly against official C [`marijnheule/lrat-check`](https://github.com/marijnheule/drat-trim) on real Kissat 4.0.5 proofs and heavy streaming compaction:

| SAT Competition / Stress Proof | Proof Size | Steps (RAT) | Official C `lrat-check` | `al` `LratStreamChecker` (`-O3`, `proven mod`) | Speedup vs. C | `al` Throughput |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `php_9_8_DEFAULT` (Kissat full inprocessing + ER) | 1.70 MB | 9,707 (160 RAT) | 43.8 ms | **13.4 ms** | **3.27× faster** | **126.8 MB/s** |
| `php_9_8_RUP` (pure RUP, 1.51M words) | 5.35 MB | 38,647 (0 RAT) | 130.0 ms | **35.5 ms** | **3.66× faster** | **150.8 MB/s** |
| `clique_K8_DEFAULT` (Kissat full + ER) | 440 KB | 2,720 (126 RAT) | 15.7 ms | **6.3 ms** | **2.51× faster** | **68.6 MB/s** |
| `php_8_7_DEFAULT` (Kissat full + ER) | 441 KB | 2,720 (126 RAT) | 16.3 ms | **5.8 ms** | **2.81× faster** | **74.1 MB/s** |
| `tseitin_7x6_DEFAULT` | 142 KB | 2,459 (0 RAT) | 9.5 ms | **4.0 ms** | **2.36× faster** | **34.4 MB/s** |
| **101.7 MB Streaming Compaction** (`2.2M` derive+delete) | **101.7 MB** | **2,200,000** | 12.50 s (8.1 MB/s) | **0.47 s** *(10 GiB proj: `47.8 s`)* | **26.35× faster** | **214.4 MB/s** |

Every benchmark above is verified bit-for-bit against official `lrat-check` and accompanied by the **5-oracle external differential suite** (`scripts/test_proof_differential.sh`, **`25/25` PASS**, `126+` checks, `0` soundness bugs across `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19`).

---

## 6. Reproducing Locally with `al-bench` & In CI

```sh
# 1. Build standalone al-bench
al build --auto -O3 -o build/al-bench std/bench/cli.al

# 2. Run al-bench hardware-counter showcase (IPC, instr/op, allocs, Apple Silicon energy)
./build/al-bench self --rounds 11 --min-ms 20 --md

# 3. Run cross-language real-world suite (al, C, C++, Rust, Go, Zig, Swift, Blood)
python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin "$(command -v al)" --al-bench build/al-bench --al-bench-rounds 3

# 4. Run compiler speed & incremental cache scorecard
AL_BIN="$(command -v al)" bash scripts/bench_compiler.sh

# 5. Run heavy-proof LRAT+RAT benchmark vs official C lrat-check & 5-oracle differential suite
AL_BIN="$(command -v al)" bash scripts/bench_proof_checkers.sh
bash scripts/test_proof_differential.sh "$(command -v al)"
```

See [`std/bench/README.md`](../std/bench/README.md) for `al-bench`'s `cmd`, `http`, `compare`, and allocation-interposer workflows.
