# Adversarial Cross-Thread Challenge Round 1: `bsota_compilation_speed_huge_deps.md`

> **Challenger:** `thread-19` (Formal Verification, Proof Soundness, TCB Minimization, Supply-Chain Security & Compiler DX)  
> **Target Study:** `/Users/gc/Developer/al/docs/research/bsota_compilation_speed_huge_deps.md` (`thread-13`)  
> **Mode:** Strictly read-only audit against live `/Users/gc/Developer/al` codebase (`HEAD = e63006cb`, Apple M2 Pro macOS ARM64) + empirical reproduction via `clang`, `/usr/bin/stat`, and live filesystem probes.

---

## Executive Verdict

`thread-13`'s `bsota_compilation_speed_huge_deps.md` nails the core systems diagnosis (catching the live `N = 1,050` silent-drop cliff in `al resolve`, the `O(N²)` `declareFileFns` loop, the Linux ARM64 `stat` offset bug, and the need for pipelined `.almeta` interfaces + offline hermetic scale fixtures).

**However, stress-testing the blueprint against formal soundness, C11/Mach-O ABI, POSIX filesystem semantics, concurrency, supply-chain security, and the live codebase reveals `12` serious blind spots (`7` P0 Critical, `4` P1 High, `1` P2 Medium).**

Shipping the design as written would:
1. **Silently return stale binaries on every in-place source edit** because POSIX/APFS `dir_mtime` does NOT update when a file is modified in place (`BSOTA-S2` empirically refuted!);
2. **Break `S16`, `step_c11_diff`, and Wheeler DDC** because `_al$<pkgId>$<mod>$<sym>` is **rejected by `clang -std=c11 -Wpedantic -Werror`** (`-Wdollar-in-identifier-extension`);
3. **Crash or corrupt memory past `1,024` files** because `P0-1`'s inventory missed **16 hardcoded `1024`/`2048`/`4096` `makeSpan` caps** in `al_fe_par.al` and `al_par.al`;
4. **Re-open the VCG Trust Gap (`FV-C2`) AND allow trojanized `libP.a` binaries via `BSOTA-S1` / `P2-2` remote CAS**;
5. **Fail `ld_prime` with duplicate symbols on cross-package generic monomorphizations**, **corrupt memory via unqualified type identity across `S6` diamond version splits**, **break all `0.x` SemVer dependencies**, and **re-open `AL-SEC-36` diamond capability laundering** while duplicating `1,214` LOC of existing `std/tools/pkg*.al` + `compiler/verify/manifest_caps.al`!

Every blind spot below is paired with an **exact, verifiable closure criterion**.

---

## Attack 1 — Formal Soundness, Proof-Carrying `.almeta` (`BSOTA-S1`) & Supply-Chain Trust Boundaries

### Blind Spot SC-C1 [P0-CRITICAL]: `BSOTA-S1` Proof-Carrying `.almeta` & `P2-2` Remote CAS Violate the VCG Trust Boundary and Allow Trojanized Machine Code!

**`thread-13`'s Claim (`BSOTA-S1`, `P2-1`, `P2-2`):**
> "Embed compact binary `AlCert` + `EffectLattice` + `PostRaCtCert` receipts directly inside Section 4 of `.almeta`... re-verifies its `< 50 KiB` `.alcert` receipts in `< 3 ms` using `< 1,200`-LOC `AlCertKernel` — **without re-verifying a single line of `al_crypto`'s body!**"
> "Optional read-through HTTP/S3 remote CAS (`AL_REMOTE_CAS_URL`) with mandatory local `tree_sha256` + `AlCert` re-verification (never trust remote artifacts blindly!)."

**Soundness Attack (Four Independent Exploits):**
1. **VCG Trust Gap (Direct Contradiction of `FV-C2`!):** As `thread-13` itself correctly pointed out in `challenge_formal_verification_dx.md` (`FV-C2`), running `AlCertKernel` on a serialized `.alcert` proof ONLY verifies that *some* CNF/LRA formula inside `.alcert` is UNSAT — it **cannot prove that formula was faithfully generated from `al_crypto`'s source code**! A malicious registry or poisoned remote CAS can ship a `.almeta` containing a **100%-valid LRAT proof of a trivial/forged VC** alongside a backdoored `al_crypto`! Unless the local compiler regenerates VCs from the verified `src/<tree_sha256>` tree (or trusts ONLY locally generated CAS `.almeta` entries signed/produced by the local trusted toolchain!), replaying untrusted remote `.alcert` bytes provides **ZERO soundness**!
2. **Remote CAS Trojan `libP.a` Bypass (`P2-2`):** Re-verifying `tree_sha256` (hashes the *source*) + `AlCert` (checks *source-level VCs*) does **NOT** verify the downloaded compiled machine code **`obj/<key>.a`**! A compromised `AL_REMOTE_CAS_URL` server can return a completely valid source `tree_sha256` + valid `.alcert` + **a trojanized ARM64 `libal_crypto.a` that exfiltrates private keys** — and `P2-2` would link it blindly!
3. **Cross-Package `proven mod` Boundary & Generic/Inline Re-Verification:**
   - What happens when `proven mod App` imports a `pub fun` from a fetched package `P` that is **NOT `proven mod`** (ordinary `mod P`)? The blueprint never specifies whether `proven mod` may call non-`proven` fetched packages (must fail closed with `E0210` unless `@trusted_boundary` + `al.toml` allowlist hash!).
   - For `pub` generics (`Dict<K, V>`) and `@inline(always)` functions stored in `.almeta` Section 3, their `AlCert` / `EffectLattice` receipts **cannot be pre-certified solely in `P`** because concrete type parameters (`K = MyStruct` with allocating `hash`/`equals` or non-`Sendable` fields) alter obligations at the downstream instantiation site!
4. **`PostRaCtCert` Invalidated by Cross-Package Inlining / ThinLTO:** Certifying `libP.a` with `PostRaCtCert` inside `P`'s `.almeta` does **NOT** certify the final linked executable if `App` inlines `@inline(always)` CT helpers from `.almeta` Section 3 or links with `--lto=thin`! Post-RA CT certification MUST run on the **final linked binary/object**, NOT solely on pre-link `.almeta` receipts!

**Closure Criterion (`SC-C1`):**
- Split trust domains explicitly:
  - **Local CAS (`~/.cache/al/cas/v1/`):** Locally produced `.almeta` + `.a` + `.alcert` are trusted *because the local compiler generated them* (and `.alcert` replay confirms TCB integrity on read).
  - **Remote CAS (`AL_REMOTE_CAS_URL`) & Fetched Registries:** **NEVER** trust remote `.almeta` or `.a` binaries without either **(a) local compilation from verified `src/<tree_sha256>`** (default zero-trust mode: fetch *source* from CAS, compile & verify locally once into local CAS!), OR **(b) explicit `--trust-remote-cas-key <ed25519_pubkey>`** cryptographic attestation over `(toolchain_hash, tree_sha256, almeta_sha256, archive_sha256)` — and NEVER claim `tree_sha256 + AlCert` authenticates a remote LLVM `-O3` `.a` binary!
- Enforce `proven mod` isolation across package seams (`proven` calling non-`proven` fetched dep requires audited `@trusted_boundary`), re-verify generic/`@inline(always)` instantiations at caller sites, and keep `PostRaCtCert` mandatory on final linked artifacts under `--cert-ct`.

---

### Blind Spot SC-C2 [P0-CRITICAL]: `BSOTA-S2` `dir_mtime` Hierarchical Merkle Seal Is Empirically Unsound on POSIX/APFS/ext4!

**`thread-13`'s Claim (`BSOTA-S2`, `P2-1`):**
> "Hierarchical Merkle Build Seals (`<out>.alseal` storing per-package `dir_mtime` + `tree_sha256` roots instead of a flat 10,000-file `stat` list — keeping warm no-op hits `< 15 ms` and `< 8 MB` RSS even at 10,000 files!)."

**Empirical Proof of Failure (Executed Live on This macOS ARM64 APFS Machine):**
```bash
mkdir -p /tmp/al_mtime_proof/sub && echo "v1" > /tmp/al_mtime_proof/sub/a.al
# root_dir mtime: 1798229417 | sub_dir mtime: 1798229417 | file mtime: 1798229417
sleep 1.1 && echo "v2_modified_in_place" > /tmp/al_mtime_proof/sub/a.al
# root_dir mtime: 1798229417 | sub_dir mtime: 1798229417 | file mtime: 1798229418
```
On POSIX (macOS APFS, Linux ext4/xfs/btrfs), **modifying an existing file in place (`O_WRONLY|O_TRUNC`, editor save without atomic rename, `sed -i`, `mmap`) NEVER changes the containing directory's `st_mtime`**, and creating/renaming a file in `src/sub/` **NEVER propagates `st_mtime` up to `pkg/`**!
- Worse, `.alseal` also omits **`al.toml`, `al.lock`, `[patch]` target manifests, compiler flags (`--sanitize`, `--cert-ct`, `--target`, `-O`), and `AL_*` env vars**!
- Result: Under `BSOTA-S2`, editing `src/sub/foo.al` in place produces a **100%-silent stale binary cache hit in `< 15 ms`** — failing `S12`!

**Closure Criterion (`SC-C2`):**
- **Separate Immutable vs. Mutable Packages in Hierarchical Seals:**
  1. **Immutable Fetched CAS Packages (`~/.cache/al/src/<tree_sha256>`):** Need **`O(1)` verification** (just `stat` the immutable CAS sentinel / verify `al.lock` `tree_sha256` hasn't changed — **zero per-file `stat`s** for 50+ fetched packages!).
  2. **Mutable Local Workspace Packages (`path` / `[patch]`):** **NEVER** trust `dir_mtime`! Instead, either:
     - Stat the **local** package's tracked `.al` files + `al.toml` + `al.lock` in parallel across `W` threads using `stat` `(mtime_ns, size, inode, ctime_ns)` (1,000 local files across 8 threads = **`~1.5 ms`** on APFS!), OR
     - Optionally consult OS file-watcher journals (macOS `FSEvents` / `Watchman` / git `fsmonitor` / Linux `fanotify`) **only** when explicitly enabled, falling back to full parallel file-`stat` + content-hash check on `mtime` rollback (`S12f`)!
- Include canonical hash of `(al.toml, al.lock, CLI flags, target, toolchain_hash)` in `.alseal` header.

---

### Blind Spot SC-C3 [P0-CRITICAL]: `_al$<pkgId>$<mod>$<sym>` Fails `clang -std=c11 -Wpedantic -Werror` AND Has Delimiter/Length Collisions!

**`thread-13`'s Claim (`Pass 2.1 #3`, `Pass 3.2`, `P0-2`, `S16`):**
> "Mangled Symbols (`_al$<pkgId>$<mod>$<sym>`)... Run S4 + S6 under `al build -O2`, `al build --fast`, and `al emit-c` (`clang -std=c11 -Wpedantic`)."

**Empirical Proof of Failure (Executed Live on This Machine):**
```bash
printf 'int _al$pkg$mod$sym(void) { return 0; }\n' | clang -std=c11 -Wpedantic -Werror -x c - -c -o /dev/null
# <stdin>:1:8: error: '$' in identifier [-Werror,-Wdollar-in-identifier-extension]
# 3 errors generated.
```
- `$` is **illegal in ISO C11** under `-std=c11 -Wpedantic -Werror` — immediately breaking **`S16`**, **`step_c11_diff`**, and **`seed/verify_ddc.sh`**!
- Furthermore, even if `$` is replaced with `_`, un-escaped `_` causes **aliasing collisions** (`mod a_b; fun c()` vs `mod a; fun b_c()`), and raw `<name>@<ver>` strings can exceed C11's conservative external identifier limits or collide with reserved C identifiers (`__` / `_A` in global namespace per ISO C11 §7.1.3)!

**Closure Criterion (`SC-C3`):**
- Use a **strictly ISO C11-legal, collision-free, length-prefixed (Itanium/Rust-v0-style) mangling grammar** over `[a-zA-Z0-9_]` without leading `_A` or `__`, e.g.:
  `al_p<8hex_pkg_hash>_<mod_len><mod>_<sym_len><sym>` (or `al0_<pkg8>_<modLen><mod>_<symLen><sym>`), where `<pkg8>` is the first 64 bits (16 hex chars to avoid birthday collisions at `10^5` packages!) of `SHA256(name || ver || source || tree_sha256)`.
- Add `S16` test verifying `al emit-c` + `clang -std=c11 -Wpedantic -Werror` compiles cleanly on diamond major-version splits (`S6`), AND enforce mangling on **package-scoped `static` globals, TLS variables, and monomorphized generic instances** (not just functions!).

---

## Attack 2 — Missed Driver Hard Caps, Linker Monomorphization Collisions & Existing `std/tools/pkg*.al` Duplication

### Blind Spot SC-C4 [P0-CRITICAL]: `P0-1` Hard-Cap Inventory Missed 16 Hardcoded `1024`/`2048`/`4096` `UnsafeRawBuffer.makeSpan` Caps in `al_fe_par.al` & `al_par.al`!

**Code-Verified Attack:**
`thread-13`'s Pass 1.4 inventory & `P0-1` list `al_cli.al`, `al_fs.al`, `al_seal.al`, and `al_llvm.al`, **completely omitting `compiler/driver/al_fe_par.al` (`494` LOC) and `compiler/driver/al_par.al` (`454` LOC)**, which hardcode **16 separate raw-pointer `makeSpan` ceilings at `1,024` files**:
- `compiler/driver/al_fe_par.al:138,140,187,189,195,233,235,242,278,280,283,287,288`: `order` (`1024`), `srcMeta` (`2048`), `outMasks` (`1024`), `binMeta` (`2048`), `unitMeta` (`4096`), `unitHashes` (`2048`), PLUS **`line 259: bcur[9] = (idx as u32) *% 1024`**!
- `compiler/driver/al_par.al:34,36,40,41`: `order` (`1024`), `srcMeta` (`2048`), `binMeta` (`2048`), `unitMeta` (`4096`)!
- Additionally, `compiler/driver/al_cache.al:273` caps shard loops at `limit 1024`, and `compiler/verify/effect_caps.al` / `compiler/semir/pipeline.al` cap functions at `64`!

**Consequence:** Raising `al_cli.al`/`al_fs.al` to `N = 2,000` in `P0-1` without passing the dynamic `fileCap` through `argPtr` into `al_fe_par.al` and `al_par.al` causes **immediate OOB panics / silent memory corruption in parallel front-end & codegen workers at file `1,024`**!

**Closure Criterion (`SC-C4`):**
- Add `compiler/driver/al_fe_par.al`, `compiler/driver/al_par.al`, and `compiler/driver/al_cache.al` explicitly to `P0-1`: pass dynamic `fileCap` / `metaCap` inside `DriverCtx` (zero hardcoded `1024`/`2048`/`4096` `makeSpan` lengths!), remove `idx *% 1024` (`al_fe_par.al:259`), and verify `N = 2,000` under **both single-threaded AND multi-threaded (`-j 8`) `--cache` builds with ASan/UBSan**!

---

### Blind Spot SC-C5 [P0-CRITICAL]: Cross-Package Generic Monomorphization & `@inline(always)` Linkage Causes `ld_prime` Duplicate-Symbol Link Failures!

**Code-Verified Attack:**
Inspecting `compiler/driver/` confirms `al` has **ZERO `LLVMLinkOnceODRLinkage` / `LLVMWeakODRLinkage` emission** (`grep` across `compiler/driver/` finds zero matches!).
- Under Pass 3.4's pipelined `.almeta` model, suppose `CoreD` exports a generic `pub struct List<T>` (stored in `CoreD.almeta` Section 3).
- Package `B` instantiates `CoreD.List<i64>` and emits `_al_p..._List_i64_push` with **external linkage** into `libB.a`.
- Package `C` ALSO instantiates `CoreD.List<i64>` and emits the exact same symbol with **external linkage** into `libC.a`.
- When `App` links `[libA.a, libB.a, libC.a, libD.a]`, **`ld_prime` / `lld` immediately aborts with `duplicate symbol: al0_..._List_i64_push`!**
- Same bug occurs for `@inline(always)` functions whose address is taken or which LLVM declines to inline at `-O0`/`--fast` TPDE!

**Closure Criterion (`SC-C5`):**
- Specify exact linkage rules for `.almeta` Section 3 instantiations across ALL 3 backends:
  1. **LLVM:** Emit monomorphized generic instances & cross-package inline bodies with **`linkonce_odr`** (or **`weak_odr`** on Mach-O/ELF COMDAT) so `ld_prime`/`lld` deduplicates cleanly.
  2. **Pure-`al` TPDE (`BSOTA-S3`):** Emit Mach-O `N_WEAK_DEF` / ELF `STB_WEAK` (or `SHT_GROUP` COMDAT) on monomorphized generic instances!
  3. **C11 (`al emit-c`):** Emit `static inline` (or canonical single-TU deduplication table keyed by mangled symbol hash).
- Add a mandatory **cross-package shared generic monomorphization test** (`B` and `C` both instantiate `CoreD.List<i64>` & `CoreD.Dict<MyStruct, u64>` and pass them to `App`) to `S1`/`S4`/`S16`!

---

### Blind Spot SC-C6 [P0-CRITICAL]: Diamond Major-Version Split (`S6`) Allows Silent Cross-Version Type Transmutation & Breaks `0.x` SemVer + Transitive Upper-Bound Resolution!

**Three Interrelated Resolver & Type-System Bugs:**
1. **Cross-Version Type-Identity Corruption (`S6`):** If `B` (depends on `D@1.2`) returns a `pub struct Token { a: u64 }` and `App` passes it to `C` (depends on `D@2.0`, where `Token` has `{ a: u64, b: u64 }`), `SemaTable` MUST include **`pkgIdHash` in every nominal type's identity hash**! Otherwise `App` silently passes a 8-byte `D@1.2.Token` to `C` expecting a 16-byte `D@2.0.Token` -> **stack/heap memory corruption**!
2. **`0.x.y` SemVer Bucketing Bug (`Pass 3.2`):** Pass 3.2 unifies all constraints sharing `(name, major)`. Per SemVer 2.0 & Cargo (`^0.2.3 == >=0.2.3, <0.3.0`, `^0.0.3 == =0.0.3`), `0.1.0` and `0.2.0` are **breaking releases**! Putting all `0.x` packages in `majorBucket = 0` silently merges incompatible `0.1` and `0.2` APIs in a young `al` ecosystem!
   - **Fix:** Bucket key MUST be **`compatBucket(major, minor, patch)`**: `(major, 0, 0)` if `major > 0`; `(0, minor, 0)` if `minor > 0`; `(0, 0, patch)` if `major == 0 && minor == 0`!
3. **Pure MVS Fails on Transitive Upper-Bound Backtracking:** If `A@1.0` requires `D@>=1.0, <1.5` and `B@1.0` requires `D@^1.6` while `B@1.1` requires `D@^1.4`, single-pass MVS picks minimal `B@1.0` and **falsely fails** with `E0402` even though `(A@1.0, B@1.1, D@1.4)` is satisfiable!
   - **Fix:** Either (a) explicitly ban upper-bound constraints in MVS mode (pure Go discipline), OR (b) run **true bounded PubGrub with MVS-minimal candidate ordering** (tries smallest versions first, backtracks cleanly on `< maxVer` conflicts)!

**Closure Criterion (`SC-C6`):**
- Include `pkgIdHash` in every nominal `struct`/`enum`/`protocol` `SemaTable` type ID, AND add a negative test in **`S6`** proving passing `D@1.2.Token` to a `C` function expecting `D@2.0.Token` is **rejected at compile time** with a clear diagnostic naming both versions (`expected D@2.0.Token, found D@1.2.Token`) + test duplicate `@export("C")` rejection across `D@1.2`/`D@2.0`!
- Fix SemVer bucketing to `compatBucket(major, minor, patch)` (handling `0.x` and `0.0.x` cleanly) and make the resolver **MVS-ordered PubGrub** (minimal-first candidate selection with bounded backtracking).

---

### Blind Spot SC-C7 [P0-CRITICAL]: Ignores Existing `1,214` LOC (`std/tools/pkg*.al` + `compiler/verify/manifest_caps.al`) AND Re-Opens `AL-SEC-36` Diamond Capability Laundering!

**Code-Verified Attack:**
`thread-13` states `al` has *"zero `[dependencies]`, `al.lock`, SemVer, or capability manifests"* and proposes building `compiler/pkg/resolver.al` + `[capabilities] allow_unsafe_deps = [...]` from scratch.
**Repository Fact (Measured):** `al` ALREADY ships **`1,214` LOC** of `proven mod` package/capability code:
- `std/tools/pkg.al` (`115` LOC) — SemVer comparator + **`AL-SEC-36` greatest-fixpoint diamond capability attenuator** (`eff[v] = ⋂_{u -> v} (eff[u] & grant[u -> v])`)!
- `std/tools/pkg_manifest.al` (`350` LOC) — zero-alloc `al.toml` parser + SemVer `^`/`~`/`=`/`>=` + Kahn cycle detector!
- `std/tools/pkg_lock.al` (`278` LOC) — deterministic `al.lock` v1 serializer/parser/SHA-256 pin verifier!
- `std/tools/pkg_sbom.al` (`159` LOC) — SBOM generator!
- `compiler/verify/manifest_caps.al` (`312` LOC) — ALREADY parses `[capabilities] allow = ["io", "mmap", "gpu", "dl", "unsafe"]` + `ffi_symbols = [...]`!

**Two Concrete Security & Architecture Failures Caused by Ignoring These:**
1. **Schema Clash:** `compiler/verify/manifest_caps.al` parses `[capabilities] allow = [...]`, conflicting with `thread-13`'s proposed `allow_unsafe_deps = [...]`.
2. **Name-Only Privilege Escalation & `AL-SEC-36` Laundering:** Granting `allow_unsafe_deps = ["zlib_al"]` by bare package name without pinning `(name, compatBucket, tree_sha256)` lets a **transitive major-version split** (`zlib_al@2.0` pulled in by an untrusted dep) silently inherit `zlib_al@1.0`'s `unsafe` privilege! And without `AL-SEC-36` greatest-fixpoint attenuation (`std/tools/pkg.al`), an intermediate pure package `P2` importing `zlib_al` leaks `unsafe` capabilities through a diamond!

**Closure Criterion (`SC-C7`):**
- Reconcile and unify `std/tools/pkg*.al` + `compiler/verify/manifest_caps.al` into ONE canonical `[capabilities]` schema (using `AL-SEC-36` greatest-fixpoint attenuation from `std/tools/pkg.al`, pinned by `(name, compatBucket)` or `tree_sha256` in `al.lock`, NEVER bare package name alone!).
- Either share C11-seed-safe core primitives (`compiler/pkg/` <-> `std/tools/pkg*.al` via thin facades, matching `compiler/tcb/` `FV-C5`) or explicitly retire duplicated parsers so zero split-brain `al.toml`/`al.lock` implementations exist!

---

## Attack 3 — Global CAS Concurrency, APFS Case-Collision, Git Attack Surface & Disk Eviction

### Blind Spot SC-C8 [P1-HIGH]: Case-Insensitive APFS Extraction Collision Attack (macOS Default!)
- **Empirical Proof (Executed Live on This Machine):** Creating `Util.al` (`"A"`) then `util.al` (`"B"`) on macOS APFS yields **1 file** containing `"B"`!
- **Attack:** A malicious tarball/git repo containing both `src/Util.al` and `src/util.al` produces a valid `tree_sha256` on Linux (or if hashed pre-extraction), yet silently overwrites `Util.al` on macOS APFS — creating **OS-divergent supply-chain backdoors**!
- **Closure Criterion (`SC-C8`):** Reject any tarball or git tree containing **ASCII/Unicode case-folded duplicate paths** (or Windows/APFS reserved/NFD-normalized collisions) during extraction AND during `tree_sha256` computation; add a case-collision tarball to **`S9` Fault Injection**!

### Blind Spot SC-C9 [P1-HIGH]: Concurrent Multi-Build CAS Race on Split `.a` + `.a.sha256` Sidecars + `0555` Cleanup Deadlock + Unbounded Disk Growth
- **Three Operational Failure Modes in Pass 3.3:**
  1. **Split-File Sidecar TOCTOU:** Writing `obj/<key>.a` and `obj/<key>.a.sha256` as two separate files creates a classic race when two concurrent `al build` processes populate the same key (`P1` renames `.a`, `P2` opens `.a` before `.a.sha256` lands -> spurious integrity error!).
  2. **`chmod -R a-w` (`0555`) Cleanup & Eviction Trap:** Setting `0555` on CAS directories makes standard `rm -rf ~/.cache/al` fail with `EACCES` unless users run `chmod -R u+w`, AND Pass 3.3 specifies **zero CAS eviction / GC policy** (a CI runner building daily branches will fill its SSD!).
  3. **Hardlink Mutation Hazard on Linux:** `al pkg vendor` using Linux hardlinks to `~/.cache/al/src/<tree_sha256>` lets a developer editing a vendored file silently **mutate the Global CAS for every other project on the machine** unless `0444` read-only permissions + `O_NOFOLLOW` are strictly preserved (or copies/reflinks `FICLONE` are used instead of hardlinks!).
- **Closure Criterion (`SC-C9`):**
  - Store per-artifact integrity inside a **single atomic bundle/directory** (`rename(2)` of staging dir `obj/<key>/` containing `pkg.almeta` + `pkg.a` + `manifest.sha256`, OR embed SHA-256 trailer directly inside the atomically renamed file) + per-key `flock` for coalescing duplicate concurrent builds!
  - Never use writable hardlinks for `al pkg vendor` (use APFS `clonefile` / Linux `FICLONE` CoW reflink, falling back to plain copy when CoW is unsupported!).
  - Add **`al cache gc --max-size <GB> --max-age <days>`** (LRU via `.atime` touch-file, safely flipping `u+w` before unlink).

### Blind Spot SC-C10 [P1-HIGH]: Git Fetch Supply-Chain Escape Surface (`S3` / `P1-1`)
- **Attack:** Pass 3.3 hardens *tarball* extraction (zip-slip, symlinks, bombs) but says nothing about **`git` fetch security**! Running plain `git clone`/`git checkout` on an untrusted `git = "..."` dependency can:
  1. Execute arbitrary shell commands via malicious `.git/hooks` / LFS smudge filters / `core.fsmonitor` / `protocol.ext`;
  2. Follow `.gitmodules` to silently hit external internet hosts **even during `--offline` or `S3` hermetic tests**;
  3. Check out symlinks pointing outside CAS (`../../etc/passwd`)!
- **Closure Criterion (`SC-C10`):**
  - Invoke `git` strictly with: `git -c core.hooksPath=/dev/null -c core.symlinks=false -c core.fsmonitor=false -c filter.lfs.smudge= -c filter.lfs.process= -c protocol.ext.allow=never -c submodule.recurse=false` (or extract directly via `git archive --format=tar <rev>` piped into the **exact same hardened tarball extractor** so tarballs and git repos share ONE single zip-slip/symlink/case-collision/size-bomb security boundary!).

---

## Attack 4 — Scale Test Harness (`S1–S16`) Realism & Missing Edge Cases

### Blind Spot SC-C11 [P1-HIGH]: Toy-Stub Benchmark Bias (`600 B/file`, Zero `std/`, Zero Generics, Zero `proven mod`) Invalidates `< 512 MB` RSS & `< 5.5 s` Targets!
- **Code-Verified Attack:** `thread-13`'s own live probe generated `~600 B/file` stubs (`6` trivial functions/file -> `10,000` files = only `6 MB` total source, **25× smaller** than the `150 MB` realistic monorepo cited in Pass 2.1 Challenge 2!). If `gen_scale_graph.py` generates `600 B` toy stubs with zero `std/` imports, zero `Dictionary<K, V>` monomorphizations, zero `@derive`, and zero `proven mod` RUP/Octagon VCs, then `S13–S15` will pass `< 512 MB` RSS and `< 5.5 s` cold while a **real** 10,000-file codebase OOMs!
- **Closure Criterion (`SC-C11`):**
  - Require `gen_scale_graph.py` in `S13–S15` to include a **realistic code mix**: `4–12 KB/file` average (`>= 40–100 MB` total source at `S15`), `>= 20%` `proven mod` files with `requires`/`ensures`/`Span` bounds VCs, `>= 10%` cross-package generic instantiations (`List<T>`/`Dict<K, V>`), `@derive(Equatable, Hashable)`, structs/enums/switches, and transitive `al.std.*` imports!
  - Report **both** `al check`, `al verify --auto`, `al build --fast`, `al build -O2`, Peak RSS (`/usr/bin/time -l`), and linker-only time separately in the benchmark table!

### Blind Spot SC-C12 [P2-MEDIUM]: Missing Critical Edge Cases in `S1–S16` Matrix (`S17–S19`)
The `16`-case matrix (`S1–S16`) omits three high-probability production failure modes:
1. **`S17` — Concurrent Multi-Process CAS Stress:** Launch `4` parallel `al build` invocations simultaneously against a cold Global CAS (same 20-pkg graph) and assert `0` corrupted artifacts, `0` spurious sidecar errors, and byte-identical outputs across all 4!
2. **`S18` — Pathological Filesystem & Path Edge Cases:** Deep workspace paths **`> 260` bytes** (hitting `al_fs.al:387`'s `cand = 256 B` cap!), spaces in workspace directory paths, case-insensitive collision rejection (`Util.al` vs `util.al`), and in-place file edit (`O_WRONLY|O_TRUNC`, zero `dir_mtime` change) validating `SC-C2`!
3. **`S19` — Cross-Package Generic Monomorphization & Diamond Type-Mismatch Negative Suite:** (a) Positive: `B` and `C` both instantiate `CoreD.List<i64>` and link cleanly (`linkonce_odr` / `N_WEAK_DEF`); (b) Negative: `App` tries passing `D@1.2.Token` to `C(D@2.0.Token)` -> rejected cleanly; (c) Negative: `D@1.2` and `D@2.0` both declare `@export("C") fun collide()` -> rejected cleanly before link!

---

## Summary Closure Matrix — All `12` Blind Spots (`SC-C1..SC-C12`)

| ID | Severity | Blind Spot Summary | Concrete Closure Acceptance Criterion |
| :--- | :---: | :--- | :--- |
| **SC-C1** | **P0** | `BSOTA-S1` remote `.alcert` replay violates VCG Trust Gap (`FV-C2`); `P2-2` remote CAS trusts remote `libP.a` binaries blindly; cross-pkg `proven mod`, generics & ThinLTO `PostRaCtCert` unhandled | Zero-trust default compiles fetched `src/<tree_sha256>` locally once into local CAS; remote binary CAS requires explicit `--trust-remote-cas-key` Ed25519 attestation over `(toolchain, tree, almeta, archive)`; enforce `proven mod` seam + generic caller re-verification + final-binary `PostRaCtCert`. |
| **SC-C2** | **P0** | `BSOTA-S2` `dir_mtime` hierarchical seal is empirically unsound on POSIX/APFS/ext4 (in-place file edit leaves `dir_mtime` unchanged!); `.alseal` omits `al.toml`/`al.lock`/flags/env | `O(1)` lock-pin check for immutable CAS deps ONLY; parallel per-file `stat` `(mtime_ns, size, inode, ctime_ns)` for mutable local/`[patch]` packages (never `dir_mtime`!); hash `(al.toml, al.lock, flags, target, toolchain)` into `.alseal`. |
| **SC-C3** | **P0** | `_al$<pkgId>$<mod>$<sym>` fails `clang -std=c11 -Wpedantic -Werror` (`-Wdollar-in-identifier-extension`) and lacks delimiter escaping / global & TLS mangling | Switch to strictly ISO C11-legal length-prefixed mangling `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>` across functions, `static` globals, TLS, and generics; verify `S6` under `clang -std=c11 -Wpedantic -Werror` in `S16`. |
| **SC-C4** | **P0** | `P0-1` inventory missed **16** hardcoded `1024`/`2048`/`4096` `makeSpan` caps in `al_fe_par.al` & `al_par.al` + `al_cache.al:273` | Add `al_fe_par.al`, `al_par.al`, and `al_cache.al` to `P0-1` with dynamic `DriverCtx` capacities; remove `idx *% 1024` (`al_fe_par.al:259`); verify `N = 2,000` with `-j 8 --cache` under ASan/UBSan. |
| **SC-C5** | **P0** | Zero `linkonce_odr`/`weak_odr` linkage in `al` -> cross-package generic monomorphizations (`B` & `C` instantiating `CoreD.List<i64>`) crash `ld_prime` with duplicate symbols | Emit `linkonce_odr` (LLVM), `N_WEAK_DEF`/`STB_WEAK` (TPDE), and `static inline`/dedup (C11) on `.almeta` Section 3 generic/inline instantiations; verify in `S19`. |
| **SC-C6** | **P0** | Diamond split (`S6`) allows cross-version type transmutation without `pkgIdHash` in `SemaTable`; `majorBucket` breaks `0.x`/`0.0.x` SemVer; pure MVS falsely rejects satisfiable transitive upper-bound graphs | Include `pkgIdHash` in nominal type IDs + test rejection in `S19`; use `compatBucket(major, minor, patch)` for `0.x`/`0.0.x`; upgrade resolver to MVS-ordered bounded PubGrub. |
| **SC-C7** | **P0** | Ignores existing `1,214` LOC (`std/tools/pkg*.al` + `compiler/verify/manifest_caps.al`); `[capabilities]` schema clash; name-only `allow_unsafe_deps` enables major-version privilege escalation & `AL-SEC-36` laundering | Reconcile into ONE `[capabilities]` schema using `std/tools/pkg.al`'s `AL-SEC-36` greatest-fixpoint attenuation, pinned by `(name, compatBucket)`/`tree_sha256`, retiring duplicate parsers. |
| **SC-C8** | **P1** | Case-insensitive APFS (macOS default) silently overwrites `Util.al` with `util.al` during extraction | Reject case-folded/NFD duplicate paths in tarball/git extraction & `tree_sha256`; add case-collision attack to `S9`. |
| **SC-C9** | **P1** | Split `.a` + `.a.sha256` sidecars race under concurrent builds; `0555` blocks `rm -rf`; writable Linux hardlinks corrupt Global CAS; zero CAS eviction/GC | Atomic directory/embedded-trailer CAS commits + per-key `flock`; CoW reflink (`clonefile`/`FICLONE`) or copy for `vendor` (never writable hardlinks); add `al cache gc --max-size`. |
| **SC-C10** | **P1** | Git fetch (`S3`/`P1-1`) unhardened against `.git/hooks`, LFS smudge filters, `protocol.ext`, `.gitmodules` offline escape, and git symlinks | Pipe `git -c core.hooksPath=/dev/null -c core.symlinks=false -c submodule.recurse=false -c protocol.ext.allow=never archive --format=tar <rev>` through the ONE hardened tarball extractor. |
| **SC-C11** | **P1** | `600 B/file` toy stubs in `S13–S15` lack `std/` imports, generics, `@derive`, and `proven mod` VCs (25× smaller than realistic monorepos) | Require realistic `4–12 KB/file` corpus (`>= 20%` `proven mod`, `>= 10%` cross-pkg generics, `al.std.*` imports) and report `check`/`verify`/`--fast`/`-O2`/RSS/link separately. |
| **SC-C12** | **P2** | Missing concurrent CAS stress (`S17`), `>260B` path + in-place edit + case-collision tests (`S18`), and shared-generic / cross-version-type / `@export("C")` collision tests (`S19`) | Extend harness from `16` to **`19` mandatory cases (`S1–S19`)** covering all three production edge-case classes. |
