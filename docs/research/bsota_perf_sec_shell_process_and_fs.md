# Beyond-SOTA Study #40 (`BSOTA-40`): Zero-Shell `Command` N-Stage Pipelines, FS/Path/Symlink/TOCTOU/FD-Leak/Arg-Injection Hardening & Zero-Copy Pipe/FS Performance

> **Task:** `t876` (Wave 56b — Class 2 Scripting/Systems 4p-bSOTA Deep Study: Performance, Memory/Energy Efficiency, Safety & Security)
> **Scope:** `std/process/` (`process.al`, `pipeline.al`, `posix.al`, `types.al`, `args.al`), `std/io/` (`file.al`, `path.al`, `atomic_file.al`, `mmap.al`, `posix.al`, `stdio.al`, `stream.al`), `std/text/glob.al`, `std/sandbox/`, and `examples/scripts/repo_audit.al`.
> **Baseline:** Self-hosted `al 0.52.0` (Apple M2 Pro, macOS `arm64`, `HEAD` post-Wave 56, `3,810` LOC across the 16 audited files).
> **Design Guardrails:** Zero new buffer/allocator wrapper types (`Span<T>`, `OutputSpan<T>`, `Array<T>`, `String`/`Substring` ONLY); zero `.create(...)` factories; zero legacy retrocompat aliases; strict readability & legibility (`lowerCamelCase`, `<= 500L`/file, `CC <= 12`).

---

## Executive Summary (4-Pillar Verdict)

Empirical probing of `std/process/` and `std/io/` uncovered **one live-reproduced P0 deadlock** (`256 KiB` `Process.runWithInput("/bin/cat")` hangs forever past `timeoutMs = 200`!), **two CWE-403 FD-leak hazards** (non-atomic `pipe` + `fcntl(FD_CLOEXEC)` race & `adddup2(fd, fd)` + `addclose(fd)` bug when parent closed FD `0`/`1`/`2`), **four CWE-367/CWE-59 filesystem TOCTOU/symlink bugs** (`File.exists` blocking on FIFOs, `File.writeText` following symlinks without `O_NOFOLLOW` or atomic rename, `StagedFile.commit` opening `dir` without `O_DIRECTORY | O_NOFOLLOW` and skipping `F_FULLFSYNC` on macOS, Darwin-only constants hardcoded in `std/io/posix.al`), **two glob correctness/duplication defects** (`std/io/path.al`'s `Glob.matches("std/*.al", "std/a/b/c.al") == true`, and `std/text/glob.al`'s `GlobMatcher.matches("a/**/b", "a/b") == false`), and **three performance/energy drains** (`4 KiB` pipe read loop = `16×` syscall storm, `usleep(1_000)` 1,000 Hz wake-up spin waiting for child exit, and zero in-kernel `clonefile`/`copy_file_range`/`splice` zero-copy paths).

Replacing raw `Span<u64>` pointer casting (`examples/scripts/repo_audit.al:18-29`) with a legible, zero-shell **`Command` / `Pipeline` (`N` stages)** builder and capability-anchored **`Dir` (`openat`/`openat2(RESOLVE_BENEATH)`) + `FS` + unified `Glob`** eliminates every single vulnerability above while cutting copy count to **`0`** on file-to-file/pipe-to-file transfers and cutting idle child-wait wakeups from **`1,000 Hz` to `0 Hz`**.

---

## Pass 1 — External Primary Literature & Kernel/Security Standards (Fetched Live)

| Standard / System | Primary Source (Fetched Live) | Core Mechanism & Security/Performance Property | Direct Application to `al` |
|---|---|---|---|
| **Linux `openat2(2)`** (Linux 5.6+) | [man7.org/linux/man-pages/man2/openat2.2.html](https://man7.org/linux/man-pages/man2/openat2.2.html) | Extensible `struct open_how { flags, mode, resolve }`; `RESOLVE_BENEATH \| RESOLVE_NO_MAGICLINKS \| RESOLVE_NO_SYMLINKS` enforces atomic kernel-level confinement beneath `dirfd` in **1 syscall**, eliminating CWE-22 path traversal, `/proc/self/fd` magic links, and CWE-367 TOCTOU symlink races. | Foundation for `Dir` capability handles on Linux (`syscall(SYS_openat2)`); component-wise `openat(..., O_NOFOLLOW \| O_CLOEXEC \| O_DIRECTORY)` fallback on macOS/older kernels. |
| **Rust `cap-std`** (Bytecode Alliance) | [github.com/cap-std/cap-std](https://github.com/cap-std/cap-std/blob/main/README.md) | Eliminates ambient authority via explicit `Dir` handle (`dir.open("sub/file")`); chooses `RESOLVE_BENEATH` over `RESOLVE_IN_ROOT` so absolute paths/symlinks always fail closed (`PermissionDenied`) instead of silently re-rooting. | Adopt `Dir` (`linear struct Dir: Releasable`) for sandboxed scripting & server I/O while keeping ergonomic ambient `File.readText` / `FS.*` hardened with `O_CLOEXEC` & `O_NOFOLLOW` options. |
| **POSIX `posix_spawn(3)` + Apple `POSIX_SPAWN_CLOEXEC_DEFAULT`** | [man7.org `posix_spawn(3)`](https://man7.org/linux/man-pages/man3/posix_spawn.3.html), [Apple `posix_spawnattr_setflags(3)`](https://keith.github.io/xcode-man-pages/posix_spawnattr_setflags.3.html) | Uses `clone(CLONE_VM \| CLONE_VFORK)` (glibc >= 2.24) or kernel `posix_spawn` syscall (Darwin), avoiding `fork()` page-table duplication & multithreaded lock deadlocks. Apple's **`POSIX_SPAWN_CLOEXEC_DEFAULT` (`0x4000`)** atomically closes *every* FD except those explicitly listed in `file_actions` — eliminating multithreaded CWE-403 FD-inheritance races completely! | Mandatory `POSIX_SPAWN_CLOEXEC_DEFAULT` on Darwin + `pipe2(O_CLOEXEC)` / `O_CLOEXEC` everywhere on Linux; enforce `fd != targetFd` guard before `addclose(fd)` after `adddup2(fd, targetFd)`. |
| **Linux `copy_file_range(2)` & `splice(2)`** | [man7.org `copy_file_range(2)`](https://man7.org/linux/man-pages/man2/copy_file_range.2.html), [man7.org `splice(2)`](https://man7.org/linux/man-pages/man2/splice.2.html) | In-kernel zero-copy transfer: `copy_file_range` exploits Btrfs/XFS/NFS reflinks & server-side copy without touching userspace; `splice` moves page-cache page references between pipe and file/pipe (`0` byte copies, `0` userspace buffers). | Back `FS.copyFile` with `copy_file_range(2)` on Linux (`EXDEV`/`ENOSYS`/`EOPNOTSUPP` fallback to 64 KiB buffer loop) and `Command.pipeToFile` with `splice(2)`. |
| **Apple `clonefile(2)` / `fclonefileat(2)`** | [Apple `clonefile(2)`](https://keith.github.io/xcode-man-pages/clonefile.2.html) | APFS atomic `O(1)` copy-on-write file clone (`CLONE_NOFOLLOW_ANY \| CLONE_RESOLVE_BENEATH`, strips `setuid`/`setgid`, fails with `EEXIST` if target exists). | Primary fast path for `FS.copyFile` on macOS APFS (`O(1)` instant CoW clone, `0` data blocks copied; fallback to `fcopyfile`/`64 KiB` loop on `ENOTSUP`/`EXDEV`). |
| **Russ Cox — Linear-Time Glob Matching (2017)** | [research.swtch.com/glob](https://research.swtch.com/glob) | Proves naive recursive glob matching (`ls (a*)^8 b` on `a^100`) takes **7.19 minutes** (BSD/macOS libc, Bash, Zsh) vs **1.56 ms** with single-checkpoint non-backtracking (`O(P * T)` worst case), and documents glob-bomb CVEs (**CVE-2001-1501**, **CVE-2010-2632** `*/../*/../*`, **CVE-2005-0256** `***...`). | Retain Russ Cox linear-time algorithm in unified `std/text/glob.al`, delete duplicate `std/io/path.al:Glob`, fix `**/` zero-segment semantics, and enforce `maxEntries` + `maxDepth` + `(dev, ino)` cycle guard on `FS.glob`. |
| **MITRE CWE-78 / CWE-88 / CWE-367 / CWE-403 & Bun/Python Advisories** | [CWE-78](https://cwe.mitre.org/data/definitions/78.html), [CWE-88](https://cwe.mitre.org/data/definitions/88.html), [CWE-367](https://cwe.mitre.org/data/definitions/367.html), [CWE-403](https://cwe.mitre.org/data/definitions/403.html), [Bun Shell Docs](https://bun.sh/docs/runtime/shell), [Python `subprocess` Docs](https://docs.python.org/3/library/subprocess.html) | Zero-shell `argv` stops CWE-78, **NOT CWE-88 Argument Injection** (CVE-2022-36069, CVE-2019-13475 `-exec`, Bun's `git ls-remote origin --upload-pack=...`). Python 3.15 explicitly warns against `stdin.write` before `communicate()` deadlocks and moved `Popen.wait(timeout)` from `usleep` polling to `pidfd_open+poll` / `kqueue(EVFILT_PROC, NOTE_EXIT)`. | Provide explicit `.endOfFlags()` (`"--"`) & `.pathArg(p)` (rejects leading `-` or prefixes `./` + rejects NUL bytes); unify `stdin`/`stdout`/`stderr` in **one** non-blocking `poll(2)` loop; replace `usleep(1_000)` with `kqueue`/`pidfd_open`. |

---

## Pass 2 — Empirical Audit & Live Measurements (`std/process/`, `std/io/`, `std/text/glob.al`)

### 2.1 Live Measured Baselines (Apple M2 Pro, `al 0.52.0`, `-O2`)

| Probe / Benchmark | Live Measurement | Finding |
|---|---:|---|
| `Process.run("/bin/echo", ["ok"])` (`N = 20` avg) | **`0.96 ms`** (`963,847 ns`) | Competitive baseline (`posix_spawnp`), zero shell overhead. |
| `ProcessPipeline.pipe2("/bin/echo" \| "/usr/bin/tr")` (`N = 20` avg) | **`1.15 ms`** (`1,149,337 ns`) | Kernel pipe wiring works, but limited to 2 stages and leaks stage-1 `stderr`. |
| `Process.runWithInput("/bin/cat", 128 KiB, timeoutMs: 200)` | `9.9 ms` (`rc = 0`) | Barely fits inside Darwin's `64 KiB` inPipe + `64 KiB` outPipe high-water mark. |
| **`Process.runWithInput("/bin/cat", 256 KiB, timeoutMs: 200)`** | **HUNG `> 1,500 ms` (killed by harness!)** | **P0 LIVE DEADLOCK CONFIRMED!** Timeout never even fires! |
| `GlobMatcher.matches("(a*)^8b", "a"^100)` (`N = 1,000` avg) | **`237 ns`** (`0.00024 ms`) | Confirmed ReDoS-immune (`> 1.8M×` faster than BSD `glob(3)`!). |
| `GlobMatcher.matches("a/**/b", "a/b")` | **`false` (BUG!)** | Breaks zero-directory `**/` semantics (`src/**/*.al` misses `src/main.al`!). |
| `std/io/path.al: Glob.matches("std/*.al", "std/a/b/c.al")` | **`true` (BUG!)** | Duplicate `Glob` wrongly lets `*` cross `/`! |

### 2.2 Complete Defect & Vulnerability Ledger (Exact `file:line`)

| ID | Pillar | Severity | Exact Location | Root Cause & Concrete Failure Mode |
|---|---|---|---|---|
| **V1** | Safety / Perf | **P0** | `std/process/process.al:120-137, 352-358` | **Bidirectional pipe deadlock + `SIGPIPE` crash:** `feedStdin(inPipe[1], stdinData)` runs synchronously on a blocking pipe *before* `drainAndWait` begins reading `outPipe[0]`/`errPipe[0]`. Any stdin `> 128 KiB` into a filter (`cat`, `grep`, `jq`, `sort`) deadlocks forever and bypasses `limits.timeoutMs`. Early child exit delivers fatal `SIGPIPE` to the parent! |
| **V2** | Security (CWE-403) | **P0** | `std/process/posix.al:67-80, 121-161` | **Non-atomic `pipe()` + `fcntl(FD_CLOEXEC)` race & missing `POSIX_SPAWN_CLOEXEC_DEFAULT`:** Concurrent thread spawning leaks pipe write-ends into unrelated children (CWE-403 + permanent EOF hang). Also, `spawnWired` calls `adddup2(fd, 0)` + `addclose(fd)` without checking `fd != 0` — closing child stdin/stdout/stderr if parent had closed FD `0`/`1`/`2` — and discards all `adddup2`/`addclose`/`setflags` return codes! |
| **V3** | Security (CWE-367/59) | **P0** | `std/io/file.al:147, 191-236` | **Symlink overwrite, FIFO hang & silent truncation:** `File.writeText` opens with `O_CREAT \| O_TRUNC` (follows attacker symlinks, non-atomic partial writes on crash, no `EINTR` retry). `File.readText` loops `for _ in 0..4096` with `4 KiB` scratch (silently truncates slow pipes/FIFOs after 4,096 short reads, no `EINTR` retry). `File.exists` uses blocking `open(O_RDONLY)` — hangs forever on named FIFOs and returns `false` on `chmod 000` files! |
| **V4** | Portability / Safety | **P1** | `std/io/posix.al:60-74` | **Darwin ABI constants hardcoded unconditionally:** `oCreat()=0x0200`, `oTrunc()=0x0400`, `oCloexec()=0x01000000`, `wouldBlock=35` are **wrong on Linux** (`0x0040`, `0x0200`, `0x00080000`, `11`), conflicting with `std/io/file.al:63-91`! |
| **V5** | Security (CWE-367) / Durability | **P1** | `std/io/atomic_file.al:10, 128-137` | **`StagedFile.commit` TOCTOU & missing macOS `F_FULLFSYNC`:** Opens `dir` with `open(dir, O_RDONLY \| O_CLOEXEC)` without `O_DIRECTORY \| O_NOFOLLOW`; uses plain `fsync` instead of `fcntl(fd, 51, 0)` (`F_FULLFSYNC` on Darwin); requires caller-chosen staging filename instead of CSPRNG-suffixed `openat(dirfd, ...)` temp file. |
| **V6** | Security (CWE-88) / Ergonomics | **P1** | `std/process/process.al:54, 303-315`; `examples/scripts/repo_audit.al:18-29` | **Raw `Span<u64>` casts & zero CWE-88 / NUL validation:** Callers must write `let a: Span<u64> = [flag as u64]`; `Process.run` never validates `ProcessValidate.hasNoEmbeddedNul` on byte args, offers no `.pathArg` / `--` separator against leading-`-` flag injection, and has no scoped `.currentDir(path)` (`posix_spawn_file_actions_addchdir_np`) or `.env(key, val)`. |
| **V7** | Functionality / Security | **P1** | `std/process/pipeline.al:259-277` | **2-stage cap & Stage-1 `stderr` leak:** `ProcessPipeline` only supports `pipe2`, leaves Stage-1 `stderr` attached to parent terminal (corrupting structured stdout/stderr capture), and `enforcePipeTimeout` jumps straight to `SIGKILL` (skipping `SIGTERM` + `killGraceMs`!). |
| **V8** | Perf / Energy | **P1** | `std/process/process.al:96, 228, 253`; `pipeline.al:116, 227, 244` | **`16×` syscall storm, `1,000 Hz` spin, and silent `2M`-iter kill:** `4 KiB` scratch buffer causes 16× `read(2)` calls per 64 KiB pipe; `String(capacity: 256)` reallocates ~16× on 10 MiB capture; `usleep(1_000)` spins at `1,000 Hz` after EOF; `for _ in 0..2_000_000` kills long-running zero-timeout commands! |
| **V9** | Correctness / Duplication | **P1** | `std/io/path.al:235-269` vs `std/text/glob.al:14-260` | **Two conflicting Globs + `**/` bug:** `std/io/path.al:Glob` lets `*` cross `/` (silently wrong!); `std/text/glob.al:GlobMatcher` fails `a/**/b` on `a/b`, uses an arbitrary `4*(P+T+4)` step cap that can false-negative on valid deep paths, and lacks directory-walking `FS.glob` with symlink-loop & entry-count guards. |
| **V10** | Safety / Perf | **P2** | `std/io/mmap.al:140-175` | **`MappedWeightFile` lacks `S_ISREG` check & scalar `readInto`:** Uses `lseek(SEEK_END)` without `fstat` regular-file verification (unsafe on FIFOs/dirs), copies bytes in a scalar loop instead of `memcpy`/SIMD, and lacks `O_NOFOLLOW` option. |

---

## Pass 3 — Adversarial Red-Team Attack Matrix (8 Hostile Scenarios)

Every proposed API in Pass 4 is attacked against **8 concrete real-world hostile inputs** before writing a single line of code:

| # | Hostile Attack Input | Naive Implementation Fails How? | `al` Hardened Defense (Pass 4 Spec) |
|---|---|---|---|
| **A1** | Filename `"-rf"` or `"--upload-pack=sh -c id"` passed to `git`/`rm` (CWE-88) | Passed as `argv[i]`, child parses it as an executable flag (`CVE-2022-36069`). | `Command.pathArg(_ p: Span<u8>)` rejects embedded NUL, and if `p[0] == '-'` automatically prefixes `"./"` (or callers use `Command.endOfFlags()` inserting `"--"`). `Command.arg` NEVER invokes a shell. |
| **A2** | Filename with newlines, quotes, `$()`, backticks, semicolons (`"a\n; rm -rf /"`) (CWE-78) | Shell interpolation executes arbitrary commands. | `Command` & `Pipeline` ALWAYS pass raw `argv[]` to `posix_spawn` — zero `/bin/sh` parsing. `Process.shell` is demoted to an explicit `@trustedBoundary("shell")` opt-in `Command.unsafeShell(...)` that triggers `al audit --boundaries`! |
| **A3** | Argument or path containing embedded NUL (`"safe.txt\0.sh"`) | C `open()` / `posix_spawn()` truncates at first `\0`, bypassing extension check! | Every `Command.arg` / `Command.env` / `Dir.open` / `FS.*` validates `ProcessValidate.hasNoEmbeddedNul` (`O(n)` SIMD/byte scan) and throws `.invalidArgument` / `.invalidPath` fail-closed before any syscall. |
| **A4** | Concurrent symlink swap between `exists()`/`lstat()` and `open()`/`rename()` (CWE-367 TOCTOU) | Attacker swaps `/tmp/work/out` with symlink to `/etc/cron.d/pwn` between check and open. | **Ban check-then-open:** `Dir` opens parent directory FD once (`O_DIRECTORY \| O_CLOEXEC`) and resolves every child via `openat2(RESOLVE_BENEATH \| RESOLVE_NO_MAGICLINKS \| RESOLVE_NO_SYMLINKS)` (Linux) or component-wise `openat(..., O_NOFOLLOW \| O_CLOEXEC)` (macOS). `FS.writeTextAtomic` creates CSPRNG temp file via `openat(dirfd, tmp, O_CREAT \| O_EXCL \| O_NOFOLLOW \| O_CLOEXEC)` + `fsync`/`F_FULLFSYNC` + `renameat(dirfd, tmp, dirfd, name)` + `fsync(dirfd)`. |
| **A5** | `100 MiB` simultaneous `stdin` + `stdout` + `stderr` streaming | `feedStdin` deadlocks at `256 KiB` (proven live in Pass 2!); unbounded capture OOMs parent. | Single unified **non-blocking `poll(2)` multiplex loop** across `stdinWriteFd` (`POLLOUT`), `stdoutReadFd` (`POLLIN`), and `stderrReadFd` (`POLLIN`), with `SIGPIPE` ignored/handled (`SO_NOSIGPIPE`/`EPIPE`), **`64 KiB` I/O chunk size**, bounded `maxOutputBytes` (or zero-copy `splice(2)` / file redirect straight to kernel FD without userspace buffering!). |
| **A6** | Adversarial glob `(a*)^20 b` on `a^200` OR `*/../*/../*/../*` glob bomb (`CVE-2010-2632`) | Recursive matcher hangs for years; unbounded walker exhausts RAM/FDs on symlink cycles. | Unified `std/text/glob.al` uses **zero-recursion Russ Cox linear-time matcher** (exact `O(P * T)` bound, no false-negative step-cap truncation!) + `FS.glob(dir, pattern, maxDepth: 64, maxEntries: 100_000, followSymlinks: false)` using `O_NOFOLLOW` + visited `(dev, ino)` cycle table. |
| **A7** | Multithreaded FD leak & FD exhaustion (`ulimit -n 256` with 32 parallel `Command`s, CWE-403) | Child inherits parent's DB/TLS/pipe FDs; leaked pipe write-end hangs parent forever; `EMFILE` leaks half-open pipes. | `POSIX_SPAWN_CLOEXEC_DEFAULT` (`0x4000`) on Darwin + `pipe2(O_CLOEXEC)` on Linux; **RAII `linear struct PipePair` / `linear struct File`** guarantees compiler-enforced closing on every error/throw path (impossible to leak half-opened pipes!). |
| **A8** | `PATH` poisoning (`PATH=.:/tmp/evil:/usr/bin` or `cwd` binary shadowing) | `posix_spawnp("git")` executes `./git` from attacker-controlled repo directory! | Default `EnvPolicy.minimal` uses fixed trusted system `PATH` (never `.`, never empty `::` entries). `EnvPolicy.inherit` strips relative/empty `PATH` segments before resolving `executable` via `Command.resolveExecutable` (`open` + `fstat` regular executable check) and calls `posix_spawn` (exact path, not `posix_spawnp`!). |

---

## Pass 4 — Concrete Zero-Wrapper, Ultra-Legible API & Wave 57+ Subatomic Plan

### 4.1 Zero New Wrapper Types, Maximum Readability & Legibility

Strict adherence to `al`'s standing rules: **ZERO new buffer/allocator wrapper types** (all buffers are plain `Span<u8>`, `Array<u8>`, `String`, `Substring`), **ZERO `.create(...)` factories**, **ZERO legacy aliases** (delete `std/io/path.al:Glob` completely; replace `std/io/posix.al`'s broken Darwin-only constants with OS-correct ones; delete `Process.run`'s raw `Span<u64>` ergonomics trap in favor of legible `Command`!).

#### Before (`examples/scripts/repo_audit.al` today — 10 lines, raw `as u64`, hardcoded paths, 2-stage cap, leaks stage-1 stderr):
```al
let revFlag: Str = "rev-parse"
let shortFlag: Str = "--short"
let headArg: Str = "HEAD"
let gitArgs: Span<u64> = [revFlag as u64, shortFlag as u64, headArg as u64]
let gitOut: ProcessOutput = try Process.run("/usr/bin/git", args: gitArgs)
```

#### After (Zero `as u64`, zero shell, N-stage pipelines, CWE-88 safe, `proven mod` linear RAII):
```al
// 1. Single command — legible, zero shell, PATH-validated, deadlock-free:
var git = Command("git")
git.arg("rev-parse").arg("--short").arg("HEAD")
let rev: ProcessOutput = try git.output()

// 2. N-stage kernel pipeline (2..16 stages, unified pipefail + per-stage stderr capture!):
var pipe = Pipeline()
pipe.add(Command("git").arg("ls-files").endOfFlags().pathArg(userDir))
pipe.add(Command("grep").arg("-E").arg("\\.al$"))
pipe.add(Command("wc").arg("-l"))
let countOut: PipelineOutput = try pipe.output()

// 3. Capability-anchored TOCTOU-free filesystem & zero-copy APFS/Linux copy:
let root: Dir = try Dir.open("/srv/workspace")
defer { root.release() }
let cfg: String = try root.readText("config/app.toml")
try root.writeTextAtomic("config/app.toml", newBytes)    // openat2(RESOLVE_BENEATH) + CSPRNG tmp + F_FULLFSYNC + renameat!
try FS.copyFile(from: "a.bin", to: "b.bin")              // macOS APFS clonefile(2) O(1) / Linux copy_file_range(2)!

// 4. Unified linear-time Glob (zero duplicate `std/io/path.al:Glob`!):
if Glob.matches("src/**/*.al", path) { ... }             // `src/main.al` NOW matches! 237 ns on (a*)^8b!
```

### 4.2 Quantitative Performance, Memory/Energy, Safety & Security Budgets

| Dimension | Metric | Current Baseline (`HEAD`) | Wave 57+ Target Budget | Verification Gate |
|---|---|---:|---:|---|
| **Performance** | `Process.runWithInput("/bin/cat", 1 MiB)` | **DEADLOCKS at `256 KiB`!** | **`<= 4.0 ms`** (`64 KiB` non-blocking `poll`) | Live `1 MiB` bidirectional stdin/stdout/stderr test |
| **Performance** | `FS.copyFile` (`64 MiB` regular file on macOS APFS / Linux) | N/A (manual `4 KiB` read/write loop) | **`<= 1.0 ms`** (`clonefile(2)` `O(1)` CoW) / **`0` userspace copies** (`copy_file_range(2)`) | Live `64 MiB` copy benchmark + byte-equality SHA-256 check |
| **Performance** | Pipe capture syscall count per `1 MiB` stdout | **`256` `read(2)` syscalls** (`4 KiB` buf) + `13` reallocs | **`<= 16` `read(2)` syscalls** (`64 KiB` buf) + pre-sized `String` | `strace`/`dtruss` or unit read-count telemetry |
| **Energy** | Idle parent wakeups waiting on child exit (after stdout/stderr close) | **`1,000 Hz`** (`usleep(1_000)` busy loop!) | **`0 Hz` spin** (`kqueue(EVFILT_PROC, NOTE_EXIT)` / `pidfd_open+poll`) | Sleep-only child (`sleep 0.2`) wake-count == `1` |
| **Memory** | `Glob.matches` heap allocations | `0` bytes | **`0` bytes** (`effects no_alloc, no_recursion`, `O(P * T)` exact) | `proven mod` `@budget(maxHeapAllocs: 0)` |
| **Safety** | Unclosed FDs on any `throw` / spawn-failure / timeout path | Manual `closePipes` (leak-prone) | **`0` leaked FDs** (compiler-verified `linear struct PipePair` / `File` / `Dir`) | Open-FD count before == after across 100 fault-injected runs |
| **Security** | CWE-403 child FD inheritance (multithreaded) | Race window between `pipe` & `fcntl` | **`0` leaked FDs** (`POSIX_SPAWN_CLOEXEC_DEFAULT` + `pipe2(O_CLOEXEC)`) | Child inspects `/dev/fd` (Darwin) / `/proc/self/fd` (Linux) -> strictly `{0, 1, 2}` |
| **Security** | CWE-78 / CWE-88 / CWE-367 / CWE-22 | `writeText` follows symlinks; no `openat2`; no `.pathArg` | **100% fail-closed** on symlink swap, `../`, NUL byte, FIFO probe, `-flag` | Dedicated adversarial security suite (`t_process_fs_security.al`) |

### 4.3 Subatomic Wave 57+ Implementation Plan (Disjoint Slices, All `<= 499L`, `CC <= 12`)

| Slice | Target Files | Exact Changes | Acceptance Proof |
|---|---|---|---|
| **S1 — Process Core Hardening & Event-Driven Wait** | `std/process/posix.al`, `std/process/process.al`, `std/process/types.al` | 1. Add `POSIX_SPAWN_CLOEXEC_DEFAULT` (`0x4000`, Darwin) + `pipe2(O_CLOEXEC)` (Linux) + `posix_spawn_file_actions_addchdir_np` (scoped `.currentDir`) + `fd != targetFd` dup2 guard + check all spawn-action return codes.<br>2. Unify `stdinWriteFd` (`POLLOUT`), `stdoutReadFd` (`POLLIN`), `stderrReadFd` (`POLLIN`) into **one** non-blocking `64 KiB`-buffer `poll(2)` loop with `SIGPIPE` protection.<br>3. Replace `usleep(1_000)` spin with `kqueue(EVFILT_PROC, NOTE_EXIT)` (Darwin) / `pidfd_open` + `poll` (Linux); remove arbitrary `2_000_000` loop kill cap.<br>4. Mark `Process.shell` as explicit `@trustedBoundary("shell")` (`Command.unsafeShell`). | `1 MiB` bidirectional `/bin/cat` PASS (no deadlock!), child `/dev/fd` strictly `{0,1,2}`, `SIGTERM -> grace -> SIGKILL` tree cleanup, `0 Hz` wait spin. |
| **S2 — Legible Zero-Shell `Command` & N-Stage `Pipeline`** | NEW `std/process/command.al`, `std/process/pipeline.al` | 1. Clean `Command` builder (`Command("git").arg("status").endOfFlags().pathArg(p).env(k, v).currentDir(d).stdin(bytes).output()`) backed by plain `Array<u8>` NUL-delimited arg buffer (zero `as u64` casts, validates zero embedded NULs, rejects relative/`.` `PATH` entries).<br>2. Upgrade `std/process/pipeline.al` from `pipe2` to **N-stage `Pipeline`** (`1..16` stages, direct kernel pipes between every stage, per-stage `stderr` capture OR explicit `.mergeStderr()`, `SIGTERM -> grace -> SIGKILL` timeout across all stage PGIDs, `set -o pipefail`).<br>3. Optional Linux `splice(2)` fast path for `.pipeToFile(path)`. | `examples/scripts/repo_audit.al` shrinks by ~50% with zero `as u64`; 4-stage pipeline (`seq \| grep \| tr \| wc`) + `pipefail` + stage-1 stderr capture PASS. |
| **S3 — Capability `Dir` (`openat2`/`openat`), Zero-Copy `FS` & Durable `StagedFile`** | `std/io/posix.al`, `std/io/file.al`, `std/io/atomic_file.al`, NEW `std/io/dir.al`, `std/io/mmap.al` | 1. Fix `std/io/posix.al` OS-switched `O_*`/`errno` constants (single SSoT shared by `file.al` & `atomic_file.al`).<br>2. Add `linear struct Dir: Releasable` using `openat2(RESOLVE_BENEATH \| RESOLVE_NO_MAGICLINKS)` on Linux and component-wise `openat(..., O_NOFOLLOW \| O_CLOEXEC \| O_DIRECTORY)` on macOS.<br>3. Fix `File.exists` (use `faccessat`/`lstat`, never blocks on FIFOs!), `File.readText` (`EINTR` retry + `64 KiB` buffer + `fstat` pre-size, no `4096`-iter silent truncation), `File.writeText` (atomic CSPRNG temp + `renameat` + `O_NOFOLLOW`), `StagedFile.commit` (`F_FULLFSYNC` on Darwin + `O_DIRECTORY \| O_NOFOLLOW` on `dirfd`).<br>4. Add `FS.copyFile` (`clonefile(2)` on macOS APFS / `copy_file_range(2)` on Linux / `64 KiB` fallback), `FS.mkdirAll`, `FS.listDir`, `FS.remove`.<br>5. Add `fstat` `S_ISREG` guard to `MappedWeightFile.openReadOnlyShared`. | Symlink-swap TOCTOU tests fail closed, FIFO `File.exists` returns in `< 1 ms`, `64 MiB` `FS.copyFile` `< 1 ms` on APFS, `0` leaked FDs under ASan+UBSan. |
| **S4 — Unified Linear-Time `Glob` & Safe `FS.glob`** | `std/text/glob.al`, `std/io/path.al`, NEW `compiler/tests/t_process_fs_security.al` | 1. Delete duplicate `std/io/path.al:Glob` completely (zero retrocompat!).<br>2. Rename/unify `GlobMatcher` -> `Glob.matches(_ pat: Span<u8>, _ text: Span<u8>)` (no redundant `patLen:`/`textLen:`!), fix `**/` to match **0 or more** directory segments (`a/**/b` matches `a/b` AND `a/x/y/b`), remove the false-negative `4*(P+T+4)` step-cap bug while keeping exact `O(P * T)` Russ Cox linear bound.<br>3. Add `Dir.glob(pattern, maxDepth: 64, maxEntries: 100_000, followSymlinks: false)` with `(dev, ino)` cycle guard against `CVE-2010-2632` glob bombs. | `Glob.matches("a/**/b", "a/b") == true`, `Glob.matches("std/*.al", "std/a/b.al") == false`, `(a*)^20b` vs `a^200` `< 2 us`, symlink-cycle directory walk terminates cleanly! |
