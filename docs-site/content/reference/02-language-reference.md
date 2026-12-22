---
title: "Language Reference"
summary: "Concise MDN-style reference tables for al primitive types, operators, keywords, module policies, spec clauses, Target facts, and built-in intrinsics."
order: 2
part: "Language"
---

A dense, scannable reference for `al`'s type system, operators, keywords, formal specification grammar, and compiler-backed intrinsics.

## Primitive Types

| Type | Size | Description |
| --- | --- | --- |
| `u8`, `u16`, `u32`, `u64` | 1, 2, 4, 8 B | Unsigned fixed-width integers (`0 .. 2^N - 1`) |
| `i8`, `i16`, `i32`, `i64` | 1, 2, 4, 8 B | Signed two's-complement integers (`-2^(N-1) .. 2^(N-1) - 1`) |
| `usize`, `isize` | 4 or 8 B | Pointer-width unsigned/signed integers (`Target.pointerBits`) |
| `f32`, `f64` | 4, 8 B | IEEE 754 binary32 / binary64 floating-point numbers |
| `bool` | 1 B | Boolean (`true` or `false`); required by `if`, `while`, `&&`, `||` |
| `void` | 0 B | Empty return type (omitted in idiomatic signatures) |
| `Str` | 8 B | Immutable NUL-terminated UTF-8 string slice (compile-time `.count`, native `==`/`!=` & `switch`, `"\(expr)"` interpolation, `#"..."#` raw & `"""..."""` multiline strings) |
| `Span<T>` | 16 B | Borrowed contiguous slice `(ptr, count)` with bounds-checked `xs[i]` and `.rawPtr` (`*T`) |
| `*T`, `*void` | 8 B | Typed raw pointers (`let p: *T` read-only, `var p: *T` / `inout *T` writable; deref `*p` & index `p[i]` inside `unsafe { ... }`) |

## Operators

| Category | Operators | Semantics |
| --- | --- | --- |
| Checked arithmetic | `+`, `-`, `*`, `/`, `%` | Traps on overflow/underflow/div-by-zero; verified safe by FormalSAT in `proven` modules |
| Wrapping arithmetic | `+%`, `-%`, `*%` | Explicit modular two's-complement arithmetic (`mod 2^N`) |
| Bitwise & shifts | `&`, `|`, `^`, `<<`, `>>` | Bitwise AND, OR, XOR, left shift, right shift |
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` | Evaluates to `bool` |
| Logical | `&&`, `||`, `!` | Strict `bool`-only short-circuiting logic (linear values cannot be consumed on RHS) |
| Assignment | `=`, `+=`, `-=`, `*=`, `/=`, `%=` | Mutates `var` bindings, `inout` parameters and `mutating` receivers |
| Selection & casts | `cond ? a : b`, `expr as T` | Ternary expression and explicit numeric type cast |
| Ranges | `a..b` | Half-open range `[a, b)` for `for i in a..b` loops |

## Keywords

| Group | Keywords |
| --- | --- |
| Modules & visibility | `mod`, `use`, `pub`, `private`, `local` |
| Declarations | `struct`, `linear`, `enum`, `linear enum`, `case`, `protocol`, `associatedtype`, `extend`, `actor`, `global`, `session`, `fun`, `init`, `macro`, `type`, `native` |
| Bindings & ownership | `let`, `var`, `static`, `mutating`, `consuming`, `borrowing`, `inout`, `consume`, `self`, `Self`, `threadlocal` |
| Control flow | `if`, `else`, `guard`, `for`, `in`, `while`, `limit`, `switch`, `default`, `return`, `break`, `continue`, `defer`, `on_error` |
| Error handling | `throws`, `throw`, `try`, `do`, `catch` |
| Concurrency | `async`, `await`, `isolated`, `nonisolated`, `concurrent` |
| Policies & verification | `draft`, `safe`, `proven`, `sealed`, `spec`, `requires`, `ensures`, `invariant`, `effects`, `ghost`, `unsafe` |
| Testing & literals | `suite`, `test`, `expect`, `require`, `expectTrap`, `true`, `false`, `nil`, `as`, `is`, `where` |

## Unified `@Name` Macros & Dynamic APIs

All attached and freestanding macros share unified `@Name` syntax (leaving `#` strictly for compile-time `#param` values). Macros expand into plain `al` AST before type-checking and `FormalSAT` verification, and can be inspected with `al expand <file.al>`.

| Form | Syntax | Meaning |
| --- | --- | --- |
| Observation | `@Observable`, `@Observable(.notifying)`, `@ObservationIgnored` | Generates inline dirty-mask + version tracking (`obs_revision`, `obs_dirty`) with opt-in subscriber hook |
| Property wrappers | `@propertyWrapper`, `@Boxed<T>` | Lowers stored fields to `_prop` backing storage, `wrappedValue` accessors, and optional `$prop` projected value |
| Synthesis | `@Equatable`, `@Hashable`, `@OptionSet`, `@CaseIterable`, `@Codable` | Tier-0 hygienic conformance synthesis checked & verified as plain `al` |
| Dynamic & DSL | `@dynamicMemberLookup`, `@dynamicCallable`, `callAsFunction`, `@resultBuilder` | String & typed KeyPath (`lens[\Type.x]`, `lens[\.x]`) lookup, callable structs, and declarative builders |
| Declarative & Sandbox | `macro name(a, b) = expr`, `macro fun f(...) -> T`, `@url(...)`, `@expect(...)`, `@require(...)` | Tier-0 expression macros and Tier-1 pure, fuel-bounded, memoized procedural sandbox macros |

## Receivers, Parameter Modes & Computed Properties

A member `fun` of a struct, enum, actor, `extend` or protocol receives `self` implicitly; it is never written in the parameter list.

| Member | Receiver | Call |
| --- | --- | --- |
| `fun f()` | `self` borrowed (read-only) | `x.f()` |
| `mutating fun f()` | `self` exclusive and writable; the caller's value changes | `x.f()` on a `var` |
| `consuming fun f()` | `self` owned by the callee, which may modify its copy; a `linear` value is consumed | `x.f()` |
| `static fun f()` | none; `self` is an error | `T.f()` |
| `init(...)` | builds `Self` | `T(...)` |

Parameters are borrowed by default. Write the mode after the colon: `_ x: inout T` (exclusive, writable by the callee; the call site says `&x`), `_ x: consuming T` (ownership transfers; the call site says `consume x`), `_ x: borrowing T` (explicit default).

Operators and subscripts keep an explicit `self` parameter (`operator fun ==(self, _ other: Self) -> bool`, `subscript(mut self, _ index: usize, _ value: T)`), since they have no implicit receiver.

Computed properties are members without storage: `var area: f32 { self.width * self.height }`, or `var side: f32 { get { ... } set { ... } }` where the setter receives `newValue` (or `set(name)`). A type-level property is `static var count: usize { ... }`, a constant is `static let name: T = value`. A property is read as `x.area` and assigned as `x.side = 2.0`; it is not callable as a method.

## Module Policies

| Policy | Syntax | Guarantees |
| --- | --- | --- |
| Draft | `draft mod name` | Type-checked; relaxed verification for early experiments |
| Safe *(default)* | `mod name` / `safe mod name` | Memory, linear ownership, and `effects unsafe` isolation enforced |
| Proven | `proven mod name` | Every arithmetic, bounds, and `spec` obligation proven by FormalSAT/IC3 |
| Sealed | `sealed mod name` | Full `proven` proofs + strict cryptographic/security audit surface |

## `spec` Clauses & Effect Tags

| Clause / Effect | Syntax | Meaning |
| --- | --- | --- |
| Precondition | `requires <bool-expr>` | Assumed inside callee; proven at every call site |
| Postcondition | `ensures <bool-expr>` | Proven on return (`result` binds the return value) |
| Loop invariant | `invariant <bool-expr>` | Verified inductively across bounded loop iterations |
| Default total | *(omitted)* | Pure/total function (`effects total` is redundant and omitted by `al style`) |
| `unsafe` | `effects unsafe` | Permits `UnsafeRawBuffer`, FFI `native fun`, and unchecked platform bridges |
| `io<...>` | `effects io<window>`, `effects io<fs>`, `effects io<net>` | Scoped side-effect capability tag |
| `constant_time` | `effects constant_time` | Audited for secret-independent control flow and memory access (`--strict-ct`) |
| `no_alloc` / `no_recursion` | `effects no_alloc, no_recursion` | Prohibits heap allocation or recursive call graphs |

## Compile-Time `Target` Facts

| Fact | Type / Cases | Folding Rules |
| --- | --- | --- |
| `Target.os` | `.macOS`, `.iOS`, `.linux` | Compare with `==` / `!=` or exhaustive `switch Target.os` |
| `Target.arch` | `.arm64`, `.x86_64`, `.wasm32` | Compare with `==` / `!=` or `switch Target.arch` |
| `Target.pointerBits` | `64`, `32` | Compile-time integer constant |
| `Target.isDebug` | `true`, `false` | Compile-time boolean constant (set by `--debug`) |
| Constant selection | `static let isApple: bool = Target.os != .linux` | `if isApple { ... }` folds away untaken branches before codegen |

## Core Compiler Intrinsics & Standard Primitives

| Intrinsic / Module | Purpose |
| --- | --- |
| `al.std.core.literals` (`ExpressibleByStringLiteral`, `ExpressibleByIntegerLiteral`, `ExpressibleByBooleanLiteral`) | Protocol-dispatched literal construction across `String`, `Substring`, `StringBuilder`, `Span<u8>`, and user types |
| `UnsafeRawBuffer` (`alloc`, `realloc`, `free`) & typed `*T` pointers | Checked-effect raw memory operations (`effects unsafe` / `unsafe { ... }`) |
| `Simd2<f64>`, `Simd4<f32>`, `Simd16<u8>` (`al.std.intrinsics.simd`) | Portable hardware SIMD lanes (NEON / SSE / AVX / WASM) |
| `Atomic<T>` (`al.std.concurrency.atomic`) | Hardware atomic load, store, fetch-add, compare-exchange |
| `ConstantTime` (`al.std.crypto.constant_time`) | Side-channel-free select, compare, and `barrier` zeroization |
| `ObjCRuntime`, `ObjCObject`, `AutoreleaseScope` (`al.std.platform.objc`) | Image- & signature-verified Apple Objective-C bridge (folded out on Linux) |
| `expect`, `require`, `expectTrap` (`al.std.testing.expect`) | Built-in test assertions with source diagnostics and leak/TSan support |

See also: [The al Book](/book/01-get-started/) and [Standard Library API Reference](/api/).
