# ADR: Object Model (Why `al` Has No `class`) & Compile-Time Metaprogramming / Reflection Architecture

**Status:** Adopted Architecture & Phase 35 Evolution Blueprint (Phase 34, 2026-12-23)  
**Scope:** Type System, Ownership & Object Identity (`struct`, `linear struct`, `Box<T>`, `actor`, `ObjectPool<T>`, `protocol`), Compile-Time Metaprogramming (`@derive`, `@propertyWrapper`, `@resultBuilder`, `#macro(...)`), and Compile-Time Reflection (`#assert(reflect.*)`).  
**Related ADRs:** [`stdlib-protocols-macros-selfhost-adr.md`](stdlib-protocols-macros-selfhost-adr.md), [`concurrency-checking-4-pass-research.md`](concurrency-checking-4-pass-research.md), [`open-world-verified-ml.md`](open-world-verified-ml.md), [`../IMPLEMENTATION_GAPS.md`](../IMPLEMENTATION_GAPS.md).

---

## Executive Summary

`al` intentionally omits traditional OOP `class` types, implementation inheritance, and implicit shared mutable references. This is **not** a missing feature — it is the foundational design constraint that makes `al`'s `proven mod` SMT/SAT verification, deterministic linear ownership, `CT-6` constant-time cryptography, zero-GC latency, and SIMD/SoA hardware speed simultaneously possible.

In place of monolithic reference classes, `al` provides an orthogonal **5-Tier Verified Object Model** (`struct`, `linear struct` + `Box<T>`, `actor`, `ObjectPool<T>` / `RegionSlab` + generational `Handle`, and `protocol` polymorphism) paired with a **3-Pillar Compile-Time Metaprogramming & Reflection System** (attribute synthesis, hygienic `#macro(...)` expansion, and `#assert(reflect.*)` verification) that expands strictly *before* verification and codegen so every generated line is statically checked and inspectable via `al expand`.

---

## Part A — Why `al` Has No `class` & The 5-Tier Verified Object Model

### A.1 Why Traditional OOP `class` + Inheritance Breaks `al`'s Core Guarantees

In Java, C#, Swift (`class`), C++, and Python, a single construct (`class`) conflates five orthogonal concerns: **heap allocation**, **reference identity**, **shared mutable aliasing**, **subtype inheritance**, and **dynamic dispatch (vtables)**. Conflating these five concerns directly undermines every core invariant of `al`:

1. **Aliasing breaks modular `proven mod` verification (`compiler/verify/spec_safety.al`):**
   - Formal verification of `invariant { ... }` and `spec { requires ... ensures ... }` depends on *local framing*: mutating `a` must not silently invalidate the invariant of an unrelated parameter `b`.
   - With unrestricted shared mutable `class` references, any two references of compatible type may alias in the heap. Proving invariants requires global separation logic or whole-program alias analysis, causing SMT verification times to blow up or forcing unsound assumptions.
   - Implementation inheritance compounds this via the **fragile base class / behavioral subtyping problem**: a subclass override can violate a base class's `invariant`, `effects no_alloc`, or `requires`/`ensures` contract unless every virtual method is restricted to strict contravariant/covariant behavioral subtyping proofs.

2. **Shared reference graphs break deterministic linear ownership & zero-GC latency (`compiler/verify/ownership_linear.al`):**
   - `al` guarantees deterministic, zero-GC resource cleanup via `linear struct` (`consuming fun release()`, verified branch-balanced in `compiler/verify/ownership_env.al`) and non-escaping `local struct`.
   - Unrestricted reference classes create arbitrary cyclic graphs that force either a tracing Garbage Collector (unpredictable tail-latency pauses) or ubiquitous Reference Counting (atomic `retain`/`release` traffic on every copy, weak-pointer boilerplate, and silent memory leaks on retain cycles).

3. **Vtables break constant-time cryptography (`CT-6`, `compiler/verify/post_ra_ct.al`):**
   - `al` audits cryptographic code post-register-allocation (`--cert-ct`) to prove zero secret-dependent branches or memory addresses.
   - Implicit virtual dispatch (`vtable` pointer indirection) turns every method call into an indirect branch whose target is opaque to intra-procedural `CT-6` auditing and breaks inlining across hot loops.

4. **Pointer-chasing objects destroy SIMD & cache performance:**
   - Every object-per-heap-allocation layout scatters fields across cache lines and inhibits auto-vectorization and `Simd4`/`Simd16` lowering.
   - Value `struct`s, `packed struct`s, and flat `Span<T>` / SoA arenas are directly responsible for `al`'s `24/24` benchmark sweep over Swift 6.4 `-O -wmo` and `23/24` over C `-O3 -mcpu=native` on ML/Transformer kernels (`docs/architecture/open-world-verified-ml.md`).

---

### A.2 The 5-Tier Verified Object Model

Instead of forcing every abstraction through a heap-allocated, reference-counted `class`, `al` separates each concern into its own statically verified tier:

| Tier | Construct | Memory & Identity | Aliasing & Concurrency | Lifetime / Cleanup | Verification & Status |
|---|---|---|---|---|---|
| **1. Value Types** | `struct`, `packed struct`, `local struct`, `enum` | Stack / registers / inline in `Span<T>`; no heap identity | Copy/borrow semantics (`inout`, `mutating fun`); zero hidden aliasing | Lexical scope (`0` runtime cost) | Full `FormalSAT`/RUP, `invariant`, `CT-6`, `local` non-escape (**LIVE**) |
| **2. Unique Heap Objects** | `linear struct` + `Box<T>` (`std/core/box.al`) | Single heap allocation; stable pointer address; supports recursive/large types | Strictly unique owner (move-only); zero shared aliasing | Compiler-enforced deterministic RAII (`consuming fun release()`); zero GC/ARC | Branch-balanced consumption in `ownership_linear.al` (**`linear` LIVE; `Box<T>` Phase 34A**) |
| **3. Isolated Reference Objects** | `actor` + `session` FSM | True reference identity; heap/slab-backed isolated state | Single-owner actor mailbox; async message passing; zero data races | Structured concurrency / actor lifecycle | `invariant` at actor boundaries + IC3/PDR `session` proofs (`compiler/verify/session_ic3.al`) (**LIVE**) |
| **4. Shared Graph / DOM / ECS Objects** | `ObjectPool<T>` (`std/core/object_pool.al`) / `RegionSlab` (`std/core/region_slab.al`) + Generational `Handle` | Contiguous flat slab; stable `Handle(index, generation)` identity | Multiple handles may reference the same object; mutations go through pool (`pool.get(h)` / `pool.set(h)`) — explicit framing! | Pool-scoped bulk drop or O(1) freelist reuse; generational ABA protection; zero cycles | `proven mod`, bounds-checked, zero dangling pointers (**`RegionSlab` LIVE; `ObjectPool<T>` Phase 34A**) |
| **5. Polymorphism & Shared Immutability** | `protocol` + `some Protocol` (static); `any Protocol` & `Shared<T>` (Tier-2 blueprint) | Static monomorphization (`0` indirection today); fat-pointer existential / immutable atomic ref-count (Phase 35) | Read-only shared immutability (`Shared<T>`) never creates mutable aliasing | `some` = zero-cost; `Shared<T>` = cycle-free (immutable) deterministic drop | Protocol axiom laws (`compiler/verify/protocol_axioms.al`); `some Protocol` **LIVE**, `any`/`Shared<T>` **Phase 35** |

#### Tier 1: Value `struct` (The Default)
Most domain types (`Point`, `HfModelConfig`, `HTTP1RequestHead`, `Date`, `Span<T>`) have no reason to live on the heap. Value `struct`s pass in registers, mutate locally via `mutating fun` / `inout`, carry `invariant { ... }` clauses verified automatically by `FormalSAT`, and support `packed struct` for bit-exact wire headers (`reflect.layout(WireHeader).bytes == 9`) and `local struct` for stack-pinned non-escaping views.

#### Tier 2: Unique Heap Ownership (`linear struct` + `Box<T>`)
When an object is **too large for the stack**, needs a **stable heap address** (e.g. C FFI or self-contained buffers), or is **recursively defined** (AST trees, linked lists, B-tree nodes), `al` uses unique heap ownership via `linear struct` and `Box<T>` (`std/core/box.al`, shipping in Phase 34A):
- Because `Box<T>` is `linear`, the compiler statically proves every allocation is either moved or explicitly freed via `consuming fun release()` on every control-flow path (including `throw` and `defer`), with **zero GC pauses** and **zero reference-counting overhead**.
- Because ownership is unique, mutating the boxed payload preserves local SMT framing — no other pointer can alias the payload.

#### Tier 3: Reference-Identity Isolated Mutable Objects (`actor`)
When a system genuinely needs a **long-lived, identity-bearing mutable object** shared across concurrent callers (a connection manager, database pool, cache coordinator, UI store, or hardware device driver), `al` uses `actor`:
- Callers hold a reference to the actor's identity, but all state access is serialized through actor isolation — eliminating data races without manual mutexes.
- Actor `invariant { ... }` clauses are statically verified across all `mutating` transitions, and protocol state machines (`session`) are exhaustively model-checked via IC3/PDR (`compiler/verify/session_ic3.al`) to prove unreachable error states (e.g. `TLS13ServerHandshake` cannot reach `app_data_before_auth`).

#### Tier 4: Shared Mutable Graphs, UI Trees & ECS (`ObjectPool<T>` / `RegionSlab` + Generational `Handle`)
The classic argument for `class` is **shared mutable graphs**: DOM trees, scene graphs, compiler ASTs, UI view hierarchies, and ECS worlds where node `A` and node `B` both point to node `C`. In `al`, graphs are modeled with **generational handles into an explicit pool** (`std/core/object_pool.al` in Phase 34A, alongside hardened `std/core/region_slab.al`):
- A `Handle` packs `(slotIndex: u32, generation: u32)` — a tiny 8-byte `Copy`, `Equatable`, `Hashable`, `Sendable` value.
- **No reference cycles, ever:** `A -> B -> A` is simply two `u64` handles inside a flat `ObjectPool<Node>`; releasing the pool reclaims the entire graph in O(1) without a cycle collector.
- **No use-after-free or ABA bugs:** deleting a slot increments its generation counter; stale handles fail closed (`pool.get(staleHandle)` returns `none` / `false`).
- **Verifiable framing:** because mutation takes `&pool`, the verifier knows *only* `pool` changed — never arbitrary ambient pointers.
- **Data-oriented performance:** contiguous slab storage delivers 3–10× better cache locality than pointer-chased heap objects (already proven across `std/text/markup/tape.al`, `std/encoding/json/json.al`, `std/http/server/conn_slab.al`, and `std/ml/radix_prefix.al`).

#### Tier 5: Polymorphism (`protocol`, `some Protocol`) & Phase 35 Blueprint (`any Protocol`, `Shared<T>`)
- **Today (`LIVE`):** Static protocol dispatch via generic bounds (`T: Protocol`) and opaque return/parameter types (`-> some Protocol`, resolved in `compiler/sema/symbols_proto.al`), backed by compile-time algebraic law verification (`compiler/verify/protocol_axioms.al`). Zero vtables, full inlining, full `CT-6` compatibility.
- **Phase 35 Blueprint — `any Protocol` (Explicit Existential Fat Pointer):** For heterogeneous collections (`Array<any Widget>` or plugin registries) where static monomorphization cannot enumerate all concrete types:
  - Represented as an explicit 2-word fat pointer `(dataPtr: u64, witnessTablePtr: *const WitnessTable)` (zero heap overhead for values `<= 16` bytes via inline existential buffer, heap-boxed via `Box<T>` above 16 bytes).
  - Marked explicitly with the `any` keyword (matching Swift SE-0335) so indirect dispatch is **never accidental** and is **forbidden inside `@secret` / `--cert-ct` functions** to preserve `CT-6`.
- **Phase 35 Blueprint — `Shared<T>` (Immutable Atomic Ref-Count):** For large read-only data shared across threads (immutable model weights, interned AST snapshots, read-only config trees) without copying:
  - Strictly **immutable payload (`let`)** — because a `Shared<T>` cannot mutate its interior, it **cannot create reference cycles** and **cannot introduce mutable aliasing**, keeping `proven mod` framing 100% sound!
  - Implements `clone()` (atomic `fetch_add(1, relaxed)`) + `linear` `consuming fun release()` (atomic `fetch_sub(1, acq_rel)` freeing on 0).

---

### A.3 Quick Migration Guide: OOP `class` Patterns -> Idiomatic `al`

| Traditional OOP `class` Pattern | Idiomatic `al` Equivalent | Why It Is Stronger in `al` |
|---|---|---|
| Plain DTO / Model `class` | `struct: Equatable, Hashable` (inferred) + `@derive(Codable)` | Zero heap alloc, branchless word-wise POD `==`, register-passed, SMT-verified invariants |
| Recursive tree / large heap struct | `linear struct` / `Box<T>` | Unique ownership, deterministic RAII, zero GC/ARC |
| Singleton / service / controller `class` | `actor` (with optional `session` FSM) | Data-race-free by construction, IC3-verified protocols |
| DOM / Scene graph / AST / ECS nodes | `ObjectPool<T>` + generational `Handle` | Zero cycles, ABA-safe, flat cache-friendly memory |
| Observable UI view model `class` | `@derive(Observable) struct` | Inline 64-bit dirty-field bitmask (`0 ns` read, `0` heap allocs) |
| Abstract base `class` + overrides | `protocol` + default extension + `some Protocol` (`any Protocol` in P35) | Zero fragile base class, verified protocol axiom laws |
| Shared immutable config / weights | `Span<T>` borrow or `Shared<T>` (Phase 35) | Zero mutable aliasing, cycle-free by construction |

---

## Part B — Metaprogramming & Compile-Time Reflection Architecture

### B.1 Audit of Today's Live 3-Pillar Metaprogramming Surface (Phase 32)

All metaprogramming in `al` runs in a single deterministic pre-parse / pre-sema expansion pipeline orchestrated by `PureDerive` (`compiler/driver/al_pure_derive.al`) and inspectable verbatim via `al expand [--auto] [-o out.al] <files...>` (`compiler/driver/al_pure_tools.al`). **Every expanded line passes through full type-checking, linear ownership checking, `FormalSAT`/RUP proof generation, and `CT-6` auditing** — macros can never bypass soundness.

#### Pillar 1 — Attribute Synthesis (`compiler/emit/*_synth.al`)
Fail-closed `lowerCamelCase` attribute registry with zero external plugin binaries and zero runtime reflection tax:
- **Macro-only `@derive(Codable, Observable)`** (`codable_synth.al`, `observable_synth.al`) plus `@field(N)` (duplicate tags rejected) and `@ignored` (excluded from `@derive(Observable)` tracking, capped at `<= 64` tracked fields). Structural value/enum protocols (`Equatable`, `Hashable`, `Identifiable`, `Sendable`, `CaseIterable`, `RawRepresentable`, `OptionSet`) are Tier-0 inferred or Tier-1 protocol-synthesized with zero `@derive` (`protocols-macros-and-properties-adr.md`, hard-enforced by `SynthCore.validateAttributes` and `al lint` rule `128`).
- **`@propertyWrapper`** (`property_wrapper_synth.al`): full `wrappedValue` getter/setter synthesis + `$projectedValue` projection (`@Clamped(lo: 0, hi: 100) var level: i64 = 50` -> `level` and `$level`), with zero implicit actor isolation.
- **`@resultBuilder`** (`result_builder_synth.al`): lowers declarative DSL blocks via `buildBlock`, `buildPartialBlock`, `buildEither`, and `buildOptional`.
- **`@dynamicMemberLookup`, `@dynamicCallable`, `callAsFunction`, & KeyPaths** (`dynamic_synth.al`, `keypath_tls_synth.al`): strongly typed `\Type.field` / `\.field` KeyPaths (`obj[keyPath: kp]`) and dynamic sugar without runtime `objc_msgSend`.
- **Systems Attributes:** `@threadLocal var` (`tls_synth.al`), `@export("C")` (`ffi_export_synth.al`, paired with `al bindgen --c-header / --python` and `--check-ffi-preconditions`), and `@budget(maxTraps: N)` (`compiler/verify/profile_prove.al`).

#### Pillar 2 — Hygienic `#macro(...)` Expansion (`macro_expand.al`, `proc_macro_synth.al`, `std/meta/`)
Canonical Phase 32 syntax (`docs/snippets/phase32_unified_surface.al`) unifies macro invocation under `#name(...)`:
- **Tier-0 Declarative Macros (`compiler/emit/macro_expand.al`):**
  ```al
  macro sq(x) = x *% x
  // Call site: #sq(6) -> ((6) *% (6))
  ```
  Zero-overhead O(n) pre-scan (skipped completely when `"macro "` is absent), parenthesized token substitution preserving line numbers.
- **Tier-1 Sandboxed Procedural Macros (`compiler/emit/proc_macro_synth.al`):**
  ```al
  macro makeScaleFn(name, factor) -> Code {
      Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #factor }")
  }
  #makeScaleFn(scaleBy7, 7)
  ```
  Evaluated in a deterministic zero-I/O, zero-FFI, zero-heap-escape sandbox supporting `Code.quote("...")`, `Code.repeat(n, "...")` (`#i` index), and compile-time `if <cond> { ... } else { ... }`.
- **Standard Library Meta Primitives (`std/meta/`):**
  - `std/meta/macros.al` (`MacroExpander`): `AL-SEC-23`/`AL-SEC-24` hardened token-aware expander (preserves string literals, comments, and `.member` accesses; escapes strings; Sets-of-Scopes hygiene check `scopesResolve`).
  - `std/meta/macro_vm.al` (`MacroSandboxVM`): fuel-bounded (`<= 4096` steps) side-effect-free stack bytecode VM with fail-closed division/overflow and loop-bomb rejection.

#### Pillar 3 — Compile-Time Reflection (`#assert(reflect.*)` in `compiler/verify/comptime_reflect.al`)
Zero-cost compile-time contract gates (`docs/snippets/phase32_reflect.al`) evaluated statically before codegen (emitting **zero runtime RTTI tables**):
- **Policy introspection:** `#assert(reflect.policy(sym) >= .proven)` (`.draft=0 < .safe=1 < .proven=2 < .sealed=3`)
- **Effect introspection:** `#assert(!reflect.effects(fn).contains(.unsafe))`, `.contains(.noAlloc)`, `.contains(.io)`, `.isTotal`
- **Memory layout introspection:** `#assert(reflect.layout(T).bytes == 9)`, `.bits == 72`, `.fieldCount == 2`, `.isPacked`
- **Identity introspection:** `#assert(reflect.typeName(T) == "WireHeader")`
- **Security boundary (`compiler/checker/check.al`):** Runtime `reflect.declassify` is unconditionally forbidden so reflection can never launder `@secret` types or leak compile-time policy boundaries at runtime.

---

### B.2 Honest Gap Analysis of Today's Surface

Inspecting `compiler/driver/al_pure_derive.al`, `compiler/emit/{macro_expand,proc_macro_synth}.al`, `compiler/verify/comptime_reflect.al`, and `std/meta/` reveals four concrete limitations to close in Phase 35:

1. **Single-file scope for `#macro(...)` and `reflect.*`:** Both `MacroExpand`/`ProcMacroSynth` and `ComptimeReflect` currently inspect only the current file slice in `srcPool`. A `pub macro` defined in module `A` cannot yet be invoked via `#name(...)` from module `B`, and `#assert(reflect.layout(ImportedType).bytes == N)` cannot yet query structs defined in imported modules.
2. **Structural field/case iteration in user macros (shipped in Phase 37, `bef6f5d5`):** `Code.repeat(reflect.fields(T), ...)` and `Code.repeat(reflect.cases(E), ...)` now allow user-written `macro ... -> Code` functions to iterate over fields and enum cases directly in pure `al`.
3. **Decoupled `std/meta/` vs. compiler expanders:** `std/meta/macros.al` (`MacroExpander` with Sets-of-Scopes hygiene + string/comment/`.member` protection) and `std/meta/macro_vm.al` (`MacroSandboxVM` fuel-bounded bytecode VM) are verified library modules, while `compiler/emit/{macro_expand,proc_macro_synth}.al` maintain separate source-level evaluators.
4. **No incremental memoization key per macro invocation:** Macro expansion currently re-runs on the source file whenever the file is parsed rather than memoizing `(macroDigest, argsDigest)` with early cutoff in the build seal cache.

---

### B.3 Phase 35 Tier-2 Metaprogramming & Reflection Evolution Blueprint

To close all four gaps without sacrificing `al`'s sub-100 ms build speed, determinism, or formal soundness:

#### 1. Cross-Module Macro & Reflection Index (`SemaMeta` + Topological Module Graph)
- Extend the topological pre-pass in `PureDerive` to collect a compact cross-module index of:
  - Exported `pub macro` definitions (name, parameter list, body slice, defining file ID, SHA-256 digest), and
  - Exported type/function metadata (`policy`, `effectMask`, `layout` bytes/bits/packed/field slice, enum case slice).
- Resolving `#macro(...)` and `reflect.*` across `use`-imported modules becomes a deterministic O(1) lookup, and including `macroDigest` + imported `declSignatureDigest` in the Phase 31 Merkle build seal (`compiler/driver/al_pure_seal.al`) guarantees sound incremental invalidation with zero stale expansions.

#### 2. Structural Compile-Time Reflection (`reflect.fields(T)` & `reflect.cases(E)`) -> User-Written `@derive`
Expose immutable compile-time structural queries inside `macro ... -> Code` (and `#assert(...)`):
```al
// Phase 35 target: user-written @derive macro in pure `al` (zero compiler edits!)
pub macro deriveDebugPrint(T) -> Code {
    Code.quote("extend #T { pub fun debugFieldCount() -> usize { ")
        + Code.int(reflect.layout(T).fieldCount)
        + Code.quote(" } }")
}

// Field-by-field structural iteration over `reflect.fields(T)`:
pub macro deriveZeroize(T) -> Code {
    Code.quote("extend #T { pub mutating fun zeroizeFields() { ")
        + Code.forEach(reflect.fields(T), "self.#field.name = 0; ")
        + Code.quote("} }")
}
```
- **Compile-time descriptors (erased before LLVM IR):**
  - `reflect.fields(T)` yields ordered tuples of `(name, typeName, byteOffset, bitWidth, isMutable, isIgnored, fieldTag)`.
  - `reflect.cases(E)` yields ordered tuples of `(name, tag, payloadCount, payloadTypeNames)`.
- **Clean separation between protocols and user macros:** Structural conformances (`Equatable`, `Hashable`, `Identifiable`, `Sendable`, `CaseIterable`, `RawRepresentable`, `OptionSet`) live in Tier-0/Tier-1 protocol synthesis, while user macros built on `Code.repeat(reflect.{fields,cases})` empower library ecosystems (ORM, CLI, FFI, ML tensor schemas) to ship verified zero-overhead code generators cleanly.

#### 3. Unify `std/meta/{macros,macro_vm}.al` Directly with `compiler/emit/{macro_expand,proc_macro_synth}.al`
- **Single source of truth for hygiene (`AL-SEC-24`):** Wire `compiler/emit/macro_expand.al` directly to `MacroExpander`'s token-aware lexer (string literal, comment, `.member` preservation, and `scopesResolve` Sets-of-Scopes renaming `tmp__hyg<scope>`), eliminating all duplicated token-scanning code.
- **Single source of truth for Tier-1 evaluation:** Lower `macro ... -> Code` integer/boolean control flow (`if`, loop bounds, layout arithmetic) onto `MacroSandboxVM` (`std/meta/macro_vm.al`, fuel-capped, side-effect-free, zero-I/O, zero-FFI) paired with `Code.quote` / `Code.forEach` byte-arena emission. Because both `std/meta/macros.al` and `std/meta/macro_vm.al` are already `proven mod` (`0` `unsafe`), the compiler's own macro engine inherits `FormalSAT`/RUP verification automatically!

#### 4. Non-Negotiable Soundness Invariants (Preserved Across Every Phase)
1. **Strict Phase Ordering:** `Macro Expand & @derive` -> `al expand` (human/agent-inspectable plain `al`) -> `AlCheck` (types, linearity, `local` non-escape) -> `AlVerify` (`FormalSAT`, RUP proofs, `DiffGraph`/`OctagonPass`, `session` IC3) -> `LLVM/TPDE Codegen` -> `CT-6` Post-RA Audit. No macro can ever emit unverified IR or bypass `proven mod`.
2. **Hermetic Determinism:** Compile-time macros and `reflect.*` have strictly `effects no_io, pure` — no filesystem reads, no network, no wall-clock time, no RNG, and strict fuel/memory caps (`<= 4096` VM steps / bounded output span). Identical inputs always produce bit-identical expanded source and Merkle build seals.
3. **Zero Runtime RTTI Bloat & Zero `declassify`:** Reflection exists strictly at compile time. Binaries pay `0` bytes for unused metadata, and runtime `reflect.declassify` remains a hard compile-time error.
