# Beyond-SOTA (BSOTA) 4-Pass Research Study: Compilation Speed at Scale, Huge Multi-Dependency Graphs (Local + Fetched), & Hermetic Scale Test Harnesses for `al`

> **Program:** 6th 4-Pass BSOTA Research Study  
> **Domain:** Compilation speed at scale (`1,000–10,000+` files / `100+` packages), local workspace/monorepo + fetched remote/git/registry/tarball dependency resolution, lockfiles & Global CAS, pipelined cross-package compilation (`.almeta`), hermetic Merkle sealing, and reproducible scale stress fixtures & CI harnesses.  
> **Codebase Snapshot:** `/Users/gc/Developer/al` (`HEAD = e63006cb`, `~/.local/bin/al`, Apple M2 Pro, macOS `arm64`)  
> **Empirical Anchor:** Live scale probes (`N = 100, 400, 800, 1,050` diamond-chain modules on `~/.local/bin/al`) + complete line-by-line audit of `compiler/driver/{al_pkg,al_project,al_fs,al_cli,al_par,al_fe_par,al_cache,al_seal,al_llvm}.al` and `scripts/test_inc_cache_soundness.sh`.

---

## Executive Overview

Today `al` is **blazingly fast on small-to-medium single-package graphs**: our live Apple M2 Pro benchmarks show `al check --auto` checking **800 modules (`4,801` functions) in `49.6 ms` (`32.8 MB` RSS)**, `al build --fast` compiling **800 modules in `114.0 ms` (`102.6 MB` RSS)**, and a warm pre-`dlopen` Merkle seal hit completing **400 modules in `5.5 ms` (`2.2 MB` RSS)**.

**However, our live scale probe at `N = 1,050` modules exposed a hard cliff:**
- At **`N = 1,050`**, `al resolve --auto` **silently dropped `m_0.al .. m_24.al`** and returned **`rc=0`**, while `al check` and `al build --fast` failed with a cryptic `E0102` error (`296.9 ms` — `6×` slower!) due to hardcoded `1,024`-file and `4,096`-edge ceilings across `al_cli.al` and `al_fs.al`.
- Even more critically, `al` currently has **no `[dependencies]` manifest parser, no `al.lock` lockfile, no dependency resolver (MVS/PubGrub), no remote fetcher or Global CAS, no package-scoped symbol mangling (so diamond version splits collide at link time), no cross-package `.almeta` pipelining, and ZERO scale/multi-dependency test fixtures or CI harnesses** (`scripts/test_inc_cache_soundness.sh` tests only a 20-file flat single-package graph).

This 4-Pass BSOTA study audits every SOTA package/build/compiler architecture, challenges both industry orthodoxy and `al`'s current ceilings, specifies exact bounded-RAM algorithms & hermetic CI scale harnesses, and synthesizes a **Beyond-SOTA architecture** uniquely enabled by `al`: **Proof-Carrying `.almeta` Pipelined Compilation + Zero-Daemon Global CAS + Supply-Chain-Audited Multi-Dep Merkle Seals**.

---

## Pass 1 — State-of-the-Art (SOTA) Scientific & Technological Survey

### 1.1 Dependency Resolution, Lockfiles, Fetching & Global Content-Addressed Storage (CAS)

| System / Paper | Resolution Algorithm | Fetching & Storage Architecture | Quantitative Speed & Reproducibility | Key Trade-Offs |
| :--- | :--- | :--- | :--- | :--- |
| **PubGrub** (Weizenbaum / Dart `pub`, 2018; **uv** / Poetry / SwiftPM) | CDCL-inspired version solver (unit propagation + conflict-driven incompatibility learning) | Produces human-readable **derivation trees** explaining *why* a version conflict is unsatisfiable | Solves 500-package graphs in `1–20 ms`; handles arbitrary SemVer ranges & backtracking cleanly | Worst-case NP-complete; requires careful incompatibility indexing to stay sub-50ms on deep conflict graphs |
| **Go MVS** (Russ Cox, *Version SAT*, 2018) | **Minimal Version Selection**: deterministically selects the *minimum* version satisfying all transitive lower bounds (`O(V + E)` linear time!) | Proxy zip cache + `go.sum` Merkle tree (`h1:` SHA-256) + global `sum.golang.org` transparency log | **Zero SAT solver**, 100% deterministic without even a lockfile, sub-millisecond resolution | Requires strict *Import Compatibility Rule* (breaking major versions must change module path `foo/v2`); cannot express upper-bound exclusions (`< 2.3`) cleanly |
| **Cargo Resolver v2/v3 + Sparse Index** (Rust, 2022–2025) | Backtracking SemVer solver + feature unification separation (host/build vs target deps) + MSRV-aware v3 | HTTP/2 sparse registry index (fetches only touched crate metadata, not full git index) + `Cargo.lock` SHA-256 checksums | Sparse index cut cold metadata fetch **`10–30×`** vs git index; `cargo-nextest` parallelizes test binaries per process | Re-compiles transitive deps per target/feature matrix in every workspace `target/` dir (gigabytes of disk duplication without `sccache`) |
| **`uv`** (Astral, 2024–2026) | PubGrub (Rust) + fork-aware universal resolution (`uv.lock`) | **HTTP `Range`-request wheel metadata extraction** (reads ZIP central directory without downloading full archive!) + **Global CAS** (`~/.cache/uv`) + **zero-copy APFS `clonefile` (macOS) / `FICLONE` reflink (Linux) / hardlinks** | **`10–100×` faster** than `pip`/Poetry (`100` deps resolved + materialized in `< 200 ms` warm, `< 2 s` cold) | Python wheels lack a native static-linking ABI or formal capability verification |
| **Zig `build.zig.zon`** (Zig 0.12–0.17) | Flat declarative manifest with **content-addressed multihash** (`1220<sha256>` of normalized source tree) | Global CAS (`~/.cache/zig/p/<hash>`) — immutable extracted directory trees keyed purely by content hash | Zero registry trust required (hash authenticates full extracted tree, immune to tarball metadata drift) | Lacks automatic SemVer solver / diamond conflict reporting (manual hash pinning) |
| **Bazel Bzlmod & Buck2** (Meta, 2023–2025; *Build Systems à la Carte*, Mokhov et al., ICFP 2018 / JFP 2020) | Bzlmod uses **MVS** over Bazel Central Registry (`MODULE.bazel.lock`); Buck2 adds **DICE** (incremental dynamic computation graph) | Content-addressed **Action Cache + Remote/Local CAS**; every build action is a pure function `(input_merkle_root, cmd, env) -> output_merkle_root` | Scales to **10M+ LOC / 10,000+ targets** monorepos with sub-second incremental builds via remote CAS & early cutoff | Heavy JVM/daemon RAM footprint (2–8 GiB) and steep `BUILD`/`Starlark` authoring tax |
| **pnpm / Nix / Guix** | Strict non-flat isolation (no phantom transitive imports!) | pnpm: global CAS + hardlink + symlinked `.pnpm` isolation store; Nix: `/nix/store/<hash>-<name>` hermetic closures | Eliminates phantom dependencies & disk duplication (`70–90%` disk savings) | Symlinked trees can trip naive tools that don't canonicalize or respect `O_NOFOLLOW` |

### 1.2 Huge-Project Parallel & Pipelined Compilation

| System / Architecture | Core Technique | Measured Speedup / Scaling Limit | Key Engineering Lesson |
| :--- | :--- | :--- | :--- |
| **`rustc` Pipelined Compilation** (Rust RFC / PR #60988, 2019–2025) | Emit **`.rmeta`** (serialized crate interface + generics/MIR for inlines) **immediately after front-end/typecheck**, BEFORE LLVM codegen starts! Downstream crates immediately start parsing & typechecking while upstream LLVM runs in parallel | **`15–45%` wall-clock speedup** on deep crate chains (even a linear chain `A → B → C → D` overlaps `B`'s front-end with `A`'s LLVM codegen!) | Splitting *interface emission* (cheap, `<5%` of time) from *object emission* (expensive, `>80%` of time) unlocks parallelism that topological whole-package barriers destroy |
| **Swift 6 Explicit Modules + `swift-driver`** (Apple, 2023–2025) | Pre-scan explicit module DAG (`swift-scan-deps`) → compile each module's binary `.swiftmodule` interface once → **fine-grained declaration-level dependency graph** (`swiftdeps`) for incremental early cutoff | Eliminates redundant header/module re-parsing (`2–5×` faster clean/incremental builds on 500+ module iOS apps); enables remote caching | Requires explicit module boundaries (no implicit transitive header bleeding) and canonical normalized interface files |
| **C++20 Modules + Clang Dependency Scanning (`P1689R5`)** | Fast lexical pre-scanner extracts `import`/`export module` graph without full preprocessing; emits Thin BMI (Binary Module Interface) | Cuts `O(files × headers)` reparsing to `O(files + modules)` | BMI format must be stable across compiler flags or cache hits collapse |
| **Salsa / `rustc` Red-Green & Adapton** (Hammer et al., PLDI 2014; Matsakis, 2018–2025) | Memoized query DAG with **backdating / early cutoff** (stops propagation whenever a query's output hash is unchanged) | `< 10 ms` IDE recheck on huge workspaces | Daemon holds gigabytes of ASTs in RAM; stateless CLI tools need compact on-disk `.almeta` + `ifaceHash` instead |
| **Mold / LLD / Apple `ld_prime`** (Ueyama 2021–2025; Apple Xcode 15–26) | Parallel symbol resolution, concurrent relocation application, ICF, zero-copy `mmap` input `.o` files | Links **1,000+ `.o` files / 100 MB binaries in `80–300 ms`** (10× faster than GNU `ld`) | Linker is rarely the bottleneck until `> 2,000` tiny `.o` files create syscall/open storms — bundling per-package `.a`/fat-shard `.o` keeps link time `< 150 ms` |
| **Memory-Mapped Zero-Copy I/O & LPT Work-Stealing** | `mmap` read-only sources/CAS artifacts + Longest-Processing-Time (LPT) scheduling with `Atomic<u64>` work-stealing | Eliminates `read()` copies and eliminates `30–60%` tail-straggler latency on uneven module sizes | Crucial when 1 giant generated/UI module sits beside 500 small modules |

### 1.3 SOTA Scale Test Fixtures & Hermetic Multi-Dependency CI Harnesses

How Cargo, Bazel, Buck2, `uv`, and Swift test huge local+fetched graphs in CI **without flaky internet access**:
1. **Local Loopback Registries & Git/Tarball Fixtures:** Spin up an ephemeral in-process `127.0.0.1:<ephemeral_port>` HTTP/1.1+HTTP/2 static server serving pre-generated sparse index JSON + `.tar.gz` archives alongside local bare `git init --bare` repos and local `path = "../..."` workspace packages (`cargo-test-support`, `uv` integration suite, Bazel `bzlmod` local registry tests).
2. **Deterministic Synthetic DAG Generators:** Seeded PRNG (e.g. SplitMix64) generates reproducible graphs across canonical topologies:
   - *Deep Chain* (`P_0 → P_1 → ... → P_49`, testing pipelining overlap),
   - *Wide Fan-Out* (`App → 100 leaf packages`, testing parallel fetch + linking),
   - *Multi-Level Diamond* (`App → {B, C} → D`, plus **diamond version split** `B → D@1.2`, `C → D@2.0` AND semver unification `B → D@^1.1`, `C → D@^1.4` → `1.4`),
   - *Mixed Local + Fetched Transitive Graph* (`Workspace App` → local `path` `core_lib` → fetched HTTP tarball `http_codec` → fetched git repo `crypto_ext` → local override `[patch]`),
   - *Mega-Scale Monorepo* (`1,000 / 2,500 / 5,000 / 10,000` `.al` files across `50–100` packages).
3. **Adversarial Fault Injection Matrix:** Corrupt tarball byte / SHA-256 mismatch, symlink escape (`../../etc/passwd`) inside tarball, circular package dependency, diamond incompatible version conflict, offline `--frozen` cache miss, clock-skew (`mtime` rollback + content edit), and 1-file leaf / interior / root / `private`-field / `pub`-API incremental invalidation (asserting byte-exact parity with cold builds!).

### 1.4 Empirical Audit of `al` Today — Live Measurements & Exact Codebase Ceilings

#### Live Scale Probe on Apple M2 Pro (`~/.local/bin/al`, `diamond_chain` topology, 6 functions/file, ~600 B/file)

| Graph Size (`N` files) | `al resolve` | `al check` | `al build --fast` | `al build -O2 --cache` (Cold) | `al build -O2 --cache` (Warm Seal) |
|---:|---:|---:|---:|---:|---:|
| **`N = 100`** (`601` funs) | `8.6 ms` (`2.1 MB`) | `8.2 ms` (`6.7 MB`) | `53.9 ms` (`50.5 MB`) | `101.9 ms` (`68.4 MB`) | **`4.9 ms`** (`2.0 MB`, `0.40 ms` inner) |
| **`N = 400`** (`2,401` funs) | `12.6 ms` (`2.2 MB`) | `22.1 ms` (`18.4 MB`) | `74.5 ms` (`73.8 MB`) | `315.7 ms` (`86.7 MB`) | **`5.5 ms`** (`2.2 MB`, `1.10 ms` inner) |
| **`N = 800`** (`4,801` funs) | `21.2 ms` (`2.4 MB`) | `49.6 ms` (`32.8 MB`) | `114.0 ms` (`102.6 MB`) | *(omitted)* | *(omitted)* |
| **`N = 1,050`** (**CLIFF!**) | **`rc=0` SILENTLY DROPS `m_0..m_24`!** (`27.5 ms`) | **`rc=4` FAIL `296.9 ms`** (`E0102` on missing `m_24`!) | **`rc=4` FAIL `275.9 ms`** (`E0102`!) | **BROKEN** | **BROKEN** |

#### Complete Inventory of Hard Caps & Architectural Gaps in `compiler/driver/`

| Subsystem | Exact `file:line` | Current Hard Cap / Defect | Failure Mode at Scale |
| :--- | :--- | :--- | :--- |
| **File Count Ceiling** | `al_cli.al:462,464,465`, `al_fs.al:405,407,408,456`, `al_cli.al:349` | `pathOffs[1024]`, `order[1024]`, `srcMeta[2048]`, `fileMeta[8224]` (`1024*8`), `discoverGraph limit 1024` | **Hard crash / silent file drop at `N > 1,024` files!** (`al resolve` returns `rc=0` with missing root files!) |
| **Import Edge Ceiling** | `al_fs.al:406,453,454` | `edgeFrom[4096]`, `edgeTo[4096]`, `colIdx[4096]` | **Silent edge drop past `4,096` edges** (~`800` files × 6 imports), corrupting topological order! |
| **Source / Path Pool Ceilings** | `al_cli.al:461,463`, `al_fs.al:387` | `pathPool = 128 KiB`, `srcPool = 12 MiB`, `cand = 256 B` | Overflows at ~`600–900` realistic 15 KB files or deep workspace paths `> 255 B`! |
| **Symbol Table & AST Pools** | `al_cli.al:342-350` | `syms = 163,840 u64` (~`20,480` symbols max), `tokCap <= 8.3M`, `astCap <= 33.5M` | Overflows at ~`1,000–1,500` real files (`~15–25` syms/file); holds ALL files' AST+tokens in RAM simultaneously! |
| **Parallel Worker & Cache Ceilings (`SC-C4`)** | `al_fe_par.al:138..288`, `al_par.al:34..41`, `al_cache.al:273` | **16** hardcoded `1024`/`2048`/`4096` `UnsafeRawBuffer.makeSpan` caps + `al_fe_par.al:259` `bcur[9] = idx *% 1024` + `al_cache.al:273` `limit 1024` | Immediate OOB/memory corruption in `-j 8` parallel front-end, codegen, and cache workers past file `1,023`! |
| **O(N²) Driver Bottlenecks** | `al_fs.al:360`, `al_llvm.al:220`, `al_par.al:101` | `findExistingPath` linear `O(V·E)`; `buildShardModuleWithApi` calls `declareFileFns` over **ALL `N` files** per shard (`O(N²)`!); global `hashApiTable` busts 100% of shards | At `N = 1,000` shards, `declareFileFns` runs `1,000,000×`; any `pub` edit anywhere rebuilds 100% of packages! |
| **Merkle Seal Limits** | `al_seal.al:35,115,147` | `256 KiB` seal buffer (~`2,500` files max), `4 MiB` `hashOutFile` cap, **Linux ARM64 `stat` offset bug** (`st[11..12]` is x86-64 `st_mtim`, on `aarch64` `st_mtim` is `st[9..10]`!) | Silently disables Merkle seals for binaries `>= 4 MiB` or `> 2,500` files; wrong `mtime` on Linux ARM64! |
| **Dependency Management (`SC-C7`)** | `al_project.al:171`, `al_pkg.al:100`, `al_fs.al:253` vs `std/tools/pkg*.al` (`902` LOC) & `compiler/verify/manifest_caps.al` (`312` LOC) | Driver (`al_project.al`/`al_fs.al`) only reads `[package]` and flat `<pkg>/deps/<imp>/src/lib.al` (**zero wired `[dependencies]`/`[workspace]`/`al.lock`/fetcher/CAS**), even though `1,214` LOC of `proven mod` SemVer/`AL-SEC-36` capability attenuation/lockfile code ALREADY exists in `std/tools/pkg*.al` + `compiler/verify/manifest_caps.al`! | Driver cannot build multi-package local+fetched workspaces or diamond graphs, and risks split-brain manifest/capability schemas unless unified with `std/tools/pkg*.al` + `manifest_caps.al`! |
| **Namespace, Type Identity & Weak Linkage (`SC-C3`, `SC-C5`, `SC-C6`)** | `compiler/sema/symbols_index.al`, `compiler/emit/llvm_ast.al`, `compiler/driver/al_capi*.al` | Flat module names (`mod utils`), un-package-mangled symbols (`utils__foo`), no `pkgIdHash` in nominal type IDs, and **zero `linkonce_odr`/`weak_odr` linkage** | Two transitive deps defining `mod utils` or `D@1.2`+`D@2.0` collide fatally; shared cross-package generics crash `ld_prime` with duplicate symbols! |
| **Scale & Multi-Dep Tests** | `scripts/test_inc_cache_soundness.sh` (`211` LOC) | Single 20-file flat package, 0 workspaces, 0 fetched deps, 0 diamonds, 0 scale tests | **100% blind** to `> 1,024`-file cliffs, diamond version splits, fetch/CAS security, and multi-package cache bugs! |

---

## Pass 2 — Challenge of Pass 1 + Widening Across Paradigms

### 2.1 Challenging Seven SOTA & `al` Assumptions

#### Challenge 1 — "PubGrub is always superior to Go MVS (or vice versa)" — **FALSE!**
- **Attack on pure MVS:** Go's MVS prevents upper-bound version constraints (`< 2.0`) and forces *every* breaking upgrade to duplicate import paths (`foo/v2`), which breaks when a security vulnerability in `bar@1.2.0` needs a quick constraint bump `>= 1.2.4` across a 100-package graph—and MVS produces weaker conflict explanations when incompatible capabilities/targets clash.
- **Attack on unconstrained PubGrub:** Cargo/Python PubGrub resolves *maximal* versions by default, causing **silent dependency drift** between cold installs unless a lockfile is strictly enforced, and full feature-matrix PubGrub adds solver complexity.
- **Widening — Hybrid "MVS-Default + PubGrub-Lite Conflict Diagnostics + Mandatory `al.lock`":**
  - Default resolution picks the **minimal compatible version** (Go MVS predictability & zero surprise upgrades!) while supporting standard SemVer constraints (`^1.2`, `>= 1.2, < 2.0`), **major-version coexistence** (`foo@1` and `foo@2` side-by-side via package-scoped mangling!), and **PubGrub incompatibility derivation trees** strictly for producing crystal-clear conflict error diagnostics when constraints clash!
  - `al.lock` pins exact versions, commit SHAs, content-addressed tree SHA-256 digests, and capability manifests; CI runs with `--frozen` (zero network, 100% reproducible).

#### Challenge 2 — "We can just bump `1024 → 16384` in `al_cli.al` and keep single-process whole-graph AST compilation" — **DISASTROUS AT 10,000 FILES!**
- **Quantitative Refutation:** Look at `al_cli.al:342-352`: today `al` allocates `srcPool + tokPool + astPool + extPool + binPool + syms` for **every file in the entire transitive dependency closure in one single process**.
  - At `10,000` realistic files (`15 KB` avg = `150 MB` source): `tokPool` ≈ `600 MB`, `astPool` ≈ `1.2 GB`, `extPool` ≈ `600 MB`, `binPool` ≈ `400 MB`, `LLVM` modules ≈ `1.5 GB` → **`> 4.5 GiB` Peak RSS**, OOMing CI runners and killing incremental compile speed because *every* rebuild re-parses all `10,000` files from scratch!
  - Furthermore, `buildShardModuleWithApi` (`al_llvm.al:220`) running `declareFileFns` over all `N` files per shard scales as **$O(N^2)$** (`100M` declarations at `N = 10,000`!).
- **Widening — Package-Level Pipelined Compilation via Binary `.almeta` Interfaces (`rustc` `.rmeta` + Swift Explicit Modules):**
  - Compile **one package at a time** (in parallel across independent packages of the DAG!), NOT one monolithic 10,000-file soup!
  - Each package `P` reads ONLY its own source files + the tiny binary **`.almeta`** interface files of its direct/transitive dependencies (`~20–200 KB` per package instead of megabytes of dependency ASTs!), immediately writes `P.almeta` after front-end/check (`< 15 ms`), and **immediately unblocks downstream packages** while `P`'s LLVM/TPDE backend emits `P.a` (or sharded `.o`s) concurrently!
  - Memory scales with **largest single package (`< 200 MB` RSS)**, NOT total monorepo size (`10,000` files across `100` packages stays **`< 450 MB` peak RSS**!).

#### Challenge 3 — "Flat module names (`mod utils`) work fine with `/deps/`" — **IMPOSSIBLE FOR REAL ECOSYSTEMS!**
- **Attack:** In a 100-package graph, Package `A` (fetched HTTP client) and Package `B` (local analytics lib) will inevitably both contain `src/util.al` (`mod util`), or `A` depends on `json@1.4` while `B` depends on `json@2.1` (diamond version split). Under `al`'s current flat `mod` namespace and un-prefixed `util__parse` symbol mangling, **every non-trivial transitive graph suffers fatal module-path, nominal-type, and linker symbol collisions**!
- **Widening — ISO C11-Legal Package-Qualified Symbol Mangling, Nominal Type Identity & Strict Non-Phantom Visibility (`SC-C3`, `SC-C6`):**
  - Every package instance in the resolved graph has a canonical 64-bit package digest `pkg16 = hex64(SHA256(name || ver || source || tree_sha256))` (16 lowercase hex chars, collision-free past `10^5` packages).
  - **Zero Phantom Dependencies:** Package `P` may ONLY `use` its own modules, `al.std.*`, and packages **explicitly declared in `P`'s own `[dependencies]`** (never accidentally importing transitive dep `D` through `B`!).
  - **Strictly ISO C11-Legal Length-Prefixed Mangling (`SC-C3`):** `$` is rejected by `clang -std=c11 -Wpedantic -Werror` (`-Wdollar-in-identifier-extension`) and un-escaped `_` collides (`a_b` + `c` vs `a` + `b_c`). Therefore ALL package-scoped symbols (functions, `static` globals, TLS variables, and monomorphized generic instances) use strictly `[a-zA-Z0-9_]` length-prefixed mangling with no reserved leading `_A`/`__`: **`al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>`**! `json@1.4` and `json@2.1` coexist in the same binary and pass `clang -std=c11 -Wpedantic -Werror` cleanly, while `@export("C")` retains unmangled C ABI names (and rejects duplicate `@export` symbols across the graph before linking!).
  - **Nominal Type Identity (`SC-C6`):** Every nominal `struct`/`enum`/`protocol` in `SemaTable` folds `pkgIdHash` into its type ID, making cross-version type transmutation (`D@1.2.Token` passed where `D@2.0.Token` is expected) a **compile-time type error**!

#### Challenge 4 — "Copying fetched packages into `<project>/deps/` is simple and safe" — **SLOW & DISK-WASTEFUL!**
- **Attack:** Copying 100 fetched packages across 10 local workspaces duplicates gigabytes of source & `.o`/`.almeta` artifacts and burns seconds on disk I/O + `tar` extraction.
- **Widening — Global Immutable CAS (`~/.cache/al/cas/v1/<sha256>`) + APFS `clonefile` / Linux `FICLONE` CoW Reflinks (`uv` + Zig + Nix):**
  - Fetched tarballs/git snapshots are extracted **once** into an immutable, read-only (`0555`/`0444`) global CAS directory verified by SHA-256 tree digest (`O_NOFOLLOW` + strict zip-slip/symlink/device-node/case-collision rejection!).
  - Local workspaces reference CAS paths directly via `mmap` (zero copy!) or materialize via CoW reflinks (`clonefile(2)` on macOS APFS / `FICLONE` on Linux, falling back to copy — never writable hardlinks!) in **`< 2 ms`**.
  - Compiled artifacts (`.almeta`, `.o`/`.a`, `.alcert`) also live in Global CAS keyed by `(toolchain_hash, pkg_src_tree_sha256, dep_almeta_hashes, opt_flags, target_triple)` — so **every workspace on the machine shares compiled fetched dependencies with `0 ms` rebuild!**

#### Challenge 5 — "Scale & dependency tests can fetch from GitHub/crates/internet in CI" — **UNACCEPTABLE!**
- **Attack:** Any CI test hitting the live internet flakes on DNS/TLS/rate limits, breaks air-gapped developer builds, and cannot deterministically test adversarial attacks (corrupt SHA-256 tarballs, HTTP 500 retries, zip-slip symlinks, diamond version splits).
- **Widening — 100% Hermetic Local Loopback Registry + Bare Git + Workspace Harness:**
  - Every scale and multi-dependency test runs **100% offline** using an ephemeral Python/pure-`al` loopback HTTP server (`127.0.0.1:0`) serving sparse index metadata + `.tar.gz` packages + local `file://` bare git repos + local `path` workspace members — reproducible in any sandbox with **zero network calls**!

#### Challenge 6 — "Linker time is negligible at 10,000 files" — **FALSE IF YOU LINK 10,000 TINY `.o` FILES!**
- **Attack:** Passing `10,000` individual `.o` files to `ld_prime`/`lld` triggers `10,000+` `open()`/`stat()`/`mmap()` syscalls and bloated link command lines (`@objs.txt`).
- **Widening — Per-Package Archive (`.a`) / Coalesced Shards:** Each cached package emits a single indexed archive `lib<pkgId>.a` (or 1–8 coalesced `.o` shards for huge packages), so linking a 100-package / 10,000-file application passes only **`~100` files** to `ld_prime`/`lld` (`< 120 ms` link!).

#### Challenge 7 — "Supply-chain security of fetched packages is an afterthought" — **FATAL FOR A `proven mod` LANGUAGE!**
- **Attack:** Cargo/npm/PyPI allow any transitive fetched dependency to silently execute arbitrary `unsafe` FFI, spawn processes, or exfiltrate `~/.ssh` at build time (`build.rs`) or runtime!
- **Widening — Zero Build Scripts + Declarative Capability Gating Across Fetched Packages:**
  - `al` has **no arbitrary `build.rs` code execution at fetch/build time**!
  - Every fetched dependency's `[capabilities]` (`caps = []`, `ffi_symbols = []`) and `proven mod` / `EffectLattice` status are verified **before linking** — a fetched JSON or crypto package declaring `proven mod` CANNOT sneak in `native fun` / `unsafe` / `io.net`!

---

## Pass 3 — Challenge of Pass 2 + Deepening (Exact Data Structures, Algorithms & Test Harness Design)

Pass 2's architecture must still honor `al`'s strict engineering invariants:
- **Zero-daemon CLI** (no 4 GiB Buck2/Salsa background server!),
- **Zero-Swift pure-`al` implementation** (`proven mod` where pure, strict C11-seed-safe in `compiler/`),
- **`< 512 MB` Peak RSS even at `10,000` files / `100` packages**,
- **Zero regression on small builds** (tiny 1-file `al check` must stay `< 5 ms`, warm Merkle seal `< 5 ms`).

### 3.1 Exact Manifest (`al.toml`) & Lockfile (`al.lock`) Specification

#### `al.toml` (Single Package or Workspace Root)
```toml
[package]
name = "acme_server"
version = "1.2.0"
edition = "2026"
entry = "src/main.al"          # or lib = "src/lib.al"

[workspace]
members = ["crates/core", "crates/http", "apps/server"]

[dependencies]
# 1. Local path dependency (workspace member or monorepo sibling)
acme_core = { path = "../core" }
# 2. Registry SemVer dependency (sparse HTTP index + tarball in Global CAS)
al_json   = { version = "^2.1", registry = "default" }
# 3. Git dependency (pinned tag/rev + verified tree SHA-256 in al.lock)
fast_hash = { git = "https://example.org/fast_hash.git", tag = "v0.4.2" }
# 4. Direct content-addressed tarball URL (Zig-style zero-registry fetch)
zlib_al   = { url = "https://example.org/zlib_al-1.3.tar.gz", sha256 = "e3b0c442..." }

[patch.default]
# Local override for debugging a transitive fetched dependency!
al_json = { path = "../local_al_json" }

[capabilities]
# Unified with compiler/verify/manifest_caps.al + std/tools/pkg.al (AL-SEC-36 greatest-fixpoint attenuation!)
# NEVER grant by bare package name alone — pin by `(name, compatBucket)` or `tree_sha256`!
allow = ["io"]
ffi_symbols = []

[capabilities.grants]
"zlib_al@^1.3" = { allow = ["unsafe"], tree_sha256 = "e3b0c442..." }
"acme_core@path:../core" = { allow = ["io"] }
```

#### `al.lock` (Deterministic, Sorted, Cryptographically Pinned, v1 — Reconciled with `std/tools/pkg_lock.al`)
```toml
version = 1
root_merkle = "sha256:9f86d081..."

[[package]]
name = "al_json"
version = "2.1.3"
compat_bucket = "2.0.0"                # 0.x -> "0.<minor>.0", 0.0.x -> "0.0.<patch>"
source = "registry+https://index.al-lang.org"
archive_sha256 = "sha256:4a7d1ed4..."
tree_sha256 = "sha256:b94d27b9..."     # canonical sorted-path Merkle hash (rejecting case-folded/NFD dups!)
max_effects = "no_alloc,no_recursion"  # verified EffectLattice + AL-SEC-36 attenuated ceiling
deps = ["al_utf8@1.0.2"]
```
- **Single Unified Package/Capability Implementation (`SC-C7`):** Reconcile the existing `1,214` LOC in `std/tools/pkg*.al` (`pkg.al` `AL-SEC-36` greatest-fixpoint diamond capability attenuator `eff[v] = ⋂_{u -> v} (eff[u] & grant[u -> v])`, `pkg_manifest.al`, `pkg_lock.al`, `pkg_sbom.al`) and `compiler/verify/manifest_caps.al` into ONE C11-seed-safe core (`compiler/pkg/`) delegated to by thin `@inline(always)` facades in `std/tools/pkg*.al` (eliminating duplicate parsers and schema clashes!).
- **Why BOTH `archive_sha256` AND `tree_sha256`?** `archive_sha256` authenticates the download immediately; `tree_sha256` (Zig-style canonical content hash of `(relpath, byte_len, bytes)` sorted lexicographically, ignoring tar `mtime`/uid/gid/gzip header drift, and failing closed on ASCII/Unicode case-folded or NFD duplicate paths per `SC-C8`!) guarantees **identical CAS keys** whether the package came from a tarball, a git commit, or a local workspace path!

### 3.2 Hybrid Resolver Algorithm (MVS-Ordered Bounded PubGrub + `0.x` Compat Buckets — Closing `SC-C6`)

1. **Data Structures (Flat SoA, bounded RAM, zero recursion):**
   - `PkgNode[0..P)`: `(nameHash, pkgIdHash, verMajor, verMinor, verPatch, compatBucket, sourceKind, treeSha256[32], depOff, depCnt)`.
   - `Constraint[0..E)`: `(fromPkg, targetNameHash, compatBucket, minVer, maxVer, isExact, sourceSpan)`.
2. **Resolution Rules:**
   - **SemVer 2.0 Compatibility Buckets (`compatBucket(major, minor, patch)`, Closing `SC-C6`):**
     - `major > 0` → `(major, 0, 0)` (so `^1.2` and `^1.5` unify in bucket `1.0.0`, while `^2.0` lives in bucket `2.0.0`).
     - `major == 0 && minor > 0` → `(0, minor, 0)` (so `^0.1.x` and `^0.2.x` occupy **distinct** breaking buckets!).
     - `major == 0 && minor == 0` → `(0, 0, patch)` (exact pin per SemVer/Cargo!).
   - **MVS-Ordered Bounded PubGrub (`SC-C6`):** Candidates within each `(name, compatBucket)` are tried in **minimal-version-first (MVS) order** — preserving Go MVS predictability on conflict-free graphs — while supporting **bounded CDCL backtracking** on satisfiable transitive upper-bound graphs (`A@1.0 -> D<1.5`, `B@1.0 -> D@^1.6`, `B@1.1 -> D@^1.4` resolves cleanly to `(A@1.0, B@1.1, D@1.4)`!) and producing exact PubGrub incompatibility derivation chains when truly unsatisfiable (`error[E0402]`).
   - **Cross-Bucket Coexistence + Nominal Type Separation (`SC-C3`, `SC-C6`):** Distinct `(name, compatBucket)` packages coexist via ISO C11-legal mangling `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>`, AND every nominal `struct`/`enum`/`protocol` in `SemaTable` folds `pkgIdHash` into its type ID (rejecting cross-version type transmutation `D@1.2.Token` vs `D@2.0.Token` at compile time, and rejecting duplicate `@export("C")` symbols across packages before link!).
   - **Cycle Detection (`O(P + E)` Kahn Topo Sort):** Any package cycle fails immediately with `E0401: cyclic package dependency: A -> B -> C -> A`.
   - **Local Path & `[patch]` Precedence:** `[patch]` redirects all matching `(name, compatBucket)` edges to the local path (marking `source = "path"` and computing live `tree_sha256`).

### 3.3 Hardened Parallel Fetcher, Git-Archive Security & Atomic Global CAS (`~/.cache/al/cas/v1/`, Closing `SC-C8`, `SC-C9`, `SC-C10`)

```text
~/.cache/al/cas/v1/
├── index/<registry_hash>/<prefix>/<pkg>.json   # sparse index cache (ETag / If-None-Match)
├── src/<tree_sha256>/                          # immutable extracted source tree (verified, 0555/0444)
├── obj/<artifact_key_sha256>/                  # ATOMIC directory commit via rename(2) + per-key flock!
│   ├── pkg.almeta                              # binary interface + ifaceHash + EffectLattice summary
│   ├── pkg.a                                   # compiled package archive (linkonce_odr / N_WEAK_DEF)
│   ├── pkg.alcert                              # local source-VC AlCert bundle (generated locally!)
│   └── manifest.sha256                         # single atomic SHA-256 manifest covering all 3 files!
├── locks/<key>.lock                            # per-key flock(2) coalescing concurrent multi-process builds
└── tmp/                                        # exclusive O_CREAT|O_EXCL|O_NOFOLLOW staging dirs
```

- **ONE Unified Hardened Extractor for BOTH Tarballs AND Git (`SC-C8`, `SC-C10`):**
  - **Git Hardening (`SC-C10`):** Never run unrestricted `git clone`/`checkout` on untrusted repos! Fetch/extract strictly via:
    `git -c core.hooksPath=/dev/null -c core.symlinks=false -c core.fsmonitor=false -c filter.lfs.smudge= -c filter.lfs.process= -c protocol.ext.allow=never -c submodule.recurse=false archive --format=tar <rev>`
    piped straight into the **exact same hardened tarball extractor** so tarballs and git repos share ONE single security boundary (zero hooks, zero LFS filters, zero `.gitmodules` offline leaks, zero git symlinks!).
  - **Safe Extraction & APFS Case-Collision Rejection (`SC-C8`):** Extract into `tmp/<unique>` strictly rejecting: absolute paths (`/`), `..` components, symlinks/hardlinks/FIFOs/device nodes, archive bombs (`> 64 MiB` unpacked or `> 4,096` files per package), non-UTF-8 paths, and **ASCII/Unicode case-folded or NFD duplicate paths** (`Util.al` + `util.al` rejected both during extraction AND during `tree_sha256` hashing!).
  - Verify `tree_sha256` in constant-time (`ConstantTime.eqBytes`), set read-only permissions, and atomically `rename(2)` into `src/<tree_sha256>`.
- **Race-Free Atomic CAS Commits, Safe Vendoring & Eviction GC (`SC-C9`):**
  - **No Split-File `.a`/`.a.sha256` Race:** Acquire per-key `flock(locks/<key>.lock)`, write `pkg.almeta` + `pkg.a` + `pkg.alcert` + `manifest.sha256` into `tmp/<unique>/`, `fsync`, and atomically `rename(2)` the complete directory into `obj/<key>/`! Readers see either a complete verified bundle or a clean miss — **zero concurrent TOCTOU races**!
  - **Zero-Copy Reads & Safe `al pkg vendor`:** Compiler reads CAS sources directly via `mmap(PROT_READ, MAP_PRIVATE)`. For `al pkg vendor`, use CoW reflinks (**APFS `clonefile(2)`** on macOS / **`FICLONE`** on Linux) falling back to a plain copy (**NEVER writable hardlinks** that could mutate Global CAS!).
  - **CAS Garbage Collection (`SC-C9`):** Ship `al cache gc --max-size <GB> --max-age <days>` using an LRU `.atime` touch-file, safely restoring `u+w` before unlinking evicted `0555` CAS directories so SSDs never fill and `al cache clean` never hits `EACCES`.
- **Parallel Fetch & Offline Modes:** Bounded 8-worker HTTP/2 fetch pool with exponential backoff on 5xx, strict TLS, `--offline` (zero sockets; fails closed `E0403` on miss), and `--frozen`/`--locked` (refuses to alter `al.lock` or accept `tree_sha256` drift).

### 3.4 Breaking the `1,024`-File Cliff, Parallel Worker Caps & Pipelined `.almeta` Compilation (Closing `SC-C4`, `SC-C5`)

#### Step 1 — Eliminate ALL Fixed `1,024` / `2,048` / `4,096` / `12 MiB` Caps Across Every Driver File (`P0`, Closing `SC-C4`)
- Replace ALL fixed caps across `al_cli.al`, `al_fs.al`, `al_seal.al`, **`al_fe_par.al` (`lines 138..288`), `al_par.al` (`lines 34..41`), and `al_cache.al` (`line 273`)**:
  - Replace fixed stack arrays (`pathOffs[1024]`, `order[1024]`, `srcMeta[2048]`, `fileMeta[8224]`, `rowPtr[1026]`, `colIdx[4096]`, `edgeFrom/To[4096]`) with growable heap slabs (`2×` geometric growth) and a dedicated `DriverCtx` struct carrying exact dynamic `(fileCap, metaCap, tokCap, astCap, extCap, binCap)`.
  - Pass `DriverCtx` into `al_fe_par.al` and `al_par.al` — eliminating **all 16 hardcoded `makeSpan(..., 1024/2048/4096)` calls**, removing `bcur[9] = (idx as u32) *% 1024` (`al_fe_par.al:259`), and removing `al_cache.al:273`'s `limit 1024`!
- Replace `findExistingPath` linear scan (`al_fs.al:360`) with an open-addressed 64-bit FNV-1a path hash table (`O(V + E)`), replace full-lex `discoverGraph` with a 40-LOC header-only `use` scanner, fix `DriverSeal` (`al_seal.al:35,115,147`: dynamic seal buffer, 64 KiB streaming `hashOutFile`, and Linux ARM64 `struct stat` `st_mtim` offsets `st[9..10]`), and replace `al_llvm.al:220`'s `O(N²)` `declareFileFns` loop with a per-shard referenced-symbol bitset (`66×` fewer declarations at `N = 1,000`).

#### Step 2 — Binary `.almeta` Interface, Weak-ODR Generic Linkage & Cross-Package Pipelining (`P1`, Closing `SC-C5`)
```text
Binary .almeta Format (flat, mmap-ready, ~8–64 KiB per package):
  Header (64 B): magic "ALMT", version u32, pkgIdHash u64, ifaceHash[32], effectSummary u32,
                 symCount u32, layoutCount u32, inlineBodyBytes u32, certBytes u32
  Section 1: Canonical SemaTable entries for `pub` symbols (ISO C11 mangled `al0_<pkg16>_...` + exact SemaLayout)
  Section 2: `pub struct`/`pub enum` layouts (ALL pub+private fields + pkgIdHash nominal ID + symHasSecretBit + Codable tags)
  Section 3: Normalized AL-MIR bodies ONLY for `pub` generics, `@inline(always)`, `pub macro`s
  Section 4: EffectLattice + AL-SEC-36 capability summary + local `AlCert` source-VC receipts
```
- **Weak/COMDAT Linkage for Shared Cross-Package Generics (`SC-C5`):** Whenever downstream packages `B` and `C` both instantiate `CoreD.List<i64>` (or non-inlined `@inline(always)` helpers) from `CoreD.almeta` Section 3:
  1. **LLVM:** Emit with **`LLVMLinkOnceODRLinkage` (`linkonce_odr`)** (or `weak_odr` COMDAT) so `ld_prime`/`lld` deduplicates cleanly.
  2. **Pure-`al` TPDE:** Emit Mach-O **`N_WEAK_DEF`** / ELF **`STB_WEAK`** (`SHT_GROUP` COMDAT).
  3. **C11 (`al emit-c`):** Emit **`static inline`** (or single-TU dedup keyed by mangled symbol hash).
  - **Generic/Inline Caller-Site Re-Verification (`SC-C1`):** Instantiations expanded from `.almeta` Section 3 are ALWAYS re-checked by `OwnershipCheck` + `EffectLattice` + `SpecVerifier` at the caller's concrete type arguments (e.g., catching `Dict<NonSendable, V>` or allocating `hash()` inside a `no_alloc` caller!).

**Pipelined DAG Execution (`DriverPkgScheduler`, bounded `W = min(cores, 8)` workers):**
```text
Time ────────────────────────────────────────────────────────────────────────▶
Pkg D (root)  : [FE + Check + Emit D.almeta] ──▶ [LLVM/TPDE Codegen → libD.a]
Pkg B (dep D) :            (unblocked!) ──▶ [FE + Check + B.almeta] ──▶ [Codegen → libB.a]
Pkg C (dep D) :            (unblocked!) ──▶ [FE + Check + C.almeta] ──▶ [Codegen → libC.a]
Pkg A (app)   :                                  (unblocked!) ──▶ [FE + Check] ──▶ [Codegen] ──▶ [ld_prime]
```
- **Memory Ceiling Guarantee (`< 512 MB` RSS at `10,000` realistic files / `100` packages):** Each package worker holds ONLY its own `srcPool`/`tokPool`/`astPool` (`10–35 MB`) + `mmap`'d `.almeta` headers of its dependencies (`< 5 MB`), freeing all AST/token pools immediately upon emitting `obj/<key>/`.
- **Per-Package Early Cutoff (`CH-10` Soundness):** If package `D` gets a non-inline body edit, `D.ifaceHash == prev_D.ifaceHash` cancels recompilation of `B`, `C`, and `A` completely, jumping straight to `ld_prime` linking (`< 150–400 ms`).

### 3.5 Complete Reproducible Scale & Multi-Dependency Test, Fixture & Benchmark Suite (`19` Mandatory Cases, Closing `SC-C11`, `SC-C12`)

To eliminate our current blind spot ("zero tests/fixtures for huge multi-dep local+fetched projects"), we specify a **100% hermetic, offline, deterministic test suite** in `fixtures/scale/` + `scripts/test_huge_deps.sh`:

#### Realistic Corpus Mandate (`SC-C11`)
`scripts/gen_scale_graph.py` MUST NOT generate `600 B` toy stubs! For scale tiers **`S13–S15`**, every generated package MUST use a **realistic systems-code mix**:
- **`4–12 KB/file` average** (`>= 40–100 MB` total source at `S15`, matching real `al` monorepos),
- **`>= 20%` `proven mod` files** with real `requires`/`ensures`/`Span` bounds VCs,
- **`>= 10%` cross-package generic instantiations** (`List<T>`, `Dict<K, V>`) + `@derive(Equatable, Hashable)` + structs/enums/switches + transitive `al.std.*` imports,
- **Full Telemetry Reporting:** Separately log `al check`, `al verify --auto`, `al build --fast`, `al build -O2`, Peak RSS (`/usr/bin/time -l`), and linker-only (`ld_prime`) wall time!

#### Directory Layout (`fixtures/scale/` + `scripts/test_huge_deps.sh`)
```text
scripts/
├── test_huge_deps.sh               # Master CI harness (fast tier <20s for gate.sh; --mega tier for nightly)
└── gen_scale_graph.py              # Deterministic SplitMix64 realistic-density DAG + loopback HTTP/tarball/git fixture generator
fixtures/scale/
├── README.md                       # Topology specs, expected checksums, RSS/latency budgets
├── local_workspace/                # Checked-in 6-pkg local workspace (diamond + path + [patch] + proven mod)
└── fault_tarballs/                 # Tiny (<4 KB) adversarial fixtures: zip-slip, symlink, case-collision, bad-sha256, cycle
```

#### Mandatory Test Matrix (`19` Orthogonal Cases — Fast CI Tier `< 20 s` + Nightly Mega Tier)

| # | Test Case | Graph Topology & Source Mix | What It Proves / Catches | Hard Acceptance Target |
|---|---|---|---|---|
| **S1** | **Local Multi-Pkg Workspace Diamond** | `App → {LibB, LibC} → CoreD` (4 local `path` packages) | Workspace discovery, zero phantom deps, topological order, runtime checksum parity | `rc=0`, exact runtime checksum |
| **S2** | **Fetched HTTP Tarball + Sparse Index** | Local loopback `127.0.0.1` HTTP server serving 8 transitive `.tar.gz` packages | Parallel HTTP fetch, Global CAS population, `al.lock` generation (`archive_sha256` + `tree_sha256`) | `rc=0`, second run `100%` CAS hit (`0` HTTP reqs) |
| **S3** | **Fetched Local Bare Git Repo (`tag`/`rev`)** | Local `file://` bare git repo (incl. adversarial hook/symlink check) + transitive HTTP tarball | Hardened `git archive` piped into tarball extractor, `tree_sha256` parity, zero hook/submodule execution | `rc=0`, identical `tree_sha256`, `0` hooks run |
| **S4** | **Mixed Local + Fetched Transitive Chain** | `Workspace App` → `LocalMid` (path) → `HttpCodec` (tarball) → `GitCrypto` (git) → `CoreUtils` (tarball) | End-to-end mixed local/fetched resolution, cross-boundary `proven mod` & `SemaLayout` parity | `rc=0`, cold & warm identical exit code |
| **S5** | **Diamond SemVer Unification (Same Bucket + `0.x`)** | `App → {B (^1.1), C (^1.4)} → D` + `0.1` vs `0.2` distinct bucket + satisfiable transitive `< maxVer` backtrack | MVS-ordered PubGrub selects **`D@1.4.0`**, keeps `0.1`/`0.2` separate, and backtracks cleanly on `< maxVer` | `al.lock` pins exact versions, `rc=0` |
| **S6** | **Diamond Major-Version Split (Coexistence)** | `App → {B (D@^1.2), C (D@^2.0)}` (both define `mod util; pub fun ver() -> i32`) | ISO C11-legal mangling `al0_<pkg16>_...`, **zero linker collision**, returns `1 + 2 = 3`! | `rc=0`, runtime exit `3` |
| **S7** | **Local `[patch]` Override of Transitive Fetched Dep** | Override transitive fetched `GitCrypto` with local `../patched_crypto` | `[patch]` redirects transitive edge, changes runtime checksum, restores cleanly when removed | `rc=0`, patched output verified |
| **S8** | **Offline `--frozen` Hermeticity** | Stop loopback HTTP server, run `al build --offline --frozen` from warm CAS | Zero network syscalls, 100% offline reproducible build; fails closed (`E0403`) on cold CAS miss | Warm `rc=0`, cold `rc != 0` |
| **S9** | **Adversarial Fault Injection (`6` Attacks, incl. `SC-C8`)** | (a) 1-byte tampered tarball (`tree_sha256`), (b) zip-slip `../../evil.al`, (c) symlink in tarball, (d) **APFS case-collision (`Util.al` + `util.al`)**, (e) cycle `A→B→C→A`, (f) unsatisfiable diamond | Every attack **rejected fail-closed** (`E0401`/`E0402`/`E0404`) and `0` files written outside staging! | `6/6` rejected cleanly |
| **S10** | **Phantom-Dependency Rejection** | `App` depends on `B` (`B` depends on `D`); `App` tries `use D` without declaring `D` | Enforces strict non-phantom isolation (pnpm/Cargo/Bazel discipline) | Rejected with `E0405` |
| **S11** | **Supply-Chain Capability Firewall (`AL-SEC-36`)** | Fetched dep `evil_json` tries `native fun`/`unsafe` OR major-split `zlib_al@2.0` tries inheriting `zlib_al@^1.3`'s grant | `EffectLattice` + `AL-SEC-36` greatest-fixpoint blocks unaudited `unsafe`/IO & cross-major privilege escalation | Rejected at build/verify (`E0210`) |
| **S12** | **Incremental Soundness Across Multi-Pkg Edits** | On 20-pkg / 200-file mixed graph, mutate: (a) leaf body, (b) root non-inline body (early cutoff!), (c) `private` field of `pub struct`, (d) `@inline(always)` / generic body, (e) `pub enum` case, (f) clock-skew (`touch -t` backward + edit) | Every mutation produces **byte-for-byte identical binary** to clean cold build; (b) triggers early cutoff (`1/20` pkgs rebuilt!) | `6/6` byte-exact parity + early cutoff hit |
| **S13** | **Scale Tier 1 — `1,500` Realistic Files / `30` Pkgs (Fast CI)** | Mixed 15 local + 15 fetched (`4–12 KB/file`, `>=20% proven`, `>=10%` generics, `>6,000` edges) | Proves removal of `1,024`/`4,096` + `al_fe_par`/`al_par` caps, pipelined build, warm seal, 1-file edit | Cold `--fast` `< 1.5 s`, cold `-O2` `< 8 s`, 1-file edit `< 200 ms`, warm `< 15 ms`, RSS `< 300 MB` |
| **S14** | **Scale Tier 2 — `5,000` Realistic Files / `60` Pkgs (Nightly)** | 30 local workspace + 30 fetched (`4–12 KB/file`, `>=20% proven`, generics, `al.std.*`) | Stress-tests `.almeta` pipelining, Global CAS, `ld_prime` archive link, `>4 MiB` streaming seal | Cold `--fast` `< 4.5 s`, cold `-O2` `< 25 s`, 1-file edit `< 300 ms`, warm `< 25 ms`, RSS `< 420 MB` |
| **S15** | **Scale Tier 3 — `10,000` Realistic Files / `100` Pkgs (Mega)** | 50 local monorepo + 50 fetched (`40–100 MB` realistic source, `>=20% proven`, generics) | Proves sub-512 MB bounded RSS via per-package pool deallocation & pipelined `.almeta`! | Cold `--fast` `< 9 s`, 1-file edit `< 450 ms`, warm `< 40 ms`, **Peak RSS `< 512 MB`** |
| **S16** | **3-Backend Parity at Scale (`-Wpedantic` C11)** | Run S4 + S6 under `al build -O2`, `al build --fast`, and `al emit-c` (`clang -std=c11 -Wpedantic -Werror`) | Proves ISO C11-legal mangling (`al0_...`, zero `$`) & cross-pkg `SemaLayout` match bit-for-bit across all 3 backends | `3/3` identical runtime checksums, `0` `-Wpedantic` errors |
| **S17** | **Concurrent 4-Process Cold-CAS Stress (`SC-C12`)** | Launch `4` parallel `al build` processes simultaneously against an empty Global CAS on a 20-pkg graph | Verifies `flock` + atomic directory `rename(2)` CAS commits (`SC-C9`) | `4/4` `rc=0`, `0` sidecar races, byte-identical binaries |
| **S18** | **Pathological Filesystem & In-Place Edit Suite (`SC-C2`, `SC-C12`)** | Deep workspace path **`> 260` bytes**, spaces in workspace dir, AND **in-place file edit (`O_WRONLY\|O_TRUNC`, zero `dir_mtime` change)** | Proves removal of `cand[256]` cap & proves hierarchical seal NEVER misses in-place edits! | `rc=0` on `>260B` paths; in-place edit busts seal cleanly |
| **S19** | **Shared Generics, Cross-Version Type Safety & `@export` Collision (`SC-C5`, `SC-C6`, `SC-C12`)** | (a) `B` & `C` both instantiate `CoreD.List<i64>` (`linkonce_odr`/`N_WEAK_DEF`); (b) `App` passes `D@1.2.Token` to `C(D@2.0.Token)`; (c) `D@1.2` & `D@2.0` both declare `@export("C") fun collide()` | (a) links & runs cleanly with `0` duplicate symbols; (b) rejected with cross-version type error; (c) rejected pre-link | (a) PASS, (b) REJECT, (c) REJECT |

---

## Pass 4 — Challenge of Pass 3 + Beyond-SOTA (`al` Architecture Blueprint)

Now we challenge **Pass 3 itself**. Pass 3 reaches parity with Cargo + `uv` + Bazel + `rustc` pipelining + Swift explicit modules. Where does Pass 3 still leave massive performance or security on the table—and what can `al` achieve that **no other language toolchain on Earth can**?

### 4.1 Challenging Pass 3's Remaining Compromises

1. **Challenge to Pass 3.4 (Re-verifying Fetched Dependencies on Every Build):** In Pass 3, if an application imports 50 fetched `proven mod` packages, verifying cross-package contracts/effects still requires re-checking or trusting those packages' source code on every project.
2. **Challenge to Pass 3.3 (Separate Build Cache vs. Package Cache vs. Proof Cache):** Rust (`Cargo` + `sccache` + `Verus`), Swift, and Bazel maintain 3–4 separate, uncoordinated caches that cannot authenticate each other's soundness claims.
3. **Challenge to Pass 3.4 (Cold-Build Bottleneck on 100-Package Graphs):** Even with `.almeta` pipelining, `libLLVM -O2` still spends ~75% of cold dev build time inside C++ LLVM optimization passes, and single-threaded `al resolve` still walks the filesystem serially.

### 4.2 Four Genuinely Beyond-SOTA (`al`-Unique) Innovations

#### BSOTA-S1: **Locally-Verified Proof-Carrying `.almeta` Interfaces (Explicit Trust Boundaries — Closing `SC-C1`)**
- **Why no other toolchain has this:** Rust `.rmeta` and Swift `.swiftmodule` carry *types*, not *machine-checkable formal proofs* or *effect/capability certificates*. Bazel caches *build outputs*, not *soundness proofs*.
- **`al`'s Trust-Boundary-Sound Unlock (`SC-C1`):** Embed compact binary **`AlCert` + `EffectLattice` receipts directly inside Section 4 of `.almeta`** with an explicit two-zone trust boundary:
  1. **Zero-Trust Default for Fetched Packages (No VCG Bypass, No Trojan Binaries!):** When `al_crypto@2.0.0` is fetched from a registry/git/HTTP source, `al` fetches ONLY its verified `src/<tree_sha256>` source tree, runs the **local** compiler + `MinimalVCG` + `AlCertKernel` + `EffectLattice` **once** to populate local `~/.cache/al/cas/v1/obj/<key>/`, and never trusts untrusted remote `.alcert` or `.a` binaries!
  2. **O(1) Reuse Across Every Local Workspace:** Every downstream package and every other workspace on the machine reuses that locally-compiled, locally-verified `obj/<key>/pkg.almeta` + `pkg.a` (with `< 3 ms` `AlCertKernel` integrity replay) — trusting `al_crypto`'s non-generic `requires`/`ensures`/`no_alloc`/`proven mod` guarantees in **`< 0.1 ms`** without re-verifying `al_crypto`'s body!
  3. **Strict Cross-Package `proven mod`, Generic & Post-Link CT Rules:**
     - A `proven mod` caller importing a non-`proven` fetched package is **rejected (`E0210`)** unless annotated `@trusted_boundary` + pinned in `[capabilities.grants]`.
     - `.almeta` Section 3 generics/`@inline(always)` are **always re-verified at the caller's concrete instantiation site**.
     - `PostRaCtCert` (`--cert-ct`) ALWAYS runs on the **final linked binary/object** (never bypassed by pre-link `.almeta` receipts across inlining or ThinLTO!).

#### BSOTA-S2: **Unified Zero-Daemon Global CAS + POSIX-Sound Hierarchical Merkle Seals (Closing `SC-C2`, `SC-C9`)**
- One single `~/.cache/al/cas/v1/` atomic content-addressed store unifies fetched `src/<tree_sha256>` trees and atomic `obj/<key>/{pkg.almeta, pkg.a, pkg.alcert, manifest.sha256}` bundles (with per-key `flock` + `al cache gc --max-size`).
- **POSIX/APFS-Sound Hierarchical Seals (`SC-C2` — NEVER `dir_mtime`!):** Because POSIX/APFS in-place file writes (`O_WRONLY|O_TRUNC`) do NOT change `dir_mtime`, `<out>.alseal` splits packages into two exact tiers:
  1. **Immutable Fetched CAS Packages:** `O(1)` verification via `al.lock` `tree_sha256` + immutable CAS directory sentinel (**0 per-file `stat`s** for 50+ fetched packages!).
  2. **Mutable Local Workspace / `[patch]` Packages:** Parallel per-file `stat` `(mtime_ns, size, inode, ctime_ns)` across `W` threads (`~1.5 ms` for `1,000` local files on APFS — with content-hash fallback on `mtime` rollback `S12f`!), PLUS hashing `(al.toml, al.lock, CLI flags, target, toolchain_hash)` into the seal header!
  - Keeps warm no-op hits **`< 15–40 ms` and `< 10 MB` RSS even at 10,000 files**, with **0 stale hits on in-place edits (`S18`)** and **0 MB idle daemon RAM**!

#### BSOTA-S3: **Pipelined Pure-`al` TPDE Dev Builds (`< 9 s` Cold on 10,000 Realistic Files / 100 Packages!)**
- Combine **`.almeta` cross-package pipelining** (Pass 3.4) with **`al`'s native pure-`al` TPDE backend** (`bsota_compiler_safety_codegen.md` Pass 3.5, zero `libLLVM`, emitting `N_WEAK_DEF`/`STB_WEAK` for shared generics) and **LPT `Atomic<u64>` work-stealing**:
  - Downstream packages start front-end + typechecking milliseconds after upstream `.almeta` lands.
  - A **cold dev build of 10,000 realistic files (`40–100 MB` source) / 100 packages completes in `< 9 s` (warm CAS fetched deps: `< 2.5 s`!)** and a **1-file incremental edit rebuilds + links in `< 450 ms`** with **`< 512 MB` Peak RSS**!

#### BSOTA-S4: **Declarative `AL-SEC-36` Supply-Chain Capability Firewall + Zero Build-Script Attack Surface (Closing `SC-C7`)**
- Every fetched dependency is statically audited by `EffectLattice` + `std/tools/pkg.al`'s `AL-SEC-36` greatest-fixpoint diamond capability attenuation (`eff[v] = ⋂_{u -> v} (eff[u] & grant[u -> v])`) against root `[capabilities.grants]` pinned by **`(name, compatBucket)` + `tree_sha256`** (never bare name!).
- Even a compromised transitive package **3 levels deep** or a major-version split (`zlib_al@2.0`) cannot silently inject `native fun`, `unsafe { ... }`, `io.net`, or `io.proc` — caught deterministically at `al verify` / `al build` with **zero `build.rs` arbitrary code execution**!

---

### 4.3 Prioritized Actionable Roadmap (P0 / P1 / P2) with Measurable Targets

| Priority | Workstream | Concrete Engineering Deliverables | Measurable Acceptance Targets |
|---|---|---|---|
| **P0-1** | **Eliminate ALL `1,024`/`4,096`/`12 MiB` Cliffs Across Driver & Workers + `O(N²)` Fixes + Linux ARM64 Seal Fix (`SC-C4`)** | 1. Replace fixed caps across `al_cli.al`, `al_fs.al`, `al_seal.al`, **`al_fe_par.al` (`138..288`, `bcur[9]=idx*%1024`), `al_par.al` (`34..41`), and `al_cache.al` (`273`)** with growable heap slabs + dynamic `DriverCtx` capacities (fail-closed, NEVER silent drops!).<br>2. Open-addressed 64-bit path hash table (`O(V+E)`), header-only `use` scanner, streaming `hashOutFile` (`>4 MiB`), Linux ARM64 `stat` `st_mtim` fix (`st[9..10]`).<br>3. Per-shard referenced-symbol bitset fixing `al_llvm.al:220`'s `O(N²)` `declareFileFns`. | `N = 2,000` single-graph probe passes `-j 8 --cache` under ASan/UBSan with **`0` dropped files**, `al check` **`< 120 ms`**, `al build --fast` **`< 300 ms`**, `0` OOB/truncation bugs. |
| **P0-2** | **Unified Workspace + Manifest `[dependencies]` + `al.lock` v1 + MVS-PubGrub + ISO C11 Mangling & Weak Generics (`SC-C3`, `SC-C5`, `SC-C6`, `SC-C7`)** | 1. Reconcile `std/tools/pkg*.al` + `compiler/verify/manifest_caps.al` + `al_project.al` into ONE C11-seed-safe `compiler/pkg/` core (`[workspace]`, `[dependencies]`, `[patch]`, `AL-SEC-36` pinned `[capabilities.grants]`, `al.lock` v1).<br>2. MVS-ordered bounded PubGrub with `compatBucket(major, minor, patch)` (`0.x`/`0.0.x` safe) + exact `E0401`/`E0402` diagnostics.<br>3. ISO C11-legal mangling `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>` (zero `$`!), `pkgIdHash` in nominal `SemaTable` types, non-phantom isolation (`E0405`), and `linkonce_odr` / `N_WEAK_DEF` / `static inline` linkage for cross-pkg generics. | Tests **S1, S5, S6, S7, S10, S11, S16, S19** pass **`100%`**; diamond `D@1.2`+`D@2.0` passes `clang -std=c11 -Wpedantic -Werror`; cross-version type transmutation & duplicate `@export("C")` rejected cleanly; shared `CoreD.List<i64>` links with `0` duplicate symbols. |
| **P0-3** | **19-Case Offline Realistic-Density Scale & Multi-Dep CI Harness (`scripts/test_huge_deps.sh` + `gen_scale_graph.py` + `fixtures/scale/`, `SC-C11`, `SC-C12`)** | 1. Ship deterministic SplitMix64 **realistic-density (`4–12 KB/file`, `>=20% proven`, `>=10%` generics, `al.std.*`)** DAG generator + loopback HTTP sparse-index/tarball server + local bare git driver (`0` internet calls!).<br>2. Wire Fast Tier (**S1–S13, S16–S19**, `< 20–30 s`) into `scripts/gate.sh`, Mega Tiers (**S14–S15**, `5K`/`10K` files) into nightly CI, reporting `check`/`verify`/`--fast`/`-O2`/RSS/link separately. | **`19/19`** matrix cases automated & green; Fast Tier runs offline; catches latency, RSS, APFS case-collision, concurrent CAS race, in-place edit, and generic linkage regressions automatically. |
| **P1-1** | **Hardened Parallel Fetcher (`git archive` Unified Extractor) + Atomic Global CAS + Safe Vendoring & GC (`SC-C8`, `SC-C9`, `SC-C10`)** | 1. Implement `compiler/pkg/{fetcher,cas}.al`: 8-worker parallel fetch, hardened `git archive` piped into ONE tarball extractor rejecting zip-slip/symlinks/bombs/**case-folded & NFD duplicate paths**, `tree_sha256` check, per-key `flock` + atomic directory `rename(2)` into `obj/<key>/`.<br>2. `mmap` direct reads, CoW reflink (`clonefile`/`FICLONE`) or copy `al pkg vendor` (never writable hardlinks), `--offline`/`--frozen`, and `al cache gc --max-size`. | Tests **S2, S3, S4, S8, S9, S17** pass **`100%`**; `6/6` adversarial attacks rejected; `4`-process concurrent cold CAS has `0` races; warm CAS materialization `< 5 ms` (`0` HTTP reqs). |
| **P1-2** | **Binary `.almeta` Interface + Cross-Package Pipelined Scheduler + Per-Package Early Cutoff** | 1. Implement binary `.almeta` writer/reader (with `CH-10` `ifaceHash` incl. `private` struct fields + `symHasSecretBit` + generic/`@inline(always)` bodies + caller-site re-verification).<br>2. Implement pipelined `DriverPkgScheduler` (downstream FE overlaps upstream LLVM/TPDE codegen; immediate per-pkg AST pool free) + per-pkg `.a` archives + LPT `Atomic<u64>` work-stealing. | **S13 (`1,500` realistic files / `30` pkgs):** cold `--fast` `< 1.5 s`, cold `-O2` `< 8 s`, 1-file edit `< 200 ms`, RSS `< 300 MB`.<br>**S15 (`10,000` realistic files / `100` pkgs):** **Peak RSS `< 512 MB`**, 1-file root edit `< 450 ms`, **S12 `6/6`** byte-exact cold parity. |
| **P2-1** | **Locally-Verified Proof-Carrying `.almeta` (`BSOTA-S1`) + POSIX-Sound Hierarchical Merkle Seals (`BSOTA-S2`, `SC-C1`, `SC-C2`)** | 1. Embed local `AlCert` + `EffectLattice` receipts into `.almeta` Section 4 (zero-trust default compiles fetched `src/<tree_sha256>` locally once; enforces `proven mod` seam + final-binary `PostRaCtCert`).<br>2. Hierarchical `.alseal`: `O(1)` lock-pin for immutable CAS deps + parallel per-file `stat` `(mtime_ns, size, inode, ctime_ns)` for mutable local/`[patch]` packages + `(al.toml, al.lock, flags, target, toolchain)` hash. | Warm no-op build on **10,000 files / 100 packages** hits in **`< 40 ms`, `< 10 MB` RSS**; **S18** in-place edit (`dir_mtime` unchanged) busts seal `100%`; transitive `proven mod` local-CAS replay `< 5 ms`. |
| **P2-2** | **Pipelined Pure-`al` TPDE + Cryptographically Signed Optional Remote CAS (`BSOTA-S3`, `SC-C1`)** | 1. Wire pure-`al` TPDE backend (with `N_WEAK_DEF`/`STB_WEAK`) into `DriverPkgScheduler` for zero-LLVM pipelined `--fast` builds.<br>2. Optional remote binary CAS (`AL_REMOTE_CAS_URL`) strictly gated behind explicit `--trust-remote-cas-key <ed25519_pubkey>` verifying signature over `(toolchain_hash, tree_sha256, almeta_sha256, archive_sha256)` — zero-trust default fetches source only! | **S15 (`10,000` realistic files / `100` pkgs)** cold `--fast` **`< 9 s`** (`< 2.5 s` warm fetched CAS), **`0`** `libLLVM` loaded; unsigned/tampered remote `.a` rejected `100%`. |

---

## Round-2 Peer-Challenge Reconciliation (`thread-19` Round 1 — `SC-C1..SC-C12`)

Every single one of `thread-19`'s `12` empirically verified blind spots in [`challenge_compilation_speed_huge_deps.md`](./challenge_compilation_speed_huge_deps.md) (`7 P0`, `4 P1`, `1 P2`) has been accepted and closed in this revision:

| ID | Severity | Disposition | Exact Closure Incorporated Above |
| :--- | :---: | :--- | :--- |
| **SC-C1** | **P0** | **Accepted & Closed** | Explicit two-zone trust model (`BSOTA-S1`, `P2-1`, `P2-2`): zero-trust default compiles verified `src/<tree_sha256>` locally once into local CAS (no untrusted remote `.alcert`/`.a` replay!); optional remote binary CAS requires explicit `--trust-remote-cas-key` Ed25519 attestation over `(toolchain, tree, almeta, archive)`; enforced `proven mod` seam + caller-site generic re-verification + final-binary `PostRaCtCert`. |
| **SC-C2** | **P0** | **Accepted & Closed** | Retired `dir_mtime` completely (`BSOTA-S2`, `P2-1`, `S18`): `O(1)` lock-pin check ONLY for immutable fetched CAS deps; parallel per-file `stat` `(mtime_ns, size, inode, ctime_ns)` for mutable local/`[patch]` packages + `(al.toml, al.lock, flags, target, toolchain)` hashed into `.alseal`. |
| **SC-C3** | **P0** | **Accepted & Closed** | Replaced illegal `$` mangling with strictly ISO C11-legal length-prefixed `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>` across functions, `static` globals, TLS, and generics (`Pass 2 #3`, `§3.2`, `P0-2`, `S16`). |
| **SC-C4** | **P0** | **Accepted & Closed** | Added all 16 hardcoded `makeSpan` caps in `al_fe_par.al` (`138..288`, `bcur[9]=idx*%1024`), `al_par.al` (`34..41`), and `al_cache.al` (`273`) to `Pass 1.4` & `P0-1` with dynamic `DriverCtx` capacities + `-j 8 --cache` ASan/UBSan verification at `N = 2,000`. |
| **SC-C5** | **P0** | **Accepted & Closed** | Specified `linkonce_odr` (LLVM), `N_WEAK_DEF`/`STB_WEAK` (TPDE), and `static inline`/dedup (C11) on `.almeta` Section 3 generic/inline instantiations (`§3.4`, `P0-2`, `S19`). |
| **SC-C6** | **P0** | **Accepted & Closed** | Folded `pkgIdHash` into nominal `SemaTable` type IDs (blocking `D@1.2.Token` → `D@2.0.Token` transmutation), fixed SemVer `0.x`/`0.0.x` via `compatBucket(major, minor, patch)`, and upgraded resolver to MVS-ordered bounded PubGrub (`§3.2`, `P0-2`, `S5`, `S19`). |
| **SC-C7** | **P0** | **Accepted & Closed** | Reconciled existing `1,214` LOC (`std/tools/pkg*.al` + `compiler/verify/manifest_caps.al`) into ONE C11-seed-safe `compiler/pkg/` core with `AL-SEC-36` greatest-fixpoint capability attenuation pinned by `(name, compatBucket)` + `tree_sha256` (`Pass 1.4`, `§3.1`, `BSOTA-S4`, `P0-2`, `S11`). |
| **SC-C8** | **P1** | **Accepted & Closed** | Rejected ASCII/Unicode case-folded and NFD duplicate paths during extraction and `tree_sha256` computation; added case-collision tarball attack to `S9` & `S18` (`§3.3`, `P1-1`). |
| **SC-C9** | **P1** | **Accepted & Closed** | Replaced split `.a`/`.a.sha256` with atomic `obj/<key>/` directory `rename(2)` + per-key `flock`, restricted `al pkg vendor` to CoW reflink (`clonefile`/`FICLONE`) or copy (never writable hardlinks), and added `al cache gc --max-size` (`§3.3`, `P1-1`, `S17`). |
| **SC-C10** | **P1** | **Accepted & Closed** | Hardened git fetches via `git -c core.hooksPath=/dev/null -c core.symlinks=false -c core.fsmonitor=false -c filter.lfs.smudge= -c filter.lfs.process= -c protocol.ext.allow=never -c submodule.recurse=false archive --format=tar <rev>` piped into the ONE hardened tarball extractor (`§3.3`, `P1-1`, `S3`). |
| **SC-C11** | **P1** | **Accepted & Closed** | Replaced `600 B` toy stubs in `S13–S15` with mandatory realistic `4–12 KB/file` corpus (`>= 20% proven`, `>= 10%` cross-pkg generics, `al.std.*`), realistic recalibrated wall-time budgets, and full separate telemetry (`§3.5`, `P0-3`). |
| **SC-C12** | **P2** | **Accepted & Closed** | Extended mandatory test matrix from `16` to **`19` cases (`S1–S19`)** adding 4-process concurrent cold CAS (`S17`), `>260B` path + spaces + in-place edit (`S18`), and shared-generic / cross-version-type / `@export("C")` collision tests (`S19`). |

---

## References (Primary Literature & Engineering Specifications)

1. N. Weizenbaum, *"PubGrub: Next-Generation Version Solving,"* Dart `pub` Specification (2018); Astral **`uv`** Architecture & Resolver Docs (2024–2026).
2. R. Cox, *"Minimal Version Selection (vgo / Go Modules),"* *Version SAT* series (2018).
3. A. Mokhov, N. Mitchell, S. Peyton Jones, *"Build Systems à la Carte,"* **ICFP 2018** / **JFP 2020**.
4. M. A. Hammer, K. Y. Phang, M. Hicks, J. S. Foster, *"Adapton: Composable, Demand-Driven Incremental Computation,"* **PLDI 2014**; N. Matsakis, *"Salsa Incremental Recomputation Framework"* (2018–2025).
5. Rust Compiler Team, *"Pipelined Compilation (`rmeta` before `.o`),"* rustc PR #60988 & Cargo Sparse Index RFC 2789 (2019–2025).
6. Apple Swift Team, *"Explicit Module Builds & `swift-driver` Fine-Grained Dependency Graph,"* Swift 6 Architecture (2023–2025).
7. Meta Engineering, *"Buck2 & DICE: Dynamic Incremental Computation Engine,"* (2023–2025); Bazel **Bzlmod** MVS Design Spec (2022–2025).
8. A. Kelley & Zig Core Team, *"Zig Package Manager (`build.zig.zon`) Content-Addressed Multihash Specification,"* (2023–2025).
9. R. Ueyama, *"Mold: A Modern Linker,"* (2021–2025); Apple `ld_prime` Architecture (Xcode 15–26).
10. E. Dolstra, *"The Purely Functional Software Deployment Model (Nix),"* **PhD Dissertation** (2006).
11. ISO/IEC WG21 **P1689R5**, *"Format for Describing Dependencies of Source Files (C++20 Modules Dependency Scanning),"* (2022).
