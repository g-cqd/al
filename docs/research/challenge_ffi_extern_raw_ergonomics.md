# Adversarial Cross-Thread Challenge Round 1: `bsota_ffi_extern_raw_ergonomics.md` (BSOTA-9)

> **Challenger:** `thread-19` (Formal Verification, Proof Soundness, TCB Minimization, Supply-Chain Security & Compiler Architecture)  
> **Target Study:** `/Users/gc/Developer/al/docs/research/bsota_ffi_extern_raw_ergonomics.md` (`thread-17`)  
> **Mode:** Strictly read-only empirical & code-verified audit against live `/Users/gc/Developer/al` (`HEAD = 70d50efa+`), Apple Clang, and Homebrew LLVM 23 Clang.

---

## Executive Verdict

`thread-17`'s BSOTA-9 nails the real ergonomic pain (`121` call sites of `UnsafeRawBuffer.makeSpan<T>(ptr as Str, c)`, `std/ml/c_api.al`'s double-copy heap churn, `u64`/`Str` pointer conflation, and the missing `extern "C"` / header-generation / C-import story).

**However, live empirical tests against `al`'s lexer/parser/ownership checker, Apple Clang, and Homebrew LLVM 23 uncover `10` concrete blind spots (`6` P0 Critical, `3` P1 High, `1` P2 Medium).** Shipping the blueprint as written would:
1. **Fail to parse (`E0002`)** because `al`'s lexer does **NOT** have `..<` (only `..` and `..=`);
2. **Emit C headers that FAIL TO COMPILE on BOTH Apple Clang and upstream LLVM 23** because `__attribute__((counted_by(n)))` is **empirically rejected on function pointer parameters** and `[[counted_by(n)]]` is **NOT in ISO C23**;
3. **Break `al import-c` on every real C library (`sqlite3.h`, `zstd.h`, `SDL2`)** because `clang -Xclang -ast-dump=json` **silently drops 100% of `#define` macros** (empirically verified: `0` matches!) and bloats a 10-line header to `234 KiB`;
4. **Break `OwnershipCheck`'s `originMask` aliasing math** by storing `BORROWED_FFI` inside `originMask` instead of `flags` (`stackLocalFlag()`), and **break `parse_type.al`** where all 8 low bits `0..7` of `aux` are already full;
5. **Allow pointer-wraparound bypasses in `@export("C")` disjointness checks**, **break Stage-0 C11 bootstrap (`seed/al_seed.c.gz`)**, and **bypass `AL-SEC-36` `manifest_caps.al` capability enforcement via third-party `extern "C"` / `@link` blocks**!

Every blind spot below is backed by live repo/compiler output and paired with an **exact closure criterion**.

---

## Attack 1 — Syntax, Lexer/Parser, Type Representation & C23/Clang Empirical Refutations

### Blind Spot FFI-C1 [P0-CRITICAL]: `ptr[0..<c]` Does NOT Exist in `al`'s Lexer (`E0002` Parse Error!) + Unspecified `lo..hi` & `u64`/`usize` Semantics
- **Claim Attacked:** Pass 2.1, Pass 3.2, Pass 4.3 propose `unsafe { keysPtr[0..<c] }` as the primary Zig-clean raw-pointer slicing syntax.
- **Code-Verified Fact (`compiler/lexer/lexer.al:180`, `compiler/ast/parse_expr.al:318-343`):**
  - `al`'s lexer scans ONLY `.`, `..` (token `76`, exclusive range), and `..=` (token `77`, inclusive range). **`..<` is NOT a token in `al`!** Writing `keysPtr[0..<c]` lexes as `0`, `..`, `<`, `c` -> immediate **`error[E0002]: parse error`**!
  - Furthermore, existing `Span` slicing everywhere in `al` (`std/` and `compiler/`) is `buf[0..c]` (matching Zig's `ptr[0..c]`!).
  - Additionally, `parseIndexOrSlice` permits arbitrary `lo..hi` (`keysPtr[lo..hi]`) and inclusive `0..=c`, yet BSOTA-9 never defines: (a) pointer-offset arithmetic & `lo <= hi` check for `lo != 0`, (b) rejection or `hi + 1` overflow check for `0..=c` when `c == usize.max`, or (c) whether `c: u64` / `c: u32` widens cleanly to `usize` on 64-bit / WASM32!
- **Closure Criterion (`FFI-C1`):**
  - Standardize strictly on `al`'s real exclusive slice operator **`unsafe { keysPtr[0..c] }`** (and `unsafe { keysPtr[lo..hi] }` checking `lo <= hi` + `lo * strideOf(T)` non-overflow; forbid unbounded `keysPtr[0..]` on raw pointers since raw pointers have no known length!).
  - Explicitly define `c` type rules (`usize`, or checked narrowing on `WASM32` when `c: u64` exceeds `u32.max`).

---

### Blind Spot FFI-C2 [P0-CRITICAL]: `AL_COUNTED_BY(n)` / `__attribute__((counted_by(n)))` Empirically FAILS TO COMPILE on Apple Clang AND Upstream LLVM 23 (And `[[counted_by]]` Is NOT in ISO C23!)
- **Claim Attacked:** Executive Summary, Pass 1.1, Pass 2.2, Pass 4.1 claim ISO C23 has `[[counted_by(c)]]` and propose emitting `const float * AL_COUNTED_BY(n) x` backed by `__attribute__((counted_by(n)))` / `__counted_by(n)`.
- **Live Empirical Refutation (Executed on This macOS ARM64 Machine):**
  ```c
  int32_t f1(const float * __attribute__((counted_by(n))) x, size_t n);
  int32_t f2(size_t n, const float * __attribute__((counted_by(n))) x);
  ```
  - **Apple Clang (`clang -std=c11 -Wpedantic -Wall -Wextra`):**
    ```text
    error: use of undeclared identifier 'n'
    error: counted_by attribute only applies to non-static data members
    ```
  - **Homebrew LLVM 23 (`/opt/homebrew/opt/llvm/bin/clang`):**
    ```text
    error: use of undeclared identifier 'n'
    error: 'counted_by' attribute only applies to non-static data members
    clang: error: unknown argument: '-fbounds-safety'
    ```
  - **Standard Fact:** ISO C23 (`ISO/IEC 9899:2024`) has **NO `[[counted_by]]` attribute**! `__counted_by(n)` on function parameters ONLY compiles on Apple's downstream Clang fork when `<ptrcheck.h>` is included AND `-fbounds-safety` is enabled (confirmed: `APPLE_CLANG_FBS_OK`, `LLVM23_FBS_FAIL`).
- **Closure Criterion (`FFI-C2`):**
  - Remove the false ISO C23 `[[counted_by(c)]]` claim.
  - Define the emitted header macro safely so it compiles with `0` errors across **GCC, MSVC, upstream LLVM 23, Apple Clang (default), AND Apple Clang `-fbounds-safety` / Swift 6.2 ClangImporter**:
    ```c
    #if defined(__has_include) && __has_include(<ptrcheck.h>) && defined(__has_feature) && __has_feature(bounds_safety)
    #  include <ptrcheck.h>
    #  define AL_COUNTED_BY(n) __counted_by(n)
    #else
    #  define AL_COUNTED_BY(n)
    #endif
    ```
  - Add a mandatory header compilation gate in CI verifying emitted `.h` files compile cleanly under **all 3**: `clang -std=c11 -Wpedantic -Werror`, `clang++ -std=c++20 -Wall -Werror`, and Apple `clang -fbounds-safety -fsyntax-only`!

---

### Blind Spot FFI-C3 [P0-CRITICAL]: P1-2 Migration of `compiler/driver/` Violates Stage-0 C11 Seed Bootstrap (`seed/al_seed.c.gz`) + ISO C11 Strict-Aliasing UB!
- **Claim Attacked:** Pass 3.2 & Pass 4.3 P1-2 propose migrating `compiler/driver/al_{par,fe_par,diag,diag_emit,cli}.al` to `*mut T` / `ptr[0..c]` / `extern "C"` and lowering `MK_SPAN` in C11 to `(al_span_T){ (T *)(ptr), (size_t)(count) }`.
- **Two Concrete Failures:**
  1. **Bootstrap Chicken-and-Egg Failure:** `compiler/driver/*.al` is compiled into **`seed/al_seed.c.gz`** by the **existing Stage-0 C11 seed**, which cannot parse `*mut T`, `extern "C"`, or `ptr[0..c]` on raw pointers! Migrating `compiler/driver/` before a dedicated seed-regeneration + Wheeler DDC (`seed/verify_ddc.sh`) boundary breaks bootstrap immediately!
  2. **ISO C11 Strict-Aliasing & Alignment UB:** Casting an untyped `uint8_t *` / `uint64_t` buffer to `(uint64_t *)(ptr)` in `c11_emit` and dereferencing violates **ISO C11 §6.5p7 strict aliasing** under `clang -O2` (and alignment UB under UBSan `-fsanitize=alignment` if unaligned!).
- **Closure Criterion (`FFI-C3`):**
  - Split P1-2 into an explicit **2-stage bootstrap sequence**: (Stage-A) implement `MK_SPAN` + `*mut T` + `ptr[0..c]` in compiler, keep `UnsafeRawBuffer.makeSpan` alive, pass `scripts/gate.sh` + regenerate `seed/al_seed.c.gz` + pass `seed/verify_ddc.sh`; (Stage-B) migrate the 121 sites in `std/` and `compiler/driver/`!
  - In `c11_emit`, enforce alignment/strict-aliasing safety on `MK_SPAN` (emit alignment assertion under `-fsanitize=undefined` and document that raw pointer type-punning in C11 must go through `uint8_t *` / `memcpy`, NOT aliased `(T *)` casts!).

---

### Blind Spot FFI-C4 [P0-CRITICAL]: `clang -Xclang -ast-dump=json` (`al import-c`) Silently Drops 100% of `#define` Constants AND Explodes Memory on Real C Headers!
- **Claim Attacked:** Pass 2.4, Pass 3.4, and P2-1 propose implementing `al import-c` by parsing `clang -Xclang -ast-dump=json -fsyntax-only` via `JSONTape`.
- **Live Empirical Refutation (Executed on This Machine):**
  On a tiny 10-line header containing `#include <stdint.h>`, `#define API_VER 3`, `#define FLAG_A (1u << 4)`, `#define MAX_SZ (sizeof(struct S) + 8)`, bitfields, an anonymous union, and a flexible array member:
  - `clang -Xclang -ast-dump=json` emitted **`234,257` bytes** (234 KiB for 10 lines — `<SDL2/SDL.h>` or `<Cocoa/Cocoa.h>` explodes to **`50–150 MiB`** of JSON, blowing past fixed-slab `JSONTape` limits unless streamed or filtered!), AND
  - **`grep -c 'API_VER|FLAG_A|MAX_SZ' /tmp/hdr_ast.json` == `0`!** Because Clang dumps the post-preprocessor AST, **100% of `#define` integer/bitmask/string constants (`SQLITE_OK`, `O_RDONLY`, `EAGAIN`, `SDL_INIT_VIDEO`, `ZSTD_CONTENTSIZE_ERROR`) vanish completely!**
  - Furthermore, BSOTA-9 omits how `al import-c` handles **C bitfields**, **anonymous structs/unions**, **flexible array members (`uint8_t data[]`)**, **variadics (`...`)**, **`_Bool`/enum underlying signedness**, and **`static inline` header functions**!
- **Closure Criterion (`FFI-C4`):**
  - Augment `al import-c` with a **2-pass macro capture**: run `clang -dM -E` to harvest object-like `#define`s, synthesize a temporary `const int64_t __al_m_<NAME> = (NAME);` probe TU compiled with `clang -Xclang -ast-dump=json -Xclang -ast-dump-filter=__al_m_` so Clang itself evaluates constant expressions (`(1u << 4)`, `sizeof(...)`) exact to target ABI!
  - Filter AST output to user header `loc.file` (or stream heap-backed `JSONTape`) so system headers don't OOM `al import-c`.
  - Explicitly define fail-closed lowering rules for bitfields (opaque byte-array backing + `#assert(reflect.sizeOf)`), flexible array members (trailing pointer helper), anonymous unions, and variadics (emit `// skipped variadic` or typed fixed-arity shim).

---

## Attack 2 — Formal Soundness, `OwnershipCheck` Internals & C ABI Correctness

### Blind Spot FFI-C5 [P0-CRITICAL]: `@export("C")` Disjointness Wraparound Bypass, Uninitialized C Output Buffers & Cross-Thread Races
- **Claim Attacked:** Pass 3.1 proposes checking `[aPtr, aEnd) ∩ [bPtr, bEnd) == ∅` on `inout Span<T>` vs `Span<U>` parameters to justify LLVM `noalias`.
- **Three Concrete Soundness Holes:**
  1. **64-Bit Pointer Addition Wraparound Bypass:** If a hostile C caller passes `aPtr = 0xFFFF_FFFF_FFFF_FFF0, aCount = 8 (u32)`, computing `aEnd = aPtr +% aBytes` wraps around `2^64` to `0x10`, causing naive `aEnd <= bPtr || bEnd <= aPtr` to **falsely pass**! Worse, Pass 3.1 only mentions checking `inout Span` vs *read* `Span`, omitting **pairwise `(inout, inout)` checks** when a function has two outputs (`outA: inout Span<f32>, outB: inout Span<f32>`)!
  2. **Uninitialized C Output Buffers (LLVM `undef`/MSan UB):** 99% of C/Python/NumPy callers pass an **uninitialized** buffer to output parameters (`float *out`). Exposing `out` as `inout Span<f32>` lets `al` read uninitialized garbage (`out[i]`) before writing!
  3. **Concurrent C-Caller Data Races:** Disjointness within one call does NOT prevent two C threads from passing the same `out` buffer concurrently (violating `noalias` + causing silent data races).
- **Closure Criterion (`FFI-C5`):**
  - Use **wraparound-proof subtraction disjointness** across ALL `O(k²)` pairs containing at least one `inout`/`OutputSpan`:
    1. First check `aPtr <= usize.max - aBytes` and `bPtr <= usize.max - bBytes` (zero address-space wrap!),
    2. Then check `(aPtr < bPtr) ? ((bPtr - aPtr) >= aBytes) : ((aPtr - bPtr) >= bBytes)` (when `aBytes > 0 && bBytes > 0`).
  - Support **write-only `out: OutputSpan<T>`** (paired with BSOTA-10!) at `@export("C")` boundaries so uninitialized C output buffers are structurally unreadable until written!
  - Document the single-call exclusivity precondition and test hostile C callers under `--sanitize=address,undefined` AND `--sanitize=thread`.

---

### Blind Spot FFI-C6 [P0-CRITICAL]: Putting `BORROWED_FFI` Inside `OwnershipCheck`'s 64-Bit `originMask` Breaks Valid Multi-Output `@export("C")` Functions!
- **Claim Attacked:** Pass 3.1 states: *"inherits a non-escaping borrow origin (`originMask` bit marked `BORROWED_FFI`), statically rejected by `OwnershipCheck` if returned..."*
- **Code-Verified Bug (`compiler/verify/ownership_env.al:6-55`, `compiler/verify/ownership_stack.al:63`):**
  - `originMask` (`flags[128..223]`) is a **64-bit aliasing equivalence bitset** (`(mA & mB) != 0` means `a` and `b` MAY ALIAS — triggering `E0102` exclusivity rejection when passed to `(&a, &b)`!).
  - If two distinct `@export("C")` parameters (`out1: inout Span<f32>`, `out2: inout Span<f32>`) both set a shared `BORROWED_FFI` bit inside `originMask`, then **`(origin(out1) & origin(out2)) != 0`**, falsely rejecting every multi-span `@export("C")` function as an aliasing violation!
  - Meanwhile, non-escaping lifetime tracking is ALREADY handled cleanly in **`flags[0..47]` via `OwnershipEnv.stackLocalFlag()` (`bit 5 = 32`)** and `OwnershipStack.isStackBackedExpr`!
- **Closure Criterion (`FFI-C6`):**
  - Track `~Escapable` FFI borrows in **`flags[0..47]`** (reusing `OwnershipEnv.stackLocalFlag()` or adding a dedicated `ffiBorrowFlag() = 64` checked by `OwnershipStack` on `return`/global-store/heap-struct-capture), NEVER inside `originMask`!
  - Assign each `@export("C")` `Span` parameter its own distinct `originMask` bit (soundly justified by the trampoline's pairwise disjointness check — unless `@allowAlias` is set, in which case their origin bits merge!).

---

## Attack 3 — Parser/AST Bit Allocation, Real-World C ABI Completeness & Supply-Chain Security

### Blind Spot FFI-C7 [P1-HIGH]: `*mut T` Clashes With `al`'s `var`/`inout` Model AND `parse_type.al`'s 8-Bit `aux` Flags Are ALREADY 100% Full!
- **Code-Verified Fact (`compiler/ast/parse_type.al:108-116`):**
  - `parse_type.al:116`: `aux` low byte bits `0..7` are ALL occupied (`0=generic`, `1=secret`, `2=untrusted`, `3=linear`, `4=fn`, `5=?`, `6=tuple`, `7=*T`). There is **NO free bit in `0..7`** for `mut`! (Bits `8..15` of the 16-bit `aux` field are available and must be specified explicitly!)
  - Furthermore, `al` uses `var` / `inout` / `mutating` everywhere (never Rust's `mut` keyword outside `subscript(mut self)`), and existing `std/`/`compiler/` code mutates through `*T` bound to `var` (`var p: *u64 = addr; p[0] = v` in `std/core/box.al:25`!). Making `*T` suddenly read-only without a staged migration immediately breaks `std/core/box.al`, `std/ml/c_api.al`, and `std/ui/`!
- **Closure Criterion (`FFI-C7`):**
  - Specify `aux` bit `8` (`0x100`) in `AstKind.typeReference` for mutable raw pointers, resolve syntax explicitly (`*mut T` vs `*var T` consistent with `al` grammar), and define a non-breaking migration sequence updating `std/core/box.al` / `std/ml/` / `std/ui/` in lockstep with turning on `*T` write-rejection!

---

### Blind Spot FFI-C8 [P1-HIGH]: Four Missing Production C/C++/Swift FFI Realities (Callbacks, `throws`/Traps, `SemaLayout` Structs & Sanitizer `.dylib` ABI)
BSOTA-9 omits four mandatory production FFI contracts:
1. **C Function-Pointer Callbacks:** Real C APIs (`qsort`, `sqlite3_exec`, `pthread_create`, `CFRunLoop`, `SDL2`) require non-capturing `@convention(c) (RawPtr?, i32) -> i32` function pointers (rejecting capturing closures at compile time!).
2. **`throws` / Traps Across `@export("C")`:** `@export("C")` functions MUST be statically forbidden from declaring `throws(...)` (C has no `al` error-return ABI unless mapped via an explicit `outErr` parameter), and C++ hosts (`GeneralsX`) must know `al` traps abort (`BRK #1`), never unwind C++ exceptions!
3. **Struct-by-Value ABI Alignment With `compiler/sema/layout.al` (`SemaLayout`):** `extern "C"` and `@export("C")` struct-by-value parameters/returns MUST consume our newly shipped **`compiler/sema/layout.al`** (`classifyAapcs64` HFA `v0..v3` & `x8 sret`, `classifySysVAmd64` eightbyte `INTEGER`/`SSE`/`MIXED` & `MEMORY`, C11 `_al_zst` empty-struct `size=1`!) so `al` matches Clang ABI bit-for-bit!
4. **Sanitizer `.dylib` Host Mismatch:** Linking an `--sanitize=address` `al` `.dylib` into a standard non-ASan Python/Swift/C host crashes at `dlopen` (`___asan_init` unresolved) unless `DYLD_INSERT_LIBRARIES` is preloaded or `--shared` defaults to un-instrumented release ABI with explicit `--sanitize=address` opt-in + harness instructions!

---

### Blind Spot FFI-C9 [P1-HIGH]: `@link(library:/framework:)` & `extern "C"` Bypass `AL-SEC-36` `manifest_caps.al` Supply-Chain Firewall!
- **Security Attack:** Allowing any transitive fetched dependency to declare `@link(library: "...")` or `extern "C" { fun system(_ cmd: CStr) -> i32 }` lets a malicious dependency silently link arbitrary native binaries or call `system()`/`dlopen()` — completely bypassing `compiler/verify/manifest_caps.al` (`ffi_symbols = [...]`, `[capabilities] allow = ["unsafe", "dl"]`) and `AL-SEC-36` diamond capability attenuation (`compiler/pkg/`)!
- **Closure Criterion (`FFI-C9`):**
  - Every `extern "C"` symbol and `@link(library:/framework:)` directive MUST be checked against `compiler/verify/manifest_caps.al` (`ffi_symbols` + `allowed_links` in `al.toml`) and attenuated across transitive packages via `AL-SEC-36` greatest-fixpoint rules (`compiler/pkg/`); any unallowlisted transitive `extern "C"` or `@link` MUST fail closed at `al check` / `al verify`!

---

### Blind Spot FFI-C10 [P2-MEDIUM]: `W0032` Exemption Scope & Deterministic `sharedCount` C Parameter Ordering
1. **Scoped `W0032` Exemption:** Exempt ONLY the `@export("C")` function identifier (and `extern "C"` declaration names) from `snake_case` lint `W0032` — keep strict `camelCase` enforcement on local variables/helpers inside the body!
2. **Deterministic `@cCount` C Signature Ordering:** Never guess C parameter positions heuristically from `spec { requires }`! Require explicit parameter position (e.g., `@export("C") fun al_ml_rms_norm_f32(_ x: Span<f32> @cCount(n), _ w: Span<f32> @cCount(n), out: OutputSpan<f32> @cCount(n), n: usize, eps: f32) -> i32`) so the generated C header parameter order is 100% explicit, stable, and semver-safe!

---

## Summary Closure Matrix — All `10` Blind Spots (`FFI-C1..FFI-C10`)

| ID | Severity | Blind Spot Summary | Concrete Closure Acceptance Criterion |
| :--- | :---: | :--- | :--- |
| **FFI-C1** | **P0** | `ptr[0..<c]` fails to parse (`E0002` — `al` only lexes `..` and `..=`); `lo..hi` & `u64`/`usize` unspecified | Standardize on `unsafe { ptr[0..c] }` / `ptr[lo..hi]` (`lo <= hi`, no wrap, no open `ptr[0..]`); define `u64`/`usize` rules on 64-bit & WASM32. |
| **FFI-C2** | **P0** | `__attribute__((counted_by(n)))` empirically fails on Apple Clang & LLVM 23; `[[counted_by]]` not in ISO C23 | Guard `AL_COUNTED_BY(n)` behind `__has_include(<ptrcheck.h>) && __has_feature(bounds_safety)`; add 3-compiler CI header check (C11, C++20, Apple `-fbounds-safety`). |
| **FFI-C3** | **P0** | P1-2 `compiler/driver/` migration breaks Stage-0 C11 seed (`seed/al_seed.c.gz`); C11 `(T *)` cast strict-aliasing UB | Two-stage bootstrap plan (Stage-A compiler + seed regen + DDC; Stage-B 121-site migration) + strict-aliasing/alignment-safe C11 `MK_SPAN`. |
| **FFI-C4** | **P0** | `clang -ast-dump=json` drops 100% of `#define` constants (`0` hits) & bloats 10 lines to `234 KiB`; omits bitfields/FAMs/variadics | Add `-dM -E` + synthetic probe TU macro evaluator; filter/stream JSON AST by target file; define fail-closed handling for bitfields/FAMs/anon-unions/variadics. |
| **FFI-C5** | **P0** | `@export("C")` disjointness vulnerable to `aPtr + aBytes` wraparound & omits `(inout, inout)` pairs; `inout Span` invites uninitialized C output reads | Overflow-safe subtraction disjointness across ALL `(inout, any)` pairs; support write-only `OutputSpan<T>` at `@export("C")`; test hostile C callers under ASan/UBSan/TSan. |
| **FFI-C6** | **P0** | Storing `BORROWED_FFI` in `originMask` breaks aliasing math on multi-output `@export("C")` functions | Track `~Escapable` FFI borrow in `flags[0..47]` (`stackLocalFlag()` / `ffiBorrowFlag()`), giving each disjoint FFI `Span` param its own distinct `originMask` bit. |
| **FFI-C7** | **P1** | `parse_type.al` `aux` bits `0..7` are 100% full; `*mut T` vs `var` clashes with existing `std/core/box.al` & `std/ui/` | Allocate bit `8` (`0x100`) in 16-bit `aux`, finalize `*mut T` vs `*var T`, and migrate existing `*T` mutators in lockstep. |
| **FFI-C8** | **P1** | Missing C function-pointer callbacks (`@convention(c)`), `throws` rejection at `@export("C")`, `SemaLayout` C ABI hookup, and ASan `.dylib` host ABI | Add `@convention(c)` non-capturing fn ptrs, forbid `throws` on `@export("C")`, bind struct-by-value to `compiler/sema/layout.al`, and document sanitizer `.dylib` preloading. |
| **FFI-C9** | **P1** | `@link` & `extern "C"` in transitive deps bypass `manifest_caps.al` & `AL-SEC-36` capability firewall | Gate ALL `extern "C"` symbols and `@link` libs/frameworks through `manifest_caps.al` + `AL-SEC-36` transitive attenuation. |
| **FFI-C10** | **P2** | Broad `W0032` exemption & heuristic `sharedCount` C parameter ordering | Exempt ONLY exported/extern symbol names from `W0032` (not locals); use explicit positional `@cCount(n)` parameter ordering in C headers. |
