# `al` — Compiled, Formally Verified, SIMD & WebAssembly-Native Systems Language

- **Documentation & Guides:** https://g-cqd.github.io/al/
- **Standard Library API Reference (Esperluette + `al doc`):** https://g-cqd.github.io/al/api/
- **Live Engineering Journal, Roadmap & Cited Research:** https://g-cqd.github.io/al/journal/ ([guidelines](docs/journal/GUIDELINES.md) · [evidence matrix](docs/research/EVIDENCE_MATRIX.md))
- **Threat Model & Soundness Record:** [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) · [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md)
- **Project & Agent Rules:** [`AGENTS.md`](AGENTS.md)

## Compiler Architecture (`al-0`)

| Target | Role |
| --- | --- |
| `AlLex` | Stage-1 context-free lexer: packed 8-byte `Token` (`newlineBefore`, `adjacentPrev`), SWAR `u64` 22-keyword dispatch, raw/multiline strings, nested block comments, `\.keypath`, brace-jump table |
| `AlParse` | Single-pass LL(1) + Pratt parser: `draft`/`safe`/`proven`/`sealed`, `seam mod`, cross-file `use`, typed `throws(E)`/`throw`/`try`/`do`/`catch`, `defer`/`defer(on_error)`, `async let`/`await`, `actor`, `protocol`, `session`, `suite`/`test` |
| `AlCheck` | Semantic checker + `ModuleLoader` (`TLC.TarjanSCC` + shortest-cycle BFS) + `ComptimeFolder`: `Free`/`Linear` kinds with `move self` & `defer` consumption, typed `throws(E)`, `secret` + `constant_time`, actor isolation |
| `AlVerify` | Bit-precise `QF_BV` verifier (`AemiFormal.FormalSAT`) + unbounded actor session checker (`AemiFormal.Symbolic` IC3/PDR) + disk-backed `ProofCache` |
| `AlEmitArm64` | **Lane 1 (Direct Silicon):** ARM64 + 128-bit NEON (`DUP`, `CMEQ`, `SHRN #4`, `UMAXV`, `CSEL`, `CSDB`) + W^X `MAP_JIT` executor & 2-generation `SeamDispatchTable` hot reload with layout schema diffing & `--freeze` |
| `AlEmitX86_64` | **Lane 1 (Direct Silicon):** x86-64 + 256-bit AVX2 (`VPBROADCASTB`, `VPCMPEQB`, `VPMOVMSKB`, `TZCNT`, `VPTEST`, `CMOV`, `LFENCE`) |
| `AlEmitWasm` | **Lane 1 (Direct WASM):** Zero-dependency WebAssembly binary encoder (`.wasm` + linear `memory`) |
| `AlEmitLLVM` | **Lane 2 (Broad Architecture & Release):** Direct LLVM IR (`.ll`) with zero-cost typed `throws(E)` aggregates, 128-bit `Simd2`/`Simd4<f32>` FMA/`Simd16`, hardware `PSTATE.DIT`, POSIX `pthread` `TaskGroup` + `async let`, Darwin `os_unfair_lock`/`dispatch_semaphore`, and direct `objc_msgSend` Apple Silicon Metal GPU |
| `AlEmitC` | **Lane 3 (FFI Interop):** Freestanding C11 header emitter for Swift/C bridging |
| `AlEmitObject` | Direct relocatable object emitters: Apple Silicon Mach-O ARM64 `.o` & Linux ELF64 x86-64 `.o` |
| `AlLint` | Built-in `.al` metrics & complexity gate (`file_length`, `cyclomatic_complexity <= 12`, `function_length`, `redundant_total`) |
| `AlLink` | Static archive (`.a`), native executable linker (`-framework Metal` auto-detection), and parallel **`al test`** runner |
| `AlPackage` | `al.toml` workspaces & manifests, `TLC.TarjanSCC` cycle detection, `FormalSAT.CDCLSolver` capability/policy solver, `al.lock` drift verification, SARIF output (`al pkg check --format sarif`), and `.al-cache/` |
| `AlDoc` | Structured `///` Markdown + `@param`/`@returns`/`@throws`/`@see` + `[[Symbol]]` parser, definition/reference graph, and `al doc` JSON export feeding Esperluette |
| `AlLSP` | Language Server on `AemiLSP.LanguageServer`: hover (built-in catalog + cross-file `///` docs), completion, signature help, cross-file go-to-definition, references, rename, semantic tokens, quick-fixes, and verification badges |
| `al` | CLI (`al lex\|check\|lint\|verify\|test\|run\|build`, `al pkg build\|check\|tree\|init`, `al doc`, `al lsp`) |

## Quick Start

```sh
swift test
al test std/
al lint std/
al verify examples/clamp.al
al run examples/hello-project/src/lib.al
al doc std/ -o api-index.json
al pkg check examples/hello-project --format sarif
al pkg tree examples/hello-project
al pkg build examples/hello-project --target macho
./Benchmarks/run_benchmarks.sh
```

## Measured Apple Silicon Throughput (`./Benchmarks/run_benchmarks.sh`, Median of 7)

| Workload | `al` (Direct ARM64+NEON / Self-Hosted) | C (`clang -O3 -mcpu=native`) | Rust (`rustc 1.100 -O3 -C target-cpu=native`) |
| --- | ---: | ---: | ---: |
| `find_byte` (16 MiB × 32) | **57.27 GB/s** | 58.00 GB/s (`memchr`) / 3.68 GB/s (scalar) | 2.67 GB/s (`iter().position`) |
| Constant-time `ct_eq` (16 MiB × 32) | **29.42 GB/s** (NEON + `CSDB`) | 28.60 GB/s (`arm_neon.h`) / 3.16 GB/s (scalar) | 12.92 GB/s (`unsafe` NEON) / 1.40 GB/s (scalar) |
| Branchless `clamp` + `midpoint` (40M ops) | **1,469.7 Mops/s** | 1,467.7 Mops/s | 1,078.0 Mops/s |
| Self-hosted `al` lexer (4 MiB corpus, 1 core) | **499.6 MB/s** | — | — |

## Self-Hosting Progress (`bootstrap/`, 11 Split Modules, 0 `al lint` Violations)

| Stage | Split Files | Verification & Status |
| --- | --- | --- |
| **1 · Lexer** | `bootstrap/lexer/{token,scanners,lexer}.al` | **Self-hosted, lint-clean & self-verified:** `FormalSAT` proves `pack_token` non-overlap & ASCII predicates; `499.6 MB/s` single-core |
| **2 · Parser** | `bootstrap/parser/{cursor,types,expr,stmt,decl}.al` | **Self-hosted, lint-clean & self-verified:** `FormalSAT` proves `tok_kind`/`tok_flags`/`pack_node`; supports ternary `cond ? a : b` & `test "..."` |
| **3 · Checker** | `bootstrap/checker/check.al` | **Self-hosted & lint-clean:** enforces `proven`/`sealed`, `seam`, `Free`/`Linear`, spec-only `reflect.declassify`, and `limit` |
| **4 · ARM64+NEON Backend** | `bootstrap/emit/{arm64_ops,arm64_neon}.al` | **Self-hosted, lint-clean & self-verified:** `FormalSAT` proves `encode_arm64_b`/`bcond`/`cbnz64` opcode safety; executes 296B live ARM64+NEON+`CSDB` with **zero Swift at runtime** |

## Quality Gates (AemiFamily Standard)

- Swift 6.4 strict concurrency + `-warnings-as-errors` + `ExistentialAny` + `InternalImportsByDefault` + `MemberImportVisibility`
- `swift-format lint --strict --recursive --configuration .swift-format Sources`
- `swiftlint lint --strict --config .swiftlint.yml Sources`
- Wired to `g-cqd/swift-ci` (`.github/workflows/ci.yml` + `.ci/action.json`)
