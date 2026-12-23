# Protocols vs. Macros, Foundational Protocols & Computed-Property / Dot-Shorthand Guidelines

## 1. Demoting Macros to Compiler-Synthesized Protocols

### Principle: Protocols Describe *What a Type Is*; Macros Rewrite *How Code Is Structured*
When a conformance has a single canonical, deterministic meaning derivable from stored fields or enum cases, users should write a **protocol conformance** (`struct Point: Equatable, Hashable`), **not** a macro attribute (`@derive(Equatable, Hashable)`).

| Capability | Classification | Canonical Surface in `al` | Rationale |
|---|---|---|---|
| **`Equatable`** | **Protocol (auto-synthesized)** | `struct S: Equatable` *(live in Phase 39!)* | Pure structural field-by-field `==` (`!=` derived). No user config needed; custom `operator ==` overrides synthesis cleanly. |
| **`Hashable`** | **Protocol (auto-synthesized)** | `struct S: Hashable` *(live in Phase 39!)* | Canonical `Hasher.combine*` sequence over stored fields. Custom `fun hash(into:)` overrides synthesis cleanly. |
| **`CaseIterable`** | **Protocol (auto-synthesized)** | `enum E: CaseIterable` *(live in Phase 40! `@derive(CaseIterable)` kept as alias)* | Unit enums have one canonical case list (`caseCount()`, `caseAt(_:)`) synthesized directly without `@derive`. |
| **`RawRepresentable`** | **Protocol (auto-synthesized)** | `enum E: RawRepresentable` *(live in Phase 40!)* | Synthesizes deterministic `rawValue` & `fromRawValue(_:)` directly from enum declarations with zero macro syntax. |
| **`OptionSet`** | **Protocol (auto-synthesized)** | `struct Flags: OptionSet` *(live in Phase 40!)* | `isEmpty`, `contains`, `union`, `intersection` synthesized automatically over `rawValue: u64` — no `@derive` needed! |
| **`Comparable`** | **Protocol (opt-in / explicit)** | `struct S: Comparable` | Ordering semantics are domain-specific (lexicographic vs semantic); explicit `<` or opt-in synthesis. |
| **`Codable` (`Encodable`/`Decodable`)** | **Protocol + optional `@field(N)` metadata** | `struct Msg: Codable` + `@field(1)` | JSON/wire serialization is a protocol conformance; `@field(N)` attaches Protobuf tag metadata. |
| **`@Observable` / `@derive(Observable)`** | **Macro (KEEP as macro)** | `@derive(Observable)` + `@ignored` | Rewrites stored properties into tracked getters/setters + mutation bitmask + observation registrar — genuinely changes storage & mutation hooks. |
| **`@propertyWrapper`** | **Macro (KEEP as macro)** | `@propertyWrapper` + `$projectedValue` | Rewrites property storage into `_prop` wrapper struct + synthesized getter/setter/projection. |
| **`@resultBuilder`** | **Macro (KEEP as macro)** | `@resultBuilder` | Transforms imperative statement blocks into builder combinator calls (`buildBlock`/`buildEither`). |
| **`#macro(...)` / `Code.repeat(reflect.*)`** | **Macro (KEEP as macro)** | `macro gen(...) -> Code` | Arbitrary compile-time AST/code generation (e.g., user-defined DSLs, boilerplate tables, custom derivations). |

> **Migration & Compatibility:** `@derive(Equatable, Hashable, CaseIterable, OptionSet)` remains 100% supported as an explicit opt-in alias, while **`struct S: Equatable, Hashable, OptionSet` and `enum E: CaseIterable, RawRepresentable` auto-synthesize directly** (`compiler/emit/value_derive_synth.al`, Phases 39–41) whenever no custom implementation is declared — with **zero legacy `@derive(Equatable|Hashable|OptionSet|CaseIterable|RawRepresentable)` remaining anywhere in `std/`** (locked as DevTools E2E invariant `#39`, `de61ca1e` / `a66583d2`)!

---

## 2. Foundational Swift-Inspired Protocol Hierarchy in `std/`

`al` already ships most of Swift's core protocol lattice, now completed with `Range`, `ClosedRange`, and `BidirectionalCollection`:

| Domain | Protocol / Value Type | Location | Purpose |
|---|---|---|---|
| **Value Identity & Equality** | `Equatable`, `Hashable`, `Comparable`, `Identifiable`, `Sendable`, `Releasable` | `std/core/{ops,protocols}.al` | Structural identity, hashing, ordering, thread-safe sendability, linear RAII |
| **Raw & Bitflag Values** | `RawRepresentable`, `CaseIterable`, `OptionSet`, `CustomStringConvertible`, `LosslessStringConvertible` | `std/core/protocols.al` | C/wire raw-value bridging, exhaustive enum enumeration, bitflag algebra |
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
