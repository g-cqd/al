# `al` — Phase-0 Bootstrap Compiler (`al-0`)

Compiled, formally verified, SIMD & WebAssembly-native systems language for the Aemi ecosystem.

## 3-Lane Backend, Linker & Package Manager (`al-0`)

| Target | Role |
| --- | --- |
| `AlLex` | Stage-1 context-free lexer: packed 8-byte `Token` (`newlineBefore`, `adjacentPrev`), SWAR `u64` 22-keyword dispatch, raw/multiline strings, nested block comments, `\.keypath`, brace-jump table |
| `AlParse` | Single-pass LL(1) + Pratt parser: `draft`/`safe`/`proven`/`sealed`, `seam mod`, required `let`/`var`/`fun` in structs, `case { ... }` switches, `limit` loop bounds, `.()`, `#{ ... }`, implicit `return` |
| `AlCheck` | Semantic checker: `Free`/`Linear` kinds, true linearity consumption, `secret` + `constant_time`, `seam` monomorphic exports, `limit` enforcement |
| `AlVerify` | Bit-precise `QF_BV` verifier backed by `AemiFormal`'s pure-Swift `FormalSAT.SMTSolver` (32-bit portable `usize` overflow checks, `requires`/`ensures` proofs, bit-level equivalence proofs, content-addressed receipts) |
| `AlEmitArm64` | **Lane 1 (Direct Silicon):** ARM64 + 128-bit NEON (`DUP`, `CMEQ`, `SHRN #4`, `UMAXV`, `CSEL`, `CSDB`) + W^X `MAP_JIT` executor & live 2-generation `Arm64SeamSlot` hot reload |
| `AlEmitX86_64` | **Lane 1 (Direct Silicon):** x86-64 + 256-bit AVX2 (`VPBROADCASTB`, `VPCMPEQB`, `VPMOVMSKB`, `TZCNT`, `VPTEST`, `CMOV`, `LFENCE`) |
| `AlEmitWasm` | **Lane 1 (Direct WASM):** Zero-dependency WebAssembly 1.0 binary encoder (`.wasm` + linear `memory`) |
| `AlEmitLLVM` | **Lane 2 (Broad Architecture & Release):** Direct LLVM IR (`.ll`) with `noalias readonly` pointers and `select` — zero C intermediary |
| `AlEmitC` | **Lane 3 (FFI Interop):** Freestanding C11 header emitter for Swift/C bridging |
| `AlEmitObject` | Direct relocatable object emitters: Apple Silicon Mach-O ARM64 `.o` & Linux ELF64 x86-64 `.o` |
| `AlLint` | Built-in `.al` metrics & complexity gate (`file_length`, `cyclomatic_complexity <= 12`, `function_length`, `redundant_total`) |
| `AlLink` | Static archive (`.a`), native executable linker, and native **`al test`** inline test runner (`test "name" { ... }`) |
| `AlPackage` | `al.toml` manifest parser, **dependency capability sandboxing (`allow_effects`, `min_policy`)**, content-addressed `.al-cache/` proof/build cache, and deterministic `al.lock` generator |
| `al` | CLI (`al lex`, `al check`, `al verify`, `al build --target arm64\|x86_64\|llvm\|macho\|elf\|wasm\|c`, `al pkg build <dir>`) |

## Quick Start

```sh
swift test
al test examples/clamp.al
al lint bootstrap/lexer/token.al
al run examples/hello-project/src/lib.al
al verify examples/clamp.al
al build examples/scan_stop.al --target arm64
al build examples/scan_stop.al --target x86_64
al build examples/clamp.al --target llvm
al build examples/clamp.al --target macho -o /tmp/clamp.o
al build examples/clamp.al --target wasm -o /tmp/clamp.wasm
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
