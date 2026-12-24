# Protocols vs. Opportunistic Inference vs. Macros, Foundational Protocols & Computed-Property / Dot-Shorthand Guidelines

## 1. Binding 4-Tier Protocol vs. Opportunistic Inference vs. Macro Governance Charter

### Core Law: Protocols Describe *What a Type Is*; Opportunistic Inference Unlocks *Silicon Speed*; Macros Only *Rewrite Storage, Wire Schemas, or ASTs*

Every conformance and code-generation mechanism in `al` belongs to **exactly one** of four binding tiers (enforced by the compiler, `CT-6`, and `AlStyleLinter` rule `18` — `redundant_protocol_derive`, shipped in Phase 42 `4fbf4218`):

| Tier | Mechanism | Members | Compiler / Silicon Optimization & Hard Rules |
|---|---|---|---|
| **Tier 0 — Opportunistic Inference** | **Zero boilerplate** *(manual override ALWAYS wins)* | **`Equatable`**, **`Hashable`**, **`Identifiable`**, **`Sendable`** *(opt-out via `~Sendable`)* | Inferred automatically whenever purely structural AND unlocking direct codegen/concurrency wins (including **recursive nested POD structs** and **explicit `: Equatable, Hashable` POD structs**, Phase 44 `21e8f22d`):<br>• **`Equatable`**: branchless word-wise bitwise `xor`/`or`/`icmp eq ... 0` IR (`0` branches, `0` calls, `memory(none)`) for 1–8 flattened `i64` words of flat or nested non-`secret`, non-`linear` integer/bool/enum POD structs (accelerated via `Wire.symSynthEqBit` even when `: Equatable` is declared explicitly).<br>• **`Hashable`**: inline register word hashing via `Hasher.combineU64` (`0` extra functions, `0` 512 B stack spills; accelerated via `Wire.symSynthHashBit`).<br>• **`Identifiable`**: 1-instruction zero-call `entity.id()` direct field extract for structs with a stored `id` field.<br>• **`Sendable`**: inferred recursively across nested struct fields for non-`linear`, non-`local` value types free of `*T` raw pointers, borrowed `Span<T>`, and nested non-`Sendable` members (plus `actor`s), with `~Sendable` opt-out and complete concurrency isolation enforcement across **`async let`**, **`TaskGroup.run`**, and **non-`private` `actor` parameters & return values** (`SendableCheck`, Phases 43–45 `d36f2047`). |
| **Tier 1 — Protocol + Compiler Synthesis** | **`: Protocol`** *(ZERO `@derive`)* | **`CaseIterable`** (`static var allCases` `BidirectionalCollection` + `for c in E.allCases`), **`RawRepresentable`** (`var rawValue` + failable `init?(rawValue:)`), **`OptionSet: SetAlgebra, RawRepresentable`** (28 hardware/lattice/mutating/CT-6 members via `OptionSetSynth`) *(plus explicit `: Equatable` / `: Hashable` / `: Identifiable` / `: Sendable`)* | Single canonical meaning derivable from fields or enum cases; synthesized directly from the protocol conformance (`value_derive_synth.al`, `optionset_synth.al`, Phases 39–48 `1ed40e44`) without macro syntax — zero legacy `caseCount()`/`caseAt()`/`fromRawValue()`. |
| **Tier 2 — Behavioral Protocol Only** | **Manual conformance required** | **`Comparable`**, **`Sequence`**, **`Collection`**, **`BidirectionalCollection`**, **`CustomStringConvertible`**, **`Error`**, **`Releasable`** | Domain-specific semantics that cannot be uniquely deduced from field layout (e.g., lexicographic vs. semantic ordering, custom formatting, resource teardown). |
| **Tier 3 — Macros (Strict Boundary)** | **`@derive(Codable, Observable)`**, **`@propertyWrapper`**, **`@resultBuilder`**, **`#macro(...)`** | **`@derive(Codable)`**, **`@derive(Observable)`** (+ `@ignored`), **`@propertyWrapper`** (+ `$projectedValue`), **`@resultBuilder`**, **`#macro(...)`** / `Code.repeat(reflect.{fields,cases})` | **ONLY permitted** when code generation must **change stored layout, inject hidden storage/dirty bitmasks, generate external wire formats/schemas, or transform AST/DSL syntax**. All legacy protocol `@derive` aliases are **hard-rejected** at compile time by `SynthCore.validateAttributes` AND flagged by **`al lint` rule `128`** + **`AlStyleLinter` rule `18`** (`redundant_protocol_derive`, Phase 43 `43149273`)! |

### Hard Governance Invariants (Enforced by Compiler & Linter)
1. **Manual Override Precedence, `Hashable`/`Equatable` Contract & Sticky `~Sendable` (Non-Negotiable, Phases 46–47 `fff9033a` / `3eaf1c41`):** An explicit `operator fun ==`, `fun hash(into:)`, or `fun id()` **ALWAYS overrides** Tier-0 opportunistic inference — even when nested inside an outer POD struct declared *before* `extend CustomInner` (transitive declaration-order POD clearing in `SemaTraits`), while defining a custom `operator ==` without a matching custom `fun hash(into:)` is **rejected at compile time** (`reject/183`, preserving `a == b ⇒ hash(a) == hash(b)`). `~Sendable` is **strictly sticky** (dominating `: Sendable`); opportunistic `rec.id()` supports nested structs and is disabled on `linear struct`.
2. **Recursive CT-6 Security Firewall (Fail-Closed, Phases 46–47 `fff9033a` / `3eaf1c41`):** Types containing direct or **recursively nested** `secret` fields (`Wire.symHasSecretBit()` bit `60`, `reject/182`) **NEVER** opportunistically infer `Equatable` or `Hashable`, AND explicit `: Equatable`/`: Hashable` on them is rejected at compile time unless the author provides an explicit `effects constant_time` implementation.
3. **Round-2 Transitive Concurrency `Sendable` Fortress (`SendableCheck`, Phases 43–47 `3eaf1c41`):** Tracks non-`Sendable` flow transitively through aliases, ternaries, struct field extracts, `Span<T>`-returning calls, instance methods, and `Span<NoSend>` subscripts, and rejects non-`Sendable` captures, **`async let` return-edge escapes**, **mutable outer `var` write races**, nested concurrency (`TaskGroup.run` ↔ `async let`), `test` blocks (`SendableCheck.checkTest`), `actor` / `extend Actor` / `actor init(...)`, and non-`private` `actor` stored fields (**`208/208` soundness PASS, `0` XFAIL**).
4. **Compile-Time Trait Reflection (`compiler/verify/reflect_traits.al`):** `#assert(reflect.isSendable(T))`, `#assert(reflect.isEquatable(T))`, `#assert(reflect.isHashable(T))`, and `#assert(reflect.isIdentifiable(T))` verify both inferred and manually declared conformances recursively (including single-line declarations) at compile time with zero runtime cost.
5. **Hard-Enforced Macro Boundary & Explicit Enum Raw Values (`SynthCore` + `al lint` rule `128` + `AlStyleLinter` rule `18`):** `@derive(...)` accepts **only `Codable` and `Observable`** (block-comment-safe `AttrSynth`, explicit enum raw values supported in `RawRepresentable`, exact `Observable` matching in rule `128`); legacy protocol `@derive(...)` aliases, `--allow-legacy-naming`, and `: mut`/`: move` (including in `protocol` requirements) are hard-rejected by the compiler (`43149273` / `d36f2047` / `fff9033a` / `3eaf1c41`).

---

## 2. Foundational Swift-Inspired Protocol Hierarchy in `std/`

`al` already ships most of Swift's core protocol lattice, now completed with `Range`, `ClosedRange`, and `BidirectionalCollection`:

| Domain | Protocol / Value Type | Location | Purpose |
|---|---|---|---|
| **Value Identity & Equality** | `Equatable`, `Hashable`, `Comparable`, `Identifiable`, `Sendable`, `Releasable` | `std/core/{ops,protocols}.al` | Structural identity, hashing, ordering, thread-safe sendability, linear RAII |
| **Raw, Set Algebra & Bitflags** | `RawRepresentable` (`var rawValue`, `init?(rawValue:)`), `CaseIterable` (`allCases` + `for-in`), **`SetAlgebra`** *(NEW Phase 48!)*, `OptionSet: SetAlgebra, RawRepresentable` (`28` members incl. BLSI/BLSR/`popcount64`/CT-6), `CustomStringConvertible`, `LosslessStringConvertible` | `std/core/protocols.al` | Fail-closed C/wire raw-value bridging, zero-alloc enum iteration, full hardware & CT-6 bitflag/set algebra (`OptionSet`, `BitSet256`, `Set<T>`) |
| **Numeric & Stride Lattice** | `AdditiveArithmetic`, `Numeric`, `SignedNumeric`, `Strideable`, `BinaryInteger`, `FixedWidthInteger`, `SignedInteger`, `UnsignedInteger`, `FloatingPoint`, `BinaryFloatingPoint` | `std/core/numeric.al` | Generic verified arithmetic & distance/advance stepping |
| **Intervals / Ranges** | **`Range` (`lower..<upper`)**, **`ClosedRange` (`lower...upper`)** | **`std/core/range.al`** *(NEW Phase 39!)* | First-class half-open & closed interval values with `.isEmpty`, `.count`, `.contains(_:)`, `.overlaps(_:)`, `.clamped(...)` |
| **Collection Lattice** | `IteratorProtocol`, `Sequence`, `IteratorSequence`, `SpanIterable`, `Collection`, **`BidirectionalCollection`** *(NEW Phase 39!)*, `MutableCollection`, `RandomAccessCollection` | `std/collections/sequence.al` | Zero-cost separation between single-pass sequences, borrowing `Span` views, indexed collections, bidirectional traversal, mutation, and O(1) random access |
| **Literal Conversion** | `ExpressibleBy{Integer,Float,Boolean,String,Array,Dictionary,Nil,StringInterpolation}Literal` | `std/core/literals.al` | Clean literal ergonomics without implicit runtime coercions |

---

## 3. Computed Property vs. Zero-Argument Method & Dot-Shorthand Policy

### Rule 1 — Use a Computed Property (`pub var name: T { ... }`) Instead of `fun name() -> T` When:
1. The operation is **O(1)** (constant-time, no loops over unbounded data),
2. It is **pure / side-effect-free** (no mutation, no I/O, no heap allocation, no traps/throws),
3. It answers **"what is this value's property/state?"** rather than performing an action (`isEmpty`, `count`, `area`, `isSigned`, `isFloat`, `isSpan`, `isCmp`, `bitWidth`, `lowerBound`, `upperBound`, `isValid`, `passed`).

### Rule 2 — Keep a Zero-Argument Method (`fun action() -> T`) When:
1. It **mutates** or **consumes** `self` (`pop()`, `clear()`, `take()`, `release()`, `clone()`),
2. It performs **O(n)** work, **allocates**, **throws**, or has **I/O effects** (`hash()`, `encodeJson()`, `readLine()`, `nowNanoseconds()`),
3. It is a **factory / conversion** that creates a new resource or changes representation (`makeIterator()`, `toOwned()`, `asSpan()`).

### Rule 3 — Use `pub static let` + Dot-Shorthand (`.add`, `.i64`, `.empty`) for Constant Nominal Values
Instead of zero-argument constant factories like `LlvmOp.add()` or `LlvmTy.i64()` that force verbose call syntax and block `.member` contextual shorthand:
- **Prefer `pub static let`** (or `enum` cases when exhaustive switching is desired):
  ```al
  // Before (verbose, no dot shorthand):
  LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), lhs, rhs)
  let ty = LlvmTy.i64()

  // After (clean static-let constants + contextual `.member` shorthand):
  LlvmBuilder.binop(&ir, &bst, .add, lhs, rhs)
  let ty: LlvmTy = .i64
  if ty.isSigned && op.isCmp { ... }
  ```
- **Cross-Module Dot-Shorthand & `Self.<static>` Chaining (Phase 41, `a66583d2`):** Contextual `.member` shorthand works across module boundaries in both binary comparisons and call arguments (`Meters.zero == .zero`, `PortNumber.http < .https`, `LlvmOp.isCmp(.icmpEqOp)`, `LlvmTy.isFloat(.f64Ty)`), alongside fluent `Self.<static>` / `Self(...)` receiver chaining (`Self.tls.union(.audit).contains(.tls)`) and chained struct-returning computed properties (`box.spanRange.isEmpty`).
- **Exemplary Migration (Phases 39–41):** `compiler/emit/llvm_ir_ty.al` exposes **`pub static let` constants** (`.add`, `.sub`, `.mul`, `.load`, `.store`, `.i64`, `.u8`/`.i8`, `.pointer`), **zero-cost `==`/`!=`** (`o == .addOp`, `t == .i32Ty`), and **computed properties** (`op.isCmp`, `ty.isSigned`, `ty.isFloat`, `ty.isSpan`, `ty.intBits`), and `std/core/range.al` models `Range.empty`, `r.isEmpty`, and `r.count` strictly under this policy!
