---
title: "CLI Reference"
summary: "Complete reference for every al subcommand, compilation target, verification gate, sanitizer, package workflow, and style flag."
order: 1
part: "Tooling"
---

The `al` CLI provides compilation, FormalSAT verification, testing, formatting, documentation auditing, security analysis, and package management in one binary.

## Core Commands

| Command | Usage | Description |
| --- | --- | --- |
| `al run` | `al run <file.al>` *(or `al <file.al>`)* | Type-checks, compiles via LLVM, and executes `main()` natively |
| `al check` | `al check <file_or_dir> [flags]` | Runs parser, type checker, ownership checker, and effect/policy checks |
| `al verify` | `al verify <file_or_dir> [flags]` | Runs FormalSAT & IC3 verification on all proof obligations |
| `al test` | `al test <file_or_dir> [flags]` | Runs `suite`/`test` blocks and runnable ` ```al ` doc examples |
| `al build` | `al build [-O0\|-O3] [--auto] <file.al> -o <bin>` | Direct zero-text parallel `LLVMBuild*` + `ld_prime` native binary build |
| `al build-obj` | `al build-obj [-O3] [--target arm64\|x86_64\|wasm32] [--auto] <file.al> -o <out.o>` | Emits native ARM64, x86-64 ELF, or WebAssembly object directly via `libLLVM` |
| `al emit-llvm` | `al emit-llvm [--auto] <file.al> -o <out.ll>` | Emits textual LLVM IR for inspection |
| `al emit-c` | `al emit-c [--auto] <file.al> -o <out.c>` | Emits portable ANSI C11 (used for Wheeler DDC seed regeneration) |
| `al bench` | `al bench <self\|cmd\|http\|file.al>` | Runs pure-`al` microbenchmarks, subprocess commands, or HTTP load tests (`std/bench/`) |
| `al expand` | `al expand <file.al>` | Expands `@Name` macros (`@Observable`, `@propertyWrapper`, `macro`, `macro fun`) and prints expanded AST summary |
| `al lint` | `al lint [--auto] <file_or_dir>` | Runs compiler lint rules (strict 500-line ceiling, complexity, nesting, `lowerCamelCase`) |
| `al lex` | `al lex <file.al>` | Dumps lexer token stream for debugging |

## Testing, Verification & Target Flags

| Flag | Applies To | Description |
| --- | --- | --- |
| `--all-targets` | `check` | Type-checks `macos/arm64`, `ios/arm64`, `ios/arm64-simulator`, and `linux/x86_64` in one pass |
| `--target <name>` | `build`, `check`, `pkg build` | Selects backend target (see Backend Targets table below) |
| `--min-os <os>=<ver>` | `build`, `check` | Sets minimum OS version (e.g. `--min-os macos=15.0`, `--min-os ios=18.0`, `--min-os linux=6.0`) |
| `--debug` | `build`, `run`, `test`, `verify` | Enables debug symbols and sets `Target.isDebug == true` |
| `--filter <pattern>` | `test` | Runs only tests whose suite or test name matches `<pattern>` |
| `--sanitize=thread` | `test`, `run`, `build` | Instruments emitted LLVM IR and links Clang ThreadSanitizer (TSan) |
| `--check-leaks` | `test` | Fails test runs if any heap allocation remains unfreed at exit |
| `--timeout <ms>` | `test` | Sets per-test execution timeout in milliseconds |
| `--certify-rup` | `verify` | Emits and checks machine-verifiable RUP SAT proof certificates |
| `--no-proof-cache` | `verify`, `test`, `doc` | Disables cached verification receipts and re-proves from scratch |
| `-o <path>` | `build`, `doc`, `selfhost` | Sets output file or directory path |

## Backend Targets (`--target`)

| Target Value | Emitted Format | Notes |
| --- | --- | --- |
| `llvm` | Host LLVM IR (`.ll`) | Default native LLVM backend (macOS ARM64 / host triple) |
| `llvm-ios` | iOS ARM64 LLVM IR | Cross-target Darwin iOS device IR |
| `llvm-ios-sim` | iOS Simulator ARM64 LLVM IR | Cross-target Darwin iOS Simulator IR |
| `llvm-linux` | Linux x86_64 LLVM IR | Cross-target Linux IR (folds out Apple-only branches) |
| `macho` / `elf` | Native object / executable | Direct native linker output |
| `arm64` / `x86_64` | Native architecture codegen | Direct ISA emission |
| `wasm` | WebAssembly (`.wasm`) | Portable WASM32 binary |
| `c` | Portable C11 (`.c`) | Zero-dependency C11 output |
| `metal-air` / `metallib` | Apple Metal shader IR / library | Also `metal-air-ios`, `metallib-ios`, `agx2`, `agx3` |
| `ane-mil` / `ane-hwx` | Apple Neural Engine MIL | Hardware ML graph emission |

## Formatting, Documentation & Packages

| Command | Usage | Description |
| --- | --- | --- |
| `al style` | `al style <check\|format\|lint\|fix> [-i] [--strict] [--config f] <paths>...` | Unified pure-`al` formatter & linter driven by `.al-style.toml` |
| `al format` | `al format [-i\|--check] [--config f] <paths>...` | Shorthand for `al style format` (also `al fmt`) |
| `al doc` | `al doc <dir_or_file> [-o api-index.json] [--check]` | Extracts API JSON index; `--check` enforces public summaries, `[[Symbol]]` links, and runnable doc examples |
| `al pkg` | `al pkg <init\|check\|build\|tree\|sbom> <dir>` | Package scaffolding, dependency tree, builds, and SBOM export |
| `al obfuscate` | `al obfuscate [--layered] [--key <hex>] [--format al\|bytes\|swift] [--] <text>` | Generates SplitMix64 wire-compatible obfuscated byte literals for `std/crypto/obfuscation.al` |

## Static Analysis, Auditing & Developer Tooling

| Command | Usage | Description |
| --- | --- | --- |
| `al audit` | `al audit <path> [--strict-ct] [--export-smt <dir>] [--json]` | Security & verification audit (constant-time verification + SMT-LIB2 export) |
| `al coverage` | `al coverage <path> [--json] [--rtm]` | Verification coverage and requirements traceability matrix (`--rtm`) |
| `al obligations` | `al obligations <paths>... [--format text\|json\|sarif]` | Lists all FormalSAT proof obligations and discharge status |
| `al deadcode` | `al deadcode <paths>... [--dead-stores] [--format text\|json\|sarif]` | Detects unreachable code and dead stores with SARIF baseline support |
| `al clones` | `al clones <paths>... [--min-tokens N] [--exact-only]` | Detects duplicated code blocks across modules |
| `al mutate` | `al mutate <file.al>` | Mutation testing against your `suite`/`test` coverage |
| `al dev` | `al dev <seam.al> [--once] [--freeze] [--symbol <fn>]` | Fast hot-reload seam development runner |
| `al lsp` | `al lsp` | Starts the built-in Language Server Protocol server over stdio |
| `seed/bootstrap.sh` | `bash seed/bootstrap.sh build/al` | Reproducible zero-Swift bootstrap from `seed/al_seed.c.gz` (`Stage-1 == Stage-2`) |
| `seed/verify_ddc.sh` | `bash seed/verify_ddc.sh` | 3-Compiler Wheeler Diverse Double-Compiling (`Apple Clang == LLVM Clang == GCC == Stage-2`) |
| `compiler/selfhost_verify.sh` | `bash compiler/selfhost_verify.sh` | Full pure-`al` `compiler/` self-host, RUP proofs, cross-target & ORC LLJIT gate |

See also: [Language Reference](/reference/02-language-reference/) and [Official Style Guide](/style-guide/).
