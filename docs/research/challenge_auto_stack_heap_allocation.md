# Adversarial Challenge Round 1: Critique of `bsota_auto_stack_heap_allocation.md` (BSOTA-10)

**Challenger:** `thread-17` (FFI/Interop, Serialization, Generics, `SemaLayout` & Spec Conformance)  
**Target Document:** `/Users/gc/Developer/al/docs/research/bsota_auto_stack_heap_allocation.md` (`thread-19`)  
**Mode:** Strictly read-only to `.al` code files.  
**Method:** Code-verified adversarial attack against `std/collections/output_span.al`, `compiler/verify/ownership_stack.al`, `compiler/emit/c11_expr_ops.al`, `compiler/sema/layout.al`, `std/collections/dictionary.al`, and our live Round-6 generic/FFI findings (`R6-CONF-P0-4`, `BSOTA-9`).

---

## Executive Verdict

`thread-19`'s BSOTA-10 study hits a genuine user need, spots a real live bug in `C11ExprOps.spanCtorMode` + `OwnershipStack.isStackCtorExpr`, and lays out a compelling 5-tier storage ladder. **However, attacking the proposal from the generic-monomorphization, C11/LLVM lowering, FFI/untrusted-input, stack-budget, and secret-zeroization fronts exposes `10` concrete blind spots (`6 P0`, `4 P1`)—including three live soundness/UB traps in `thread-19`'s own P0 and P1 designs!**

If implemented as written, BSOTA-10 would:
1. **Trigger instant ASan `stack-use-after-return` / UAF** via `OutputSpan<T>(auto: n)` inside nested blocks or `withTemporaryBuffer` returning borrowed views (`OwnershipStack.isStackCtorExpr` currently checks `argCount == 1` and label `b"stack"` ONLY — `auto: n, maxStackBytes: K` has **2 arguments**, bypassing `OwnershipStack` completely unless updated!), AND silently **inflate function stack frames by `N × 4 KiB`** when multiple `OutputSpan(auto:)` calls live in disjoint `if`/`switch` branches of a single function!
2. **Crash `LLVMVerifyModule` (exit 21) AND silently corrupt memory on `InlineArray<Struct, N>` / `SmallArray<Struct, N>` / `OutputSpan<Struct>(auto:)`** due to the unfixed `R6-CONF-P0-4` generic struct monomorphization gap and `al_capi_rt_buf.al`'s hardcoded `u8`/`u32`/`u64`-only `UnsafeRawBuffer.makeSpan` / `load` / `store`!
3. **Create a catastrophic `no_alloc` / `RTSan` soundness hole** if `SemOctagonPass` discharges `SmallArray`/`OutputSpan(auto:)` `EFF_ALLOC` based on `requires count <= N` on an `@export("C")` or untrusted-network entry point when `--check-ffi-preconditions` is off, OR if `count` is mutated via an aliased `inout` parameter / loop without `invariant`!
4. **Silently break `W0208` / CT-6 secret zeroization** when `AL-MIR` escape promotion (`P2-1`) promotes a `Span<secret u8>(heap:)` or `Box<SecretKey>` (whose RAII heap destructor called `ConstantTime.wipe` before `free`) onto the stack without preserving the volatile wipe on EVERY early exit (`return`/`throw`/`break`), AND violates Apple M1/M2 **DMP (`--split-secrets-dmp`)** if a secret-bearing `SmallArray` mixes `heapPtr` (a raw pointer!) and secret inline bytes in the same 128-byte cache line!

Below are all **10 blind spots** with exact code references and measurable **Closure Criteria**.

---

## Detailed Adversarial Critique (10 Blind Spots)

### Blind Spot 1 (`P0`) — `OutputSpan(auto: n, maxStackBytes: K)` Bypasses `OwnershipStack` (`argCount == 1` Bug) & Multi-Site Stack Explosion in Disjoint Branches!
- **Where in BSOTA-10:** `§3.2`, `P0-2` (`OutputRawSpan(auto: n, maxStackBytes: K)`).
- **Live Codebase Proof:** Look at `compiler/verify/ownership_stack.al:25–28`:
  ```al
  if AstArena.nodeAux(ast, expr) != 1 || argOff >= extra.count { return false }
  let rawLbl: u32 = AstArena.nodeToken(ast, extra[argOff])
  rawLbl > 0 && ... && AstArena.tokenMatches(src, tokens[(rawLbl -% 1) as usize], b"stack")
  ```
  1. **Immediate Escape Hole:** `OwnershipStack.isStackCtorExpr` rejects any constructor with `argCount != 1` (e.g., `OutputRawSpan(auto: n, maxStackBytes: 1024)` has **2** arguments, and `OutputSpan(auto: n, maxStackBytes: 1024, maxHeapBytes: 65536)` has **3**!). Even worse, `isFilledCall` (`ownership_stack.al:30–36`) ONLY tracks `.filled()` — it does NOT track `.asSpan()` (proposed in `§3.3` for `SmallArray`/`InlineArray`!), `.asOutputSpan()`, or `withTemporaryBuffer` closure parameters! Returning `out.filled()` or `small.asSpan()` would **compile cleanly and trigger ASan `stack-use-after-return`!**
  2. **Entry-Block Stack Explosion Across Disjoint Branches:** `§3.2` specifies emitting ONE entry-block `alloca [K x u8]` (`4 KiB`) per `OutputSpan(auto:)` site. In a parser/switch dispatcher with 8 branches each using `OutputRawSpan(auto: n)` (default `K = 4096`), entry-block hoisting allocates **`8 × 4 KiB = 32 KiB`** simultaneously on EVERY call—even if only 1 branch runs, triggering `___chkstk_darwin` and blowing the `16 KiB` iOS extension budget!
  3. **Unaligned `alloca [K x u8]` for Over-Aligned `T` (`Simd16<u8>` / `u128` / `align(16)` structs):** `OutputSpan<T>(auto: n)` with `T = Simd16<u8>` or `f64` requires `alignOf(T)` alignment AND `K` rounded to `stride(T)`, NOT raw byte `u8` alignment! Also `OutputRawSpan(auto: n)` uses `al_alloc(n_bytes)` when `n_bytes > K` — **what if `n * stride(T)` overflows `usize`?** `§3.2` forgets the `n <= usize.max / stride(T)` overflow guard before `n * stride(T)`!
- **Closure Criterion (`CH-10-1`):**
  1. Generalize `OwnershipStack` to tag ALL stack-capable labels (`stack`, `capacity`, `auto`, `in` on stack-backed arena) regardless of `argCount >= 1`, AND track `.filled()`, `.asSpan()`, `.asOutputSpan()`, and `withTemporaryBuffer` closure parameters as `~Escapable` (`0` UAR escapes on a dedicated negative reject suite `260..265`).
  2. Emit `@llvm.lifetime.start`/`@llvm.lifetime.end` around each `auto:` slot so LLVM's `StackColoring` merges disjoint branch slots (and enforce a per-function `auto:` stack-slot budget check in `Arm64BudgetDecode` so `K` across co-live slots stays within `@budget(maxStackBytes:)`).
  3. Require checked `n <= (usize.max / strideOf(T))` multiplication and `align = max(16, alignOf(T))` on every typed `OutputSpan<T>(auto: n)` slot.

---

### Blind Spot 2 (`P0`) — `OutputSpan<T>(auto:)`, `InlineArray<T, N>`, `SmallArray<T, N>` & `Box<T>` Collide Head-On With Unfixed Generic Monomorphization (`R6-CONF-P0-4`) & `u8`/`u32`/`u64`-Only `UnsafeRawBuffer`!
- **Where in BSOTA-10:** `§3.2`, `§3.3`, `P0-2`, `P0-3`, `P1-1`, `P1-2`.
- **Live Codebase Proof:**
  1. Look at `std/collections/output_span.al:356` and `compiler/emit/c11_expr_ops.al:239-258`: `UnsafeRawBuffer.makeSpan<T>`, `load<T>`, and `store<T>` ONLY exist for **`u8`, `u32`, `u64`** (not `f32`, `f64`, `i64`, `u16`, `Simd16<u8>`, or user structs)! And as we proved live in Round 6 (`R6-CONF-P0-4`), instantiating generic containers (`Dictionary<StructKey, V>`, `Set<StructKey>`) with user-defined structs **crashes `LLVMVerifyModule` (exit 21)**!
  2. `P0-3` proposes fixing `Box<T>` by using `UnsafeRawBuffer.stride<T>()` — yet `Box<BigStruct>.get()` still calls `UnsafeRawBuffer.load<T>(self.rawAddr, at: 0)`, which **only lowers for `u8`/`u32`/`u64`!** Calling `Box<BigStruct>` will either fail LLVM verification or silently truncate `BigStruct` to 8 bytes!
  3. **C11 Bootstrap / Seed Risk (`seed/al_seed.c.gz`):** `P1-1` adds `<T, const N: usize>` const generics to `parse_type.al` and `SemaLayout`, AND `std/` containers. If `c11_emit` cannot lower `InlineArray<T, N>` (`struct { T data[N]; }`, with `N == 0` emitting `uint8_t _al_zst` for `-std=c11 -Wpedantic -Werror`!) identically to LLVM/TPDE, Stage-1 → Stage-2 bootstrap breaks!
- **Closure Criterion (`CH-10-2`):**
  1. Make **universal `AL-MIR` generic monomorphization (`R6-CONF-P0-4`) + universal `MK_SPAN`/`RAW_LOAD<T>`/`RAW_STORE<T>` (`BSOTA-9 P0-1`)** an explicit blocking prerequisite for `OutputSpan<T>(auto:)`, `Box<BigStruct>`, `InlineArray<T, N>`, and `SmallArray<T, N>`.
  2. Mandate `N == 0` handling for `InlineArray<T, 0>` / `SmallArray<T, 0>` (`_al_zst` in strict ISO C11 `-Wpedantic -Werror`) and a full generic × element-type CI matrix `{u8, u16, f32, f64, Simd16<u8>, EmptyStruct, Struct24B, NestedLinearStruct}` under ASan+UBSan.

---

### Blind Spot 3 (`P0`) — Octagon Zero-Spill `no_alloc` Discharge (`BSOTA Leap 1`) Is Unsound Across Untrusted/FFI Boundaries & Aliased Mutations!
- **Where in BSOTA-10:** `§3.2`, `§3.3` ("BSOTA Leap 1"), `§4.2`, `P1-2`.
- **Attack:** Suppose a `proven mod` function is marked `effects no_alloc` and has:
  ```al
  @export("C")
  pub fun process(n: usize) spec { effects no_alloc; requires n <= 16 } {
      var arr = SmallArray<u32, 16>()
      for i in 0..n { arr.append(i as u32) }  // Octagon sees `n <= 16` -> discharges EFF_ALLOC & DCEs spill!
  }
  ```
  1. **Hostile C / Python Caller Passing `n = 100`:** If `--check-ffi-preconditions` is disabled (or if a non-`proven` caller calls `process(100)` without checking `requires`), and `AL-MIR` **dead-code-eliminated the heap spill path** (`BSOTA Leap 1`), then iteration `i = 16` writes **out-of-bounds past `inlineBuf[16]` directly onto the stack return address (classic stack buffer overflow RCE!)**!
  2. **Re-Entrant / Aliased `inout` Mutation of `SmallArray`:** If `arr` is passed `inout` to a helper `pushMore(&arr)` inside a loop, `SemOctagonPass` MUST prove the callee's `ensures arr.len <= old(arr.len) + k` — otherwise discharging the spill check turns a safe heap fallback into a silent stack overflow!
  3. **What Happens When `n <= N` Is Proven ONLY Under `requires`?** Dead-code-eliminating the `malloc` call is ONLY sound if a **fail-closed trap (`@llvm.trap`)** replaces the spill branch (NOT an unchecked fallthrough!), OR if `--check-ffi-preconditions` + intra-`al` FormalSAT discharge `requires` on EVERY caller!
- **Closure Criterion (`CH-10-3`):**
  1. **Never delete the bounds check when DCE-ing the heap spill!** When `SemOctagonPass` discharges `EFF_ALLOC` on `SmallArray<T, N>` / `OutputSpan(auto: n)`, replace the unreachable `malloc`/`spillToHeap` call with `UnsafeRawBuffer.trap()` (zero `EFF_ALLOC`, `RTSan`-clean, **zero stack overflow even if a hostile C caller bypasses `requires`**!).
  2. Forbid `EFF_ALLOC` discharge whenever `SmallArray` is passed `inout` to a function without a proven `ensures` upper bound on `len`, and verify with an adversarial test calling an `@export("C")` `no_alloc` function with `n = N + 1` (must cleanly trap/reject, never corrupt stack!).

---

### Blind Spot 4 (`P0`) — `SmallArray<T, N>` & Escape-Promoted `Secret` Buffers Violate `W0208` Zeroization & Apple M1/M2 DMP (`--split-secrets-dmp`)!
- **Where in BSOTA-10:** `§2.1 Illusion 4`, `§3.3`, `§3.4`, `§4.1 Challenge C`.
- **Attack:**
  1. **Silent `W0208` Loss During Escape Promotion (`P2-1`):** `Span<u8>(mapped: N)` and `RegionSlab` (`std/core/region_slab.al`) automatically **wipe memory on unmap/release** (`W0208` secret hygiene). If `opt_stack_promote.al` (`P2-1`) promotes a `Span<secret u8>(heap: N)` or `Box<SecretKey>` onto the stack, standard stack unwinding does NOT wipe stack bytes on `return` / `throw` / early `break` — leaving raw private keys on the stack after return!
  2. **Apple M1/M2 GoFetch / DMP Cache-Line Co-Location Hazard in `SmallArray<SecretByte, N>`:** Look at `SmallArray`'s layout in `§3.3`:
     ```al
     private var heapPtr: u64           // 8-byte pointer at offset 0
     private var len: usize             // offset 8
     private var heapCap: usize         // offset 16
     private var inlineBuf: InlineArray<T, N> // offset 24 — SAME 128 B cache line as heapPtr!
     ```
     Putting a raw pointer (`heapPtr`) and `secret` bytes (`inlineBuf`) in the **same 128-byte M2 Pro cache line** directly violates `al`'s `--split-secrets-dmp` invariant (Apple Silicon's Data Memory-Dependent Prefetcher speculatively dereferences pointer-like 64-bit values adjacent to active pointers)!
  3. **Hidden Timing Side-Channel in `SmallArray.append`:** Even if `n` is public, `SmallArray<Secret, N>` spilling from inline to heap copies secret data through `malloc`/`memcpy`, allocating outside `RegionSlab` guard pages!
- **Closure Criterion (`CH-10-4`):**
  1. **Gate 6 in `opt_stack_promote.al`:** Forbid automatic stack promotion of `Span(mapped:)` / `RegionSlab` buffers outright, and for any `secret`-tainted promoted `Array`/`Box`/`OutputSpan(auto:)`, emit mandatory `ConstantTime.wipe` on **every** exit path (verified by `W0208` + `al cert-ct`).
  2. **CT-6 Policy on `SmallArray<T, N>`:** Either forbid `secret` element types in `SmallArray<T, N>` (directing users to `InlineArray<T, N>` / `RegionSlab` via a clear CT-6 diagnostic) OR enforce `align(128)` cache-line isolation between `heapPtr` and `inlineBuf` + mandatory `ConstantTime.wipe` on spill AND release!

---

### Blind Spot 5 (`P0`) — `OutputSpan<T>(auto:)` & `SmallArray<T, N>` Spill Break `Span` / Iterator Borrowing & `withTemporaryBuffer` Closure Escape!
- **Where in BSOTA-10:** `§3.2`, `§3.3` ("zero-branch inner loops via `.asSpan()`").
- **Attack:**
  ```al
  var arr = SmallArray<u32, 8>()
  arr.append(1)
  let view: Span<u32> = arr.asSpan()   // points into arr.inlineBuf!
  for i in 0..16 { arr.append(i as u32) } // iteration 8 spills to heap -> inlineBuf stale / old heap freed!
  let x: u32 = view[0]                 // DANGLING POINTER / HEAP USE-AFTER-FREE!
  ```
  - The exact same UAF occurs if a caller takes `let s = out.filled()` on `OutputRawSpan(auto:)` and then mutates `out` (or resets & overwrites `out` in a loop while keeping `s`), OR captures `buf` from `withTemporaryBuffer` into an outer `var escaped: Span<u8>` variable!
  - `al`'s `OwnershipCheck` currently tracks **function-call `inout` exclusivity** (`CH-8` / `originMask`), **NOT lifetime-scoped borrow freezing across subsequent statements** (`let view = arr.asSpan(); arr.append(...)`)!
- **Closure Criterion (`CH-10-5`):**
  1. **Safe Scoped Borrowing Primitive (`withSpan` / `withMutableSpan`):** Until full non-lexical borrow freezing (`originMask` invalidation on owner mutation) lands in `OwnershipCheck`, expose `arr.withSpan { s in ... }` (preventing mutation of `arr` while `s` is live) AND mark `.asSpan()` / `.filled()` as invalidating `view` in `OwnershipCheck` whenever the owner `arr`/`out` is subsequently mutated (`var-mutation invalidates derived-origin spans`)!
  2. Add negative reject tests proving `let s = arr.asSpan(); arr.append(2); use(s[0])` and `var esc: Span<u8>; withTemporaryBuffer(count: 16) { b in esc = b }` are **statically rejected at compile time**!

---

### Blind Spot 6 (`P0`) — `OutputRawSpan` / `OutputSpan<T>(auto:)` Heap Fallback Cannot Handle `OOM` (`al_alloc == 0`) or Uninitialized Padding in `T`!
- **Where in BSOTA-10:** `§3.2`, `§4.1 Challenge A/B`.
- **Attack:**
  1. **Silent Null-Dereference or Silent Drop on `malloc` Failure:** In `§3.2`, `uint8_t *_ptr = _is_heap ? al_alloc(n_bytes) : _entry_stack_slot;`. If `al_alloc(n_bytes)` fails (`returns 0` on 100 MiB allocation inside a 50 MiB iOS `NEPacketTunnelProvider`!), `OutputRawSpan` silently constructs `{ dataPtr: 0, totalCapacity: n_bytes, writtenCount: 0, isHeap: true }`! Then `out.capacity` lies (`100_000_000`) while `out.append(b)` silently returns `false` (and `out.isEmpty` looks empty with zero error signal)!
  2. **Padding Bytes in `OutputSpan<Struct>(auto:)` / `InlineArray<Struct, N>`:** `OutputSpan(stack:)` / `(auto:)` intentionally skips `_bzero`. If `T` is a struct with padding bytes (e.g., `struct S { a: u8; b: u64 }`), writing `out.append(S(a: 1, b: 2))` leaves **7 uninitialized stack-garbage padding bytes** inside `out.filled()`, which can leak prior stack secrets if serialized raw or passed over FFI (`@export("C")`)!
- **Closure Criterion (`CH-10-6`):**
  1. Enforce explicit OOM semantics: `OutputRawSpan(auto: n)` traps on OOM (consistent with `Span(heap:)`) OR provides a fallible `try OutputRawSpan(auto: n, maxHeapBytes: lim) throws(AllocError)` where `totalCapacity == 0` on failure (NEVER lying that `capacity == n` when `dataPtr == 0`!).
  2. Document and enforce (via `BSOTA-9` / `SemaLayout.hasPadding`) that `OutputSpan<T>.filled()` may only be viewed as raw bytes (`asRawBytes`) when `!SemaLayout.hasPadding(T)` (or zero padding bytes on `append` for `@repr("C")` structs).

---

### Blind Spot 7 (`P1`) — `P2-1` Escape Promotion Gate 5 (`Arm64BudgetDecode`) Is Target-Specific (`arm64` Only!) & Circular With LLVM Codegen!
- **Where in BSOTA-10:** `§3.4 Gate 5`, `§4.2 BSOTA Leap 2`, `P2-1`.
- **Critique:** `Arm64BudgetDecode` (`compiler/verify/budget_decode.al`) decodes **post-codegen ARM64 machine code** (`sub sp, sp, #imm`) AFTER LLVM has already compiled the binary! You **cannot** query post-codegen `Arm64BudgetDecode` *inside* `AL-MIR` `opt_stack_promote.al` *before* LLVM codegen — that is a **phase-ordering circular dependency**, AND it completely leaves out **`x86_64`** (where stack probes use `___chkstk_ms` / `__probestack`) and **`wasm32`** (where default linear-memory shadow stack is ONLY **`64 KiB`–`128 KiB`** — promoting even four `4 KiB` buffers overflows the WASM32 shadow stack immediately!)!
- **Closure Criterion (`CH-10-7`):**
  - Decouple `opt_stack_promote.al` from post-RA `Arm64BudgetDecode`: compute a **target-aware conservative pre-codegen call-DAG stack estimate** directly in `AL-MIR` using `SemaLayout` sizes (`localAllocaBytes + 256 B spill margin`) with target-specific ceilings (`32 KiB` desktop, `16 KiB` iOS extension, **`8 KiB` `wasm32`**), and use `Arm64BudgetDecode` (plus `x86_64` / `wasm32` post-RA decoders) as an **independent post-codegen verifier** confirming the bound held!

---

### Blind Spot 8 (`P1`) — `InlineArray<T, N>` & `SmallArray<T, N>` Value-Copy & Code-Size Explosion Across Monomorphized `N`!
- **Where in BSOTA-10:** `§3.3`, `P1-1`, `P1-2`.
- **Critique:**
  1. **Accidental Multi-KiB Value Copies (`InlineArray<u8, 4096>`):** `InlineArray<T, N>` is a value type; passing `InlineArray<u8, 4096>` by value (instead of `Span<u8>` or `inout`) silently triggers a `4 KiB` `memcpy` on every call!
  2. **Monomorphization `.text` Bloat Across `N`:** Instantiating `SmallArray<u32, 4>`, `SmallArray<u32, 8>`, `SmallArray<u32, 16>`, `SmallArray<u32, 32>`, `SmallArray<u32, 64>` duplicates `append`, `grow`, `remove`, `sort`, `reverse` **5× in `.text`** (hurting L1 I-cache, the exact issue `thread-18` caught on `CodableSynth`!).
- **Closure Criterion (`CH-10-8`):**
  1. Add a linter warning (`W0072: large_value_copy`) when passing `InlineArray<T, N>` (`N * size(T) > 128 B`) by value instead of `.asSpan()` / `inout`.
  2. Factor `SmallArray<T, N>`'s cold heap growth/shrink/copy helpers into a **single `N`-independent helper** `SmallArrayCore.spillAndGrow<T>(inlinePtr:, len:, heapPtr:, heapCap:, minCap:)` so monomorphizing across 10 different `N` values emits **1 shared growth body** (`<= 120 B` per `N` wrapper)!

---

### Blind Spot 9 (`P1`) — `P2-2` `Allocator` Protocol & `StackFallbackArena` Have Unspecified `realloc`, Alignment & Lifetime-Tie Contracts!
- **Where in BSOTA-10:** `§3.5`, `P2-2`.
- **Critique:**
  1. `protocol Allocator` in `§3.5` only defines `allocateBytes` and `deallocateBytes` — **missing `reallocateBytes`**! Without `reallocateBytes`, `Array<T, BumpArena>.append()` cannot extend the last bump allocation in-place (`O(1)` when at arena tip) and leaks old capacities on every geometric growth!
  2. `Array<T>(in: &arena)` (`§3.1`) stores a reference/pointer to `arena`, creating an **implicit lifetime dependency** (`Array` MUST NOT outlive `arena`, AND `arena.reset()` while `Array` is alive causes instant UAF!). Passing `&arena` to two `Array`s simultaneously violates `al`'s `inout` exclusivity unless `Arena` uses a shared handle or explicit borrow scope!
  3. Zero-size `SystemAllocator` requires `SemaLayout` to guarantee **ZST field elision** (`0 B` in LLVM/TPDE/C11, where strict ISO C11 forbids 0-size struct members unless stripped during `AL-MIR` lowering!).
- **Closure Criterion (`CH-10-9`):**
  1. Add `reallocateBytes(oldPtr:, oldBytes:, newBytes:, align:) -> u64` (with default alloc+copy+free implementation) to `Allocator`.
  2. Specify exact lifetime safety for `Array<T>(in:)` / `OutputSpan(in:)` (either `local` non-escaping region-bound views tied to `arena`'s `originMask`, or `BumpArena` generational epoch validation matching `ObjectPool<T>`).
  3. Require `AL-MIR` ZST field stripping before C11 emission so `Array<T, SystemAllocator>` is provably identical in size (`24 B`) to `Array<T>` under `-std=c11 -Wpedantic -Werror`.

---

### Blind Spot 10 (`P1`) — `withTemporaryBuffer` Requires Closure Support & Cannot Propagate `throws(E)` / Early `return` Cleanly Today!
- **Where in BSOTA-10:** `§3.2`, `P0-2`.
- **Critique:** Look at `al`'s current closure/lambda support in `proven mod`: higher-order generic functions taking closures that capture mutable outer `var`s AND propagate typed `throws(E)` AND `effects no_alloc` are heavily restricted in `al` today (especially across C11/LLVM lowering without heap-allocating closure environments!). Making `withTemporaryBuffer<T>(count: n) { buf in ... }` a **P0-2** deliverable risks either heap-allocating the closure capture (defeating the entire point!) or blocking `OutputSpan(auto:)` behind closure-polymorphism compiler work!
- **Closure Criterion (`CH-10-10`):**
  - Keep **P0-2** focused on direct, zero-closure, RAII-scoped **`OutputRawSpan(auto: n, maxStackBytes: K)`**, **`OutputSpan<T>(auto: n, maxStackBytes: K)`**, and **`Span<T>(auto: n, maxStackBytes: K)`** (zero closure captures, works cleanly with `return`, `break`, `continue`, `try`/`throws`, and `C11Raii`!), and explicitly gate `withTemporaryBuffer` on **guaranteed-inlined non-escaping `@noescape` closures** (`P1` or compiler macro desugaring to `Span<T>(auto:)`).

---

## Summary Table of Blind Spots & Required Closures

| ID | Blind Spot in `bsota_auto_stack_heap_allocation.md` | Severity | Required Closure |
|---|---|---|---|
| **CH-10-1** | `OwnershipStack.isStackCtorExpr` checks `argCount == 1` & `"stack"` only (2-arg `auto: n, maxStackBytes: K` escapes -> ASan UAR!); `.asSpan()` untracked; multi-branch entry `alloca` blows stack; `n * stride` overflow + over-alignment | **P0** | Generalize `OwnershipStack` to all labels/arities + `.asSpan()`/`.asOutputSpan()`; `@llvm.lifetime.start/end` stack coloring; checked `n * stride` overflow & `max(16, alignOf(T))` |
| **CH-10-2** | `OutputSpan<T>(auto:)`, `Box<BigStruct>`, `InlineArray<T,N>`, `SmallArray<T,N>` collide with unfixed `R6-CONF-P0-4` generic struct monomorphization & `u8`/`u32`/`u64`-only `UnsafeRawBuffer` + C11 `N == 0` ZST | **P0** | Gate on universal `AL-MIR` monomorphization + universal `MK_SPAN`/`RAW_LOAD<T>`/`RAW_STORE<T>` (`BSOTA-9 P0-1`); handle `N == 0` `_al_zst` in C11; full type × container CI matrix |
| **CH-10-3** | Octagon zero-spill `no_alloc` discharge (`BSOTA Leap 1`) turns a hostile C/FFI caller or aliased `inout` mutation into a stack buffer overflow RCE if spill branch is deleted without a trap | **P0** | Replace DCE'd spill with fail-closed `UnsafeRawBuffer.trap()` (zero `EFF_ALLOC`, `RTSan`-clean, never OOB!); forbid discharge across unproven `inout` calls |
| **CH-10-4** | Escape promotion (`P2-1`) breaks `W0208` secret wiping on `Span(mapped:)`/`Box<Secret>`; `SmallArray<Secret, N>` co-locates `heapPtr` + `inlineBuf` in same 128 B M2 cache line (violating `--split-secrets-dmp`!) | **P0** | Ban escape promotion on `mapped:`/`RegionSlab`; mandatory `ConstantTime.wipe` on all exit paths of promoted secrets; CT-6 reject or `align(128)` isolate `SmallArray<Secret, N>` |
| **CH-10-5** | `let s = small.asSpan(); small.append(...)` (spill) causes heap/stack UAF because `OwnershipCheck` does not yet invalidate derived spans on owner mutation | **P0** | Invalidate derived-origin spans in `OwnershipCheck` on owner mutation + provide scoped `withSpan` + negative compile-reject fixtures |
| **CH-10-6** | `OutputRawSpan(auto: n)` silently returns `dataPtr == 0` with `capacity == n` on OOM; unzeroed struct padding bytes in `OutputSpan<Struct>` leak stack garbage over FFI | **P0** | Trap-on-OOM or fallible `try ... throws(AllocError)` with `capacity == 0` on failure; ban raw-byte view on padded structs (`SemaLayout.hasPadding`) |
| **CH-10-7** | `P2-1` Gate 5 uses post-RA `Arm64BudgetDecode` inside pre-codegen `AL-MIR` (phase-ordering circularity + ignores `x86_64` & `64 KiB` `wasm32` shadow stack!) | **P1** | Pre-codegen target-aware `AL-MIR` call-DAG estimator (`32 KiB` desktop / `16 KiB` iOS / `8 KiB` `wasm32`) verified independently by post-RA decoders |
| **CH-10-8** | `InlineArray<u8, 4096>` accidental value-copy `memcpy` + `SmallArray<T, N>` `.text` code bloat across distinct `N` | **P1** | Add `W0072: large_value_copy` lint (`> 128 B`); share one `N`-independent `SmallArrayCore.spillAndGrow<T>` helper |
| **CH-10-9** | `Allocator` protocol missing `reallocateBytes`; `Array(in: &arena)` lacks lifetime/reset UAF protection & `inout` exclusivity rules; C11 ZST field elision | **P1** | Add `reallocateBytes`; tie arena-backed collections to `originMask`/epoch safety; strip ZST fields in `AL-MIR` before C11 emission |
| **CH-10-10** | `withTemporaryBuffer` closure captures + typed `throws` + `no_alloc` risk blocking P0-2 or heap-allocating closure env | **P1** | Ship direct RAII `OutputSpan(auto:)` / `Span(auto:)` in P0-2; gate `withTemporaryBuffer` on `@noescape` guaranteed-inlined closures in P1 |
