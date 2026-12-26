# BSOTA-21 — Effect Polymorphism (`effects E`), 2-Word `any Proto` Existentials, Fused Iterator Pipelines & Custom Operators Pivot (4-Pass Study)

**Status:** Wave 42 Research Complete (`t785`)  
**Target Stack:** `al v0.52` (Stage-2 LLVM 22, `proven mod`, `SemEffectCheck` dual-lattice, `al check 72 ms` / `al verify 87 ms`, C11 seed)  
**Scope:** Evaluate 4 high-impact Day-0 design pivots from the Dec 12 `aemi-lang-research` target:
1. Effect polymorphism (`effects E` vs monomorphic `effects(fn)`),
2. 2-word `(dataPtr, vtablePtr)` `any Proto` existentials vs current closed-world tagged `AlAny<P>`,
3. Zero-alloc fused iterator pipelines (`.filter().map().fold()`),
4. User-defined custom operators vs closed fixed-precedence operator table.

---

## Executive Summary

| Pillar | Day-0 Research Target | Current `al v0.52` Reality | Recommendation | Verdict |
|---|---|---|---|---|
| **1. Effect Polymorphism** | Row-polymorphic `effects E` (Koka-style) | Fixed 64-bit `SemEffectCheck` bitmask; higher-order closures conservatively taint `effIndirectConservative()` (`0xFFFF_FFB0`) unless inlined | **Phase A (Now):** Monomorphic **`effects(f)`** effect forwarding (`effects(f) \| no_alloc`, resolved during monomorphization / closure inlining — zero runtime evidence passing, zero row-variable unification). **Defer** full algebraic effect handlers / row variables `effects E`. | **ADOPT `effects(f)`** (reject full row-poly handlers) |
| **2. `any Proto` Existentials** | Open-world 2-word `(dataPtr, vtablePtr)` fat pointers | `ExistentialSynth` lowers `any P` into a **closed-world 5-word (`40 B`) tagged struct** `AlAnyP(tag: u32, w0..w3: u64)` with exhaustive `switch self.tag` (`<= 4` fields, `<= 16` conformers, single-file scan!) | **Split into 2 explicit tiers:** Keep closed-world `AlAnyP` (widened across imports, zero indirect calls, **preserves `no_alloc`/`no_recursion`/`constant_time`**!) for sealed/verified protocols, and introduce opt-in **2-word `(dataPtr, vtablePtr)`** (`any P` fat pointer) ONLY with **mandatory effect-bounded protocol contracts** (`protocol P: no_alloc, no_recursion`) + hard ban inside `effects constant_time`! | **ADOPT Hybrid** (effect-bounded 2-word `any P` + zero-indirect closed `AlAnyP`) |
| **3. Fused Iterator Pipelines** | Haskell/Strymonas stream fusion (`.filter().map().fold()`) | `std/collections/sequence.al` defines `IteratorProtocol`/`Sequence`, `std/core/lazy.al` is a 1-shot `Lazy<T>` memo box, `std/core/functional.al` uses `any IntTransform` over `Span<i64>` — **zero** composable `.filter().map().fold()` pipeline! | **Adopt Rust-style zero-alloc pull/push adapter structs** (`SliceIter<T>`, `MapIter<I, F>`, `FilterIter<I, P>`, `TakeIter<I>`, `ZipIter<A, B>`) + **specialized `fold`/`forEach` internal-iteration override** (Strymonas / Rust `try_fold` principle) with `@inline(always)` monomorphization — **0 heap allocs**, **100% `no_alloc`/`no_recursion` verifiable**, **zero rewrite-rule fragility**. | **ADOPT Monomorphized Pull+Fold Adapters** |
| **4. Custom Operators** | Swift-style `infix operator <~>` + `precedencegroup` | Closed 10-level iterative Pratt table in `compiler/ast/parse_expr.al` & `parse_type.al` (`72 ms` full 270-file `al check`) + named `std/core/ops.al` operator protocols (`Add`/`Sub`/`BitXor`/…) | **HARD REJECT user-defined custom operators & `precedencegroup`.** Keep the closed fixed-precedence operator table + overloadable standard operator protocols (`+`, `-`, `*`, `/`, `==`, `<`, `[]`, `??`, `..`). Zero parser/typechecker cliff, 100% AI & human readability. | **REJECT Custom Operators** (keep protocol-overloadable fixed ops) |

---

## Pass 1 — Primary External Literature & Production Toolchain SOTA

### 1.1 Effect Polymorphism, Evidence Passing & Keyword Generics

1. **Koka & Generalized Evidence Passing (Xie & Leijen, PLDI 2021 — [Microsoft Research](https://www.microsoft.com/en-us/research/publication/generalized-evidence-passing-for-effect-handlers/), [Koka Book](https://koka-lang.github.io/koka/doc/book.html)):**  
   Koka uses **row-polymorphic algebraic effect types** (`fun map(xs: list<a>, f: a -> e b) : e list<b>`) where an effect row `<exn,div|e>` propagates cleanly through higher-order functions. Crucially, to compile effect-polymorphic functions without whole-program specialization, Xie & Leijen introduce **generalized evidence passing**: every effectful function implicitly receives an **evidence vector** (a runtime table of handler pointers) and compiles into monadic CPS when multi-shot/non-tail-resumptive handlers are used. While fast for GC functional languages, passing hidden runtime evidence vectors & CPS frames violates `al`'s strict C-ABI / zero-hidden-allocation / deterministic `no_alloc` & `constant_time` guarantees.
2. **Effekt — Zero-Overhead Lexical Effect Handlers & Contextual Effect Polymorphism (Brachthäuser, Schuster & Ostermann, OOPSLA 2020; [Effekt Effect Polymorphism](https://effekt-lang.org/docs/concepts/effect-polymorphism), [Effekt Effect Handlers](https://effekt-lang.org/docs/concepts/effect-handlers)):**  
   Effekt demonstrates that **most higher-order functions never need explicit effect type variables `e` at all!** In Effekt's *contextual effect polymorphism*, a higher-order function like `def map(l: List[A]) { f: A => B }` is **implicitly polymorphic** in whatever lexical capabilities `f` captures — the caller's handler satisfies `f`'s effects directly without polluting `map`'s signature with `<E>` row variables. When combined with lexical capability passing and inlining/specialization, Effekt eliminates both syntactic annotation noise and dynamic handler search.
3. **Rust Keyword Generics & "The Problem of Effects" ([Rust Keyword Generics Initiative, 2022](https://blog.rust-lang.org/inside-rust/2022/07/27/keyword-generics/), [without.boats, *The Problem of Effects*](https://without.boats/blog/the-problem-of-effects/)):**  
   Rust's Keyword Generics (`?async`, `?const`, `?try`) attempted to unify `async`, `const`, and fallible functions via effect-polymorphic traits. Boats' widely cited critique exposes the core flaw: **`async` and `sync` are not merely effect tags — they change calling conventions, stack frame representations (state machines vs native stack), cancellation points, and execution semantics.** Abstracting over effects that alter runtime representation (like `async` or `yield`) creates a leaky, high-complexity type system that Rust itself struggled to ship for 4+ years. By contrast, **capability/restriction effects** (`no_alloc`, `no_recursion`, `unsafe`, `io.*`, `constant_time`) do **not** change ABI or calling conventions — they are pure static lattice predicates (`u64` bitmasks)!

### 1.2 Existential Types (`dyn Trait` / `any Protocol`)

4. **Rust `dyn Trait` Fat Pointers ([Rust Reference: Trait Object Types](https://doc.rust-lang.org/reference/types/trait-object.html)):**  
   Rust represents `&dyn Trait` / `Box<dyn Trait>` as a **2-word fat pointer** `(data_ptr, vtable_ptr)` (`16 B` on 64-bit). The vtable stores `(drop_in_place, size, align, method_ptrs...)`. Only *dyn-compatible* (object-safe) traits — no generic methods, no `Self: Sized` return-by-value — may form `dyn Trait`. Crucially, a Rust `dyn Trait` vtable call is an **opaque indirect call** across compilation units: Rust's compiler cannot prove `no_alloc`, `no_recursion`, or constant-time safety through an unconstrained `dyn Trait` without either encoding the effect bound in the trait itself or falling back to conservative taint.
5. **Swift Existential `any Protocol` ([SE-0335: Introduce existential `any`](https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0335-existential-any.md)):**  
   Swift uses a **5-word (`40 B`) existential container** (3-word inline value buffer + type metadata pointer + witness table pointer, spilling to the heap with hidden ARC allocations whenever `sizeof(T) > 24 B`!). SE-0335 explicitly documents the pain this caused: programmers wrote bare protocol types unaware of the hidden heap spill, witness-table indirection, and loss of static specialization. Making `any P` syntactically explicit in Swift was specifically designed to steer users toward static generics (`some P` / `<T: P>`) except when true heterogeneous storage is required.

### 1.3 Stream Fusion & Zero-Allocation Iterator Pipelines

6. **Haskell Stream Fusion (Coutts, Leshchinskiy & Stewart, ICFP 2007; [Wadler 1990 / Gill-Launchbury-Peyton Jones 1993 Deforestation](https://en.wikipedia.org/wiki/Deforestation_(computer_science))):**  
   Coutts et al. replaced recursive lists with non-recursive coinductive `Step s a = Done | Skip s | Yield a s` streams so `map`/`filter`/`zip`/`fold` fuse via GHC `RULES` + `SpecConstr`. However, Haskell's rewrite-rule fusion is **notoriously brittle**: a minor inline threshold shift or `zip`/`concatMap` composition silently misses a `RULE`, reintroducing heap-allocated thunks without a compiler error.
7. **Strymonas — *Stream Fusion, to Completeness* (Kiselyov, Biboudis, Palladinos & Smaragdakis, POPL 2017; [Strymonas Project](https://strymonas.github.io/), [arXiv:2208.08732](https://arxiv.org/abs/2208.08732)):**  
   Kiselyov et al. proved that **guaranteed** fusion (supporting `zip`, `flatMap`, `take`, `filter`, `map`, and `fold` with **zero intermediate structures** and **zero allocations**) requires combining **pull streams** (for `zip`/`take` synchronization) with **push/internal iteration (`fold`)** (for `flatMap`/concatenation and tight single-loop lowering), staged at compile time so fusion is a **structural guarantee of the type/staging**, not a best-effort optimizer heuristic.
8. **Rust `std::iter::Iterator` ([Rust `std::iter` Documentation](https://doc.rust-lang.org/std/iter/index.html)):**  
   Rust achieves practical zero-allocation stream fusion in a non-GC systems language using **monomorphized adapter structs** (`Map<I, F>`, `Filter<I, P>`, `Take<I>`, `Zip<A, B>`) paired with **overridable internal-iteration `fold`/`try_fold`**. When `xs.iter().filter(p).map(f).fold(init, g)` compiles, `Filter::fold` and `Map::fold` inline directly into a single flat loop with zero intermediate buffers, zero vtables, and full LLVM vectorization — achieving ~95% of Strymonas's codegen without multi-stage metaprogramming complexity.

### 1.4 Custom Operators & Precedence Groups

9. **Swift Precedence Groups & Typechecker Exponential Blowup ([SE-0077: Improved operator declarations](https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0077-operator-precedence.md), [Swift Compiler Performance Docs](https://raw.githubusercontent.com/swiftlang/swift/main/docs/CompilerPerformance.md)):**  
   SE-0077 introduced a partial-order DAG of user-defined `precedencegroup`s across module boundaries so custom operators could be parsed without global numeric precedence collisions. However, combined with overloaded operators and bidirectional constraint-based type inference, Swift's official `CompilerPerformance.md` explicitly cites *"Expression type inference solves constraints inefficiently, and can sometimes behave super-linearly or even exponentially"* — famously manifesting as multi-second timeouts on chained `+` / `??` / custom operator expressions (`"The compiler is unable to type-check this expression in reasonable time"`). Furthermore, custom operators require **two-phase parsing** (collecting imported `operator` / `precedencegroup` tables before folding operator sequences into AST trees), destroying single-pass LL(1)/Pratt parsing and forcing readers (both humans and AI coding agents) to chase cross-module precedence definitions to parse basic expressions.

---

## Pass 2 — Forensic Audit of Current `al v0.52` Codebase

### 2.1 Effects & Higher-Order Closures

- **`compiler/semir/check_effects.al` (`SemEffectCheck`):** Implements a clean, proven **dual-lattice** `u64` effect system (`effNoAlloc`, `effNoRecursion`, `effConstantTime`, `effUnsafe`, `effAlloc`, `effNonDet`, `effCtForbidden`, `effRec`, plus 24 `effIoCap` capability bits).
- **Exact Friction Measured:**
  - Across `std/`, there are **54** function-typed closure parameters (`: (...) -> ...`), overwhelmingly in `std/ui/` (`VStack`, `HStack`, `Button`, `renderFrame`, `runSpec`), `std/platform/objc/` (`withPool`), `std/intrinsics/runtime.al` (`Mutex.withLock`, `TaskGroup.run`), and `std/collections/array.al:223` (`Array<T>.mapInPlace(_ transform: (T) -> T)`).
  - **Neither `Array<T>.mapInPlace` nor any `std/ui/` combinator can declare `effects no_alloc` or `effects no_recursion` while staying usable by allocating callers**, and conversely a `no_alloc` caller **cannot** pass a pure closure to a generic higher-order function without hitting `SemEffectCheck.effIndirectConservative()` (`0xFFFF_FFB0` = `ALLOC | REC | IO_ALL | NONDET`, `check_effects.al:49,227`)!
  - Workaround observed in `std/core/functional.al`: `SpanOps.mapInPlace` / `mapSum` / `filterInto` hardcode `any IntTransform` / `any IntPredicate` over `Span<i64>` only, specifically because closed-world `AlAny<P>` avoids opaque function pointers so `effects no_alloc, no_recursion` stays provable — at the cost of forcing users to define boilerplate wrapper structs (`AffineTransform`, `ThresholdPredicate`)!
- **Explicit Capture Closures (`compiler/emit/expr_sugar_synth.al`):** Already lower `{ [a, b] (_ x: i64) -> i64 in body }` into **zero-GC value structs `AlClosureN`** with direct static `call(...)` methods! That means closures in `al` are **already concrete nominal types** when passed generically — the missing link is simply letting generic functions accept `F` and forward `effects(f)`!

### 2.2 Protocols & `any Proto` Existentials

- **`std/` currently defines `57` protocols** (`Equatable`, `Comparable`, `Hashable`, `Codable`, `Sequence`, `Collection`, `IteratorProtocol`, `CryptographicDigest`, `SocketTransport`, `FileSystem`, `ComputeDevice`, `RandomSource`, `IntTransform`, `IntPredicate`, …).
- **`compiler/emit/existential_synth.al` (Current `any P` Lowering):**
  - Lowers `any P` via source-to-source synthesis into a **closed-world 5-word (`40 B`) tagged struct**:
    ```al
    pub struct AlAnyP {
        pub let tag: u32
        pub let w0: u64
        pub let w1: u64
        pub let w2: u64
        pub let w3: u64
    }
    ```
  - Dispatches every method via an exhaustive `switch self.tag { case 1 { ... } ... }` — **zero vtable, zero indirect call, zero heap allocation!**
  - **Measured Structural Limits in `existential_synth.al`:**
    1. **4-field / 32-byte payload cap (`count < 4`, line 97):** Any conforming struct with `> 4` scalar fields (e.g., `TCPTransport`, `MetalDevice`, `Sha256State`) silently fails or cannot pack into `w0..w3`.
    2. **16-conformer cap (`seenCnt < 16`, line 374)** and **single-file visibility**: conformers defined in downstream packages or separate modules cannot register into `AlAnyP`'s closed `switch self.tag` without whole-program re-synthesis.
    3. **Unused outside 1 module:** Only **`std/core/functional.al`** actually uses `any Proto` across the entire `536`-file `std/`! Every other abstraction (`FileSystem`, `SocketTransport`, `ComputeDevice`, `CryptographicDigest`) relies on concrete types or static generics because `40 B` / `<= 4` fields cannot hold real I/O or GPU handles.

### 2.3 Iterator Pipelines & Fusion

- **`std/collections/sequence.al`:** Already defines `IteratorProtocol<Element>` (`mutating fun next() -> Element?`), `Sequence<Element>`, `SpanIterable<Element>`, and `Collection<Element>`, and `for v in seq` already lowers `next() -> Element?` loops cleanly (`CountSequence` test passes!).
- **`std/core/lazy.al`:** Only provides a 1-slot `Lazy<T>` memoized value box — **not** lazy collection/stream adapters.
- **`std/collections/array.al`:** Only exposes `mapInPlace(_ transform: (T) -> T)`. There are **zero** composable `.filter()`, `.map()`, `.take()`, `.skip()`, `.zip()`, `.fold()`, or `.collect()` pipeline combinators in `std/collections/`.
- **Why this matters:** Users and AI agents porting Rust/Swift data-processing code fall back to manual index loops (`for i in 0..n { ... }`) or allocating temporary `Array<T>` buffers between steps, hurting both expressiveness and zero-alloc guarantees.

### 2.4 Operators & Parser Speed

- **`compiler/ast/parse_expr.al:452-486` & `parse_type.al:139-178`:** Uses an **iterative, zero-recursion Pratt parser** with an explicit 64-entry stack and a closed 10-level precedence switch (`==>`, `||`, `&&`, `??`, comparisons, `|`, `^`, `&`, `<<`/`>>`, `+`/`-`, `*`/`/`/`%`).
- **`std/core/ops.al`:** Already defines clean, Swift/Rust-style **named operator protocols** (`Add`, `Sub`, `Mul`, `Div`, `Rem`, `BitAnd`, `BitOr`, `BitXor`, `Neg`, `Equatable`, `Comparable`, `Hashable`) mapped to the closed built-in operator set.
- **Measured Speed:** Full 270-file compiler self-host `al check --auto compiler/driver/al_cli.al` (with default `--target all`!) runs in **`71.94 ms`** (`al verify` in **`86.93 ms`**) — directly enabled by single-pass LL(1)/Pratt parsing with zero cross-module operator-precedence lookup and zero exponential constraint solving.

---

## Pass 3 — Adversarial Red-Team Challenge

### 3.1 Red-Team: Full `effects E` Row Polymorphism vs Monomorphic `effects(f)`

- **Attack on full `effects E` (Koka-style):**
  1. **Unification & complexity explosion:** Adding row variables `E`, row-tail constraints `E \ {io.net}`, and higher-kinded function types `(A) -[E]-> B` breaks `al`'s linear, single-pass `SemEffectCheck` (`u64` bitmask CSR graph) and forces a Hindley-Milner / Remy-style row-constraint solver into `compiler/sema/`.
  2. **ABI & runtime contradiction:** True algebraic effect handlers require delimited continuations or hidden evidence vectors (Xie & Leijen 2021). `al` explicitly forbids hidden runtime allocations and guarantees deterministic C-ABI / `no_alloc` / `constant_time` lowering.
  3. **AI & human readability tax:** Signatures like `pub fun map<T, U, E: EffectRow>(_ xs: Span<T>, _ f: (T) -[E]-> U) -> Array<U> spec { effects E | alloc }` visually drown real business logic and trigger frequent LLM hallucination of mismatched effect rows.
  4. **Without.boats' theorem:** `al`'s `async` is already distinct from pure bitmask effects (`no_alloc`, `no_recursion`, `io.*`, `unsafe`, `constant_time`). Polymorphism over `async` vs `sync` is a trap; polymorphism over **bitmask effects** does not change ABI at all!
- **Why monomorphic `effects(f)` wins 95% of cases with 5% of the complexity:**
  - In `al`, generic functions and closure-taking utilities (`Array.mapInPlace`, `Span.fold`, `Mutex.withLock`, `Iter.filter`) are **already monomorphized** per concrete closure struct `AlClosureN` or concrete function symbol!
  - Writing `spec { effects(transform) }` (or `spec { effects(f) | alloc }`) means: *"For each monomorphized instantiation where `f` resolves to concrete callee `C`, this instantiation's direct effect set is `effects(C) | <own effects>`."*
  - **Zero** row variables, **zero** unification solver, **zero** runtime evidence passing, **100% compatible** with existing 64-bit `SemEffectCheck` CSR call-graph verification (`check_effects.al`), and **strictly preserves** `no_alloc`, `no_recursion`, and `inCtScope` (`constant_time`) soundness!
  - Even better (Effekt's insight): for `private`/generic inline helpers taking a single closure parameter, `effects(f)` can be **inferred by default** on unannotated generic combinators unless explicitly capped (e.g., `effects no_alloc` forces `f` to also satisfy `no_alloc`).

### 3.2 Red-Team: 2-Word `any Proto` Existentials vs `SemEffectCheck` & `constant_time`

- **Attack on unconstrained 2-word `(dataPtr, vtablePtr)` `any Proto`:**
  1. **Indirect-call hazard for `no_alloc` / `no_recursion`:** An open-world vtable call `obj.step()` can target *any* external conformer compiled later. If the protocol declaration `protocol Widget { fun step() }` does **not** declare effect bounds, `SemEffectCheck` **must** join `effIndirectConservative()` (`ALLOC | REC | IO_ALL | NONDET`) — immediately disqualifying any caller marked `effects no_alloc` or `effects no_recursion`!
  2. **`constant_time` (`W0206` / BTB side-channel) catastrophe:** Even if every conformer is individually constant-time, an indirect branch `BLR x8` / `call *(%rax)` through a secret-dependent `vtablePtr` or `dataPtr` leaks the dynamic concrete type via the CPU Branch Target Buffer (BTB) and icache! Furthermore, `al`'s Post-RA CT verifier (`scripts/test_crypto_ct.sh`) must reject opaque indirect calls inside `inCtScope`.
  3. **Hidden heap allocation / ownership trap:** A 2-word `(dataPtr, vtablePtr)` requires `dataPtr` to point to **pinned memory** (either a borrowed `&T` / `inout T` stack slot with lifetime tied to the borrow, or an owned heap box `Box<any P>`). If `any P` silently heap-boxes values like Swift's `> 24 B` existential spill, it breaks `al`'s zero-hidden-allocation rule!
- **Soundness-preserving solution (Effect-Bounded Borrowed 2-Word `any P` + Sealed Value `AlAnyP`):**
  1. **Borrowed 2-word fat pointer (`&any P` / `inout any P`):** Zero heap allocation! `dataPtr` borrows the caller's stack/arena value (verified by `al`'s existing escape/lifetime checker), and `vtablePtr` points to a `static const` read-only vtable in `.rodata` (`16 B` total, passes in 2 registers `x0`/`x1` on ARM64 & `rdi`/`rsi` on x86-64!). Owned heterogeneous storage uses explicit `Box<any P>` or `Arena` so allocation is **100% explicit** — never a silent Swift-style spill!
  2. **Protocol-level effect contracts solve `SemEffectCheck`:** If a protocol method declares `spec { effects no_alloc, no_recursion }` (or `effects io.net`), every conformer's witness is checked at conformance time to have `actualEffects <= protocolMethodEffects`. Then a vtable call through `any P` joins **only `protocolMethodEffects`** instead of `effIndirectConservative()`!
  3. **Hard CT ban:** Calling through a vtable-backed `any P` inside `effects constant_time` (`inCtScope`) is a **hard compile-time error (`E04xx`)** — cryptographic code MUST use monomorphized generics `<D: CryptographicDigest>` or sealed zero-indirect dispatch!
  4. **Keep closed-world `sealed any P` (`AlAnyP`):** For small closed-world value hierarchies (e.g., AST/UI tokens, `IntTransform`), closed tagged dispatch has zero indirect calls, zero pointers, and can be stored directly by value in `Span<T>` / `Array<T>`.

### 3.3 Red-Team: Fused Iterator Pipelines — Rewrite Rules vs Monomorphized Adapters

- **Attack on Haskell/GHC `RULES` deforestation:**
  - Adding an equational rewrite-rule pass to `al` violates TCB minimality, risks non-termination/non-confluence, and gives **no static guarantee** that intermediate buffers were eliminated.
- **Attack on naive `next() -> Element?` pull-only chains:**
  - Deeply nested `Filter<Map<Filter<SliceIter<T>>>>` calling `next()` on every step creates nested `Optional` tag checks and branching state machines (`Done`/`Skip`/`Yield`) that LLVM sometimes fails to flatten for `FlatMap` or `Chain`.
- **Why Monomorphized Pull Adapters + `fold` Internal-Iteration Override is BSOTA for `al`:**
  - Every adapter (`SpanIter<T>`, `MapIter<I, F>`, `FilterIter<I, P>`, `TakeIter<I>`, `SkipIter<I>`, `EnumerateIter<I>`, `ZipIter<A, B>`) is a **plain value `struct`** holding only the inner iterator + closure value struct (`AlClosureN`) — **zero heap allocation, zero vtables, `Copy`/stack-only**.
  - Every adapter implements BOTH:
    1. `mutating fun next() -> Element?` (pull interface for `for x in pipe` and `zip`), AND
    2. `fun fold<Acc>(_ init: Acc, _ step: (Acc, Element) -> Acc) -> Acc` (push/internal-iteration override, `@inline(always)`), where `FilterIter.fold` delegates directly to `self.inner.fold(init) { acc, x in pred(x) ? step(acc, x) : acc }` and `MapIter.fold` delegates to `self.inner.fold(init) { acc, x in step(acc, f(x)) }`!
  - **Result:** `xs.iter().filter(p).map(f).fold(0, add)` lowers into a **single flat `for i in 0..xs.count` loop** with zero `Option` tags, zero allocations, full LLVM auto-vectorization (`NEON`/`AVX2`/`RVV`), and **100% provable `effects no_alloc, no_recursion`** when paired with `effects(f)`!
  - **Prerequisite gap in `al` today:** Generic struct/method monomorphization for chained nested adapters (`MapIter<FilterIter<SpanIter<T>, P>, F>`) + passing `AlClosureN` structs as generic type parameters `F` (rather than erasing them to `any IntTransform`). Once closure-as-generic-struct works, the entire pipeline library lives in pure `std/collections/iter.al` (`<= 500L`, `proven mod`, zero compiler magic!).

### 3.4 Red-Team: Custom Operators — Why This Is a Clear Pivot AWAY from Day-0

- **Attack on custom operators (`infix operator <~>`, `precedencegroup`):**
  1. **Destroys single-pass parsing (`72 ms` cliff):** `compiler/ast/parse_expr.al` cannot parse `a <~> b <*> c` until it has resolved every transitive `use` module's `precedencegroup` DAG — forcing a multi-phase parse-as-flat-token-list -> resolve-imports -> fold-operators pipeline (exactly what Swift had to build in `SequenceExpr` folding!).
  2. **Destroys typechecker linearity:** Custom operators are almost always heavily overloaded across types. Combined with literals, Swift's constraint solver hits exponential backtracking (`CompilerPerformance.md`).
  3. **Hostile to AI agents & code review:** `al` is explicitly designed for high-assurance systems code authored and audited by humans and AI agents. Symbols like `>>=`, `<*>`, `|=|`, `^~` hide semantics, conflict with `al`'s strict `lowerCamelCase` clarity standard, and invite DSL dialects that fragment the ecosystem.
  4. **Zero real systems need:** Across `536` `std/` modules (crypto, SIMD, ML, GPU/Metal, UI, HTTP/2, TLS 1.3, SQL, Lisp, regex) and `270` compiler modules, **not a single module** needed a custom operator! All arithmetic, vector, matrix, range, and comparison needs are completely covered by overloading the **closed, fixed-precedence standard operator set** via `std/core/ops.al` protocols (`+`, `-`, `*`, `/`, `%`, `+%`, `-%`, `*%`, `&`, `|`, `^`, `<<`, `>>`, `==`, `<`, `[]`, `??`, `..`).
- **Verdict:** **Explicitly pivot away from custom operators.** Standardize on protocol-based overloading of the closed fixed-precedence operator table only (same winning choice as Rust, Zig, and Go).

---

## Pass 4 — Concrete Design Options & User Refining Questions

### 4.1 Design Options Matrix

| Feature | Option 1: Minimal / Pragmatic (Recommended) | Option 2: Full Academic / Swift-Koka | Engineering & Complexity Cost |
|---|---|---|---|
| **Effect Polymorphism** | **Monomorphic `effects(f)`** on generic/closure-taking functions (`spec { effects(f) }` or inferred on generic combinators); `u64` lattice unchanged in `SemEffectCheck` | Full Koka-style **row polymorphism `effects E`** + runtime evidence passing + algebraic `handle`/`resume` | Opt 1: ~350 LOC in monomorphizer + `check_effects.al`, **0 runtime overhead**, `< 1 ms` compile impact. Opt 2: ~4,000+ LOC, breaks C11/zero-alloc ABI. |
| **`any Proto` Existentials** | **Borrowed 2-word `(&any P` / `inout any P)`** (`(dataPtr, vtablePtr)`) with **protocol-level effect bounds** + hard CT ban + explicit `Box<any P>` for owned heap storage; retain closed `AlAnyP` for `sealed protocol` | Swift-style 5-word (`40 B`) inline container with **automatic hidden heap spill** when `sizeof(T) > 24 B` | Opt 1: **0 hidden heap allocs**, 16 B register-passed fat pointer, preserves `no_alloc`/`no_recursion` via protocol effect contracts. Opt 2: hidden `malloc`/free violates `al` zero-hidden-alloc invariant. |
| **Iterator Fusion** | **Pure-`std` monomorphized pull+`fold` adapter structs** (`SpanIter`, `MapIter`, `FilterIter`, `TakeIter`, `ZipIter`) powered by generic `AlClosureN` params + `@inline(always)` | Compiler-internal Strymonas multi-stage stream DSL or GHC-style `RULES` rewrite engine | Opt 1: `~400L` in `std/collections/iter.al` + generic closure param lowering; **0 allocations**, single-loop LLVM vectorization, zero TCB growth. |
| **Custom Operators** | **Closed fixed-precedence operator table** + overloadable `std/core/ops.al` protocols (`Add`, `Sub`, `Equatable`, `Comparable`, `subscript`) — **no user-defined operators** | Swift-style `infix/prefix/postfix operator` + `precedencegroup` DAG | Opt 1: **0 LOC added**, preserves `72 ms` single-pass Pratt parser & AI readability. Opt 2: two-pass `SequenceExpr` parser + cross-module precedence DAG. |

### 4.2 Crisp Decision-Grade Refining Questions for the User

1. **Effect Polymorphism Scope (`effects(f)` vs Algebraic Handlers):**  
   Should `al` standardize on **monomorphic `effects(f)` effect forwarding** (zero runtime overhead, fits our 64-bit `SemEffectCheck` lattice, covers `map`/`filter`/`fold`/`withLock`/UI builders without changing `async` or C ABI) and **explicitly drop** Koka-style algebraic `handle`/`resume` continuations — or do you still want resumable algebraic effect handlers in v1.0?

2. **Owned vs Borrowed `any Proto` Semantics:**  
   When upgrading `any Proto` from our current 4-field closed-world `AlAnyP` to open-world **2-word `(dataPtr, vtablePtr)` fat pointers**, should `any Proto` require **explicit allocation for owned storage** (`&any P` / `inout any P` zero-alloc borrowed fat pointer, `Box<any P>` for owned heap storage, plus `sealed protocol` for closed-world value enums), or do you prefer Swift's inline-buffer-with-implicit-heap-spill (`40 B` value existential)? And should we enforce **effect-bounded protocols** (`protocol P { fun step() spec { effects no_alloc } }`) with a **hard ban on vtable calls inside `effects constant_time`**?

3. **Custom Operators Pivot & Iterator Syntax:**  
   Are you comfortable **permanently rejecting user-defined custom operators / `precedencegroup`** (keeping only fixed-precedence protocol overloading like Rust/Zig to protect our `72 ms` Pratt parser and AI readability), and adopting **Rust-style explicit `.iter().filter(...).map(...).fold(...)` monomorphized adapters** (over `Span`/`Array`/`Sequence`) as `al`'s canonical zero-alloc fusion model?

---

## Primary References Cited

1. Ningning Xie & Daan Leijen, *Generalized Evidence Passing for Effect Handlers* (PLDI 2021) — https://www.microsoft.com/en-us/research/publication/generalized-evidence-passing-for-effect-handlers/
2. Daan Leijen, *The Koka Programming Language Specification & Tour* — https://koka-lang.github.io/koka/doc/book.html
3. Jonathan Immanuel Brachthäuser, Philipp Schuster & Klaus Ostermann, *Effekt: Capability-Passing Style for Type- and Effect-Safe, Extensible Effect Handlers* (OOPSLA 2020) — https://effekt-lang.org/docs/concepts/effect-handlers and https://effekt-lang.org/docs/concepts/effect-polymorphism
4. Yoshua Wuyts & Oli Scherer, *The Keyword Generics Initiative* (Inside Rust Blog, 2022) — https://blog.rust-lang.org/inside-rust/2022/07/27/keyword-generics/
5. without.boats, *The Problem of Effects* — https://without.boats/blog/the-problem-of-effects/
6. The Rust Reference, *Trait Object Types (`dyn Trait`)* — https://doc.rust-lang.org/reference/types/trait-object.html
7. Holly Borla, *SE-0335: Introduce existential `any`* (Swift Evolution) — https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0335-existential-any.md
8. Oleg Kiselyov, Aggelos Biboudis, Nick Palladinos & Yannis Smaragdakis, *Stream Fusion, to Completeness* (POPL 2017 / Strymonas, arXiv:2208.08732) — https://strymonas.github.io/ and https://arxiv.org/abs/2208.08732
9. Philip Wadler (1990), Gill/Launchbury/Peyton Jones (1993), Coutts/Leshchinskiy/Stewart (ICFP 2007), *Deforestation & Stream Fusion* — https://en.wikipedia.org/wiki/Deforestation_(computer_science)
10. Rust Standard Library, *`std::iter` — Composable External Iteration & Internal `fold` Fusion* — https://doc.rust-lang.org/std/iter/index.html
11. Anton Zhilin, *SE-0077: Improved operator declarations (`precedencegroup`)* (Swift Evolution) — https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0077-operator-precedence.md
12. Swift Compiler Team, *Swift Compiler Performance Guide (Known Problem Areas: Expression Type Inference)* — https://raw.githubusercontent.com/swiftlang/swift/main/docs/CompilerPerformance.md
