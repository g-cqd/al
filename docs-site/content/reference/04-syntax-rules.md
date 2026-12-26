---
title: "Syntax Decisions & Rules"
summary: "Canonical specification of al's Three-Pillar Surface Grammar, naming conventions, ownership rules, arithmetic semantics, capability alignment, and the engineering rationale behind each rule."
order: 4
part: "Specification"
---

Every syntactic choice in `al` is designed to keep code **visually unambiguous to humans, fast to parse in a single pass, and directly analyzable by `al verify`**. This page documents the canonical rules enforced by the parser, type checker, verifier, and `al lint`.

## 1. The Three-Pillar Surface Grammar

`al` strictly partitions its surface syntax into three visually disjoint namespaces so a reader never has to guess whether a construct is built into the language, attaches metadata/synthesis to a declaration, or expands/evaluates at compile time:

| Pillar | Syntax | Role | Examples |
| --- | --- | --- | --- |
| **1. Core Keywords** | Bare lowercase identifiers | Fundamental language semantics (control flow, types, ownership, policies) | `fun`, `struct`, `linear`, `local`, `actor`, `spec`, `throws`, `defer`, `proven mod` |
| **2. Attributes (`@lowerCamelCase`)** | `@name` or `@name(args)` | Declarative metadata, macro synthesis, budgets, storage, and ABI/trust-boundary tags attached to declarations (13 canonical fail-closed attributes, zero legacy `snake_case` aliases) | `@derive(Codable, Observable)`, `@field(N)`, `@ignored`, `@threadLocal`, `@propertyWrapper`, `@budget(maxTraps: 0)`, `@export("C")`, `@trustedBoundary`, `@inline`, `@unroll` |
| **3. Compile-Time Directives & Macros (`#name(...)`)** | `#name(...)` | Compile-time code expansion and zero-cost local & cross-module compile-time assertions | `#sq(x)`, `#makeScaleFn(scaleBy7, 7)`, `#assert(reflect.fieldCount(ObjectHandle) == 2)`, `#assert(reflect.fieldName(ObjectHandle, 0) == "index")`, `#assert(reflect.caseName(GateDecision, 0) == "allow")` |

### Binding 4-Tier Protocol vs. Opportunistic Inference vs. Macro Governance
- **Tier 0 — Opportunistic Inference & Zero-Call Explicit POD Fast Path (`Equatable`, `Hashable`, `Identifiable`, `Sendable`):** Inferred automatically for flat and **recursive nested POD structs** (`1..8` flattened words) — and equally accelerated when `: Equatable, Hashable` is declared explicitly — unlocking branchless word-wise POD `xor`/`or` `Equatable`, inline `Hasher.combineU64` `Hashable`, 1-insn `rec.id()` `Identifiable` (including nested structs, disabled on `linear struct`), and **transitively checked** `Sendable` (with **sticky `~Sendable`** dominating `: Sendable`, explicit **`@unchecked Sendable`** required for structs containing non-`Sendable` fields, rejecting non-`Sendable` aliases/ternaries/subscripts, **`async let` return escapes**, **mutable outer `var` write races**, nested concurrency, `test` blocks, `actor`/`extend Actor`, `actor init`, and non-`private` `actor` fields). **Manual overrides (`operator ==`, `hash(into:)`, `id()`) ALWAYS win regardless of declaration order**, pairing manual `operator ==` with auto-synthesized `Hashable` is **rejected at compile time**, and the **recursive CT-6 firewall** (`Wire.symHasSecretBit()`) blocks both opportunistic and explicit `: Equatable`/`: Hashable`/`: Codable` on direct or nested `secret` types without a manual `constant_time` implementation. Queryable at compile time via `#assert(reflect.{isSendable,isEquatable,isHashable,isIdentifiable}(T))`.
- **Tier 1 — Protocol + Compiler Synthesis (`CaseIterable`, `RawRepresentable`, `OptionSet: SetAlgebra`, `Codable` / `Encodable` / `Decodable`):** Conform via `: Protocol` without `@derive` syntax: `CaseIterable` synthesizes a zero-alloc `static var allCases` `BidirectionalCollection` supporting `for c in E.allCases`, `RawRepresentable` synthesizes `var rawValue` + fail-closed `init?(rawValue:)` honoring explicit raw values, `OptionSet` synthesizes 28 hardware (`popcount64`/BLSI/BLSR), full `SetAlgebra` lattice, mutating, and CT-6 wire-hardened members, and **`Codable`/`Encodable`/`Decodable`** synthesize zero-alloc, single-pass `O(N)` JSON, Protobuf, TOML, and YAML codecs (`@field(N)` for Protobuf tags, manual overrides win, CT-6 `secret` firewall enforced).
- **Tier 2 — Behavioral Protocols (`Comparable`, `Sequence`, `Collection`, `BidirectionalCollection`, `CustomStringConvertible`, `Error`, `Releasable`):** Manual conformance required because domain semantics cannot be deduced from field layout.
- **Tier 3 — Macros Strictly Bounded (`@derive(Codable, Observable)`, `@propertyWrapper`, `@resultBuilder`, `#macro`):** Permitted **only** for storage/dirty-bitmask rewriting, wire schemas, or AST/DSL transforms. Protocol `@derive(...)` aliases are rejected at compile time by **`SynthCore.validateAttributes`**, **`al lint` rule `128`**, and **`AlStyleLinter` rule `18`** (`redundant_protocol_derive`).
- **No silent unknown attributes:** Writing an unrecognized `@foo` or an unknown trait inside `@derive(...)` is a hard compile error with exact line numbers — typos can never silently turn off a security or synthesis guarantee.
- **Strictly `lowerCamelCase` attribute names:** Attribute names use `lowerCamelCase` (`@ignored`, `@threadLocal var`, `@propertyWrapper`, `@budget`, `@export`, `@trustedBoundary`), with zero legacy `snake_case` aliases.
- **Single `#name(...)` hygienic macro invocation sigil:** Both declarative (`macro sq(x) = x *% x`, `macro bump(x, dst) = { let tmp = ...; ... }` with automatic `__al_m_<id>_*` local-binding mangling preserving caller locals and `.field` accesses) and procedural (`macro f(n) -> Code { ... }`, including Tier-2 `Code.repeat(reflect.{fields,cases})`) macros are always invoked as `#name(...)`, making compile-time expansion unmistakable at every call site. `@propertyWrapper` expands before `@resultBuilder` so wrapped locals inside builder functions lower cleanly.

## 2. Type, Function & Parameter Rules

| Rule | Syntax | Rationale |
| --- | --- | --- |
| **Explicit public signatures** | `pub fun clamp(_ x: i64, max: i64) -> i64` | Public API boundaries are always self-documenting and checkable without whole-program type inference. |
| **Swift-style argument labels** | `_ x: T` (unlabeled) vs `min lower: T` (labeled) | Eliminates positional-argument confusion at call sites (`clampPayload(x, min: 0, max: 1500)`). |
| **Trailing default parameters** | `pub init(minBytes: u32, burst: u32 = 64)` | Keeps overload resolution unambiguous and positional call sites predictable. |
| **Implicit `self` receiver** | `fun`, `mutating fun`, `consuming fun`, `static fun` | Receiver ownership mode is declared once on the method header instead of repeated in parameter lists; only `operator fun` and `subscript` write explicit `self`. |
| **Computed property vs. zero-arg method** | `pub var isEmpty: bool { ... }` vs `pub mutating fun pop()` | Use a computed property for O(1), pure, side-effect-free state queries (`isEmpty`, `count`, `isSigned`, `isCmp`); keep a `fun name()` method for mutation, consumption, O(n) work, allocation, throwing, I/O, or resource factories. |
| **`pub static let`, cross-module dot-shorthand & `Self` chains** | `Meters.zero == .zero`, `PortNumber.http < .https`, `LlvmOp.isCmp(.icmpEqOp)`, `Self.tls.union(.audit).contains(.tls)` | Constant nominal values should be `pub static let` (or `enum` cases) rather than zero-arg factory calls, enabling concise cross-module `.member` shorthand in comparisons and call arguments, plus fluent `Self.<static>`/`Self(...)` chaining (`a66583d2`). |
| **Explicit parameter ownership** | `_ x: T` (`borrowing`), `_ x: inout T` (`&x`), `_ x: consuming T` (`consume x`) | Mutation and ownership transfer are visible at **both** declaration and call site; retired `: mut T` / `: move T` syntax is hard-rejected at parse time (`d36f2047`). |
| **No `class` keyword** | Use `struct`, `linear struct`, `local struct`, `actor`, `protocol`, `any Protocol`, `Box<T>`, `ObjectPool<T>`, `Shared<T>` | Eliminates ARC retain cycles, hidden heap allocations, and shared mutable aliasing by construction; `Box<T>`, generational `ObjectPool<T>`, cycle-free `Shared<T>`, and zero-vtable `any Protocol` cover heap, graph, shared, and dynamic-dispatch needs cleanly. |
| **No implicit numeric coercions** | `wide as u32`, `byte as u64` | Prevents silent truncation, sign flips, and width mismatches across 32/64-bit targets. |
| **Strict `bool` conditions** | `if count > 0`, `while idx < n` | Integers and pointers never coerce to `bool`; eliminates `if (x = 0)` bugs. |

## 3. Arithmetic & Control-Flow Rules

| Rule | Syntax | Rationale |
| --- | --- | --- |
| **Checked arithmetic by default** | `+`, `-`, `*`, `/`, `%` | Undefined wraparound and division-by-zero are rejected by `al verify` unless proven safe. |
| **Explicit wrapping arithmetic** | `+%`, `-%`, `*%`, `+%=`, `-%=`, `*%=` | Modular two's-complement math (hashing, ring indices, PRNGs) is opt-in and visually distinct. |
| **Exhaustive `switch` & value-position `switch`/`do`** | `switch v { case .a { ... } case .b(let n) if n > 0 { ... } }`, `addTwo(switch k { ... }, do { try f() } catch _ { 0 })` | Adding a new enum case surfaces unhandled dispatch sites immediately; value-position `switch`/`do` keeps nested expressions concise. |
| **Explicit capture-list closures** | `{ [scale, bias] (_ x: i64) -> i64 in x *% scale +% bias }` | Captures are named explicitly at the closure boundary so readers and `al verify` see every captured value with zero hidden heap environments. |
| **Bounded loops (`while`, `while let`, `limit N`)** | `while cond { ... }`, `while let x = next() { ... }`, `while idx < frame.count limit 65_536 { ... }` | Contextual `while` / `while let` loops plus explicit `limit N` bounds on untrusted inputs for static termination verification. |
| **Nested lvalue assignments** | `grid[i].cell.val = x`, `state.buf[idx] +%= 1` | Direct mutation through chained struct fields and indexed slices without temporary copies. |
| **Explicit error flow** | `throws(E)`, `try`, `throw`, `do { ... } catch e { ... }`, `defer(on_error)` | Every failure path is visible in both the signature and the call site with zero hidden exception tables. |

## 4. Policies, `spec` Contracts, Capabilities & Budgets

| Rule | Syntax | Rationale |
| --- | --- | --- |
| **Progressive policy headers** | `draft mod`, `mod` (`safe`), `proven mod`, `sealed mod` | Lets teams prototype fast in `draft`/`safe` and ratchet critical modules up to formal RUP/CT verification without switching languages. |
| **Total by default (`effects total` omitted)** | Omit `effects total`; list only non-total effects | Keeps pure functions concise (`al format` strips redundant `effects total`). |
| **Unified dotted `effects io.*` capabilities** | `effects io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap` | One canonical vocabulary across source `spec` blocks, **cross-module transitive** `al check`/`al verify` enforcement (`cross_caps.al`), and `al.toml` `[capabilities]`. |
| **Fail-closed `@budget(...)`** | `@budget(maxTraps: 0, maxHeapAllocs: 0)` | Turns zero-trap and zero-allocation (`Span(heap:)` / `Span(capacity:)`) performance invariants into compile-time errors rather than informal comments. |
| **Confined `unsafe`** | `unsafe { ... }` or `effects unsafe` | Every raw pointer dereference or FFI boundary is auditable by `al audit --boundaries [--binary]` and `al sarif`. |

## 5. Formatting, Naming & File Discipline (`al format` / `al lint` / `al style`)

| Rule | Standard | Enforced By |
| --- | --- | --- |
| **Identifiers** | `UpperCamelCase` for types/protocols/modules; `lowerCamelCase` for functions, methods, variables, enum cases, and `@attributes` | `al lint`, `al style` |
| **Indentation & width** | 4 spaces, no tabs, 120-character soft line limit, no unnecessary semicolons | `al format`, `al style` |
| **File length cap & 13 default lint rules** | **`<= 500` lines per `.al` file** across `compiler/` and `std/`, plus all 13 active default rules (`ruleMask = 8191`, `W0001`–`W0213`) | `al lint` (`0` violations across `850+` files, configured in `al.toml` `[lint]`) |
| **Documentation comments** | `///` with runnable ```` ```al ```` blocks (or `no-run` / `verify-fail` / `ignore`) | `al doc --check`, `al doc --verify`, `al test --doc` |
| **Synced book/tutorial snippets** | `<!-- al:snippet path.al#region -->` stripped before HTML render, checked in CI | `al doc --sync`, `al doc --sync-check`, `al doc --verify` |
