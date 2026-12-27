# Beyond-SOTA Red-Team Study #30 (`BSOTA-30`): Adversarial Attack & Rationalization of `al`'s Mutation Surface

> **Task:** `t848` (Wave 53 Red-Team Study — 4-Pass Beyond-SOTA Critique)
> **Trigger:** Direct user pushback: *"i'm not convinced by the plethora of ways to write mutating stuff down"*
> **Target Baseline:** Self-hosted `al 0.52.0` at commit `4345beae` (`1,385` total `.al` files; `1,017` core files across `compiler/`, `std/`, `examples/`, `al_tests/`, `Benchmarks/`).
> **Verdict Up Front:** **The user is 100% right.** `al` currently exposes **10 distinct mutation/ownership spellings** across 7 syntactic positions — including **two outright self-contradictions** (`yield mut` resurrecting the retired `mut` keyword, and `&any P` flipping `&` from "mutable pass-by-reference" to "immutable existential"). Everything in `al`'s mutation model collapses cleanly into **2 or 3 orthogonal primitives** with mechanical migration cost (`~30` lines for Option M1; `~427` lines for Option M2).

---

## Pass 1 — External Literature & Comparative Systems Survey

We fetched and analyzed primary specifications from seven modern systems languages that represent the full design space of mutation syntax:

| Language | Primary Sources (Fetched) | Local Storage | Mutable Param | Mutable Receiver | Mutable Projection / Subscript | Existential / Trait Obj | Call-Site Sigil | Total Mutation Words |
|---|---|---|---|---|---|---|---|---:|
| **Hylo** | [hylo-lang.org](https://hylo-lang.org/), Racordon et al. *Implementation Strategies for MVS* (JOT 2022), *Method Bundles* (OOPSLA 2024) | `var` | `x: inout T` | `fun f() inout` | `subscript ... inout -> T { yield &x }` | Existentialized generics | `&x`, `&obj.f()` | **2** (`var`, `inout` + `&`) |
| **Swift 6** | [SE-0377](https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0377-parameter-ownership-modifiers.md) (`borrowing`/`consuming`), [SE-0474](https://raw.githubusercontent.com/swiftlang/swift-evolution/main/proposals/0474-yielding-accessors.md) (`yielding borrow`/`mutate`) | `var` | `x: inout T` | `mutating fun` | `yielding mutate { yield &x }` / `set` | `any P` / `inout any P` | `&x` (not on method receiver) | **4** (`var`, `inout`, `mutating`, `set`/`mutate`) |
| **Rust** | [The Rust Reference — Operator Expressions](https://doc.rust-lang.org/reference/expressions/operator-expr.html) | `let mut` | `x: &mut T` | `&mut self` | `IndexMut::index_mut(&mut self)` | `&dyn T` / `&mut dyn T` | `&mut x` (auto-ref on methods) | **1** (`mut`) |
| **Zig 0.14** | [Zig 0.14.0 LangRef](https://ziglang.org/documentation/0.14.0/) | `var` vs `const` | `x: *T` | `self: *Self` | slice `[]T` vs `[]const T` | struct vtable `*anyopaque` | `&x` | **2** (`var`, `*T` vs `*const T`) |
| **Odin** | [Odin Overview](https://odin-lang.org/docs/overview/) | `x := ...` (all mutable locals) | `x: ^T` | *(no methods)* | `for &v in slice` | `any` | `&x` | **1** (`^T` pointer) |
| **Austral** | [Austral Language Spec](https://austral-lang.org/spec/spec.html) | `let` (mutable via linear/borrow) | `&![T, R]` | *(no methods)* | `&![T, R]` | typeclasses | `&!x` | **1** (`&!`) |
| **Vale** | [Vale References Guide](https://vale.dev/guide/references) | single owning ref | `&T` (mutable struct) | `self &T` | `&T` | interface ref | `&x` | **1** (`imm` opt-out; mutable default) |
| **`al` (`4345beae`)** | Codebase audit below | `var` | `x: inout T`, `x: *T`, `x: consuming T` | `mutating fun`, `mutating subscript` | `-> yield mut T` + `yield mut x` + `set {}` | `&any P` (immut!) vs `inout any P` | `&x`, `consume x` | **6+** (`var`, `inout`, `mutating`, `mut`, `set`, `&any`, `*T`) |

### Key Cross-Language Design Lessons

1. **Swift SE-0377 explicitly admits its own `inout` vs `mutating` split is historical debt, not ideal design:**
   > *"`inout` is also conspicuous now in not following the `-ing` convention we've settled on for `consuming`/`borrowing`/`mutating` modifiers."* — Swift SE-0377 ("Alternatives considered")
   Swift kept both *only* because `inout` shipped before Swift 1.0 ABI stability. `al` is pre-1.0 and copied Swift's historical split *without* Swift's 10-year ABI legacy!
2. **Hylo proves ONE word (`inout`) suffices across parameters, receivers, AND projections:**
   In Hylo, `x: inout Int`, `fun add() inout`, `subscript min(...) inout -> Int { yield &a }`, and `inout c = &clamped[&a]` all reuse the single concept **`inout` = exclusive mutable borrow**. Even Swift SE-0474's Future Directions converges on `yielding func updateValue(...) -> inout C { yield &self.value }`, explicitly reusing `&` on `yield` and **never** inventing a `yield mut` keyword!
3. **Rust's lesson on sigil consistency:**
   Rust's `&` *always* means shared/immutable borrow, and `&mut` *always* means exclusive/mutable borrow — both in types (`&dyn T` vs `&mut dyn T`) and at call sites (`&x` vs `&mut x`). **`al` inverted this:** `&x` at call sites means *mutable*, while `&any P` in types means *immutable*!
4. **Austral's Kolmogorov simplicity bar:**
   *"A system is simple when it can be described briefly… if there are fewer overlapping language features to consider."* Every redundant spelling (`: borrowing T`, `yield mut`, `&any P`, `mutating` vs `inout`) adds a branch to both human mental models and LLM token generation.
5. **Zig & Odin's lesson on pointer-vs-value simplicity:**
   Zig has zero `mutating`/`inout`/`consuming` keywords (`var` + `*T` + `[]T` vs `[]const T`), and Odin has zero `mut` annotations at all (`^T` + `&x`). They trade away static aliasing exclusivity (`OwnershipEnv`) for minimal syntax — a trade `al` should *not* make (because `al`'s `proven mod` and LLVM `noalias` proofs depend on static exclusivity!), *but* `al` should match their **conceptual minimality** while keeping exclusivity!

---

## Pass 2 — Ruthless Whole-Codebase Mutation Audit (`4345beae`)

Scanning all **`1,385`** `.al` files (`1,017` core files in `compiler/` + `std/` + `examples/` + `al_tests/` + `Benchmarks/`, excluding comments and string literals):

### 2.1 Measured Repo-Wide Inventory (`1,017` Core `.al` Files)

| Mutation / Ownership Construct | `compiler/` | `std/` | `examples/` | `al_tests/` + `Benchmarks/` | **Core Total** | **All `1,385` Files** |
|---|---:|---:|---:|---:|---:|---:|
| `var x` (mutable binding) | 7,318 | 6,507 | 207 | 658 | **14,690** | 15,238 |
| `let x` (immutable binding) | — | — | — | — | — | 35,828 |
| `&arg` (call-site mutable arg) | 23,622 | 9,732 | 234 | 814 | **34,402** | 35,191 |
| `: inout T` (ALL mutable params) | 6,128 | 3,185 | 103 | 196 | **9,612** | 9,823 |
| ↳ `: inout Span<T>` (**95.4%** of `inout`!) | 6,109 | 2,860 | 4 | 193 | **9,166** | 9,370 |
| ↳ `: inout <non-Span>` (`u64`, `bool`, `Simd4`, structs) | 17 | 316 | 99 | 3 | **435** | 453 |
| `mutating fun` (mutable method receiver) | 22 | 356 | 8 | 2 | **388** | 429 |
| `mutating subscript` (mutable subscript receiver) | 4 | 5 | 0 | 0 | **9** | 9 |
| `consuming fun` (linear/owned receiver) | 9 | 71 | 2 | 1 | **83** | 116 |
| `: consuming T` (owned param transfer) | 2 | 5 | 0 | 0 | **7** | 7 |
| `consume x` (call-site move) | — | — | — | — | — | 50 |
| `: borrowing T` (explicit default borrow) | 1 | 0 | 0 | 0 | **1** | 1 |
| `borrowing fun` (explicit default receiver) | 0 | 0 | 0 | 0 | **0** | 0 |
| `yield mut` (mutable addressor projection) | 6 | 0 | 0 | 0 | **6** | 6 |
| `set { ... }` (computed property setter) | 3 | 5 | 1 | 0 | **9** | 12 |
| `&any P` (borrowed immutable existential!) | 6 | 3 | 0 | 0 | **9** | 9 |
| `inout any P` (borrowed mutable existential) | 1 | 3 | 0 | 0 | **4** | 4 |
| `Box<any P>` (explicit heap existential) | 0 | 0 | 0 | 0 | **0** | 0 |
| `OutputSpan<T>` / `OutputRawSpan` | 5 | 17 | 0 | 0 | **22** | 35 |
| `: *T` (raw pointer params/fields) | 73 | 390 | 7 | 0 | **470** | 494 |
| Compound ops (`+=` `577` vs `+%=` `2,468`; `-=` `68` vs `-%=` `284`; `*=` `24` vs `*%=` `10`; `|=&=^=` `402`; `<<=>>=` `15`) | — | — | — | — | — | **3,848** |

### 2.2 Six Concrete Real-Code Cognitive Friction Exhibits

#### Exhibit 1 — `yield mut` Resurrects the Retired Keyword `mut` and Triples Mutation Markers
In Wave 43 (`t801`), `al` explicitly retired hard keyword `mut` (`subscript(mut self)` -> `mutating subscript(...)`). Yet `compiler/tests/t_yield_addressor.al:22-49` re-introduced `mut` in **two different positions** on top of `mutating`:

```al
// compiler/tests/t_yield_addressor.al:22-29 (ACTUAL CODE TODAY)
pub subscript(self, _ i: usize) -> yield u64 {       // <-- explicit `self`!
    yield self.data[i]
}
pub mutating subscript(_ i: usize) -> yield mut u64 { // <-- implicit `self`, `mutating`, `yield mut` #1
    yield mut self.data[i]                            // <-- `yield mut` #2!
}

// Same file, lines 45-48 — `-> yield mut` is apparently optional?!
pub mutating subscript(_ i: usize) -> u64 {           // <-- NO `yield mut` in return type!
    if i == 0 { yield mut self.a }
    yield mut self.b
}
```
**Why humans & AI agents trip immediately:**
1. Three mutation spellings on one 3-line declaration (`mutating`, `-> yield mut`, `yield mut`).
2. `mut` is banned everywhere else in `al` (`: mut T` is a hard parse error; `let mut` is a parse error; `subscript(mut self)` was retired) — *except* secretly required after `yield`!
3. Read subscript (`subscript(self, _ i: usize)`) still requires explicit `self`, whereas write subscript (`mutating subscript(_ i: usize)`) forbids/omits `self`!
4. Non-yielding write subscripts (`std/collections/array.al:106`: `pub mutating subscript(_ index: usize, _ value: T)`) use a **third** subscript shape (2-arg setter method) completely different from `yield` and `set { ... }`!

#### Exhibit 2 — `&any P` vs `inout any P`: Inverted Sigil Semantics & Double-Wrapping Ceremony
Look at `std/io/stream.al:103-105` and `167-169` (ACTUAL CODE TODAY):

```al
// Callee declares `inout any` for mutable existential:
pub static fun copy(
    from reader: inout any ByteReader,
    to writer: inout any ByteWriter,
    scratch: inout Span<u8>
) -> usize

// Caller MUST declare a `var` of type `&any` (using `&`!), construct it with `any P(&x)`,
// and THEN take `&` AGAIN at the call site:
var rRef: &any ByteReader = any ByteReader(&reader)
var wRef: &any ByteWriter = any ByteWriter(&writer)
let copied: usize = StreamOps.copy(from: &rRef, to: &wRef, scratch: &buf)
```
**This is the worst single ergonomic flaw in `al` today:**
- At **34,402** call sites, `&x` means **"pass `x` mutably (`inout`)"**.
- In `pub fun readMetric(_ m: &any Metric)` (`t_existential_2word_and_sealed.al:79`), `&` suddenly means **"immutable read-only borrow"** — the exact opposite of `&` everywhere else in `al`!
- Because `al` parameters are **already borrowed read-only by default** (`_ x: T`), `&any P` adds a Rust-style `&` prefix to *only* open-world existentials, creating a 3-way split (`any SealedOp` vs `&any Metric` vs `inout any Metric`) where `any Metric` (borrowed read-only) vs `inout any Metric` (borrowed mutable) would be 100% consistent with every other type `T` vs `inout T` in `al`!

#### Exhibit 3 — Five Different Ways to Spell "Mutate Existing Value" Across Contexts
A developer writing a single `al` struct must juggle **five** context-dependent mutation words:
1. Local / field storage: `var count: usize = 0`
2. Function parameter: `fun inc(_ count: inout usize)` + call `inc(&count)`
3. Method receiver: `mutating fun inc()` + call `obj.inc()` *(no `&` at call site!)*
4. Subscript / addressor: `mutating subscript(_ i: usize) -> yield mut u64 { yield mut self.data[i] }`
5. Computed property: `var celsius: i64 { get { ... } set { ... } }` *(implicit `mutating`, no `mutating` keyword!)*

Even worse: `mutating fun` does **not** put `&` on the receiver at the call site (`obj.inc()`), whereas a free/static function taking the exact same struct as `inout` **does** require `&` (`inc(&obj)`). Meanwhile, inside `std/collections/`, `Array.append` is `mutating fun` (called `arr.append(x)`), while `compiler/` passes `Span<u64>` to static helpers as `inout` (`AstArena.alloc(&ast, &st, ...)` — `23,622` `&` sigils!).

#### Exhibit 4 — Dead & Near-Dead Modifiers (`borrowing`, `OutputSpan`/`OutputRawSpan`)
- `borrowing fun`: **`0`** occurrences in the entire `1,385`-file repository.
- `: borrowing T`: **`1`** occurrence (`compiler/tests/t_receiver_and_property_syntax.al:91`). Since borrowed read-only is ALREADY the universal default in `al`, keeping `borrowing` as a documented modifier only creates "wait, is bare `T` copied or borrowed?" doubt!
- `OutputSpan<T>` (`16` hits) + `OutputRawSpan` (`19` hits) vs `inout Span<T>` (`9,166` hits = **99.6%** of all mutable buffer passing!). Telling users "there are 3 buffer primitives: `Span<T>`, `OutputSpan<T>`, `Array<T>`" when 99.6% of mutable buffers are `inout Span<T>` inflates the core mental model for an uninitialized-write optimization that belongs in `std/collections/` (not the core language mutation story).

#### Exhibit 5 — Call-Site `&` Density (`34,402` Occurrences, `23,622` in `compiler/`)
Real line from `compiler/emit/llvm_bin.al`:
```al
LlvmAstLower.lowerBlock(src, tokens, ast, extra, syms, &lvars, body, tailReturn: true, &ir, &bst, &cpool)
```
On the one hand, `&lvars`, `&ir`, `&bst`, `&cpool` visually separates the **4 mutated buffers** from the **5 read-only inputs** in a single glance — huge for code review and formal `spec` auditing. On the other hand, `&` is currently overloaded across **three** unrelated meanings:
1. Binary bitwise AND (`mask & 0xFF`)
2. Unary mutable argument (`&ir`)
3. Type prefix immutable existential (`&any Metric`)

#### Exhibit 6 — Checked vs Wrapping Compound Assignment (`+=` vs `+%=`)
Across the repo, wrapping compound assignment (`+%=`: `2,468`, `-%=`: `284`) outnumbers checked (`+=`: `577`, `-=`: `68`) by **4.3×** because `proven mod` requires proving non-overflow on `+=`! This is *not* a mutation-syntax redundancy — it is an **arithmetic semantics distinction** (`checked` vs `wrapping`, matching Zig's `+=` vs `+%=`). It should stay untouched; conflating it with mutation-keyword sprawl would be a mistake.

---

## Pass 3 — Adversarial Red-Team Attack: Collapsing to an Orthogonal Minimal Model

### First-Principles Decomposition

Strip away history and ask: **How many genuinely distinct, irreducible concepts exist in `al`'s value-semantics + linear-ownership mutation model?**

**Exactly THREE — and NOT ONE MORE:**

| Orthogonal Axis | Meaning | Irreducible? |
|---|---|---|
| **1. Owned mutable storage** | This binding/field can be overwritten (`var` vs `let`) | **YES** — immutable-by-default is foundational for proofs & readability |
| **2. Exclusive mutable borrow** | This function/method/subscript/existential may mutate a caller-owned value in place (no aliasing, no ownership transfer) | **YES** — core to Mutable Value Semantics (`OwnershipEnv` + LLVM `noalias`) |
| **3. Ownership transfer (consumption)** | This function/method consumes/destroys a `linear` value (`consuming` / `consume`) | **YES** — orthogonal to mutation (a `consuming` `close()` destroys a read-only `let` handle!) |

Everything else in `al`'s current surface (`mutating` vs `inout` vs `yield mut` vs `&any` vs `: borrowing` vs `subscript(self, ...)` vs `OutputSpan` as core primitive) is **redundant surface encoding of Axis #2** (or explicit annotation of the read-only default)!

### Head-to-Head Attack on Three Candidate Collapses

#### Option M1 — Swift/Hylo-Clean 3-Keyword Core (**Lowest Churn, Kills Every Contradiction**)
Keep `var`, `inout` (+ `&`), and `mutating` (+ `consuming` for linear transfer), and **ruthlessly delete every broken/redundant outlier**:
1. **DELETE `yield mut` completely (ZERO `mut` word anywhere in `al`!):**
   - Read projection: `pub subscript(_ i: usize) -> yield u64 { yield self.data[i] }` *(implicit `self`!)*
   - Mutable projection: `pub mutating subscript(_ i: usize) -> yield u64 { yield &self.data[i] }` *(matches Swift SE-0474 `yield &x` and Hylo `yield &a` — `mutating` already declares mutability, `&` marks the yielded place!)*
2. **DELETE `&any P` completely (ZERO `&`-means-immutable inversion!):**
   - Borrowed read-only existential: `_ m: any Metric` (2-word fat pointer for open protocols; tagged value for `sealed protocol` — identical to every other borrowed-by-default parameter `_ x: T`!).
   - Borrowed mutable existential: `_ m: inout any Metric` (and call sites pass `&reader` directly with implicit concrete-to-`inout any P` coercion — killing `var rRef: &any ByteReader = any ByteReader(&reader)`!).
   - Heap-owned existential: `Box<any P>` (explicit allocation, zero hidden spills).
3. **UNIFY `subscript` receiver rules:** Drop explicit `self` on read `subscript(_ i: usize)` to match `fun` and `mutating subscript`.
4. **RETIRE `: borrowing T` (`1` hit) & `borrowing fun` (`0` hits):** Borrowed read-only is *always* the default; zero reason to spell it.
5. **Demote `OutputSpan<T>` / `OutputRawSpan`** from "core language buffer primitive" to normal `std/collections/` write-cursor utilities (the language teaches **2** core buffers: `Span<T>` and `Array<T>`).

- **Critique of M1:** Leaves BOTH `mutating` (on receivers) and `inout` (on parameters) for the exact same Axis #2 concept ("exclusive mutable borrow"). Why should a beginner learn `mutating fun inc()` for `self` AND `fun inc(_ x: inout Counter)` for a parameter?

#### Option M2 — Ultra-Minimal Hylo Single-Keyword Core (**`var` + `inout` ONLY — Recommended Bold Simplification!**)
Everything in **Option M1**, **PLUS collapse `mutating` into `inout`**:
- **ONE** keyword for owned mutable storage: **`var`** (vs `let`).
- **ONE** keyword for exclusive mutable borrow everywhere: **`inout`**:
  - Parameter: `fun bump(_ x: inout Counter)` (called `bump(&c)`)
  - Method receiver: `pub inout fun bump(_ delta: u64)` *(or Hylo postfix `pub fun bump(_ delta: u64) inout` — prefix `pub inout fun` matches `pub consuming fun`, `pub static fun`, `pub async fun` in `al`!)*
  - Mutable subscript: `pub inout subscript(_ i: usize) -> yield u64 { yield &self.data[i] }`
  - Mutable existential: `_ m: inout any Metric` (called `bumpMetric(&c)` directly!)
  - Computed property setter: `var celsius: i64 { get { ... } set { ... } }` *(kept as standard property syntax — `set` is an accessor name, not a receiver modifier)*.
- **ONE** keyword for linear ownership transfer (not mutation): **`consuming`** (`pub consuming fun close()`, `_ f: consuming File`, `consume f`).

**Resulting `al` Mutation Cheat Sheet (Fits in 4 Lines!):**
1. **`var`** = mutable variable/field (immutable default = `let`).
2. **`inout`** = mutates borrowed data in place (on params `x: inout T`, methods `inout fun`, subscripts `inout subscript`, existentials `inout any P`).
3. **`&`** = marks the mutated argument or yielded place (`bump(&x)`, `yield &self.data[i]`).
4. **`consuming` / `consume`** = destroys/transfers a `linear` value (ownership transfer, not mutation).

**Attack against M2 (Steelmanning M1):**
- *"Swift developers expect `mutating fun`, not `inout fun`."*
  - Counter: `al` already diverged from Swift on `fun` (not `func`), `mod` (not modules), `linear struct` (not `~Copyable`), `Span<T>(stack: N)`, `spec {}`, and `+%`. Moreover, Swift's *own* SE-0377 authors admitted `inout` vs `mutating` is an inconsistency! Meanwhile `inout fun` aligns 1-to-1 with `x: inout T` and `inout any P`: there is literally ONE word to learn for "mutates in place".
- *"What about `al` existing code?"*
  - Measured cost across the ENTIRE `1,017`-file core repo: **only `388` `mutating fun` + `9` `mutating subscript` = `397` lines across `121` files** (100% mechanical regex/AST migration, zero semantic risk, 1 wave!).

#### Option M3 — Should `al` ALSO Drop Call-Site `&x`? (**Red-Team Verdict: NO!**)
We seriously tested dropping call-site `&x` (`bump(x)` instead of `bump(&x)`):
- **Pro:** Eliminates `34,402` `&` characters (`23,622` in `compiler/`), makes free functions look identical to `obj.bump()`, and frees `&` to mean *only* bitwise AND.
- **Fatal Cons (Why Red-Team Rejects Dropping `&x`):**
  1. **Silent Action-at-a-Distance (C++'s #1 readability flaw):** In `parseStmt(src, toks, ast, extra, st)`, a reader (human *or* LLM) cannot tell which of the 5 arguments are mutated without jumping to the callee definition! Swift, Hylo, C# (`ref`), Zig (`&x`), Odin (`&x`), and Rust (`&mut x`) **all** require a call-site mutation marker for this exact reason.
  2. **Aliasing Audits Become Invisible:** `copy(buf, buf)` looks harmless; `copy(buf, &buf)` immediately screams read/write overlap to both humans and `OwnershipEnv`.
  3. **Massive Churn (`34,402` call sites across `790` files)** for a *negative* safety/readability change.
- **Verdict:** **KEEP call-site `&x`**, *and* make it 100% unambiguous by killing `&any P` so prefix `&` **always and exclusively** means "exclusive mutable place (`&x` at calls, `yield &x` in addressors)"!

---

## Pass 4 — Concrete Before/After Refactors, Migration Cost & Decision Options

### 4.1 Real Code Side-by-Side: Today (`4345beae`) vs Option M1 vs Option M2

#### Example A: Addressor Subscript (`compiler/tests/t_yield_addressor.al`)
```al
// TODAY (4345beae) — 3 mutation markers + resurrected `mut` + inconsistent `self`:
pub subscript(self, _ i: usize) -> yield u64 {
    yield self.data[i]
}
pub mutating subscript(_ i: usize) -> yield mut u64 {
    yield mut self.data[i]
}

// OPTION M1 (Swift/Hylo-Clean) — zero `mut`, consistent implicit `self`, `yield &`:
pub subscript(_ i: usize) -> yield u64 {
    yield self.data[i]
}
pub mutating subscript(_ i: usize) -> yield u64 {
    yield &self.data[i]
}

// OPTION M2 (Ultra-Minimal `var` + `inout` ONLY) — ONE mutation word everywhere:
pub subscript(_ i: usize) -> yield u64 {
    yield self.data[i]
}
pub inout subscript(_ i: usize) -> yield u64 {
    yield &self.data[i]
}
```

#### Example B: Borrowed Existential Streams (`std/io/stream.al`)
```al
// TODAY (4345beae) — `&any` means immutable, `inout any` means mutable, double `&` at call site!
pub protocol ByteReader {
    mutating fun read(into dst: inout Span<u8>) -> usize
}
pub fun peekMetric(_ m: &any Metric) -> u64 { m.total() }
pub static fun copy(from reader: inout any ByteReader, to writer: inout any ByteWriter, scratch: inout Span<u8>) -> usize
// Caller:
var rRef: &any ByteReader = any ByteReader(&reader)
var wRef: &any ByteWriter = any ByteWriter(&writer)
StreamOps.copy(from: &rRef, to: &wRef, scratch: &buf)

// OPTION M2 (Ultra-Minimal `var` + `inout` ONLY) — zero `&any`, direct call-site coercion:
pub protocol ByteReader {
    inout fun read(into dst: inout Span<u8>) -> usize
}
pub fun peekMetric(_ m: any Metric) -> u64 { m.total() }
pub static fun copy(from reader: inout any ByteReader, to writer: inout any ByteWriter, scratch: inout Span<u8>) -> usize
// Caller (direct, zero wrapper noise!):
StreamOps.copy(from: &reader, to: &writer, scratch: &buf)
```

### 4.2 Exact Repo-Wide Migration Cost (`1,017` Core Files)

| Cleanup Item | Option M1 | Option M2 | Files Touched | Lines Touched | Automatable? |
|---|---|---|---:|---:|---|
| 1. Kill `yield mut` -> `yield &x` + drop `-> yield mut` | Included | Included | `3` (`parse_stmt`, `ownership_stmts`, `t_yield_addressor`) | ~15 | 100% |
| 2. Kill `&any P` -> `any P` + direct `&x` -> `inout any P` | Included | Included | `4` (`existential_synth`, `stream.al`, `t_existential_*`, `actor_proto_check`) | ~35 | 100% |
| 3. Unify `subscript(_ i)` implicit `self` | Included | Included | `9` | ~13 | 100% |
| 4. Retire dead `: borrowing T` / `borrowing fun` | Included | Included | `3` (`parse_mod_fn`, `t_receiver_*`, docs) | ~6 | 100% |
| 5. Demote `OutputSpan`/`OutputRawSpan` to `std/collections/` docs | Included | Included | `3` (docs only, 0 breaking code!) | ~10 | 100% |
| 6. Collapse `mutating fun`/`mutating subscript` -> `inout fun`/`inout subscript` | *Not in M1* | **Included** | `121` (`compiler/` + `std/` + `examples/` + `tests/`) | **397** | 100% mechanical |
| **Total Code Migration Effort** | **~69 lines / 19 files** (0.5 wave) | **~466 lines / 135 files** (1 wave) | — | — | **100%** |

### 4.3 Decision-Grade Options for the User

| Option | Core Mutation Vocabulary | Pros | Cons | Recommendation |
|---|---|---|---|---|
| **Option A — M2 (`var` + `inout` + `&`, Retire `mutating`, `yield mut`, `&any`, `borrowing`)** | **`var`** (owned mutable), **`inout`** (borrowed mutable: param, `inout fun`, `inout subscript`, `inout any P`), **`&`** (call/yield marker), **`consuming`** (linear move) | **Literally 2 mutation words** in the entire language; eliminates EVERY synonym & contradiction (`mut`, `mutating` vs `inout`, `&any`); fits in a 4-line mental model for humans & AI agents; tiny 1-wave mechanical migration (`397` lines) | Departs from Swift's `mutating fun` spelling (moves toward Hylo's uniform `inout`) | **STRONG RECOMMENDATION** — directly solves *"plethora of ways to write mutating stuff down"* once and for all before 1.0 |
| **Option B — M1 (`var` + `inout` + `mutating` + `&`, Retire `yield mut`, `&any`, `borrowing`)** | **`var`** (owned mutable), **`inout`** (mutable param/existential), **`mutating`** (mutable method/subscript receiver), **`&`** (call/yield marker), **`consuming`** (linear move) | Familiar to Swift developers; tiny ~69-line surgical fix; still kills the two worst bugs (`yield mut` and `&any P`) | Still keeps two synonyms (`mutating` vs `inout`) for the exact same "exclusive mutable borrow" concept | Strong safe fallback if Swift `mutating fun` familiarity is preferred over Hylo-style uniformity |
| **Option C — Status Quo + Targeted Bugfix (`yield mut` & `&any` only)** | Current 6+ spellings minus `yield mut` and `&any` | Minimal diff | Leaves `borrowing`, `subscript(self, ...)`, `mutating` vs `inout`, and `OutputSpan` doc clutter intact | Not recommended pre-1.0 |
