# Standalone Vulnerability, Bug & CWE/CVE Advisory Register (`al` + Upstream LLVM 23.1.4)

- **Date:** 2026-12-21
- **Scope:** Consolidated register of every **concrete, verified bug, soundness bypass, CWE, and upstream CVE-worthy vulnerability** discovered across all research & adversarial audit passes (`Passes 1–3` + `Breakthrough Rounds A–C`; updated as Round D completes), persisted separately from research architecture papers (`docs/research/`).
- **Baseline Audited:** `/Users/gc/Developer/al` @ `fdd5245` / `9638607`, Homebrew **LLVM/Clang `23.1.4`**, Apple M2 Pro (macOS 27.2 `26B123`).
- **Status Key:** `OPEN` (verified live in baseline, unpatched at audit time) · `UPSTREAM` (verified live in Homebrew LLVM 23.1.4) · `VERIFY` (requires quick confirmation check).

---

## Part I — Upstream LLVM 23.1.4 Advisories (Triaged by `thread-16` in `UPSTREAM_CVE_TRIAGE_REPORT.md`)

> **Primary-Source Triage Update (2026-12-21, `thread-16`):** Verified against `llvm/llvm-project` `main` (`60f607aa00`), LLVM 15.0.7, Apple Clang 21.0.0, LLVM 23.1.4, `rustc 1.100.1`, and `swiftc 6.4`. Per LLVM's official Security Transparency Report (2025 Item #11, `GHSA-627p-g235-23pm`), Clang/LLVM explicitly offers **no constant-time guarantees** — so **none of `LLVM-ADV-01..04` qualify as LLVM CVEs**. However, **`LLVM-ADV-05`** (LLVM 19–23+ regression from `a4fec164bf87`) and **`LLVM-ADV-01`** (wide-integer `+zkt` codegen gap affecting Clang C23 `unsigned _BitInt(256)`) are **genuine unreported upstream public LLVM issue/PR candidates**. See [`UPSTREAM_CVE_TRIAGE_REPORT.md`](UPSTREAM_CVE_TRIAGE_REPORT.md) for full commits, downstream tests, and upstream patch locations.

| ID | Triage Verdict (`thread-16`) | Severity / Class | Affected Target & Pass | Verified Live PoC & Impact | Concrete Mitigation |
|---|---|---|---|---|---|
| **LLVM-ADV-01** | **`OUT_OF_SCOPE` (CVE) + `NEW_NON_SECURITY_BUG` (Upstream Issue)** | CWE-208 *(CT Codegen / `+zkt` Gap)* | **RISC-V 64 (`+m,+zkt,+zbb`)**, `LegalizeIntegerTypes.cpp:3969–3999` (`FeatureStdExtZkt` has `0` refs in ISel!) | Plain `add i256` (including **C23 `unsigned _BitInt(256)` in Clang 23 RV64**; `rustc 1.100.1` `u64::carrying_add`/`u128` unaffected) emits **`beq a4, a7, .LBB0_2`** on limb 1 carry even under `+zkt` (while limb 2 is already branchless `sltu+sltu+add`!). | Lower multi-limb carry via branchless `sltu` + `add` (or `CT-6`); wire `FeatureStdExtZkt` into RV64 ISel. |
| **LLVM-ADV-02** | **`KNOWN_DUPLICATE`** (`GHSA-627p-g235-23pm`, `llvm#42246`, `llvm#127648`, `rust#149522`, `subtle#101/#156`) | CWE-208 *(CT Violation Under SLH)* | **x86-64 `znver4`** `SelectOptimize` & **ARM64 `apple-m2`** `SimpleLoopUnswitch` (regressed post-LLVM 15) | Even **WITH `speculative_load_hardening`**, LLVM 23 converts `select` into secret branches (`cmpb; jne` / `br i1 %sec.fr` / `tbnz`); BoringSSL `value_barrier` & Rust `subtle`/`black_box` are immune. | Emit vector-width / hoisted **`CT-6` opaque mask barrier** (`call <16 x i8> asm sideeffect "", "=w,0"`) + post-RA `.o` certifier. |
| **LLVM-ADV-03** | **`KNOWN_DUPLICATE`** (`BypassSlowDivision.cpp`, `llvm#233090`) | CWE-208 *(Secret Branch on `udiv i64`)* | **x86-64**, Clang 15/21/23 & `rustc 1.100.1` | `udiv i64` emits explicit branch on `(%rdi \| %rsi) >> 32` selecting `divl` vs `divq`. | Ban `udiv`/`sdiv`/`urem`/`srem` on `secret`; use narrow reciprocal mul for public divisors. |
| **LLVM-ADV-04** | **`KNOWN_ACADEMIC_GAP`** (*GoFetch* 2024, *SplittingSecrets* 2026) | CWE-200 / CWE-1342 *(RA Secret Spills)* | **ARM64**, **x86-64**, **RV64** Greedy RA | Greedy RA & callee-saved prologues emit unsplit `stp x26, x25, [sp]` & `stp q0, q1, [sp]`, bypassing IR DMP splits. | Hardware-tiered DMP (`PSTATE.DIT=1` on M3/M4), `CalleeSpillFree(f)` summary + post-RA `.o` certifier. |
| **LLVM-ADV-05** | **`NEW_NON_SECURITY_BUG` (Unreported LLVM 19–23+ Regression!)** | Perf Bug *(50% Redundant SC Fences)* | **RISC-V 64 (`RVWMO` & `+ztso`)**, regressed 2024-07-08 in **`a4fec164bf87` (`PR #90267`)** (`RISCVISelLowering.cpp:31111` + `AtomicExpandPass.cpp:590`) | Clean on LLVM 15.0.7 (`1` fence); LLVM 19–23+ & `main` emit **TWO back-to-back `fence rw, rw; fence rw, rw`** on adjacent `store seq_cst; load seq_cst` (`PPC64LE` emits `1` `sync`, `AArch64` emits `stlr; ldar`). | ~8 LOC deduplication fix in `AtomicExpandPass.cpp` when an adjacent `fence seq_cst` already exists. |

---

## Part II — `al` Compiler, Verifier & Codegen Security / Soundness Bugs (`Sources/`)

| ID | CWE | Severity | Exact Location (`file:line`) | Verified Defect & Concrete Trigger | Fix / Tracking |
|---|---|---|---|---|---|
| **AL-BUG-01** | **CWE-200** / **CWE-1342** *(GoFetch DMP Leak)* | **CRITICAL** | `Sources/AlEmitLLVM/LLVMEmitter+SplittingSecrets.swift:31–44` | `--split-secrets-dmp` writes two **contiguous** `store volatile i32` halves at offsets `+0` and `+4`. **Live M2 Pro L1D audit proved `64/64` (100%!) of stored macOS EL0 virtual addresses remain intact as canonical 64-bit pointers in L1D cache**, offering **zero** Apple M1/M2 DMP protection! | Replace with `align 8` `0x5555` non-canonical tagged-half (`SecretSlot`, `0/128` leaked, `1.40×` faster!) on M1/M2 + `PSTATE.DIT=1` fast-path on M3/M4. *(Folded into `main` `t311`.)* |
| **AL-BUG-02** | **CWE-1342** *(Incomplete Speculation Barrier)* | **CRITICAL** | `Sources/AlEmitLLVM/LLVMEmitter+TimingSafe.swift:92`, `LLVMEmitter+Expr.swift:190–208` | (1) Epilogue uses bare ARM64 **`csdb`**, which per ARMv8-A ARM only blocks value speculation after `csel`/`cset` — **NOT** PHT control-flow speculation (requires **ARMv8.5 `sb`** or loop-carried `csel+csdb`); (2) `Expr.swift:190–208` emits `csdb`/`lfence` on every proven in-bounds `Span` load (`1,165×` slowdown on 4 KB `ctCmpBytes`, `0.04 GB/s`!). | Replace bare epilogue `csdb` with ARMv8.5 `sb` (or `lfence` x86-64) at Blade min-cuts; drop per-load `csdb` on transmitter-free proven-bounds `Sec` loops. *(Folded into `main` `t311`.)* |
| **AL-BUG-03** | **CWE-362** *(GPU Data Race)* / **CWE-833** *(GPU Barrier Deadlock)* | **HIGH** | `Sources/AlEmitMetal/FaialGPURaceChecker.swift:80–99, 212–233` | **4 soundness bypasses:** (a) syntactic `mentionsThreadID` misses aliased divergence `let idx = tid; if idx < n { barrier() }` (GPU deadlock); (b) `classifyIndex:229` drops stride (`tid * 2` collides with `tid` as `.injectiveOnThreadID(offset: 0)` → missed write/read race!); (c) single-iteration loop scan misses back-edge cross-phase races; (d) `simdgroupBarrier` treated identically to `threadgroupBarrier` (misses cross-warp races!). | Implement dataflow uniformity lattice (`Uniform ⊑ SimdUniform ⊑ Divergent`), affine `(stride, offset)` GCD/SMT collision check, 2-unrolled back-edge phase check, and barrier scope lattice. |
| **AL-BUG-04** | **CWE-682** *(Incorrect Calculation / Unsound FP Verification)* | **HIGH** | `Sources/AlVerify/FloatErrorBounds.swift:56–98` | (1) Computes `sumLo = a.lo + b.lo` in round-to-nearest `Double` instead of outward rounding (`nextDown`/`nextUp`), making `f64` intervals unsound; (2) hardcodes IEEE gradual underflow (`2^-149` `f32`, `2^-24` `f16`) — **$2^{23}\times$ too small** for Apple AGX/Metal & CUDA `--ftz` GPUs (`2^-126` / `2^-14`)! | Outward-rounded endpoints (`nextDown`/`nextUp`) + parameterized `SubnormalPolicy` (`IEEE_Gradual` vs `GPU_FTZ`) + explicit FMA contraction policy. |
| **AL-BUG-05** | **CWE-681** *(Bitwidth Mismatch in Verifier)* | **HIGH** | `Sources/AlVerify/Verifier+Arithmetic.swift` (triggered by `--target wasm32`) | Valid `proven mod` function (`for pos in 0..81 { let r: usize = pos / 9 }`) passes `--target llvm` (7 obligations) but fails `--target wasm32` with `typeError("bvuge requires two matching BitVec arguments")` due to 32-bit vs 64-bit `usize` width desync. | Unify verifier bitvector width with `TargetDataLayout.pointerBits` (`32` vs `64`) and bind `ProofCache` keys to pointer width. *(Reported to `main`.)* |
| **AL-BUG-06** | **CWE-362 / CWE-833** *(Lock Starvation / Spinlock Burn)* | **HIGH** | `Sources/AlEmitLLVM/LLVMEmitter+TimingSafe.swift:174–180,248–252`; `LLVMEmitter+Concurrency.swift:432–441` | Linux actor spinlock & `Mutex<T>` emit bare-CAS tight loops (`casa` / `lock cmpxchgl` / `lr.w.aq`) with zero TTAS read-only loop, zero backoff (`pause`/`wfe`), and zero `futex` escalation → cache-line ping-pong, starvation, and ~3× power waste. | Use adaptive TTAS + `futex` escalation (note: avoid tight `isb` polling on P-cores — measured `0.54×` slower & `2×` J on M2 Pro P-cores!). |
| **AL-BUG-07** | **CWE-345** *(Stale Verification Cache Hit)* | **MEDIUM** | `Sources/AlPackage/IncrementalQueryEngine.swift:56–62, 121` | Checks only direct callees' source-body hashes (misses transitive spec/type changes → stale `verified` cache hit!) and hashes Swift `"\(fn)"` debug string descriptions. | Replace with canonical structural AST/spec hashing + recursive verifying-trace CSR early-cutoff graph. |
| **AL-BUG-08** | **CWE-362** *(Actor Reentrancy Invariant Break)* | **MEDIUM** | `Sources/AlEmitLLVM/LLVMEmitter+TimingSafe.swift:197–220` | `emitActorLockReleaseForAwait` unlocks the actor even when recursive `savedDepth >= 2`, allowing interleaved mutation of `self` while outer frames assume cached `self.*` facts. | Verifier MUST havoc all cached `self.*` refinements/facts across every `await` suspension point. |
| **AL-BUG-09** | **CWE-758** *(Undefined Behavior Risk: `willreturn` on Unbounded Loop)* | **MEDIUM** | `Sources/AlEmitLLVM/LLVMEmitter+Concurrency.swift:59` | `functionAttributes` does not explicitly guard `willreturn` against unbounded `forCond` loops lacking `limit` (live LLVM 23 PoC proved `willreturn mustprogress` deletes infinite loops → `ret void`!). | Add explicit `!blockHasUnboundedLoop(fn.body)` guard before stamping `willreturn` / `mustprogress`. |
| **AL-BUG-10** | **CWE-400 / CWE-770** *(Compiler Stack/RSS & Double-Emit Bugs)* | **MEDIUM** | `Sources/AlEmitLLVM/LLVMEmitter.swift:148`, `ConstantTimeIRAuditor.swift:21`, `Checker+GenericInstantiator.swift:94–107` | (a) Stage-0 emits **`78%–90%` non-entry `alloca`s** in `ring.al` (`18/23`) and `leb128.al` (`47/52`) (dynamic loop-stack overflow risk + `mem2reg` drag); (b) `ConstantTimeIRAuditor.audit(checked:)` re-runs full `LLVMEmitter.emit` from scratch (2× compile RSS/time); (c) `GenericInstantiator` eagerly clones & folds all dead struct methods (`O(S×M×B)`). | Fix Stage-0 `entry:` alloca hoisting; pass pre-emitted `ir: String` to CT auditor; switch generic method instantiation to lazy demand-driven worklist. |

---

## Part III — `al` Standard Library Protocol, Crypto, Server & Parser Bugs (`std/`)

| ID | CWE | Severity | Exact Location (`file:line`) | Verified Defect & Concrete Trigger | Fix |
|---|---|---|---|---|---|
| **STD-BUG-01** | **CWE-323** *(Reusing a Nonce / Key Pair in Encryption)* / **CWE-294** *(Replay)* | **HIGH (CVE-worthy in prod QUIC!)** | `std/net/quic/quic_packet.al:212–237` | **Missing RFC 9000 Appendix A.3 `DecodePacketNumber`!** `unprotectShortPacket` feeds raw truncated 1–4 B wire `pn` directly into `TLS13Schedule.buildRecordNonce(iv12, seq: pn)` → nonce wrap / decryption failure / replay corruption for `pn >= 2^32` or 1–3 B encodings! Also unconditionally rejects Key Phase bit `0x04` (breaks 1-RTT key updates) and omits expected `DCID` check. | Implement full 62-bit `DecodePacketNumber(largest_pn, trunc_pn, pn_nbits)` + linear `RecordCipher` + 1-RTT Key Phase support + `DCID` check. |
| **STD-BUG-02** | **CWE-416** *(Use-After-Free / Kernel DMA Corruption)* / **CWE-362** | **HIGH** | `std/net/io_uring.al:212, 228` | `pbufTakeFromCQE` checks `ownership[bid] == 1` but lacks a **generation epoch** for cancelled multishot `IORING_CQE_F_MORE` SQEs (kernel DMA UAF on reused `bid`!); `pbufRecycle` writes the 16 B `io_uring_buf` entry **without `smp_store_release` tail-index publication**. | Enforce linear `InFlightBuffer<Tag>` (`submit → cancel → reapCQE`) + per-buffer generation epoch + `smp_store_release` tail publish + quarantine on unwind. |
| **STD-BUG-03** | **CWE-400 / CWE-770** *(Uncontrolled Heap Alloc in `"zero heap"` Server Hot Path)* | **HIGH** | `std/http/h1/head_scan.al:146`; `std/http/server/conn_slab.al:336, 371` | 3 hidden heap `calloc`s (`Span<u64>(capacity: 1)` on every `Content-Length`, `Span<u64>(capacity: 4)` on every `onReadable`, `Span<u8>(capacity: 256)` on every `advanceWheel` tick!) inside functions documented as `/// zero heap` / `/// Zero-allocation O(1)` → DoS / allocator exhaustion under request floods! | Enforce compiler `no_heap_alloc` check rejecting `Span(capacity:)` inside `effects no_alloc`; replace with `Span(stack:)` or caller out-params. |
| **STD-BUG-04** | **CWE-208** *(Padding-Scan Timing Asymmetry)* | **MEDIUM** | `std/net/tls/tls13_record.al:189–196` | `openRecord` skips `stripInnerPadding` on `!authOk` (fast zero-store loop instead of `innerLen` scan), and `openRecord` / `sealRecord` / `stripInnerPadding` omit `effects constant_time` (missing `PSTATE.DIT` + Blade `sb`). | Mark `openRecord`/`sealRecord`/`stripInnerPadding` with `effects constant_time` + branchless `CT-6` padding scan regardless of `!authOk`. |
| **STD-BUG-05** | **CWE-330** *(Insufficiently Random Seed — HashDoS)* / **CWE-226** *(Sensitive Info Uncleared)* | **MEDIUM** | `std/collections/swiss_layout.al:68–76`, `std/collections/dictionary.al` | `fillRandomSeed` silently falls back to mixing an ASLR heap pointer with fixed constants if `CSPRNG.fill` fails (instead of failing closed or mixing OS entropy); `Dictionary` lacks `releaseZeroized()` for secret entries. | Fail closed (trap) on `CSPRNG.fill` failure for security-critical maps; add `releaseZeroized()` using volatile `llvm.memset(..., i1 true)`. |
| **STD-BUG-06** | **CWE-682** *(Latent Bit-Packed Carry Hardening)* | **LOW (Resolved: Safe at Current Cap)** | `std/http/h1/parser.al:280`, `std/http/headers.al:34–45` | `HeaderCodec.packEntry` packs `nameOffset` (`0..19`, `<1_048_576`), `nameLength` (`20..31`), `valueOffset` (`32..51`), `valueLength` (`52..63`). **Verified safe today** because `parseRequest` enforces `requires n <= 990_000` (`990_002 < 2^20`, zero carry into length bits!), but latent bit-carry smuggling bug if `n` cap is ever raised past `1_048_573`. | Unpack + add `2` to `nameOffset`/`valueOffset` and re-pack via `HeaderCodec.packEntry` instead of raw `+% (2 + (2 << 32))`. |
| **STD-BUG-07** | **CWE-1109** *(Documentation-vs-Code Ordering Drift)* | **LOW** | `std/concurrency/atomic.al:33–37` vs `LLVMEmitter+Concurrency.swift:396,417` | `atomic.al` documents `acq_rel` / `acq_rel acquire`, while emitter emits `seq_cst` / `seq_cst seq_cst` (currently over-safe, but causes 4–5× RV64 over-fencing and masks ordering bugs if emitter is later aligned to docs!). | Align docs and emitter to explicit source-specified orderings verified by RC11/GenMC checks. |
| **STD-BUG-08** | **CWE-754** *(Silent Truncation at 4,096 Siblings)* | **LOW** | `std/text/markup/sanitize.al:44–57` | `findDirectBody` caps sibling scan at `4096`; adversarial HTML with `>4096` leading siblings silently returns empty `MarkupNodeID.none` (fail-safe against XSS, but undocumented silent data drop). | Return explicit `SanitizeError.siblingLimitExceeded` or document fail-closed cap. |
| **STD-BUG-09** | **CWE-208** *(Missing `constant_time` / `PSTATE.DIT` Coverage)* | **MEDIUM** | `std/crypto/argon2.al:2, 41, 379` | Docs claim `Argon2i`/`Argon2id` runs under hardware `PSTATE.DIT`, **but ONLY `Argon2.blamka` (line 41) declares `effects constant_time`!** `fillSegment`, `nextPseudo`, `referenceColumn`, `compressBlockWithScratch`, `compressZeroBlock`, `variableHash`, `hash`, and `verify` omit `effects constant_time` (zero `PSTATE.DIT` / SLH coverage!). *(Also verified safe in `std/crypto/`: `ml_kem.al`/`ml_kem_ntt.al` ring ops, `poly1305.al` radix-$2^{44}$ branchless reduction, `x25519.al` 5-limb `cswap` + RFC 7748 §6.1 all-zero check.)* | Add `effects constant_time` (with session-hoisted `PSTATE.DIT` at `Argon2.hash`/`verify` entry!) so the full `Argon2i`/`Argon2id` indexing and compression passes execute under `DIT=1`. |

---

## Part IV — Verification & Timing-Audit Methodology Hazards (Anti-Lie Advisories)

| ID | Class | Severity | Exact Location / Scope | Verified Live Proof | Mandatory Fix |
|---|---|---|---|---|---|
| **METH-01** | **Silent False-Negative CT CI (`dudect` Blinding!)** | **HIGH** | `Sources/AlHarness/TimingLeakProbe.swift:92–97`; `harness.toml` (`max_ct_welch_t = 12.0`); **any E-core/untrimmed `dudect` runner** | (1) Live M2 Pro experiment proved **E-core background QoS (`taskpolicy -b`, `p99/med = 2.67×`) blinded `dudect` to BOTH real leaky controls (`FALSE PASS` at `\|t\| = 0.87, 0.21`)**; (2) untrimmed raw `\|t\|` ALSO missed BOTH leaks even on P-core (`3.15, 0.46`) while 99%-trimmed P-core caught both (`8.66, 4.54` and `13.49`); (3) `TimingLeakProbe.swift` uses fixed `AB` order, `n = 60`, and permissive `max_ct_welch_t = 12.0`! | Pin `dudect` strictly to **P-core (`QOS_CLASS_USER_INTERACTIVE`)**, use randomized `AB/BA` (`n >= 2,000–10,000` pairs), 5 upper-tail crops (`{50,75,90,95,99}%`), hard gate `max \|t\| < 4.5`, AND mandatory leaky positive control (`\|t\| > 4.5`)! |
| **METH-02** | **Audit Tooling Trap (Objdump Sysreg Drift)** | **MEDIUM** | Any ARM64 post-RA `.o` CT certifier parsing `llvm-objdump` text | Without `--mcpu=apple-m2`, `llvm-objdump` disassembles `msr dit, #1` as `msr S0_3_C4_C1_2, xzr` and `sb` as `msr S0_3_C3_C0_7, xzr`. | Decode **raw 32-bit ARM64 instruction encodings** (`0xd503415f`, `0xd503405f`, `0xd50330ff`) directly instead of fragile mnemonic regexes. |
| **METH-03** | **Malformed `tnum` Vacuous Proof & Poison Propagation (`CWE-758`)** | **HIGH** | Any `tnum`-pruned SMT verifier or LLVM UB-flag emitter | (1) Z3 `5.3.1` live proof: corrupted `tnum` with `(v & m) != 0` makes `(x & ~m) == v` itself `unsat`, vacuously proving **any false theorem**; (2) LLVM 23.1.4 live proof: `shl nuw 1, 64` + `and %p, 63` STILL yields `ret i64 poison` (masking does NOT cure poison!). | Assert `(v & m) == 0` on every `tnum` (and reflect pruned unit clauses into LRAT); emit zero-cost `freeze` (verified `0` insns on ARM64/x86-64/RV64) at raw/uninit/FFI boundaries before minting `Defined(v)`. |

---

## Part V — Standalone Verified Minimal Reproducers (Upstream LLVM 23.1.4 Disclosure-Ready)

All 4 reproducers below executed verbatim on Homebrew **LLVM 23.1.4** (`opt`/`llc`):

### 1. `LLVM-ADV-01` — RV64 `+zkt` Secret Carry Branch on `add i256` (`CWE-208`)
```llvm
define i256 @u256_add_secret(i256 %a, i256 %b) nounwind {
  %r = add i256 %a, %b
  ret i256 %r
}
```
```bash
llc -O3 -mtriple=riscv64-unknown-linux-gnu -mattr=+m,+zkt,+zbb llvm_adv_01.ll -o -
# Observed: emits `beq a4, a7, .LBB0_2` skipping carry propagation even under +zkt!
```

### 2. `LLVM-ADV-02a` — x86-64 `znver4` `SelectOptimize` Ignores `speculative_load_hardening` (`CWE-208`)
```llvm
define i64 @selopt_ignores_slh(i64 %n, ptr %flags, ptr %vals) nounwind speculative_load_hardening {
entry: br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %ni, %loop ]
  %acc = phi i64 [ 0, %entry ], [ %nacc, %loop ]
  %fp = getelementptr inbounds i8, ptr %flags, i64 %i
  %vp = getelementptr inbounds i64, ptr %vals, i64 %i
  %f = load i8, ptr %fp, align 1
  %v = load i64, ptr %vp, align 8
  %c = icmp ne i8 %f, 0
  %h = mul i64 %v, 6364136223846793005
  %nacc = select i1 %c, i64 %h, i64 %acc, !prof !0
  %ni = add nuw i64 %i, 1
  %done = icmp eq i64 %ni, %n
  br i1 %done, label %exit, label %loop
exit: ret i64 %acc
}
!0 = !{!"branch_weights", i32 1, i32 1000}
```
```bash
opt -passes="default<O3>" -S llvm_adv_02a.ll -o - | llc -O3 -mtriple=x86_64-unknown-linux-gnu -mcpu=znver4 -o -
# Observed: emits `cmpb $0, (%r11,%rbx); jne .LBB0_3` ignoring speculative_load_hardening!
```

### 3. `LLVM-ADV-02b` — ARM64 `SimpleLoopUnswitch` Ignores `speculative_load_hardening` (`CWE-208`)
```llvm
define void @unswitch_ignores_slh(i1 zeroext %sec, ptr %out, i64 %n) nounwind speculative_load_hardening {
entry:
  %mask = select i1 %sec, i8 -1, i8 0
  %z = icmp eq i64 %n, 0
  br i1 %z, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %ni, %loop ]
  %p = getelementptr inbounds i8, ptr %out, i64 %i
  %v = load i8, ptr %p, align 1
  %m = and i8 %v, %mask
  store i8 %m, ptr %p, align 1
  %ni = add nuw i64 %i, 1
  %c = icmp eq i64 %ni, %n
  br i1 %c, label %done, label %loop
done: ret void
}
```
```bash
opt -passes="default<O3>" -S llvm_adv_02b.ll -o -
# Observed: hoists mask into `br i1 %sec.fr, label %done, label %loop.preheader1`!
```

### 4. `LLVM-ADV-05` — RV64 Redundant Back-to-Back `fence rw, rw` on Adjacent `seq_cst` Store→Load
```llvm
define i64 @sc_double_fence(ptr %x, ptr %y, i64 %v) nounwind {
  store atomic i64 %v, ptr %x seq_cst, align 8
  %r = load atomic i64, ptr %y seq_cst, align 8
  ret i64 %r
}
```
```bash
llc -O3 -mtriple=riscv64-unknown-linux-gnu -mattr=+a,+m llvm_adv_05.ll -o -
# Observed: emits two consecutive `fence rw, rw; fence rw, rw` on BOTH RVWMO and +ztso!
```
