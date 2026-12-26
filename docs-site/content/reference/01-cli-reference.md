---
title: "CLI Reference"
summary: "Complete reference for every shipped al subcommand, build flag, compilation target, verification mode, formatter/linter, and audit workflow."
order: 1
part: "Tooling"
---

The `al` CLI (`build/al`) is a 100% `al` self-hosted binary providing compilation, in-process ORC LLJIT execution, RUP-certified formal verification, testing, formatting, linting, documentation extraction, SARIF reporting, and post-RA constant-time certification.

## Core Commands

| Command | Usage | Description |
| --- | --- | --- |
| `al new` / `al init` | `al new <name> [--lib\|--bin]` · `al init [name] [--lib\|--bin] [--force]` | Scaffolds a new `al.toml` + `src/{main,lib}.al` project (refuses to overwrite existing `al.toml` unless `--force`) |
| `al clean` | `al clean` | Removes `build/`, `.al-cache/`, and `dist/` in the current project |
| `al bundle` | `al bundle <--static-lib\|--shared-lib\|--xcframework\|--app\|--tarball> [-o dist] [entry.al]` | Packages static/shared C-ABI libraries with auto-generated `.h` + `module.modulemap`, Apple `.xcframework` (macOS + iOS + iOS Simulator), macOS `.app`, or CLI `.tar.gz` |
| `al release` | `al release [--tarball\|--app\|--static-lib\|--shared-lib\|--xcframework] [-o dist]` | Runs `al lint` -> `al verify` -> `al test` -> `al bundle` from `al.toml` |
| `al doctor` / `al --version` | `al doctor` · `al --version` | Verifies relocatable `exe-dir`, `stdlib`, `libLLVM`, linker, SDK, and sibling `al-bench` |
| `al run` | `al run [--auto] [file.al]` | Type-checks, compiles via in-process LLVM 23 ORC LLJIT, and executes `main()` (reads `al.toml` `entry` when omitted) |
| `al test` / `al jit` | `al test [--auto] [--doc] [--filter <pat>] [--timeout <ms>] [--check-leaks] [file_or_dir]` | Runs `suite`/`test` blocks (`expect`, `require`, `expectTrap`), runnable doc tests (`--doc`), and real runtime heap leak detection (`--check-leaks` via `__al_bench_alloc_stat`) |
| `al check` | `al check [--auto] [--message-format=human\|short\|json\|xcode] [--color=auto\|always\|never] [file_or_dir...]` | Runs parser, type checker, ownership checker, and effect/policy checks with `E`/`W` codes, snippets, carets, and `help:` fix-its |
| `al verify` | `al verify [--auto] [--certify-rup] [--message-format=...] [file_or_dir...]` | Runs built-in spec, invariant, protocol-axiom, and SAT/RUP verification |
| `al build` | `al build [-O0\|-O1\|-O2\|-O3\|--release] [--auto] [file.al] [-o <bin>]` | Direct zero-text parallel `LLVMBuild*` + `ld_prime` native binary build |
| `al build-obj` | `al build-obj [-O0..O3] [--target arm64\|arm64-ios\|arm64-iossim\|x86_64\|wasm32\|metal-air] [--auto] <file.al> -o <out.o>` | Emits native ARM64 (macOS/iOS/iOS Simulator), x86-64 ELF, WebAssembly, or Metal AIR 2.6 IR directly |
| `al emit-llvm` | `al emit-llvm [--auto] <file.al> -o <out.ll>` | Emits textual LLVM IR for inspection |
| `al emit-c` | `al emit-c [--auto] <file.al> -o <out.c>` | Emits portable ANSI C11 (used for Wheeler DDC seed regeneration) |
| `al resolve` | `al resolve [--auto] <file.al>` | Prints the resolved transitive module import graph |
| `al expand` | `al expand [--auto] <file.al>` | Emits full expanded `al` source for `@derive(Codable, Observable)`, protocol synthesis, `@propertyWrapper`, `#macro(...)`, `@threadLocal`, and `#assert(...)` |
| `al repl` | `al repl` | Starts the interactive `al` REPL |
| `al -e` | `al -e "<expr>"` | Evaluates a single `al` expression via ORC LLJIT |

## Formatting, Linting, Documentation & Auditing

| Command | Usage | Description |
| --- | --- | --- |
| `al format` / `al style` | `al format [-i\|--in-place\|--check] <file_or_dir>...` | `al` formatter driven by `[format]`/`[lint]` in `al.toml` (`al style` is an alias for `al format`) |
| `al lint` | `al lint [--auto] <file_or_dir>` | Runs unified lint rules (strict 500-line ceiling, complexity, nesting, `lowerCamelCase`, rule `128` `redundant_protocol_derive`) and prints human-readable `[rule_name,...]` alongside `mask=N` (e.g. `mask=64 [redundant_type_cast]`) |
| `al deadcode` | `al deadcode [--auto] <file_or_dir>` | Static unreachable-code & unused-declaration analyzer (`std/diagnostics/deadwood.al`) |
| `al clones` | `al clones [--auto] <file_or_dir>` | Detects duplicated code blocks across modules (`std/diagnostics/dolly.al`) |
| `al leaks` | `al leaks [--auto] <file_or_dir>` | Static leak & ownership-escape analyzer (`std/diagnostics/arcleak.al`) |
| `al search` | `al search [--query <pat>] <file_or_dir>` | Fast AST/symbol search across `.al` sources (`std/tools/search.al`) |
| `al doc` | `al doc [--auto] [--check\|--verify\|--sync\|--sync-check] <file_or_dir> [-o <out.md>]` | Extracts public API docs (`--check`), verifies fenced/HTML `al` code blocks (`--verify`), and syncs `<!-- al:snippet ... -->` blocks (`--sync`, `--sync-check`) |
| `al audit` | `al audit [--auto] [--strict-ct] [--export-smt] [--boundaries [--json] [--binary <exe>]] [--caps al.toml] <file_or_dir>` | Runs security, constant-time, FFI/trust-boundary + post-link binary symbol (`--binary`), and `al.toml` `[capabilities]`/`ffi_symbols` audits |
| `al bindgen` | `al bindgen [--c-header\|--python] <file.al> [-o <out>]` | Generates C header (`.h`) or Python `ctypes` bindings for `@export("C")` functions |
| `al import-c` | `al import-c <header.h> [-o <out.al>]` | Parses a C header and generates typed `extern "C" { ... }` `al` bindings |
| `al profile` | `al profile [--prove\|--static] [--asm] [--json] [--auto] <file\|bin>` | Reports DiffGraph/Octagon proof discharge (`--prove`), static cost (`--static`), and post-compile silicon `brk`/`udiv`/SIMD telemetry (`--asm --json`) |
| `al map` | `al map [--sig] [--deps] [--auto] <file_or_dir>` | Emits compact module/signature outline and dependency graph for rapid codebase navigation |
| `al show` | `al show [--callers] [--auto] <symbol> <file_or_dir>` | Inspects a symbol's declaration, signature, and call sites across the workspace |
| `al context` | `al context <symbol> [--budget-tokens <N>] [--auto] <file_or_dir>` | Emits a proof-aware, token-budgeted dependency slice (body + callee `spec`s + obligations) for agents and engineers |
| `al guide` | `al guide [overview\|prove\|perf\|ffi\|caps\|list]` | Prints concise offline language, verification, performance, FFI, and capability guides |
| `al coverage` | `al coverage [--auto] <file_or_dir>` | Reports function, spec, and test coverage across modules |
| `al obligations` | `al obligations [--auto] <file_or_dir>` | Inventories `requires`, `ensures`, `invariant`, and `axiom` formal obligations |
| `al cert-ct` | `al cert-ct <object.o>` | Post-RA machine-code constant-time certification on compiled ARM64/x86-64 objects |
| `al cert-llvm` | `al cert-llvm <pre.ll> <post.ll>` | RUP-certified Alive2-style LLVM IR translation validation (`pre.ll <= post.ll`) |
| `al cert-asm` | `al cert-asm <opt.ll> <object.o>` | Post-RA ARM64 machine-code translation validation (`obj.o <= opt.ll`) with RUP certificates |
| `al sarif` | `al sarif [--auto] <file_or_dir> [-o <out.sarif>]` | Emits SARIF static analysis diagnostics |
| `al mutate` | `al mutate [--auto] <file.al>` | Runs mutation testing against your `suite`/`test` coverage |
| `al pkg` | `al pkg <init\|check\|build\|tree\|sbom> [path]` | Package manifest, dependency tree, build, and SBOM workflows |
| `al dev` | `al dev <file.al>` | Fast single-pass TPDE development runner |
| `al bench` | `al bench <file.al>` | Runs `al` microbenchmarks |
| `al bench-suite` | `al bench-suite` | Runs the built-in compiler and stdlib benchmark suite |
| `al lsp` | `al lsp` | Starts the built-in Language Server Protocol server over stdio |

## Shipped Flags

| Flag | Applies To | Description |
| --- | --- | --- |
| `--auto` | Most commands | Automatically resolves and loads transitive `use` module dependencies, including out-of-tree `std/...` lookup via `$AL_STD_DIR` (`/<rest>.al`, `/<rest>/mod.al`, `/std/<rest>.al`) and `$HOME/.local/share/al/std` (`b9a6bbd5`) |
| `-o <path>` | `build`, `build-obj`, `emit-llvm`, `emit-c`, `doc`, `sarif` | Sets output file path |
| `-O0`, `-O1`, `-O2`, `-O3` | `build`, `build-obj` | Selects LLVM New Pass Manager optimization level |
| `--target <arch>` | `build`, `build-obj` | Selects target architecture: host `arm64` (default), `arm64-ios`, `arm64-iossim`, `x86_64` (`x64`), `wasm32` (`wasm`), or `metal-air` (`air64`) |
| `--cache <dir>` | `build`, `build-obj`, `check`, `verify`, `test` | Sets incremental compilation/object cache directory |
| `--certify-rup` | `verify` | Checks machine-verifiable RUP UNSAT proof certificates |
| `--cert-ct` | `build`, `build-obj` | Runs post-RA machine-code constant-time certification (`post_ra_ct.al`) after codegen |
| `--cert-llvm` | `build` | Runs RUP-certified pre/post-opt LLVM IR translation validation during compilation |
| `--cert-tpde` | `build` | Zero-LLVM TCB certified build through the single-pass TPDE backend |
| `--split-secrets-dmp` | `build`, `build-obj` | Enables Apple Silicon M1–M4 DMP secret-store splitting |
| `--shared` | `build` | Links a dynamic shared library (Mach-O `.dylib` on macOS, ELF `.so` on Linux) for C/FFI consumers |
| `--emit-header <out.h>` | `build`, `build-obj` | Emits a C11 header declaring all `@export("C")` entry points alongside the compiled artifact |
| `--sandbox=strict\|auto\|off\|loopback` | `build`, `run`, `test`, `verify`, `check` | Confines compilation and test execution under OS-enforced sandboxing (macOS Seatbelt SBPL / Linux Landlock LSM + seccomp-bpf) |
| `--fp-mode=ieee\|ftz` | `build`, `build-obj` | Selects strict IEEE-754 floating point (`ieee`) or flush-to-zero (`ftz`) denormal mode |
| `--check-ffi-preconditions` | `build`, `build-obj` | Emits runtime precondition guards at `@export("C")` FFI entry boundaries |
| `--whole-program` | `build`, `build-obj` | Enables whole-program internalization and cross-module inlining |
| `--lto=thin` | `build` | Enables multi-shard LLVM ThinLTO bitcode linking (`-50%` `__text` with fast parallel builds) |
| `--pgo-gen` / `--pgo-use <prof>` | `build` | Instruments (`__profc_`) or optimizes builds using LLVM profile-guided optimization |
| `--fast` | `build` | Routes `-O0` dev builds through the single-pass TPDE fast backend |
| `--message-format=<fmt>` | `check`, `verify`, `lint`, `build` | Sets diagnostic format: `human`, `short`, `json`, or `xcode` |
| `--color=<mode>` | `check`, `verify`, `lint`, `build` | Sets ANSI color mode: `auto`, `always`, or `never` (`NO_COLOR`/`CLICOLOR_FORCE` respected) |
| `--release` | `build`, `run` | Enables `-O3` release optimization for manifest-driven `al.toml` builds |
| `--static-lib`, `--shared-lib`, `--xcframework`, `--app`, `--tarball` | `bundle`, `release` | Selects output artifact type for `al bundle` and `al release` |
| `--lib`, `--bin`, `--force` | `new`, `init` | Scaffolds a library or binary project (`--force` allows overwriting existing `al.toml`) |
| `--opt-notes` | `build`, `build-obj` | Prints LLVM optimization pass diagnostics |
| `-i`, `--in-place`, `--check` | `format` | Formats files in-place (`-i`/`--in-place`) or verifies formatting without writing (`--check`) |
| `--filter <pat>` | `test` | Runs only tests whose name contains `<pat>` |
| `--doc` | `test` | Executes ` ```al ` doc-comment examples and type-checks ` ```al no-run ` blocks |
| `--timeout <ms>` | `test` | Sets per-test execution timeout in milliseconds |
| `--check-leaks` | `test` | Checks `__al_bench_alloc_stat` counters and fails if `allocs > frees` |
| `--seed <N>` / `--shrink-witness` | `test` | Sets deterministic PRNG seed (`--seed`) or bridges `al verify` counterexamples into minimized PBT regression witnesses (`--shrink-witness`) |
| `--strict-ct` / `--export-smt` / `--boundaries [--json] [--binary <exe>]` / `--caps <al.toml>` | `audit` | Enforces strict constant-time checks, exports SMT obligations, audits source + post-link binary (`--binary`) boundaries, or validates `al.toml` `[capabilities]`/`ffi_symbols` |
| `--prove` / `--static` / `--asm` / `--json` | `profile` | Inspects per-function proof/bounds-elision rates (`--prove`), static cost (`--static`), and silicon `brk`/`udiv`/SIMD telemetry (`--asm --json`) |
| `--sig` / `--deps` / `--callers` / `--budget-tokens <N>` | `map`, `show`, `context` | Displays public signatures (`--sig`), module dependencies (`--deps`), symbol callers (`--callers`), or token-budgeted proof-aware context slices |
| `--self-profile [--trace <out.json>]` | `check`, `verify`, `build` | Prints per-phase compiler latency breakdown and optional Chrome Trace JSON (`--trace`) |
| `--verify` | `doc` | Compiles, verifies, and executes every ` ```al ` block in `.md`, `.html`, or `.al` files |
| `--sync` / `--sync-check` | `doc` | Updates (`--sync`) or CI-checks (`--sync-check`) `<!-- al:snippet path[#region] -->` blocks against compiled `.al` sources |
| `--single-thread` | `build`, `check`, `verify`, `test` | Disables parallel module compilation workers |

## Backend Targets (`--target`)

| Target Value | Emitted Format | Notes |
| --- | --- | --- |
| *(default host)* | Host native ARM64 Mach-O / ELF | Native host CPU (`LLVMGetHostCPUName()`, fallback `apple-m1` on macOS ARM64) |
| `arm64-ios` | Apple iOS ARM64 Mach-O (`platform=2`) | Native iOS device object emission (`74f849a1`) |
| `arm64-iossim` | Apple iOS Simulator ARM64 Mach-O (`platform=7`) | Native Apple Silicon iOS Simulator object emission (`74f849a1`) |
| `x86_64` / `x64` | Linux `x86_64` ELF object | Deterministic `x86-64-v3` cross-target emission |
| `wasm32` / `wasm` | WebAssembly object | Portable `wasm32` (`+simd128`) emission |
| `metal-air` / `air64` | Metal AIR 2.6 IR | Apple GPU compute shader emission via `std/compiler/metal_emit.al` |

For textual LLVM IR or portable ANSI C11, use the dedicated `al emit-llvm` and `al emit-c` commands.

## Bootstrap & Self-Host Verification Scripts

| Script | Usage | Description |
| --- | --- | --- |
| `seed/bootstrap.sh` | `bash seed/bootstrap.sh build/al` | Reproducible zero-Swift bootstrap from `seed/al_seed.c.gz` (`Stage-1 == Stage-2`) |
| `seed/verify_ddc.sh` | `bash seed/verify_ddc.sh` | 3-Compiler Wheeler Diverse Double-Compiling (`Apple Clang == LLVM Clang == GCC == Stage-2`) |
| `compiler/selfhost_verify.sh` | `bash compiler/selfhost_verify.sh` | Full `al` `compiler/` self-host, RUP proofs, cross-target & ORC LLJIT gate |
| `conformance/run-all.sh` | `bash conformance/run-all.sh` | `al` conformance gate across 21 core wire/protocol modules (zero Swift) |
| `scripts/test_protocol_oracles.sh` | `bash scripts/test_protocol_oracles.sh` | Differential oracle suite (`ScalarCodec` vs C11 `strtod`/`strtof`, RFC 9535 `JSONPath`, RFC 7541 `HPACK`, HTTP/1.1 & `ChunkedCodec` prefix monotonicity, `TOML`, `RFC3339`) |

> **CLI Coverage:** All CLI subcommands, flags, targets (`arm64`, `arm64-ios`, `arm64-iossim`, `x86_64`, `wasm32`, `metal-air`), and translation-validation certification commands (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde`) are implemented in `compiler/driver/`.

See also: [Language Reference](/reference/02-language-reference/) and [Official Style Guide](/style-guide/).
