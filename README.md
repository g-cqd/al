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
| `AlLink` | Static archive (`.a`) builder and native executable linker driver |
| `AlPackage` | `al.toml` manifest parser, **dependency capability sandboxing (`allow_effects`, `min_policy`)**, content-addressed `.al-cache/` proof/build cache, and deterministic `al.lock` generator |
| `al` | CLI (`al lex`, `al check`, `al verify`, `al build --target arm64\|x86_64\|llvm\|macho\|elf\|wasm\|c`, `al pkg build <dir>`) |

## Quick Start

```sh
swift test
al run examples/hello-project/src/lib.al
al verify examples/clamp.al
al build examples/scan_stop.al --target arm64
al build examples/scan_stop.al --target x86_64
al build examples/clamp.al --target llvm
al build examples/clamp.al --target macho -o /tmp/clamp.o
al build examples/clamp.al --target wasm -o /tmp/clamp.wasm
al pkg build examples/hello-project --target macho
```

## Self-Hosting Progress (`bootstrap/`)

| Stage | File | Status |
| --- | --- | --- |
| **Step 1 · Stage-1 Lexer** | `bootstrap/al_lex.al` (13 KB) | **Self-hosted & verified:** compiled via `al-0` -> LLVM `-O3` -> native ARM64; lexes itself (2,711 tokens) bit-for-bit identically to Swift `AlLex` |
| **Step 2 · Stage-2 Parser** | `bootstrap/al_parse.al` (35 KB) | **Self-hosted & verified:** flat zero-alloc SoA LL(1)+Pratt parser compiled natively via `al-0`; lexes & parses `al_lex.al` and `al_parse.al` itself with 100% parity against Swift `AlParse` |
| **Step 3 · Checker + ARM64/NEON Backend** | `bootstrap/al_check.al` (7 KB) + `bootstrap/al_emit_arm64.al` (11 KB) | **Self-hosted & verified:** full 4-stage `al1` compiler (`al_lex` + `al_parse` + `al_check` + `al_emit_arm64`) checks all 4 of its own source files, rejects all 6 safety/security violations, and emits + executes 296B of live ARM64+NEON+`CSDB` machine code with **zero Swift at runtime** |

## Quality Gates (AemiFamily Standard)

- Swift 6.4 strict concurrency + `-warnings-as-errors` + `ExistentialAny` + `InternalImportsByDefault` + `MemberImportVisibility`
- `swift-format lint --strict --recursive --configuration .swift-format Sources`
- `swiftlint lint --strict --config .swiftlint.yml Sources`
- Wired to `g-cqd/swift-ci` (`.github/workflows/ci.yml` + `.ci/action.json`)
