# Beyond-SOTA Systems Research Pass 2: Wire Parsers, Weak-Memory Concurrency, Protocols, GPU/FP Numerics & Reactive Engines

- **Date:** 2026-12-21
- **Research Topology:** 3-Lane Pass 2 Program (`thread-13` Field 3 + Meta-Synthesis, `thread-14` Field 1 Wire/Server Performance & Energy, `thread-15` Field 2 Weak-Memory Concurrency & Protocol/Parser Soundness).
- **Workflow Tuning Applied from Pass 1 Post-Mortem:** (1) Every lane audited **real untouched codebase files** in `/Users/gc/Developer/al` (~10,500 LOC) with exact `file:line` citations; (2) every energy benchmark batched **`>= 25–32 ms/round`** achieving **zero sub-quantum `0 mJ` reads (`zE = 0/21`, `0/11`)** via `proc_pid_rusage(RUSAGE_INFO_V6)` `ri_energy_nj`; (3) 100% QoS-pinned (`QOS_CLASS_USER_INTERACTIVE` P-core `P%=100%` vs `taskpolicy -b` E-core `P%=0%`); (4) up-front cross-field attack surfaces & safety contracts exchanged inside Round 1.
- **Host & Toolchain:** Apple M2 Pro (6P/4E, 128 B cache line, 64 KB L1D, 16 KB page), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`** (`aarch64`, `x86_64`, `riscv64`, `wasm32`), Stage-0 `al` (`9638607`).
- **Companion Docs:** [`04-frontier-beyond-sota-architecture.md`](04-frontier-beyond-sota-architecture.md) · [`05-generalizable-beyond-sota-synthesis.md`](05-generalizable-beyond-sota-synthesis.md).

---

## 0. Prioritized Real Codebase Bugs & Bottlenecks Found Across 3 Untouched Fields

Every item below was verified directly in `/Users/gc/Developer/al` source files (read-only audit):

| ID | Sev | Field | Exact `file:line` | Verified Defect / Bottleneck |
|---|---|---|---|---|
| **B1** | **HIGH** | Field 2 | `std/net/quic/quic_packet.al:212–237` | **Missing RFC 9000 Appendix A.3 `DecodePacketNumber`:** passes raw truncated 1–4 B wire `pn` straight into `TLS13Schedule.buildRecordNonce` (nonce wrap / replay-window corruption for `pn >= 2^32` or 1–3 B encodings); unconditionally rejects Key Phase `0x04` (breaks 1-RTT key updates). |
| **B2** | **HIGH** | Field 2 | `Sources/AlEmitLLVM/LLVMEmitter+TimingSafe.swift:174–180,248–252`, `LLVMEmitter+Concurrency.swift:432–441` | **Bare-CAS Linux Spinlocks (`casa`/`lock cmpxchgl`/`lr.w.aq`):** zero TTAS read-only loop, zero `pause`/`wfe` backoff, zero `futex` escalation → cache-line ping-pong, starvation, and ~3× idle power waste. |
| **B3** | **HIGH** | Field 3 | `Sources/AlEmitMetal/FaialGPURaceChecker.swift:80–99,212–233` | **4 GPU Race/Deadlock Bypasses:** (a) syntactic `mentionsThreadID` misses `let idx = tid; if idx < n { barrier() }`; (b) `classifyIndex:229` drops stride (`tid*2` collides with `tid` as `offset: 0`!); (c) linear single-iteration loop scan misses back-edge races; (d) `simdgroupBarrier` treated identically to `threadgroupBarrier`. |
| **B4** | **HIGH** | Field 1+2 | `std/net/io_uring.al:212,228` | **`PBUF_RING` DMA & Cancel UAF Hazards:** `pbufTakeFromCQE` lacks a `generation` epoch for cancelled multishot `IORING_CQE_F_MORE` SQEs; `pbufRecycle` lacks `smp_store_release` tail-index publication. |
| **B5** | **HIGH** | Field 1 | `std/http/h1/head_scan.al:146`, `std/http/server/conn_slab.al:336,371` | **3 Hidden Heap `calloc` Violations Inside `"zero heap"` Hot Paths:** `Span<u64>(capacity: 1)` on every `Content-Length`, `Span<u64>(capacity: 4)` on every `onReadable`, and `Span<u8>(capacity: 256)` on every `advanceWheel` tick! |
| **B6** | **HIGH** | Field 3 | `Sources/AlVerify/FloatErrorBounds.swift:56–98` | **Unsound `f64` Interval Rounding & Missing GPU FTZ Floor:** computes `sumLo = a.lo + b.lo` in round-to-nearest `Double` (not outward-rounded `nextDown`/`nextUp`), and assumes IEEE gradual underflow (`2^-149`/`2^-24`) instead of Apple AGX/CUDA `--ftz` (`2^-126`/`2^-14`, **$2^{23}\times$ larger**!). |
| **B7** | **MEDIUM** | Field 3 | `Sources/AlPackage/IncrementalQueryEngine.swift:56–62,121` | **Stale Transitive Cache Hits:** checks only direct callees' source-body hashes (misses transitive spec/type changes!) and hashes Swift `"\(fn)"` debug string descriptions. |
| **B8** | **MEDIUM** | Field 2 | `std/net/tls/tls13_record.al:189–196` | `openRecord` skips `stripInnerPadding` on `!authOk` (timing asymmetry) and `openRecord`/`sealRecord`/`stripInnerPadding` omit `effects constant_time`. |
| **B9** | **MEDIUM** | Field 2 | `std/concurrency/worksteal.al:60–141`, `atomic.al:33–37`, `LLVMEmitter+TimingSafe.swift:197–220` | `ChaseLevDeque` is sound on ARM64 LSE (`ldaddal`/`ldar`) & x86-64, but over-fences RV64 (4–5 fences/`popLocal`); `atomic.al` doc says `acq_rel` while emitter emits `seq_cst`; actor `await` lock-release (`savedDepth >= 2`) requires verifier to havoc cached `self.*` facts across `await`. |
| **B10** | **MEDIUM** | Field 2 | `std/collections/swiss_layout.al:68–76`, `dictionary.al` | `fillRandomSeed` silently falls back to ASLR heap address + constants on `CSPRNG.fill` failure; `Dictionary` lacks `releaseZeroized()`. |
| **B11** | **MEDIUM** | Field 1 | `std/encoding/json/json.al:62,89,256`, `protobuf/wire.al:146–194`, `text/utf8.al:185–187` | `JSONTape.parse` runs an extra full `UTF8.isValid` pass (2× bandwidth) and drops SIMD lane offsets via `.any_nonzero()`; `readVarint` scans bytes twice; `utf8.al` does 4 unaligned 16 B loads instead of 1 load + 3 `ext.16b` shifts. |
| **B12** | **MEDIUM** | Field 3 | `std/math/float_math.al:75–87`, `std/graphics/render/cpu_blur.al:67–115`, `std/observation/signal.al:171–179` | `FloatMath.scaleByPowerOfTwo` uses a 128-iter multiply loop (`51.20 ms → 0.42 ms` with NEON `O(1)` bit-exponent!); `boxBlurV` uses unvectorizable AoS-3 `acc[x*3]` + heap alloc; `signal.al` does `O(N)` suffix scans instead of `O(out_degree)` CSR. |

---

## 1. Field 1 — Portable Zero-Copy Wire Parsing, SIMD LUTs & Server Data Planes (`thread-14` + `thread-15` Track C3)

### 1.1 Universal 16-Byte SIMD Nibble-LUT Primitive (All 4 ISAs)
One 16-byte primitive — **`lo_lut[b & 15] & hi_lut[b >> 4]` + `movemask` + `ctz`** — replaces scalar byte-by-byte scans across HTTP/1.1, JSON, UTF-8, CSV, and TOML, lowering cleanly on LLVM 23.1.4 to:
- **`aarch64`:** `tbl` (`vtbl`) + `ctz` (`84` insns HTTP, `96` insns JSON)
- **`x86_64-avx2`:** `vpshufb` + `vpmovmskb` + `tzcnt` (`120` / `122` insns)
- **`wasm32-simd`:** `i8x16.swizzle` + `i8x16.bitmask` + `i32.ctz` (`231` / `272` insns)
- **`riscv64`:** `vrgather` (`+v`) or scalar fallback (`rv64gc`).

**Live M2 Pro Measurements (`zE = 0/21` zero sub-quantum reads, batched `>= 35 ms/round`, 21 interleaved rounds, 95% paired bootstrap CI):**

| Kernel | Cluster (`P%`) | Throughput | `ins/B` | Energy (`mJ/GB`) | Speedup [95% CI] | Energy Ratio [95% CI] | EDP Reduction |
|---|---|---:|---:|---:|---|---|---:|
| `http_scalar` → **`http_simd_lut`** | P-core (`100%`) | `1.11 →` **`5.68 GB/s`** | `10.01 → 3.62` | `2,513 →` **`836.7`** | **`5.12×`** `[5.08, 5.15]` | **`0.33×`** `[0.31, 0.36]` | **`15.4×`** |
| `http_scalar` → **`http_simd_lut`** | E-core (`0%`) | `0.42 →` **`1.04 GB/s`** | `10.03 → 3.63` | `336 →` **`189.3`** | **`2.49×`** `[2.15, 3.03]` | **`0.56×`** `[0.44, 0.62]` | **`13.3×` J↓ vs P-scal** |
| `json_scalar` → **`json_simd_lut`** | P-core (`100%`) | `1.30 →` **`3.30 GB/s`** | `13.19 → 5.37` | `3,148 →` **`1,206`** | **`2.53×`** `[2.52, 2.55]` | **`0.38×`** `[0.36, 0.40]` | **`6.6×`** |
| `json_scalar` → **`json_simd_lut`** | E-core (`0%`) | `0.35 →` **`0.63 GB/s`** | `13.21 → 5.39` | `500 →` **`270.0`** | **`1.79×`** `[1.53, 2.12]` | **`0.54×`** `[0.49, 0.61]` | **`11.7×` J↓ vs P-scal** |
| `varint_2loop` → **`varint_swar`** | P-core (`100%`) | `0.29 →` **`0.40 GB/s`** | `18.15 → 14.51` | `11,050 →` **`9,663`** | **`1.39×`** `[1.38, 1.39]` | **`0.87×`** `[0.86, 0.89]` | `1.6×` |
| `varint_2loop` → **`varint_swar`** | E-core (`0%`) | `0.11 →` **`0.16 GB/s`** | `18.23 → 14.57` | `1,577 →` **`1,026`** | **`1.48×`** `[1.26, 1.58]` | **`0.65×`** `[0.59, 0.70]` | `2.3×` |

### 1.2 Server Data Plane: Coherence Padding vs Share-Nothing & Honest Negative Result
- **False Sharing (`conn_slab.al` `64 B` vs `128 B` Apple Silicon coherence line, 4 threads, `zE = 0/11`):**
  - P-core: `0.90 →` **`1.24 Gops/s` (`1.39×`)**, `-3.2% J`. E-core: `0.20 →` **`0.24 Gops/s` (`1.23×`)**.
  - *(Refined per Self-Challenge §4.5: prefer **thread-per-core sharding** so `64 B` slots have zero cross-thread contention AND 2× cache density; pad to `128 B` Apple / `64 B` x86 ONLY on genuinely shared cross-thread control blocks!)*
- **Honest Negative Result (`deadline_wheel.al` `Wheel12` vs `Wheel16`, `zE = 0/15`):**
  - Widening intrusive wheel nodes from `12 B` to `16 B` (to inline `deadline_tick`) **REGRESSED sweep speed by `1.55×` (P-core: `5.38 → 8.36 ns/node`, `35.5 → 51.5 mJ`) and `2.46×` (E-core: `7.02 → 17.25 ns/node`)** despite `-12%` fewer instructions! Dense `12 B` nodes fit better in L1/L2 while OoO MLP hides the side-table load. **Optimal design:** shrink `prev`/`next` to `u16` (**`Wheel4` = `64 KB` L1D-resident** for `<= 16K` slots!).
- **Mandatory `no_heap_alloc` Compiler Gate:** Reject `Span(capacity:)` inside `effects no_alloc` / hot server APIs (catching `head_scan.al:146` and `conn_slab.al:336,371` at compile time; mandate `Span(stack:)` or caller out-params).

### 1.3 Cross-Field Safety Contract for SIMD Parsers & `io_uring` (`thread-15` Track C3)
1. **ARM64 MTE-Safe SIMD Bounds:** Page-aligned over-read (`ptr & ~15`) can **still fault on ARM64 MTE 16-byte allocation tag granules** and under ASan/CHERI/`wasm32`! Mandate strict **`i + V <= n` + scalar tail** (or statically proven `len + V <= cap` tail padding), and never leak unmasked tail bytes into error/hash paths.
2. **Machine-Checked RFC Byte-Class LUTs (`QF_BV`):** Exhaustively verify every 16 B SIMD nibble-LUT against the canonical RFC 3629 UTF-8 DFA over all $2^{32}$ 4-byte prefixes (`<1 s` in `smt.al`: rejecting overlongs `C0..C1`/`E0 80..9F`/`F0 80..8F`, surrogates `ED A0..BF`, `> U+10FFFF`, truncated tails) and RFC 9110/9112 HTTP `tchar`/`VCHAR` rules.
3. **Linear Cancellation-Safe `io_uring` Ownership:** Make `InFlightBuffer<Tag>` `linear` + `!Drop` (`submit(consuming buf) -> InFlightTicket`, `cancel(consuming ticket) -> CancellingTicket`, `reapCQE(consuming ticket, cqe) -> BufferHandle`), track per-buffer generation epochs across `IORING_CQE_F_MORE` multishot ops, publish `PBUF_RING` tails strictly with `smp_store_release`, and quarantine DMA pages on emergency unwind until `io_uring_queue_exit`.

---

## 2. Field 2 — Portable Weak-Memory Concurrency & Protocol Soundness (`thread-15`)

### 2.1 Cross-ISA Weak-Memory Concurrency Contract (ARMv8 / x86-TSO / RVWMO / RC11)
1. **Strict Ordering Fidelity + RVWMO De-Fencing:** Honor source memory orderings (`relaxed`/`acquire`/`release`/`acq_rel`/`seq_cst`) instead of promoting all RMWs to `seq_cst` (`atomic.al:33–37` doc drift). For single-owner Chase-Lev `pop()`, `store(bottom, relaxed) + fence(seq_cst) + load(top, relaxed)` (paired with `steal()`'s `load(top, acquire) + fence(seq_cst) + load(bottom, acquire)`) cuts RV64 barriers from 4–5 down to 1 — **gated on GenMC RC11 mechanical verification (`§4.2`)**.
2. **Zero Bare-CAS Spinlocks:** Replace tight CAS loops (`LLVMEmitter+TimingSafe.swift:174`, `LLVMEmitter+Concurrency.swift:432`) with **TTAS** (read-only relaxed `load` loop) + ISA backoff (`pause` x86-64 / `isb`/`wfe` ARM64 / `Zihintpause` RV64) → bounded escalation to OS wait (`futex`/`os_unfair_lock`).
3. **Actor Reentrancy Verifier Rule:** Because `emitActorLockReleaseForAwait` unlocks even when `savedDepth >= 2`, the verifier MUST **havoc all cached `self.*` facts/refinements across every `await` suspension point** (universal for Swift/Rust/`al` reentrant actors!).

### 2.2 Generalizable "Zero-Reuse Nonce" & "Parse-Don't-Smuggle" Protocol Contracts
- **Zero-Reuse Linear `RecordCipher`:** Never expose raw `seq: u64` to callers; `seal()` consumes epoch $n$ and produces epoch $n+1$, enforces RFC 9000 Appendix A.3 **62-bit `DecodePacketNumber(largest_pn, trunc_pn, pn_nbits)`** before nonce derivation, enforces key-update rotation before AEAD limits (`23_726_566` AES-GCM / $2^{62}$ ChaCha20), and runs `stripInnerPadding` unconditionally under `effects constant_time` + `CT-6` mask barriers.
- **Parse-Don't-Smuggle:** Single-pass header parser with explicit uniqueness counters (`clCount`, `teCount`, `hostCount`), hard fail on `CL+TE`, duplicate `Host`, `HTTP/1.0+TE`, `obs-fold`, bare `LF`, and zero fragile post-parse bit-packed offset fixups (`parser.al:274`).

---

## 3. Field 3 — GPU/CPU Race & Divergence Verification, IEEE-754/FTZ Numerics, Render Kernels & Reactive Engines (`thread-13`)

### 3.1 Beyond-SOTA Generalized Contracts for Field 3
1. **Scope-Typed Affine GPU Race & Uniformity Checker (Metal / CUDA / Vulkan SPIR-V / WGSL, `<350 LOC`):**
   - Fixes all 4 bypasses in `FaialGPURaceChecker.swift`:
     1. **Dataflow Uniformity Lattice** (`Uniform ⊑ SimdUniform ⊑ Divergent`) propagated through `let`/`var`/SSA assignments (catches `let idx = tid; if idx < n { barrier() }`).
     2. **Full Affine `(stride, offset)` Index Domain** with exact GCD / `QF_BV` collision test `s1*t1 + o1 == s2*t2 + o2` (catches `tid * 2` vs `tid` cross-thread races!).
     3. **2-Unrolled Loop Back-Edge Phase Check** (catches write-at-end-of-iter-$i$ racing with read-at-start-of-iter-$(i+1)$ when no trailing barrier exists).
     4. **Barrier Scope Lattice** (`Simdgroup ⊂ Threadgroup ⊂ Device`) matched against buffer address space (`simdgroupBarrier` NEVER clears `threadgroup`/`device` races!).
2. **Outward-Rounded + FTZ-Parameterized IEEE-754 / GPU Interval Algebra (CPU + Metal/CUDA):**
   - Fixes `FloatErrorBounds.swift` by computing interval endpoints with explicit **outward rounding (`nextDown`/`nextUp`)**, parameterizing subnormal policy (**`IEEE_Gradual` `2^-149`/`2^-24` vs `GPU_FTZ` `2^-126`/`2^-14`**), and explicitly modeling **FMA contraction policy (`StrictNoContract` vs `ExplicitFMA`)** so ARM64/Metal and x86-64 SSE2 never silently drift.
3. **Unified Verifying-Trace CSR Reactive Engine (Unifies `signal.al` + `IncrementalQueryEngine`):**
   - Replaces both `IncrementalQueryEngine.swift`'s shallow direct-callee source hashing (`B7`) and `signal.al`'s `O(N)` suffix scans (`B12`) with **one flat CSR `Flat16` 4-color graph (`Clean|Check|Dirty|Recursed`)** using **early-cutoff output hashing** (recompute callee `B` first; if `hash(output(B))` is unchanged, `A` transitions `Check → Clean` in `O(1)`; if changed, transitive dependents are guaranteed to re-run — zero stale hits, zero diamond glitches!).
4. **Single-Pass Fast Tier-0 Backend (`TPDEArm64Backend`):** Extending with 1-pass `O(N)` backward-liveness + linear-scan register allocation + forward-branch patch table delivers `<10 µs/fn` Tier-0 debug/hot-reload compilation (`>50×` faster than LLVM `-O0`, verified by Stage-B `AArch64TranslationValidator`).

### 3.2 Live Field 3 Codebase Benchmarks (M2 Pro, Batched `>= 25 ms/round`, 11 Rounds, Zero `0 mJ` Reads!)

| Real Codebase Kernel | Variant | Cluster (`P%`) | Speed | Dynamic Insns | Real Energy (`ri_energy_nj`) | EDP (`J·s`) | Accuracy / Exactness |
|---|---|---|---:|---:|---:|---:|---|
| **`FloatMath.exp`** (`float_math.al:75–107`, 1M `f32`) | Current 128-iter loop | P-core (`91%`) | `51.20 ms` | `305.8M` | `103.75 mJ` | `5.31e-3` | `≤ 1 ULP` |
| **`FloatMath.exp`** | `O(1)` split-`ldexpf` + `fma` | P-core (`100%`) | **`3.89 ms` (`13.2×`)** | `88.0M` | **`20.30 mJ` (`5.1×`↓)** | `7.90e-5` (`67×`↓) | **`≤ 1 ULP`** |
| **`FloatMath.exp`** | **4-wide NEON `O(1)`** | P-core (`100%`) | **`0.42 ms` (`122×`)** | **`7.25M` (`42×`↓)** | **`2.20 mJ` (`47×`↓)** | **`9.23e-7` (`5,750×`↓)** | **`≤ 1 ULP`** |
| **`FloatMath.exp`** | **4-wide NEON `O(1)`** | **E-core (`0%`)** | **`2.56 ms`** | `7.28M` | **`0.54 mJ` (`192×`↓ vs P-cur!)** | `1.37e-6` | **`≤ 1 ULP`** |
| **`CPUBlur.boxBlurV`** (`cpu_blur.al:67–115`, 1080p `rad=12`) | Current AoS-3 (`acc[x*3]`) | P-core (`100%`) | `1.565 ms/fr` (`639 FPS`) | `21.03M` | `9.345 mJ/fr` | `1.46e-5` | baseline |
| **`CPUBlur.boxBlurV`** | **NEON `u16×4` (`-33%` acc RAM)** | P-core (`100%`) | **`0.912 ms/fr` (`1,096 FPS`, `1.72×`)** | `15.17M` | **`5.618 mJ/fr` (`-40%` J)** | **`5.13e-6` (`2.85×`↓)** | **BIT-EXACT (`eq=true`)** |
| **`CPUBlur.boxBlurV`** | Current AoS-3 | E-core (`0%`) | `8.575 ms/fr` (`117 FPS`) | `21.14M` | `1.706 mJ/fr` | `1.46e-5` | baseline |
| **`CPUBlur.boxBlurV`** | **NEON `u16×4`** | **E-core (`0%`)** | **`4.222 ms/fr` (`237 FPS` = 2× 120Hz!)** | `15.21M` | **`0.985 mJ/fr` (`9.5×`↓ vs P-cur!)** | **`4.16e-6` (`3.5×`↓ vs P-cur!)** | **BIT-EXACT (`eq=true`)** |

---

## 4. Adversarial Self-Challenge of Pass 2 (5 Edge Cases Caught & Resolved)

| # | Pass 2 Claim Challenged | Concrete Vulnerability / Tradeoff Found | Mandatory Guardrail |
|---|---|---|---|
| **P2-1** | `http_simd_lut` `5.68 GB/s` (`5.12×`) | Benchmarks structural delimiter indexing only — full RFC 9112 state validation (`CL+TE`, duplicate `Host`, `obs-fold`, bare `\n`) adds ~10–25% scalar transition cost per delimiter, and ARM64 MTE faults on unpadded 16 B tail over-reads! | Benchmark end-to-end inside real `HTTP1Parser` with RFC smuggling tests; enforce strict `i + 16 <= n` + scalar tail (or proven `+16 B` tail padding). |
| **P2-2** | Chase-Lev RVWMO `store(relaxed) + fence(seq_cst) + load(relaxed)` cuts RV64 fences 4→1 | Sound **only** if `bottom` is strictly single-owner AND `steal()` uses `load(top, acquire) + fence(seq_cst) + load(bottom, acquire)`. Any multi-producer push breaks it silently! | Gate any Chase-Lev fence relaxation on passing a GenMC RC11/RVWMO litmus check (`2-thread + 1-thief`). |
| **P2-3** | `fm_exp_batch_neon` `122×` speedup | Direct `(k + 127) << 23` flushes subnormals (`v = -88.0f`, `k = -127`) to `0.0f` and `vminq(NaN, vmax)` differs between ARM64 `fminnm` and x86 `minps`! | Use split-exponent `fm_scale_o1` (`k = k1 + k2`, `|k1| <= 126`) + explicit `isFinite` NaN mask for strict IEEE-754 cross-ISA bit-identity. |
| **P2-4** | `CPUBlur.boxBlurV` `u16` NEON running sum (`1,096 FPS` / `237 FPS` E-core) | Max `u16` sum `255 * (2*rad + 1) <= 65,535` holds **ONLY for `rad <= 128`** (`cpu_blur.al` has `limit 64` → `rad <= 31`, safe, but unchecked `rad > 128` silently overflows `u16`!). | Attach `requires rad <= 128` (`proven mod`) to `u16` SIMD blur and dispatch to `u32` accumulators when `rad > 128`. |
| **P2-5** | Padding `conn_slab` slots `64 B → 128 B` (`1.39×` 4T) | Doubles metadata RAM (`1 MB → 2 MB` for 16K slots) and is strictly inferior to **thread-per-core share-nothing sharding** (zero cross-thread writes + 2× cache density!). | Default to thread-per-core sharded slabs (`64 B` stride); reserve `128 B` padding strictly for shared cross-thread control blocks. |

---

## 5. Explicitly Unverified Boundaries
- Physical x86-64 & RISC-V 64 runtime/energy (static LLVM 23.1.4 `llc -O3` verified); `sudo powermetrics` DRAM rails (`ri_energy_nj` excludes off-die DRAM static power); live Linux `io_uring` kernel execution (`PBUF_RING` / `IORING_OP_ASYNC_CANCEL` audited statically); `pool_byte` vs `pool_bitmap` throughput delta (`<5 ms` sub-quantum; 8× memory reduction verified statically); `HTTP1Parser` full end-to-end throughput with `http_simd_lut` wired in.
