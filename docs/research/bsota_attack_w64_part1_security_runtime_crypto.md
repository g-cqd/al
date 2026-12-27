# BSOTA-48A Adversarial Audit (Part 1 of 3): Waves 57–64 Security, Runtime, Sandbox, Process/FS, PQC/CT & Numeric/Data Regression Hunt

- **Audit Scope:** Waves 57–64 (`al 0.64.0+w64`, `72a28111`) across:
  - **Pass 1:** Runtime, OS Sandbox (`al_sandbox.al`), PEP-723 Script Engine & Cache (`al_script*.al`), Capability FS (`std/io/dir.al`, `atomic_file.al`, `mmap.al`), Process/Pipeline (`std/process/*.al`), `GlobMatcher` (`std/text/glob.al`), and CLI `--timeout` (`al_pkg.al`).
  - **Pass 2:** PQC & Constant-Time Cryptography (`MLKEM1024`, `PQVSS` / `ShamirSecretSharing`, `XWing`, `SLHDSA128s`, `AEGIS256`, `CSPRNG` / `ConstantTime.wipe`) and `W0214` (`insecure_prng_in_crypto_context`).
  - **Pass 3:** Numeric, Stats, Linear Algebra & Data Stack (`Math64` Payne-Hanek, `AsciiNum.parseF64Checked`, `Stats`, `NdSpan` / `LinAlg` / `LinAlgSolve`, `Table` / `TableOps` / `CsvTable` / `Plot`, `CSV`, `XMLWriter`, `TerminalSanitizer`).
  - **Pass 4:** Live-verified finding ledger (`F-01`..`F-15`) & disjoint Wave 66 fix plan.
- **Methodology:** 4-Pass (`4p-bSOTA`) static source review + live adversarial reproducers compiled and executed against `~/.local/bin/al` (`0.64.0+w64`), `al verify --cert=ct`, `al lint`, and ARM64/x86-64 `-O3` LLVM IR & machine-code inspection (`objdump -d`). Zero source files were modified.

---

## Executive Summary

| Severity | Live-Verified Findings | Key Themes |
|---|---:|---|
| **`P0` (Critical / Security & Correctness)** | **2** | `F-01`: `al_sandbox.al` `firstFile` / `outPath` in `/tmp` grants blanket `subpath "/private/tmp"` read (and write for `outPath`), defeating `prepareIsolatedTmpDir` isolation; `F-02`: `DriverScriptMeta.parseScriptMeta` + `foldLocalImports` has two live bypasses (stale cache on transitive `use` imports + trailing garbage after `dependencies = []` bypasses the dependency gate). |
| **`P1` (High / Crypto, Sandbox, FS, Numeric & Sanitizer Bugs)** | **7** | `F-03`: Linux `seccomp-bpf` leaves `io_uring_setup`, `userfaultfd`, `process_vm_readv/writev`, `open_by_handle_at`, `socketpair`, and `sendto` unblocked, and silently ignores `installLinuxSeccomp` failure on Landlock ABI `>= 4`; `F-04`: `AEGIS256.seal` / `AEGIS256.update` FAILS `PostRaCtCert` (`--cert=ct` REJECT `mask=125`, `105` / `18` violations) due to `@export("C")` wrapper / Span bounds branches; `F-05`: `W0214` bypassed by `Stats.nextRandom` (a direct `SplitMix64` wrapper!) inside `constant_time` / `mod *.crypto.*`; `F-06`: `LinAlgSolve.qrFactor` has zero aliasing check (`q == r` or `matrix == q` silently corrupts output); `F-07`: `Plot.barChartSvg` silently returns empty `""` (DoS/data loss) on long/HTML-escaped labels or titles due to fixed `2048 + n*320` stack/heap sizing; `F-08`: `TerminalSanitizer.writeSafe` leaks trailing bytes of CSI sequences longer than 256 bytes (`skipCsiBody` `limit 256`); `F-09`: `CsvTable.fromCsv` silently truncates quoted headers `> 256 B` and quoted string cells `> 4096 B`. |
| **`P2` (Medium / Edge-Case Hardening & Numerical Stability)** | **6** | `F-10`: `Stats.welchTTest` & `TableOps.groupByMean` overflow to `+Inf` / `valid=false` on `1e200` inputs despite `WelfordState` rescaling; `F-11`: `Plot.sparklineTty` overflows `hi - lo` to `+Inf` on `[-1e308, +1e308]`, collapsing max bar to lowest block `▁`; `F-12`: `Dir.openBeneathWalk` & `Dir.resolveParentAndLeaf` fail on valid trailing slash (`openSubdir(b"sub/")`) and double-slash `createFile(b"sub//b.txt")` while `openFile(b"sub//a.txt")` succeeds; `F-13`: `AsciiNum.parseF64Checked` drops digits past 19 without a sticky bit (1-ULP tie-breaking error on `9007199254740993.0001`); `F-14`: `CSV.isFormulaTrigger` misses leading vertical-tab (`0x0B`), form-feed (`0x0C`), and UTF-8 NBSP (`0xC2 0xA0`); `F-15`: `DriverSandbox.prepareIsolatedTmpDir` ignores `mkdir()` failure + `DriverPkgCli.parseTimeoutSecs` silently coerces non-numeric garbage (`"abc"`) to `1s` + `XWing.combine` places label last (`"XWing-1024-v1"`, intentionally non-IRTF) and `ShamirSecretSharing.reconstruct3` lacks duplicate-`x` guard. |

### Controls That Held Firm (Live-Verified Blocked!)
1. **`MLKEM1024` FIPS 203 §7.2 / §7.3 (`std/crypto/ml_kem.al:386-455`):** BOTH `encapsulateChecked`/`encapsulate` AND `decapsulateChecked`/`decapsulate` now delegate to the checked implementations — live test proved corrupted `ek[0..1] = 0xFFF >= 3329` and corrupted `H(ek)` in `dk[3104]` are **rejected and zero-wiped** even through the unchecked `KeyEncapsulation` trait methods!
2. **`PQVSS` & `ShamirSecretSharing.combine` (`std/crypto/shamir.al:183-376`):** `PQVSS.commitShares` delegates to `commitSharesChecked`, rejecting degree-2 shares for `t = 2`, `t = 1` non-constant shares, and `n < t`, and poisoning `rootOut[0] = 0xFF`. `ShamirSecretSharing.combine` rejects duplicate `x = [1, 1]` and `x = 0` fail-closed.
3. **`SLHDSA128s.signWithContext` (`std/crypto/slh_dsa.al:352`):** Live test proved `context.count == 256` (`> 255`) returns `0` cleanly.
4. **`ConstantTime.wipe` DSE Resistance (ARM64 + x86-64 `-O3`):** Inspected emitted LLVM IR (`-O3`, both `arm64` and `x86_64`) — `ConstantTime__wipe_bytes` emits `tail call void @llvm.memset.p0.i64(...)` followed immediately by `call void asm sideeffect "", "r,~{memory}"(ptr %2)`, preventing dead-store elimination on both architectures.
5. **`DriverSandbox.stripSandboxArgs` (`compiler/driver/al_sandbox.al:104-127`):** Live test proved `al run --auto --sandbox=strict script.al -- --sandbox=off` **CANNOT** disable strict mode (`~/.ssh/config`, `~/.SSH/config`, and home writes all stayed blocked, exit `0`), because `isSandboxStopArg` halts at `--` and `.al`.
6. **macOS Seatbelt default-deny & `~/.ssh` / `~/.SSH` protection (`compiler/driver/al_sandbox.al:204-234`):** Live test proved strict mode uses `(deny default)` with parameterized `(param "P0")` allowlists (not regex denylists!), so both `~/.ssh/config` and case-insensitive APFS `~/.SSH/config` were **completely denied**!
7. **`Process` / `Command` EPIPE & SIGPIPE (`std/process/process.al`, `posix.al`):** Live test feeding `256 KiB` stdin into `/usr/bin/true` passed cleanly (`exitCode == 0`, `!timedOut`, zero SIGPIPE crash, zero hang) thanks to `F_SETNOSIGPIPE` (Darwin) / `SIG_IGN` (Linux) + `closeStdinOnPeerHup`.
8. **`GlobMatcher` multi-brace & `**` DoS (`std/text/glob.al`):** Live test with 20 chained `{a,b}` braces (`2^20 = 1,048,576` branches) and 9 chained `**/` stars completed instantaneously (`0` hang, bounded step budget).
9. **`Math64` 1,216-bit Payne-Hanek trig (`std/math/float64_math.al:251-370`):** Live test proved `sin(DBL_MAX) == 0.0049619547891840615` (`< 1e-12` error, `sin^2 + cos^2 == 1.0`), `-0.0` sign preservation, `5e-324` smallest subnormal, and `NaN` / `±Inf` handling all hold!
10. **`Table` / `CsvTable` `i64.min` negation & `LinAlgSolve` 6×6 Hilbert matrix:** Live tests proved `i64.min` (`-9223372036854775808`) formats and exports cleanly without UB/overflow, and `LinAlgSolve.solveLinearSystem` solves the 6×6 Hilbert matrix (`cond ~ 1.5e7`) to `< 1e-6`.
11. **`StagedFile` (`std/io/atomic_file.al`):** Uses `O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`, 64-bit `getentropy` temp suffix, `F_FULLFSYNC` on macOS, opens parent dir fd before `rename`, and syncs parent dir.

---

## Pass 1 — Runtime, OS Sandbox, PEP-723 Scripts, Process/FS, Glob & CLI Audit

### `F-01` (`P0`) — `DriverSandbox.collectParams` Grants Blanket `subpath "/private/tmp"` (or Shared Parent Dir) Read/Write When `firstFile` or `outPath` Lives in `/tmp`
- **Location:** `compiler/driver/al_sandbox.al:335-342`
- **Root Cause:** `prepareIsolatedTmpDir` carefully creates an owner-only `0700` per-invocation directory (`/tmp/al_sb_<pid>_<ts>`) specifically so *"strict sandboxes NEVER grant blanket write access to `/tmp` or shared `$TMPDIR`"* (line 238). However, immediately after, lines `339` and `341` call:
  ```al
  DriverSandbox.internPath(outPath, wantDir: true, rwFlag: 1, ...)
  DriverSandbox.internPath(firstFile, wantDir: true, rwFlag: 0, ...)
  ```
  `copyDirname` strips `firstFile` (`/tmp/script.al`) to `/tmp`, `realpath` resolves it to `/private/tmp`, and `compileSbpl` emits `(allow file-read* file-map-executable (subpath "/private/tmp"))` (or `file-read* file-write*` for `outPath` in `/tmp`!). Any sandboxed script invoked from `/tmp` (or any shared directory like `~/Downloads`) can read every other file in `/private/tmp` (and write anywhere in `/private/tmp` during `al build -o /tmp/foo`).
- **Live Reproducer (Executed on `al 0.64.0+w64`):**
  ```bash
  mkdir -p /tmp/sb_tmp_victim && echo "OTHER_USER_SECRET" > /tmp/sb_tmp_victim/secret.txt
  al run --auto --sandbox=strict /tmp/sb_firstfile_leak.al   # opens /tmp/sb_tmp_victim/secret.txt
  # Observed: read_unrelated_tmp_file_exit=77 (READ GRANTED TO ENTIRE /private/tmp!)
  ```
- **Fix:** For `firstFile` when `wantDir == true` and the parent is a shared world-writable directory (`/tmp`, `/private/tmp`, `/var/tmp`, `/private/var/tmp`), grant `(literal (param "Pk"))` ONLY on `firstFile` itself (not `(subpath "/private/tmp")`)! For `outPath`, grant `(literal (param "Pk"))` on the exact output path (and `.tmp` sidecar) rather than `(subpath "/private/tmp")` with `rwFlag: 1`.

### `F-02` (`P0`) — PEP-723 `DriverScriptMeta` Has Two Live Bypasses: (a) Stale Script Cache on Transitive Local `use` Imports & (b) Trailing-Garbage Bypass of `dependencies = []` Gate
- **Locations:**
  - `compiler/driver/al_script_meta.al:187-204` (`foldLocalImports`)
  - `compiler/driver/al_script_meta.al:47-58, 101-103` (`isEmptyBracketValue`, `parseMetaBodyLine`)
  - `compiler/driver/al_script_meta.al:126-147` (`readDepBytes`)
- **Root Causes:**
  1. **Transitive local imports never hashed (live stale-binary / cache-poisoning bug):** `foldLocalImports` only scans top-level `use <mod>` lines in `wrapped` (`top.al`), folding the SHA-256 of `mid.al`, and **never recurses into `mid.al`** to fold `leaf.al`. Modifying `leaf.al` produces the exact same `al-script-v2` cache key and executes the stale cached binary!
  2. **`isEmptyBracketValue` returns `true` on `dependencies = [] , "evil"`:** Line 54 returns `true` the instant it sees the first `']'` without verifying that only whitespace remains until `hi`! A crafted PEP-723 header `// dependencies = [] , "evil"` sets `meta[3] = 0`, bypassing the unsupported-dependency fail-closed gate.
  3. **`readDepBytes` omits `O_NOFOLLOW`:** Line 128 opens `relPath` with `0x0008_0800` (Linux `O_CLOEXEC|O_NONBLOCK`) / `0x0100_0004` (macOS `O_CLOEXEC|O_NONBLOCK`) without `O_NOFOLLOW`, allowing symlinked local `.al` files to read arbitrary regular files (`<= 16 MiB`) into the cache hash.
- **Live Reproducers (Executed on `al 0.64.0+w64`):**
  - Transitive stale cache: `top.al -> use mid -> use leaf` returning `11`, edit `leaf.al` to return `22`, re-run `al top.al` -> **Observed: `trans_run1=11`, `trans_run2=11` (STALE BINARY EXECUTED!)**.
  - PEP-723 `dependencies = [] , "evil"`: `DriverScriptMeta.parseScriptMeta` returned `meta[3] == 0` -> **Observed: `[expect failed at line 13]` (`meta[3] == 1` FAILED!)**.
- **Fix:**
  1. Add a bounded iterative BFS worklist (depth `<= 16`, max `64` local modules) in `foldLocalImports` to transitively hash all local `use` imports (and open with `O_NOFOLLOW` or canonicalize inside the script directory).
  2. In `isEmptyBracketValue`, after finding `']'`, verify every remaining byte in `(closeIdx + 1)..hi` is ASCII whitespace (`' '`, `'\t'`, `'\r'`); otherwise return `false`.

### `F-03` (`P1`) — Linux `seccomp-bpf` Syscall Coverage Gaps & Silent Failure on Landlock ABI `>= 4`
- **Location:** `compiler/driver/al_sandbox.al:278-310, 450-451`
- **Root Cause:**
  1. `fillSeccompFilter` correctly verifies `AUDIT_ARCH` (blocking 32-bit compat ABI bypasses) and jump offsets are exact, blocking `ptrace`, `mount`, `bpf` (plus `socket`/`connect` when `!allowLoopback`). However, it does **not** block **`io_uring_setup`** (`425` on both arm64/x86_64 — well-known Linux sandbox escape vector), **`userfaultfd`** (`282`/`323`), **`process_vm_readv`/`process_vm_writev`** (`270`/`271` arm64, `310`/`311` x86_64), **`open_by_handle_at`** (`265`/`304`), **`init_module`/`finit_module`**, or **`socketpair`** (`199`/`53`) / **`sendto`** (`206`/`44`) on inherited sockets.
  2. Line 451: `(!secOk && !allowLoopback && abi < 4 && sbMode == 2) ? DriverSandbox.exitStrictFail() : 0` — on Linux kernels `>= 6.7` (`abi >= 4`) or under `--sandbox=loopback`, if `installLinuxSeccomp` fails (`secOk == false`), strict mode **silently returns `0`**, leaving `ptrace`/`mount`/`bpf` completely unblocked!
- **Fix:** Add `io_uring_setup`, `userfaultfd`, `process_vm_readv`, `process_vm_writev`, `open_by_handle_at`, and `socketpair` to `fillSeccompFilter`, and fail closed (`exitStrictFail()`) whenever `!secOk && sbMode == 2` regardless of `abi` or `allowLoopback`.

### `F-12` (`P2`) — `Dir.openBeneathWalk` & `Dir.resolveParentAndLeaf` Inconsistent Trailing-Slash / Double-Slash Handling
- **Location:** `std/io/dir.al:72-97, 108-126`
- **Root Cause:** In `openBeneathWalk`:
  - Passing `b"sub/"` to `d.openSubdir(b"sub/")`: at `i == 3` (`'/'`), `isLast` is `false`, so it opens `sub` and sets `segLo = 4`; at `i == 4` (`rel.count`), `i == segLo` triggers `continue`, exiting the loop, closing `curFd`, and returning `-1` (`.openFailed`).
  - Passing `b"sub//b.txt"` to `d.createFile(b"sub//b.txt")`: `resolveParentAndLeaf` finds `lastSlash = 4`, passes `rel[0..4] = "sub/"` to `openBeneathFd`, which fails for the same reason — even though `d.openFile(b"sub//a.txt")` **succeeds**!
  - Note: `..`, absolute `/etc/passwd`, and symlinks ARE properly blocked (`Path.isSafeRelative` + `O_NOFOLLOW` / `openat2(RESOLVE_BENEATH)`).
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `d.openSubdir(b"sub/")` failed, `d.createFile(b"sub//b.txt")` failed, while `d.openFile(b"sub//a.txt")` succeeded (`subTrail == false`, `dblOpen == true`, `dotDot == false`, `dblCreate == false`).
- **Fix:** Trim trailing `'/'` in `openBeneathWalk` (and trim trailing `'/'` on `lastSlash` in `resolveParentAndLeaf`) or consistently reject empty path segments (`//`) in `Path.isSafeRelative`.

### `F-15` (`P2`) — Residual Minor Driver Hardening Gaps (`al_sandbox.al:261`, `al_pkg.al:320`, `al_sandbox.al:76`)
1. `compiler/driver/al_sandbox.al:261`: `prepareIsolatedTmpDir` ignores the return value of `mkdir(outBuf.ptr, 448)` — if a pre-existing attacker-owned directory collides on the predictable `pid + clock_gettime` suffix, `prepareIsolatedTmpDir` still sets `TMPDIR` and grants `rwFlag: 1` to it! Fix: verify `mkdir == 0` (retry up to 8 times with `getentropy` / `arc4random` randomness, else fail closed).
2. `compiler/driver/al_pkg.al:320-330`: `parseTimeoutSecs("abc")` silently sets `ms = 0` and clamps to `1s` instead of flagging invalid CLI input, and `extFlags` timeout bits `16..31` are cleanly disjoint from lower flags (`0..15`) and clamped `1..65535` (no overflow/collision!).
3. `compiler/driver/al_sandbox.al:73-77`: `isSandboxStopArg` only stops on `--`, `-`, or paths ending in `.al` — extensionless shebang scripts (`al --sandbox=strict /path/to/myscript`) are currently rejected by the CLI dispatcher unless `.al` is used, so there is no live bypass today, but stopping at any non-flag positional argument after the subcommand would future-proof it.

---

## Pass 2 — PQC Cryptography, Constant-Time Verification & `W0214` Lint Audit

### `F-04` (`P1`) — `AEGIS256.seal` / `AEGIS256.update` Fails Live `PostRaCtCert` (`--cert=ct` REJECT `mask=125`)
- **Location:** `std/crypto/aegis256.al:63-135, 284-305` + `@export("C")` FFI wrapper codegen
- **Live Verification (Executed on `al 0.64.0+w64` at `-O3` ARM64):**
  - `al build --auto --emit=obj -O3 /tmp/audit_aegis3.al -o /tmp/audit_aegis3.o` -> `al verify --cert=ct /tmp/audit_aegis3.o`:
    `REJECT mask=125 (1211 insns, 2 barriers, 1 dit, 105 violations, 0.15 ms)`
  - Minimal `AEGIS256.update(&st, m16)` wrapper:
    `REJECT mask=125 (106 insns, 2 barriers, 2 dit, 18 violations, 0.13 ms)`
  - **ARM64 `-O3` Disassembly Finding (Good News + Bad News):**
    - **Good News:** Inside `___al_ffi_aegisRegEntry` itself (`0x08..0x9c`), the AEGIS-256 AES state (`q0..q5`) stays **100% in NEON registers** with **0 stack spills**, uses hardware `aese.16b` / `aesmc.16b` / `eor3.16b`, brackets execution with `msr DIT, #0x1` / `csdb` / `msr DIT, x8`, and has zero secret-dependent branches!
    - **Bad News:** Two reasons caused `PostRaCtCert` `REJECT mask=125`:
      1. The compiler's `@export("C")` ABI wrapper `_aegisRegEntry` emits pointer/length null-check branches (`cbz x1`, `cbz x0`) outside the `DIT` region, AND `___al_ffi_aegisRegEntry` still emits 2 runtime Span bounds-check branches (`cmp x9, #0x5f; b.ls brk #0x1`) even though `spec { requires st.count >= 96 && m16.count >= 16 }` holds.
      2. In `AEGIS256.seal`, `update` / `aesRoundScalar` fallbacks and padding branches trigger `PostRaCtCert` rejections across the object file.
- **Fix:** Add a dedicated `t_aegis256_ct_cert.al` CI gate verifying `al verify --cert=ct` passes on `AEGIS256.updateAndFinalizeReg` / `AEGIS256.encryptToTag` (eliminating non-CT branches / dead scalar paths under `-O3` and teaching `PostRaCtCert` or C-ABI export wrappers to satisfy DIT/branch invariants cleanly).

### `F-05` (`P1`) — `W0214` (`insecure_prng_in_crypto_context`) Bypassed by `Stats.nextRandom` & Non-`crypto`-Named Modules
- **Location:** `compiler/lint/lint_checks.al:301-322`
- **Root Cause:**
  1. `isInsecurePrngIdent` only checks literal identifiers `FastRandom` and `SplitMix64`. However, `std/math/stats.al:134` exports `pub static fun nextRandom(state: inout u64) -> u64`, which is a direct wrapper around `SplitMix64.step` + `SplitMix64.mix`! Calling `Stats.nextRandom(&s)` inside `mod my.crypto.keygen` AND inside `spec { effects constant_time }` **completely bypasses `W0214`**!
  2. Outside `constant_time` functions, `cryptoModuleKind` only triggers when the module name contains the substring `"crypto"` — a module named `mod app.auth.tokens` or `mod app.tls.nonce` calling `FastRandom` in a function named `cryptoKeyGen` or `signNonce` produces **0 `W0214` warnings**!
- **Live Reproducer (Executed on `al 0.64.0+w64`):**
  ```al
  proven mod my.crypto.keygen
  use al.std.math.stats
  pub struct BypassW0214 {
      pub static fun genKey() -> u64
      spec { effects constant_time, no_alloc, no_recursion } {
          var s: u64 = 12345
          Stats.nextRandom(&s)
      }
  }
  ```
  `al lint /tmp/audit_w0214_c.al` -> **Observed: `al lint: 1 files | 0 violations (0.16 ms)` (BYPASSED!)**.
- **Fix:** Add `nextRandom` (when called on `Stats`) and `Xoshiro256StarStar` / `Lcg` / `Pcg32` to `isInsecurePrngIdent`, and extend `W0214` to also trigger on functions whose names match sensitive crypto verbs (`keygen`/`nonce`/`token`/`sign`/`encrypt`/`seal`/`hmac`/`kdf`/`secret`) in any module.

### Pass 2 Notes (`P2` / Informational — Captured in `F-15`)
- **`XWing` (`std/crypto/xwing.al:31-50`):** Uses `ML-KEM-1024` + `X25519` + `SHA3-256(ss_M || ss_X || ct_X || pk_X || "XWing-1024-v1")` (label **suffix**, Level 5). By contrast, IRTF `draft-connolly-cfrg-xwing-kem` specifies `ML-KEM-768` + `X25519` with label **prefix** `SHA3-256(0x5c2e2f2f5e5c || ss_M || ss_X || ct_X || pk_X)`. `xwing.al` documents its intentional domain separation clearly, so this is NOT a cross-protocol confusion bug, but callers expecting wire-interoperable IRTF X-Wing (`ML-KEM-768`) must be explicitly warned (or offered `XWing768Ietf`).
- **`ShamirSecretSharing.reconstruct3` (`std/crypto/shamir.al:168-179`):** Unlike `combine`, `reconstruct3` has no duplicate-`x` or `x == 0` guard (`GF256.inv(0) == 0` silently corrupts the output byte). Live test confirmed `reconstruct3(0xAA, 0xBB, 0xCC, 1, 1, 2)` silently returns a corrupted byte.

---

## Pass 3 — Numeric, Stats, LinAlg, Data Table, Plot, CSV, XML & TerminalSanitizer Audit

### `F-06` (`P1`) — `LinAlgSolve.qrFactor` Missing Aliasing Check (`q == r` or `matrix == q` Silently Corrupts Output)
- **Location:** `std/math/linalg_solve.al:271-289`
- **Root Cause:** While `luFactor` (`copyIfDisjoint`) and `choleskyFactor` (`LinAlg.rangesOverlap`) explicitly reject aliased buffers with `MathError.aliasedOutput`, `qrFactor` performs **zero overlap checks** between `matrix`, `q`, and `r`. Calling `LinAlgSolve.qrFactor(matrix: m, into: q, into: q)` overwrites `r` with identity `I` during initialization and silently returns garbage with no error.
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `LinAlgSolve.qrFactor(matrix: m, into: q, into: q)` returned without throwing (`PASS` on `expect(qrAliasedOk)` in `PASS 3B`).
- **Fix:** Add `LinAlg.rangesOverlap` checks in `qrFactor` rejecting overlap between `(q, r)`, `(matrix, q)`, and `(matrix, r)` (or allow exact-same `matrix == r` only after verifying disjoint `q`).

### `F-07` (`P1`) — `Plot.barChartSvg` (and `lineChartSvg` / `scatterChartSvg`) Silently Returns Empty `""` on Long or Entity-Expanded Titles/Labels
- **Location:** `std/data/plot.al:163, 224, 274`
- **Root Cause:** `barChartSvg` allocates a fixed `buf = Span<u8>(heap: 2048 +% n *% 320)`, ignoring `title.count` and each `labels.sliceAt(i).count`. XML escaping expands `<`/`>` by `4×` (`&lt;`) and `"`/`'` by `6×` (`&quot;`), and `title` is emitted **twice** (`<title>` + `<text>`). When the rendered SVG exceeds `buf.count`, `XMLWriter` poisons `st[1] = 1` and `finishSvg` returns an **empty string `""`** — a trivial single-row DoS / silent data loss!
- **Live Reproducer (Executed on `al 0.64.0+w64`):** Passing a 400-byte title and 400-byte label of `'<'` to `Plot.barChartSvg` returned `svg.count == 0` (`PASS` on `expect(svg.count == 0)` in `PASS 3C`).
- **Fix:** Pre-compute required capacity as `2048 + title.count * 12 + sum(labels.sliceAt(i).count * 6) + n * 320` (capped safely, e.g. `16 MiB`) across `barChartSvg`, `lineChartSvg`, and `scatterChartSvg`.

### `F-08` (`P1`) — `TerminalSanitizer.writeSafe` Leaks Trailing Bytes of CSI Sequences Longer Than 256 Bytes
- **Location:** `std/text/terminal_sanitize.al:33-42` (`skipCsiBody`)
- **Root Cause:** `skipCsiBody` loops `while i < src.count limit 256`. If an attacker sends `ESC [` followed by 278 parameter bytes (`0x30`, `'0'`) and final byte `'m'` (total 281 bytes, valid in xterm/VTE/iTerm2), `skipCsiBody` stops at byte 258 and returns control to `writeSafe`, which emits the remaining `22` `'0'` bytes and `'m'` verbatim to the terminal! Worse, an attacker can embed a second escape or spoof text after 256 parameter bytes.
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `ESC [ + '0'*278 + 'm' + 'X'` passed to `TerminalSanitizer.writeSafe` produced `tn == 24` bytes (`> 1`, leaking `000...mX` — `PASS` on `expect(tn > 1)` in `PASS 3C`!).
- **Fix:** Increase `skipCsiBody` loop cap to match `skipOscBody` (`limit 65_536`) and if the cap is hit without finding a valid CSI terminator (`0x40..0x7E`), fail closed by returning `src.count` (dropping the rest of the malformed/overlong escape sequence rather than resuming plaintext emission).

### `F-09` (`P1`) — `CsvTable.fromCsv` Silently Truncates Quoted Headers `> 256 B` and Quoted String Cells `> 4096 B`
- **Location:** `std/data/csv_table.al:42, 161`
- **Root Cause:** `parseHeaderRow` uses a fixed `var unesc = Span<u8>(stack: 256)` and `parseStrCol` uses `var unesc = Span<u8>(stack: 4096)` even though `CsvReadOptions.defaults().maxFieldBytes` is `1_048_576` (`1 MiB`)! `CSV.unescape` truncates at `unesc.count` without setting an error flag, silently corrupting valid RFC 4180 CSV data.
- **Live Reproducer (Executed on `al 0.64.0+w64`):** A CSV with a 300-byte quoted header `"HHH...H"\n1\n` parsed as `ct.columnCount == 1` with `ct.columnName(0).count == 256 < 300` (`PASS` on `expect(ct.columnName(0).count < 300)` in `PASS 3C`!).
- **Fix:** Allocate a dynamic `unesc` buffer when `f.end - f.start > 256` (or `> 4096`), bounded by `options.maxFieldBytes`, with `defer { unesc.deallocate() }`.

### `F-10` (`P2`) — `Stats.welchTTest` & `TableOps.groupByMean` Overflow to `+Inf` / `valid=false` on `1e200` Inputs
- **Locations:**
  - `std/math/stats.al:335-349` (`Stats.welchTTest`)
  - `std/data/table_ops.al:341-354` (`TableOps.accumGroupMean`)
- **Root Cause:**
  1. `WelfordState.stddev` avoids overflow by computing `sqrt(m2 / (n - 1)) * scale`, but `WelfordState.variance` computes `(m2 / (n - 1)) * scale * scale` (`(1e200)^2 = +Inf`). `Stats.welchTTest` calls `wx.variance` and `vy = wy.variance / n`, causing `se2 = +Inf` -> `valid == false` for `1e200` samples!
  2. `TableOps.accumGroupMean` uses an **unscaled** inline Welford recurrence (`oldM2 + d1 * (x - nextMean)`), so `(1e200)^2` overflows `m2` to `+Inf` and `stddev` becomes `+Inf`!
- **Live Reproducers (Executed on `al 0.64.0+w64`):**
  - `Stats.welchTTest([1e200, 2e200, 3e200], [4e200, 5e200, 6e200])` -> `wtBig.valid == false` (`PASS` in `PASS 3B`).
  - `TableOps.groupByMean` on `[1e200, 2e200]` -> `Math64.isInfinite(stddev) == true` (`PASS` in `PASS 3C`).
- **Fix:** In `welchTTest`, compute `sx = wx.stddev / sqrt(nX)`, `sy = wy.stddev / sqrt(nY)`, and `se = Math64.hypot(sx, sy)` (zero squaring overflow up to `1e307`!). In `TableOps.groupByMean`, store a per-group `scale` array (mirroring `WelfordState`) or delegate to `WelfordState`.

### `F-11` (`P2`) — `Plot.sparklineTty` Overflows `hi - lo` to `+Inf` on `[-1e308, +1e308]`
- **Location:** `std/data/plot.al:344-350`
- **Root Cause:** `let span: f64 = hi > lo ? (hi - lo) : 1.0`. When `lo = -1e308` and `hi = +1e308`, `hi - lo = +Inf`, so `(values[i] - lo) / +Inf = 0.0` (or `NaN` when `values[i] - lo` also overflows to `+Inf`), collapsing the highest data point to the lowest block character `▁` (`0x81`)!
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `Plot.sparklineTty([-1e308, 0.0, 1e308])` produced `spB[8] == 0x81` (`▁` instead of `█` `0x88` — `PASS` in `PASS 3C`!).
- **Fix:** Compute `let halfSpan: f64 = hi * 0.5 - lo * 0.5` and `norm = ((values[i] * 0.5 - lo * 0.5) / halfSpan)` (never overflows for any finite `f64`!).

### `F-13` (`P2`) — `AsciiNum.parseF64Checked` Loses Sticky Bit Past 19 Significant Digits (1-ULP Halfway Rounding Error)
- **Location:** `std/text/ascii_num.al:303-315` (`scanF64Mantissa`)
- **Root Cause:** When `sigDigits >= 19`, `scanF64Mantissa` drops all remaining fractional digits without recording a sticky bit. On exact halfway ties such as `"9007199254740993.0001"` (`2^53 + 1 + 1e-4`), the trailing `'1'` is dropped, so IEEE-754 round-to-nearest-even rounds **down** to `9007199254740992.0` instead of **up** to `9007199254740994.0`.
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `AsciiNum.parseF64Checked(b"9007199254740993.0001", ...)` returned `9007199254740992.0` (`PASS` on `expect(tieUpWrong)`).
- **Fix:** Track a boolean `stickyNonZero` when any dropped digit past `sigDigits == 19` is `'1'..'9'`, and add a tiny sub-ULP nudge (`mLo += 0.25` when `stickyNonZero && (mant & 1) == 1` or fold into the double-double low limb) before rounding to `f64`.

### `F-14` (`P2`) — `CSV.isFormulaTrigger` Misses Leading `\v` (`0x0B`), `\f` (`0x0C`), and UTF-8 NBSP (`0xC2 0xA0`)
- **Location:** `std/encoding/csv.al:228-236`
- **Root Cause:** `isFormulaTrigger` only skips ASCII space (`' '`) before checking `=`, `+`, `-`, `@`, `\t`, `\r`, `\n`, and fullwidth `＝＋－＠`. Leading vertical tab (`0x0B`), form feed (`0x0C`), or UTF-8 NBSP (`0xC2 0xA0`) bypasses `isFormulaTrigger` (some spreadsheet parsers strip Unicode/ASCII whitespace before formula evaluation). Also note: `XMLWriter.startTag` / `writeAttribute` do not validate tag/attribute names (safe for `Plot` which uses static literals, but callers passing untrusted tag names could inject XML attributes).
- **Live Reproducer (Executed on `al 0.64.0+w64`):** `CSV.isFormulaTrigger` returned `false` on `[0x0B, '=','1','+','1']`, `[0x0C, '=','1','+','1']`, and `[0xC2, 0xA0, '=','1','+','1']` (`PASS`).
- **Fix:** Treat `0x0B` (`\v`), `0x0C` (`\f`) as formula triggers directly, and skip UTF-8 NBSP (`0xC2 0xA0`) in the leading whitespace loop.

---

## Pass 4 — Ranked Findings Ledger & Disjoint Wave 66 Fix Plan

| ID | Sev | Area | File:Line | Live Repro? | Summary |
|---|---|---|---|---|---|
| **`F-01`** | **`P0`** | Sandbox | `compiler/driver/al_sandbox.al:339-341` | **YES** (exit `77`) | `firstFile`/`outPath` in `/tmp` grants `(subpath "/private/tmp")` read/write, defeating `prepareIsolatedTmpDir` |
| **`F-02`** | **`P0`** | Script Cache / PEP-723 | `compiler/driver/al_script_meta.al:47-58,128,187-204` | **YES** (`11` stale; `meta[3]==0`) | Stale cache on transitive `use` imports; `dependencies = [] , "evil"` bypasses dep gate; missing `O_NOFOLLOW` in `readDepBytes` |
| **`F-03`** | **`P1`** | Linux Sandbox | `compiler/driver/al_sandbox.al:278-310,451` | Static + BPF trace | Missing `io_uring_setup`/`userfaultfd`/`process_vm_*`/`open_by_handle_at`/`socketpair`; ignores `seccomp` fail on ABI `>= 4` |
| **`F-04`** | **`P1`** | PQC / CT | `std/crypto/aegis256.al:63-135,284-305` | **YES** (`REJECT mask=125`) | `AEGIS256.seal` / `AEGIS256.update` fail `PostRaCtCert` (`--cert=ct`, `105` / `18` violations despite clean register AES core) |
| **`F-05`** | **`P1`** | Lint `W0214` | `compiler/lint/lint_checks.al:301-322` | **YES** (`0` violations) | `Stats.nextRandom` (`SplitMix64` wrapper) inside `constant_time` / `mod *.crypto.*` bypasses `W0214` |
| **`F-06`** | **`P1`** | LinAlg | `std/math/linalg_solve.al:271-289` | **YES** (`qrAliasedOk`) | `LinAlgSolve.qrFactor` missing `rangesOverlap` aliasing check (`q == r` silently corrupts output) |
| **`F-07`** | **`P1`** | Data / Plot | `std/data/plot.al:163,224,274` | **YES** (`svg.count == 0`) | `Plot.*ChartSvg` fixed buffer silently returns empty `""` on long/XML-escaped titles or labels |
| **`F-08`** | **`P1`** | Sanitizer | `std/text/terminal_sanitize.al:33-42` | **YES** (`tn == 24 > 1`) | `skipCsiBody` `limit 256` leaks trailing bytes of >256-byte CSI escape sequences into stdout |
| **`F-09`** | **`P1`** | Data / CSV | `std/data/csv_table.al:42,161` | **YES** (`256 < 300`) | `CsvTable.fromCsv` silently truncates quoted headers `> 256 B` and quoted string cells `> 4096 B` |
| **`F-10`** | **`P2`** | Stats / Data | `std/math/stats.al:335-349`, `std/data/table_ops.al:341-354` | **YES** (`!valid`, `+Inf`) | `welchTTest` & `TableOps.groupByMean` overflow `m2`/`variance` to `+Inf` on `1e200` inputs |
| **`F-11`** | **`P2`** | Data / Plot | `std/data/plot.al:344-350` | **YES** (`0x81` `▁`) | `Plot.sparklineTty` overflows `hi - lo` to `+Inf` on `[-1e308, +1e308]`, collapsing max bar |
| **`F-12`** | **`P2`** | Capability FS | `std/io/dir.al:72-126` | **YES** (`!subTrail`, `!dblCreate`) | `openBeneathWalk` / `resolveParentAndLeaf` fail on trailing `'/'` (`openSubdir(b"sub/")`) & `createFile(b"sub//b.txt")` |
| **`F-13`** | **`P2`** | Numeric | `std/text/ascii_num.al:303-315` | **YES** (`9007199254740992.0`) | `parseF64Checked` drops digits past 19 without sticky bit -> 1-ULP tie-breaking error |
| **`F-14`** | **`P2`** | Encoding | `std/encoding/csv.al:228-236` | **YES** (`false`) | `CSV.isFormulaTrigger` misses leading `\v` (`0x0B`), `\f` (`0x0C`), and UTF-8 NBSP (`0xC2 0xA0`) |
| **`F-15`** | **`P2`** | Misc Hardening | `al_sandbox.al:261`, `al_pkg.al:320`, `shamir.al:168` | **YES** | Unchecked `mkdir` in `prepareIsolatedTmpDir`; `parseTimeoutSecs("abc") == 1`; `reconstruct3` missing dup-`x` check |

### Recommended Disjoint Wave 66 Fix Tasks
1. **Task W66-A (Sandbox + Script Hardening — `F-01`, `F-02`, `F-03`, `F-15a/b`):**
   - Exclusive files: `compiler/driver/{al_sandbox,al_script_meta,al_pkg}.al` + regression test `compiler/tests/t_bsota48_sandbox_script_hardening.al`.
   - Fix `(literal)` confinement for shared `/tmp` `firstFile`/`outPath`, check `mkdir == 0` with `getentropy` retry in `prepareIsolatedTmpDir`, expand Linux `seccomp-bpf` (`io_uring_setup`, `userfaultfd`, `process_vm_*`, `open_by_handle_at`, `socketpair`) + fail-closed `sbMode == 2`, transitive BFS `foldLocalImports` with `O_NOFOLLOW`, and strict trailing-whitespace check in `isEmptyBracketValue`.
2. **Task W66-B (Crypto/CT + `W0214` + `Dir` — `F-04`, `F-05`, `F-12`, `F-15c`):**
   - Exclusive files: `std/crypto/{aegis256,shamir}.al`, `compiler/lint/lint_checks.al`, `std/io/dir.al` + regression tests.
   - Make `AEGIS256` pass `al verify --cert=ct` cleanly, add `Stats.nextRandom`/`Xoshiro256StarStar` + crypto function-name heuristics to `W0214`, normalize trailing `'/'` in `Dir.openBeneathWalk` & `resolveParentAndLeaf`, and add duplicate-`x`/`x==0` guard in `ShamirSecretSharing.reconstruct3`.
3. **Task W66-C (Numeric, LinAlg, Data/Plot & Sanitizers — `F-06`, `F-07`, `F-08`, `F-09`, `F-10`, `F-11`, `F-13`, `F-14`):**
   - Exclusive files: `std/math/{linalg_solve,stats}.al`, `std/data/{plot,csv_table,table_ops}.al`, `std/text/{terminal_sanitize,ascii_num}.al`, `std/encoding/csv.al` + regression tests.
   - Add `qrFactor` aliasing rejection, dynamic SVG capacity & overflow-free `halfSpan` in `Plot`, 65K fail-closed `skipCsiBody` in `TerminalSanitizer`, dynamic unescape buffer in `CsvTable`, overflow-free `hypot` in `welchTTest` + scaled Welford in `TableOps.groupByMean`, sticky-bit rounding in `AsciiNum.parseF64Checked`, and `\v`/`\f`/NBSP in `CSV.isFormulaTrigger`.
