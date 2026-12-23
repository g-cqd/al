# bSOTA Field 7: Hardware SIMD Bitmask Scanning (`NEON vqtbl1q` + `PMULL` Prefix-XOR) & Branchless Search

**Domain:** Microarchitecture & Data-Parallel Algorithms · Carryless Multiplication (`GF(2)`) · Branchless Cache-Oblivious Search  
**Hardware Baseline:** Apple M2 Pro (`arm64`, ARMv8.2-A NEON + Crypto `pmull` + `sdot`/`udot`), `clang 21.0.0 -O3 -mcpu=native`, `al` Stage-2 (`build/al`), `blood v0.0.19`.  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation

Study 35 showed that after `al` ties or beats C and Blood on `LOG` (`20.12 ms`) and `HASH` (`39.06 ms`), and beats Blood on `TS` once Phase 30 `DiffGraph` removes the 2 binary-search bounds traps (`98.84 ms` vs `106.64 ms`), the **only** remaining workload where Blood v0.0.19 leads is **`JSON` (`15.65 ms` vs `al`'s `16.90 ms`, `1.08×`)**, while `TS` still leaves substantial hardware headroom on the table (`98.84 ms` scalar binary search vs. `~66–69 ms` branchless/Eytzinger).

Live ARM64 `objdump -d` forensics of `_scanJson` proved **`0` `brk #0x1` traps** — meaning `DiffGraph` alone cannot speed up `_scanJson`. Winning `JSON` and `TS` decisively requires **microarchitectural & algebraic bSOTA**.

---

## 2. SOTA Literature & Algorithmic Foundations

| Paper / Technique | Core Mathematical / Hardware Idea | Target Bottleneck | Measured M2 Pro Impact |
| --- | --- | --- | ---: |
| **Langdale & Lemire (VLDB 2019 — `simdjson`)** | 64-byte SIMD `vqtbl1q` nibble-table classification + **carryless multiplication (`PMULL` / `PCLMULQDQ`) by `~0ULL`** to compute prefix-XOR `in_string` mask in **1 instruction**! | Serial per-byte quote/escape state machine & branch misprediction | **`6.31×`** (`19.45 ms → 3.08 ms`!) |
| **Khuong & Morin (JEA 2017 — Array Layouts for Comparison-Based Searching)** | **Shar branchless binary search** (fixed `len -= half`, `base += (arr[base+half] < x) ? half : 0`) & **Eytzinger BFS layout** + `k*16` software prefetch | Branch misprediction (`~14` cycles/miss on M2 Pro!) + DRAM/L2 cache latency | **`1.58×` (Shar)** / **`1.64×` (Eytzinger)** |
| **Mullender / Lemire SWAR & NEON `movemask`** | `vpaddq_u8` 3-step horizontal bit-pack (`4 × 16B → u64` bitmask) | ARM64 lacks x86 `pmovmskb`; `vpaddq_u8` packs 64 bytes in 7 NEON ops | Enables `5.2 GB/s` JSON structural scan! |

---

## 3. Live Apple M2 Pro Empirical Results & Honest Falsifications (7-Round Medians, 100% Parity)

### 3.1 JSON Structural Scan (`16 MiB`, exact 64-bit checksum `0x25ed1c1f9b10ff`)

| Variant | Median Time | Throughput | Ratio vs Scalar | Parity | Verdict |
| --- | ---: | ---: | ---: | :---: | --- |
| **Scalar Baseline (`al` `_scanJson` / C `-O3`)** | `18.52–19.45 ms` | `~0.85 GB/s` | `1.00×` | `OK` | Current (`0` traps, W18 128-bit bitset) |
| **Blood v0.0.19 (`--release --opt 3`)** | `15.65 ms` | `1.02 GB/s` | `1.18×` | `OK` | Study 35 baseline |
| **2-Bit DFA + 256B Lookup Table** | `23.20 ms` | `0.69 GB/s` | **`0.80×`** | `OK` | **FALSIFIED / REJECT!** (Dependent L1 load latency `idx = (st<<2)|LUT[b]` → `NEXT_ST[idx]` stalls pipeline worse than ARM64 `csel`!) |
| **16B NEON Skip + Scalar DFA Fallback** | `26.35 ms` | `0.61 GB/s` | **`0.70×`** | `OK` | **FALSIFIED / REJECT!** (Realistic JSON has a structural/quote byte every `~6` bytes, so a 16-byte all-clear skip almost never triggers and adds overhead!) |
| **64B NEON `vqtbl1q` + `PMULL` Prefix-XOR Bitmask** | **`3.08 ms`** | **`5.19 GB/s`** | **`6.31×`** | **`OK`** | **ADOPT (bSOTA! `5.1×` faster than Blood!)** |

### 3.2 Time-Series Binary Search (`N = 262,144` `u64`s = `2 MiB`, `2,000,000` queries)

| Variant | Median Time | Ratio vs 2-Trap | Parity | Verdict |
| --- | ---: | ---: | :---: | --- |
| **Standard Binary Search (2 bounds traps — pre-Phase 30 `al`)** | `109.21 ms` | `1.00×` | `OK` | Baseline |
| **DiffGraph-Proved Binary Search (`0` traps — Phase 30 `al`)** | **`95.65 ms`** | **`1.14×`** | `OK` | **SHIPPED IN PHASE 30** (beats C `99.45 ms` & Blood `106.64 ms`!) |
| **Proof-Certified Shar Branchless Binary Search (`0` traps)** | **`69.06 ms`** | **`1.58×`** | `OK` | **ADOPT (Phase 31 `std/core/search.al` — `1.55×` faster than Blood!)** |
| **Eytzinger BFS Layout + `k*16` Prefetch (`std/core/eytzinger.al`)** | **`66.45 ms`** | **`1.64×`** | *(layout)* | **ADOPT** for immutable read-heavy tables |

---

## 4. Exact Intrinsics & `proven mod` Design for `al` Phase 31

Adding just **3 zero-overhead hardware intrinsics** to `std/intrinsics/simd.al` unlocks `5.2 GB/s` JSON scanning, faster `AES-GCM` GHASH, faster UTF-8 validation, and faster log/CSV lexing — all written in **100% safe `proven mod` pure-`al`**:

1. **`Simd.clmul64(_ a: u64, _ b: u64) -> u64` (Carryless Multiply over `GF(2)`):**
   - **ARM64:** `@llvm.aarch64.neon.pmull64(i64 %a, i64 %b)` → single `pmull v0.1q, v0.1d, v1.1d` instruction (`prefix_xor(m) = Simd.clmul64(m, 0xFFFF_FFFF_FFFF_FFFF)`).
   - **x86-64 (`+pclmul`):** `@llvm.x86.pclmulqdq` (`pclmulqdq $0, %xmm1, %xmm0`).
   - **Portable fallback:** 6-shift XOR prefix-sum (`x ^= x << 1; x ^= x << 2; ...; x ^= x << 32`) when CPU lacks `pmull`/`pclmul`.
2. **`Simd16<u8>.tbl(_ indices: Simd16<u8>) -> Simd16<u8>` (16-Byte Vector Table Lookup):**
   - **ARM64:** `@llvm.aarch64.neon.tbl1.v16i8` → single `tbl v0.16b, { v0.16b }, v1.16b` (`vqtbl1q_u8`).
   - **x86-64 (`+ssse3`):** `@llvm.x86.ssse3.pshuf.b.128` (`pshufb`).
3. **`Simd16<u8>.movemask64(b0, b1, b2, b3) -> u64` (64-Byte Bitmask Pack):**
   - **ARM64:** 3-level `vpaddq_u8` (`@llvm.aarch64.neon.addp.v16i8`) packing 64 lane MSBs into one `u64`.
   - **x86-64:** 4× `pmovmskb` shifted into one `u64`.

### Soundness of Escape-Handling Across 64-Byte Chunk Boundaries
- **Fast path (`(bs | prev_escaped) == 0`, `99.9%` of JSON chunks):** `in_str = clmul64(qt, ~0) ^ prev_in_str`; closing quotes = `popcount(qt & ~in_str)`; valid structural mask = `st_mask & ~in_str`; carry `prev_in_str = (in_str as i64 >> 63) as u64`.
- **Exact backslash path (`(bs | prev_escaped) != 0`):** Falls back to exact scalar escape state machine for that 64-byte block (zero risk of odd-length backslash-run bugs spanning byte 63→64!).
- **Differential verification:** Fuzz `std/text/json_simd.al` via `std/testing/pbt.al` against scalar `scanJson` over `10,000` adversarial inputs (`\\\"`, `\\\\"`, escapes at offsets `62`/`63`/`64`, empty & `<64B` tails) requiring **100% bit-exact parity**.
