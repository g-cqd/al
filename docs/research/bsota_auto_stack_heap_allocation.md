# Beyond-SOTA (BSOTA-10) 4-Pass Research Study: Automatic Stack-vs-Heap Storage, Small-Buffer Optimization & Escape-Driven Allocation APIs for `al`

**Date:** 2026-04-17 (Rev 2 — Post-Cross-Thread Adversarial Challenge Round 1, closing `CH-10-1..CH-10-10`)  
**Author:** `thread-19` (Formal Verification, Proof Soundness, Memory Safety & Compiler Architecture)  
**Mode:** Strictly read-only research & architecture blueprint (zero `.al` code modified).  
**User Question Addressed:**
> *"I wonder whether we could provide through `Array` or `OutputSpan` or anything else or new, APIs and tools that would automatically decide to put things on the heap or the stack and let the user allocate based on their need."*

---

## Executive Summary

Today `al` already possesses a strong foundation of low-level storage primitives (`Span<T>(stack: N)`, `Span<T>(heap: N)`, `Span<T>(mapped: N)`, zero-`_bzero` `OutputRawSpan(stack: N)` / `OutputSpan<T>(stack: N)`, `Array<T>`, `Box<T>`, `BumpArena`, `ObjectPool<T>`, `RegionSlab`), **plus** four unique compiler capabilities that no mainstream systems language combines:
1. `compiler/verify/ownership_stack.al` (`local struct` & stack-`Span` non-escape enforcement),
2. `compiler/semir/verify_octagon.al` (bounded ELINA Octagon + `TcbTnumCore` upper-bound proofs on `AL-MIR`),
3. `compiler/verify/budget_decode.al` (`Arm64BudgetDecode`: `___chkstk_darwin`-aware per-function & transitive call-DAG post-codegen stack verification), and
4. `compiler/semir/check_effects.al` (`SemEffectCheck`: unified interprocedural `EFF_ALLOC` / `EFF_REC` / `inCtScope` lattice + LLVM 23 `RTSan` runtime oracle).

Yet our code-verified audit reveals a **painful cliff between "always-stack constant `N`" and "always-heap dynamic `Array<T>`"**, plus a latent soundness/stack-budget bug in `C11ExprOps.spanCtorMode` (`capacity: N` checks element count `<= 4096` instead of bytes and is invisible to `OwnershipStack`!).

This 4-pass study (hardened through Round-1 adversarial challenge `CH-10-1..CH-10-10`) designs **Proof-Driven Hybrid Stack/Heap Allocation** for `al` — letting users either pick an explicit `StoragePolicy` (`.stack`, `.heap`, `.mapped`, `.arena(&a)`, `.inlineOrHeap(N)`) OR opt into `.auto` (via direct RAII `OutputSpan(auto:)` / `Span(auto:)`, `SmallArray<T, N>`, and target-aware `AL-MIR` escape promotion) with **mathematical guarantees** against hidden heap spills in `no_alloc` code, hostile FFI stack buffer overflows, `SmallArray<Secret>` Apple M1/M2 DMP cache-line co-location, derived-span spill UAFs, silent OOM lies, and worker-thread / WASM32 shadow-stack overflows.

---

## Baseline Code-Verified Audit of `al`'s Current Storage Ecosystem

| Component & File | Current Behavior (`al` HEAD) | Exact Strength | Concrete Gap / Hazard |
| :--- | :--- | :--- | :--- |
| **`Span<T>(stack:/heap:/mapped:/capacity:)`** (`compiler/emit/c11_expr_ops.al:214-237`, `compiler/emit/c11_raii.al:22-34`, `compiler/verify/ownership_stack.al:20-29`) | `stack: N` = fixed stack array; `heap: N` = `malloc` + RAII `AL_FREE_SPAN`; `mapped: N` = `mmap` + RAII; `capacity: N` = stack if literal `N <= 4096`, else heap | Zero-cost non-owning `(ptr, count)` view; `OwnershipStack` prevents `stack:` escape | **4 Live Gaps:** (1) `capacity: N` checks **element count `<= 4096`**, NOT byte size (`Span<Simd16>(capacity: 4096)` silently puts **`64 KiB`** on stack!); (2) `OwnershipStack.isStackCtorExpr` checks **`argCount == 1` & label `b"stack"` ONLY** — misses `capacity:` and any 2-arg ctor; (3) `isFilledCall` only tracks `.filled()`, not `.asSpan()`/`.asOutputSpan()`; (4) dynamic runtime `n` in `capacity: n` ALWAYS hits heap even when `n == 8`! |
| **`OutputRawSpan` / `OutputSpan<T>`** (`std/collections/output_span.al`, `393` LOC) | `pub local struct` with zero-`_bzero` `(stack: N)` (compile-time constant `N`) and `(buffer: Span<T>)`; `.filled()` returns `Span<T>` over `0..<count`; `.wipeAndReset()` volatile-zeroes `0..<count` | Structurally eliminates uninitialized reads AND upfront `_bzero`; `local struct` statically forbids frame escape | **Only accepts compile-time constant `N` for `(stack: N)`!** Zero runtime-sized `(auto: n)` stack-or-heap scratch mode and zero `(in: &arena)` constructor; generic `OutputSpan<Struct>` blocked on `R6-CONF-P0-4` / `BSOTA-9 P0-1` universal `load<T>`/`store<T>`. |
| **`Array<T>` (`[T]`)** (`std/collections/array.al`, `255` LOC) | `pub linear struct`; `init()` is lazy (`dataPtr = 0`), `init(capacity:)` and first `append()` ALWAYS call `UnsafeRawBuffer.alloc` (min 4 elements) + geometric `realloc` | Linear RAII cleanup; `MutableCollection` + `[1, 2, 3]` literals | **Always hits heap (`malloc`/`free`)** even for 4–16 non-escaping elements; zero Small-Buffer Optimization (SBO); zero custom allocator / `BumpArena` backing; unusable inside `effects no_alloc`. |
| **`Box<T>`** (`std/core/box.al`, `95` LOC) | `pub linear struct`; `Box<T>.create(v)` ALWAYS calls `UnsafeRawBuffer.alloc(bytes: 8)` | Deterministic single-owner heap slot without GC | Hard-coded `bytes: 8` + `u64`-only load/store (`R6-CONF-P0-4` / `BSOTA-9 P0-1` prerequisite for `Box<BigStruct>`!); never stack-promoted when non-escaping. |
| **`BumpArena` / `ObjectPool<T>` / `RegionSlab`** (`std/core/{arena,object_pool,region_slab}.al`, `741` LOC) | Verified `proven mod` bump cursor (`alignWords`), generational handle pool, and out-of-band guard-page secret slab | `O(1)` bulk teardown, ABA safety, StarMalloc/DisLog hardening | **Disconnected from `Array<T>` and `OutputSpan<T>`!** No shared `Allocator` protocol or `StoragePolicy` lets collections allocate from a `BumpArena` or `RegionSlab`. |
| **Const Generics & Generic Monomorphization** (`compiler/ast/parse_type.al`, `compiler/sema/symbols_meta.al:172`, `compiler/sema/layout.al`) | `parse_type.al` supports type params `<T>`, `<K, V>`, NOT `<T, const N: usize>`; `UnsafeRawBuffer.load/store/makeSpan` hardcoded to `u8`/`u32`/`u64` (`R6-CONF-P0-4`) | `SemaLayout` (`333` LOC) ready as single size/align/padding authority | **Explicit Blocking Prerequisites (`CH-10-2`):** Universal `AL-MIR` generic struct monomorphization (`R6-CONF-P0-4`) + universal `MK_SPAN`/`RAW_LOAD<T>`/`RAW_STORE<T>` (`BSOTA-9 P0-1`) gate typed `OutputSpan<Struct>(auto:)`, `Box<BigStruct>`, `InlineArray<T, N>`, and `SmallArray<T, N>`! |

---

## Pass 1 — State-of-the-Art (SOTA) Scientific & Technological Survey

### 1.1 Comparative Landscape: Automatic vs. Hybrid vs. Explicit Stack/Heap Allocation

| Language / System | Mechanism & API Surface | Decider (Who Picks Stack vs. Heap?) | Escape / Stack-Overflow Safety | Effect / Real-Time Compatibility | Key Weakness |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **LLVM `SmallVector<T, N>` & `SmallVectorImpl<T>`** (C++) | Inline `[N x T]` buffer + `BeginX` ptr initialized to `&inlineBuf[0]`; promotes to `malloc` when `size > N`; functions accept base `SmallVectorImpl<T>&` (erasing `N`) | User picks inline threshold `N`; runtime promotes to heap if `size > N` | **Move hazard:** moving `SmallVector` must patch `BeginX` (`if isSmall()`); raw pointers/iterators invalidated on spill or move | **Broken for `no_alloc`:** any `push_back` may silently `malloc`; no static proof that `size <= N` | Type-level `N` leaks into signatures unless erased via `SmallVectorImpl<T>&`; no compile-time stack-budget enforcement |
| **Rust `SmallVec<[T; N]>` / `ArrayVec<T, N>` / `TinyVec` / `allocator_api` (`bumpalo`)** | `ArrayVec<T, N>` (stack-only); `SmallVec<[T; N]>` (tagged union: inline vs heap ptr, safe on bitwise `memcpy` move!); `Vec<T, A: Allocator>` | User picks type (`ArrayVec` vs `SmallVec` vs `Vec<T, Bump>`) | Safe on move; Rust borrow checker statically prevents `let s = arr.as_slice(); arr.push(...)` UAF! | `ArrayVec` is `no_std`/no-alloc; `SmallVec` silently allocates on spill; no compiler stack-frame ceiling | Indexing `SmallVec` branches on `is_spilled()` unless caller borrows `&[T]`; `allocator_api` still unstable |
| **Swift 6.2 `InlineArray<N, T>`, `OutputSpan<T>`, `withUnsafeTemporaryAllocation`, SIL Stack Promotion** | `InlineArray<N, T>` (`SE-0453`, fixed value-type array); `OutputSpan<T>` (`SE-0485`, non-escaping write-only buffer); `withUnsafeTemporaryAllocation(of:capacity:)` (stack `alloca` `<= 1 KiB`, else `malloc`); SIL `StackPromotion` | Hybrid: explicit (`InlineArray`), scoped auto, AND compiler automatic (SIL `StackPromotion`) | `~Escapable` lifetime dependency prevents returning stack views; SIL caps promotion size | **SIL stack promotion is best-effort optimization only** — cannot satisfy a hard `no_alloc` / real-time contract! | `withUnsafeTemporaryAllocation` threshold (`~1 KiB`) is opaque; SIL promotion has no transitive call-graph stack-frame budget |
| **Go Compiler Escape Analysis** (`cmd/compile/internal/escape`) | Single syntax (`make([]T, n)`, `&S{}`); interprocedural escape graph puts non-escaping constant-size objects on goroutine stack | 100% compiler automatic (user has NO explicit `.stack` vs `.heap` annotation!) | Dynamic growable goroutine stacks (2 KiB -> 1 GiB) eliminate stack overflow | **Terrible for hard real-time / predictable perf:** a tiny refactor silently causes an escape -> heap alloc + GC pressure | Requires runtime-managed copying stacks + GC; zero explicit user control or compile-time `no_alloc` guarantee |
| **Zig `std.mem.Allocator` + `FixedBufferAllocator` + `StackFallbackAllocator(N)`** | Every allocating function takes explicit `allocator: Allocator` (with `alloc`, `resize`/`remap`, `free`); `StackFallbackAllocator(4096)` serves from `[4096]u8` stack buffer and falls back to `fallback_allocator` | 100% explicit user composition (caller controls storage strategy for entire callee subgraph!) | **Manual lifetime:** returning memory allocated from a caller's `StackFallbackAllocator` is a runtime UAF | Outstanding composability: passing `FixedBufferAllocator` guarantees zero heap | Verbose allocator plumbing everywhere; zero compile-time escape safety or `no_alloc` proof |
| **C++26 `std::inplace_vector<T, N>` & `std::pmr::monotonic_buffer_resource`** | `inplace_vector<T, N>`: fixed-capacity stack vector; `pmr::monotonic_buffer_resource(stackBuf, upstream)`: stack-first bump arena spilling to heap | Explicit user choice per container / memory resource | Manual lifetime (dangling `pmr::vector` if buffer resource dies first) | `inplace_vector` is hard real-time safe; `pmr` adds virtual dispatch per alloc/realloc | Virtual-call overhead in `pmr`; no static escape or stack-budget verification |
| **OCaml 5 (`local_` / OxCaml) & Koka (Perceus)** | `local_` mode allocates values on a parallel LIFO stack region and statically forbids escaping `local_` references; Perceus reuses uniquely-owned heap cells in-place | Explicit `local_` annotations (OxCaml) + automatic in-place reuse (Perceus) | **Type-system proven non-escaping** (closely mirrors `al`'s `local struct`!) | `local_` guarantees zero GC heap allocation; fails compile-time if value escapes! | OxCaml still needs GC for non-local objects; Perceus still allocates initially on heap |

---

## Pass 2 — Challenge of Pass 1 + Widening

Challenging Pass 1 ruthlessly exposes **six lethal illusions** of naive "auto stack-vs-heap" designs:

1. **Illusion 1 — "Hybrid containers can freely enter `effects no_alloc` / `@budget(maxHeapAllocs: 0)`." -> FALSE!**
   - Any hidden fallback to `malloc` when `count > N` carries **`EFF_ALLOC`** and trips `RTSan`. Furthermore, if static Octagon discharge removes the `malloc` call, **it MUST NEVER delete the bounds check** — otherwise a hostile C caller bypassing `requires` causes a **stack buffer overflow RCE (`CH-10-3`)**! Instead, replace the dead `malloc` branch with **`UnsafeRawBuffer.trap()`** (`0` `EFF_ALLOC`, `RTSan`-clean, fail-closed!).
2. **Illusion 2 — "Compiler automatic stack promotion is always safe across platforms." -> FALSE (`CH-10-7`)!**
   - macOS/iOS worker threads have **`512 KiB`** stacks, iOS `NEPacketTunnelProvider` has `50 MiB` RAM + tight thread stacks, and **`wasm32` default shadow stacks are only `64 KiB`–`128 KiB`**! Disjoint `switch` branches with uncolored entry-block `4 KiB` slots inflate frames by `8 × 4 KiB = 32 KiB` unless `@llvm.lifetime.start/end` enables LLVM `StackColoring` (`CH-10-1`)!
3. **Illusion 3 — "LLVM `SmallVector`'s self-referential `BeginX = &inlineBuf[0]` works in value-movable `al`." -> FALSE!**
   - Bitwise `memcpy` moves dangle self-referential pointers immediately. Movable `SmallArray<T, N>` MUST use tagged `heapPtr == 0` (move-safe!), while non-escaping `local` `OutputSpan(auto:)` / `Span(auto:)` CAN use a flat branchless `dataPtr`.
4. **Illusion 4 — "Taking `let s = arr.asSpan()` makes SBO zero-branch for free." -> FALSE Without Borrow Invalidation (`CH-10-5`)!**
   - If the user writes `let s = arr.asSpan(); arr.append(...)` (triggering a heap spill or realloc) and then reads `s[0]`, that is an **instant UAF** unless `OwnershipCheck` statically invalidates derived-origin spans whenever their owner mutates (AND provides scoped `arr.withSpan { s in ... }`)!
5. **Illusion 5 — "Stack vs. heap is transparent to `secret` / CT-6 / Apple Silicon DMP." -> FALSE (`CH-10-4`)!**
   - `secret`-tainted `n` in `(auto: n)` leaks secret length via stack-vs-heap timing (`W0209`).
   - Escape-promoting `Span(mapped:)` / `RegionSlab` / `Box<Secret>` silently drops `W0208` wipe-on-unmap/release unless mandatory `ConstantTime.wipe` is emitted on every exit path!
   - Placing `heapPtr` (a raw pointer!) and `inlineBuf` (secret bytes!) in the same 128-byte Apple M1/M2 cache line inside `SmallArray<Secret, N>` violates **`--split-secrets-dmp` (GoFetch DMP hazard!)**.
6. **Illusion 6 — "`withTemporaryBuffer` closures are trivial in P0." -> FALSE (`CH-10-10`)!**
   - Higher-order closures with mutable captures + typed `throws(E)` + `effects no_alloc` risk heap-allocating closure environments or blocking P0. **Direct RAII `OutputRawSpan(auto:)`, `OutputSpan<T>(auto:)`, and `Span<T>(auto:)`** work cleanly with `return`, `break`, `continue`, `try`/`throws`, and `C11Raii` with ZERO closure machinery!

---

## Pass 3 — Challenge of Pass 2 + Deepening (Exact Hardened `al` Designs)

### 3.1 The 5-Tier Unified Storage Ladder

| Tier | User API / Type | Where It Lives | Escapes Frame? | `effects no_alloc` Legal? | Per-Element Branch? | Best Use Case |
| :--- | :--- | :--- | :---: | :---: | :---: | :--- |
| **Tier 0: Explicit Stack Value** | `InlineArray<T, N>` (P1) / `Span<T>(stack: N)` / `OutputSpan<T>(stack: N)` | Stack / inline inside struct | Value copy (`InlineArray`, `W0072` warns `> 128 B`) / No (`Span`/`OutputSpan`) | **YES (Always)** | **0** | Fixed-size crypto states, small structs, `@budget(maxHeapAllocs: 0)` |
| **Tier 1: Direct RAII Auto Stack-or-Heap (P0!)** | `OutputRawSpan(auto: n, maxStackBytes: K)` / `OutputSpan<T>(auto: n)` / `Span<T>(auto: n)` | Entry-block `StackColoring` slot if `n * stride <= K` (default `4 KiB`), else RAII Heap | **No (`local`, enforced by generalized `OwnershipStack`)** | **YES iff Octagon proves `n * stride <= K`** (spill replaced by `trap()`) | **0** (flat `dataPtr`!) | Parsers, encoders, compressors, runtime-sized scratch buffers |
| **Tier 2: Hybrid Small-Buffer Collection (P1)** | `SmallArray<T, N>` (monomorphized via shared `N`-independent `SmallArrayCore`) | Inline stack up to `N`, promotes to Heap/Arena if `count > N` | **Yes (`linear`, move-safe!)** | **YES iff Octagon proves `count <= N`** (spill replaced by `trap()`, no unproven `inout`) | **0 via `withSpan`/`.asSpan()`** | AST child lists, HTTP headers, path segments, returned small vectors |
| **Tier 3: Explicit Arena / Slab / Mapped** | `Array<T>(in: &arena)` / `OutputSpan<T>(in: &arena, count: n)` / `Span<T>(mapped: n)` | Caller's `BumpArena`, `RegionSlab`, or `mmap` region | Tied to `originMask` / epoch-checked region | **YES for stack-backed `BumpArena`** (`FixedBufferArena`)! | **0** | Compilers, request-scoped servers, bulk `O(1)` teardown, DMA/secret slabs |
| **Tier 4: Explicit Heap + Target-Aware Escape Promotion (P2)** | `Array<T>` (`[T]`), `Box<T>`, `Span<T>(heap: n)` | Heap by default; **promoted to stack by `AL-MIR` escape pass** when all 6 formal gates pass | **Yes (`linear`)** | `EFF_ALLOC` (explicit heap contract; never silently fragile) | **0** | General application code — fast by default without manual annotations! |

---

### 3.2 Deep Design A (P0 — Zero Closure Overhead, Zero Parser Changes): Direct RAII `OutputRawSpan(auto:)` / `OutputSpan<T>(auto:)` / `Span<T>(auto:)`

```al
// Direct RAII — works cleanly with return, throw, break, continue, and C11Raii (zero closure captures!):
var out = OutputRawSpan(auto: neededBytes)                        // default maxStackBytes: 4096; traps on OOM
var out2 = OutputRawSpan(auto: neededBytes, maxStackBytes: 1024)  // custom stack ceiling
var out3 = try OutputRawSpan(auto: neededBytes, maxHeapBytes: 65_536) // fallible throws(AllocError), capacity==0 on fail
var scratch = Span<u8>(auto: neededBytes)                         // random-access read/write auto scratch
var arenaOut = OutputRawSpan(in: &myArena, count: neededBytes)    // explicit BumpArena backing
```

**Six Mandatory Soundness Invariants (Closing `CH-10-1`, `CH-10-2`, `CH-10-6`, `CH-10-10`):**
1. **Generalized `OwnershipStack` Escape Blocking (`CH-10-1`):** Update `compiler/verify/ownership_stack.al` to tag ALL stack-capable constructor labels (`stack`, `capacity`, `auto`, and `in` on stack-backed arenas) **regardless of `argCount >= 1`** (fixing the live `nodeAux(ast, expr) != 1` bug!), AND propagate `stackLocalFlag()` through `.filled()`, `.asSpan()`, `.asOutputSpan()`, subslices, ternaries, tuples, and struct literals!
2. **LLVM `StackColoring` + Per-Function Budget (`CH-10-1`):** Emit fixed-size entry-block `alloca [K x u8], align max(16, alignOf(T))` wrapped in exact **`@llvm.lifetime.start.p0` / `@llvm.lifetime.end.p0`** around the variable's lexical scope so LLVM `StackColoring` **overlays disjoint `if`/`switch` branch slots into ONE `4 KiB` slot** (preventing `8 × 4 KiB = 32 KiB` frame blowup!) — and verify total co-live frame size against `@budget(maxStackBytes:)`!
3. **Checked Byte-Size Multiplication & Alignment (`CH-10-1`):** Check `n <= (usize.max / strideOf(T))` before computing `nBytes = n * strideOf(T)` (trapping or throwing `AllocError.overflow` on multiplication overflow!), and align typed `OutputSpan<T>(auto: n)` to `max(16, alignOf(T))` (`Simd16<u8>`, `u128`, `f64`).
4. **Honest OOM Semantics — Zero Silent `capacity == n` Lies (`CH-10-6`):**
   - `n == 0`: NEVER calls `malloc(0)` (`isHeap = false, dataPtr = 0, totalCapacity = 0`).
   - Non-throwing `OutputRawSpan(auto: n)`: **traps immediately on `al_alloc == 0`** (consistent with `Span(heap:)` — never constructs `{ dataPtr: 0, totalCapacity: n }`!).
   - Fallible `try OutputRawSpan(auto: n, maxHeapBytes: lim) throws(AllocError)`: rejects `nBytes > lim` or `al_alloc == 0` with `throw AllocError.outOfMemory` / `.limitExceeded` (guaranteed `totalCapacity == 0` on error!).
5. **Unzeroed Struct Padding Protection (`CH-10-6`):** Because `OutputSpan<T>(auto:)` skips upfront `_bzero`, viewing `OutputSpan<T>.filled()` as raw bytes (`asRawBytes()`) is **statically permitted ONLY when `!SemaLayout.hasPadding(T)`** (or after zeroing padding on `append` for `@repr("C")` structs), preventing uninitialized stack garbage from leaking over FFI!
6. **Secret & ISO C11 Parity:** `SemIfcCheck` (`W0209`) forbids `secret`-tainted `n` in `(auto: n)`; `C11Raii` lowers `(auto: n)` to a fixed-size C11 entry array `uint8_t _al_auto_N[K];` (**zero C99 VLAs**, 100% `-std=c11 -Wpedantic -Werror`!) + conditional `AL_FREE_IF_HEAP` on every `return`/`throw`/`break`/`continue`/fallthrough!

---

### 3.3 Deep Design B (P1 — Gated on `R6-CONF-P0-4` + `BSOTA-9 P0-1` + Const Generics): `InlineArray<T, N>` & Move-Safe, DMP-Safe `SmallArray<T, N>`

**Explicit Blocking Prerequisites (`CH-10-2`):**
Before shipping generic `OutputSpan<Struct>(auto:)`, `Box<BigStruct>`, `InlineArray<Struct, N>`, or `SmallArray<Struct, N>`, land:
1. Universal `AL-MIR` generic struct monomorphization (`R6-CONF-P0-4`),
2. Universal `MK_SPAN` / `RAW_LOAD<T>` / `RAW_STORE<T>` for ALL `T` (`BSOTA-9 P0-1`), and
3. Integer const generics `<T, const N: usize>` with ISO C11 `N == 0` -> `_al_zst` lowering!

#### 1. `InlineArray<T, const N: usize>` + `W0072: large_value_copy` (`CH-10-8`)
- Exact `SemaLayout`: `size = N * stride(T)` (`1 B` `_al_zst` in C ABI when `N == 0`), `align = align(T)`, `hasPadding = hasPadding(T)`, always `effects no_alloc`.
- Linter **`W0072` (`large_value_copy`)**: warns when passing `InlineArray<T, N>` with `N * size(T) > 128 B` by value instead of `.asSpan()` or `inout`, preventing accidental multi-KiB `memcpy`s!

#### 2. Move-Safe, Code-Size-Factored, DMP-Safe `SmallArray<T, const N: usize>` (`CH-10-3`, `CH-10-4`, `CH-10-5`, `CH-10-8`)
- **Move-Safe Tagged Layout:** `heapPtr: u64` (`0 == inline`), `len: usize`, `heapCap: usize`, `inlineBuf: InlineArray<T, N>` (zero self-referential pointers -> 100% bitwise-move-safe!).
- **CT-6 / Apple M1/M2 DMP Protection (`CH-10-4`):**
  - **Reject `secret` element types in `SmallArray<T, N>`** at compile time (`error[E0215]: secret types forbidden in SmallArray due to GoFetch DMP pointer+secret cache-line co-location; use InlineArray<T, N> or RegionSlab`) — eliminating BOTH 128 B cache-line pointer-adjacent secret leakage AND `malloc`/`memcpy` secret spills outside guard pages!
- **Zero `.text` Code Bloat Across `N` (`CH-10-8`):**
  - Factor ALL cold heap growth/spill/shrink/copy logic into ONE `N`-independent helper `SmallArrayCore.spillAndGrow<T>(inlinePtr:, len:, heapPtr:, heapCap:, minCap:)` so instantiating `SmallArray<u32, 4/8/16/32/64>` shares ONE growth body (`<= 120 B` thin wrapper per `N`)!
- **Sound Borrow Invalidation on Spill (`CH-10-5`):**
  - Upgrade `OwnershipCheck` so **any mutating operation on an owning container (`arr.append`, `arr.clear`, `out.wipeAndReset`) statically invalidates all live `Span`s whose `originMask` derives from `arr`/`out`** (closing `let s = arr.asSpan(); arr.append(...); use(s[0])` UAF at compile time!), AND expose scoped `arr.withSpan { s in ... }` (once `@noescape` closures land)!
- **Fail-Closed Octagon Zero-Spill `no_alloc` Discharge (`CH-10-3`):**
  - When `SemOctagonPass` proves `arr.len <= N` at every `append` site (and `arr` is **NEVER passed `inout` to a callee without a proven `ensures` upper bound on `len`**!):
    1. Replace the unreachable `spillToHeap` (`malloc`) call with **`UnsafeRawBuffer.trap()`** (NEVER delete the `len < N` bounds check — so even a hostile C caller bypassing `requires` cleanly traps instead of overflowing the stack!),
    2. Discharge `EFF_ALLOC` in `SemEffectCheck` — passing `effects no_alloc`, `@budget(maxHeapAllocs: 0)`, AND LLVM 23 `RTSan` with 100% memory safety!

---

### 3.4 Deep Design C (P2-1): Non-Circular Target-Aware `AL-MIR` Escape Promotion (`opt_stack_promote.al`)

**Fixing Phase-Ordering Circularity & Multi-Target Support (`CH-10-4`, `CH-10-7`):**
Do NOT query post-RA `Arm64BudgetDecode` inside pre-codegen `AL-MIR`! Instead, run a **2-phase estimate-then-verify architecture**:
- **Phase 1 (Pre-Codegen `AL-MIR` `opt_stack_promote.al`):** Promotes a non-escaping `Array<T>` / `Box<T>` / `Span<T>(heap:)` ONLY when ALL **6 formal gates** pass:
  1. **Non-Escape Gate:** Pointer never escapes via return, heap/global store, escaping `inout`, opaque FFI, or `async let`.
  2. **Non-Recursive Gate:** `(effectiveEffects(fn) & EFF_REC) == 0`.
  3. **Loop-Safety Gate:** Outside loops OR hoisted to a single lifetime-scoped entry-block slot (NEVER dynamic `alloca` in a loop).
  4. **Byte-Size Upper-Bound Gate:** `SemOctagonPass`/`TcbTnumCore` proves `cap * SemaLayout.size(T) <= maxAutoStackBytes` (default `4 KiB`).
  5. **Pre-Codegen Target-Aware Transitive Stack Estimator (`CH-10-7`):** Sums `SemaLayout` local frame sizes + `256 B` spill margin over the non-recursive CSR call DAG against **target-specific ceilings**:
     - Desktop (`arm64-darwin` / `x86_64-linux`): **`32 KiB`** (or explicit `@budget(maxStackBytes:)`)
     - iOS Extension (`--target=ios-extension`): **`16 KiB`**
     - WebAssembly (`wasm32` 64 KiB shadow stack!): **`8 KiB`**!
  6. **Secret & Mapped-Region Exclusion Gate (`CH-10-4`):** **NEVER** stack-promote `Span(mapped:)` or `RegionSlab` allocations (preserving guard pages & unmap wiping); for any `secret`-tainted promoted `Array`/`Box`, emit mandatory `ConstantTime.wipe` on **every** exit path (`return`/`throw`/`break`), verified by `W0208` + `al cert-ct`!
- **Phase 2 (Independent Post-Codegen Verification):** `Arm64BudgetDecode` (plus `x86_64` `___chkstk_ms`/`__probestack` and `wasm32` `$__stack_pointer` decoders) independently verifies the final emitted machine code obeys `@budget(maxStackBytes:)`, failing CI if LLVM spilling ever breaks the pre-codegen margin!

---

### 3.5 Deep Design D (P2-2): Zero-Cost `Allocator` Protocol (`reallocateBytes`, Region Lifetime Safety & C11 ZST Stripping)

Closing `CH-10-9`:
```al
pub protocol Allocator {
    mutating fun allocateBytes(_ bytes: usize, align: usize) -> u64
    mutating fun reallocateBytes(_ oldPtr: u64, oldBytes: usize, newBytes: usize, align: usize) -> u64
    mutating fun deallocateBytes(_ ptr: u64, bytes: usize, align: usize)
}
```
- **`reallocateBytes` Included:** Allows `BumpArena` to extend the tip allocation in **`O(1)`** with zero copy and zero leaked slack!
- **Arena Lifetime & Reset UAF Safety:** `Array<T>(in: &arena)` / `OutputSpan<T>(in: &arena)` are tagged with the arena's `originMask` AND carry a `local` region lifetime (preventing escape past `arena`'s scope!), while `BumpArena.reset()` increments an epoch counter checked in debug/ASan builds AND invalidates derived `originMask` views in `OwnershipCheck`!
- **C11 ZST Field Elision:** `AL-MIR` strips zero-sized fields (`SystemAllocator`, `size == 0`) BEFORE `c11_emit` so `Array<T, SystemAllocator>` emits the exact `24 B` C11 struct layout (`-std=c11 -Wpedantic -Werror`, zero 0-byte struct members!).

---

## Pass 4 — Beyond-SOTA (`al` Architecture Blueprint & Roadmap)

### 4.1 Three Genuinely Beyond-SOTA Leaps
1. **BSOTA Leap 1 — Fail-Closed Proof-Discharged Zero-Spill Hybrid Allocation (`SmallArray` / `OutputSpan(auto:)` × `SemOctagonPass` -> `effects no_alloc` + `trap()`):** Discharges `EFF_ALLOC` and `RTSan` cleanly when `SemOctagonPass` proves `count <= N` (replacing dead `malloc` with `UnsafeRawBuffer.trap()` so even hostile C callers cannot overflow the stack!).
2. **BSOTA Leap 2 — Target-Aware Transitive-Stack-Budgeted Escape Promotion (`AL-MIR` Estimator × Post-RA Verification):** Respects `32 KiB` desktop, `16 KiB` iOS extension, and `8 KiB` `wasm32` shadow-stack ceilings, independently verified post-codegen by `Arm64BudgetDecode` (`___chkstk_darwin`) + `x86_64`/`wasm32` decoders!
3. **BSOTA Leap 3 — Unified Zero-Branch, Borrow-Invalidation-Safe View Erasure Across All 5 Tiers:** Every storage tier projects to `Span<T>` / `OutputSpan<T>` with compile-time owner-mutation invalidation (`CH-10-5`), zero-`_bzero` uninitialized safety, and CT-6/DMP secret hygiene!

### 4.2 Prioritized P0 / P1 / P2 Roadmap (With Explicit Prerequisites & Acceptance Criteria)

| Priority | Deliverable | Concrete Files & Blocking Prerequisites | Measurable Acceptance Target |
| :--- | :--- | :--- | :--- |
| **P0-1** | **Fix `Span<T>(capacity: N)` Byte-Size + Generalized `OwnershipStack` (`CH-10-1`)** | `compiler/emit/c11_expr_ops.al` (`N * SemaLayout.size(T) <= 4096`), `compiler/verify/ownership_stack.al` (all stack labels `stack`/`capacity`/`auto`/`in` for ANY `argCount >= 1`, plus `.filled()`/`.asSpan()`/`.asOutputSpan()`), negative reject fixtures `260..265` | **0** silent `64 KiB` stack surprises; **0** 2-arg `auto:` or `.asSpan()` UAR escapes (`6/6` reject fixtures pass!) |
| **P0-2** | **Direct RAII `OutputRawSpan(auto:)` / `Span<u8>(auto:)` (Zero Closures! `CH-10-1`, `CH-10-6`, `CH-10-10`)** | `std/collections/output_span.al`, `compiler/driver/al_capi_ops.al` (entry-block `alloca` + `@llvm.lifetime.start/end` for `StackColoring`, checked `n * stride` overflow, trap-on-OOM & fallible `try ... throws(AllocError)`), `compiler/emit/c11_raii.al` (zero VLAs!), `compiler/semir/check_ifc.al` (`W0209` rejects `secret n`) | **`0` mallocs** & `~1–2 ns` init for `n <= 4 KiB`; 8 disjoint `switch` branches color to **`4 KiB`** (NOT `32 KiB`!); **`0` leaks** on `n = 1 MiB` under ASan/LSan; **`0` silent OOM lies**; C11 `-Wpedantic` clean |
| **P0-3** | **Explicit Blocking Prereq (`CH-10-2`):** Universal `AL-MIR` Generic Struct Monomorphization (`R6-CONF-P0-4`) + Universal `MK_SPAN`/`RAW_LOAD<T>`/`RAW_STORE<T>` (`BSOTA-9 P0-1`) -> Typed `OutputSpan<T>(auto:)`, `Box<BigStruct>`, `OutputSpan(in: &arena)` | `compiler/sema/`, `compiler/driver/al_capi_rt_buf.al`, `std/core/box.al`, `std/collections/output_span.al`, `std/core/arena.al` | Full CI type matrix `{u8, u16, f32, f64, Simd16<u8>, EmptyStruct, Struct24B, NestedLinearStruct}` passes ASan+UBSan; `!SemaLayout.hasPadding(T)` enforced on `asRawBytes()` |
| **P1-1** | **Integer Const Generics (`<T, const N: usize>`) + `InlineArray<T, N>` + `W0072` (`CH-10-2`, `CH-10-8`)** | `compiler/ast/parse_type.al`, `compiler/sema/{symbols_meta,layout}.al`, `compiler/lint/lint_checks.al` (`W0072: large_value_copy > 128 B`), `std/collections/inline_array.al` (`N == 0 -> _al_zst` in C11) | Exact `SemaLayout`; `0` C11 `-Wpedantic` warnings on `N == 0`; `W0072` catches accidental `4 KiB` value copies |
| **P1-2** | **Move-Safe `SmallArray<T, N>` + Derived-Span Borrow Invalidation + Fail-Closed Octagon `no_alloc` (`CH-10-3`, `CH-10-4`, `CH-10-5`, `CH-10-8`)** | `std/collections/small_array.al` (shared `N`-independent `SmallArrayCore.spillAndGrow<T>`, CT-6 reject `secret` elements for DMP safety), `compiler/verify/ownership.al` (invalidate derived-origin spans on owner mutation), `compiler/semir/{verify_octagon,check_effects}.al` (DCE spill -> `trap()`, forbid unproven `inout` discharge) | **`0` UAR** on move or spill (`let s = arr.asSpan(); arr.append(...)` rejected at compile time!); hostile `@export("C")` `n = N + 1` traps cleanly (`0` stack overflow!); **`<= 120 B`** `.text` per `N`; passes `no_alloc` + `RTSan`! |
| **P1-3** | **`@noescape` Guaranteed-Inlined `withTemporaryBuffer<T>` & `arr.withSpan` (`CH-10-10`)** | `compiler/sema/` (`@noescape` zero-heap closure lowering supporting `throws(E)` & `no_alloc`), `std/collections/output_span.al` | **`0` closure heap allocs**; clean `try`/`throws` propagation |
| **P2-1** | **Target-Aware Pre-Codegen `AL-MIR` Escape Promotion + Post-RA Verification (`CH-10-4`, `CH-10-7`)** | `compiler/semir/opt_stack_promote.al` (6 gates incl. `32 KiB`/`16 KiB`/`8 KiB` `wasm32` ceilings, `mapped:`/`RegionSlab` exclusion, mandatory `W0208` wipe on promoted secrets), post-RA `Arm64BudgetDecode` + `x86_64`/`wasm32` verification, `al build --report-allocs` | Promotes `> 70%` of short-lived non-escaping `Array`/`Box` allocs with **`0`** circular phase deps, **`0`** `wasm32`/iOS stack overflows, **`0`** `W0208` secret regressions |
| **P2-2** | **Zero-Cost `Allocator` (`reallocateBytes`, Region Lifetime/Epoch Safety, C11 ZST Stripping) + `StackFallbackArena` (`CH-10-9`)** | `std/core/allocator.al`, `std/collections/array.al`, `compiler/emit/c11_emit.al` (ZST field elision) | **`24 B`** `Array<T, SystemAllocator>` (`0` extra bytes, C11 `-Wpedantic` clean); `O(1)` tip `reallocateBytes` in `BumpArena`; compile-time rejection of arena-reset / escaping `Array(in: &arena)` UAFs |

---

## Section 5 — Round-2 Peer-Challenge Reconciliation (`thread-17` `CH-10-1..CH-10-10`)

All `10` blind spots from `/Users/gc/Developer/al/docs/research/challenge_auto_stack_heap_allocation.md` were independently verified against the live codebase (`compiler/verify/ownership_stack.al:25-36`, `std/collections/output_span.al`, `compiler/emit/c11_expr_ops.al:214-258`) and are **CLOSED** in Rev 2:

| ID | Severity | Disposition | Exact Closure Incorporated Above |
| :--- | :---: | :--- | :--- |
| **CH-10-1** | **P0** | **Accepted & Closed** | Generalized `OwnershipStack` to ALL stack-capable labels (`stack`/`capacity`/`auto`/`in`) regardless of `argCount >= 1` + `.filled()`/`.asSpan()`/`.asOutputSpan()`; mandated `@llvm.lifetime.start/end` `StackColoring` (preventing `8 × 4 KiB` multi-branch blowup); added checked `n <= usize.max / stride(T)` overflow & `max(16, alignOf(T))` alignment (`§3.2`, `P0-1`, `P0-2`). |
| **CH-10-2** | **P0** | **Accepted & Closed** | Made universal `AL-MIR` generic struct monomorphization (`R6-CONF-P0-4`) + universal `MK_SPAN`/`RAW_LOAD<T>`/`RAW_STORE<T>` (`BSOTA-9 P0-1`) an explicit blocking prerequisite (`P0-3`), added C11 `N == 0 -> _al_zst` handling (`P1-1`), and required full `{u8..NestedLinearStruct}` ASan/UBSan matrix. |
| **CH-10-3** | **P0** | **Accepted & Closed** | Replaced DCE'd heap spill branch with fail-closed **`UnsafeRawBuffer.trap()`** (zero `EFF_ALLOC`, `RTSan`-clean, **zero stack buffer overflow RCE** even on hostile `@export("C")` `n = N + 1`!) and forbade `EFF_ALLOC` discharge across unproven `inout` calls (`§3.3`, `P1-2`). |
| **CH-10-4** | **P0** | **Accepted & Closed** | Added Gate 6 forbidding stack promotion of `Span(mapped:)`/`RegionSlab` + mandatory `ConstantTime.wipe` on all exits of promoted secrets (`§3.4`, `P2-1`), and rejected `secret` element types in `SmallArray<T, N>` (`E0215`) to eliminate Apple M1/M2 GoFetch DMP 128 B cache-line pointer+secret co-location (`§3.3`, `P1-2`). |
| **CH-10-5** | **P0** | **Accepted & Closed** | Added compile-time **owner-mutation invalidation of derived-origin spans** in `OwnershipCheck` (`let s = arr.asSpan(); arr.append(...); use(s[0])` rejected!) + scoped `arr.withSpan` (`§3.3`, `P1-2`, `P1-3`). |
| **CH-10-6** | **P0** | **Accepted & Closed** | Enforced honest OOM semantics (trap-on-OOM for non-throwing `auto:` or fallible `try ... throws(AllocError)` with `capacity == 0` on fail; never `dataPtr == 0` with `capacity == n`) and banned `asRawBytes()` on padded structs (`SemaLayout.hasPadding`, `§3.2`, `P0-2`, `P0-3`). |
| **CH-10-7** | **P1** | **Accepted & Closed** | Eliminated phase-ordering circularity: pre-codegen target-aware `AL-MIR` call-DAG stack estimator (`32 KiB` desktop / `16 KiB` iOS / **`8 KiB` `wasm32`**) verified independently post-codegen by `Arm64BudgetDecode` + `x86_64`/`wasm32` decoders (`§3.4`, `P2-1`). |
| **CH-10-8** | **P1** | **Accepted & Closed** | Added `W0072: large_value_copy` lint (`> 128 B` `InlineArray` value pass) and factored `SmallArray` growth into ONE shared `N`-independent `SmallArrayCore.spillAndGrow<T>` helper (`<= 120 B`/instantiation, `§3.3`, `P1-1`, `P1-2`). |
| **CH-10-9** | **P1** | **Accepted & Closed** | Added `reallocateBytes` to `Allocator`, tied arena-backed collections to `originMask` + `local`/epoch UAF safety, and mandated `AL-MIR` ZST field stripping before C11 emission (`24 B` `Array<T, SystemAllocator>`, `§3.5`, `P2-2`). |
| **CH-10-10** | **P1** | **Accepted & Closed** | Scoped `P0-2` strictly to direct RAII `OutputRawSpan(auto:)`/`Span<u8>(auto:)` (zero closure machinery, works with `return`/`throw`/`break`/`C11Raii`), moving `withTemporaryBuffer` & `arr.withSpan` to `P1-3` gated on `@noescape` guaranteed-inlined closures. |
