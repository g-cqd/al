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
| `al new` / `al init` | `al new <name> [--lib\|--bin\|--ui\|--cli\|--wasm]` · `al init [name] [--lib\|--bin\|--ui\|--cli\|--wasm] [--force]` · `al init --list` / `al new --list` | Lists all 5 starter templates (`--list`) or scaffolds a new `al.toml` (with commented `[link]`/`[link.macos]`/`[link.linux]`, plus `[bundle.macos]` for `--ui`) + modern `proven mod` + `spec` + `test` `src/{main,lib}.al` project (`--ui` generates a `BSOTA-57` Apple `.system` `WindowGroup`/`UIStyleEnv`/`AppleButton` starter; `--cli` generates a zero-dep `CommandConfiguration`/`CommandHelp`/`TextSpanSink` CLI starter; `--wasm` generates a 35-line RUP-verified `@export("C")` `wasm32` starter; sanitizes hyphenated names like `my-demo -> proven mod my_demo.main`, passing `format`/`lint`/`verify`/`test`/`run`/`doctor --json` out of the box; refuses to overwrite existing `al.toml` unless `--force`) |
| `al clean` | `al clean` | Removes `build/`, `.al-cache/`, and `dist/` in the current project |
| `al bundle` | `al bundle <--static-lib\|--shared-lib\|--xcframework\|--app\|--tarball\|--wasm> [--sign <id>] [-o dist] [entry.al]` | Packages static/shared C-ABI libraries with auto-generated `.h` + `module.modulemap`, 4-slice Apple `.xcframework` (macOS + iOS + iOS Simulator + `arm64-maccatalyst`), macOS `.app` (supporting `64 KiB` `al.toml`, `16 KiB` `Info.plist`, up to `32` `[bundle.macos]` `Contents/Library/{HelperTools,LaunchDaemons}`, chromeless Apple Liquid Glass / Material Metal apps, entitlements, and `--sign` hardened runtime `codesign`), CLI `.tar.gz`, or native zero-dependency WebAssembly Component Model packages (`--wasm`, up to `8 MiB`, validated by `wasm-tools`) |
| `al release` | `al release [--tarball\|--app\|--static-lib\|--shared-lib\|--xcframework\|--wasm] [-o dist]` | Runs `al lint` -> `al verify` -> `al test` -> `al bundle` from `al.toml` |
| `al doctor` / `al version` / `al --help` | `al doctor [--json]` · `al version [--json]` · `al --version [--json]` · `al --help` | Verifies relocatable `exe-dir`, `stdlib` (`std_ok`), `libLLVM` (`llvm_ok`), linker, SDK, sibling `al-bench`, and active `al.toml` `[link]`/`[link.macos]`/`[link.linux]` manifest validity (`al doctor --json` emits zero-alloc RFC 8259 JSON `{"version","os","arch","llvm_ok","std_ok","link_ok","link_summary","ok"}` and fails closed with exit `1` on invalid `[link]` entries; `al version --json` / `al --version --json` emits `{"version","os","arch"}`; `al --help` documents all starter templates, `-l`/`-L`/`-framework`, `[link]`, & `--json`) |
| `al run` / `al -e` / `al repl` | `al run [--auto] [-l <lib>] [-L <dir>] [-framework <Name>] [--sandbox=strict\|auto\|off] [file.al]` · `al -e "<expr>"` · `al repl` | Compiles and executes `main()` (supporting up to 64 validated `-l`/`-L`/`-framework` linker flags via direct `posix_spawn` argv, portable skip on Linux for `-framework`), single-expression scripts, or PEP-723 `// /// script` files via content-SHA-256 `0700` script cache (`~5 ms` warm hit; `512 MiB` script / `256 MiB` stdin / `8 KiB` key / `16 KiB` env / `256` transitive deps / `32` depth) with strict OS sandboxing, uncapped positional arguments, and a stateful side-effect-safe REPL (`256 KiB`/`1 MiB` buffers) |
| `al test` | `al test [--auto] [--doc] [-l <lib>] [-L <dir>] [-framework <Name>] [--list [--classify] [--json]] [--affected [--since <ref>]] [--emit-matrix] [-j N] [--partition slice\|hash:m/n] [--target <csv\|group>] [--strict-targets] [--filter <pat>] [--sanitize=all\|asan\|ubsan\|tsan] [--timeout <ms>] [--check-leaks] [file_or_dir...]` | Runs `suite`/`test` blocks (`expect`, `require`, `expectTrap`, validated `-l`/`-L`/`-framework` native C/Apple-framework linking, and early `return` guards such as `if Target.os != .macOS { return }` that pass cleanly when no prior `expect` failed), parallel directory execution (`-j 1..64`, up to `128` forwarded flags & `16,384` suites), compiler-exact reverse module-graph pruning (`--affected [--since HEAD~1]`), automatic Target/OS suite classification (`--list --classify [--json]`), 9-target matrix fan-out & CI matrix JSON (`--emit-matrix`), test discovery (`--list [--json]`, `900+` auto-discovered suites & `512`-file / `128`-flag batch buffers), CI sharding (`--partition`), runnable doc tests (`--doc`), and heap leak detection (`--check-leaks`) with `[PASS] / [SKIP (target: ...)] / [FAIL]` reporting (`--strict-targets` fails on skipped cross-targets) |
| `al check` | `al check [--auto] [--target all\|host\|a,b\|<arch>] [--message-format=human\|short\|json\|xcode\|sarif] [--color=auto\|always\|never] [file_or_dir...]` | Defaults to **`--target all`** single-pass TypeChef presence-condition & transitive target-inference checking (`E0419` arch/OS & `E0420` `ptr32`/`ptr64`, including `forRange`/`do-catch`/`defer` traversal), with explicit `--target host` opt-in, CSV `--target a,b`, `al.toml` `[package] targets = [...]`, uncapped positional file arguments, plus multi-error `DiagBag` collection (`512` diagnostics / `64` related spans across all 5 renderers), SARIF 2.1.0 output (`--message-format=sarif`), `1,024`-char / `64`-segment `ImportScanner`, ownership, and effect/policy checks |
| `al verify` | `al verify [--auto] [--deep] [--stats] [--strict-specs] [--timings] [--target all\|host\|a,b\|<arch>] [--cert=ct\|llvm\|asm] [--certify-rup] [--message-format=human\|short\|json\|xcode\|sarif] [file_or_dir...]` | Defaults to **`--target all`** (`--target host` narrows to host-only) with `pub use` re-export & multi-root positional `--auto` discovery (`al verify --auto std/ml/mod.al` → `69` files in `~48 ms`), built-in spec, invariant, protocol-axiom, `effects(f)` effect-polymorphic forwarding, honest SAT/RUP proof accounting (`--stats` prints `T0..T3` breakdown; `--strict-specs` fails closed on unproved `ensures`; `0` user proofs on 0-`ensures` modules + separate `T3(TCB)=ok`; `481` genuine user RUP proofs on `327` compiler files, `SpecMathAlg` (2-var linear diffs, exact widening casts, `if`-fallthrough narrowing, `x*x >= 0`, mod/bitwise bounds, `min`/`max`) + `SpecRelDiff` symbolic affine difference `x - y` + `!A => B` disjunction split, `128`-local `SpecVerifier`, multi-stmt body safety `P1e`/`P4c`, variable & struct-static call-site `requires` `P5d`/`PRF-C4`, `48`-deep `SpecEval`, `256`-iter `SpecSafety`, `16`-param/`24`-field `ProtocolAxioms`, `SimdEquiv` v2 multi-ISA/struct/commutative equiv, `262k`-word `PostRaCtCert`, `512`-witness `GpuFaialWarp`, fail-closed TCB & `512`-node `LemmaDag`), and honest epistemic certification (`--cert=ct` Post-RA ARM64/`x86_64` constant-time, `--cert=llvm` Alive2-style IR TV, `--cert=asm` ARM64 machine-code TV: `CertQfbv` real 64-bit `QF_BV` bit-blaster + Tseitin CNF + RUP certifying `i64` transforms in `0.15 ms`, `CERTIFIED` only on structural identity, exhaustive `i1`/`i8`, or genuine RUP proof, `BOUNDED-CHECKED` otherwise), live `SessionSafetyChecker`, & `GpuFaialWarp` v3 (transitive WarpDRF, 2D `(lx, ly)` image tile injectivity, `ThreadgroupArray`/stack tile capacity bounds, P0 halo-load → `threadgroup_barrier()` → P1 3×3 stencil phase separation, symbolic GCD) |
| `al build` | `al build [-O0\|-O1\|-O2\|-O3\|--release] [--fast] [--cache <dir>] [-l <lib>] [-L <dir>] [-framework <Name>] [--emit=llvm\|c\|obj\|bc\|msl] [--msl-std=3.2] [--target <arch\|arm64-maccatalyst\|wasm32\|wasm32-component\|metal-air>] [--embed-manifest] [--freeze\|--keep-seams] [--auto] [file.al] [-o <out>]` | Direct zero-text `32`-shard bit-exact reproducible parallel `LLVMBuild*` + `ld_prime` native binary build (`313`-file `-O3` self-host `.o` in `3.73 s`, 3-way bootstrap in `18 s`) with incremental caching (`scripts/test_inc_cache_soundness.sh` adversarial soundness & min-of-3 warm-seal check), safe direct-argv `-l`/`-L`/`-framework` (up to 64 entries) & declarative 12-level ancestor `al.toml` `[link]`/`[link.macos]`/`[link.linux]` (`libs`, `lib_dirs`, `frameworks`) native C-library & macOS framework linker passthrough (`DriverLinkArgs`/`DriverLinkManifest`, `.alkey`-hashed, zero shell interpolation, portable Linux skip for `-framework`), zero-LLVM TPDE `--fast` builds (native ARM64, `wasm32` `0.22 ms` with `256` CFG blocks / `2,048` vregs / `128` fns, `wasm32-component` `0.23 ms`), and unified artifact emission (`--emit=obj` cross-target objects incl. `arm64-maccatalyst`, `--emit=bc` ThinLTO bitcode, `--emit=llvm` textual LLVM IR with `"target-cpu"` + lossless hex floats, `--emit=c` portable ANSI C11 seed, `--emit=msl [--msl-std=3.2]` canonical Metal 4 / MSL 4.0 shaders verified via `xcrun metal -std=metal4.0 -Werror` with `static_assert` layout parity and fail-closed `float3`/`half3`/`Simd3` uniform ban) |
| `al resolve` | `al resolve [--auto] <file.al>` | Prints the resolved transitive module import graph |

## Formatting, Linting, Documentation & Auditing

| Command | Usage | Description |
| --- | --- | --- |
| `al format` / `al style` | `al format [-i\|--in-place\|--check] <file_or_dir>...` | Byte-for-byte idempotent `al` formatter across all syntax (`256`-stmt `FormatSemi`, `while`, `while let`, multi-clause `guard`/`if`, `Str`/`Span<u8>`/`String` `switch`, `extern "C"`, `@trustedBoundary`, typed raw enums, `spec` properties, `Simd*`), driven by `[format]`/`[lint]` in `al.toml` |
| `al lint` | `al lint [--auto] <file_or_dir...>` | Native recursive directory discovery + uncapped positional file arguments + all 14 active default lint rules (`ruleMask = 16383`, `W0001`–`W0214`: 500-line ceiling, redundant total, params, function body length, CC, `lowerCamelCase`, redundant casts, `W0128` redundant protocol `@derive`, `W0206` redundant inline DIT, `W0207` compiler seed safety, `W0211` inline budget explosion, `W0212` prefer computed property, `W0213` write-only private field, `W0214` insecure PRNG in crypto/constant-time context) |
| `al inspect` | `al inspect <map\|show\|context\|search\|expand [--hir]\|deadcode\|clones\|leaks> [--auto] <file_or_dir>` | Unified codebase & symbol inspection (`map --sig --deps`, `show --callers`, proof-aware token-budgeted `context --budget-tokens N`, AST `search --query`, macro `expand` and typed HIR `expand --hir`, `deadcode`, `clones`, static `leaks`) |
| `al doc` | `al doc [--auto] [--check\|--verify\|--sync\|--sync-check\|--symbols] <file_or_dir> [-o <out.md>]` | Extracts public API docs (`--check`/`--symbols`, up to `16,384` symbols), verifies fenced/HTML `al` code blocks (`--verify`, `4 MB` files / `1,024` snippets/file / `64`-deep walk, with bijective per-file `ExprSugarSynth.expandSourceSeeded` closure/lambda seeding across multi-module doctests and parallel multi-core macOS ARM64 & Linux x86-64 CI verification via `scripts/verify_docs_std.sh` with 0 exclusions on Darwin ARM64), and syncs `<!-- al:snippet ... -->` blocks (`--sync`, `--sync-check`) |
| `al export-cert` | `al export-cert <out.alcert>` | Exports a self-verified binary `.alcert` proof container checkable independently by the 402-LOC C11 verifier `tools/al_cert_check.c` |
| `al mutate-scan` | `al mutate-scan <file_or_dir>` | Runs single-build `MutatorKernel` mutant schemata & `spec` mutation testing |
| `al quality` | `al quality [--format=human\|json\|sarif] [--strict] [--islands] <file_or_dir>...` | Runs unified Lint (incl. correctness lints `W0215`–`W0221` & `FABI` doc-param sync) + `ConcurrencyKernel` (`E0310`–`W0314`) + cross-file `DeadCodeKernel` (`--islands` entry-point-only whole-program dead-island reachability: `32k` nodes / `262k` edges, `350` compiler files in `134 ms`) + Type-2 `CloneKernel` & SourcererCC Type-3 `CloneStructuralKernel` (`@target` `pub`/`fun` sibling & `// al:allow clones -- <reason>` exempt) + path-sensitive `ObligationKernel` (`CWE-226` secret-wipe / `CWE-415` `defer`+free double-free / heap / FD / lock receiver leaks) in `~17 ms` with human, RFC 8259 JSON, & SARIF 2.1.0 outputs (`--strict` exits `1` on findings) |
| `al audit` | `al audit [--auto] [--strict-ct] [--export-smt] [--boundaries [--json] [--binary <exe>]] [--caps al.toml] <file_or_dir>` | Runs security, constant-time, FFI/trust-boundary + post-link binary symbol (`--binary`), and `al.toml` `[capabilities]`/`ffi_symbols` audits |
| `al ffi` | `al ffi <bindgen [--c-header\|--cmake=thinlto\|static\|shared\|--swift\|--python\|--wit\|--js] \| import-c <header.h>> <file> [-o <out>]` | Generates C11 headers (`--c-header` emitting deduplicated `typedef struct` layouts including single-line structs, `*T`/`Span<T>` fields, and native ARM64 AAPCS64 HFA + x86-64 SysV float-struct C11 returns), CMake targets, Swift 6 / Python `ctypes` wrappers, WIT Component Model interfaces (`--wit`), or JS/WASI host glue (`--js`), and imports C headers into typed `extern "C" { ... }` bindings |
| `al profile` | `al profile [--prove\|--static] [--asm] [--json] [--auto] <file\|bin>` | Reports DiffGraph/Octagon proof discharge (`--prove`), static cost (`--static`), and post-compile silicon `brk`/`udiv`/SIMD telemetry (`--asm --json`) |
| `al guide` | `al guide [agent\|overview\|prove\|perf\|ffi\|caps\|list]` | Prints concise offline guides — including **`al guide agent`** (`< 1,500` tokens dense LLM/agent cheat sheet covering grammar, ownership, effects, targets, and CLI) |
| `al fix` | `al fix [--migrate-props\|--suggest-specs\|--dry-run] [--auto] <file_or_dir>` | Applies structured compiler/linter machine-applicable fix-its (`DiagBag` edits) safely in-place or via `--dry-run` |
| `al coverage` | `al coverage [--auto] <file_or_dir>` | Reports function, spec, and test coverage across modules |
| `al obligations` | `al obligations [--auto] <file_or_dir>` | Inventories `requires`, `ensures`, `invariant`, and `axiom` formal obligations |
| `al sarif` | `al sarif [--auto] <file_or_dir> [-o <out.sarif>]` | Emits SARIF 2.1.0 static analysis diagnostics |
| `al mutate` | `al mutate [--auto] <file.al>` | Runs mutation testing against your `suite`/`test` coverage |
| `al pkg` | `al pkg <init\|check\|build\|tree\|sbom> [path]` | Package manifest (`al.toml`, including `[package] targets = [...]`), dependency tree, build, and SBOM workflows |
| `al pipeline` | `al pipeline [name] [--manifest al.toml] [--dry-run] [--json] [--no-cache] [--affected [--since <ref>]]` | Executes declarative `[pipeline.*]` / `[step.*]` DAGs from `al.toml` (`depends`, `exclusive`, `targets`, Mokhov pure content-SHA-256 step caching via `cache = true` & `inputs = [...]` with `stat-index.bin` `< 5 ms` warm hits & 100% CI checkout portability, plus `--affected` input pruning) validated by Tarjan SCC & Kahn topological sort |
| `al ci` | `al ci <plan [--format ci-plan-v1] [--affected] [--since <ref>] \| --emit-matrix [--target <all\|native\|cross\|wasm\|csv>]>` | Emits the language-neutral **`ci-plan/v1`** JSON DAG plan (full Wave 61–65 parity with `.github/workflows/ci.yml` for `g-cqd/ci@v0.2.0` — Wave 0 fast Linux gating Wave 1 macOS/Linux ARM64/cross/WASM artifact reuse) or GitHub Actions `fromJSON(...)` 9-target matrix JSON |
| `al hooks` | `al hooks install [--dry-run] [--git-dir .git]` | Idempotently installs an executable (`0755`) local git `pre-commit` hook running `al lint` + `al test --affected --since HEAD` |
| `al dev` | `al dev [--hot [--once] \| --freeze \| --keep-seams] [-o <lib>] <file.al>` | Fast single-pass TPDE runner and first-class **`seam mod` live hot-reload** (`--hot` watching edits with `@seamState` schema hashing & `@migrate(V1 -> V2)` transforms, `--freeze` 0-cycle release direct-call collapse, and `--keep-seams` opt-in signed production DSU) |
| `al ctl` | `al ctl swap <manifest\|socket> <patch.dylib> --sig <bundle.alcert> [--pubkey <key32>] [--entry <sym>]` | Production Dynamic Software Updating (DSU) control plane: verifies Ed25519 `.alcert` bundle signatures (`AlCertBundle`) and `TpdeSeam` behavioral subtyping fail-closed before atomically hot-swapping `--keep-seams` patches |
| `al bench` | `al bench <file.al>` | Runs `al` microbenchmarks (using zero-vtable `inout some TextOutputStream` formatting across `std/bench/` with `0`-alloc `TextSpanSink` and owned `String` parity) |
| `al bench-suite` | `al bench-suite` | Runs the built-in compiler and stdlib benchmark suite |
| `al lsp` | `al lsp` | Starts the built-in **LSP 2.0** (3.17 stdio) server (`1 MB` JSON-RPC body, `65k` tokens, `131k` AST/extra, `512` symbols, `64 KiB` responses) with exact UTF-16 code-unit positions (including non-BMP emoji), `DiagBag` multi-diagnostics, quick-fix code actions, and span-free `H_iface`/`H_body` early-cutoff caching |

## Shipped Flags

| Flag | Applies To | Description |
| --- | --- | --- |
| `--auto` | Most commands | Automatically resolves and loads transitive `use` module dependencies, including out-of-tree `std/...` lookup via `$AL_STD_DIR` (`/<rest>.al`, `/<rest>/mod.al`, `/std/<rest>.al`) and `$HOME/.local/share/al/std` (`b9a6bbd5`) |
| `-o <path>` | `build`, `build-obj`, `emit-llvm`, `emit-c`, `doc`, `sarif` | Sets output file path |
| `-O0`, `-O1`, `-O2`, `-O3` | `build`, `build-obj` | Selects LLVM New Pass Manager optimization level |
| `--target <arch\|host\|a,b\|group\|all>` | `build`, `build-obj`, `check`, `verify`, `test`, `ci` | Selects target architecture (`arm64`, `arm64-v86`/`apple-m2`, `arm64-ios`, `arm64-iossim`, `arm64-maccatalyst`, `x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`, `x86`/`i686`, `riscv64`, `riscv64-rvv`, `wasm32`, `metal-air`), host-only opt-in (`--target host`), CSV multi-target sets (`--target arm64,x86_64,wasm32`), matrix groups (`all`, `native`, `cross`, `wasm`), or `--target all` (default for `al check` and `al verify`) for single-pass TypeChef presence-condition & transitive `E0419`/`E0420` checking |
| `--emit-matrix` | `ci`, `test` | Emits GitHub Actions `fromJSON(...)` JSON matrix rows from the 9-target `al_matrix` catalog (`--target <all\|native\|cross\|wasm\|csv>`) |
| `--no-cache` | `pipeline` | Bypasses content-addressed SHA-256 step seals (`.al-cache/pipeline/<step>.seal`) and forces re-execution of cached `[step.*]` tasks |
| `--emit-bc` | `build-obj` | Emits LLVM bitcode (`.bc`) for cross-language C++↔`al` ThinLTO inlining |
| `--cache <dir>` | `build`, `build-obj`, `check`, `verify`, `test` | Sets incremental compilation/object cache directory |
| `--certify-rup` | `verify` | Checks machine-verifiable RUP UNSAT proof certificates |
| `--cert-ct` | `build`, `build-obj` | Runs post-RA machine-code constant-time certification (`post_ra_ct.al`) after codegen on both ARM64 (`PSTATE.DIT` + `CSDB` + `0` DMP spills) and `x86_64` (`LFENCE` + `0` secret branches/divs), certifying all 6 exported PQC CT entrypoints including `AEGIS256.sealBlock32Reg`/`openBlock32Reg` |
| `--cert-llvm` | `build` | Runs RUP-certified pre/post-opt LLVM IR translation validation during compilation |
| `--cert-tpde` | `build` | Zero-LLVM TCB certified build through the single-pass TPDE backend |
| `--embed-manifest` | `build`, `build-obj` | Embeds a fixed 352-byte FIPS-SHA256 `SafetyManifest` binary header (`AlCertBundle`, zero symbol strings) verifying policy, target mask, and proof receipts |
| `--freeze`, `--hot`, `--keep-seams` | `build`, `dev` | Controls `seam mod` lowering: `--freeze` (release default, 0-cycle direct calls), `--hot` (live dev hot-reload with `@migrate`), or `--keep-seams` (production DSU requiring signed `al ctl swap`) |
| `--split-secrets-dmp` | `build`, `build-obj` | Enables Apple Silicon M1–M4 DMP secret-store splitting |
| `--shared` | `build` | Links a dynamic shared library (Mach-O `.dylib` on macOS, ELF `.so` on Linux) for C/FFI consumers |
| `--emit-header <out.h>` | `build`, `build-obj` | Emits a C11 header declaring all `@export("C")` entry points alongside the compiled artifact |
| `--sandbox=strict\|auto\|off\|loopback` | `build`, `run`, `test`, `verify`, `check` | Confines compilation and test execution under OS-enforced sandboxing (macOS Seatbelt SBPL with exact `(literal ...)` temp scoping & CSPRNG isolated tmpdir / Linux Landlock LSM + expanded seccomp-bpf blocking `io_uring_setup`, `userfaultfd`, `process_vm_*`, `open_by_handle_at`) |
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
| `--lib`, `--bin`, `--ui`, `--cli`, `--wasm`, `--list`, `--force` | `new`, `init` | Lists templates (`--list`) or scaffolds a library, binary, Apple-native `.system` declarative UI app, zero-dep CLI, or `wasm32` module project (`--force` allows overwriting existing `al.toml`) |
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
| `arm64-v86` / `apple-m2` | ARMv8.6-A Mach-O / ELF (`+i8mm,+bf16,+fhm,+sha3,+rdm`) | Apple M2+ / ARMv8.6-A zero-`bl` in-loop AI/matrix/crypto/DSP codegen |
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
| `metal-air` / `air64` | Metal AIR 2.6 IR | Apple GPU compute shader emission via `std/compiler/metal_emit.al` (alongside native 120 Hz ProMotion Metal UI shaders with `1px` specular glass rim, synchronous live window resize, TrueType `F2Dot14` 2×2 composite glyphs + dual-slot `SF Pro`/`SF Mono` `FontAtlas(2048, 2048)` + `FontDraw.drawBytesWrapped`, Retina `R8` + multicolor/hierarchical `RGBA8` `SFSymbolDraw`, and `examples/ui_glass_showcase.al`) |

For textual LLVM IR (with `"target-cpu"` and lossless IEEE-754 hex floats), LLVM ThinLTO bitcode (`--emit=bc`), object files (`--emit=obj`), or portable strict ISO C11 (zero `-fwrapv`, `al-smith` 4-way + EMI parity with LLVM `-O0`/`-O3` and TPDE-Wasm32, including `while`/`while let`, nested lvalues, hygienic macros, and `_Generic` primitive properties), use `al build --emit=llvm`, `al build --emit=bc`, `al build --emit=obj`, and `al build --emit=c`. The compiler's canonical typed mid-end pipeline lowers `Source -> AST -> Typed HIR -> SemIR v2` (`HirToSemIr` + typed Batch-B `HirDerive` + Batch-C `HirDesugar` inspectable via `al inspect expand --hir`), runs TV-certified acyclic e-graph optimization (`AegraphOpt`, 18/18 RUP+BV rules with CT firewall + Alive2 SMT refinement TV) and unified ownership/effect verification (`SemOwnCheck` + `CallGraph` SCC), and targets 4 thin backends (`SemTpdeEmit` [live ARM64 Mach-O, x86-64/RV64 ELF64, Wasm32], `SemToLlvm` with provenance-gated `nsw`/`nuw`, `SemC11Emit`, and the `SemIrEval` reference interpreter) verified at 8-way bit-identical parity.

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
| `scripts/test_al_smith_diff.sh` | `bash scripts/test_al_smith_diff.sh --seeds 50 --emi` | 4-way + EMI differential oracle (`LLVM-O0 == LLVM-O3 == ISO-C11 (zero -fwrapv) == TPDE-Wasm32`) |
| `scripts/test_parser_hir_fuzz.sh` | `bash scripts/test_parser_hir_fuzz.sh --seeds 1000` | ASan+UBSan grammar & byte-mutation fuzzer (`tools/al_parse_fuzz.al`: `1,000/1,000` PASS across `lexTokenize` -> `AstModParser` -> `AstToHir` -> `HirVerifier` in `< 2.5 s`, `0` crashes/OOBs/leaks) |
| `scripts/test_semir_fuzzgen.sh` | `bash scripts/test_semir_fuzzgen.sh --seeds 100` | Cranelift fuzzgen-style 4-way mid-end differential oracle verifying `SemIrVerifier` + `SemIrEval == AegraphOpt == SemC11Emit == SemToLlvm == SemTpdeEmit/Wasm32` (`100/100` PASS in `~2.4 s`) |
| `scripts/check_compiler_test_coverage.py` | `python3 scripts/check_compiler_test_coverage.py --check-p0 --max-untested 0` | Enforces permanent **`100.0%` (`355/355`)** direct-test coverage across all compiler modules (`0` untested files, `12/12` P0 structural files directly tested) |
| `tools/al_leanchk.al` | `al build --auto -O3 tools/al_leanchk.al -o al-leanchk` | Standalone streaming native Lean 4.34 CIC proof checker over `std/formal/lean4/*` (12 `proven mod` files `<= 499L`, `no_recursion`, `0` GC, `40`-bit `1.1T`-node arena slabs, 64 B SIMD NDJSON, `16,384`-slot DAG memo, `--compare` cone verifier; `con-leche` Arena `116/116` `good/` `0` false rejections & `66/66` `bad/` `100.0%` sound, `Init.Prelude` 2,059 decls in `676 ms` / `9.06 MiB` RSS, `grind-ring-5` 2,432 decls `ACCEPT`, 5,000-decl stream `35,112 decls/s`) |
| `scripts/test_devtools_e2e.sh` | `AL_BIN=build/al bash scripts/test_devtools_e2e.sh` | Runs all 126 parallel DevTools, Post-RA CT, CLI scaffolding, Lean 4.34 CIC kernel, Beyond-SOTA UI Suite, Metal 4 / MSL 4.0 / `GpuFaialWarp` v3, & `100%` per-file `602/602` `std/` executable-doc gates (including zero legacy UI alias, repo-wide zero `Bytes.equals(`, & `std/ui/dsl/app.al` `< 500 ms` compile-speed ratchets; full `15/15` `scripts/gate.sh` in `~7m50s` with fail-closed `errexit` subshell isolation, `293/293` soundness, `17/17` CT + `18/18` CT adversarial, `9/9` waves E2E, & `300+` cert-corrupt fuzz mutants) |

> **CLI Coverage:** All CLI subcommands (`al build --emit=*`, `al verify --cert=*`, `al inspect *`, `al ffi *`, `al lint` with `ruleMask = 16383` / `W0001`–`W0214`, `al run` / `al -e` / `al repl` with `0700` script cache & PEP-723 metadata, `al pipeline`, `al ci --emit-matrix`, default `--target all` checking with `--target host` opt-in, multi-arch targets including `wasm32-component` and `metal-air`, and zero-LLVM TPDE `--fast`) are implemented in `compiler/driver/`.

See also: [Language Reference](/reference/02-language-reference/) and [Official Style Guide](/style-guide/).
