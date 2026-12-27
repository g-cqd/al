# 4p-bSOTA-37: Script-Friendly `al` — Tackling Python, R, NumPy & Bash Use Cases in a Compiled, Verified Language

- **Status:** Rev 1 (`single-reviewer — peer review pending`)
- **Commit Baseline:** `HEAD = 76a53f3f` (`al 0.52.0`, Waves 54–55 shipped, 16/16 CI green)
- **Hardware / OS:** Apple M2 Pro (`arm64`, 16 GiB RAM), macOS 27.2.0 (`Darwin 27.2.0`), load average `6.58 / 3.36 / 3.22`, Python `3.14.9`, GNU Bash `5.3.20`
- **Standing Constraints Honored:** 20 hard keywords (0 new hard keywords), `mutating fun`/`mutating subscript` + `var`/`inout`/`&` mutation model, strictly **3 core buffer primitives** (`Span<T>`, `OutputSpan<T>`, stack-first `Array<T>`), zero alias sprawl, zero legacy retrocompat, `<= 500` LOC/file, `CC <= 12`, C11-seed-safe inside `compiler/`, crystal-clear human & AI legibility.

---

## Executive Summary

`al` already beats `python3` by **34×** on compiled numeric loops (`3.20 ms` vs `109.33 ms` on 1M `f64` sum-of-squares) and beats `bash` by **4.8×** on native startup (`2.21 ms` vs `10.71 ms`). Yet live empirical testing of `al`'s scripting and data-science surface exposes **two structural chasms**:

1. **Scripting Runtime Chasm:** `al script.al` (`24.58 ms`) and `al -e` (`24.40 ms`) re-JIT from scratch on every run via a double subprocess spawn, **silently drop all CLI arguments**, **silently truncate `-e` past 8 KiB**, **break on top-level `fun`/`struct`**, **default to unverified `mod` instead of `proven mod`**, and ship a **stateless REPL** where `let x = 42` vanishes on the next line.
2. **Stdlib Ergonomics Chasm (Bash / Python / NumPy / R):** `examples/scripts/repo_audit.al:18-29` needs **5 lines of raw `as u64` pointer casting** and hardcoded `/usr/bin/git` just to run one command; `std/math/` has only `f32` transcendentals (zero `f64` `exp`/`ln`/`sin`/`cos`, zero strided ND views, zero BLAS `gemm`/LU/OLS); `std/bench/stats.al` hides R-7 quantiles and bootstrap CIs behind a 4,096-sample cap inside `std/bench/`; and `std/encoding/csv.al` exposes only byte-level field scanning with no Arrow-aligned columnar `Table` or plotting.

By reusing `al`'s existing content-addressed SHA-256 cache (`al_pipeline_cache.al`), TPDE `--fast` backend, `Array<T>`/`Span<T>`/`Simd8<f32>`/`Simd2<f64>` primitives, `BenchStats`, and `SVG`/terminal chart infrastructure — adding **zero new allocator types** and **zero new hard keywords** — `al` can deliver **warm script startups `2.3×` faster than `bash` and `3.2×` faster than `python3` (`~4.6 ms`)** with native SIMD NumPy/R performance and compile-time `proven mod` safety.

### Target Trajectory

| Metric / Capability | Live Baseline (`76a53f3f`) | Target (Waves 57–60) | Acceptance Gate |
|---|---|---|---|
| Warm `al script.al` startup (`hello`) | `24.58 ms` (cold ORC JIT every run) | **`<= 5.0 ms`** (`~2.4 ms` SHA-256 + `2.2 ms` `execve`) | Faster than `bash` (`10.71 ms`) & `python3` (`14.89 ms`) |
| 1M `f64` compute (`al script.al` warm) | `32.20 ms` (ORC JIT) / `109.33 ms` (Python) | **`<= 4.0 ms`** (`>= 25×` faster than Python) | Native `-O2`/`-O3` cached script binary |
| `al script.al arg1 arg2` argument passing | **BROKEN** (`argv` silently dropped) | **100% native `execve` `argv` + `stdin`** | E2E `Env.args()` + stdin pipe test |
| `al repl` session persistence | **BROKEN** (line 2 `E0301` unbound) | **Persistent decls + vars + auto-print** | Multi-line stateful REPL + `:save` test |
| Subprocess pipeline boilerplate (`git \| tr`) | 10 lines + `as u64` + hardcoded `/usr/bin/*` | **1–2 lines**, zero `as u64`, `$PATH` safe | `Command.new("git").args(...).pipe(...)` |
| NumPy-class numeric stack (`f64` + ND + BLAS) | `f32`-only `FloatMath`; 0 `NdSpan`/`gemm` | **`NdSpan<T>` (0 alloc) + `Math64` + `LinAlg` + `Random`** | SIMD `gemm`/LU/OLS parity vs NumPy |
| R/Polars tabular & visual analytics | Byte-level `CSV`; `BenchStats` cap `4096` | **Arrow-layout `Table` + `Stats` + `Plot` (TTY+SVG)** | 1M-row CSV filter/groupBy/summarize + SVG |

---

## Pass 1 — Empirical Zero-Assumption Baseline & Primary SOTA Literature Survey

### 1.1 Live Empirical Benchmarks (`N = 15`, Apple M2 Pro, `HEAD = 76a53f3f`)

Measured in an isolated `/tmp` directory on installed `~/.local/bin/al` (`al 0.52.0`):

| Workload | Median | IQR | Min | Max | Ratio vs `python3` |
|---|---:|---:|---:|---:|---:|
| `al` compiled native binary (`hello`) | **`2.21 ms`** | `0.12 ms` | `2.02 ms` | `2.44 ms` | **`6.74×` faster** |
| `al build --cache` (warm no-op seal hit) | **`2.40 ms`** | `0.09 ms` | `2.26 ms` | `2.58 ms` | `6.20×` faster |
| `al build --fast --target wasm32` (TPDE) | **`2.58 ms`** | `0.14 ms` | `2.44 ms` | `3.22 ms` | `5.77×` faster |
| `bash -c 'echo ok'` | `10.71 ms` | `1.12 ms` | `9.95 ms` | `11.90 ms` | `1.39×` faster |
| `python3 -c 'print("ok")'` | `14.89 ms` | `1.07 ms` | `14.39 ms` | `17.10 ms` | `1.00×` |
| `al run --auto hello_main.al` (ORC JIT) | `23.34 ms` | `0.97 ms` | `22.47 ms` | `25.32 ms` | `0.64×` (slower) |
| `al -e 'IO.println("ok")'` | `24.40 ms` | `1.00 ms` | `24.01 ms` | `26.28 ms` | `0.61×` (slower) |
| `al script.al` (no `main`, double-spawn) | `24.58 ms` | `0.77 ms` | `24.01 ms` | `25.67 ms` | `0.61×` (slower) |
| `al build --fast` (TPDE ARM64 + `ld`) | `43.11 ms` | `2.80 ms` | `40.23 ms` | `45.20 ms` | — (linker dominates) |
| `python3` 1M `f64` sum-of-squares | `109.33 ms` | `6.91 ms` | `101.97 ms` | `115.96 ms` | `1.00×` |
| `al run --auto` 1M `f64` (cold ORC JIT) | **`32.20 ms`** | `0.84 ms` | `30.95 ms` | `33.78 ms` | **`3.40×` faster** |
| `al -O3` native binary 1M `f64` | **`3.20 ms`** | `0.31 ms` | `2.89 ms` | `3.51 ms` | **`34.17×` faster** |

**Key empirical takeaway:** On warm cached execution, `al`'s seal check (`2.40 ms`) + native binary execution (`2.21 ms`) sums to **`~4.61 ms`** — strictly faster than `bash` (`10.71 ms`) and `python3` (`14.89 ms`) — while beating Python by **`34×`** on raw numerical loops. Today, `al script.al` throws away that advantage by re-compiling into `/tmp` via ORC LLJIT on every single invocation.

### 1.2 Forensic Codebase Audit & Live Friction Probes (`HEAD = 76a53f3f`)

Live probes executed against `~/.local/bin/al`:

| # | Live Probe | Observed Behavior (`76a53f3f`) | Root Cause (`file:line`) |
|---|---|---|---|
| 1 | `al -e '6 * 7'` | `rc=0`, **empty stdout** | `al_script.al:155` wraps body blindly into `main() -> i32 { 6 * 7; 0 }` without printing bare expression results |
| 2 | `al -e 'fun sq(_ x: i64) -> i64 { x * x }\nIO.println("\(sq(7))")'` | **`rc=3` parse error** at `/tmp/al_script_...:4:5` | `al_script.al:126-143` only hoists `use ` lines; top-level `fun`/`struct`/`enum` get indented inside `main()` + `+3` line drift |
| 3 | `al script.al arg1 arg2` | `arg1`, `arg2` **silently dropped** | `al_script.al:178-184` (`execViaSelfRun`) passes only `["al", "run", "--auto", path, 0]` AND `al_llvm.al:315` calls JIT entry with 0 args |
| 4 | `al repl` (`let x: i64 = 42` then `IO.println("\(x)")`) | Line 2 fails **`E0301` unbound** at line 1 `mod _al_script` | `al_script.al:234-255` spawns an isolated subprocess per line with zero accumulated state |
| 5 | `al -e` with `9.1 KB` source | `rc=0`, **silent truncation & empty stdout** | `al_script.al:189` clamps `lim <= 8192` silently (`al_script.al:210` caps scripts at 131 KiB) |
| 6 | `al -e 'let x: i64 = "bad"'` | **`rc=0` silent coercion** | `al_script.al:155` wraps as plain `mod _al_script` instead of `proven mod` (bypassing `t858`'s type-safety guard!) |
| 7 | `examples/scripts/repo_audit.al:18-29` | 5 lines of `as u64` + hardcoded `/usr/bin/git` | `std/process/process.al:54` takes raw `Span<u64>` C-pointers + absolute executable path; `ProcessPipeline` only has `pipe2` |

**Hidden Existing Assets & Fragmentation in `std/` (`76a53f3f`):**
- **Statistics trapped in `std/bench/`:** `std/bench/stats.al` (`354`L) and `std/bench/stats_compare.al` (`144`L) already implement R-7 quantiles, mean, Bessel stddev, MAD, IQR, Tukey outliers, and paired bootstrap 95%/99% CIs — but are locked inside `std/bench/` with a hardcoded `maxSamples = 4096` cap (`stats.al:82`) and redundant `count:` param.
- **Duplicate PRNGs (3 copies, 0 canonical module):** `SplitMix64` is duplicated in `std/testing/property.al:22`, `std/bench/stats.al:89`, and `std/testing/simulator.al:112`, with zero continuous probability distributions (`normal`, `uniform`, `exponential`) or `shuffle`/`sample`.
- **Duplicate Globs (2 modules):** `std/io/path.al:235` (`Glob`, `*`/`?` only) duplicates `std/text/glob.al:14` (`GlobMatcher`, full `**`/`[a-z]`/`{a,b}`), and both still require redundant `patLen:`/`textLen:` params.
- **Incomplete File/IO/HTTP one-liners:** `std/io/file.al` has `readText`/`writeText`/`exists` (`191–229`) but lacks `listDir`, `walk`, `glob`, `mkdirAll`, `remove`, `copy`, `rename`, `isDirectory`; `std/io/stdio.al` lacks `IO.readLine()`, `IO.readAllStdin()`, and `Env.get/cwd/args`; `std/http/client.al` exposes only low-level `getHTTP09` / `requestHTTP1` (no `HTTP.getText(url)`).
- **Zero `f64` transcendentals, ND arrays, linear algebra, or tabular frames:** `std/math/float_math.al` is `f32`-only (`sqrt`/`exp`/`sin`/`cos`/`atan2`/`ln`/`pow`); `std/encoding/csv.al` is a low-level single-field scanner (`CSV.nextField`) with no columnar table loader.

### 1.3 Primary External Scientific Literature & Frontier SOTA Matrix (Fetched Live)

| System / Paper | Primary Source (Tier) | Core Mechanism Extracted | Transferability to `al` |
|---|---|---|---|
| **PEP 723** (Lev, 2024) | `peps.python.org/pep-0723/` (Tier 1) | Comment-block TOML (`# /// script ... # ///`) inside single-file scripts; explicitly rejects inferring deps from imports (supply-chain squatting hazard) and multi-line string literals (escaping clash) | **Direct transfer** using `// /// script ... // ///` parsed by existing `std/encoding/toml.al` |
| **Astral `uv run`** (2024–2026) | `docs.astral.sh/uv/guides/scripts/` (Tier 2) | Content-addressed on-demand script envs, `uv run -` stdin scripts, adjacent `.lock` files, `exclude-newer` reproducibility timestamps, `--no-project` isolation | **Direct transfer** — `al` caches native binaries (`~4.6 ms` warm) without virtualenvs! |
| **Rust RFC 3502 (`cargo-script`)** (Page, 2023–2025) | `rust-lang.github.io/rfcs/3502-cargo-script.html` (Tier 1) | Single-file packages accepted by ALL toolchain commands (`test`, `check`, `verify`), portable single-arg `#!/usr/bin/env cargo` (avoiding non-portable `env -S`), quiet stderr when piped, diagnostics mapped to original file (never temp files), ignore untrusted CWD config | **Direct transfer** — solves temp-file line drift, portable `#!`, and untrusted-CWD security |
| **Julia** (Bezanson, Edelman, Karpinski, Shah, *SIAM Review* 2017) | `arxiv.org/abs/1411.1607` (Tier 1) | Solves the "two-language problem" (prototyping in Python/R + rewriting in C) via specialization + generic abstraction; key lesson: **TTFX (Time-To-First-Execution)** killed script adoption until precompilation/caching arrived | **Validates `al`'s edge:** `al`'s AOT+cache (`4.6 ms`) + TPDE avoids Julia's multi-second JIT TTFX |
| **NumPy** (Harris et al., *Nature* 585, 2020 + Broadcasting Spec) | `arxiv.org/abs/2006.10256`, `numpy.org/.../basics.broadcasting.html` (Tier 1) | Contiguous typed memory + `(shape, strides)` zero-copy views (`transpose`/`slice` = O(1) metadata), right-aligned broadcasting (compat iff `d1 == d2` or `1`); **explicit warning** in NumPy manual: giant 3D broadcast temporaries waste RAM vs fused loops | **Direct transfer** as zero-alloc `NdSpan<T>` view + fused SIMD kernels (no hidden broadcast temp arrays!) |
| **Apache Arrow Columnar Format v1.5** | `arrow.apache.org/docs/format/Columnar.html` (Tier 1) | 64-byte SIMD-aligned contiguous primitive buffers + LSB validity bitmap (elided when `nullCount == 0`) + UmbraDB `Utf8View` (12B inline prefix + buffer offset) for O(1) scan/SIMD/zero-copy | **Direct transfer** directly onto `Array<f64>`/`Array<i64>`/`Array<u8>` + validity bitmap (**0 new allocators!**) |
| **Polars Expressions & Contexts** | `docs.polars.io/.../expressions-and-contexts/` (Tier 2) | 4 orthogonal contexts (`select`, `with_columns`, `filter`, `group_by`+`agg`) + lazy expression fusion + parallel column execution | **Adapt:** static/typed eager+fused columnar verbs on `Table` with zero dynamic-typing traps |
| **R Tidyverse** (Wickham et al., *JOSS* 2019; *Tidy Data* JSS 2014) | `tidyverse.tidyverse.org/articles/paper.html` (Tier 1) | Human-centered grammar of data (`filter`, `select`, `mutate`, `group_by`, `summarize`, `join`), tidy data invariant (1 col = 1 var, 1 row = 1 obs), Grammar of Graphics (`ggplot2`) | **Direct transfer** for legible English verb names and `Table`/`Plot` API ergonomics |
| **Nushell** & **Bun Shell (`Bun.$`)** & **Oil Shell** | `nushell.sh/book/thinking_in_nu.html`, `bun.sh/docs/runtime/shell`, `oilshell.org/blog/2021/01/why-a-new-shell.html` (Tier 2) | Static 2-stage parse-then-eval (Nushell), immutable-by-default & scoped `cwd`/`env` (safe parallel `par-each`), zero-`/bin/sh` injection-proof interpolation (Bun `$`), explicit warning on **argument injection** (`--upload-pack=...`), Unix shell = concurrent processes + filesystems | **Direct transfer:** typed zero-shell `Command` pipelines + scoped `cwd`/`env` + `--` arg-injection hygiene |

---

## Pass 2 — Adversarial Self-Critique & Architectural Widening (`SCR-C1`..`SCR-C10`)

Attacking Pass 1 ruthlessly exposes **10 concrete blind spots** that naive "just add Python/R/Bash wrappers" designs would hit:

### Amdahl's Law Reality Check on Script Startup
For a typical 50-line DevOps/data script run repeatedly in a loop or CI step:
- `al build --fast` (TPDE ARM64 + `ld`) takes **`43.11 ms`** (95% spent in system `ld` + `codesign`!), whereas warm `al build --cache` + `execve` takes **`2.40 + 2.21 = 4.61 ms`**.
- Therefore, **making TPDE faster does NOT make warm scripts faster than `bash` (`10.71 ms`) — content-addressed native binary caching with direct `execve` DOES (`9.3×` faster than TPDE+ld, `5.3×` faster than current ORC LLJIT)!**
- Meanwhile, on cold first runs of tiny scripts (`al -e`), in-process `TpdeArm64` `MAP_JIT` (zero `ld`, zero `dlopen(libLLVM)`) cuts cold latency from `24.4 ms` → `< 4 ms` (`6×` faster), while `-O2` cached binaries serve repeated scripts and heavy NumPy/R compute!

### Tracked Blind Spots (`SCR-C1` through `SCR-C10`)

| ID | Severity | Evidence (`file:line` / Reproducer) | Failure Mode if Unaddressed |
|---|---|---|---|
| **SCR-C1** | **P0** | `al_script.al:178-184`, `al_llvm.al:315` | `al script.al a b` silently drops `a b`; `al -e` truncates silently past `8,192` B (`al_script.al:189`) and `al script.al` caps at `131 KiB` (`al_script.al:210`) instead of sizing dynamically to OS `argc` & input byte length; top-level `fun`/`struct` fails parse (`al_script.al:126`) |
| **SCR-C2** | **P0** | Live probe #6 (`al -e 'let x: i64 = "bad"'` -> `rc=0`) | `al_script.al:155` wraps as plain `mod` instead of `proven mod`, silently re-opening the `Str -> i64` type-safety hole closed in Wave 54! |
| **SCR-C3** | **P0** | Live probe #4 (`al repl` line 2 `E0301`) + `al_script.al:198` | Stateless REPL breaks basic interactive exploration; temp files in `/tmp/al_script_*` leak on crash & cause `+3` line-number drift in errors |
| **SCR-C4** | **P0** | `examples/scripts/repo_audit.al:18-29`, `std/process/process.al:54` | Raw `Span<u64>` `as u64` argv casting + hardcoded `/usr/bin/*` makes Bash-replacement scripts unreadable & non-portable, while naive `sh -c` strings would re-introduce shell injection (Bun Shell security doc) |
| **SCR-C5** | **P0** | Untrusted script CWD attack (Rust RFC 3502 §Reference, PEP 723 §Security) | Running `al /tmp/downloaded.al` inside a hostile directory could pick up an attacker's `al.toml` or auto-download malicious inline deps without explicit opt-in/locking |
| **SCR-C6** | **P1** | `std/bench/stats.al:82` (`maxSamples = 4096`), 3× `SplitMix64`, 2× `Glob` | Building new `std/stats` / `std/random` / `File.glob` without factorizing existing `BenchStats`, `SplitMix64`, and `GlobMatcher` would violate our zero-duplication & zero-alias rules |
| **SCR-C7** | **P1** | Anti-proliferation rule (`Span`, `OutputSpan`, `Array` ONLY) | Creating new heap-allocating `Tensor<T>` / `NdArray<T>` / `Series<T>` allocator classes would violate the 3-buffer-primitive directive and balloon memory complexity for humans & AIs |
| **SCR-C8** | **P1** | NumPy Broadcasting Manual §Practical Example | Naive eager broadcasting (`A(1000,1,3) - B(1,1000,3)`) allocates huge temporary matrices; and `f64` transcendentals implemented via `libm` drift across macOS/Linux/WASM (breaking `al`'s determinism guarantee) |
| **SCR-C9** | **P1** | Dynamic `Any` DataFrame anti-pattern (pandas/R type errors at runtime) | Untyped dynamic DataFrame columns violate `al`'s static type safety & `proven mod` verification and require boxing/GC |
| **SCR-C10** | **P2** | `proven mod` `effects io.stdio` friction in 1-line scripts | Forcing every `al -e 'IO.println("hi")'` or 10-line Bash replacement to write `pub fun main() -> i32 spec { effects io.stdio, io.fs, io.process }` kills scripting velocity unless script-mode `main` cleanly declares standard script capabilities while keeping user helper functions `proven` |

---

## Pass 3 — Deepened Remove-by-Design Architecture

Every design choice below **closes `SCR-C1..C10`**, adds **zero new hard keywords**, adds **zero new allocator/buffer primitives**, preserves **`mutating fun` + `var`/`inout`/`&`**, and maximizes **human & AI readability**.

### 3.1 Pillar 1 — Zero-Friction Compiled Scripting, Caching & Stateful REPL (`SCR-C1, C2, C3, C5, C10`)

1. **Single-Arg Portable Shebang + Native `// /// script` TOML Header (PEP 723 + Rust RFC 3502):**
   ```al
   #!/usr/bin/env al
   // /// script
   // optimize = "release"
   // capabilities = ["io.stdio", "io.fs", "io.process"]
   // dependencies = []
   // ///

   use al.std.io.file
   use al.std.process.command

   fun isLarge(_ bytes: usize) -> bool { bytes > 10_000 }

   let rev = try Command.new("git").args(["rev-parse", "--short", "HEAD"]).outputText()
   IO.println("HEAD = \(rev.trim())")
   ```
   - **Zero parser grammar changes:** `// /// script ... // ///` is valid `al` comments parsed by existing `std/encoding/toml.al` / `al_project.al`.
   - **Zero untrusted-CWD poisoning (`SCR-C5`):** Direct script execution (`al path/to/script.al`) NEVER reads `./al.toml` from CWD (only inline `// /// script` metadata); external `dependencies` require pinned versions or explicit `--allow-deps` (default-safe for running untrusted gists!).
   - **Safety by default (`SCR-C2, C10`):** Script wrapper emits **`proven mod _al_script`** (preserving `Str -> i64` ban, bounds checking, and ownership safety!) while placing the declared script capabilities (`io.stdio`, `io.fs`, `io.process`, `io.net` opt-in) on the synthesized `main(argc: i32, argv: Str) -> i32` boundary.
2. **AST-Aware Top-Level Partitioning & Zero Line Drift (`SCR-C1, C3`):**
   - Replace `al_script.al`'s fragile line-by-line `isUseLine` filter with a real token-level top-level declaration partitioner (hoisting `use`, `fun`, `struct`, `enum`, `protocol`, `extend`, `type`, `macro` to module scope; placing top-level statements in `main`).
   - **Zero artificial `argc` or script-size caps (aligned with `t874`):** Size `argv` forwarding arrays dynamically from exact OS `argc` and size script/eval source buffers dynamically from exact `strlen(code)` / `fstat(fd).st_size` (or growing chunks on `stdin` `al -`) via `Span.allocate` + `defer { deallocate() }` — whatever the OS passes in can be processed without arbitrary `4,096`-arg, `8 KiB`, or `131 KiB` ceilings!
   - Map diagnostic line numbers back to the original script path & line via `DriverDerive`'s `ExpnLineMap` (never leaking `/tmp/al_script_*` paths!).
   - For `al -e '<expr>'`: if the input is a single expression without `IO.print*`, automatically wrap it to print the formatted value (`al -e '6 * 7'` -> `42`!). Also support **`al -`** reading scripts directly from `stdin` (`echo 'IO.println("hi")' | al -`).
3. **Content-Addressed Native Script Cache (`~4.6 ms` Warm!) + Direct `execve` (`SCR-C1`):**
   - Key: `SHA-256(al_compiler_version || target_os_arch || opt_profile || script_bytes || transitive_imports)` stored in `~/.cache/al/scripts/<hex>.bin` (mode `0700`, atomic rename, bounded LRU eviction at 256 MiB / `al clean --scripts`).
   - **Warm hit:** `execve(cachedBin, [scriptPath, arg1, arg2, ...], environ)` directly — **zero double-spawn, zero `dlopen(libLLVM)`, full native `argc`/`argv`/`stdin`/`SIGPIPE`, `~4.6 ms` wall time** (faster than both `bash` and `python3`!).
   - **Cold hit:** Defaults to `-O1` (or `optimize = "release"` -> `-O2`/`-O3` for numerical scripts; `-O0` / TPDE `--fast` for `al -e`).
4. **True Persistent Stateful `al repl` (`SCR-C3`):**
   - Maintains an in-memory session history split cleanly into `(imports, decls, statements)` so `let x: i64 = 42` persists across lines (`IO.println("\(x)")` prints `42`!), prints bare expression results automatically, and provides `:type <expr>`, `:bench <expr>`, `:load <file>`, `:save <script.al>` (one-command graduation to a standalone script!), and `:reset`.

### 3.2 Pillar 2 — Legible, Zero-Injection Bash & Python Scripting Stdlib (`SCR-C4, C6`)

1. **`Command` & Multi-Stage `Pipeline` (`std/process/command.al` — ZERO `as u64`, ZERO `/bin/sh` Injection!):**
   - Consolidates `Process.run` + `ProcessPipeline.pipe2` behind ONE crystal-clear, legible builder:
     - `Command.new("git")` resolves `"git"` safely via `PATH` (checking `X_OK`, ignoring relative `.` entries unless explicit `./foo`),
     - `.arg("rev-parse")` / `.args(["rev-parse", "--short", "HEAD"])` (taking typed `Str` / `Span<Str>` — **0 `as u64` casts!**),
     - `.cwd(dir)` & `.env(key:, value:)` (scoped per command, Nushell/Bun model — never mutating global process state!),
     - `.pipe(Command.new("tr").args(["a-z", "A-Z"]))` (arbitrary N-stage kernel `pipe(2)` chains with `set -o pipefail` default!),
     - `.stdinBytes(data)` / `.outputText() throws(ProcessError) -> String` / `.outputLines()` / `.status() -> ProcessExit` / `.run() throws(ProcessError)` (streams directly to terminal, fails on non-zero exit like `set -e`!).
     - Explicit `.endOfOptions()` (`--`) helper defending against argument injection (`--upload-pack=...`, per Bun Shell §Security!).
   - **Before (`examples/scripts/repo_audit.al`, 10 lines)** vs **After (2 lines):**
     ```al
     let rev = try Command.new("git").args(["rev-parse", "--short", "HEAD"]).outputText()
     let up  = try Command.new("echo").arg("al scripting").pipe(Command.new("tr").args(["a-z", "A-Z"])).outputText()
     ```
2. **Complete `File`, `IO`, `Env` & `HTTP` Scripting Ergonomics (Zero Aliases, `SCR-C6`):**
   - **`std/io/stdio.al`:** Add `IO.readLine() -> String?` and `IO.readAllStdin(maxBytes: usize = 67_108_864) -> String`.
   - **`std/io/env.al`:** Add `Env.get(_ name: Str) -> String?`, `Env.cwd() -> String`, `Env.homeDir() -> String?`, `Env.tempDir() -> String`.
   - **`std/io/file.al`:** Add `File.listDir(path:)`, `File.walk(root:, maxDepth:)`, `File.glob(root:, pattern:)` (delegating to canonical `std/text/glob.al` **`GlobMatcher`** and **deleting the weaker duplicate `Glob` in `std/io/path.al:235` + dropping redundant `patLen:`/`textLen:` params!**), `File.mkdirAll(path:)`, `File.remove(path:)`, `File.copy(from:, to:)`, `File.rename(from:, to:)`, `File.isDirectory(path:)`, `File.fileSize(path:)`.
   - **`std/http/client.al`:** Add `HTTP.getText(_ url: Span<u8>) throws(HTTPError) -> String` and `HTTP.postJson(_ url: Span<u8>, body: Span<u8>) throws(HTTPError) -> String`.

### 3.3 Pillar 3 — NumPy-Class Scientific Computing Over the 3 Existing Buffer Primitives (`SCR-C6, C7, C8`)

**Anti-Proliferation Invariant (`SCR-C7`):** **ZERO new heap-allocating array/tensor classes!** Storage remains `Array<f64>` / `Array<f32>` / `Span<f64>` / `Span<f32>`. Multi-dimensional structure is a **zero-allocation value view**:

1. **`NdSpan<T>` (`std/math/nd_span.al`, `proven mod`, `effects no_alloc`):**
   - Flat 72-byte value struct: `{ data: Span<T>, offset: usize, rank: u8, shape: [4 x usize], strides: [4 x usize] }` (1D–4D covers vectors, matrices, RGB/batch images, and 4D tensors!).
   - Zero-copy O(1) views: `NdSpan.matrix(data, rows:, cols:)`, `view.at(row, col)`, `view.row(i) -> Span<T>`, `view.slice(...)`, `view.transpose()`, `view.reshape(...)`, `view.isContiguous`.
   - **Fused Broadcasting Without Giant Temporaries (`SCR-C8`):** `NdOps.addRowBroadcast(matrix: inout NdSpan<f64>, row: Span<f64>)`, `NdOps.map(input:, into: inout NdSpan<f64>, fn:)`, `NdOps.sumAxis(matrix:, axis: 0|1, into: inout Span<f64>)`, `NdOps.meanAxis(...)`, `NdOps.argmax(...)`, `NdOps.linspace(start:, stop:, into: inout Span<f64>)`. All inner loops use counted `for` (`nuw`, 0 inner-loop traps) lowered to `Simd2<f64>` / `Simd8<f32>`!
2. **`Math64` (`std/math/float64_math.al`, `proven mod`, `no_alloc`):**
   - Pure deterministic IEEE-754 `f64` transcendentals (`pi`, `e`, `sqrt`, `exp`, `ln`, `log2`, `log10`, `sin`, `cos`, `tan`, `atan2`, `pow`, `erf`, `hypot`, `isFinite`, `isNaN`) using Cody-Waite / Payne-Hanek range reduction + minimax Remez polynomials (`<= 1 ULP`, bit-identical across macOS, Linux, RISC-V, and WASM32!).
3. **`LinAlg` (`std/math/linalg.al`, `proven mod`, `no_alloc` on caller-provided scratch):**
   - SIMD-tiled `dot`, `norm2`, `matvec`, `gemm` (`4×4` / `8×4` register-blocked `Simd8<f32>` / `Simd2<f64>` FMA, with optional `@target(darwin)` Accelerate `cblas_dgemm`/`sgemm` fast-path for large `N >= 128`),
   - `luSolve(a: inout NdSpan<f64>, b: inout Span<f64>) throws(MathError)` (partial pivoting, singular matrix returns typed error — never silent `NaN`!),
   - `cholesky(a: inout NdSpan<f64>) throws(MathError)`, `qr(a:, q:, r:)`, and `ordinaryLeastSquares(x:, y:, into beta:)`!
4. **`Random` (`std/math/random.al`, `proven mod`, `no_alloc` — Consolidates 3 `SplitMix64` Copies!):**
   - Canonical deterministic `Random` (`Xoshiro256StarStar` seeded via `SplitMix64`, plus `Random.fromOS()` via `CSPRNG`): `nextU64`, `nextF64` (`[0, 1)`), `inRange(lo:, hi:)`, `normal(mean:, stddev:)` (Box-Muller), `exponential(rate:)`, `bernoulli(p:)`, `shuffle(&span)`, `sampleWithoutReplacement(...)`. Repoints `std/testing/property.al`, `std/bench/stats.al`, and `std/testing/simulator.al` to this single SSoT (`-60` duplicate LOC)!

### 3.4 Pillar 4 — R / Polars Columnar Analytics, Statistics & Plotting (`SCR-C6, C7, C9`)

1. **Factorize `BenchStats` → Canonical `std/math/stats.al` (`Stats`, `SCR-C6`):**
   - Promote `SummaryStats`, `PairedComparison`, R-7 quantiles, MAD, IQR, Tukey outliers, and deterministic bootstrap CIs out of `std/bench/` into `std/math/stats.al` (lifting the `4096` sample cap via caller/heap `Array<f64>` scratch and dropping redundant `count:` params!).
   - Add core R statistics: `variance`, `covariance`, `pearsonCorrelation`, `spearmanCorrelation`, `linearRegression(x:, y:) -> LinearFit` (`slope`, `intercept`, `rSquared`, `residualStdErr`), `welchTTest(a:, b:) -> TTestResult`, `histogram(values:, bins:, into counts:)`, `zScores(values:, into out:)`.
   - `std/bench/stats.al` delegates directly to `std/math/stats.al` (`0` duplicated statistics code!).
2. **Arrow-Aligned Typed Columnar `Table` (`std/data/table.al` + `std/data/csv_table.al`, `SCR-C7, C9`):**
   - **Memory layout (Apache Arrow v1.5 directly on `al`'s 3 primitives):** Each column is a tagged `Column` holding an `Array<f64>`, `Array<i64>`, `Array<u8>` (bools/validity), or `(offsets: Array<u32>, bytes: Array<u8>)` UTF-8 column + optional LSB validity bitmap (elided when `nullCount == 0`!). Zero boxing, zero `Any` runtime casting, 100% SIMD-scannable!
   - **Legible R/Polars Verbs:**
     ```al
     var sales = try Table.readCsv("sales.csv")
     var summary = try sales
         .filterF64(column: "amount", predicate: { x in x > 100.0 })
         .withF64Column(name: "tax", from: "amount", map: { x in x * 0.20 })
         .groupBy(column: "region")
         .summarize(valueColumn: "amount", metric: .mean)
         .sortBy(column: "mean_amount", descending: true)
     IO.println(summary.formatTable())
     ```
   - Supports `.select(columns:)`, `.head(n)`, `.describe()`, `.innerJoin(other:, on:)`, `.toCsv()`, `.columnF64("amount") -> Span<f64>` (zero-copy handoff directly to **`Stats`** and **`NdSpan<f64>`** / **`LinAlg`**!).
3. **Zero-Dependency Terminal & SVG Plotting (`std/data/plot.al`):**
   - **Terminal Unicode plots** (instant in `al script.al` / `al repl`): `Plot.sparkline(values)` (`▁▂▃▄▅▆▇█`), `Plot.barChart(labels:, values:)`, `Plot.histogram(values:, bins: 16)`.
   - **Publication-clean standalone SVG plots:** `Plot.lineSvg(x:, y:, title:, width:, height:)`, `Plot.scatterSvg(...)`, `Plot.histogramSvg(...)` -> `File.writeText(path: "plot.svg", svg)` (zero external matplotlib/X11/Python deps!).

### 3.5 Remove-by-Design & Anti-Proliferation Gate + Explicit Non-Goals

| Tempting Feature Evaluated | Decision | Evidence-Based Reason |
|---|---|---|
| Dynamic `Any` / Duck-Typed Scripting Mode | **REJECTED** | Destroys `proven mod` compile-time safety, forces heap boxing, and breaks `al`'s 34× performance advantage |
| 4th Heap Allocator (`Tensor<T>` / `NdArray<T>` buffer class) | **REJECTED** | Violates 3-buffer-primitive rule; `NdSpan<T>` view over `Span<T>`/`Array<T>` gives 100% NumPy view semantics with 0 new allocators |
| Custom Operators (`\|>` pipe, `**` power, `@` matmul) | **REJECTED** | Already rejected in BSOTA-21; method chaining (`.filter().map().fold()`, `.pipe(...)`) & `LinAlg.gemm` keep LL(1) parser fast and AI-legible |
| `/bin/sh -c` Interpolated Shell Strings | **REJECTED** | Re-introduces classic command injection; zero-shell `Command.new(...).args(...).pipe(...)` is strictly safer and cross-platform |
| Implicit `import` -> Auto-Download Deps | **REJECTED** | PEP 723 §Rejected explicitly proves import-inferred deps enable supply-chain typosquatting; require explicit `// /// script` TOML block |
| Full Interactive Jupyter Kernel / GUI Windowing in `std/data` | **DEFERRED (Post-1.0)** | Terminal Unicode + standalone SVG covers 90% of exploratory R/matplotlib workflows with zero GUI/ZeroMQ bloat |

**Net Complexity Audit:**
- **New core buffer/allocator types:** **`0`** (all data/ND/table structures compose `Array<T>` and `Span<T>`).
- **New hard keywords:** **`0`** (stays at `20`).
- **Deleted duplicates:** `-1` duplicate `Glob` (`std/io/path.al:235`), `-2` duplicate `SplitMix64` copies, `-1` duplicated stats logic in `std/bench/stats.al` (delegates to `std/math/stats.al`), `-1` `ProcessPipeline.pipe2` boilerplate superseded by `Command.pipe(...)`.

---

## Pass 4 — Cold Adversarial Peer Review, Closure Matrix & Executable Roadmap

*(Note: Conducted as a cold adversarial re-read against `HEAD = 76a53f3f` in this thread; marked `single-reviewer — peer review pending` until `main` or a peer thread audits it.)*

### 4.1 Round-2 Self-Peer Challenges & Closure Matrix (`0` Open Blocking Blind Spots)

| ID | Adversarial Challenge | Status | Resolution in Rev 1 |
|---|---|---|---|
| **SCR-R2-1** | On macOS, writing a cached binary to `~/.cache/al/scripts/<hex>.bin` without ad-hoc `codesign -f -s -` gets `SIGKILL` (`Code Signature Invalid`) on Apple Silicon! | **CLOSED** | `al_llvm_link.al` already performs instant ad-hoc signing on linked Mach-O binaries; `DriverScript` MUST invoke the exact same linker+codesign path and atomically `rename()` from `<hex>.tmp.<pid>` to `<hex>.bin` so concurrent runs never execute a half-signed binary! |
| **SCR-R2-2** | `al -e '6 * 7'` auto-print requires knowing the expression's type (`i64` vs `f64` vs `bool` vs `Str`/`String`) — naive `IO.println("\(expr)")` fails if `expr` returns `void` (e.g. `al -e 'IO.println("ok")'`)! | **CLOSED** | Only wrap with `let __al_r = (<expr>); IO.println("\(__al_r)")` when the AST of the last item is a value-producing expression NOT calling a `void` `IO.print*`/`eprint*` or assignment (`=`, `+=`), verified via `SemaTable` return type (`!= typeVoid`)! |
| **SCR-R2-3** | `std/text/glob.al` (`GlobMatcher`) and `std/io/path.al` (`Glob`) both still carry redundant `patLen:`/`textLen:` params — adopting `GlobMatcher` inside `File.glob` without cleaning those params would violate BSOTA-36! | **CLOSED** | Subatomic task `SCR-W2a` first simplifies `GlobMatcher.matches(_ pattern: Span<u8>, _ text: Span<u8>) -> bool` (dropping `patLen:`/`textLen:`) and deletes `std/io/path.al`'s duplicate `Glob` before wiring `File.glob`. |
| **SCR-R2-4** | `Table` columnar `groupBy` + `innerJoin` on dynamic string keys could silently explode heap memory on hostile CSV files (zip-bomb / million-column CSV). | **CLOSED** | `Table.readCsv` enforces explicit `CsvReadLimits` (`maxBytes = 256 MiB`, `maxCols = 1024`, `maxRows = 10_000_000`) and validates row-width consistency fail-closed via typed `throws(TableError)`. |
| **SCR-R2-5** | `al repl` re-compiling the entire accumulated statement history would re-execute earlier side-effecting statements (`IO.println`, `File.writeText`, `Command.run`) on every subsequent REPL line! | **CLOSED** | `al repl` separates **pure declarations** (`use`, `fun`, `struct`, `enum`, `type`) from **bindings & statements**: previously executed side-effecting statements are NOT re-run; only `let`/`var` bindings (evaluated/serialized via a lightweight session state file or `TpdeSeam` state slot) + declarations + the *new* line execute! |

### 4.2 Executable Subatomic Roadmap (Waves 57–60, All `<= 500`L / `CC <= 12` / C11-Seed-Safe)

| Priority | Task ID | Scope & Exact Target Files | Measurable Acceptance Gate |
|---|---|---|---|
| **P0** | **SCR-1** | **Fast Cached Script Engine & `argv`/`stdin`/Top-Level Hoisting:** `compiler/driver/al_script.al`, `compiler/driver/al_cli.al`, NEW `compiler/tests/t_script_mode_v2.al` | Warm `al script.al` `<= 5.0 ms` (`execve` from `~/.cache/al/scripts/`), full `argv` + `stdin` (`al -`), top-level `fun`/`struct`, `proven mod` default, `al -e '6 * 7'` prints `42`, `> 8 KB` works cleanly, `0` temp-file leaks |
| **P0** | **SCR-2** | **PEP-723 `// /// script` Header Parser & Stateful `al repl`:** `compiler/driver/al_script_meta.al` (NEW), `compiler/driver/al_repl.al` (NEW), `compiler/tests/t_repl_and_script_meta.al` | `// /// script` parses `optimize`/`capabilities`/`dependencies` (ignores untrusted CWD `al.toml`); `al repl` persists `let`/`var`/`fun`/`struct` across lines without re-running prior side effects + `:save` |
| **P0** | **SCR-3** | **Ergonomic Zero-Shell `Command` Builder & N-Stage Pipelines:** `std/process/command.al` (NEW), `std/process/mod.al`, `examples/scripts/repo_audit.al` | `Command.new("git").args([...]).pipe(...).outputText()` — `0` `as u64` casts, safe `$PATH` resolution, N-stage `pipe(2)` with `pipefail`, `--` arg-injection helper, `--sanitize=all --check-leaks` PASS |
| **P0** | **SCR-4** | **`IO` Stdin, `Env`, `File` Walk/Glob/FS Ops & Glob Dedup:** `std/io/{stdio,file,path,env}.al`, `std/text/glob.al`, `std/http/client.al` | `IO.readLine`/`readAllStdin`, `Env.get/cwd/homeDir/tempDir`, `File.listDir/walk/glob/mkdirAll/remove/copy/rename/isDirectory`, `HTTP.getText`, duplicate `Path.Glob` deleted, `0` leaks |
| **P1** | **SCR-5** | **Deterministic `f64` Transcendentals (`Math64`) & Consolidated `Random`:** `std/math/float64_math.al` (NEW), `std/math/random.al` (NEW), repoint `std/{testing/property,bench/stats,testing/simulator}.al` | `<= 1 ULP` accuracy vs IEEE-754 reference on `exp`/`ln`/`sin`/`cos`/`atan2`/`pow`/`erf`, bit-identical ARM64/x86-64/WASM32; `0` duplicate `SplitMix64` copies; `normal`/`uniform`/`shuffle` tested |
| **P1** | **SCR-6** | **Zero-Alloc `NdSpan<T>` Views & SIMD `LinAlg`:** `std/math/nd_span.al` (NEW), `std/math/linalg.al` (NEW), `std/math/mod.al` | `NdSpan<f64>`/`<f32>` 1D–4D O(1) slice/transpose/reshape + fused broadcast (`0` heap allocs!); SIMD `gemm`, `luSolve`, `cholesky`, `qr`, `ols` verified against NumPy to `< 1e-12` |
| **P1** | **SCR-7** | **Factorize `BenchStats` -> Canonical `std/math/stats.al`:** `std/math/stats.al` (NEW), slim `std/bench/{stats,stats_compare}.al` | Unbounded sample count, R-7 quantiles, MAD/IQR, Pearson/Spearman correlation, OLS `linearRegression`, Welch t-test, bootstrap CIs, histogram; `std/bench/` delegates with `0` duplication |
| **P1** | **SCR-8** | **Arrow-Aligned Columnar `Table` + CSV Loader + `Plot` (TTY & SVG):** `std/data/{table,csv_table,plot,mod}.al` (NEW), slim `std/bench/charts.al` | `Table.readCsv` -> `filter`/`select`/`withColumn`/`groupBy`/`summarize`/`sortBy`/`innerJoin`/`describe`/`formatTable`; zero-copy `.columnF64() -> Span<f64>`; TTY sparkline/bars + standalone SVG plots; 1M-row CSV benchmark beating `pandas` by `>= 5×` |

### 4.3 Three Decision-Grade Refining Questions for the User

1. **Script Safety Default (`proven mod` vs `mod`):** Should `al script.al` and `al -e` default to **`proven mod`** (enforcing full bounds, ownership, and wave-54 type safety, with script capabilities `io.stdio`/`io.fs`/`io.process` auto-granted on the synthesized `main`, opt-out via `// proven = false`), OR default to lax `mod`? *(Recommended: `proven mod` by default — scripting with zero silent bugs is `al`'s superpower!)*
2. **Script Caching & Optimization Default:** Should `al script.al` default to **content-addressed native binary caching in `~/.cache/al/scripts/` at `-O1`/`-O2`** (`~4.6 ms` warm — faster than Bash & Python, `34×` faster compute; cold `~40–60 ms`), OR prefer zero-cache ORC JIT (`~24 ms` every run)? *(Recommended: content-addressed native cache + `execve`, with `--no-cache` and `optimize = "fast"|"release"` in `// /// script`!)*
3. **Scientific & Tabular Scope (`std/data/` + `std/math/`):** Should we land **all 4 pillars** (`al_script`/REPL + `Command`/`File`/`Env` Bash/Python ergonomics + `NdSpan`/`Math64`/`LinAlg`/`Random`/`Stats` NumPy/R math + Arrow-layout `Table`/`Plot` R/Polars analytics), OR prioritize Bash/Python scripting (`SCR-1..4`) first and NumPy/R (`SCR-5..8`) second? *(Recommended: Wave 57 = `SCR-1..4` scripting & shell foundation, Wave 58 = `SCR-5..8` NumPy/R/Polars scientific stack!)*

---

## Primary References

1. **O. Lev** (2024). *PEP 723 – Inline script metadata*. Python Enhancement Proposals (Final). https://peps.python.org/pep-0723/ — Establishes standardized comment-block TOML metadata (`/// script`) inside single-file scripts and documents why import-inferred dependencies are a supply-chain hazard.
2. **Astral (`uv`)** (2024–2026). *Running scripts (`uv run`)*. https://docs.astral.sh/uv/guides/scripts/ — Demonstrates content-addressed on-demand script execution, stdin (`-`), adjacent lockfiles, and `exclude-newer` reproducibility.
3. **E. Page** (2023–2025). *Rust RFC 3502: Cargo Script (Single-file packages)*. https://rust-lang.github.io/rfcs/3502-cargo-script.html — Defines single-arg portable `#!`, untrusted-CWD config isolation, original-file diagnostic spans, and unified toolchain commands for compiled single-file scripts.
4. **J. Bezanson, A. Edelman, S. Karpinski, V. B. Shah** (2017). *Julia: A Fresh Approach to Numerical Computing*. SIAM Review 59(1):65–98 / arXiv:1411.1607. https://arxiv.org/abs/1411.1607 — Formulates the two-language problem and shows how specialization + generics bridge interactive numerical computing and machine speed (while highlighting TTFX lessons).
5. **C. R. Harris et al.** (2020). *Array Programming with NumPy*. Nature 585, 357–362 / arXiv:2006.10256, & *NumPy Broadcasting Manual v2.5*. https://arxiv.org/abs/2006.10256 · https://numpy.org/doc/stable/user/basics.broadcasting.html — Defines strided N-dimensional array views and right-aligned broadcasting rules (and documents why giant intermediate broadcast tensors hurt memory efficiency).
6. **Apache Arrow** (2025). *Arrow Columnar Format Specification v1.5*. https://arrow.apache.org/docs/format/Columnar.html — Specifies 64-byte SIMD-aligned contiguous column buffers, elidable LSB validity bitmaps, and UmbraDB `Utf8View` for zero-copy vectorized tabular analytics.
7. **Polars** (2025). *Expressions and Contexts User Guide*. https://docs.polars.io/user-guide/concepts/expressions-and-contexts/ — Demonstrates composable columnar contexts (`select`, `with_columns`, `filter`, `group_by`+`agg`) and expression fusion for fast tabular pipelines.
8. **H. Wickham et al.** (2019). *Welcome to the Tidyverse* (JOSS 4(43):1686) & *Tidy Data* (JSS 59(10), 2014). https://tidyverse.tidyverse.org/articles/paper.html — Establishes human-centered verb grammar for tabular data manipulation and Grammar-of-Graphics visualization.
9. **Nushell** (2025). *Thinking in Nu*. https://www.nushell.sh/book/thinking_in_nu.html — Establishes static 2-stage parse-then-eval, immutable-by-default pipelines, and lexically scoped `cwd`/`env` for safe parallel shell automation.
10. **Oven (`Bun`)** (2025). *Bun Shell (`Bun.$`) Documentation*. https://bun.sh/docs/runtime/shell — Demonstrates zero-`/bin/sh` injection-proof interpolation, native buffer/stream redirection, and explicit defense against external-tool argument injection.
11. **A. Chu** (2021). *Why Create a New Unix Shell? (Oil/YSH)*. https://www.oilshell.org/blog/2021/01/why-a-new-shell.html — Frames shell automation around concurrent OS processes + filesystems + structured data without Bash's 40-year quoting/word-splitting hazards.
