# Architecture · al

> How al compiles, verifies code, targets native silicon and WebAssembly, and rolls out in phases.

[Back](https://g-cqd.github.io/al/)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [How al Compiles](https://g-cqd.github.io/al/architecture#how-al-compiles)
2. [Build & Adoption Roadmap](https://g-cqd.github.io/al/architecture#build-adoption-roadmap)
3. [Phase 0 · al-0 Verified Kernels](https://g-cqd.github.io/al/architecture#phase-0-al-0-verified-kernels)
4. [Phase 1 · Ownership, Protocols & # Compile-Time Execution](https://g-cqd.github.io/al/architecture#phase-1-ownership-protocols-compile-time-execution)
5. [Phase 2 · Branded Arenas, Structured Concurrency & Session-Typed Actors](https://g-cqd.github.io/al/architecture#phase-2-branded-arenas-structured-concurrency-session-typed-actors)
6. [Phase 3 · Native Compiled Hot Reload](https://g-cqd.github.io/al/architecture#phase-3-native-compiled-hot-reload)
7. [Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting](https://g-cqd.github.io/al/architecture#phase-4-gpu-amx-schedules-direct-os-abi-self-hosting)
8. [Phase 5 · Built-in Dependency Checker, Cycle Detection & Package Management](https://g-cqd.github.io/al/architecture#phase-5-built-in-dependency-checker-cycle-detection-package-management)

Reference

## Architecture

How al compiles, verifies code, targets native silicon and WebAssembly, and rolls out in phases.

## How `al` Compiles

Every stage is built for fast feedback while you code and maximum speed when you ship:

| Stage | What It Does | Why It Matters |
| --- | --- | --- |
| **Pure-`al` Lexer (`CAlBootstrap` + `AlLex`)** | Compiles `bootstrap/lexer/*.al` (formally verified via `FormalSAT`) into dense 64-bit packed tokens with adaptive buffer allocation | Zero hand-written C shims; exact token layout shared by Stage-0 and `al_pure` |
| **Iterative Parser (`AlParse`)** | Recursion-free heap-stack Pratt expression & block parser with `O(n)` pre-scan nesting/chain caps (`{`, `[`, `(`, `<`, unary, `.member`, `?`) and `a<T>` vs `a < b` disambiguation | Safe on 512 KB LSP/cooperative stacks; rejects 5000-deep adversarial inputs cleanly |
| **Type, Ownership & IFC Checker (`AlCheck`)** | Static type checking, tagged optionals (`T?`/`nil`/`??`/`if let`/`guard let`), verified refinement subtypes (`type T = Base where P`), `linear` RAII + `HeapOwnership` + `.utf8` borrow-generation tracking, `local struct`, 4-bit `secret`/`untrusted` IFC, transitive `effects` (`no_alloc`/`no_recursion`/`unsafe`/`constant_time`/`io<Cap>`) | No GC pauses, no retain cycles, no UAF/double-free, compile-time taint & CT enforcement |
| **Formal Verifier (`AlVerify`)** | Tier-0 `AbstractBV` (`tnum` + `Pentagon`) + `SMTTermGraph` + `FormalSAT` (`AemiFormal` QF_ABV + RUP/LRAT proof checking) + `IC3` protocol verification + `SpecSat` vacuity checks + parallel per-function verification | Discharges bounds, overflow, division-by-zero, refinement & postcondition obligations with content-addressed `ProofCache` |
| **3-Target Backend (`AlEmitLLVM`, `AlEmitC`, `AlEmitMetal`)** | **LLVM:** Direct in-process LLVM (`libLLVM.dylib` + ORC LLJIT + native host CPU/LSE/SHA3 + VellSSLH/DMP CT auditor); **C11:** Freestanding strict `-std=c11 -Wall -Wextra -Werror` (`AlEmitC` + `AlBindgenSwift`); **Metal/AGX:** Direct AIR with CuTe XOR-swizzled `[2048 x half]` threadgroup SRAM | Native `-O3` ARM64/x86-64/WASM speed, Swift 6 interop, Apple Silicon GPU/ANE kernels, and `<15 ms` ORC hot reload |
| **Self-Hosting & Packages (`bootstrap/`, `AlPackage`)** | 100% pure-`al` `al_pure` compiler (54 transitive modules, zero `.c`/`.h` shims, `SemIR` pipeline + Wheeler DDC fixed point), `al.toml` workspaces, post-resolution `CapabilityAudit` + `CapabilitySATSolver`, `TarjanSCC` cycle detection, SHA-256 `BuildCache` & `al.lock` | Zero supply-chain ambient authority, path/symlink containment, bit-identical self-hosted builds |

## Build & Adoption Roadmap

### Phase 0 · `al-0` Verified Kernels

Bootstrap compiler in Swift 6.4 reusing `AemiFormal`'s solver and proof kernel. Compiles `scalar`, `neon`, `avx2`, and `wasm128` kernels directly into native machine code, LLVM IR, C11, and `<4 KB` WebAssembly modules.

### Phase 1 · Ownership, Protocols & `#` Compile-Time Execution

Full value semantics, `linear` resources, effect-polymorphic protocols with checked laws, and fast `#` compile-time evaluation (`#{ ... }`, `#N`, `#if`) replacing slow external macro plugins.

### Phase 2 · Branded `Arena`s, Structured Concurrency & Session-Typed Actors

Per-actor `BumpArena`s with `Rooted<T>` handles, value-returning concurrent `async let` / `await` and `TaskGroup`, per-instance actor locking, `Mutex<T>.withLock` unwind safety, `defer on_err` linear cleanup hooks, and built-in `AemiFormal.Symbolic` IC3 actor protocol verification.

### Phase 3 · Native Compiled Hot Reload

Content-addressed `HotReloadSchema` (covering structs including `packed`, enums, and actors), Mutex-synchronized `SeamDispatchTable` with retired JIT session retention (`0` cycles under `--freeze`), `<15 ms` patching on Apple Silicon via LLVM ORC LLJIT, and verified `migrate` lenses.

### Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting

Pure-`al` POSIX file I/O, TCP + `kqueue`, direct Apple Silicon Metal AIR with CuTe XOR-swizzled SRAM, and bit-identical fixed-point self-hosting of the 54-module pure-`al` `al_pure` compiler (zero `.c`/`.h` shims in `bootstrap/`, verified via Wheeler DDC).

### Phase 5 · Built-in Dependency Checker, Cycle Detection & Package Management

First-class workspace and package graph tooling built directly on `AemiFormal` and `AnalyzerKit` primitives:
- **Iterative `TLC.TarjanSCC` + canonical BFS shortest-cycle witnesses** (`DirectedGraphAnalyzer` in `ModuleLoader` and `AlPackage.DependencyGraph`): strictly zero-recursion, `Budget`-bounded `O(V + E)` SCC decomposition finding every cyclic component simultaneously in reverse topological build order and emitting minimal deterministic shortest elementary cycles (`a -> b -> c -> a`).
- **CDCL / SAT capability & safety-policy solving (`CapabilitySATSolver` on `FormalSAT.CDCLSolver`):** grounded in OPIUM, Mancoosi, and PubGrub — encodes package activation, `min_policy` lattices, and `allow_effects` grants into CNF and extracts minimal causal conflict explanations on unsatisfiable graphs.
- **Deterministic lockfile integrity (`al.lock`), `SARIF` reporting (`al pkg check --format sarif`), and dependency inspection (`al pkg tree`, `al pkg init`):** content-addressed artifact & proof-receipt verification, workspace `package`-visibility enforcement, and incremental dependency-graph caching.

```al
// Policy checked while compiling
#{
    assert(reflect.policy(aemi.crypto.ct.ct_eq) == .sealed)
    assert(reflect.effects(aemi.kernels.scan.find_stop) == .total)
    assert(reflect.layout(Http2FrameHeader).bits == 72)
}
```

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [How al Compiles](https://g-cqd.github.io/al/architecture#how-al-compiles)
2. [Build & Adoption Roadmap](https://g-cqd.github.io/al/architecture#build-adoption-roadmap)
3. [Phase 0 · al-0 Verified Kernels](https://g-cqd.github.io/al/architecture#phase-0-al-0-verified-kernels)
4. [Phase 1 · Ownership, Protocols & # Compile-Time Execution](https://g-cqd.github.io/al/architecture#phase-1-ownership-protocols-compile-time-execution)
5. [Phase 2 · Branded Arenas, Structured Concurrency & Session-Typed Actors](https://g-cqd.github.io/al/architecture#phase-2-branded-arenas-structured-concurrency-session-typed-actors)
6. [Phase 3 · Native Compiled Hot Reload](https://g-cqd.github.io/al/architecture#phase-3-native-compiled-hot-reload)
7. [Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting](https://g-cqd.github.io/al/architecture#phase-4-gpu-amx-schedules-direct-os-abi-self-hosting)
8. [Phase 5 · Built-in Dependency Checker, Cycle Detection & Package Management](https://g-cqd.github.io/al/architecture#phase-5-built-in-dependency-checker-cycle-detection-package-management)
