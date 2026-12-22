# `al`

`al` is a compiled, self-hosted systems programming language targeting ARM64, x86-64, and WebAssembly via LLVM 23. It combines static ownership and linear-type checking, built-in SAT/RUP formal verification, constant-time binary certification, explicit hardware SIMD, and an integrated standard library.

## Links

- **Documentation & Language Book:** https://g-cqd.github.io/al/
- **Standard Library API Reference:** https://g-cqd.github.io/al/api/
- **Engineering Journal, Roadmap & Research:** https://g-cqd.github.io/al/journal/ ([guidelines](docs/journal/GUIDELINES.md) · [evidence matrix](docs/research/EVIDENCE_MATRIX.md))
- **Style Guide:** [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md)
- **Threat Model & Soundness Record:** [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md)
- **Contributor & Agent Rules:** [`AGENTS.md`](AGENTS.md)

## Key Properties

- **Self-Hosted Compiler (`compiler/`):** 148 transitive pure-`al` modules (zero Swift or C compiler source), with a parallel sharded `LLVMBuild*` C-API backend, 128-bit content-addressed object cache, in-process LLVM 23 ORC LLJIT (`al run`, `al test`, `al -e`, `al repl`), and native Mach-O / ELF / WebAssembly emission.
- **Reproducible Bootstrap (`seed/`):** Bootstraps from a single gzip-compressed ANSI C11 snapshot (`seed/al_seed.c.gz`, `~340 KB`) and verifies bit-identical Stage-2 object code under 3-compiler Wheeler Diverse Double-Compiling (Apple Clang, Homebrew LLVM Clang, GNU GCC, and self-hosted Stage 2).
- **Formal Verification & Security:** Built-in `proven mod` checking, `spec { requires / ensures / effects }`, struct `invariant` verification, protocol axiom checking, bit-blasted SAT/RUP proof certificates (`301` compiler RUP proofs), and post-RA ARM64 constant-time certification (`al cert-ct`, `al build-obj --cert-ct`).
- **Standard Library (`std/`):** 337 implementation modules (100% `proven mod`), covering core primitives, optimized collections (`Array`, `Dictionary`, `Deque`, `Set`, `BitSet256`, `OrderedSet`, `OrderedDictionary`, 4-ary `MinHeap`, `MinMaxHeap`, 128 B `BTreeMap`/`BTreeSet`), structured concurrency & `for await` async algorithms, cryptography (SHA-256, BLAKE2b, ChaCha20, Poly1305, AES-GCM, X25519, Argon2, ML-KEM), encoding (JSON, Protobuf, YAML, TOML, CSV, Base64, zero-copy `VerifiedView`), POSIX process & pipeline execution, HTTP/1.1, HTTP/2, HTTP/3, QUIC, TLS 1.3, graphics, and reactive UI (`ObservationRegistrar`).
- **Developer Tooling:** `al format`, `al lint`, `al check`, `al verify`, `al test`, `al doc` (Markdown & searchable HTML5), `al mutate`, `al expand`, `al lsp` (LSP 1.3), `al -e`, `al repl`, and zero-step `@derive(Equatable, Hashable, Codable, Observable)`.

## Repository Layout

| Directory | Role |
| --- | --- |
| `compiler/` | Pure-`al` self-hosting compiler (`lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/`, `emit/`, `lint/`, `graph/`, `analyze/`, `driver/`, `tests/`). Every file is `<= 500` lines with zero lint violations. |
| `seed/` | Reproducible ANSI C11 bootstrap seed (`al_seed.c.gz`, `al_seed.sha256`), `bootstrap.sh`, and 3-compiler `verify_ddc.sh`. |
| `std/` | Pure-`al` standard library (`337 / 337` implementation modules under `proven mod`, all `<= 500` lines). |
| `al_tests/` | Regression, compiler, and standard library test runner (`510` suites in `al_tests/run_all.sh`). |
| `conformance/` | Pure-`al` RFC and wire-protocol conformance gate (`conformance/run-all.sh`, `21` suites) plus standalone RFC vector corpora. |
| `examples/` | End-to-end CLI, scripting, and desktop UI applications (`12` native build smoke targets, `21 / 21` modular files `proven mod`). |
| `editors/` | Language client extensions for VS Code (`editors/vscode-al/`) and Zed (`editors/zed-al/`) backed by `al lsp`. |
| `scripts/` | Local CI mirror (`gate.sh`), 6-axis quality harness (`harness.sh`), cache/examples/devtools E2E gates, Linux container runner (`linux.sh`), and benchmarks. |
| `docs/` & `docs-site/` | Engineering journal, roadmap, research registry, style guide, threat model, and static documentation site. |

## Quick Start

Prerequisites: macOS (Apple Silicon) or Linux with a POSIX C11 compiler (`cc`), `gzip`, and LLVM 23 (`libLLVM`).

```sh
# 1. Bootstrap the self-hosted compiler from seed/al_seed.c.gz -> build/al
bash seed/bootstrap.sh build/al

# 2. Verify 3-compiler Wheeler Diverse Double-Compiling (Apple Clang == LLVM Clang == GCC == Stage 2)
bash seed/verify_ddc.sh

# 3. Run full self-host verification (148 modules, 301 RUP proofs, x86_64/wasm32, ORC LLJIT)
bash compiler/selfhost_verify.sh

# 4. Run all 510 regression, compiler, and standard library suites
bash al_tests/run_all.sh build/al

# 5. Run the complete 11-step local CI gate
bash scripts/gate.sh
```

## Scripting & CLI Examples

```sh
# Evaluate a snippet directly via in-process ORC LLJIT (~25 ms cold)
build/al -e 'Console.println("6 * 7 = \(6 * 7)")'

# Start an interactive REPL
build/al repl

# Format, lint, formally verify, and test a module
build/al format -i path/to/module.al
build/al lint path/to/module.al
build/al verify --auto path/to/module.al
build/al test --auto path/to/module.al
```

## Measured Apple Silicon Performance

Measured on Apple Silicon (`-O3`, median across repeated runs via `./Benchmarks/run_benchmarks.sh` and `scripts/bench_runtime.sh`):

| Workload | `al` | C (`clang -O3 -mcpu=native`) | Rust (`rustc -O3 -C target-cpu=native`) |
| --- | ---: | ---: | ---: |
| `find_byte` (16 MiB × 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB × 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| `Deque<u64>` push + pop | **1,889 M ops/s** | — | — |
| `VerifiedView` O(1) `readU64` (`proven`) | **603 M ops/s** | — | — |
| `BitSet256` insert/remove + `popcnt`/`ctz` | **557 M ops/s** | — | — |
| 4-ary `MinHeap` insert + `popMin` | **532 M ops/s** | — | — |
| `SHA256.hashSimd` / `ChaCha20.xorStreamSimd` | **1.97 GB/s** / **1.88 GB/s** | — | — |
| `SwissTable Dictionary` lookup | **165.8 M ops/s** | — | — |
| 128 B `BTreeMap` lookup (1,024 keys) | **56.3 M ops/s** | — | — |
