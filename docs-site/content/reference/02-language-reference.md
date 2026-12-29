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
| `f32`, `f64` | 4, 8 B | IEEE 754 binary32 / binary64 floating-point numbers (exact IEEE-754 `fneg` so `-(+0.0) == -0.0`, exact `f32` truncation on direct/compound/nested/indexed struct-field assignments, lossless hex floats in `emit-llvm`, zero-import `.bitPattern`/`.abs`) |
| `bool` | 1 B | Boolean (`true` or `false`); required by `if`, `while`, `&&`, `||` |
| `void` | 0 B | Empty return type (omitted in idiomatic signatures) |
| `Str` | 8 B | Immutable NUL-terminated UTF-8 string slice (compile-time `.count`, UTF-8 byte-value `==`/`!=` across `Str`, `String`, and `Span<u8>`, zero-alloc `switch` on `Str`/`Span<u8>`/`String` incl. SSO/heap & multi-pattern `case "a", "b"`, `"\(expr)"` interpolation including direct `return "\(...)" -> String`/`String?`, `b"..."` byte literals, `#"..."#` raw & `"""..."""` multiline strings) |
| `Span<T>` | 16 B | Borrowed contiguous slice `(ptr, count)` with bounds-checked `xs[i]`, stack allocation via `Span<T>(stack: N)`, and `.rawPtr` (`*T`) |
| `*T`, `*void` | 8 B | Typed raw pointers (`let p: *T` read-only, `var p: *T` / `inout *T` writable; deref `*p` & index `p[i]` inside `unsafe { ... }`) |
| `Simd2/4/8/16<T>` | 16 or 32 B | First-class hardware SIMD vectors: 128-bit `Simd2<f64>`, `Simd2<u64>`, `Simd4<f32>`, `Simd4<u32>`, `Simd16<u8>` and 256-bit `Simd8<f32>` (`<8 x float>`), `Simd8<u32>` (`<8 x i32>`) lowering to AVX2 `%ymm`, RVV 1.0, ARM64 NEON, and `wasm32` |

## Operators

| Category | Operators | Semantics |
| --- | --- | --- |
| Checked arithmetic | `+`, `-`, `*`, `/`, `%` | Checked integer/float arithmetic |
| Wrapping arithmetic | `+%`, `-%`, `*%` | Explicit modular two's-complement arithmetic (`mod 2^N`) |
| Bitwise & shifts | `&`, `|`, `^`, `<<`, `>>` | Bitwise AND, OR, XOR, left shift, right shift |
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` | Evaluates to `bool` (`Str == Str` compares UTF-8 bytes; zero-alloc cross-type `==`/`!=` across `String`, `Span<u8>`, and `Str`) |
| Logical & spec | `&&`, `||`, `!`, `==>` | Strict `bool`-only short-circuiting logic; `==>` logical implication in `spec` clauses |
| Assignment | `=`, `+=`, `-=`, `*=`, `/=`, `%=`, `+%=`, `-%=`, `*%=`, `<<=`, `>>=`, `|=`, `&=`, `^=`, `_ = expr` | Mutates `var` bindings, `inout` parameters and `mutating` receivers; bare `_ = expr` discards non-linear return values with full RAII drop (linear handles remain rejected `E0102`) |
| Selection, casts, optionals & sugar | `cond ? a : b`, `a?.b?.c`, `opt ?? fallback`, `try? expr`, `expr as T`, `.(...)`, bare operators as unannotated fn args (`+`, `-`, `*`, `<`, `!`, `==`), custom `infix`/`prefix` operators (`**`, etc.) | Ternary expression (including `Span<T>` / `Span<Str>` / `Array<T>` literals), single-eval multi-hop optional chaining (`c.next()?.val`, `r.mid()?.leaf()?.v`), signedness-preserving nil-coalescing (`T?` -> `T`), `try?` optional error lifting, explicit numeric cast, contextual leading-dot construction, operator-as-function-argument shorthand (`xs.iter().fold(0, +)`, `arr.sorted(by: <)`, `flags.iter().map(!)`), and user-defined `infix`/`prefix` operators |
| Ranges & iteration | `a..b`, `a...b`, `for (i, x) in xs.enumerated()`, `outer: for ...` / `break outer` / `continue outer` | Half-open `[a, b)` and closed `[a, b]` ranges (in loops and `switch` range patterns), zero-alloc indexed tuple iteration via `.enumerated()`, and labeled loops |

## Keywords (20 Hard Keywords + Contextual Modifiers)

`al` keeps a lean core of **20 hard keywords** (`with` and `mut` are retired; contextual modifiers like `yield`, `while`, `extern`, `limit`, `spec`, `requires`, `ensures`, `invariant`, `effects`, `where`, `async`, `await`, `actor`, `linear`, `local`, `draft`, `safe`, `proven`, `sealed` remain valid identifiers outside their syntactic slots):

| Group | Keywords & Contextual Modifiers |
| --- | --- |
| Modules & visibility | `mod`, `seam mod`, `use`, `import wit`, `pub`, `private`, `local` |
| Declarations & FFI | `struct`, `linear`, `enum`, `linear enum`, `case`, `protocol`, `sealed protocol`, `associatedtype`, `extend`, `actor`, `global`, `session`, `fun`, `init`, `macro`, `type`, `extern "C"` |
| Bindings, projections & ownership | `let`, `var`, `static`, `mutating`, `consuming`, `borrowing`, `inout`, `consume`, `any P`, `inout any P`, `Box<any P>`, `yield`, `yield &x`, `self`, `Self` |
| Control flow & optionals | `if`, `else`, `if let x`, `if case .v(let x) = e`, `guard`, `guard let x else`, `for`, `in`, `while`, `while let x`, `limit`, `switch` (with `a..b`/`a...b` ranges), `default`, `return`, `break`, `continue` (with labeled loops `outer:`), `defer`, `on_error`, `T?`, `a?.b`, `??`, `try?`, `catch .variant`, `Result<T, E>` |
| Error handling | `throws`, `throw`, `try`, `do`, `catch` |
| Concurrency | `async`, `await`, `for await`, `isolated`, `nonisolated`, `concurrent` |
| Policies & verification | `draft`, `safe`, `proven`, `sealed`, `seam`, `spec`, `requires`, `ensures`, `invariant`, `equiv(scalar)`, `effects`, `effects(f)`, `ghost`, `unsafe` |
| Testing & literals | `suite`, `test`, `expect`, `require`, `true`, `false`, `nil`, `as`, `is`, `where` |

## Compile-Time Attributes, Protocols, Macros & `#assert` (`al expand`)

Compile-time synthesis uses a **fail-closed `lowerCamelCase` attribute registry** (unknown `@attr` or non-macro `@derive(...)` names fail closed in `SynthCore.validateAttributes` and `al lint` rule `128`) and a **unified `#name(...)` sigil** for macro invocation and `#assert(...)`. Inspect full expansion with `al expand [--auto] <file.al>`:

| Form | Syntax | Status / Meaning |
| --- | --- | --- |
| Swift-style `Codable` & macro-only `@derive` | `: Codable` / `: Encodable` / `: Decodable` (+ `@field(N)`), `@derive(Observable)` (+ `@ignored`) | **Shipped (`e8678c31` / `43149273` / `1ed40e44` / `eddcdaa2`):** zero-alloc `Codable`/`Encodable`/`Decodable` synthesis across JSON, Protobuf, TOML, and YAML (pre-quoted keys, single-pass `O(N)` decoding, `T?` optionals, nested structs, CT-6 `secret` firewall; `@derive(Codable)` remains supported); `Equatable`/`Hashable`/`Identifiable`/`Sendable` are Tier-0 inferred and `CaseIterable` (`allCases` + `for-in`), `RawRepresentable` (`var rawValue` + `init?(rawValue:)`), and `OptionSet: SetAlgebra, RawRepresentable` (28 hardware/lattice/CT-6 members) are Tier-1 protocol-synthesized; typed `HirDerive` (`compiler/hir/hir_derive.al`) synthesizes Batch-B `Equatable`/`Hashable`/`OptionSet`/`@packed(be\|le)`/`Codable` directly into typed HIR/SemIR v2 with zero raw-text codegen |
| Concurrency `Sendable`, `~Sendable` & `@unchecked Sendable` | Automatic inference + `: Sendable` / `~Sendable` / `@unchecked Sendable` | **Shipped (`43149273` / `b710e3ca`):** `SendableCheck` enforces recursive `Sendable` isolation across `async let`, `TaskGroup.run`, and non-`private` `actor` parameters & return values; non-`Sendable` fields require explicit `@unchecked Sendable` |
| Property wrappers | `@propertyWrapper` (`wrappedValue` + `$projectedValue`) | **Shipped (`106bdc0e`):** real `al` local & struct-field backing storage, getter/setter forwarding, and `$projectedValue` synthesis |
| Unified hygienic macros (`#name(...)`) | `macro sq(x) = x *% x`, `macro bump(x, dst) = { let tmp: i64 = x *% 2; dst = tmp }`, `macro f(a) -> Code { Code.quote(...) }` + `Code.repeat(reflect.{fields,cases})`, invoked as `#sq(x)` / `#f(a)` | **Shipped:** hygienic declarative macros (local `let`/`var` bindings mangled to `__al_m_<id>_*` while preserving `.field` accesses and string literals) and Tier-1/Tier-2 sandboxed procedural macros with one `#name(...)` invocation sigil |
| Compile-time `#assert` & `reflect.*` | `#assert(reflect.{policy, effects, layout, typeName, sizeOf, alignOf, hasField, fieldCount, fieldName, caseCount, caseName, isLinear, isActor, isValueType, isSendable, isEquatable, isHashable, isIdentifiable})` | **Shipped:** zero-cost local & cross-module compile-time checks on policies, effects, layouts, field/case names, trait predicates, and `Target.*` |
| Thread-local storage & KeyPaths | `@threadLocal var`, `\Type.field`, `\.field`, `obj[keyPath: kp]` | **Shipped:** per-thread lazy-initialized TLS and typed read/write KeyPaths |
| DSLs & dynamic dispatch | `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable` | **Shipped:** cross-file `@resultBuilder` (`buildBlock`/`buildPartialBlock`/`buildEither`/`buildOptional`, ordered after `@propertyWrapper`, recognizing canonical `@UIBuilder` and user builders across multi-file module pools) and dynamic member/call lowering |
| Budgets, wire layouts, FFI, live seams, trust boundaries & inlining | `@budget(maxTraps: 0, maxHeapAllocs: 0)`, `@packed(be\|le)`, `@bits(N)`, `@target(...)`, `@export("C"\|"wit")`, `@seamState`, `@migrate(V1 -> V2)`, `@trustedBoundary("reason")`, `@discardableResult`, `@inline`, `@unroll` | **Shipped:** fail-closed compile-time trap & heap-allocation budgets, zero-copy big/little-endian packed bitfield wire structs (`@packed(be\|le)` + `@bits(N)`), attribute-form `@target(...)` (including official ARM SME `@target(sme)`), C-ABI & WebAssembly Component Model WIT exports (`@export("C"\|"wit")`, native ARM64 AAPCS64 HFA in `s0..s3`/`d0..d1` + x86-64 SysV float-struct C11 coercion, and `al ffi bindgen --c-header` `typedef struct` emission) + `extern "C"` blocks + bidirectional WASI Preview 2 `import wit`, live hot-reloadable state & migration lenses (`@seamState`, `@migrate(V1 -> V2)`), audited trust boundaries (`al audit --boundaries`), `@discardableResult` fluent return opt-in, and inline/unroll hints |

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

Operators keep an explicit `self` parameter (`operator fun ==(self, _ other: Self) -> bool`), while mutating subscripts use `mutating subscript(_ index: usize) -> T`. Existential protocol polymorphism uses explicit 2-word borrowed fat pointers (`any P` / `inout any P`), explicit heap-owning `Box<any P>`, or closed-world `sealed protocol` tagged dispatch — with a fail-closed **CT-6 existential ban** forbidding dynamic `any P` dispatch inside `effects constant_time` functions.

Computed properties are members without storage: `var area: f32 { self.width * self.height }`, `var side: f32 { get { ... } set { ... } }` (setter receives `newValue` or `set(name)`), or zero-copy borrowing accessors via `yield` (read-only `yield x` or exclusive mutable `yield &x` coroutines). A type-level property is `static var count: usize { ... }`, a constant is `static let name: T = value`. A property is read as `x.area` and assigned as `x.side = 2.0`; it is not callable as a method. Struct fields support compile-time defaults (`struct Config { pub var port: u16 = 8080 }`), `pub fun main()` accepts void or `i32` return signatures, structs conforming to `CustomStringConvertible` (`var description: String`) format automatically in `"\(x)"` string interpolation, chained method calls on overloaded struct-returning calls (`SHA256.hash(b"abc").toHexString()`) & exact multi-word `Struct? == nil / != nil` checks work with full RAII cleanup (`0` leaks), native `Array<Struct>` stores contiguous `1..64`-word value structs with inline->heap spill and `0` leaks, and generic functions with `<V: Protocol>`, `2..4` independent `some P` parameters (same-module, cross-module, and nested `some P -> some P` forwarding: `copyAll(from: inout some ByteIn, to: inout some ByteOut)`), or generic struct fields (including cross-module multi-word `LimitedReader<R: ByteIn>` calling `self.inner.nextByte()`) monomorphize both static and instance protocol methods (including `inout M`, computed properties, protocol defaults, `StructuredView`/`StructuredMut`, and `--cert-ct` `0`-violation CT functions) with zero vtable indirection. Functions support throwing vs non-throwing overloads (`f()` vs `try f()`), single trailing closures (`xs.filter { $0 > 0 }.map { $0 * 2 }.sum()` directly without `.iter()`), multi-line implicit capture fusion (`effects no_alloc`), and `Optional`/`Result`/`bool.then` combinators.

## Module Policies

| Policy | Syntax | Guarantees |
| --- | --- | --- |
| Draft | `draft mod name` | Type-checked; relaxed verification for early experiments |
| Safe *(default)* | `mod name` / `safe mod name` | Memory, linear ownership, and `effects unsafe` isolation enforced |
| Proven | `proven mod name` | Formal `spec` verification and RUP proof checking via `al verify` |
| Sealed | `sealed mod name` | Full `proven` proofs + strict cryptographic/security audit surface (`--certify-rup`, `--cert-ct`, `--embed-manifest` 352-byte FIPS-SHA256 `SafetyManifest`) |
| Seam | `seam mod name` / `proven seam mod name` | Explicit hot-reloadable boundary with `@seamState` schema hashing & `@migrate(V1 -> V2)` transforms (`al dev --hot`), 0-cycle direct-call release collapse (`--freeze`), and opt-in `--keep-seams` + signed `al ctl swap` production DSU |

## `spec` Clauses & Effect Tags

| Clause / Effect | Syntax | Meaning |
| --- | --- | --- |
| Precondition | `requires <bool-expr>` | Precondition verified at call sites and assumed inside the callee |
| Postcondition | `ensures <bool-expr>` | Postcondition verified on return (`result` binds the return value) |
| Loop invariant | `invariant <bool-expr>` | Loop/state invariant checked inductively by `al verify` |
| Default total | *(omitted)* | Pure/total function (`effects total` is redundant and omitted by `al format`) |
| `unsafe` | `effects unsafe` | Permits typed `*T` pointer dereference, low-level allocators, FFI `native fun`, and unchecked platform bridges |
| `io.*` | `effects io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap` | Canonical scoped I/O capabilities **transitively enforced** by `al check`/`al verify` (`4685a84e`) and aligned with `al.toml` `[capabilities]` |
| SIMD/scalar equivalence | `spec { equiv(scalar) }` | Hybrid 3-tier SIMD/scalar equivalence verifier (Tier-1 algebraic lane-wise proof, Tier-2 RUP `QF_BV` SMT proof, Tier-3 differential witness) |
| GPU data-race & warp proofs | `Faial` + `WarpDRF` Metal `simdgroup` checks | Statically verifies affine MAP data-race freedom, barrier convergence, and `simdgroup` collective active-lane uniformity (`simd_shuffle`/`simd_sum`) |
| `constant_time` | `effects constant_time` | Audited for secret-independent control flow and memory access across ARM64 and `x86_64` (`al cert-ct` / `--cert-ct` `PostRaCtCert`) with fail-closed **CT-6 existential ban** on `any P` dispatch |
| Effect polymorphism | `spec { effects(f) }` · `effects(f) \| no_alloc` | Forwards higher-order function parameter effects (`f`) through generic combinators and iterator adapters without duplicating pure vs effectful signatures |
| `no_alloc` / `no_recursion` | `effects no_alloc, no_recursion` | Prohibits heap allocation or recursive call graphs (checked across mutual SCCs via unified `CallGraph` Tarjan SCC + `CfgDomGraph` in `SemEffectCheck`, alongside 64-bit `originMask` disjoint-slice, `inout` exclusivity, and balanced CFG linear-merge checking in `SemOwnCheck`); linear RAII cleanup on throwing paths (`let x = try ...`) flushes strictly already-initialized bindings (ASan/UBSan + TSan clean) |

## Compile-Time `Target` Facts & Composable `target(...)` Modifiers

| Fact / Modifier | Type / Cases | Folding & Composition Rules |
| --- | --- | --- |
| `Target.os` | `.macOS`, `.iOS`, `.linux` | Compare with `==` / `!=` or exhaustive `switch Target.os` |
| `Target.arch` | `.arm64`, `.x86_64`, `.x86`, `.riscv64`, `.wasm32` | Compare with `==` / `!=` or `switch Target.arch` |
| `Target.pointerBits` / `Target.pointerWidth` | `64`, `32` | Compile-time pointer width integer constant |
| `Target.hasNeon`, `Target.hasAvx2`, `Target.hasRvv`, `Target.hasSimd128`, `Target.hasSha512` | `true`, `false` | Compile-time ISA capability predicates narrowed in single-pass `--target all` presence-condition propagation |
| `Target.isDebug` | `true`, `false` | Compile-time boolean constant |
| Composable `@target(<preds>)` | `fun`, `test`, `extern "C" { ... }` | Single or comma-separated predicates (e.g. `@target(darwin)`, `@target(posix)`, `@target(sme)`, `@target(arm64, macos)`, `@target(posix, ptr64)`, `@target(riscv64, rvv)`); unknown predicates fail closed at parse time; unguarded cross-target calls or platform FFI boundaries fail closed with **`E0419`** (arch/OS mismatch) or **`E0420`** (`ptr32`/`ptr64` width mismatch) |
| Constant selection & multi-target checking | `static let isApple: bool = Target.os != .linux` · default `--target all` (`--target host` opt-in) · `--target a,b` · `al.toml` `[package] targets = [...]` | `if isApple { ... }` folds away untaken branches before codegen; `al check` and `al verify` default to `--target all` (checking all target partitions in one pass with transitive target-mask inference, with `536/536` `100.0%` `std/` modules passing under both `al verify --auto` and `al check --target all --auto`) |

## Core Compiler Intrinsics & Standard Primitives

| Intrinsic / Module | Purpose |
| --- | --- |
| `al.std.core.literals` (`ExpressibleByStringLiteral`, `ExpressibleByIntegerLiteral`, `ExpressibleByBooleanLiteral`) | Protocol-dispatched literal construction across `String`, `Substring`, `Span<u8>`, and user types |
| Typed `*T` pointers, `Box<T>`, `ObjectPool<T>`, `Shared<T>`, `SpanIter<T>` (`al.std.core.{box,object_pool,shared}`, `al.std.collections.{iter,sequence}`) | Safe single-owner heap boxes (`Box<T>`), generational 24-byte ABA-safe arenas (`ObjectPool<T>`/`ObjectHandle`), cycle-free atomic refcounted sharing (`Shared<T>`, `0` leaks), direct no-`.iter()` Swift-aligned zero-alloc pipelines (`filter`/`map`/`compactMap`/`takeWhile`/`reversed`/`chunks`/`windows`/`firstIndex`/`sum`/`min`/`max`/`collect`, `IterOps`, `OutputSpan.appendAll`, SSO-safe lazy `String.lines()`/`split(byte:)`), and checked-effect `*T` raw memory ops (`0` legacy `u64ToPointer` in `compiler/`) |
| `Simd2<f64>`, `Simd4<f32>`, `Simd4<u32>`, `Simd8<f32>`, `Simd8<u32>`, `Simd16<u8>` (`al.std.intrinsics.simd`) | Portable 128-bit and 256-bit hardware SIMD lanes (including complete `Simd2<f64>.{load,store,fma,sqrt,min,max,reduceAdd}`, `sdot`/`udot`, `loadF16`, `tbl`, `movemask64`, `Simd.clmul64`) plus hardware `Math.fma32`/`fma64`, FP16 `Math.f16BitsToF32`/`f32ToF16Bits`, and 1-cycle IEEE-754 bitcasts `Math.f32ToBits`/`bitsToF32`/`f64ToBits`/`bitsToF64` |
| `Math64`, `NdSpan`, `LinAlg`, `LinAlgSolve`, `FastRandom`, `SplitMix64`, `Stats` (`al.std.math.*`) | Deterministic `<= 1 ULP` IEEE-754 `f64` transcendentals (with Payne-Hanek large-arg trig & exact IEEE `pow`/`atan2`), zero-alloc strided `NdSpan`, BLIS cache-blocked `LinAlg` (`46 GFLOP/s` `f32` / `26 GFLOP/s` `f64`) + `LinAlgSolve` (LU, Cholesky, QR, OLS), `W0214`-guarded `FastRandom` (`Xoshiro256PlusPlus`), and overflow-safe `Welford` / quantiles / correlation / OLS `Stats` |
| `Table`, `Plot`, `CSV`, `Command`, `Pipeline`, `Dir`, `FS`, `TerminalSanitizer` (`al.std.data.*`, `al.std.encoding.csv`, `al.std.process.*`, `al.std.io.*`, `al.std.text.*`) | Arrow-aligned columnar `Table` (`std/data/csv_table.al`) & terminal/SVG `Plot` (`std/data/plot.al`), OWASP CWE-1236 hardened RFC 4180 `CSV`, injection-safe `execve` `Command` + N-stage `Pipeline`, symlink-safe `Dir` + `FS.copyFile`, unified `ByteReader`/`ByteWriter` streams, and ANSI/C1/BiDi `TerminalSanitizer` |
| `Atomic<T>`, `ConstantTime`, `CSPRNG`, `RandomNumberGenerator`, `CryptographicHash`, `Digest32`, `Digest64`, `MLKEM1024`, `XWing`, `SLHDSA128s` (`al.std.concurrency.atomic`, `al.std.crypto.*`, `al.std.math.random`) | Hardware atomics, inline ARMv8.4+ `PSTATE.DIT` + `csdb` constant-time primitives, arbitrary-length chunked `getentropy(2)` `CSPRNG` (`fill`/`nextU64`/`nextBelow`/`tokenHex`/`randomHex` with volatile wipe) & `FastRandom` conforming to `RandomNumberGenerator` (`RandomOps.nextInRange`), buffer-free `Digest32` (`SHA256.hash`, `HMACSHA256.mac`, `HKDFSHA256.{extract,deriveKey32}`, `Keccak.sha3Digest256`, `TurboShake128.hash32`, `Blake2s.hash`) & `Digest64` (`SHA512.hash`, `Keccak.sha3Digest512`, `TurboShake256.hash64`, `Blake2b.hash`, `constantTimeEquals`, `TextOutputStreamable`, chained `.toHexString()`), `TAI64N` (`TextOutputStreamable`/`writeHex`/`toHexString`), `SipHash24` slice `keyBytes`, + canonical `CryptographicHash` (`SHA256`, `Blake2b`, `TurboSHAKE256`, `KT256`), and FIPS 203/204/205 + hybrid PQC (`MLKEM1024`, `XWing`, `SLHDSA128s`, `AEGIS256` incl. register-resident `sealBlock32Reg`/`openBlock32Reg`, `TurboSHAKE`, `Shamir`) |
| `ObjCRuntime`, `ObjCObject`, `AutoreleaseScope` (`al.std.platform.objc`) | Image- & signature-verified Apple Objective-C bridge (folded out on Linux) |
| `NativeWindow`, `TitlebarProbe`, `SFSymbolDraw`, `A11yTree`, `UITheme`, `UIStyleEnv`, `ControlSize`, `CraftKit`, `UIBuilder`, `UIContext`, `AutoScroll`, `ResponsiveGrid` (`al.std.ui.*`, `al.std.graphics.*`) | Chromeless Apple Liquid Glass / Material Metal windows (`WindowMaterialMode`, `WindowGroup` `.windowChrome(.chromeless)`/`.windowMaterial(...)`/`.appearance(.system|.dark|.light)`/`.controlSize(.mini|.small|.regular|.large)`/`resolvedEnvironment(...)`, synchronous live window resize via `ObjC__sendEventWithResize`/`ObjC__invokeLiveResize` + `NSWindowDidResizeNotification`, `beginWindowDrag`, `presentTransparent`, Screen-Sharing "Being Shared Content" capsule `TitlebarProbe`), Apple-native `.system` Light/Dark `UITheme` (live `NSColor.controlAccentColor` guaranteeing both `A11Y-002` & `A11Y-003` across all 48 accent × theme pairs, macOS 26 `13pt` `TypographyScale`, OpenSwiftUI `ControlSize`, `UIStyleEnv`, Loom `.busy(bool)`), canonical Apple-native `UIStyleEnv`-driven controls (`AppleButton`, `Toggle`, `Slider`, `SegmentedControl`, `SearchField` honoring all 4 `ControlSize` tiers + Loom `.busy(true)` action suppression without opacity washout, plus `Label`, `Form`/`Section`/`LabeledContent`, `ProgressBar`, `Spinner`, macOS 26 `28pt` `TextField` + `isSecure`, `Popover`, `Toast`, `CommandPalette`, `DisclosureGroup`), cross-file declarative `@UIBuilder` (`@resultBuilder`, `UIContext.styleEnv` + scoped `withControlSize`/`withBusy` DSL helpers, upgraded `examples/ui_declarative_app.al`), zero-prop-drilling `UIContext` + automatic `A11yTree` flushing, automatic `AutoScroll` (`ScrollStateTable`), 2-pass `O(N)` live-resize `ResponsiveGrid`, TrueType `F2Dot14` 2×2 composite glyph matrices (`0/94` blank `SFNSMono` ASCII glyphs) + dual-slot `SF Pro`/`SF Mono` `FontAtlas(2048, 2048)` + zero-alloc `FontDraw.drawBytesWrapped`, Retina `R8` & multicolor/palette/hierarchical `RGBA8` Metal SF Symbols (`SFSymbols.{rasterizeAlpha,rasterizeRgba}`, `SFSymbolDraw.{drawHierarchical,drawBadgeIcon}`), `9.92×` faster TrueType shaping (`20.51 µs`/frame) + `drawBytesTruncated` + AABB viewport culling, pure-`al` `std/ui/a11y/` (VoiceOver `NSAccessibility`, WAI-ARIA APG keyboard focus, live `NSWorkspace` prefs, 8-rule `A11yAuditor`), `1px` specular glass rim, `MenuBar.standardMacOS` + modular App/Edit/Window/`Cmd+K` builders (`std/ui/dsl/menu_dsl.al`, upgraded `examples/ui_command_studio.al`), `StatusBarConfig`/`BackdropConfig` presets (`std/ui/window/{status_bar,window_backdrop}.al`, upgraded `examples/ui_mini_counter.al`), Apple `ConcentricSpec`/`Spring` (`.snappy`/`.smooth`/`.bouncy`/`.instant` + Reduce Motion)/`ScrollMetrics`/`FramePacer` (ProMotion 120/60/30 Hz + `0%` idle CPU)/`ColorMorph.stepResolved`/`SymbolTransition.resolvedForAccessibility` presets (`std/ui/core/concentric.al`, `std/ui/motion/{animation,scroll_metrics,frame_pacer,color_transition,symbol_transition}.al`), `CraftKit` (`examples/ui_glass_showcase.al`) |
| `StructuredView`, `StructuredMut`, `DataPointer`, `DataQuery`, `SpanPatch` (`al.std.encoding.{view,pointer,query,span_patch}`) | Unified zero-wrapper cross-format query & manipulation over JSON (`JsonTapeView`), XML/binary Apple Plist (`PlistView`), and XML/HTML Markup (`MarkupView` `@attr`) via scratch-free `DataPointer.resolve`/`lookup` & `DataQuery.select` (`6 -> 2` collapse on `some StructuredView`), strict RFC 6901, linear-time visited-dedup RFC 9535, and comment-preserving `SpanPatch` |
| `expect`, `require`, `PbtGen`, `PbtShrink`, `PbtReplay`, `PbtBudget`, `PbtTape` (`al.std.testing.{expect,pbt,pbt_tape}`) | Built-in test assertions (with early `return` pass/fail semantics inside `test` blocks), deterministic seeded property generators/shrinkers, zero-alloc Conjecture choice-tape shrinking, replay tokens, and resource budgets |
| `DiffGraph`, `Octagon` (`al.std.formal.{diff_graph,octagon}`) | Overflow-checked difference-constraint (`x - y <= c`) and sparse `2V`-node Octagon (`±x ± y <= c`) solvers with `O(|witness|)` Farkas replay (`59/59` Z3 5.3.1 verified) |
| `ByteReader`, `ByteWriter`, `LimitedReader<R>`, `Stream.copyAll`, `TextOutputStream`, `StreamingHasher`, `Clock` (`al.std.io.stream`, `al.std.text.text_stream`, `al.std.core.ops`, `al.std.time.clock`) | Zero-vtable protocol-oriented stdlib spine: scratch-free static-dispatch `LimitedReader<R: ByteReader>` + `Stream.copyAll`/`copyLimited` (`from: inout some ByteReader, to: inout some ByteWriter`, internal 4 KiB stack buffer, conformed by `File`, `TCPStream`, `OutputRawSpan`, `String`, `SpanReader`, `OutputSpanWriter`), zero-alloc `TextOutputStream`/`TextOutputStreamable`/`TextStreamFmt` (powering `std/bench/` human/Markdown/JSON/CSV/bar formatters, `CommandHelp`/`CLIDiagnostics`, `Plot.{writeSparkline,writeBarChartTty}`, `CsvTable.writeCsvSafe`, `Table.{writeMarkdown,toMarkdown}`, `ByteScan` `Substring` helpers, `UTF8.{writeCodePoint,encodeString,isValidSlice}`, `AsciiNum.{writeU64,writeI64,writeHex64,parseU64Value,parseI64Value}`, `CSV.writeField`, `XMLWriter.writeEscaped`, `HtmlEscape.writeText`/`writeAttr`, `HTMLSanitizer.writeSafe`, `SpanPatch.writeApplied`, `PlistXmlWriter.write`, `PlistOpenStepWriter.write`, `HTTP1Serializer.writeResponse`, `LineDiff.writeUnified`, `ISO8601.write`/`formatString`, `TerminalSanitizer.writeSafe`/`sanitize`, `ProtoWKT`/`ProtoTextFormat`, `HTTPProxy`, `SSECodec`, `TAI64N`, & `Digest32`/`Digest64` via `TextSpanSink` & `String`), Swift SE-0206 `StreamingHasher` (`SipHasher`, `FnvHasher`, `StreamHashable`), and canonical `Clock` (`ContinuousClock`, `WallClock`, `MockClock`, `ClockOps`) |
| `SharSearch`, `JsonBitmaskScanner` (`al.std.core.search`, `al.std.text.json_simd`) | Branchless Shar lower-bound binary search and 64-byte carry-add escape-aware JSON bitmask scanner |

See also: [The al Book](/book/01-get-started/) and [Standard Library API Reference](/api/).
