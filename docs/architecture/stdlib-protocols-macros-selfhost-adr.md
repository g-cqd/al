# ADR: Semantic `std/` Architecture, Protocol Lattice, Two-Tier Macro Engine & Lockstep Self-Hosting

**Status:** Locked (2026-12-20) — ready for 5-wave execution.  
**Scope:** `al` Stage-0 (`Sources/`), Self-Hosted `al_pure` (`bootstrap/`), Standard Library (`std/`).

---

## 1. Locked Architectural Decisions

### 1.1 Standard Library Structure & Semantic Naming
- **Umbrella module imports + `internal` helpers:** Callers import semantic domains (`use al.std.time`, `use al.std.encoding.json`, `use al.std.http`, `use al.std.crypto`). Internal tables/kernels (`swiss_layout`, `hpack_huffman_table`, `sfnt_tables`) stay module-private.
- **Data formats under `std/encoding/`:** `std/encoding/{json, protobuf, toml, yaml, csv, html, base64, hex}`. `std/text/` owns `String`, `UTF8`, `ASCII` only.
- **Clean facade + opt-in `.wire`/`.sys`:** Top-level `al.std.http` exposes `HTTPClient`, `HTTPServer`, `HTTP.Request`, `HTTP.Response`, `HTTP.Status`, `HTTP.Headers`, `HTTP.Router`; low-level codecs live under explicit `al.std.http.wire` and OS primitives under `al.std.net.sys`.
- **Full semantic consolidation (zero standards-jargon filenames or duplicate types):**
  - Merge `std/time/civil.al` + `std/core/calendar.al` → `Date` / `Calendar`; replace `std/time/rfc3339.al` with `Date.ISO8601` / `Date.HTTP`.
  - Unify `std/time/clock.al` + `std/testing/clock.al` into `Clock` / `InstantProtocol` / `Duration` (`ContinuousClock`, `SystemClock`, `TestClock`).
  - Consolidate `Array<T>` / `Vector<T>` / `OwnedVector*` → `Array<T>`, `OwnedMapU64` → `Dictionary<K, V>`.
  - Fold `FloatMath` into `FloatingPoint` / `f32` / `f64` methods; fold `BigEndian`/`Bits`/`CheckedMath` into `FixedWidthInteger`; absorb `std/mem/` into `std/core/`; deduplicate `UTF8Decoder`, `SplitMix64`, `Alignment`, `EdgeSet`, and static `*Ops`/`*Math` bags.

### 1.2 Protocol Lattice & Compiler Foundations
- **Compiler foundations (Wave 2):**
  1. Built-in primitive conformances & `extend` on primitives (`extend i64: FixedWidthInteger`).
  2. Protocol extension default implementations (`extend Collection { ... }`).
  3. Conditional conformances (`extend Array<T>: Equatable where T: Equatable`).
  4. Primary associated types (`some Sequence<i64>`, `some Collection<u8>`).
  5. Borrowing `Span`-backed iteration (SE-0516 `Iterable` style for `linear` collections without copying or consuming).
- **Core protocol lattice (Wave 3):**
  - Value & identity: `Equatable`, `Comparable`, `Hashable`, `Identifiable`, `Sendable`, `Releasable`, `Error`, `CustomStringConvertible`, `LosslessStringConvertible`, `RawRepresentable`, `CaseIterable`, `OptionSet`, `Codable` (`Encodable` & `Decodable`).
  - Numeric lattice: `AdditiveArithmetic` → `Numeric` → `SignedNumeric`, `Strideable`, `BinaryInteger` → `FixedWidthInteger` / `SignedInteger` / `UnsignedInteger`, `FloatingPoint` → `BinaryFloatingPoint`.
  - Collections & literals: `Collection: Sequence`, `ExpressibleBy{Integer,Float,Boolean,String,Array,Dictionary,Nil,StringInterpolation}Literal`.
- **Pruning:** Delete `Sliceable` (fold into `Collection`); unify `Animatable` + `Interpolatable` → `VectorArithmetic` / `Animatable`; unify `ClockSource` + `ControllableClock` + `Instant` → `Clock` + `InstantProtocol`; remove `ExpressibleByIntegerLiteral` abuse from `ByteRing`/`BumpArena`/`AsyncLatch`/`SimulationWorld`; audit single-use DI protocols.

### 1.3 Two-Tier Macro Engine, `@Observable`, `@propertyWrapper` & Dynamic APIs (Wave 4)
- **Unified `@Name` syntax for all macros** (leaving `#` exclusively for comptime `#{ ... }` / `#param`):
  - Attached roles (additive-only, Swift SE-0389 discipline): `member`, `accessor`, `memberAttribute`, `peer`, `extension`.
  - Freestanding roles: `expression` (`@expect(...)`, `@url(...)`, `@file`, `@line`), `declaration` (`@warning(...)`, `@error(...)`).
- **Two-tier execution engine (minimizing cold & incremental build time while maximizing safety):**
  - **Tier 0 — Hygienic Declarative + Introspection Macros:** Zero compile step (~0 ms cold, < 0.1 ms expand). Supports quasiquoted AST templates + compile-time declaration introspection (`@fields(Self)`, `@cases(Self)`, `@methods(Self)`, `@typeName(Self)`). Powers `@Observable`, `@propertyWrapper`, `@OptionSet`, `@Equatable`, `@Hashable`, `@CaseIterable`, `@expect`, `@require`, `@warning`, `@error`.
  - **Tier 1 — Procedural Pure-`al` Macros in a Deterministic Sandbox VM:** Compiled directly to compact bytecode/WASM (zero external plugin binaries, zero `swift-syntax` bloat, zero host `libLLVM` dependency for checking/LSP; 2–15 ms cold). Statically enforces `effects pure, no_io` (forbids `unsafe`, `native fun`, filesystem, network, clock, RNG) and runs under strict fuel + memory caps (10M steps / 16 MiB).
  - **Incremental caching:** Memoized in `IncrementalQueryEngine` (`key = SHA256(macro_digest || role || decl_signature_digest || args_tokens)`) with Salsa early cutoff (editing a method body does not re-expand struct-level macros) and `ALBC1`-enveloped disk persistence (`.al-cache/macros.bin`).
  - **Soundness:** All macros expand to plain `al` AST **before `AlCheck`, `AlVerify`, and `ConstantTimeIRAuditor`**, and are inspectable via `al expand`.
- **`@Observable` (semantic modes, zero-overhead default):**
  - `@Observable` (default — inline change tracking): Tier-0 macro generating backing fields + inline branchless `get`/`set` updating `changeRevision: u64` and `changedFields: u64` bitmask (0 ns read, ~0.5 ns write, 0 heap allocs, 100% `FormalSAT`-provable) + `@ObservationIgnored`. Replaces hardcoded `observable struct` and removes `isObservable` from all 17 compiler files.
  - `@Observable(.notifying)` (opt-in live subscriber notifications, semantic name describing use case rather than internal storage): adds `withObservationTracking` subscriber hooks for reactive UI invalidation.
- **`@propertyWrapper` via Tier-0 macro engine:**
  - Any struct marked `@propertyWrapper` (exposing `wrappedValue` and optional `projectedValue`) automatically registers an implicit Tier-0 `peer + accessor` macro (`_prop`, `prop` getter/setter, optional `$prop`). Zero separate compiler subsystem, 0 ms build tax, 0 ns runtime overhead, and SE-0401 no-implicit-actor-isolation from day one.
- **Dynamic & ergonomic language features:**
  - `@dynamicMemberLookup` (both `Str` and strongly-typed `KeyPath<Root, Value>` `\Type.field`).
  - `callAsFunction(...)` (statically typed callable values) + `@dynamicCallable`.
  - `@resultBuilder` for declarative UI / HTML / SQL / router DSLs.

---

## 2. Five-Wave Lockstep Execution Roadmap

| Wave | Focus | Self-Hosting (`al_pure`) Lockstep Requirement | Exit Gate |
|---|---|---|---|
| **Wave 1** | Green CI + `al_pure` parity foundation | Cross-platform `al_pure` (Linux x86-64/ARM64 + LLVM 18–23 ORC + `clang`/`ld`), `Optional<T>` tagged lowering (`{ i1, T }`, `nil`, `??`, `if let`/`guard let`), Tuple lowering (`.0`/`.label`/destructuring) | macOS + Linux CI green; Wheeler DDC Stage-1 == Stage-2 passing with `Optional` & Tuple bootstrap tests |
| **Wave 2** | Compiler protocol foundations | Primitive conformances & `extend`, protocol extension defaults, conditional conformances, primary associated types, borrowing `Span` iteration in both Stage-0 and `bootstrap/` | `extend i64: FixedWidthInteger`, generic `Collection<T>`, borrowing `for` on `linear Array<T>` verified & self-hosted |
| **Wave 3** | Full core protocol lattice & pruning | `Error`, `Numeric`/`BinaryInteger`/`FixedWidthInteger`/`FloatingPoint`, `RawRepresentable`/`OptionSet`/`CaseIterable`, `Codable`, `Collection: Sequence`, literal protocols; prune noisy protocols | Zero single-use/broken protocols; primitives satisfy generic numeric/order/hash bounds; `FormalSAT` axioms proven |
| **Wave 4** | Two-tier Macro Engine + `@Observable` + `@propertyWrapper` + Dynamic APIs | `@Name` parser/AST + Tier-0 expander + Tier-1 sandbox VM + `IncrementalQueryEngine` cache + `al expand`, `@Observable` / `@Observable(.notifying)`, `@propertyWrapper`, `@dynamicMemberLookup` (`Str` + `KeyPath`), `callAsFunction`, `@dynamicCallable`, `@resultBuilder` in Stage-0 & `bootstrap/` | Hardcoded `isObservable` deleted from 17 files; `@Observable` benchmarks match/beat hardcoded IR; cold macro expand < 1 ms, cached < 0.2 ms |
| **Wave 5** | Full `std/` semantic overhaul & umbrella modules | Umbrella imports + `internal` helpers, `std/encoding/`, `al.std.time` (`Date`/`Clock`), `al.std.observation`, `al.std.http` + `.wire`, full deduplication & methodization | All `std/` tests, `al verify`, `al lint`, `al-harness --profile=full`, docs-site & Wheeler DDC 100% green |
