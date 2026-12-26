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
| `al bundle` | `al bundle <--static-lib\|--shared-lib\|--xcframework\|--app\|--tarball\|--wasm> [-o dist] [entry.al]` | Packages static/shared C-ABI libraries with auto-generated `.h` + `module.modulemap`, Apple `.xcframework` (macOS + iOS + iOS Simulator), macOS `.app`, CLI `.tar.gz`, or native zero-dependency WebAssembly Component Model packages (`--wasm`, validated by `wasm-tools`) |
| `al release` | `al release [--tarball\|--app\|--static-lib\|--shared-lib\|--xcframework\|--wasm] [-o dist]` | Runs `al lint` -> `al verify` -> `al test` -> `al bundle` from `al.toml` |
| `al doctor` / `al --version` | `al doctor` · `al --version` | Verifies relocatable `exe-dir`, `stdlib`, `libLLVM`, linker, SDK, and sibling `al-bench` |
| `al run` | `al run [--auto] [file.al]` | Type-checks, compiles via in-process LLVM 23 ORC LLJIT, and executes `main()` (reads `al.toml` `entry` when omitted) |
| `al test` / `al jit` | `al test [--auto] [--doc] [--list [--classify] [--json]] [--affected [--since <ref>]] [--emit-matrix] [-j N] [--partition slice\|hash:m/n] [--target <csv\|group>] [--strict-targets] [--filter <pat>] [--sanitize=all\|asan\|ubsan\|tsan] [--timeout <ms>] [--check-leaks] [file_or_dir...]` | Runs `suite`/`test` blocks (`expect`, `require`, `expectTrap`), parallel directory execution (`-j N`), compiler-exact reverse module-graph pruning (`--affected [--since HEAD~1]`), automatic Target/OS suite classification (`--list --classify [--json]`), 9-target matrix fan-out & CI matrix JSON (`--emit-matrix`), test discovery (`--list [--json]`, `900+` auto-discovered suites & up to `4,096` positional file arguments), CI sharding (`--partition`), runnable doc tests (`--doc`), and heap leak detection (`--check-leaks`) with honest `[PASS] / [SKIP (target: ...)] / [FAIL]` reporting (`--strict-targets` fails on skipped cross-targets) |
| `al check` | `al check [--auto] [--target all\|host\|a,b\|<arch>] [--message-format=human\|short\|json\|xcode\|sarif] [--color=auto\|always\|never] [file_or_dir...]` | Defaults to **`--target all`** single-pass TypeChef presence-condition & transitive target-inference checking (`E0419` arch/OS & `E0420` `ptr32`/`ptr64`), with explicit `--target host` opt-in, CSV `--target a,b`, `al.toml` `[package] targets = [...]`, up to `4,096` positional file arguments, plus multi-error `DiagBag` collection, SARIF 2.1.0 output (`--message-format=sarif`), ownership, and effect/policy checks |
| `al verify` | `al verify [--auto] [--target all\|host\|a,b\|<arch>] [--certify-rup] [--message-format=human\|short\|json\|xcode\|sarif] [file_or_dir...]` | Defaults to **`--target all`** (`--target host` narrows to host-only) alongside built-in spec, invariant, protocol-axiom, `effects(f)` effect-polymorphic forwarding, and SAT/RUP verification (with SARIF 2.1.0 output and up to `4,096` positional file arguments) |
| `al build` | `al build [-O0\|-O1\|-O2\|-O3\|--release] [--auto] [file.al] [-o <bin>]` | Direct zero-text parallel `LLVMBuild*` + `ld_prime` native binary build |
| `al build-obj` | `al build-obj [-O0..O3] [--emit-bc] [--fast] [--target arm64\|arm64-ios\|arm64-iossim\|x86_64\|x86_64-avx512\|x86_64-zen4\|x86_64-zen5\|x86\|riscv64\|riscv64-rvv\|wasm32\|metal-air] [--auto] <file.al> -o <out.o>` | Emits native ARM64 (macOS/iOS/iOS Simulator), x86-64 (AVX2/AVX-512/Zen 4/Zen 5), 32-bit x86 (`i686`), RISC-V (`Zbb`/`Zbc`/`Zicond`/`RVV`), WebAssembly (`wasm32`), Metal AIR 2.6 IR, LLVM ThinLTO bitcode (`--emit-bc`), or zero-LLVM TPDE objects (`--fast`) |
| `al emit-llvm` | `al emit-llvm [--auto] <file.al> -o <out.ll>` | Emits textual LLVM IR with `"target-cpu"` attributes and lossless IEEE-754 hex floats for zero-call-overhead C++↔`al` ThinLTO and inspection |
| `al emit-c` | `al emit-c [--auto] <file.al> -o <out.c>` | Emits portable ANSI C11 (`7/7` differential parity with LLVM `-O2`: `while`/`while let`, nested lvalues, hygienic macros, `_Generic` primitive properties; used for Wheeler DDC seed regeneration) |
| `al resolve` | `al resolve [--auto] <file.al>` | Prints the resolved transitive module import graph |
| `al expand` | `al expand [--auto] <file.al>` | Emits full expanded `al` source for `@derive(Codable, Observable)`, protocol synthesis, `@propertyWrapper`, `#macro(...)`, `@threadLocal`, and `#assert(...)` |
| `al repl` | `al repl` | Starts the interactive `al` REPL |
| `al -e` | `al -e "<expr>"` | Evaluates a single `al` expression via ORC LLJIT |

## Formatting, Linting, Documentation & Auditing

| Command | Usage | Description |
| --- | --- | --- |
| `al format` / `al style` | `al format [-i\|--in-place\|--check] <file_or_dir>...` | Byte-for-byte idempotent `al` formatter across all modern syntax (`while`, `while let`, `extern "C"`, `@trustedBoundary`, typed raw enums, `spec` properties, `Simd*`), driven by `[format]`/`[lint]` in `al.toml` |
| `al lint` | `al lint [--auto] <file_or_dir...>` | Native recursive directory discovery + up to `4,096` positional file arguments + all 13 active default lint rules (`ruleMask = 8191`, `W0001`–`W0213`: 500-line ceiling, line length, params, nesting, CC, `lowerCamelCase`, redundant casts, `W0128` redundant protocol `@derive`, `W0206` redundant inline DIT, `W0207` compiler seed safety, `W0211` inline budget explosion, `W0212` prefer computed property, `W0213` write-only private field) |
| `al deadcode` | `al deadcode [--auto] <file_or_dir>` | Static unreachable-code & unused-declaration analyzer (`std/diagnostics/deadwood.al`) |
| `al clones` | `al clones [--auto] <file_or_dir>` | Detects duplicated code blocks across modules (`std/diagnostics/dolly.al`) |
| `al leaks` | `al leaks [--auto] <file_or_dir>` | Static leak & ownership-escape analyzer (`std/diagnostics/arcleak.al`) |
| `al search` | `al search [--query <pat>] <file_or_dir>` | Fast AST/symbol search across `.al` sources (`std/tools/search.al`) |
| `al doc` | `al doc [--auto] [--check\|--verify\|--sync\|--sync-check] <file_or_dir> [-o <out.md>]` | Extracts public API docs (`--check`), verifies fenced/HTML `al` code blocks (`--verify`), and syncs `<!-- al:snippet ... -->` blocks (`--sync`, `--sync-check`) |
| `al audit` | `al audit [--auto] [--strict-ct] [--export-smt] [--boundaries [--json] [--binary <exe>]] [--caps al.toml] <file_or_dir>` | Runs security, constant-time, FFI/trust-boundary + post-link binary symbol (`--binary`), and `al.toml` `[capabilities]`/`ffi_symbols` audits |
| `al ffi bindgen` / `al bindgen` | `al ffi bindgen [--c-header\|--cmake=thinlto\|static\|shared\|--swift\|--python\|--wit\|--js] <file.al> [-o <out>]` | Generates C11 headers, CMake targets, Swift 6 / Python `ctypes` wrappers, WIT Component Model interfaces (`--wit` for `@export("wit")`), or JS/WASI host glue (`--js`) |
| `al ffi import-c` / `al import-c` | `al ffi import-c <header.h> [-o <out.al>]` | Parses a C header and generates typed `extern "C" { ... }` `al` bindings |
| `al profile` | `al profile [--prove\|--static] [--asm] [--json] [--auto] <file\|bin>` | Reports DiffGraph/Octagon proof discharge (`--prove`), static cost (`--static`), and post-compile silicon `brk`/`udiv`/SIMD telemetry (`--asm --json`) |
| `al map` | `al map [--sig] [--deps] [--auto] <file_or_dir>` | Emits compact module/signature outline and dependency graph for rapid codebase navigation |
| `al show` | `al show [--callers] [--auto] <symbol> <file_or_dir>` | Inspects a symbol's declaration, signature, and call sites across the workspace |
| `al context` | `al context <symbol> [--budget-tokens <N>] [--auto] <file_or_dir>` | Emits a proof-aware, token-budgeted dependency slice (body + callee `spec`s + obligations) for agents and engineers |
| `al guide` | `al guide [agent\|overview\|prove\|perf\|ffi\|caps\|list]` | Prints concise offline guides — including **`al guide agent`** (`< 1,500` tokens dense LLM/agent cheat sheet covering grammar, ownership, effects, targets, and CLI!) |
| `al fix` | `al fix [--dry-run] [--auto] <file_or_dir>` | Applies structured compiler/linter machine-applicable fix-its (`DiagBag` edits) safely in-place or via `--dry-run` |
| `al coverage` | `al coverage [--auto] <file_or_dir>` | Reports function, spec, and test coverage across modules |
| `al obligations` | `al obligations [--auto] <file_or_dir>` | Inventories `requires`, `ensures`, `invariant`, and `axiom` formal obligations |
| `al cert-ct` | `al cert-ct <object.o>` | Post-RA machine-code constant-time certification (`PostRaCtCert`) on compiled ARM64 and `x86_64` objects (`9/9` `x86_64` crypto fixtures certified live) |
| `al cert-llvm` | `al cert-llvm <pre.ll> <post.ll>` | RUP-certified Alive2-style LLVM IR translation validation (`pre.ll <= post.ll`) |
| `al cert-asm` | `al cert-asm <opt.ll> <object.o>` | Post-RA ARM64 machine-code translation validation (`obj.o <= opt.ll`) with RUP certificates |
| `al sarif` | `al sarif [--auto] <file_or_dir> [-o <out.sarif>]` | Emits SARIF static analysis diagnostics |
| `al mutate` | `al mutate [--auto] <file.al>` | Runs mutation testing against your `suite`/`test` coverage |
| `al pkg` | `al pkg <init\|check\|build\|tree\|sbom> [path]` | Package manifest (`al.toml`, including `[package] targets = [...]`), dependency tree, build, and SBOM workflows |
| `al pipeline` | `al pipeline [name] [--manifest al.toml] [--dry-run] [--json] [--no-cache] [--affected [--since <ref>]]` | Executes declarative `[pipeline.*]` / `[step.*]` DAGs from `al.toml` (`depends`, `exclusive`, `targets`, Mokhov pure content-SHA-256 step caching via `cache = true` & `inputs = [...]` with `stat-index.bin` `< 5 ms` warm hits & 100% CI checkout portability, plus `--affected` input pruning) validated by Tarjan SCC & Kahn topological sort |
| `al ci` | `al ci <plan [--format ci-plan-v1] [--affected] [--since <ref>] \| --emit-matrix [--target <all\|native\|cross\|wasm\|csv>]>` | Emits the language-neutral **`ci-plan/v1`** JSON DAG plan (consumed by reusable `docs/ci/dag-ci.yml` with Wave 0 fast Linux gating Wave 1 full macOS, Linux ARM64, and cross/WASM artifact reuse) or GitHub Actions `fromJSON(...)` 9-target matrix JSON |
| `al hooks` | `al hooks install [--dry-run] [--git-dir .git]` | Idempotently installs an executable (`0755`) local git `pre-commit` hook running `al lint` + `al test --affected --since HEAD` |
| `al dev` | `al dev [--hot [--once] \| --freeze \| --keep-seams] [-o <lib>] <file.al>` | Fast single-pass TPDE runner and first-class **`seam mod` live hot-reload** (`--hot` watching edits with `@seamState` schema hashing & `@migrate(V1 -> V2)` transforms, `--freeze` 0-cycle release direct-call collapse, and `--keep-seams` opt-in signed production DSU) |
| `al ctl` | `al ctl swap <manifest\|socket> <patch.dylib> --sig <bundle.alcert> [--pubkey <key32>] [--entry <sym>]` | Production Dynamic Software Updating (DSU) control plane: verifies Ed25519 `.alcert` bundle signatures (`AlCertBundle`) and `TpdeSeam` behavioral subtyping fail-closed before atomically hot-swapping `--keep-seams` patches |
| `al bench` | `al bench <file.al>` | Runs `al` microbenchmarks |
| `al bench-suite` | `al bench-suite` | Runs the built-in compiler and stdlib benchmark suite |
| `al lsp` | `al lsp` | Starts the built-in **LSP 2.0** (3.17 stdio) server with exact UTF-16 code-unit positions (including non-BMP emoji), `DiagBag` multi-diagnostics, quick-fix code actions, and span-free `H_iface`/`H_body` early-cutoff caching |

## Shipped Flags

| Flag | Applies To | Description |
| --- | --- | --- |
| `--auto` | Most commands | Automatically resolves and loads transitive `use` module dependencies, including out-of-tree `std/...` lookup via `$AL_STD_DIR` (`/<rest>.al`, `/<rest>/mod.al`, `/std/<rest>.al`) and `$HOME/.local/share/al/std` (`b9a6bbd5`) |
| `-o <path>` | `build`, `build-obj`, `emit-llvm`, `emit-c`, `doc`, `sarif` | Sets output file path |
| `-O0`, `-O1`, `-O2`, `-O3` | `build`, `build-obj` | Selects LLVM New Pass Manager optimization level |
| `--target <arch\|host\|a,b\|group\|all>` | `build`, `build-obj`, `check`, `verify`, `test`, `ci` | Selects target architecture (`arm64`, `arm64-ios`, `arm64-iossim`, `x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`, `x86`/`i686`, `riscv64`, `riscv64-rvv`, `wasm32`, `metal-air`), host-only opt-in (`--target host`), CSV multi-target sets (`--target arm64,x86_64,wasm32`), matrix groups (`all`, `native`, `cross`, `wasm`), or `--target all` (default for `al check` and `al verify`) for single-pass TypeChef presence-condition & transitive `E0419`/`E0420` checking |
| `--emit-matrix` | `ci`, `test` | Emits GitHub Actions `fromJSON(...)` JSON matrix rows from the 9-target `al_matrix` catalog (`--target <all\|native\|cross\|wasm\|csv>`) |
| `--no-cache` | `pipeline` | Bypasses content-addressed SHA-256 step seals (`.al-cache/pipeline/<step>.seal`) and forces re-execution of cached `[step.*]` tasks |
| `--emit-bc` | `build-obj` | Emits LLVM bitcode (`.bc`) for cross-language C++↔`al` ThinLTO inlining |
| `--cache <dir>` | `build`, `build-obj`, `check`, `verify`, `test` | Sets incremental compilation/object cache directory |
| `--certify-rup` | `verify` | Checks machine-verifiable RUP UNSAT proof certificates |
| `--cert-ct` | `build`, `build-obj` | Runs post-RA machine-code constant-time certification (`post_ra_ct.al`) after codegen |
| `--cert-llvm` | `build` | Runs RUP-certified pre/post-opt LLVM IR translation validation during compilation |
| `--cert-tpde` | `build` | Zero-LLVM TCB certified build through the single-pass TPDE backend |
| `--embed-manifest` | `build`, `build-obj` | Embeds a fixed 352-byte FIPS-SHA256 `SafetyManifest` binary header (`AlCertBundle`, zero symbol strings) verifying policy, target mask, and proof receipts |
| `--freeze`, `--hot`, `--keep-seams` | `build`, `dev` | Controls `seam mod` lowering: `--freeze` (release default, 0-cycle direct calls), `--hot` (live dev hot-reload with `@migrate`), or `--keep-seams` (production DSU requiring signed `al ctl swap`) |
| `--split-secrets-dmp` | `build`, `build-obj` | Enables Apple Silicon M1–M4 DMP secret-store splitting |
| `--shared` | `build` | Links a dynamic shared library (Mach-O `.dylib` on macOS, ELF `.so` on Linux) for C/FFI consumers |
| `--emit-header <out.h>` | `build`, `build-obj` | Emits a C11 header declaring all `@export("C")` entry points alongside the compiled artifact |
| `--sandbox=strict\|auto\|off\|loopback` | `build`, `run`, `test`, `verify`, `check` | Confines compilation and test execution under OS-enforced sandboxing (macOS Seatbelt SBPL / Linux Landlock LSM + seccomp-bpf) |
| `--fp-mode=ieee\|ftz` | `build`, `build-obj` | Selects strict IEEE-754 floating point (`ieee`) or flush-to-zero (`ftz`) denormal mode |
| `--check-ffi-preconditions` | `build`, `build-obj` | Emits runtime precondition guards at `@export("C")` FFI entry boundaries |
| `--whole-program` | `build`, `build-obj` | Enables whole-program internalization and cross-module inlining |
| `--lto=thin` | `build` | Enables multi-shard LLVM ThinLTO bitcode linking (`-50%` `__text` with fast parallel builds) |
| `--pgo-gen` / `--pgo-use <prof>` | `build` | Instruments (`__profc_`) or optimizes builds using LLVM profile-guided optimization |
| `--fast` | `build`, `build-obj`, `run` | Routes `-O0` builds and runs through the multi-arch zero-LLVM TPDE backend (`arm64` Mach-O/`MAP_JIT`, `x86_64` ELF, `riscv64` ELF), skipping `libLLVM` preload with transparent fallback |
| `--message-format=<fmt>` | `check`, `verify`, `lint`, `build` | Sets diagnostic format: `human`, `short`, `json`, `xcode`, or **`sarif`** (SARIF 2.1.0) |
| `--affected [--since <ref>]` | `test`, `pipeline`, `ci plan` | Compiler-exact reverse module-graph pruning (runs only suites/steps transitively affected since `<ref>`, default `HEAD~1`, with conservative root invalidation on `compiler/`, `seed/`, or `al.toml`) |
| `--classify` | `test --list` | Classifies each discovered test suite automatically as `portable`, `darwin`, `linux`, or `os-sensitive` (replaces manual bash denylists) |
| `--color=<mode>` | `check`, `verify`, `lint`, `build` | Sets ANSI color mode: `auto`, `always`, or `never` (`NO_COLOR`/`CLICOLOR_FORCE` respected) |
| `--release` | `build`, `run` | Enables `-O3` release optimization for manifest-driven `al.toml` builds |
| `--static-lib`, `--shared-lib`, `--xcframework`, `--app`, `--tarball` | `bundle`, `release` | Selects output artifact type for `al bundle` and `al release` |
| `--lib`, `--bin`, `--force` | `new`, `init` | Scaffolds a library or binary project (`--force` allows overwriting existing `al.toml`) |
| `--opt-notes` | `build`, `build-obj` | Prints LLVM optimization pass diagnostics |
| `-i`, `--in-place`, `--check` | `format` | Formats files in-place (`-i`/`--in-place`) or verifies formatting without writing (`--check`) |
| `--list [--json]` | `test` | Discovers tests recursively across directories/files and prints a structured test inventory (`--json` for CI) without executing |
| `-j <N>` / `--jobs <N>` | `test` | Runs test files concurrently across `N` worker processes with deterministic summary aggregation |
| `--partition slice\|hash:m/n` | `test` | Deterministic CI sharding (slice or FNV-1a hash bucket `m` of `n`) for both `al test --list` and `al test -j N` |
| `--strict-targets` | `test` | Fails closed (`[FAIL]`) if any target-filtered test or requested cross-target runner would be skipped (`[SKIP (target: ...)]`) |
| `--filter <pat>` | `test` | Runs only tests whose human-readable `test "..."` title contains `<pat>` (both ORC LLJIT and `--sanitize=all` AOT) |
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
| `arm64-ios` | Apple iOS ARM64 Mach-O (`platform=2`) | Native iOS device object emission |
| `arm64-iossim` | Apple iOS Simulator ARM64 Mach-O (`platform=7`) | Native Apple Silicon iOS Simulator object emission |
| `x86_64` / `x64` | Linux `x86_64` ELF object | Deterministic `x86-64-v3` (AVX2/BMI2/FMA) cross-target emission |
| `x86_64-avx512` | Linux `x86_64` ELF object | `x86-64-v4` with AVX-512F/BW/VL/DQ |
| `x86_64-zen4` / `x86_64-zen5` | Linux `x86_64` ELF object | AMD Zen 4 / Zen 5 tuned AVX-512 & bit-manipulation emission |
| `x86` / `i686` | Linux 32-bit `i686` ELF object | 32-bit x86 (`pointerBits = 32`) with SSE2 |
| `riscv64` | Linux `riscv64` ELF object | RV64GC with `Zbb` (`cpop`/`clz`/`ctz`/`rev8`), `Zbc` (`clmul`), and `Zicond` (`czero`) |
| `riscv64-rvv` | Linux `riscv64` ELF object | RV64GC + `Zbb`/`Zbc`/`Zicond` + RISC-V Vector (`+v` / RVV) |
| `wasm32` / `wasm` | WebAssembly object & Component Model (`--wasm`) | Portable `wasm32` (`+simd128`, `pointerWidth = 32`); emits native zero-dep WebAssembly Component Model binaries (`@export("wit")`, bidirectional WASI Preview 2 `import wit`, `wasm-tools` validated) and compiles `al`'s real self-hosted browser compiler + SAT/RUP verifier + AST executor playground |
| `arm64` + `@target(sme)` | ARMv9 SME streaming matrix target | Official ARM Scalable Matrix Extension (`@target(sme)` / `arm64-sme` capability predicate) checked across `--target all` partitions |
| `metal-air` / `air64` | Metal AIR 2.6 IR | Apple GPU compute shader emission via `std/compiler/metal_emit.al` |

For textual LLVM IR (with `"target-cpu"` and lossless IEEE-754 hex floats), LLVM ThinLTO bitcode (`--emit-bc`), or portable ANSI C11 (`7/7` differential parity with LLVM `-O2` including `while`/`while let`, nested lvalues, hygienic macros, and `_Generic` primitive properties), use `al emit-llvm`, `al build-obj --emit-bc`, and `al emit-c`.

## Declarative Pipelines & Multi-Arch CI Matrix (`al.toml`)

Define reproducible build/verify DAGs directly in `al.toml` with optional content-addressed SHA-256 step caching (`cache = true`, `inputs = [...]` sealed in `.al-cache/pipeline/<step>.seal` for `[CACHED]` warm hits in `< 1 ms`, bypassable via `--no-cache`):

```toml
[step.lint]
cmd = "${AL_BIN:-al} lint examples/hello-project/src/lib.al"
cache = true
inputs = ["examples/hello-project/src"]

[step.check]
cmd = "${AL_BIN:-al} check --auto examples/hello-project/src/lib.al"
cache = true
inputs = ["examples/hello-project/src"]

[step.verify]
cmd = "${AL_BIN:-al} verify --auto examples/hello-project/src/lib.al"
depends = ["lint", "check"]
exclusive = true

[pipeline.ci]
steps = ["verify"]
```

```bash
# Plan waves without executing (or pass --json for CI, --no-cache to bypass seals)
al pipeline ci --manifest examples/hello-project/al.toml --dry-run

# Emit the 9-target GitHub Actions execution matrix (or narrow with --target native|cross|wasm|csv)
al ci --emit-matrix
```

The live multi-arch CI matrix executes tests across **macOS ARM64**, **Linux x86-64**, **Linux ARM64**, **Linux 32-bit `i686` (`x86`)**, **Linux `RISC-V 64` & `RVV 1.0`**, and **`wasm32` across Node, Deno, and Bun**.

## Bootstrap & Self-Host Verification Scripts

| Script | Usage | Description |
| --- | --- | --- |
| `seed/bootstrap.sh` | `bash seed/bootstrap.sh build/al` | Reproducible zero-Swift bootstrap from `seed/al_seed.c.gz` (`Stage-1 == Stage-2`) |
| `seed/verify_ddc.sh` | `bash seed/verify_ddc.sh` | 3-Compiler Wheeler Diverse Double-Compiling (`Apple Clang == LLVM Clang == GCC == Stage-2`) |
| `compiler/selfhost_verify.sh` | `bash compiler/selfhost_verify.sh` | Full `al` `compiler/` self-host, RUP proofs, cross-target & ORC LLJIT gate |
| `conformance/run-all.sh` | `bash conformance/run-all.sh` | `al` conformance gate across 21 core wire/protocol modules (zero Swift) |
| `scripts/test_protocol_oracles.sh` | `bash scripts/test_protocol_oracles.sh` | Differential oracle suite (`ScalarCodec` vs C11 `strtod`/`strtof`, RFC 9535 `JSONPath`, RFC 7541 `HPACK`, HTTP/1.1 & `ChunkedCodec` prefix monotonicity, `TOML`, `RFC3339`) |

> **CLI Coverage:** All CLI subcommands, flags, declarative pipelines (`al pipeline`), CI matrix generation (`al ci --emit-matrix`), default `--target all` checking (`--target host` opt-in), multi-arch targets (`arm64`, `arm64-ios`, `arm64-iossim`, `x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`, `x86`/`i686`, `riscv64`, `riscv64-rvv`, `wasm32`, `metal-air`), ThinLTO bitcode emission (`--emit-bc`), multi-arch zero-LLVM TPDE (`--fast`), and translation-validation certification commands (`al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, `al build --cert-tpde`) are implemented in `compiler/driver/`.

See also: [Language Reference](/reference/02-language-reference/) and [Official Style Guide](/style-guide/).
