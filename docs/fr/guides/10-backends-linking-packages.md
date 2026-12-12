# Backends, Linking & Packages · al

> Three parallel compilation lanes (Direct Silicon/WASM, LLVM IR, FFI), Mach-O/ELF linking, and capability-sandboxed al.toml packages.

[Retour](https://g-cqd.github.io/al/fr/guides)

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

1. [Three Parallel Backend Lanes](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#three-parallel-backend-lanes)
2. [From Source to Binary: How Linking Works](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#from-source-to-binary-how-linking-works)
3. [Capability-Sandboxed Package Manager (al.toml & al.lock)](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#capability-sandboxed-package-manager-al-toml-al-lock)
4. [Why This Solves Supply-Chain & Build-Time Pain](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#why-this-solves-supply-chain-build-time-pain)
5. [Measured Apple Silicon Throughput (./Benchmarks/run_benchmarks.sh)](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#measured-apple-silicon-throughput-benchmarks-run-benchmarks-sh)
6. [CLI Quick Reference](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#cli-quick-reference)
7. [Built-in Dependency Checker, TarjanSCC Cycles & FormalSAT Capability Solving](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#built-in-dependency-checker-tarjanscc-cycles-formalsat-capability-solving)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Backends, Linking & Packages

Tooling · 4 min de lecture

## Backends, Linking & Packages

Three parallel compilation lanes (Direct Silicon/WASM, LLVM IR, FFI), Mach-O/ELF linking, and capability-sandboxed al.toml packages.

`al` does not bet everything on a single compiler backend. Like Rust (LLVM + Cranelift) and Zig (self-hosted x86-64/ARM64 + LLVM), `al` separates **fast direct silicon / constant-time codegen** from **broad-architecture release optimization** and **FFI bridging**.

## Three Parallel Backend Lanes

| Lane | Targets | Best Used For |
| --- | --- | --- |
| **Lane 1 · Direct Silicon & WASM** | `arm64` (NEON + `CSDB`), `x86_64` (AVX2 + `LFENCE`), `wasm` (binary `.wasm`) | Sub-millisecond dev builds, live `seam` hot reload (`MAP_JIT` / `call_indirect`), and `sealed` `constant_time` crypto where an optimizer must never rewrite instructions |
| **Lane 2 · Direct LLVM IR** | `llvm` (`.ll` with `noalias readonly` & `select` — zero C intermediary) | Broad CPU architecture coverage (RISC-V, ARM, x86, Windows/Linux/macOS), whole-program LTO/PGO, and Metal/SPIR-V lowering |
| **Lane 3 · FFI Interop** | `c` (`.h`), Swift 6 `Span` bridges, WebAssembly WIT components | Incremental adoption inside existing Swift, C, Rust, or browser projects |

## From Source to Binary: How Linking Works

1. **Relocatable Objects (`.o`):** Direct emitters produce standard **Mach-O ARM64 `.o`** (macOS/iOS) and **ELF64 x86-64 `.o`** (Linux) object files containing machine code, symbol tables (`_clamp`, `_find_byte`), and relocations — with zero C compiler required.
2. **Static Archives (`.a`) & Executables:** `al`'s linker driver packages `.o` files into static `.a` archives (linkable straight into SwiftPM, C, or Rust) or hands `.o` / `.ll` inputs to `ld`/`lld` for standalone executables.
3. **Live `seam` Patching:** During live hot reload, `al` bypasses disk linking altogether — writing the updated `seam` directly into a W^X `MAP_JIT` page (or WASM `funcref` slot) and flipping the 2-generation table atomically.

## Capability-Sandboxed Package Manager (`al.toml` & `al.lock`)

Every package declares its own safety policy and **explicitly caps the effects every dependency is allowed to use**:

```toml
[package]
name = "my-app"
version = "0.1.0"
policy = "safe"

[dependencies]
math-core = { path = "../deps/math-core", min_policy = "proven", allow_effects = ["total"] }
aemi-json = { path = "../deps/aemi-json", min_policy = "safe",   allow_effects = ["alloc"] }
```

### Why This Solves Supply-Chain & Build-Time Pain

- **Zero ambient authority:** If a minor update to `math-core` suddenly tries to declare `effects io<NetCap>` or `unsafe` (or drops below `min_policy = "proven"`), **`al pkg build` refuses to compile!**
- **Content-addressed build & proof cache (`.al-cache/`):** Every module's compiled object and formal proof receipt is cached by `hash128(target | policy | dep_hashes | source)`. Unchanged dependencies are instant cache hits with zero redundant SMT proving or codegen.
- **Deterministic lockfile (`al.lock`):** Records exact package versions and content hashes so CI and local builds reproduce byte-for-byte.

## Measured Apple Silicon Throughput (`./Benchmarks/run_benchmarks.sh`)

Median of 7 runs on Apple Silicon (16 MiB buffers, zero loop-hoisting):

| Workload | `al` (Direct ARM64+NEON / Self-Hosted) | C (`clang -O3 -mcpu=native`) | Rust (`rustc 1.100 -O3`) |
| --- | ---: | ---: | ---: |
| `find_byte` (16 MiB × 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB × 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| Self-hosted `al` lexer (`bootstrap/lexer/`, 1 core) | **499.6 MB/s** | — | — |

## CLI Quick Reference

```sh
al verify examples/clamp.al
al test examples/clamp.al                        # verify via FormalSAT + run inline `test` blocks natively
al lint bootstrap/lexer/token.al                 # enforce cyclomatic complexity <= 12 & file/fn budgets
al run examples/hello-project/src/lib.al         # execute directly on Apple Silicon via W^X MAP_JIT
al build examples/scan_stop.al --target arm64    # Lane 1: direct ARM64 + NEON
al build examples/scan_stop.al --target x86_64   # Lane 1: direct x86-64 + AVX2
al build examples/clamp.al --target llvm         # Lane 2: direct LLVM IR (.ll)
al build examples/clamp.al --target macho -o a.o # Direct Apple Silicon Mach-O .o
al build examples/clamp.al --target elf -o a.o   # Direct Linux ELF64 x86-64 .o
al build examples/clamp.al --target wasm -o a.wasm
al pkg init ./my-app                             # Scaffold al.toml + src/lib.al
al pkg tree ./my-app                             # Inspect transitive dependency tree & policies
al pkg check ./my-app [--format sarif]           # TarjanSCC cycle check + FormalSAT capability solver + lockfile check
al pkg build ./my-app --target macho
al doc stdlib/ -o api-index.json                 # Export structured API & reference graph for Esperluette
```

## Built-in Dependency Checker, `TarjanSCC` Cycles & `FormalSAT` Capability Solving

`AlPackage` and `ModuleLoader` share `DirectedGraphAnalyzer`, built on `AemiFormal`'s strictly iterative, zero-recursion, `Budget`-bounded `TLC.TarjanSCC` + deterministic BFS shortest-cycle extraction:
- **Every cyclic SCC** across `al.toml` packages and cross-file `use` imports is reported in a single `O(V + E)` pass with its canonical minimal elementary cycle (`a -> b -> c -> a`).
- **`CapabilitySATSolver`** encodes transitive package activation, `min_policy` lattices, and `allow_effects` grants directly into `AemiFormal.FormalSAT.CDCLSolver` and extracts minimal unsatisfiable conflict explanations.
- **`al.lock` drift verification & SARIF output:** `al pkg check <dir> --format sarif` emits CI-ready SARIF diagnostics whenever dependencies violate capabilities, introduce cycles, or drift from locked content hashes.

[← Précédent Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload) [Suivant → Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Three Parallel Backend Lanes](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#three-parallel-backend-lanes)
2. [From Source to Binary: How Linking Works](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#from-source-to-binary-how-linking-works)
3. [Capability-Sandboxed Package Manager (al.toml & al.lock)](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#capability-sandboxed-package-manager-al-toml-al-lock)
4. [Why This Solves Supply-Chain & Build-Time Pain](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#why-this-solves-supply-chain-build-time-pain)
5. [Measured Apple Silicon Throughput (./Benchmarks/run_benchmarks.sh)](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#measured-apple-silicon-throughput-benchmarks-run-benchmarks-sh)
6. [CLI Quick Reference](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#cli-quick-reference)
7. [Built-in Dependency Checker, TarjanSCC Cycles & FormalSAT Capability Solving](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages#built-in-dependency-checker-tarjanscc-cycles-formalsat-capability-solving)
