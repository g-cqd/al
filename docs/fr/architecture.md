# Architecture · al

> Comment al compile, vérifie le code, cible le natif et WebAssembly, et se déploie par étapes.

[Retour](https://g-cqd.github.io/al/fr/)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Sur cette page

1. [How al Compiles](https://g-cqd.github.io/al/fr/architecture#how-al-compiles)
2. [Build & Adoption Roadmap](https://g-cqd.github.io/al/fr/architecture#build-adoption-roadmap)
3. [Phase 0 · al-0 Verified Kernels](https://g-cqd.github.io/al/fr/architecture#phase-0-al-0-verified-kernels)
4. [Phase 1 · Ownership, Protocols & # Compile-Time Execution](https://g-cqd.github.io/al/fr/architecture#phase-1-ownership-protocols-compile-time-execution)
5. [Phase 2 · Branded Arenas, Structured Concurrency & Session-Typed Actors](https://g-cqd.github.io/al/fr/architecture#phase-2-branded-arenas-structured-concurrency-session-typed-actors)
6. [Phase 3 · Native Compiled Hot Reload](https://g-cqd.github.io/al/fr/architecture#phase-3-native-compiled-hot-reload)
7. [Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting](https://g-cqd.github.io/al/fr/architecture#phase-4-gpu-amx-schedules-direct-os-abi-self-hosting)
8. [Phase 5 · Built-in Dependency Checker, Cycle Detection & Package Management](https://g-cqd.github.io/al/fr/architecture#phase-5-built-in-dependency-checker-cycle-detection-package-management)

Référence

## Architecture

Comment al compile, vérifie le code, cible le natif et WebAssembly, et se déploie par étapes.

## How `al` Compiles

Every stage is built for fast feedback while you code and maximum speed when you ship:

| Stage | What It Does | Why It Matters |
| --- | --- | --- |
| **SIMD Lexer** | Scans UTF-8 in 64-byte chunks (NEON / AVX2 / WASM128) into compact 64-bit tokens | >3 GB/s lexing; 22 keywords fit in one 64-bit register |
| **Parallel Parser** | Indexes `{ ... }` spans up front, enforces `a<T>` vs `a < b` spacing, and parses function bodies across all CPU cores (with Stage-3 custom-operator folding) | <2 ms incremental re-parse, zero backtracking |
| **Type & Memory Checker** | Bidirectional `O(N)` inference (no ad-hoc overloads), `Free`/`Linear` kinds, branded `Arena`s + `Rooted<T>`, immutable `Shared<T>`, Tree Borrows `yield mut` | No GC pauses, no retain cycles, no `<'a>` lifetimes |
| **Verifier** | Decidable 32-bit-portable `QF_BV` (`FormalSAT`) + `<5k`-LOC `LeanKernel` (`#derive` laws) + `IC3` actor checker; strict 2-phase `#` staging | Proofs hold identically on `wasm32` and `arm64`, immune to SMT timeouts |
| **3-Lane Backend** | **Lane 1:** Direct ARM64+NEON (`CSDB`), x86-64+AVX2 (`LFENCE`) & binary WASM; **Lane 2:** Direct LLVM IR (`.ll` with `noalias`); **Lane 3:** C/Swift/WIT FFI | `<15 ms` hot reload & unbreakable CT + every LLVM architecture |
| **Linking & Packages** | Direct Mach-O/ELF64 `.o` emitters, `.a` static archives, `al.toml` workspaces & per-dependency effect sandboxing (`allow_effects`, `min_policy`), built-in dependency graph checker & cycle detector (`al pkg check` / `tree` / `init`), `.al-cache/` & `al.lock` | Zero supply-chain ambient authority, explicit cycle diagnostics & O(1) cached builds & proofs |

## Build & Adoption Roadmap

### Phase 0 · `al-0` Verified Kernels

Bootstrap compiler in Swift 6.4 reusing `AemiFormal`'s solver and proof kernel. Compiles `scalar`, `neon`, `avx2`, and `wasm128` kernels directly into native machine code, LLVM IR, C11, and `<4 KB` WebAssembly modules.

### Phase 1 · Ownership, Protocols & `#` Compile-Time Execution

Full value semantics, `linear` resources, effect-polymorphic protocols with checked laws, and fast `#` compile-time evaluation (`#{ ... }`, `#N`, `#if`) replacing slow external macro plugins.

### Phase 2 · Branded `Arena`s, Structured Concurrency & Session-Typed Actors

Per-actor branded `Arena`s (`Ref<arena.Id, T>`), `O(1)` zero-copy `Rooted<T>` transfers, value-returning concurrent `async let` / `await`, non-reentrant `atomic` turns, `on_fault` linear cleanup hooks, and built-in `AemiFormal.Symbolic` IC3 actor protocol verification.

### Phase 3 · Native Compiled Hot Reload

Content-addressed schemas, 2-generation monomorphic `seam` dispatch tables (`0` cycles under `--freeze`), `<15 ms` patching on Apple Silicon (`MAP_JIT`) and WebAssembly (`call_indirect`), and verified `migrate` lenses.

### Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting

Pure-`al` POSIX file I/O, TCP + `kqueue`, direct `objc_msgSend` Apple Silicon Metal Unified Memory compute, checked schedules for Metal, Apple AMX, SVE2, and AVX-512, and fixed-point self-hosting of the 11-file verified `al1` compiler (`AlLexer`, `AlParser`, `ModuleChecker`, `Arm64Emitter`).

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

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [How al Compiles](https://g-cqd.github.io/al/fr/architecture#how-al-compiles)
2. [Build & Adoption Roadmap](https://g-cqd.github.io/al/fr/architecture#build-adoption-roadmap)
3. [Phase 0 · al-0 Verified Kernels](https://g-cqd.github.io/al/fr/architecture#phase-0-al-0-verified-kernels)
4. [Phase 1 · Ownership, Protocols & # Compile-Time Execution](https://g-cqd.github.io/al/fr/architecture#phase-1-ownership-protocols-compile-time-execution)
5. [Phase 2 · Branded Arenas, Structured Concurrency & Session-Typed Actors](https://g-cqd.github.io/al/fr/architecture#phase-2-branded-arenas-structured-concurrency-session-typed-actors)
6. [Phase 3 · Native Compiled Hot Reload](https://g-cqd.github.io/al/fr/architecture#phase-3-native-compiled-hot-reload)
7. [Phase 4 · GPU / AMX Schedules, Direct OS ABI & Self-Hosting](https://g-cqd.github.io/al/fr/architecture#phase-4-gpu-amx-schedules-direct-os-abi-self-hosting)
8. [Phase 5 · Built-in Dependency Checker, Cycle Detection & Package Management](https://g-cqd.github.io/al/fr/architecture#phase-5-built-in-dependency-checker-cycle-detection-package-management)
