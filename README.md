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
swift run al verify examples/clamp.al
swift run al build examples/scan_stop.al --target arm64
swift run al build examples/scan_stop.al --target x86_64
swift run al build examples/clamp.al --target llvm
swift run al build examples/clamp.al --target macho -o /tmp/clamp.o
swift run al build examples/clamp.al --target wasm -o /tmp/clamp.wasm
```

## Quality Gates (AemiFamily Standard)

- Swift 6.4 strict concurrency + `-warnings-as-errors` + `ExistentialAny` + `InternalImportsByDefault` + `MemberImportVisibility`
- `swift-format lint --strict --recursive --configuration .swift-format Sources`
- `swiftlint lint --strict --config .swiftlint.yml Sources`
- Wired to `g-cqd/swift-ci` (`.github/workflows/ci.yml` + `.ci/action.json`)
