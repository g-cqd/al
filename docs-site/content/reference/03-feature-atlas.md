---
title: "Feature Atlas"
summary: "Exhaustive catalog of every shipped feature in al — types, ownership without class, control flow, typed errors, concurrency, metaprogramming, formal proofs, SIMD/ML/crypto, and CLI tooling."
order: 3
part: "Specification"
---

This atlas catalogs **every feature currently shipped and live-verified** in the 100% pure-`al` self-hosted compiler (`build/al`), grouped by subsystem with cross-links to [The `al` Book](/book/01-get-started/) and the [Standard Library API](/api/). Next-frontier items beyond the closed 15/15 core ledger are tracked transparently in `docs/IMPLEMENTATION_GAPS.md`.

## 1. Types, Memory Layout & Object Model (No `class`)

| Feature | Syntax / Entry Point | Status & Book Chapter |
| --- | --- | --- |
| Fixed-width integers & floats | `u8..u128`, `i8..i128`, `usize`, `isize`, `f32`, `f64`, `bool` | **Shipped** · [Tour 1](/book/02-a-tour-of-al/), [Basics & Types](/book/03-basics-and-types/) |
| Numeric literals & bases | `1_000_000`, `0xFF`, `0b1010_0101`, `0o755` | **Shipped** · [Tour 1](/book/02-a-tour-of-al/), [Basics & Types](/book/03-basics-and-types/) |
| Strings & byte literals | `Str` (`"\(expr)"`, `#"..."#`, `"""..."""`), `b"..."` (`Span<u8>`) | **Shipped** · [Tour 1](/book/02-a-tour-of-al/), [Basics & Types](/book/03-basics-and-types/) |
| Borrowed slices, ranges, output spans & subscripts | `Span<T>`, `Span<T>(stack: N)`, `Span<T>(heap: N)`, `Span<T>` struct fields, `inout Span<T>` (`noalias`+SSA hoist), `u8`/`u16` subscripts, `Range`/`ClosedRange` (`std/core/range.al`), `BidirectionalCollection`, and Swift-6.2-idiomatic `OutputRawSpan` / `OutputSpan<T>` (`std/collections/output_span.al`: 0 upfront `_bzero`, cursor-tracked `0..<count` reads, `wipeAndReset()`) | **Shipped (`b5dd8bb4` / `d7c409b0`)** · [Basics & Types](/book/03-basics-and-types/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Typed raw pointers (`*T`) | `let p: *T`, `var p: *T`, `.rawPtr`, `*p`, `p[i]` inside `unsafe { ... }` | **Shipped** · [Systems & SIMD](/book/09-systems-simd-and-targets/) |
| Value structs & packed layouts | `struct`, `packed struct`, `static let` + cross-module `.member` shorthand (`Meters.zero == .zero`, `PortNumber.http < .https`), `Self.<static>`/`Self(...)` chains, chained computed properties (`box.spanRange.isEmpty`), `init`, `mutating`/`consuming` methods | **Shipped (`a66583d2`)** · [Basics & Types](/book/03-basics-and-types/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Algebraic enums | `enum` with associated payloads, Swift-idiomatic `CaseIterable` (`static var allCases` `BidirectionalCollection` + `for c in E.allCases`), fail-closed `RawRepresentable` (`var rawValue` + `init?(rawValue:)` honoring explicit raw values), methods, exhaustive `switch` | **Shipped (`3eaf1c41` / `1ed40e44`)** · [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Linear ownership (no GC/ARC) | `linear struct`, `linear enum`, `consuming fun`, exact-once consumption across `defer`/`throw` | **Shipped** · [Tour 3](/book/02c-tour-data-and-objects/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Non-escaping scoped views | `local struct` (return, struct-embedding, and enum-payload escape statically rejected) | **Shipped** · [Tour 3](/book/02c-tour-data-and-objects/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Protocols, generics, opportunistic inference, `some` & `any Protocol` | `protocol`, `associatedtype`, `extend`, monomorphized generics, `-> some Protocol`, **Tier-0 opportunistic & zero-call explicit POD inference** (flat & recursive nested POD `Equatable` branchless `xor`/`or` IR, inline `Hashable`, 1-insn `Identifiable`, recursive `Sendable`/`~Sendable`, `CT-6` `secret` firewall, manual override always wins), **Tier-1 auto-synthesis** (`CaseIterable` `allCases`, fail-closed `RawRepresentable` `init?(rawValue:)`, Beyond-SOTA `SetAlgebra` & `OptionSet` with 28 hardware/lattice/CT-6 members — zero `@derive`), and cross-module zero-vtable `any Protocol` + `Span<any Protocol>` | **Shipped (`d86cfd8c` / `4fbf4218` / `21e8f22d` / `1ed40e44`)** · [Tour 3](/book/02c-tour-data-and-objects/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Intentional omission of `class` | Replaced by `struct`, `linear struct`, `local struct`, `actor`, `protocol`, `Box<T>` (`std/core/box.al`), generational `ObjectPool<T>` / `ObjectHandle` (`std/core/object_pool.al`), and cycle-free atomic `Shared<T>` (`std/core/shared.al`, `0` leaks) | **Shipped (`839659ed` / `d86cfd8c`)** · [Tour 3](/book/02c-tour-data-and-objects/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |

## 2. Control Flow, Functions & Error Handling

| Feature | Syntax / Entry Point | Status & Book Chapter |
| --- | --- | --- |
| Conditionals & early exit | `if`/`else`, `cond ? a : b`, `guard cond else { ... }` | **Shipped** · [Tour 2](/book/02b-tour-control-and-loops/), [Control Flow](/book/04-control-flow-and-functions/) |
| Exhaustive `switch` + `if`-guards & value expressions | `switch x { case .data(let n) if n >= 1024 { ... } }`, plus value-position `switch` and `do { try ... } catch` inside call/expression sub-positions (`expr_sugar_synth.al`) | **Shipped (`d86cfd8c`)** · [Tour 2](/book/02b-tour-control-and-loops/), [Control Flow](/book/04-control-flow-and-functions/) |
| Explicit capture-list closures & `SpanOps` | `{ [scale, bias] (_ x: i64) -> i64 in x *% scale +% bias }`, inline closures passed directly to `SpanOps` combinators (`std/core/functional.al`) | **Shipped (`d86cfd8c` / `bef6f5d5` / `b5dd8bb4`)** · [Tour 2](/book/02b-tour-control-and-loops/) |
| Loops, `@unroll` & termination bounds | `for i in a..b`, `while cond`, `while cond limit N`, `for ... invariant ... limit N`, compile-time `@unroll` | **Shipped (`d7c409b0`)** · [Tour 2](/book/02b-tour-control-and-loops/), [Control Flow](/book/04-control-flow-and-functions/) |
| Parameter labels & ownership modes | `_ x: T`, `label x: T = default`, `inout T` (`&x`), `consuming T` (`consume x`), `borrowing T` (retired `: mut T` / `: move T` hard-rejected at parse time) | **Shipped (`d36f2047`)** · [Control Flow](/book/04-control-flow-and-functions/) |
| Scoped cleanup (`defer`) | `defer { ... }`, `defer(on_error) { ... }`, `defer { err in ... }` | **Shipped** · [Control Flow](/book/04-control-flow-and-functions/), [Error Handling](/book/06-error-handling/) |
| Typed errors (zero-RTTI) | `throws(ErrorType)`, `throw .case`, `try`, `do { ... } catch e { ... }` | **Shipped** · [Error Handling](/book/06-error-handling/) |
| KeyPaths | `\Type.field`, `\.field`, `obj[keyPath: kp]` (read/write) | **Shipped** · [Language Ref](/reference/02-language-reference/) |

## 3. Concurrency & Parallelism

| Feature | Syntax / Entry Point | Status & Book Chapter |
| --- | --- | --- |
| Mailbox-isolated actors & `Sendable` fortress | `actor`, `extend Actor`, `actor init(...)`, `mutating fun`, `async mutating fun`, `nonisolated static fun`, `await`, plus Round-2 transitive `SendableCheck` across aliases/ternaries/subscripts, `async let` return-edge escapes, mutable outer `var` write races, nested `TaskGroup.run`↔`async let`, `test` blocks, `actor`/`extend Actor` methods, `actor init`, and non-`private` `actor` fields (sticky `~Sendable`) | **Shipped (`43149273` / `fff9033a` / `3eaf1c41`)** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Concurrency & Actors](/book/08-concurrency-and-actors/) |
| Structured child tasks | `async let`, multiple `pub async fun` per module, `async test` | **Shipped** · [Concurrency & Actors](/book/08-concurrency-and-actors/) |
| Multi-worker thread fan-out | `TaskGroup<T>.run(workers: N)` + `Atomic<T>`, `Mutex<T>`, `Semaphore` | **Shipped** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Concurrency & Actors](/book/08-concurrency-and-actors/) |
| Thread-local storage | `@threadLocal var` (lazy per-thread storage) | **Shipped** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Concurrency & Actors](/book/08-concurrency-and-actors/) |

## 4. Metaprogramming, Attributes, Macros & Compile-Time Reflection

| Feature | Syntax / Entry Point | Status & Book Chapter |
| --- | --- | --- |
| Fail-closed `lowerCamelCase` attributes | Unknown `@attr` or `@derive(...)` trait rejected with line numbers | **Shipped** · [Structs & Ownership](/book/05-structs-enums-and-protocols/), [Syntax Rules](/reference/04-syntax-rules/) |
| 4-Tier Protocol vs. Macro Governance | Tier-0 opportunistic inference (`Equatable`/`Hashable`/`Identifiable`/`Sendable` with `~Sendable` opt-out & `SendableCheck`), Tier-1 synthesis (`CaseIterable`/`RawRepresentable`/`OptionSet`), Tier-3 macro-only **`@derive(Codable, Observable)`**, `@propertyWrapper`, `@resultBuilder`, `#macro`; hard-enforced by **`SynthCore.validateAttributes`**, **`al lint` rule `128`**, and **`AlStyleLinter` rule `18`** (`redundant_protocol_derive`) | **Shipped (`b5dd8bb4` / `8d13df34` / `a66583d2` / `4fbf4218` / `43149273`)** · [Syntax Rules](/reference/04-syntax-rules/), [Tour 5](/book/02e-tour-meta-concurrency-systems/) |
| Real `@propertyWrapper` | `wrappedValue` get/set + `$projectedValue` on locals & struct fields | **Shipped** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Unified `#macro(...)` & Tier-2 `Code.repeat` | Declarative `macro f(x) = expr` & procedural `macro g(n) -> Code { Code.quote(...) }` + `Code.repeat(reflect.{fields,cases})` invoked via `#f(...)`/`#g(...)` | **Shipped (`bef6f5d5`)** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Structs & Ownership](/book/05-structs-enums-and-protocols/) |
| Full expansion inspection | `al expand [--auto] <file.al>` | **Shipped** · [CLI Ref](/reference/01-cli-reference/) |
| DSLs & dynamic dispatch | `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable` | **Shipped** · [Tour 5](/book/02e-tour-meta-concurrency-systems/), [Language Ref](/reference/02-language-reference/) |
| Zero-cost `#assert` & cross-module `reflect.*` | `#assert(reflect.{policy, effects, layout, typeName, sizeOf, alignOf, hasField, fieldCount, fieldName, caseCount, caseName, isLinear, isActor, isValueType, isSendable, isEquatable, isHashable, isIdentifiable})` across local & imported modules (stored fields only) + `Target.{os, arch, pointerBits, isDebug}` | **Shipped (`106bdc0e` / `839659ed` / `d86cfd8c` / `8d13df34` / `4fbf4218`)** · [Tour 4](/book/02d-tour-contracts-and-reflection/), [Policies & Verification](/book/07-policies-and-verification/) |

## 5. Formal Verification, Proofs, Capabilities & Supply-Chain Security

| Feature | Syntax / Entry Point | Status & Verification Gate |
| --- | --- | --- |
| Progressive module policies | `draft mod`, `safe mod` (default), `proven mod`, `sealed mod` | **Shipped** · [Policies & Verification](/book/07-policies-and-verification/) |
| Contracts & concrete witnesses | `spec { requires ...; ensures ...; invariant ...; effects ... }` + `verify-witness` counterexamples + Round-2 transitive `SendableCheck`, recursive CT-6 `secret` firewall & manual-`==`/auto-`Hashable` contract check | **Shipped (`fff9033a` / `3eaf1c41`)** · `208/208` soundness PASS (`0` XFAIL) |
| Relational bounds provers | Interval + `DiffGraph` (`x - y <= c`, `41/41` Z3) + Sparse `2V` `Octagon` (`±x ± y <= c`, `18/18` Z3) | **Shipped** · `0` traps on binary search & Shar search |
| Multi-hop cross-module `effects io.*` capabilities | `io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap` (multi-hop `cross_caps.al`, `467/467` `std/` verified) | **Shipped (`d86cfd8c` / `bef6f5d5`)** · Enforced across module boundaries by `al check`, `al verify`, `al audit --caps al.toml` |
| Optimizer differential soundness | `-O0` vs `-O3` differential verification (`scripts/test_opt_diff.sh`, PCO waves, `Box`/`ObjectPool`/`Shared` `--check-leaks`, 256-iter fuzz) | **Shipped (`b36498cc` / `10f2dd60`)** · `6/6` PASS |
| Compile-time `@budget` contracts | `@budget(maxTraps: N, maxHeapAllocs: M)` (catches both `Span(heap:)` and `Span(capacity:)`) | **Shipped (`4685a84e` / `839659ed`)** · Enforced fail-closed in `al check`/`verify`/`build` |
| Proof-carrying optimizations (`W1–W18`) | 18 PCO & Theory waves (bounds elision, Barrett, pow2 mask, Galois, Hensel, ASCII bitset, ThinLTO, PGO) | **Shipped** · `18/18` `--strict` PASS |
| Machine-checked proof checkers (`std/formal/`) | RUP, 10 GiB streaming LRAT+RAT (`37.3×` faster than C `lrat-check`), CDCL, `QF_ABV` SMT, MLTT kernel, TLA+ liveness | **Shipped** · `25/25` 5-oracle differential (`Kissat`, `drat-trim`, `lrat-check`, `Z3`, `TLC 2.19`) |
| Beat-CompCert translation validation | `al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde` | **Shipped** · `5/5` + `4/4` CLI `--strict` |
| Post-RA constant-time certification | `effects constant_time`, inline ARMv8.4+ hardware `PSTATE.DIT` (`mrs`/`msr DIT` + `csdb`, 0 PLT `timingsafe_*` calls) + interprocedural & adjacent DIT coalescing (`al_pure_llvm_dit.al`), `al cert-ct`, `--cert-ct`, `--split-secrets-dmp` | **Shipped (`74f849a1` / `d7c409b0`)** · Audited post-RA on ARM64 & x86-64 |
| Post-link binary & SVC cap audit | `al audit --boundaries --binary <exe>` (`nm -u` + raw ARM64 `SVC` scan) + 3-Compiler Wheeler DDC | **Shipped** · [Packages & Tooling](/book/10-packages-testing-and-docs/) |

## 6. Hardware SIMD, Cryptography, Verified ML & Standard Library (`472` Modules)

| Domain | Highlights |
| --- | --- |
| **Hardware SIMD, FP16 & Kernel Dispatch** | `Simd2<f64>`, `Simd2<u64>`, `Simd4<f32>`, `Simd4<u32>`, `Simd16<u8>`, 15 native NEON kernel intrinsics (`zip_lo`/`zip_hi`, `umull_lo`/`umull_hi`, `umlal_lo`/`umlal_hi`, bitcast `as_simd*`, lane `shl`/`shr`/`and`/`or`), `fma`, `min`/`max`, `sdot`/`udot`, `tbl`, `movemask64`, `Simd.clmul64` (`pmull.1q`), `Math.f16BitsToF32`/`f32ToF16Bits`, `Simd4.loadF16`, `@inline(always)`, and `target(neon\|scalar)` struct-method dispatch (`proven mod`, `74f849a1`) |
| **JSON & Text** | `JsonBitmaskScanner` (NEON `tbl`+`PMULL`+carry-add escape, `4.28 ms` / `3.9 GB/s` on 16 MiB), RFC 8259 JSON, Protobuf, TOML, YAML, KDL, CSV, SIMD UTF-8 |
| **Cryptography** | `SHA-256`, `BLAKE2b`, 4-way NEON `ChaCha20-Poly1305` (**1,608 ns / 759 MiB/s** at 1280 B MTU: `+19%` faster than C11 NEON, `+76%` faster than Apple CryptoKit), `AES-GCM`, `X25519` (**24.8 µs**: `+18%` faster than C11), `Argon2`, `ML-KEM-768`, `ConstantTime` (`74f849a1`) |
| **Verified ML (`std/ml/`)** | Transformer, HF tokenizer/loader, Safetensors/GGUF, GGML `Q4_K`/`Q6_K`/`IQ4_XS` `SDOT`, MLX 4-bit, KIVI-4/2, RoPE, DRY/top-p/top-k (`24/24` faster than Swift 6.4, `23/24` vs C) |
| **Networking & HTTP** | POSIX sockets, `kqueue`/`io_uring`, HTTP/1.1, HTTP/2 + HPACK, HTTP/3 + QPACK, QUIC v1, TLS 1.3, WebSocket, SSE |

## 7. Compiler Toolchain, Targets & Developer Experience

| Capability | CLI Commands |
| --- | --- |
| Build & targets | `al build` (`-O0..O3`, `--fast` TPDE, `--lto=thin`, `--whole-program`, `--shared`, `--pgo-gen`/`--pgo-use`, `--fp-mode=ieee\|ftz`, Pre-`dlopen` `2.35 ms` Merkle seal), `al build-obj --target arm64\|arm64-ios\|arm64-iossim\|x86_64\|wasm32\|metal-air`, `al emit-llvm`, `al emit-c`, `al bindgen --c-header\|--python` |
| Testing & PBT | `al test` (`--doc`, `--seed N`, `--shrink-witness`, `--filter`, `--timeout`, `--check-leaks`, `--sanitize`), `std.testing.pbt` & `pbt_tape`, `al coverage`, `al mutate` |
| Proof, silicon & hardware energy profiling | `al profile --prove --static --asm --json`, `al check --self-profile --trace`, **`al-bench v0.3.0`** (`std/bench/cli.al`: N-way `matrix`/`cmd`, non-root Apple Silicon HW energy `ri_energy_nj` + IPC + `phys_footprint` via `waitid(WNOWAIT)`/`RUSAGE_INFO_V6`, `--cluster P\|E` / `--compare-clusters`, live `watch --pid`) |
| Agent & codebase navigation | `al map --sig --deps`, `al show --callers`, `al context <sym> --budget-tokens N`, `al guide`, `al search`, `al lsp`, `al repl`, `al -e` |
| Executable documentation | `al doc --check`, `al doc --sync`, `al doc --sync-check`, `al doc --verify` (`.al`, `.md`, rendered `.html`) |
| Quality & packages | `al format`, `al lint`, `al style`, `al deadcode`, `al clones`, `al leaks`, `al pkg <init\|check\|build\|tree\|sbom>` |
