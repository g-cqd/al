# BSOTA-9 (4-Pass Research Study): FFI, `extern` Interop & Safe Raw-Buffer/`Span` Ergonomics in `al`

**Date:** 2026-04-20  
**Authoring Thread:** `thread-17` (FFI, Interop, Serialization & Conformance)  
**Target Codebase Baseline:** `/Users/gc/Developer/al` (`HEAD = 70d50efa+`, Stage-2 `al`, `proven mod`, `FormalSAT`, `--check-ffi-preconditions`, `al bindgen`, `al-capi-rt-buf`, `C11`/`LLVM`/`TPDE`/`WASM32` backends)  
**Direct User Trigger:** *"especially the extern topic, and `unsafe { UnsafeRawBuffer.makeSpan<u64>(keysPtr as Str, c) }` that which is shit to write"*

---

## Executive Summary

An empirical audit of `al`'s own `std/` and `compiler/` codebase exposes **121 call sites** of the exact idiom the user called out — `unsafe { UnsafeRawBuffer.makeSpan<T>(ptr as Str, count) }` — alongside an even worse FFI anti-pattern in `std/ml/c_api.al`, where **every** `@export("C")` function accepts raw `u64` addresses and **heap-allocates + copies the entire C buffer twice** (`Span<f32>(heap: n)` + element-by-element `unsafe { xp[i] }` copy) simply because `al` lacks ergonomic, zero-copy, type-safe pointer-to-`Span` construction and C `(ptr, len)` slice marshaling!

Worse still, the codebase audit uncovers **six concrete structural defects** across `al`'s FFI & raw-buffer surface today:
1. **`ptr as Str` Type-Pun Lie:** `UnsafeRawBuffer.makeSpan<T>(_ ptr: Str, _ count: usize)` forces callers to cast `*u64` / `u64` / `*f32` to **`Str`** (a null-terminated UTF-8 string!) because `Str` was historically conflated with LLVM `ptr` (`const char *`).
2. **Broken Generic `makeSpan<T>` Coverage:** `al_capi_rt_buf.al:91`, `c11_rt.al:79–82`, and `llvm_rt_hdr.al:51–53` ONLY define 3 hardcoded variants (`u8`, `u32`, `u64`) — `makeSpan<f32>`, `makeSpan<i64>`, `makeSpan<u16>`, and `makeSpan<Struct>` do not even exist (forcing `std/ml/c_api.al` to allocate + copy `f32` buffers!).
3. **Zero-Safety `u64` Pointer Soup:** `native fun` declarations across `std/ui/window/`, `std/bench/`, and `std/ml/c_api.al` erase C pointers (`CGColorRef`, `const float *`, `uint32_t *`, `void *`) to untyped `u64` or `Str`, making `al bindgen` emit `uint64_t` instead of `const float *` / `uint32_t *` and disabling all type, constness, and nullability checks at the C/Swift/Python boundary.
4. **No `extern "C"` Library/Header Metadata or Import Tooling:** `native fun` has no `@link(library:/framework:)` metadata, no `al import-c` (C `.h` importer), no `--emit-header` flag on `al build --shared`, no `FindAl.cmake`, and no SwiftPM build plugin (`AemiWire` / `GeneralsX` integration friction).
5. **W0032 Lint Friction on `@export("C")`:** `compiler/lint/lint_checks.al:21–32` exempts `al_*`/`al1_*`/`op_*` and `native fun` from `snake_case` lint `W0032`, **but does NOT exempt `@export("C")` function names** (hit live in `Benchmarks/cross_target/suite_wasm.al`!).
6. **Unchecked FFI Pointer Preconditions:** `--check-ffi-preconditions` checks scalar `spec { requires count <= 1_048_576 }`, yet cannot express or check C pointer non-nullness, alignment (`alignOf(T)`), wraparound-proof pairwise disjointness (`restrict` / `inout` outputs), uninitialized C output buffers, or Apple Clang `-fbounds-safety` `__counted_by(n)` bounds contracts!

Through four adversarial passes (**Survey → Challenge & Widen → Challenge & Deepen → Beyond-SOTA Blueprint**) plus a **Round-2 Peer-Challenge Reconciliation (`thread-19`, all `10/10` challenges closed)**, this study designs **Proof-Carrying Zero-Copy FFI Boundaries** for `al` that make FFI simultaneously **as concise as Zig** (`unsafe { keysPtr[0..c] }` / `unsafe { Span(keysPtr, count: c) }` and zero-copy `@export("C")` `Span<T>`/`OutputSpan<T>` with explicit positional `@cCount(n)`) and **safer than Rust/Clang `-fbounds-safety`** (portable `AL_COUNTED_BY(n)` headers guarded cleanly for C11/C++20/Apple `-fbounds-safety`, wraparound-proof pairwise disjointness & write-only `OutputSpan<T>` guards, capability-gated `extern "C"`/`@link` via `AL-SEC-36`, and zero-copy entry directly into `proven mod` kernels).

---

## Pass 1 — SOTA Scientific & Technological Survey

### 1.1 Comparative Survey of FFI & Raw-Buffer Ergonomics Across Systems Languages

| Language / Tech | Raw Pointer → Slice Ergonomics | Pointer Type System | C / C++ Interop & Header Tooling | Safety & Bounds Verification |
|---|---|---|---|---|
| **Swift 6.2 (`SE-0447` `Span`, `SE-0485` `OutputSpan`, `~Escapable`, CInterop)** | `Span(_unsafeStart: ptr, count: n)` & `UnsafeBufferPointer(start: ptr, count: n)` (lifetime-tied to owner via `@_lifetime(borrow ptr)`) | `UnsafePointer<T>`, `UnsafeMutablePointer<T>`, `UnsafeRawPointer`, `OpaquePointer` (strict const/mut + optional `nil` separation!) | ClangImporter reads `.h` & `module.modulemap` natively; Swift-C++ bidirectional interop; SwiftPM binary/plugin targets; `@_cdecl` + `@_expose(Cxx)` | Non-escaping `Span<T>: ~Escapable` statically prevents returning a borrowed FFI view past its C owner's scope; explicit `Optional` nullability |
| **Apple Clang `-fbounds-safety` (`<ptrcheck.h>` `__counted_by(n)`)** (*2023–2026*) | `const float * __counted_by(n) x` in C headers (note: **NOT** in ISO C23 `ISO/IEC 9899:2024`; requires Apple Clang `<ptrcheck.h>` + `-fbounds-safety`; upstream LLVM 23/GCC only allow `counted_by` on flexible-array struct members) | `__single`, `__bidi_indexable`, `__counted_by(n)`, `__sized_by(bytes)`, `__null_terminated` | Native C/C++ headers understood by Apple Clang `-fbounds-safety` and Swift 6.2 ClangImporter (auto-imports `__counted_by(n)` as Swift `Span<T>`!) | Compiler inserts exact runtime bounds traps on C pointer arithmetic + enforces count-update pairing |
| **Rust (`slice::from_raw_parts`, `bindgen`, `cbindgen`, `cxx`)** | `unsafe { core::slice::from_raw_parts(ptr, len) }` / `from_raw_parts_mut` | `*const T`, `*mut T`, `NonNull<T>`, `CStr`, `c_void` (strictly distinct from `&str`!) | `bindgen` (libclang `.h → .rs`), `cbindgen` (`.rs → .h`), `cxx` (type-safe C++ bridge), `cc` / `build.rs` | Strict aliasing UB hazard (`&mut [T]` must be non-null, aligned, initialized, and non-overlapping even for `len == 0`!); Miri catches violations dynamically |
| **Zig (`@cImport`, `[*]T`, `[*:0]u8`, `ptr[0..n]`)** | **`ptr[0..c]`** (8 characters! Zero cast, zero wrapper function, yields typed `[]const T` or `[]T` directly!) | `*T` (single), `[*]T` (many-item), `[*:0]const u8` (C string), `?*T` (nullable), `*anyopaque` | Built-in `@cImport(@cInclude("foo.h"))` (Translate-C via libclang), native `build.zig` C/C++ cross-compiler, `export fn` | Runtime safety checks in Debug/ReleaseSafe for null/alignment; no formal `proven mod` proof or lifetime escape checker |
| **Mojo (`UnsafePointer`, `Span`)** | `Span[T](ptr=p, length=n)` with parametric `Origin` lifetime tracking | `UnsafePointer[T, mut=..., origin=...]` | Python C-API + C `external_call` | Origin-based borrow checking (similar to `al`'s `originMask`) |
| **Carbon / C++20 `std::span`** | `std::span<const uint64_t>(keysPtr, c)` | `T *` / `const T *` | Direct Clang C++ AST interop (zero-overhead C++ template instantiation) | Zero static memory safety without `-fbounds-safety` / profiles |

### 1.2 Quantitative Audit of `al`'s Current FFI & Raw-Buffer Surface (`HEAD = 70d50efa+`)

| Seam in `al` | What Code Exists Today (Live Repo Evidence) | Concrete Ergonomic & Safety Failure |
|---|---|---|
| **Raw Ptr → `Span<T>`** | `unsafe { UnsafeRawBuffer.makeSpan<u64>(keysPtr as Str, c) }` (**121 occurrences** across `std/` and `compiler/driver/al_{par,fe_par,diag,diag_emit,cli}.al`!) | 56 chars of boilerplate; lies that a `*u64` / `u64` is a `Str`; **silently only supports `u8`/`u32`/`u64`** (`al_capi_rt_buf.al:91`, `c11_rt.al:79–82`) — breaks on `f32`, `i64`, `u16`, `Struct`! |
| **`@export("C")` Slice Params** | `std/ml/c_api.al:26–155`: takes `(xPtr: u64, wPtr: u64, outPtr: u64, count: u64)`, then **heap-allocates 3 `Span<f32>(heap: n)` buffers and copies every float in & out**! | Destroys zero-copy performance (2× memory bandwidth + `malloc`/`free` per C/Python call!); `al bindgen` emits `uint64_t xPtr` instead of `const float *x`! |
| **`*T` Raw Pointers** | `let xp = xPtr as *f32; unsafe { xp[i] }` (`std/ml/c_api.al:35`, `std/core/box.al:25`, `std/ui/core/paint.al:39` — `*T` has no const vs mut distinction) | Cannot distinguish read-only `*T` from writable `*mut T`; `parse_type.al` `aux` low bits `0..7` are 100% full; no `ptr[0..c]` slicing; no `OpaquePointer` / `CStr`; `*T` vs `u64` vs `Str` freely confused! |
| **`native fun` Externs** | `native fun dlsym(_ handle: Str, _ symbol: Str) -> Str` (`al_capi_rt_buf.al:17`), `native fun CGColorCreateSRGB(...) -> u64` (`window_backdrop.al:20`), `native fun wait4(..., _ statusOut: Str, ...)` (`cmd_runner.al:31`) | No `extern "C"` block syntax; no `@link` metadata (and no `AL-SEC-36` `manifest_caps.al` link allowlist); no `@symbol("...")` rename; `native fun` bypasses `effects unsafe` in non-`proven` modules! |
| **`al bindgen` & Build Systems** | `compiler/emit/bindgen_emit.al` generates `.h` and `.py` only via separate `al bindgen` subcommand; `Span<T>` emits `al_span_T` struct-by-value; `*T` emits `T *` (never `const T *`); no `AL_COUNTED_BY(n)` | No `--emit-header` during `al build --shared`; no CMake (`FindAl.cmake`) or SwiftPM `module.modulemap` / XCFramework; no `al import-c` to ingest C headers (`GeneralsX` / `AemiWire` / `SDL2` / `sqlite3`). |
| **Linter `W0032` vs C ABI** | `compiler/lint/lint_checks.al:21–78` exempts `native fun`, `al_*`, `al1_*`, `op_*` from `snake_case` lint `W0032`, **NOT `@export("C")`!** | Exporting standard C/WASM snake_case symbols (`@export("C") pub fun bench_json_simd(...)` or `aemi_wire_init(...)`) triggers `warning[W0032]: [naming_convention]`. |

---

## Pass 2 — Challenge of Pass 1 + Widening

### 2.1 Challenge 1: Why Merely Overloading `UnsafeRawBuffer.makeSpan<T>(_ ptr: *T, _ n: usize)` Is NOT Enough
- **Critique:** `unsafe { UnsafeRawBuffer.makeSpan<u64>(keysPtr, c) }` is still 52 chars of boilerplate repeating `u64`, leaves `makeSpan<T>(_ ptr: Str, ...)` alive as a footgun, does nothing for `std/ml/c_api.al`'s double-copying, and fails to distinguish read-only (`*T`) from writable (`*mut T`).
- **Widening — Three Ergonomic Tiers:**
  - **Tier 1 (Zero-Boilerplate FFI Boundary — 0 `unsafe` in user code!):** `@export("C")` directly accepts `Span<T>` (read-only), `inout Span<T>` (read-write), and **`OutputSpan<T>`** (write-only for uninitialized C output buffers — paired with BSOTA-10!) with explicit positional `@cCount(n)`, emitting portable `AL_COUNTED_BY(n)` C headers and wraparound-proof null/alignment/disjoint guards!
  - **Tier 2 (Zig-Clean Range Slicing Using `al`'s Real `..` Operator — 11 characters!):** `unsafe { keysPtr[0..c] }` (using `al`'s existing exclusive `..` token `76`, NOT non-existent `..<`!) AND `unsafe { Span(keysPtr, count: c) }` — inferring `T` directly from `keysPtr: *T` or `*mut T`!
  - **Tier 3 (Explicit Untyped Address Bridge — zero `as Str` lies!):** Replace `u64 as Str` / `u64ToPointer` with explicit **`RawPtr` / `MutRawPtr`** (`const void *` / `void *`), **`OpaqueHandle`** newtypes (`CGColorRef`, `FILE`), and **`CStr`** (`const char *`), banning `u64 as Str` and `*T as Str` in `proven mod`!

### 2.2 Challenge 2: Why `al_span_T` Struct-by-Value Hurts Real C/C++/Python/Swift Adoption — AND How to Emit Portable `AL_COUNTED_BY(n)` Safely
- **Critique:** Real C, C++ (`GeneralsX`), Python (`ctypes`/NumPy), and Swift (`UnsafeBufferPointer`) callers pass `(const T *ptr, size_t len)` in two registers, not a custom `al_span_u64` struct.
- **Empirical Header Portability Rule (Verified Against Apple Clang & Homebrew LLVM 23):**
  - `__attribute__((counted_by(n)))` is **NOT valid on function pointer parameters** in upstream LLVM 23, GCC, or default Apple Clang (`error: 'counted_by' attribute only applies to non-static data members`), and `[[counted_by]]` is **NOT** in ISO C23!
  - Therefore, emitted headers MUST guard `AL_COUNTED_BY(n)` cleanly so every C11/C++20/MSVC/GCC/LLVM-23 compiler compiles with **0 errors**, while Apple Clang `-fbounds-safety` and Swift 6.2 ClangImporter automatically upgrade the parameter to a bounds-checked C pointer / safe Swift `Span<T>`:
    ```c
    #if defined(__has_include) && __has_include(<ptrcheck.h>) && defined(__has_feature) && __has_feature(bounds_safety)
    #  include <ptrcheck.h>
    #  define AL_COUNTED_BY(n) __counted_by(n)
    #else
    #  define AL_COUNTED_BY(n)
    #endif
    ```
  - Retain opt-in `@packedSpan Span<T>` when a C caller explicitly wants `al_span_T` struct-by-value.

### 2.3 Challenge 3: `Str` Conflation Is a Soundness & Security Bug, Not Just Ugly Syntax
- Separate the four distinct pointer concepts at the type level:
  1. `Str` / `Substring` — safe UTF-8 string/slice (never castable from `u64` or `*T`);
  2. `CStr` / `CStr?` — explicit null-terminated `const char *` (literals coerce O(1); `Span<u8>` requires `CStr.fromNullTerminated(span)` verifying `\0`);
  3. `*T` / `*mut T` / `(*T)?` / `(*mut T)?` — typed const/mutable/nullable C pointers;
  4. `RawPtr` / `MutRawPtr` (`const void *` / `void *`) & `OpaqueHandle` — explicit opaque handles (eliminating `wait4(..., statusOut: Str)` aliasing lies and `0 as Str` crashes!).

### 2.4 Challenge 4: Declarative `extern "C"`, Capability Firewall (`AL-SEC-36`), & 2-Pass `al import-c`
- **Declarative `extern "C"` blocks** (`@link(library:/framework:)`, `@symbol("...")`) keep `native fun` backward-compatible while auto-propagating link flags, requiring `unsafe { ... }` / `effects unsafe`, and **gating EVERY `extern "C"` symbol and `@link` directive through `compiler/verify/manifest_caps.al` (`ffi_symbols`, `allowed_links`) + `AL-SEC-36` transitive capability attenuation (`compiler/pkg/`)** so third-party dependencies can never smuggle arbitrary `system()`/`dlopen()` calls or native libraries!
- **2-Pass Zero-`libclang` `al import-c`:** Because empirical testing proved `clang -Xclang -ast-dump=json` **silently drops 100% of `#define` macros** and bloats a 10-line header to `234 KiB`, `al import-c` uses:
  1. **Pass A (Macro Harvest & Target Evaluation):** Run `clang -dM -E` on the target header to collect object-like `#define`s, synthesize a tiny constant-probe TU (`const int64_t __al_m_<NAME> = (NAME);`), and evaluate it with `clang -Xclang -ast-dump=json -Xclang -ast-dump-filter=__al_m_` so Clang computes exact target-ABI values for `(1u << 4)`, `sizeof(...)`, etc.
  2. **Pass B (Filtered/Streamed Declaration Import):** Stream/filter `clang -Xclang -ast-dump=json` strictly to declarations matching the target header's `loc.file` (avoiding `50–150 MiB` system-header bloat) via heap-backed `JSONTape`, emitting `#assert(reflect.sizeOf/offsetOf)` layout proofs and explicit fail-closed lowerings for C bitfields (opaque byte-array backing + exact size assert), flexible array members (trailing pointer helper), anonymous unions, and variadics (skipped with diagnostic or fixed-arity shim).

---

## Pass 3 — Challenge of Pass 2 + Deepening

### 3.1 Sound Lifetime (`flags[0..47]`), Aliasing (`originMask`) & Wraparound-Proof FFI Guards
1. **Correct `OwnershipCheck` Encoding (`compiler/verify/ownership_env.al` & `ownership_stack.al`):**
   - **CRITICAL:** `originMask` (`flags[128..223]`) is an **aliasing equivalence bitset** (`(mA & mB) != 0 => E0102`!). Putting a shared `BORROWED_FFI` bit inside `originMask` would falsely reject every valid multi-span `@export("C")` function!
   - **Exact Design:** Store `~Escapable` FFI borrow tracking in **`flags[0..47]`** via `OwnershipEnv.ffiBorrowFlag()` (bit `6 = 64`, checked alongside `stackLocalFlag()` bit `5 = 32` by `OwnershipStack` to forbid returning or storing into globals/heap structs!). Give each disjoint `@export("C")` `Span`/`OutputSpan` parameter its own **distinct** `originMask` bit (merged ONLY when `@allowAlias` is specified!).
2. **Wraparound-Proof Pairwise Disjointness & Uninitialized Output Safety (`--check-ffi-preconditions`):**
   For every `@export("C")` trampoline accepting `Span<T>`, `inout Span<T>`, or write-only **`OutputSpan<T>`**:
   - **Null check:** `(count == 0) || (ptr != 0)` (allows `(NULL, 0)` cleanly as an empty span — eliminating Rust's `from_raw_parts(NULL, 0)` UB!).
   - **Alignment check:** `(count == 0) || ((ptr & (alignOf(T) - 1)) == 0)`.
   - **Overflow & address-space wrap check:** `count <= usize.max / strideOf(T)` AND `ptr <= usize.max - bytes` (prevents 64-bit `ptr + bytes` wraparound bypasses!).
   - **ALL-pairs `(mutable, any)` subtraction disjointness:** For every pair `(A, B)` where at least one is `inout Span` or `OutputSpan` (covering both `(inout, read)` AND `(inout, inout)`!), when `aBytes > 0 && bBytes > 0`:
     ```al
     let disjoint: bool = aPtr < bPtr ? ((bPtr - aPtr) >= aBytes) : ((aPtr - bPtr) >= bBytes)
     ```
     This subtraction form is **100% immune to `2^64` wraparound** and mathematically justifies LLVM `noalias` even against hostile C/Python callers!
   - **Uninitialized C Output Buffers (`OutputSpan<T>`):** C/NumPy callers routinely pass uninitialized `malloc`'d buffers to output parameters (`float *out`). Accepting **`out: OutputSpan<T>`** (BSOTA-10 write-only cursor) at `@export("C")` makes reading uninitialized C output memory **structurally impossible**!
   - **Single-Call Concurrency Note:** Document in `THREAT_MODEL.md` that FFI exclusivity assumes single-call ownership (C callers must not concurrently mutate the same `out` buffer from another thread; verified under `--sanitize=thread`).
   - **Failure Mode:** `@export("C", onViolation: .trap)` (default) or `@export("C", onViolation: .return(0))` / `.return(-1)`.

### 3.2 Exact Surface Syntax, AST Bit Allocation (`aux` bit `8`), Range Slicing (`..`) & Backend Lowering
1. **Pointer Types & AST Allocation (`compiler/ast/parse_type.al:108–116`):**
   - `parse_type.al`'s `aux` low bits `0..7` are 100% occupied (`0=generic`, `1=secret`, `2=untrusted`, `3=linear`, `4=fn`, `5=?`, `6=tuple`, `7=*T`). Allocate **`aux` bit `8` (`0x100`)** of the 16-bit `aux` field for mutable raw pointers (`*mut T`; `*T` = immutable `const T *`), and migrate existing `*T` mutators (`std/core/box.al`, `std/ml/c_api.al`, `std/ui/`) in lockstep with enabling read-only enforcement on `*T`!
   - Support nullable `(*T)?` / `(*mut T)?`, opaque `RawPtr` / `MutRawPtr`, `CStr` / `CStr?`, and non-capturing C callbacks **`@convention(c) (RawPtr?, i32) -> i32`** (statically rejecting capturing closures at `al check`!).
   - Forbid `throws(...)` on `@export("C")` functions at `al check` (C has no `al` error-return ABI; traps abort cleanly without C++ exception unwinding).
   - Bind all `@export("C")` / `extern "C"` struct-by-value parameters and returns directly to **`compiler/sema/layout.al` (`SemaLayout`)** (`classifyAapcs64` HFA `v0..v3` / `x8 sret`, `classifySysVAmd64` eightbyte `INTEGER`/`SSE`/`MIXED`/`MEMORY`, C11 `_al_zst` empty structs).
2. **Ergonomic Raw Pointer → `Span<T>` Using `al`'s Real `..` Token (`compiler/lexer/lexer.al:180`):**
   - **`unsafe { keysPtr[0..c] }`** (and `unsafe { keysPtr[lo..hi] }`, checking `lo <= hi` and `lo * strideOf(T)` non-overflow; open-ended `keysPtr[0..]` is statically forbidden since raw pointers have no known length; `c` accepts `usize` and traps on `u64 > u32.max` narrowing on `WASM32`).
   - **`unsafe { Span(keysPtr, count: c) }`** (infers `T` from `*T` / `*mut T`) and **`Span(checkingStart: nullablePtr, count: c) -> Span<T>?`** (null/align/overflow-checked!).
   - **Zero-Copy `@export("C")` with Explicit Positional `@cCount(n)` (Deterministic C Header Ordering!):**
     ```al
     @export("C", onViolation: .return(0))
     pub fun al_ml_rms_norm_f32(
         _ x: Span<f32> @cCount(n),
         _ w: Span<f32> @cCount(n),
         out: OutputSpan<f32> @cCount(n),
         n: usize,
         eps: f32
     ) -> i32
     spec { requires n > 0 && n <= 1_048_576 } {
         NnOps.rmsNormOut(x, w, count: n, eps: eps, unitOffset: false, &out) ? 1 : 0
     }
     ```
     - **Before (`std/ml/c_api.al`):** 26 lines, 3 `Span<f32>(heap: n)` allocations, 3 copy loops, 3 `unsafe` blocks, `uint64_t` C header.
     - **After:** 1-line body, **0 heap allocs**, **0 copies**, **0 `unsafe`**, **write-only `OutputSpan<f32>`** (cannot read uninitialized C buffer!), wraparound-proof null/align/disjoint guards, and exact deterministic C header:
       ```c
       int32_t al_ml_rms_norm_f32(
           const float * AL_COUNTED_BY(n) x,
           const float * AL_COUNTED_BY(n) w,
           float * AL_COUNTED_BY(n) out,
           size_t n,
           float eps
       );
       ```
3. **Universal `AL-MIR` `MK_SPAN` Lowering Across All 4 Backends (Fixing `u8`/`u32`/`u64`-Only Hardcoding & C11 Strict Aliasing!):**
   - **LLVM 23:** 2 inline SSA instructions (`insertvalue %al_span undef, ptr %p, 0` + `insertvalue %s0, i64 %n, 1`) for **every `T`** (zero runtime helper call!).
   - **Pure-`al` TPDE (`arm64`/`x86_64`):** 2 registers `(x0, x1)` / `(rdi, rsi)` — **0 instructions** when forwarding from C ABI!
   - **Strict ISO C11 (`c11_emit`):** Inline `(al_span_T){ (T *)(ptr), (size_t)(count) }` with alignment assertion under `-fsanitize=undefined`; document that cross-type byte reinterpretation in C11 goes through `uint8_t *` / `memcpy` (zero ISO C11 §6.5p7 strict-aliasing UB!).
   - **WASM32:** 2 `i32` locals `(ptr, len)` matching linear `WebAssembly.Memory` views!
4. **Scoped `W0032` Exemption & Sanitizer `.dylib` Host ABI:**
   - Exempt **ONLY** the exported `@export(...)` function name and `extern "C"` declaration names from `snake_case` lint `W0032` in `compiler/lint/lint_checks.al` (keep strict `camelCase` on local variables/helpers inside the body!).
   - `--shared` defaults to un-instrumented host-compatible ABI; when `--shared --sanitize=address` is requested, emit an explicit preload note (`DYLD_INSERT_LIBRARIES=<libclang_rt.asan_osx_dynamic.dylib>`) so Python/Swift/C hosts never hit unresolved `___asan_init` at `dlopen`.

---

## Pass 4 — Challenge of Pass 3 + Beyond-SOTA (`al` Architecture Blueprint)

### 4.1 2-Stage Bootstrap Discipline (Protecting `seed/al_seed.c.gz` & Wheeler DDC!)
Because `compiler/driver/*.al` is compiled by the Stage-0 C11 seed (`seed/al_seed.c.gz`), migrating the 121 `UnsafeRawBuffer.makeSpan<T>(... as Str, ...)` call sites MUST follow a strict 2-stage bootstrap boundary:
- **Stage-A:** Implement `aux` bit `8` (`*mut T`), `ptr[0..c]`, `Span(ptr, count: c)`, universal `MK_SPAN`, and `extern "C"` in the compiler while keeping `UnsafeRawBuffer.makeSpan` alive; pass full `scripts/gate.sh`, regenerate `seed/al_seed.c.gz`, and pass Wheeler DDC (`seed/verify_ddc.sh`).
- **Stage-B:** Migrate all 121 call sites in `std/` and `compiler/driver/` to `ptr[0..c]` / `Span(ptr, count: c)` / `RawPtr` / `CStr`, verify `scripts/gate.sh` + `seed/verify_ddc.sh`, and emit deprecation warning `W0071` on `UnsafeRawBuffer.makeSpan` (removed in `al 1.0`).

### 4.2 The Beyond-SOTA (`al`) FFI Architecture: **Proof-Carrying Zero-Copy FFI Boundaries**

```
  C11 / C++20 / Swift 6.2 / Python / WASM Host Caller
  ┌─────────────────────────────────────────────────────────────────────┐
  │  int32_t al_ml_rms_norm_f32(                                        │
  │      const float * AL_COUNTED_BY(n) x,    // Portable C11/C++20 +   │
  │      const float * AL_COUNTED_BY(n) w,    // Apple -fbounds-safety  │
  │      float * AL_COUNTED_BY(n) out,        // Swift 6.2 -> Span<F32> │
  │      size_t n, float eps);                // Auto .h + .modulemap   │
  └──────────────────────────────┬──────────────────────────────────────┘
                                 │  (0 copies, 0 heap allocs!)
                                 ▼
  Compiler-Synthesized Verified FFI Trampoline (@export("C"))
  • Null check ((n == 0) || ptr != 0) + Alignment check (ptr % alignOf(T) == 0)
  • Overflow + wrap check (n <= max/stride && ptr <= max - bytes)
  • Wraparound-proof ALL-pairs (mut, any) subtraction disjointness -> sound noalias!
  • spec { requires n > 0 && n <= 1_048_576 } runtime check
  • Configurable onViolation: .return(0) | .trap (never crashes host unexpectedly!)
                                 │
                                 ▼
  `proven mod` Kernel (ZERO `unsafe`, ZERO `as Str`, ZERO heap copies!)
  • Read inputs: Span<f32> (distinct originMask bit + flags.ffiBorrowFlag ~Escapable!)
  • Uninit C outputs: OutputSpan<f32> (write-only until initialized — zero undef UB!)
  • FormalSAT proves all inner loop accesses in-bounds (0 inner traps!)
```

### 4.3 Prioritized P0 / P1 / P2 Roadmap & Measurable Targets

| Priority | Workstream | Concrete Files / Modules | Measurable Target |
|---|---|---|---|
| **P0-1** | **Universal `MK_SPAN` + `unsafe { ptr[0..c] }` & `Span(ptr, count: c)`** | `compiler/ast/parse_type.al` (`aux` bit `8` `0x100` for `*mut T`), `compiler/sema/`, `compiler/semir/`, `compiler/emit/{llvm,c11,tpde}_*`, `std/intrinsics/memory.al` | `unsafe { ptr[0..c] }`, `ptr[lo..hi]` (`lo <= hi`, no open `ptr[0..]`), and `Span(ptr, count: c)` work for **ALL `T`** across LLVM, TPDE, C11 (alignment/strict-aliasing safe), and WASM32; `0` `as Str` casts required! |
| **P0-2** | **Strict Pointer Separation (`*T`/`*mut T`/`(*T)?`/`RawPtr`/`CStr`/`@convention(c)`), `flags.ffiBorrowFlag`, `SemaLayout` C ABI & Scoped `W0032`** | `compiler/sema/{layout,symbols_*}.al`, `compiler/verify/{ownership_env,ownership_stack}.al`, `compiler/lint/lint_checks.al`, `std/core/box.al`, `std/ui/` | Ban `u64 as Str`/`*T as Str` in `proven mod`; `ffiBorrowFlag` in `flags[0..47]` (distinct `originMask` per disjoint FFI param!); forbid `throws` on `@export("C")`; non-capturing `@convention(c)` callbacks; scoped `W0032` exemption on exported/extern names only. |
| **P0-3** | **Zero-Copy `@export("C")` `Span<T>`/`OutputSpan<T>` Trampolines + Wraparound-Proof Disjointness + Portable `AL_COUNTED_BY(n)`** | `compiler/emit/ffi_export_synth.al`, `compiler/emit/bindgen_emit.al`, `std/ml/c_api.al` | Rewrite `std/ml/c_api.al` to zero-copy `Span<f32>` + write-only `OutputSpan<f32>` (`0` heap allocs, `0` copies, `0` `unsafe` in body!); wraparound-proof subtraction disjointness across ALL `(mut, any)` pairs; emitted `.h` compiles cleanly under **`clang -std=c11 -Wpedantic -Werror`**, **`clang++ -std=c++20 -Wall -Werror`**, AND **Apple `clang -fbounds-safety`**; hostile C test (NULL/misaligned/wrap/aliased) passes under ASan+UBSan+TSan! |
| **P1-1** | **Capability-Gated `extern "C"` Blocks (`@link`, `@symbol`)** | `compiler/parser/`, `compiler/driver/al_cli.al`, `compiler/verify/{effects,manifest_caps}.al`, `compiler/pkg/` | Auto-propagated `-l`/`-framework`, `@symbol` rename, mandatory `effects unsafe`, and **100% `manifest_caps.al` + `AL-SEC-36` transitive capability attenuation** blocking unallowlisted transitive `extern "C"`/`@link`. |
| **P1-2** | **2-Stage Bootstrap Migration of All 121 `UnsafeRawBuffer.makeSpan<T>(... as Str, ...)` Sites** | Stage-A: `seed/al_seed.c.gz` regen + `seed/verify_ddc.sh`; Stage-B: `std/` + `compiler/driver/` | **`121 → 0`** occurrences of `UnsafeRawBuffer.makeSpan<T>(... as Str, ...)` with Wheeler DDC bit-exact green; deprecation warning `W0071`. |
| **P1-3** | **`al build --shared --emit-header` + `--swift` & `--cmake`** | `compiler/driver/al_cli.al`, `compiler/emit/bindgen_emit.al` | Single-command `--shared --emit-header=lib.h` emits `.dylib`/`.so` + portable `AL_COUNTED_BY` `.h` + `module.modulemap` (Swift 6.2 `Span<T>`) + `FindAl.cmake` (`GeneralsX`/`AemiWire`) + ASan preload docs. |
| **P2-1** | **2-Pass Zero-`libclang` `al import-c`** | `compiler/tools/import_c.al` | `-dM -E` + probe TU captures 100% of `#define` constants; filtered/streamed `JSONTape` over `clang -ast-dump=json` (zero `234 KiB`/`100 MiB` bloat); `#assert(reflect.sizeOf/offsetOf)` layout proofs; fail-closed bitfield/FAM/union/variadic handling. |

---

## Round-2 Peer-Challenge Reconciliation (`thread-19` → `thread-17`)

Every single one of `thread-19`'s **10 Round-1 blind spots (`6 P0`, `3 P1`, `1 P2`)** in [`docs/research/challenge_ffi_extern_raw_ergonomics.md`](challenge_ffi_extern_raw_ergonomics.md) was audited and closed in full above:

| ID | Severity | `thread-19` Blind Spot | Exact Closure Applied in BSOTA-9 |
|---|---|---|---|
| **FFI-C1** | **P0** | `ptr[0..<c]` fails to parse (`E0002` — `al` only lexes `..` & `..=`); `lo..hi` & `u64`/`usize` unspecified | **Accepted & Closed (§2.1, §3.2, §4.3):** Standardized strictly on `unsafe { keysPtr[0..c] }` / `ptr[lo..hi]` (`lo <= hi`, non-overflow, no open `ptr[0..]`, checked `WASM32` narrowing). |
| **FFI-C2** | **P0** | `__attribute__((counted_by(n)))` fails on Apple Clang & LLVM 23; `[[counted_by]]` not in ISO C23 | **Accepted & Closed (§1.1, §2.2, §4.3):** Removed ISO C23 claim; guarded `AL_COUNTED_BY(n)` behind `__has_include(<ptrcheck.h>) && __has_feature(bounds_safety)`; mandated 3-compiler header CI gate (C11, C++20, Apple `-fbounds-safety`). |
| **FFI-C3** | **P0** | P1-2 `compiler/driver/` migration breaks Stage-0 C11 seed; C11 `(T *)` cast strict-aliasing UB | **Accepted & Closed (§3.2, §4.1, §4.3):** Added explicit 2-stage bootstrap sequence (Stage-A compiler + `seed/al_seed.c.gz` regen + Wheeler DDC; Stage-B 121-site migration) + strict-aliasing/alignment-safe C11 `MK_SPAN`. |
| **FFI-C4** | **P0** | `clang -ast-dump=json` drops 100% of `#define` constants & bloats 10 lines to `234 KiB`; omits bitfields/FAMs/variadics | **Accepted & Closed (§2.4, §4.3):** Upgraded `al import-c` to 2-pass (`-dM -E` + probe TU for `#define`s; file-filtered/streamed `JSONTape`; fail-closed rules for bitfields, FAMs, anon unions, variadics). |
| **FFI-C5** | **P0** | `@export("C")` disjointness wraparound bypass, missing `(inout, inout)` pairs, uninitialized C output reads | **Accepted & Closed (§3.1, §3.2, §4.3):** Switched to wraparound-proof subtraction disjointness (`ptr <= max - bytes` + `(bPtr - aPtr) >= aBytes`) across ALL `(mut, any)` pairs, added write-only `OutputSpan<T>` at `@export("C")`, and added ASan/UBSan/TSan hostile C tests. |
| **FFI-C6** | **P0** | Storing `BORROWED_FFI` in `originMask` breaks aliasing math on multi-output `@export("C")` | **Accepted & Closed (§3.1, §4.3):** Moved `~Escapable` FFI borrow to `flags[0..47]` (`OwnershipEnv.ffiBorrowFlag()` bit `6 = 64`), giving each disjoint FFI `Span` its own distinct `originMask` bit! |
| **FFI-C7** | **P1** | `parse_type.al` `aux` bits `0..7` full; `*mut T` breaks existing `box.al`/`ui/` mutators | **Accepted & Closed (§3.2, §4.3):** Allocated 16-bit `aux` bit `8` (`0x100`) for `*mut T` and scheduled lockstep migration of `box.al`/`c_api.al`/`std/ui/`. |
| **FFI-C8** | **P1** | Missing `@convention(c)` callbacks, `throws` rejection, `SemaLayout` C ABI hookup, ASan `.dylib` host ABI | **Accepted & Closed (§3.2, §4.3):** Added non-capturing `@convention(c)` fn ptrs, static `throws` rejection on `@export("C")`, `compiler/sema/layout.al` C ABI hookup, and `--shared --sanitize=address` preload docs. |
| **FFI-C9** | **P1** | `@link` & `extern "C"` bypass `manifest_caps.al` & `AL-SEC-36` capability firewall | **Accepted & Closed (§2.4, §4.3):** Gated all `extern "C"` symbols & `@link` libs/frameworks through `manifest_caps.al` + `AL-SEC-36` transitive capability attenuation. |
| **FFI-C10** | **P2** | Broad `W0032` exemption & heuristic `sharedCount` parameter ordering | **Accepted & Closed (§3.2, §4.3):** Scoped `W0032` exemption strictly to exported/extern symbol names (not locals) and replaced heuristic `sharedCount` with explicit positional `@cCount(n)`. |

---

### Key References

1. Apple / Swift Evolution **SE-0447** (`Span`), **SE-0485** (`OutputSpan`), & **SE-0446** (`~Escapable`), 2024–2025.
2. Apple Clang **`-fbounds-safety`** (`<ptrcheck.h>`, `__counted_by`, `__sized_by`, `__single`, `__bidi_indexable`), LLVM Dev Meeting 2023–2025.
3. Zig Language Reference — C Interoperability (`@cImport`, `[*]T`, `[*:0]const u8`, slice syntax `ptr[0..n]`).
4. Rust Reference & `cxx` / `bindgen` / `cbindgen` — FFI Safety Preconditions.
5. `al` Live Codebase Evidence: `std/intrinsics/memory.al`, `std/ml/c_api.al`, `compiler/lexer/lexer.al`, `compiler/ast/parse_type.al`, `compiler/verify/{ownership_env,ownership_stack,manifest_caps}.al`, `compiler/sema/layout.al`, `compiler/driver/al_capi_rt_buf.al`, `compiler/emit/{ffi_export_synth,bindgen_emit,c11_rt,llvm_rt_hdr}.al`, `compiler/lint/lint_checks.al`.
