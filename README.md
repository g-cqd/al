# `al` — Phase-0 Bootstrap Compiler (`al-0`)

Compiled, formally verified, SIMD & WebAssembly-native systems language for the Aemi ecosystem.

## Architecture (`al-0`)

| Target | Responsibility |
| --- | --- |
| `AlLex` | Stage-1 context-free lexer: packed 8-byte `Token` (`newlineBefore`, `adjacentPrev`), SWAR `u64` 22-keyword dispatch, raw/multiline strings, nested block comments, `\.keypath`, brace-jump table |
| `AlParse` | Single-pass LL(1) + Pratt parser: `draft`/`safe`/`proven`/`sealed` policies, `seam mod`, `let`/`var`/`fun` struct members, `case { ... }` switches, `limit` loop bounds, `.()`, `#{ ... }`, implicit `return` |
| `AlCheck` | Semantic checker: `Free`/`Linear` kinds, true linearity consumption, `secret` + `constant_time` non-interference, `seam` monomorphic export rules, `limit` enforcement |
| `AlVerify` | Bit-precise `QF_BV` verifier backed by `AemiFormal`'s pure-Swift `FormalSAT.SMTSolver` (32-bit portable `usize` overflow checks, `requires`/`ensures` proofs, bit-level equivalence proofs, content-addressed receipts) |
| `AlEmitC` | Freestanding C11 + constant-time barrier header generator (Swift 6 C-interop ready) |
| `AlEmitWasm` | Zero-dependency WebAssembly 1.0 binary encoder (`.wasm` with linear `memory` for `Span<u8>`) |
| `al` | CLI (`al lex`, `al check`, `al verify`, `al build --target c|wasm`) |

## Quick Start

```sh
swift test
swift run al verify examples/clamp.al
swift run al build examples/clamp.al --target wasm -o /tmp/clamp.wasm
swift run al build examples/ct_eq.al --target c -o /tmp/ct_eq.h
```

## Quality Gates (AemiFamily Standard)

- Swift 6.4 strict concurrency + `-warnings-as-errors` + `ExistentialAny` + `InternalImportsByDefault` + `MemberImportVisibility`
- `swift-format lint --strict --recursive --configuration .swift-format Sources`
- `swiftlint lint --strict --config .swiftlint.yml Sources`
- Wired to `g-cqd/swift-ci` (`.github/workflows/ci.yml` + `.ci/action.json`)
