# Adversarial Cross-Thread Challenge Round 1: `bsota_intrinsic_compiler_speed.md`

> **Challenger:** `thread-13` (Compiler Safety, Ownership/Aliasing, Multi-Backend Codegen LLVM/TPDE/C11, RAII, Incremental Builds & Huge-Scale Dependencies)  
> **Target Study:** `/Users/gc/Developer/al/docs/research/bsota_intrinsic_compiler_speed.md` (`thread-18`)  
> **Mode:** Strictly read-only audit against live `/Users/gc/Developer/al` codebase (`HEAD = e63006cb`, Apple M2 Pro macOS `arm64`, `pagesize = 16384`) + cross-study alignment audit against signed-off `bsota_compiler_safety_codegen.md`, `bsota_formal_verification_dx.md`, and `bsota_compilation_speed_huge_deps.md`.

---

## Executive Verdict

`thread-18`'s empirical profiling in `bsota_intrinsic_compiler_speed.md` is **extraordinarily valuable** — catching the live **`O(16,384)` `SemaQuery.*ByPrefix` hotspot (`225` top-of-stack samples, `~100 ms` on 230 files!)**, quantifying `dlopen(libLLVM)` (`15.3 ms`) and `ld_prime` (`44.3–61.1 ms`), proving `87%` of the 230-file warm seal hit is scalar `225 MiB/s` SHA-256, and confirming `O(F²)` `declareFileFns` churn (`23%` `malloc/free` samples in LLVM `-O2`).

**However, attacking the proposed Pass 3/4 architecture and P0–P2 roadmap against the real `al` codebase, Wheeler DDC C11 bootstrap, macOS ARM64 Mach-O/AMFI/dyld rules, heterogeneous Apple Silicon scheduling, and our signed-off Studies 1–6 reveals `11` concrete blind spots (`6` P0 Critical, `4` P1 High, `1` P2 Medium).**

Shipping `P0-SPD-1..P2-SPD-11` as currently specified would:
1. **Immediately break `seed/bootstrap.sh` & Wheeler DDC** (and `SIGILL` on non-`+sha2` Linux ARM64 CPUs) by putting `FEAT_SHA256` (`Simd4__sha256h`) inside `al_seal.al` / `al_cache.al`, when `compiler/emit/c11_*.al` has **zero** `Simd4`/`Simd16`/`sha256h` lowering;
2. **Deadlock/overflow above `4,096` structs** in `P0-SPD-1`'s fixed `4096`-slot `structPrefIdx`, miss **3 more `O(16,384)` prefix scans** in `ownership_linear.al` & `switch_exhaust.al`, and break same-name structs across packages;
3. **Re-introduce `CH-10` silent cache poisoning** in `P0-SPD-2`/`P1-SPD-5` (`ifaceDigest` omitting `private` fields of `pub struct`s, generic/`@inline(always)` bodies, `static let` values, and `symHasSecretBit`) AND split the compiler into two incompatible binary cache formats (`.almod` vs `.almeta`);
4. **Hit a `5,163`-LOC runtime/ABI wall in `P2-SPD-8`** (`std/compiler/tpde_arm64.al` is a 4-instruction `216`-LOC encoder; `binPool` has **zero** `FLAG_PROVEN_NO_OVF`/`FLAG_PROVEN_IN_BOUNDS` bits; importing `std/compiler/tpde_*.al` violates `W0207` C11-seed constraints);
5. **Break real macOS linking, `lldb`/unwind tables, external frameworks (`-lobjc`, `-framework Metal/AppKit`, `-lfoo`), and Wheeler DDC byte-exactness** in `P2-SPD-9`'s APFS-cloned `25%`-slack `TpdeMachO` patcher;
6. **Break `al test --check-leaks`, `pthread_key` TLS, external FFI, `±128 MiB` ARM64 `BL` range, and notarized hardened-runtime macOS binaries** in `P2-SPD-10`'s `TpdeJitArena`.

Below is every blind spot anchored to exact `file:line` facts, followed by concrete closure criteria.

---

## Attack 1 — C11 Seed Bootstrap, Portability & Cache Soundness (`P0`)

### Blind Spot IS-C1 [P0-CRITICAL]: `P0-SPD-3` (`FEAT_SHA256` in `al_seal.al`/`al_cache.al`) Breaks Wheeler DDC `seed/bootstrap.sh` & Crashes Non-`+sha2` ARM64 CPUs!

**`thread-18`'s Claim (`Executive Summary #3`, `P0-SPD-3`):**
> "Switch `DriverCache.sha256HexBytes` to ARMv8 hardware `FEAT_SHA256` (`2,200+ MiB/s`)... or inode/mtime + sampled BLAKE3/CRC32C..."

**Code-Verified Attack:**
1. **Wheeler DDC C11 Seed Breakage:** `grep` across `compiler/emit/c11_*.al` proves `al emit-c` has **ZERO** lowering for `Simd4__sha256h`, `Simd4__sha256h2`, `Simd4__sha256su0`, `Simd4__sha256su1`, or `Simd16`! Calling `Simd4.sha256h` inside `compiler/driver/al_seal.al` or `al_cache.al` immediately **breaks `seed/al_seed.c.gz` regeneration, `seed/bootstrap.sh`, and `seed/verify_ddc.sh`**!
2. **Linux ARM64 `SIGILL` Hazard:** `compiler/driver/al_capi_simd.al:148` emits unconditional `@llvm.aarch64.crypto.sha256su0/h` instructions. Unlike Apple Silicon (where `FEAT_SHA256` is mandatory), baseline ARMv8.0 Linux servers (`Raspberry Pi 4`, older Graviton/Ampere/QEMU targets without `+sha2`) raise **`SIGILL`** unless guarded by runtime `getauxval(AT_HWCAP) & HWCAP_SHA2`!
3. **Sampled Hashing Is Unsound (`Executive Summary #3`):** Suggesting *"sampled BLAKE3/CRC32C"* for `.alseal` output verification opens a trivial integrity bypass where a partial write or tampered page outside sampled offsets passes as a valid warm seal! Full streaming hardware SHA-256 over `2.0 MiB` is already **`~0.8 ms`** — there is zero reason to compromise full-file cryptographic integrity.
4. **Missed `al_seal.al:35` Linux ARM64 `stat` Bug:** `al_seal.al:35` reads x86-64 `st_mtim` offsets (`st[11..12]`) on Linux ARM64 (where `st_mtim` is `st[9..10]`) and omits `al.lock` + CLI target/sanitizer flags (`SC-C2`)!

**Closure Criterion (`IS-C1`):**
- Ban sampled/non-cryptographic seal hashing (always full streaming `64 KiB`-chunked SHA-256, removing the `4 MiB` cap).
- For hardware SHA-256 inside `compiler/driver/`, preserve 100% Wheeler DDC C11 seed compatibility via **either** (a) Darwin `CC_SHA256` from already-linked `libSystem.B.dylib` (`0 ms` `dlopen`, hardware `FEAT_SHA256` at `>2.5 GiB/s`, trivial 3-line C11 seed compatible extern!) + `getauxval(AT_HWCAP)`-guarded `FEAT_SHA256` / SHA-NI on Linux with pure scalar fallback for C11 seed & unsupported CPUs, AND (b) fix `al_seal.al:35` Linux ARM64 `st_mtim` (`st[9..10]`) + seal header completeness in the same P0 task.

---

### Blind Spot IS-C2 [P0-CRITICAL]: `P0-SPD-1` Fixed `4096`-Slot `structPrefIdx` Overflows/Hangs on Large Codebases, Misses 3 More `O(16,384)` Scans, and Collides Across Packages!

**`thread-18`'s Claim (`Pass 3.2 Algorithm 1`, `P0-SPD-1`):**
> "Insert a parallel `structPrefIdx: Span<u32>` of size `4096` power-of-2 open-addressed by `ownerPrefHash & 4095`... fixes all 4 `ByPrefix` queries in `compiler/sema/symbols_query.al:238,287,306,325`."

**Code-Verified Attack:**
1. **Hard-Cap Deadlock / Overflow Above `4,096` Structs:** A `5,000–10,000`-file monorepo (`bsota_compilation_speed_huge_deps.md` `S14`/`S15`) has **`> 4,096` struct/enum declarations**. An open-addressed table of fixed size `4096` either **hangs forever** when load reaches 100% or silently drops structs past entry 4,095 (causing false-negative `isNonSendableStructByPrefix == false` -> **soundness bypass**!).
2. **Missed 3 Additional `O(slots)` Linear Scans in `compiler/verify/` (`grep ByPrefix` Proof):**
   - `compiler/verify/ownership_linear.al:40` (`hasAutoReleaseByPrefix`) & `line 57` (`isLinearByPrefix`) — scanned on linear/RAII locals!
   - `compiler/verify/switch_exhaust.al:37` (`enumCaseCountByPrefix`) — scanned on every enum `switch`!
   None of these 3 were included in `P0-SPD-1`!
3. **Cross-Package Same-Name Struct Collision (`SC-C6`):** `compiler/sema/symbols_index.al:399` hashes only `nameToken` (`ownerToken: 0xFFFF_FFFF`). Once multi-package builds land (`P0-2` of Study 6), two packages defining `struct Token` collide in `structPrefIdx` unless keyed by `(pkgIdHash, ownerPrefHash)`!
4. **Zero-Cost Signature Preservation:** Adding a brand-new `structPrefIdx` parameter requires threading it through **23+ call sites** across `compiler/verify/` and `compiler/emit/` (`grep ByPrefix` shows 23 call sites!). Even cleaner: store the secondary prefix-index slot directly inside `syms` (or a dynamically sized `syms` tail region whose offset is stored in `syms` header) so **zero existing function signatures break** AND the table scales dynamically with `syms.count`!

**Closure Criterion (`IS-C2`):**
- Size the prefix hash index dynamically (`>= 2×` struct+enum count, bounded probe limit with fail-closed growth — never fixed `4096`), include **`ownership_linear.al:40,57` and `switch_exhaust.al:37`** in `P0-SPD-1` (converting ALL 7 `ByPrefix` linear scans!), and key entries by `(pkgIdHash, ownerPrefHash)` to stay compatible with Study 6 diamond packages.

---

### Blind Spot IS-C3 [P0-CRITICAL]: `P0-SPD-2` & `P1-SPD-5` (`ifaceDigest` & `.almod`) Re-Introduce `CH-10` Cache Poisoning AND Split Cache Formats (`.almod` vs `.almeta`)!

**`thread-18`'s Claim (`Pass 3.2 Algorithm 2`, `P0-SPD-2`, `P1-SPD-5`):**
> "`ifaceDigest(M)` = hash of `M`'s exported (`pub`) declarations only (type layouts, field names/types/offsets, function signatures, `spec` contracts, protocol conformances — zero private bodies, zero AST offsets!)... Persistent per-module `.almod` binary cache..."

**Code-Verified Attack:**
1. **`CH-10` Silent Cache Poisoning (Already Proven in Study 1 Round-1 Challenge!):**
   - Hashing only `pub` declarations while excluding:
     - **`private` fields of `pub struct`s** (which change `byteSize`, alignment, padding, and field offsets of every caller allocating the struct on stack!),
     - **Full normalized bodies of `pub` generic functions/methods, `@inline(always)` functions, and `pub macro`s**,
     - **Evaluated values of `pub static let` constants**,
     - **Transitive `symHasSecretBit` and `Codable` `@field(N)` attributes**,
     causes **silent cross-module ABI corruption, stale monomorphizations, and CT-6 bypasses**!
2. **`tokensDigest` Comment-Invariance vs Line-Number Diagnostics & Doctests:** If `tokensDigest(M)` ignores comments/newlines and `.almod` caches stale `tokPool` byte offsets, then adding 5 comment lines at the top of `M` produces **wrong `file:line` error locations** (off by 5 lines!) in `al check`/`al verify`/`al lsp` and skips `///` doctest updates!
3. **Architecture Fragmentation (`.almod` vs `.almeta` vs `.alcert`):**
   - Study 6 (`bsota_compilation_speed_huge_deps.md`, signed off by `thread-19`) defines **`.almeta`** (mmap-ready binary interface + `CH-10`-sound `ifaceHash` + `Section 3` generic/inline bodies + `Section 4` `AlCert` receipts inside atomic `obj/<key>/` CAS dirs).
   - Study 7 invents a separate **`.almod`** format caching raw `tokPool + astPool + SemaInterface + RUP proofs`. Maintaining two binary interface/cache formats guarantees drift and double maintenance!

**Closure Criterion (`IS-C3`):**
- Adopt the **exact `CH-10` sound `ifaceDigest(M)` definition** (including `private` fields of `pub struct`s, `SemaLayout`, `symHasSecretBit`, `pub` generic/`@inline(always)`/`pub macro` bodies, `pub static let` values, and `Codable` tags).
- Unify `.almod` into **Study 6's canonical `.almeta` format** (an optional per-module incremental section inside `obj/<key>/pkg.almeta`), and preserve exact line-offset mapping (or refresh line table on comment-only edits) so diagnostic `line:col` is never shifted!

---

## Attack 2 — True Zero-LLVM TPDE, In-Process Mach-O Linker & `MAP_JIT` (`P2`)

### Blind Spot IS-C4 [P0-CRITICAL]: `P2-SPD-8` (`binPool -> TpdeArm64`) Underestimates a `5,163`-LOC Runtime/ABI Wall, References Non-Existent `binPool` Proof Flags, & Violates Wheeler DDC!

**`thread-18`'s Claim (`Pass 3.2 Algorithm 4`, `Pass 4.1 #2`, `P2-SPD-8`):**
> "`TpdeArm64` (`std/compiler/tpde_arm64.al` extended to cover `binPool` opcodes `0..95`)... reads `FLAG_PROVEN_NO_OVF` & `FLAG_PROVEN_IN_BOUNDS` directly from `binPool`..."

**Code-Verified Attack:**
1. **`216` LOC vs `5,163` LOC Reality Gap:** `std/compiler/tpde_arm64.al` (`216` LOC) currently encodes only **4 instructions** (`ADD/SUB`, `ASRV/LSRV`, `B`, `RET`). Meanwhile `compiler/driver/al_capi*.al` is **`5,163` LOC** handling:
   - `%al_obj` (`512` B structs) + `%al_obj1..4` compact register structs + `sret`/`byval`,
   - `Span<T>` descriptors + `Span(heap:)` + `--check-leaks` (`al_capi_rt_buf.al`),
   - `throws(E)` / `regThrows` / `pthread_key` `_al_err_flag` TLS,
   - String interpolation (`al_capi_rt_interp.al`, `30 KB`),
   - Objective-C / Metal / AppKit runtime bridging (`al_capi_objc.al`, `22 KB`),
   - `Simd4` / `Simd16` / `AES` / `SHA256` / `PMULL` (`al_capi_simd*.al` + `al_capi_neon.al`, `62 KB`),
   - `Atomic<T>` LSE (`LDAR`/`STLR`/`CASAL` — used in `al_par.al` itself!), `async let`, and `msr DIT` (`post_ra_ct.al`)!
2. **Non-Existent Proof Flags in `binPool`:** `grep` across the entire repo confirms **`FLAG_PROVEN_NO_OVF` and `FLAG_PROVEN_IN_BOUNDS` do NOT exist anywhere in `compiler/` or `binPool`!** (`FLAG_PROVEN_NO_OVF` appears solely in a doc comment at `std/compiler/tpde_arm64.al:6`!).
3. **Cross-Study Architecture Conflict (`binPool` vs `AL-MIR`):** Both signed-off `bsota_compiler_safety_codegen.md` (`BSOTA-2`, `CH-4..7`) AND `bsota_formal_verification_dx.md` (`P1-0`) converged on **lowering `TPDE`, `LLVM`, and `C11` from ONE unified, monomorphized, exact-layout `AL-MIR`** (retiring `512` B `%al_obj`, unifying canonical IEEE-754/`MULH_U64`/`Simd16`/`Atomic`/`DIT`, and adding a `<= 16`-op trivial-leaf inliner so TPDE doesn't slow `std/` parsers `5–15×`!). Building a massive TPDE backend directly against legacy `binPool` (with 512 B `%al_obj` allocas!) creates dead throwaway code that has to be rewritten once `AL-MIR` lands!
4. **C11 Seed Violation:** `std/compiler/tpde_arm64.al` and `tpde_obj.al` use `pub static let` and `Span<u8> = [...]` (violating `W0207`), so importing them into `compiler/` breaks `seed/al_seed.c.gz`!

**Closure Criterion (`IS-C4`):**
- Explicitly align `P2-SPD-8` onto **`AL-MIR -> TpdeArm64 / TpdeX86_64`** (C11-seed-safe `compiler/tpde/`, `~10–11 KLOC`, covering the full `CH-4..7` intrinsic contract + `<= 16`-op leaf inliner + `FLAG_PROVEN_NO_OVF`/`FLAG_PROVEN_IN_BOUNDS` stamped by `AL-MIR` verification passes), with automatic transparent fallback to LLVM `-O0` for unsupported exotic features (e.g. ObjC bridging) rather than failing builds!

---

### Blind Spot IS-C5 [P0-CRITICAL]: `P2-SPD-9` (`TpdeMachO` `MH_EXECUTE` + APFS `clonefile` `25%`-Slack Patcher) Has 5 Fatal macOS ARM64, FFI & Determinism Blind Spots!

**`thread-18`'s Claim (`Pass 3.1 #1`, `Pass 3.2 Algorithm 4`, `P2-SPD-9`):**
> "`std/compiler/tpde_obj.al` upgraded to emit full `MH_EXECUTE` Mach-O with chained fixups against a pre-encoded `libSystem.B.dylib` symbol table + in-process `CodeDirectory`... APFS `clonefile(2)` + dirty-function atom patch (`25%` slack) + dirty-page `CodeDirectory` SHA-256 recompute + atomic `rename()`!"

**Code-Verified & OS-Verified Attack:**
1. **Scope Misestimate (`tpde_obj.al` = 1-Symbol Stub):** `std/compiler/tpde_obj.al` (`213` LOC) emits a 1-symbol `MH_OBJECT` with **zero relocations, zero symtab, zero `__DATA`/`__RODATA`, zero `LC_DYLD_CHAINED_FIXUPS`, zero `LC_MAIN`, zero `LC_BUILD_VERSION`, zero `LC_FUNCTION_STARTS`, zero `__unwind_info`**. Writing a full Mach-O executable linker (`MH_EXECUTE` + dynamic symbols + chained fixups + `__unwind_info` + export trie + `LC_CODE_SIGNATURE`) is `~5–8 KLOC` of tricky Apple-proprietary binary format engineering.
2. **Breaks Every App Using Frameworks / C Libraries / `--shared` / `ld -r` (`al_llvm_link.al:127-234`):** A pre-encoded `libSystem.B.dylib` table CANNOT link `-lobjc`, `-framework AppKit/Metal/QuartzCore/Foundation`, `-lm`, `-lpthread`, `-ldl`, `-dylib`, or user FFI `-lfoo` C libraries! Even `libSystem.B.dylib` itself lives in the macOS `dyld_shared_cache` with OS-version-specific re-export libraries (`libsystem_c`, `libsystem_kernel`, `libsystem_malloc`, `libsystem_pthread`).
3. **Slack-Overflow, `16 KiB` VM Page vs `4 KiB` CodeDirectory Page, & Unwind-Table Corruption:**
   - Verified live: macOS Apple Silicon `pagesize == 16384` (`16 KiB` segment alignment), while `LC_CODE_SIGNATURE` hashes `4 KiB` (`4096` B) pages (`588` hashes for `~/.local/bin/al`).
   - Whenever a 1-line edit adds a string literal in `__TEXT,__cstring`, grows a function `> 25%` slack, adds a new global in `__DATA`, or adds a new external symbol (changing `LC_DYLD_CHAINED_FIXUPS` / `__LINKEDIT` offsets), the APFS-cloned binary **cannot be patched in place** and must relink!
   - Patching code sizes without rebuilding `LC_FUNCTION_STARTS` + `__TEXT,__unwind_info` + DWARF **breaks `lldb`, crash stack traces, and `/usr/bin/sample`**!
4. **Breaks Bit-Exact Determinism & Wheeler DDC (`S12`):** An APFS-cloned binary patched with `25%` dead slack bytes and leftover bytes from prior edits is **NOT bit-identical** to a clean cold binary — directly contradicting Pass 3.1 Challenge 3 (*"bit-identical outputs across cold, warm, and incremental builds"*)!
5. **macOS-Only:** APFS `clonefile(2)` and `LC_CODE_SIGNATURE` do not apply to Linux ELF (`x86_64`/`aarch64`).

**Closure Criterion (`IS-C5`):**
- Scope `TpdeMachO` realistically:
  1. **Phase 1 (Immediate, Clean, Universal):** Pure-`al` TPDE emits standard relocatable `MH_OBJECT` / `ELF64` `.o` files (with `N_WEAK_DEF`/`STB_WEAK` for shared generics per `SC-C5`!) linked via `ld_prime` (macOS) / `lld` or `mold` (Linux) — works 100% with ALL frameworks, FFI `-lfoo`, `--shared`, DWARF/`lldb`, and Wheeler DDC!
  2. **Phase 2 (Optional Fast-Path for Pure-`libSystem` Dev Executables ONLY):** Direct `MH_EXECUTE` (using `LC_DYLD_CHAINED_FIXUPS` symbol-name binds, NEVER hardcoded addresses, with exact `16 KiB` segment / `4 KiB` `CodeDirectory` alignment, zero slack padding so outputs stay deterministic, and automatic fallback to `ld_prime`/`lld` whenever external `-l`/`-framework`/`--shared`/`-g` debug info is requested!). Clearly separate `--fast` dev-only APFS patch mode (if ever added) from deterministic release/DDC builds!

---

### Blind Spot IS-C6 [P0-CRITICAL]: `P2-SPD-10` (`TpdeJitArena` `MAP_JIT` for `al test`) Misses `--check-leaks`, Runtime Symbols, `±128 MiB` `BL` Range, & Hardened-Runtime Entitlements!

**`thread-18`'s Claim (`Pass 3.1 #2`, `Pass 3.2 Algorithm 4`, `P2-SPD-10`):**
> "Lower `binPool` directly into a `MAP_JIT` `TpdeJitArena`, resolve `libc`/`std` symbols via `dlsym(RTLD_DEFAULT)`, `sys_icache_invalidate`, call test entrypoints directly -> `< 8 ms` cold 1-file `al test`!"

**Code-Verified Attack (`al_llvm.al:318-355`, `al_capi_rt_buf.al:364`):**
1. **`--check-leaks` & Synthesized Runtime Helpers Missing from `RTLD_DEFAULT`:** `al_llvm.al:355` looks up `__al_bench_alloc_stat` and `al_capi_rt_buf.al:364` emits `pthread_key` TLS `_al_err_flag` + `__al_alloc`/`__al_free` + string formatting helpers directly into the JIT module. None of those exist in `dlsym(RTLD_DEFAULT)` unless `TpdeJitArena` links `al`'s runtime support library AND `dlopen`s any user `-lfoo` FFI dylibs!
2. **ARM64 `±128 MiB` `BL` Branch Range Overflow:** The macOS `dyld_shared_cache` sits gigabytes away from a freshly `mmap`'d `MAP_JIT` region; direct 26-bit ARM64 `BL` instructions **cannot reach `libc` symbols** — `TpdeJitArena` MUST emit a GOT/veneer stub table (`LDR x16, [pc, #off]; BR x16`) for all external calls!
3. **Notarized Hardened-Runtime macOS Entitlements & Thread Safety:** Under macOS Hardened Runtime (required for notarized distribution), `MAP_JIT` fails (`EACCES`) without `com.apple.security.cs.allow-jit`, and `pthread_jit_write_protect_np` is **per-thread** (any concurrent test worker spawning threads while writing JIT code requires strict write-then-seal synchronization before spawning test threads!).

**Closure Criterion (`IS-C6`):**
- Specify: (1) static in-process runtime symbol table (`__al_alloc`, `__al_free`, `__al_bench_alloc_stat`, `_al_err_flag` TLS, `std` shims) registered directly into `TpdeJitArena` so `al test --check-leaks` works identically to ORC LLJIT; (2) ARM64 indirect GOT/veneer stubs (`LDR x16` + `BR x16`) for out-of-range external `dlsym` targets; (3) write-seal-then-execute barrier before spawning test threads + automatic `TpdeMachO`/LLVM fallback when `MAP_JIT` returns `EACCES`.

---

## Attack 3 — Heterogeneous Cores, CT Inlining Safety, Pre-IR BCE Evidence & Cross-Study Alignment (`P1` / `P2`)

### Blind Spot IS-C7 [P1-HIGH]: `P0-SPD-4` Uncapping LLVM `-O2` Workers to `min(physCores, 16)` Hurts Tail Latency on Heterogeneous `6P+4E` Apple Silicon & Breaks `< 512 MB` RSS!

- **Attack:** On Apple M2 Pro (`6P + 4E`), E-cores are **`~3.2×` slower** than P-cores on LLVM `-O2` (`ScalarEvolution`/`RAGreedy`). Uncapping `chooseCoreCount` from `8` to `10` (or `16` on M3/M4 Max) hands late medium/large LLVM `-O2` shards to slow E-cores (creating tail stragglers while all P-cores sit idle) AND spikes concurrent LLVM heap memory (`10–16 × ~45 MiB = 450–720 MiB` Peak RSS — **violating Study 6's `< 512 MB` RSS ceiling**!).
- **Closure Criterion (`IS-C7`):** Use **tier-aware core caps**:
  - Lightweight front-end / TPDE / SHA-256 workers: `min(hw.physicalcpu, 16)` (all P+E cores).
  - Heavy LLVM `-O2`/`-O3` workers: cap at `min(hw.perflevel0.physicalcpu + 2, memBudgetMB / 50)` (e.g. `6–8` on M2 Pro `6P+4E`, `10–12` on M3/M4 Max) with `QOS_CLASS_USER_INITIATED` + LPT sorted largest-first so P-cores always pull the heaviest shards and E-cores only ever pull tiny tail shards!

### Blind Spot IS-C8 [P1-HIGH]: `P1-SPD-7` (`<= 600` IR Ops Inline Budget) Risks Silently Breaking `effects constant_time` (`W0206`)!

- **Attack:** In `std/crypto/`, `@inline(always)` on private CT helpers guarantees execution inside the caller's `DIT = 1` scope without per-call `msr DIT` flushes (`W0206`) or secret register spills across ABI calls. Silently clamping `@inline(always)` at `600` IR ops inside `effects constant_time` callers can cause silent CT-6 regressions or `PostRaCtCert` failures!
- **Closure Criterion (`IS-C8`):** Apply the `<= 600`-op inline cap to **non-CT** callers, while inside `effects constant_time` callers emit an explicit diagnostic (`W0211`) requiring either refactoring or `@inline(always, force)` — never silently de-inlining a CT leaf without verifying `DIT`!

### Blind Spot IS-C9 [P1-HIGH]: `P1-SPD-6` ("Pre-IR BCE Saves `400–800 ms` / `1.4–1.8×` on 230-File `-O2`") Is Unproven on `compiler/` & Missing Prerequisite `P1-0` (`AL-MIR`)!

- **Attack:** On the 230-file self-host compiler, `al verify` currently discharges only **`395` RUP proofs** across `4,861` functions (`0.08` proofs/fn), and Study 2 (`FV-C3`) proved `SemIR` does NOT yet lower loops/`if`/`PHI`s or feed LLVM codegen! Claiming `1.4–1.8×` (`400–800 ms`) speedup on 230-file `-O2` from pre-IR BCE before `AL-MIR` exists and without measuring how many trap blocks are actually eliminated in `compiler/` is premature.
- **Closure Criterion (`IS-C9`):** Explicitly gate `P1-SPD-6` on **Study 1/2's prerequisite `P1-0` (CFG+SSA `AL-MIR` wired into LLVM)**, and measure & report **actual trap-basic-block reduction (`%` of `llvm.trap` blocks eliminated)** on both `std/` (`suite.al`, `bench_ml_ext`) AND `230`-file `al_cli.al` before claiming `1.4–1.8×` on self-host `-O2`.

### Blind Spot IS-C10 [P1-HIGH]: `1,000`-File Row Contradicts Live `N = 1,050` Cliff & Unresolved Cross-Study Naming Conflicts

- **Attack:** Table 4.2 projects `"1,000-file Cold al check / --fast: ~95 ms / ~120 ms"` right next to the live **`1,024`-file / `4,096`-edge silent-drop cliff** (`al_cli.al`, `al_fs.al`, plus `16` hardcoded `1024`/`2048`/`4096` `makeSpan` caps in `al_fe_par.al` & `al_par.al` from `SC-C4`)!
- **Closure Criterion (`IS-C10`):** Add explicit cross-study dependency links to Study 6 (`P0-1` dynamic `DriverCtx` removing all `1,024`/`4,096` caps + realistic `4–12 KB/file` scale density from `SC-C11`), unify `.almod` -> **`.almeta`**, and unify `binPool -> TpdeArm64` -> **`AL-MIR -> TpdeArm64`**.

### Blind Spot IS-C11 [P2-MEDIUM]: `P2-SPD-11` CI Speed Gate Needs Instruction-Count + IR-Count Primary Assertions (Not Flaky Wall-ms)

- **Attack:** Wall-clock ms budgets on shared macOS/Linux CI runners flake under thermal throttling and neighbor noise.
- **Closure Criterion (`IS-C11`):** Make `P2-SPD-11`'s CI gate assert **deterministic `ri_instructions` (via `al-bench` / `kpc`), LLVM IR `Function` declaration count (`<= 25K` vs `1.1M` today!), `SemaQuery` probe count (`<= 2.0` avg), and peak `phys_footprint`**, reporting wall-ms as advisory telemetry!

---

## Summary Closure Matrix — All `11` Blind Spots (`IS-C1..IS-C11`)

| ID | Severity | Blind Spot Summary | Concrete Closure Acceptance Criterion |
| :--- | :---: | :--- | :--- |
| **IS-C1** | **P0** | `FEAT_SHA256` (`Simd4__sha256h`) in `al_seal.al`/`al_cache.al` breaks `seed/bootstrap.sh` (`c11_*.al` has 0 SIMD lowering) & `SIGILL`s on ARMv8.0 Linux; sampled seal hash is unsound; missed Linux ARM64 `stat` offset bug | Full streaming `64 KiB` SHA-256 (zero sampling); C11-seed-safe dispatch (`CC_SHA256` on Darwin + `AT_HWCAP`-guarded `FEAT_SHA256`/SHA-NI on Linux + scalar C11 fallback); fix `al_seal.al:35` Linux ARM64 `st[9..10]` + seal header completeness. |
| **IS-C2** | **P0** | Fixed `4096`-slot `structPrefIdx` overflows/hangs `> 4,096` structs; missed 3 more `O(16,384)` scans (`ownership_linear.al:40,57`, `switch_exhaust.al:37`); same-name cross-pkg collisions | Dynamically sized prefix index inside `SemaTable` (`>= 2×` struct+enum count, keyed by `(pkgIdHash, ownerPrefHash)`) covering ALL `7` `ByPrefix` linear scans without breaking 23+ caller signatures. |
| **IS-C3** | **P0** | `ifaceDigest(M)` omits `private` fields of `pub struct`s, generic/`@inline(always)`/`macro` bodies, `static let`, `symHasSecretBit` (`CH-10` cache poisoning); `.almod` duplicates Study 6's `.almeta`; comment-invariant `tokensDigest` shifts diag line numbers | Adopt `CH-10`-sound `ifaceDigest(M)`, unify `.almod` into canonical **`.almeta`**, and preserve/refresh exact line-offset tables so diagnostics & `///` doctests never drift. |
| **IS-C4** | **P0** | `P2-SPD-8` (`binPool -> TpdeArm64`) underestimates `5,163`-LOC `al_capi*.al` wall, cites non-existent `FLAG_PROVEN_NO_OVF`/`FLAG_PROVEN_IN_BOUNDS` in `binPool`, conflicts with `AL-MIR`, and violates `W0207` C11 seed | Target **`AL-MIR -> TpdeArm64/x86_64`** (C11-seed-safe `compiler/tpde/`, full `CH-4..7` intrinsic contract + `<= 16`-op leaf inliner + real `AL-MIR` proof flags) with transparent LLVM `-O0` fallback for ObjC/unsupported ops. |
| **IS-C5** | **P0** | `P2-SPD-9` (`TpdeMachO` `MH_EXECUTE` + APFS `25%`-slack patcher) breaks frameworks/FFI/`--shared`, `16 KiB` VM vs `4 KiB` `CodeDirectory`, unwind/`lldb` tables, slack overflow, Linux ELF, and Wheeler DDC bit-exactness | Phase 1: relocatable `.o` (`N_WEAK_DEF`/`STB_WEAK`) + `ld_prime`/`lld`/`mold`; Phase 2: optional deterministic zero-slack `MH_EXECUTE` (symbol-name chained fixups, `16 KiB`/`4 KiB` aligned) ONLY for pure-`libSystem` dev builds with auto-fallback to `ld_prime`/`lld`. |
| **IS-C6** | **P0** | `P2-SPD-10` (`TpdeJitArena`) breaks `--check-leaks` (`__al_bench_alloc_stat`), `pthread_key` TLS, external FFI, ARM64 `±128 MiB` `BL` range, and notarized macOS Hardened Runtime (`MAP_JIT` `EACCES`) | Register in-process runtime/leak-tracker/TLS symbol table into `TpdeJitArena`, emit ARM64 GOT/veneer stubs (`LDR x16; BR x16`), seal `W^X` before thread spawn, and fall back cleanly when `MAP_JIT` is denied. |
| **IS-C7** | **P1** | Uncapping LLVM `-O2` workers to `min(physCores, 16)` causes E-core tail stragglers on `6P+4E` Apple Silicon & breaches `< 512 MB` Peak RSS | Tier-aware caps: `min(physCores, 16)` for FE/TPDE/SHA-256, `min(pCores + 2, memBudgetMB / 50)` (`QOS_CLASS_USER_INITIATED` + LPT) for heavy LLVM `-O2`/`-O3` shards. |
| **IS-C8** | **P1** | `P1-SPD-7` (`<= 600` IR ops inline cap) risks silently de-inlining `effects constant_time` helpers (`W0206` / `DIT` loss) | Restrict auto-clamp to non-CT callers; emit explicit `W0211` / require `@inline(always, force)` in `effects constant_time` scopes. |
| **IS-C9** | **P1** | `P1-SPD-6` (`1.4–1.8×` `-O2` speedup from pre-IR BCE on 230-file compiler) unproven (`395` RUP proofs / `4,861` funs) & missing `P1-0` `AL-MIR` prerequisite | Gate `P1-SPD-6` on `P1-0` CFG+SSA `AL-MIR` wired into LLVM and validate with measured `llvm.trap` basic-block reduction on both `std/` and `al_cli.al`. |
| **IS-C10** | **P1** | `1,000`-file row omits live `1,024`-file / `4,096`-edge cliff (`al_cli`, `al_fs`, `al_fe_par`, `al_par`) and realistic `4–12 KB/file` density | Link explicitly to Study 6 `P0-1` (`SC-C4`) dynamic `DriverCtx` + `SC-C11` realistic density, unify `.almod`->`.almeta`, unify `binPool`->`AL-MIR`. |
| **IS-C11** | **P2** | Wall-ms CI gates flake under thermal/host load | Gate CI on deterministic `ri_instructions`, LLVM `Function` decl count, `SemaQuery` avg probes, and peak `phys_footprint` (wall-ms advisory). |
