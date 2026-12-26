---
title: "Language Reference"
summary: "Concise MDN-style reference tables for al primitive types, operators, keywords, @derive macros, module policies, spec clauses, Target facts, and built-in intrinsics."
order: 2
part: "Language"
---

A dense, scannable reference for `al`'s type system, operators, keywords, formal specification grammar, and compiler-backed intrinsics.

## Primitive Types

| Type | Size | Description |
| --- | --- | --- |
| `u8`, `u16`, `u32`, `u64`, `u128` | 1, 2, 4, 8, 16 B | Unsigned fixed-width integers (`0 .. 2^N - 1`) |
| `i8`, `i16`, `i32`, `i64`, `i128` | 1, 2, 4, 8, 16 B | Signed two's-complement integers (`-2^(N-1) .. 2^(N-1) - 1`) |
| `usize`, `isize` | 4 or 8 B | Pointer-width unsigned/signed integers (`Target.pointerBits`) |
| `f32`, `f64` | 4, 8 B | IEEE 754 binary32 / binary64 floating-point numbers (exact IEEE-754 `fneg` so `-(+0.0) == -0.0`, lossless hex floats in `emit-llvm`, zero-import `.bitPattern`/`.abs`) |
| `bool` | 1 B | Boolean (`true` or `false`); required by `if`, `while`, `&&`, `||` |
| `void` | 0 B | Empty return type (omitted in idiomatic signatures) |
| `Str` | 8 B | Immutable NUL-terminated UTF-8 string slice (compile-time `.count`, native `==`/`!=` & `switch`, `"\(expr)"` interpolation, `b"..."` byte literals, `#"..."#` raw & `"""..."""` multiline strings) |
| `Span<T>` | 16 B | Borrowed contiguous slice `(ptr, count)` with bounds-checked `xs[i]`, stack allocation via `Span<T>(stack: N)`, and `.rawPtr` (`*T`) |
| `*T`, `*void` | 8 B | Typed raw pointers (`let p: *T` read-only, `var p: *T` / `inout *T` writable; deref `*p` & index `p[i]` inside `unsafe { ... }`) |
| `Simd2/4/8/16<T>` | 16 or 32 B | First-class hardware SIMD vectors: 128-bit `Simd2<f64>`, `Simd2<u64>`, `Simd4<f32>`, `Simd4<u32>`, `Simd16<u8>` and 256-bit `Simd8<f32>` (`<8 x float>`), `Simd8<u32>` (`<8 x i32>`) lowering to AVX2 `%ymm`, RVV 1.0, ARM64 NEON, and `wasm32` |

## Operators

| Category | Operators | Semantics |
| --- | --- | --- |
| Checked arithmetic | `+`, `-`, `*`, `/`, `%` | Checked integer/float arithmetic |
| Wrapping arithmetic | `+%`, `-%`, `*%` | Explicit modular two's-complement arithmetic (`mod 2^N`) |
| Bitwise & shifts | `&`, `|`, `^`, `<<`, `>>` | Bitwise AND, OR, XOR, left shift, right shift |
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` | Evaluates to `bool` |
| Logical & spec | `&&`, `||`, `!`, `==>` | Strict `bool`-only short-circuiting logic; `==>` logical implication in `spec` clauses |
| Assignment | `=`, `+=`, `-=`, `*=`, `/=`, `%=`, `+%=`, `-%=`, `*%=`, `<<=`, `>>=`, `|=`, `&=`, `^=` | Mutates `var` bindings, `inout` parameters and `mutating` receivers |
| Selection, casts & sugar | `cond ? a : b`, `expr as T`, `.(...)` | Ternary expression, explicit numeric cast, and contextual leading-dot construction |
| Ranges | `a..b` | Half-open range `[a, b)` for `for i in a..b` loops |

## Keywords (20 Hard Keywords + Contextual Modifiers)

`al` keeps a lean core of **20 hard keywords** (`with` and `mut` are retired; contextual modifiers like `yield`, `while`, `extern`, `limit`, `spec`, `requires`, `ensures`, `invariant`, `effects`, `where`, `async`, `await`, `actor`, `linear`, `local`, `draft`, `safe`, `proven`, `sealed` remain valid identifiers outside their syntactic slots):

| Group | Keywords & Contextual Modifiers |
| --- | --- |
| Modules & visibility | `mod`, `use`, `pub`, `private`, `local` |
| Declarations & FFI | `struct`, `linear`, `enum`, `linear enum`, `case`, `protocol`, `associatedtype`, `extend`, `actor`, `global`, `session`, `fun`, `init`, `macro`, `type`, `extern "C"`, `native` |
| Bindings, projections & ownership | `let`, `var`, `static`, `mutating`, `consuming`, `borrowing`, `inout`, `consume`, `yield`, `yield mut`, `self`, `Self` |
| Control flow | `if`, `else`, `guard`, `for`, `in`, `while`, `limit`, `switch`, `default`, `return`, `break`, `continue`, `defer`, `on_error` |
| Error handling | `throws`, `throw`, `try`, `do`, `catch` |
| Concurrency | `async`, `await`, `for await`, `isolated`, `nonisolated`, `concurrent` |
| Policies & verification | `draft`, `safe`, `proven`, `sealed`, `spec`, `requires`, `ensures`, `invariant`, `effects`, `effects(f)`, `ghost`, `unsafe` |
| Testing & literals | `suite`, `test`, `expect`, `require`, `true`, `false`, `nil`, `as`, `is`, `where` |

## Compile-Time Attributes, Protocols, Macros & `#assert` (`al expand`)

Compile-time synthesis uses a **fail-closed `lowerCamelCase` attribute registry** (unknown `@attr` or non-macro `@derive(...)` names fail closed in `SynthCore.validateAttributes` and `al lint` rule `128`) and a **unified `#name(...)` sigil** for macro invocation and `#assert(...)`. Inspect full expansion with `al expand [--auto] <file.al>`:

| Form | Syntax | Status / Meaning |
| --- | --- | --- |
| Swift-style `Codable` & macro-only `@derive` | `: Codable` / `: Encodable` / `: Decodable` (+ `@field(N)`), `@derive(Observable)` (+ `@ignored`) | **Shipped (`e8678c31` / `43149273` / `1ed40e44`):** zero-alloc `Codable`/`Encodable`/`Decodable` synthesis across JSON, Protobuf, TOML, and YAML (pre-quoted keys, single-pass `O(N)` decoding, `T?` optionals, nested structs, CT-6 `secret` firewall; `@derive(Codable)` remains supported); `Equatable`/`Hashable`/`Identifiable`/`Sendable` are Tier-0 inferred and `CaseIterable` (`allCases` + `for-in`), `RawRepresentable` (`var rawValue` + `init?(rawValue:)`), and `OptionSet: SetAlgebra, RawRepresentable` (28 hardware/lattice/CT-6 members) are Tier-1 protocol-synthesized |
| Concurrency `Sendable`, `~Sendable` & `@unchecked Sendable` | Automatic inference + `: Sendable` / `~Sendable` / `@unchecked Sendable` | **Shipped (`43149273` / `b710e3ca`):** `SendableCheck` enforces recursive `Sendable` isolation across `async let`, `TaskGroup.run`, and non-`private` `actor` parameters & return values; non-`Sendable` fields require explicit `@unchecked Sendable` |
| Property wrappers | `@propertyWrapper` (`wrappedValue` + `$projectedValue`) | **Shipped (`106bdc0e`):** real `al` local & struct-field backing storage, getter/setter forwarding, and `$projectedValue` synthesis |
| Unified hygienic macros (`#name(...)`) | `macro sq(x) = x *% x`, `macro bump(x, dst) = { let tmp: i64 = x *% 2; dst = tmp }`, `macro f(a) -> Code { Code.quote(...) }` + `Code.repeat(reflect.{fields,cases})`, invoked as `#sq(x)` / `#f(a)` | **Shipped:** hygienic declarative macros (local `let`/`var` bindings mangled to `__al_m_<id>_*` while preserving `.field` accesses and string literals) and Tier-1/Tier-2 sandboxed procedural macros with one `#name(...)` invocation sigil |
| Compile-time `#assert` & `reflect.*` | `#assert(reflect.{policy, effects, layout, typeName, sizeOf, alignOf, hasField, fieldCount, fieldName, caseCount, caseName, isLinear, isActor, isValueType, isSendable, isEquatable, isHashable, isIdentifiable})` | **Shipped:** zero-cost local & cross-module compile-time checks on policies, effects, layouts, field/case names, trait predicates, and `Target.*` |
| Thread-local storage & KeyPaths | `@threadLocal var`, `\Type.field`, `\.field`, `obj[keyPath: kp]` | **Shipped:** per-thread lazy-initialized TLS and typed read/write KeyPaths |
| DSLs & dynamic dispatch | `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable` | **Shipped:** `buildBlock`/`buildPartialBlock`/`buildEither`/`buildOptional` (ordered after `@propertyWrapper`) and dynamic member/call lowering |
| Budgets, wire layouts, FFI, trust boundaries & inlining | `@budget(maxTraps: 0, maxHeapAllocs: 0)`, `@packed(be\|le)`, `@bits(N)`, `@target(...)`, `@export("C")`, `@trustedBoundary("reason")`, `@inline`, `@unroll` | **Shipped:** fail-closed compile-time trap & heap-allocation budgets enforced in `al check`/`al verify`/`al build`, zero-copy big/little-endian packed bitfield wire structs (`@packed(be\|le)` + `@bits(N)`), attribute-form `@target(...)`, C-ABI exports (up to 24 parameters) & `extern "C"` blocks, audited OS/FFI trust boundaries (`al audit --boundaries`), and inline/unroll hints |

## Receivers, Parameter Modes & Computed Properties

A member `fun` of a struct, enum, actor, `extend` or protocol receives `self` implicitly; it is never written in the parameter list.

| Member | Receiver | Call |
| --- | --- | --- |
| `fun f()` | `self` borrowed (read-only) | `x.f()` |
| `mutating fun f()` | `self` exclusive and writable; the caller's value changes | `x.f()` on a `var` |
| `consuming fun f()` | `self` owned by the callee, which may modify its copy; a `linear` value is consumed | `x.f()` |
| `static fun f()` | none; `self` is an error | `T.f()` |
| `init(...)` | builds `Self` | `T(...)` |

Parameters are borrowed by default. Write the mode after the colon: `_ x: inout T` (exclusive, writable by the callee; the call site says `&x`), `_ x: consuming T` (ownership transfers; the call site says `consume x`), `_ x: borrowing T` (explicit default). Retired `: mut T` and `: move T` parameter syntax is hard-rejected at parse time (`d36f2047`).

Operators and subscripts keep an explicit `self` parameter (`operator fun ==(self, _ other: Self) -> bool`, `subscript(mut self, _ index: usize, _ value: T)`), since they have no implicit receiver.

Computed properties are members without storage: `var area: f32 { self.width * self.height }`, `var side: f32 { get { ... } set { ... } }` (setter receives `newValue` or `set(name)`), or zero-copy borrowing accessors via `yield` / `yield mut` coroutines. A type-level property is `static var count: usize { ... }`, a constant is `static let name: T = value`. A property is read as `x.area` and assigned as `x.side = 2.0`; it is not callable as a method.

## Module Policies

| Policy | Syntax | Guarantees |
| --- | --- | --- |
| Draft | `draft mod name` | Type-checked; relaxed verification for early experiments |
| Safe *(default)* | `mod name` / `safe mod name` | Memory, linear ownership, and `effects unsafe` isolation enforced |
| Proven | `proven mod name` | Formal `spec` verification and RUP proof checking via `al verify` |
| Sealed | `sealed mod name` | Full `proven` proofs + strict cryptographic/security audit surface (`--certify-rup`, `--cert-ct`) |

## `spec` Clauses & Effect Tags

| Clause / Effect | Syntax | Meaning |
| --- | --- | --- |
| Precondition | `requires <bool-expr>` | Precondition verified at call sites and assumed inside the callee |
| Postcondition | `ensures <bool-expr>` | Postcondition verified on return (`result` binds the return value) |
| Loop invariant | `invariant <bool-expr>` | Loop/state invariant checked inductively by `al verify` |
| Default total | *(omitted)* | Pure/total function (`effects total` is redundant and omitted by `al format`) |
| `unsafe` | `effects unsafe` | Permits typed `*T` pointer dereference, low-level allocators, FFI `native fun`, and unchecked platform bridges |
| `io.*` | `effects io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap` | Canonical scoped I/O capabilities **transitively enforced** by `al check`/`al verify` (`4685a84e`) and aligned with `al.toml` `[capabilities]` |
| `constant_time` | `effects constant_time` | Audited for secret-independent control flow and memory access across ARM64 and `x86_64` (`al cert-ct` / `--cert-ct` `PostRaCtCert`, `9/9` `x86_64` crypto fixtures certified) |
| Effect polymorphism | `spec { effects(f) }` · `effects(f) \| no_alloc` | Forwards higher-order function parameter effects (`f`) through generic combinators and iterator adapters without duplicating pure vs effectful signatures |
| `no_alloc` / `no_recursion` | `effects no_alloc, no_recursion` | Prohibits heap allocation or recursive call graphs; linear RAII cleanup on throwing paths (`let x = try ...`) flushes strictly already-initialized bindings (ASan/UBSan + TSan clean) |

## Compile-Time `Target` Facts & Composable `target(...)` Modifiers

| Fact / Modifier | Type / Cases | Folding & Composition Rules |
| --- | --- | --- |
| `Target.os` | `.macOS`, `.iOS`, `.linux` | Compare with `==` / `!=` or exhaustive `switch Target.os` |
| `Target.arch` | `.arm64`, `.x86_64`, `.x86`, `.riscv64`, `.wasm32` | Compare with `==` / `!=` or `switch Target.arch` |
| `Target.pointerBits` / `Target.pointerWidth` | `64`, `32` | Compile-time pointer width integer constant |
| `Target.hasNeon`, `Target.hasAvx2`, `Target.hasRvv`, `Target.hasSimd128`, `Target.hasSha512` | `true`, `false` | Compile-time ISA capability predicates narrowed in single-pass `--target all` presence-condition propagation |
| `Target.isDebug` | `true`, `false` | Compile-time boolean constant |
| Composable `target(<preds>)` | `fun`, `test`, `extern "C" { ... }`, `native fun` | Single or comma-separated predicates (e.g. `target(darwin)`, `target(posix)`, `target(arm64, macos)`, `target(posix, ptr64)`, `target(riscv64, rvv)`); unknown predicates fail closed at parse time; unguarded cross-target calls or platform FFI boundaries fail closed with **`E0419`** (arch/OS mismatch) or **`E0420`** (`ptr32`/`ptr64` width mismatch) |
| Constant selection & multi-target checking | `static let isApple: bool = Target.os != .linux` · default `--target all` (`--target host` opt-in) · `--target a,b` · `al.toml` `[package] targets = [...]` | `if isApple { ... }` folds away untaken branches before codegen; `al check` and `al verify` default to `--target all` (checking all target partitions in one pass with transitive target-mask inference, with `536/536` `100.0%` `std/` modules passing under both `al verify --auto` and `al check --target all --auto`) |

## Core Compiler Intrinsics & Standard Primitives

| Intrinsic / Module | Purpose |
| --- | --- |
| `al.std.core.literals` (`ExpressibleByStringLiteral`, `ExpressibleByIntegerLiteral`, `ExpressibleByBooleanLiteral`) | Protocol-dispatched literal construction across `String`, `Substring`, `StringBuilder`, `Span<u8>`, and user types |
| Typed `*T` pointers, `Box<T>`, `ObjectPool<T>`, `Shared<T>`, `SpanIter<T>` (`al.std.core.{box,object_pool,shared}`, `al.std.collections.iter`) | Safe single-owner heap boxes (`Box<T>`), generational 24-byte ABA-safe arenas (`ObjectPool<T>`/`ObjectHandle`), cycle-free atomic refcounted sharing (`Shared<T>`, `0` leaks), zero-alloc monomorphized pull+fused-`fold` iterators (`SpanIter<T>`, `RangeIter`, `.filter().map().take().skip().fold().collectInto(&out)`), and checked-effect `*T` raw memory ops (`0` legacy `u64ToPointer` in `compiler/`) |
| `Simd2<f64>`, `Simd4<f32>`, `Simd4<u32>`, `Simd16<u8>` (`al.std.intrinsics.simd`) | Portable hardware SIMD lanes (NEON / SSE / AVX / WASM, including `fma`, `min`, `max`, `sdot`/`udot`, `zero`, `loadF16` `fcvtl`, `tbl`, `movemask64`, `Simd.clmul64`/`Bits.clmul64` `pmull.1q`) plus hardware `Math.fma32`/`fma64`, FP16 `Math.f16BitsToF32`/`f32ToF16Bits` (`fcvt`), and 1-cycle IEEE-754 bitcasts `Math.f32ToBits`/`bitsToF32`/`f64ToBits`/`bitsToF64` |
| `Atomic<T>` (`al.std.concurrency.atomic`) | Hardware atomic load, store, fetch-add, compare-exchange |
| `ConstantTime` (`al.std.crypto.constant_time`) | Side-channel-free select, compare, wipe, and `barrier` zeroization |
| `ObjCRuntime`, `ObjCObject`, `AutoreleaseScope` (`al.std.platform.objc`) | Image- & signature-verified Apple Objective-C bridge (folded out on Linux) |
| `expect`, `require`, `PbtGen`, `PbtShrink`, `PbtReplay`, `PbtBudget`, `PbtTape` (`al.std.testing.{expect,pbt,pbt_tape}`) | Built-in test assertions, deterministic seeded property generators/shrinkers, zero-alloc Conjecture choice-tape shrinking, replay tokens, and resource budgets |
| `DiffGraph`, `Octagon` (`al.std.formal.{diff_graph,octagon}`) | Overflow-checked difference-constraint (`x - y <= c`) and sparse `2V`-node Octagon (`±x ± y <= c`) solvers with `O(|witness|)` Farkas replay (`59/59` Z3 5.3.1 verified) |
| `SharSearch`, `JsonBitmaskScanner` (`al.std.core.search`, `al.std.text.json_simd`) | Branchless Shar lower-bound binary search and 64-byte carry-add escape-aware JSON bitmask scanner |

See also: [The al Book](/book/01-get-started/) and [Standard Library API Reference](/api/).
