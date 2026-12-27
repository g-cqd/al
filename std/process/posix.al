/// Low-level POSIX `posix_spawn(2)`, atomic `pipe2(O_CLOEXEC)` / `POSIX_SPAWN_CLOEXEC_DEFAULT`,
/// `poll(2)`, `kqueue(EVFILT_PROC)` / `pidfd_open`, `fcntl(F_SETNOSIGPIPE)`, `kill(2)`, and `waitpid(2)` bindings
/// for `al.std.process` (Darwin arm64 & Linux x86_64/arm64 ABI-safe, zero POSIX imports on `wasm32`).
///
/// ```al
/// let w: u64 = ProcessPosix.packPollFd(fd: 7, events: ProcessPosix.pollIn)
/// (w & 0xFFFF_FFFF) == 7 && ProcessPosix.pollRevents(w) == 0
/// ```
proven mod al.std.process.posix

@target(posix)
extern "C" {
    fun pipe(_ fdsOut: Str) -> i32
    fun close(_ fd: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun fcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
    fun poll(_ fds: Str, _ nfds: u32, _ timeoutMs: i32) -> i32
    fun kill(_ pid: i32, _ sig: i32) -> i32
    fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
    fun usleep(_ usec: u32) -> i32
    fun signal(_ sig: i32, _ handler: u64) -> u64
}

@target(posix)
extern "C" {
    fun posix_spawn(
        _ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str
    ) -> i32
    fun posix_spawnp(
        _ pidOut: Str, _ file: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str
    ) -> i32
    fun posix_spawn_file_actions_init(_ acts: Str) -> i32
    fun posix_spawn_file_actions_destroy(_ acts: Str) -> i32
    fun posix_spawn_file_actions_adddup2(_ acts: Str, _ fd: i32, _ newfd: i32) -> i32
    fun posix_spawn_file_actions_addclose(_ acts: Str, _ fd: i32) -> i32
    fun posix_spawn_file_actions_addchdir_np(_ acts: Str, _ path: Str) -> i32
    fun posix_spawnattr_init(_ attr: Str) -> i32
    fun posix_spawnattr_destroy(_ attr: Str) -> i32
    fun posix_spawnattr_setflags(_ attr: Str, _ flags: i16) -> i32
    fun posix_spawnattr_setpgroup(_ attr: Str, _ pgroup: i32) -> i32
}

@target(darwin)
extern "C" {
    fun posix_spawn_file_actions_addinherit_np(_ acts: Str, _ fd: i32) -> i32
    fun kqueue() -> i32
    fun kevent(_ kq: i32, _ changelist: Str, _ nchanges: i32, _ eventlist: Str, _ nevents: i32, _ timeout: Str) -> i32
}

@target(linux)
extern "C" {
    fun pipe2(_ fdsOut: Str, _ flags: i32) -> i32
    fun syscall(_ number: i64, _ a0: i64, _ a1: i64) -> i64
}

/// Portable POSIX constants & target-safe wrappers for subprocess pipe/spawn/poll/reap operations.
pub struct ProcessPosix: Sendable {
    pub static let fGetFl: i32 = 3
    pub static let fSetFl: i32 = 4
    pub static let fSetFd: i32 = 2
    pub static let fSetNoSigpipe: i32 = 73
    pub static let fdCloexec: i32 = 1
    pub static let oNonblock: i32 = Target.os == .linux ? 2048 : 4
    pub static let oCloexecLinux: i32 = 0x80000
    pub static let pollIn: i16 = 1
    pub static let pollOut: i16 = 4
    pub static let pollErr: i16 = 8
    pub static let pollHup: i16 = 16
    pub static let pollNval: i16 = 32
    pub static let wNoHang: i32 = 1
    pub static let sigPipe: i32 = 13
    pub static let sigTerm: i32 = 15
    pub static let sigKill: i32 = 9
    pub static let spawnSetPgroup: i16 = 2
    pub static let spawnCloexecDefaultDarwin: i16 = 16_384

    /// Target-safe `read(2)` wrapper (returns `-1` on freestanding `wasm32`).
    pub static fun rawRead(_ fd: i32, _ buf: Str, _ len: usize) -> i64
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { read(fd, buf, len) } }
    }

    /// Target-safe `write(2)` wrapper (returns `-1` on freestanding `wasm32`).
    pub static fun rawWrite(_ fd: i32, _ buf: Str, _ len: usize) -> i64
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { write(fd, buf, len) } }
    }

    /// Target-safe `poll(2)` wrapper (returns `-1` on freestanding `wasm32`).
    pub static fun rawPoll(_ fds: Str, _ nfds: u32, _ timeoutMs: i32) -> i32
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { poll(fds, nfds, timeoutMs) } }
    }

    /// Target-safe `waitpid(2)` wrapper (returns `-1` on freestanding `wasm32`).
    pub static fun rawWaitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { waitpid(pid, statusOut, options) } }
    }

    private static fun rawFcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fcntl(fd, cmd, arg) } }
    }

    /// Suppresses `SIGPIPE` when writing to a pipe whose child reader exited early:
    /// uses per-FD `fcntl(F_SETNOSIGPIPE)` on Darwin and `signal(SIGPIPE, SIG_IGN)` on Linux.
    pub static fun suppressSigpipe(_ fd: i32)
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 || fd < 0 { return }
        switch Target.os {
            case .macOS, .iOS { let _f: i32 = fcntl(fd, ProcessPosix.fSetNoSigpipe, 1) }
            case .linux { let _s: u64 = signal(ProcessPosix.sigPipe, 1) }
        }
    }

    /// Sets `FD_CLOEXEC` and optionally `O_NONBLOCK` on file descriptor `fd`.
    pub static fun configurePipeFd(_ fd: i32, nonBlocking: bool) -> bool
    spec { effects io.process, no_alloc, no_recursion } {
        if fd < 0 || Target.arch == .wasm32 { return false }
        if ProcessPosix.rawFcntl(fd, ProcessPosix.fSetFd, ProcessPosix.fdCloexec) != 0 { return false }
        if nonBlocking {
            let cur: i32 = ProcessPosix.rawFcntl(fd, ProcessPosix.fGetFl, 0)
            if cur < 0 || ProcessPosix.rawFcntl(fd, ProcessPosix.fSetFl, cur | ProcessPosix.oNonblock) != 0 {
                return false
            }
        }
        true
    }

    /// Creates a POSIX pipe `[readFd, writeFd]` with atomic `O_CLOEXEC` (`pipe2` on Linux; `FD_CLOEXEC` + `POSIX_SPAWN_CLOEXEC_DEFAULT` on Darwin),
    /// optional `O_NONBLOCK` on read and/or write ends, and `SIGPIPE` suppression on non-blocking write ends.
    pub static fun openPipe(_ fdsOut: inout Span<i32>, nonBlockRead: bool, nonBlockWrite: bool) -> bool
    spec { effects io.process; requires fdsOut.count >= 2 } {
        fdsOut[0] = -1
        fdsOut[1] = -1
        if Target.arch == .wasm32 { return false }
        let prc: i32 = switch Target.os {
            case .linux { pipe2(fdsOut.ptr, ProcessPosix.oCloexecLinux) }
            case .macOS, .iOS { pipe(fdsOut.ptr) }
        }
        if prc != 0 { return false }
        let okR: bool = ProcessPosix.configurePipeFd(fdsOut[0], nonBlocking: nonBlockRead)
        let okW: bool = okR && ProcessPosix.configurePipeFd(fdsOut[1], nonBlocking: nonBlockWrite)
        if !okW {
            ProcessPosix.closeIfOpen(fdsOut[0])
            ProcessPosix.closeIfOpen(fdsOut[1])
            fdsOut[0] = -1
            fdsOut[1] = -1
            return false
        }
        if nonBlockWrite { ProcessPosix.suppressSigpipe(fdsOut[1]) }
        true
    }

    /// Creates a POSIX pipe `[readFd, writeFd]` with `FD_CLOEXEC` on both ends and `O_NONBLOCK` on the read end.
    pub static fun openCloexecPipe(_ fdsOut: inout Span<i32>, nonBlockRead: bool) -> bool
    spec { effects io.process; requires fdsOut.count >= 2 } {
        ProcessPosix.openPipe(&fdsOut, nonBlockRead: nonBlockRead, nonBlockWrite: false)
    }

    /// Safely closes `fd` if `fd >= 0`.
    pub static fun closeIfOpen(_ fd: i32)
    spec { effects io.process, no_alloc, no_recursion } {
        if fd < 0 || Target.arch == .wasm32 { return }
        let _c: i32 = switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    /// Packs a `struct pollfd` (`{ i32 fd, i16 events, i16 revents }`, 8 bytes) into one `u64` word.
    pub static fun packPollFd(fd: i32, events: i16) -> u64
    spec { effects no_alloc, no_recursion } {
        ((fd as u32) as u64) | (((events as u16) as u64) << 32)
    }

    /// Extracts `revents` (`i16`) from a packed `struct pollfd` word.
    pub static fun pollRevents(_ word: u64) -> i16
    spec { effects no_alloc, no_recursion } {
        ((word >> 48) & 0xFFFF) as i16
    }

    /// Sends `sig` to the entire child process group (`-pid`) when `isolated == true`, else to `pid`.
    pub static fun signalProcess(_ pid: i32, sig: i32, isolated: bool)
    spec { effects io.process, no_alloc, no_recursion } {
        if pid <= 0 || Target.arch == .wasm32 { return }
        let target: i32 = isolated ? (0 - pid) : pid
        let _k: i32 = switch Target.os { case .macOS, .iOS, .linux { kill(target, sig) } }
    }

    /// Event-driven child-exit wait (`0 Hz` spin!): uses `kqueue(EVFILT_PROC, NOTE_EXIT)` on Darwin and
    /// `pidfd_open` + `poll` on Linux, sleeping cleanly until `pid` exits or `timeoutMs` elapses.
    pub static fun waitPidEventDriven(_ pid: i32, timeoutMs: i32)
    spec { effects io.process } {
        if pid <= 0 || Target.arch == .wasm32 { return }
        switch Target.os {
            case .macOS, .iOS {
                let kq: i32 = kqueue()
                if kq < 0 { return }
                var ch = Span<u64>(stack: 4)
                var ev = Span<u64>(stack: 4)
                ch[0] = pid as u64
                // filter = EVFILT_PROC (-5 = 0xFFFB), flags = EV_ADD|EV_ONESHOT (17), fflags = NOTE_EXIT (0x80000000)
                ch[1] = 0xFFFB | ((17 as u64) << 16) | ((0x8000_0000 as u64) << 32)
                var ts = Span<i64>(stack: 2)
                let useTs: bool = timeoutMs >= 0
                if useTs {
                    ts[0] = (timeoutMs / 1000) as i64
                    ts[1] = ((timeoutMs % 1000) as i64) *% 1_000_000
                }
                let _kn: i32 = kevent(kq, ch.ptr, 1, ev.ptr, 1, useTs ? ts.ptr : (0 as Str))
                let _ck: i32 = close(kq)
            }
            case .linux {
                let pfd = syscall(434, pid as i64, 0) as i32
                if pfd >= 0 {
                    var p = Span<u64>(stack: 1)
                    p[0] = ProcessPosix.packPollFd(fd: pfd, events: ProcessPosix.pollIn)
                    let _pr: i32 = poll(p.ptr, 1, timeoutMs)
                    let _cp: i32 = close(pfd)
                } else if timeoutMs > 0 {
                    let sl: u32 = timeoutMs > 20 ? 20_000 : ((timeoutMs as u32) *% 1_000)
                    let _u: i32 = usleep(sl)
                }
            }
        }
    }

    private static fun addInheritIfDarwin(_ acts: Str, _ fd: i32) -> i32
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS { posix_spawn_file_actions_addinherit_np(acts, fd) }
            case .linux { 0 }
        }
    }

    private static fun wireOneStream(_ acts: Str, childFd: i32, otherFd: i32, targetFd: i32) -> bool
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return false }
        var ok = true
        if childFd >= 0 {
            if childFd == targetFd {
                ok = ProcessPosix.addInheritIfDarwin(acts, targetFd) == 0
            } else {
                let dRc: i32 = switch Target.os { case .macOS, .iOS, .linux { posix_spawn_file_actions_adddup2(acts, childFd, targetFd) } }
                let cRc: i32 = dRc == 0 ? (switch Target.os { case .macOS, .iOS, .linux { posix_spawn_file_actions_addclose(acts, childFd) } }) : -1
                ok = dRc == 0 && cRc == 0
            }
        } else {
            ok = ProcessPosix.addInheritIfDarwin(acts, targetFd) == 0
        }
        if ok && otherFd >= 0 && otherFd != targetFd && otherFd != childFd {
            let oc: i32 = switch Target.os { case .macOS, .iOS, .linux { posix_spawn_file_actions_addclose(acts, otherFd) } }
            ok = oc == 0
        }
        ok
    }

    private static fun applySpawnAttrAndChdir(_ acts: Str, _ attr: Str, _ cwd: Str, newProcessGroup: bool) -> bool
    spec { effects io.process, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return false }
        if (cwd as u64) != 0 && (cwd as *u8)[0] != 0 {
            let chRc: i32 = switch Target.os { case .macOS, .iOS, .linux { posix_spawn_file_actions_addchdir_np(acts, cwd) } }
            if chRc != 0 { return false }
        }
        var flags: i16 = newProcessGroup ? ProcessPosix.spawnSetPgroup : 0
        if Target.os == .macOS || Target.os == .iOS {
            flags = flags | ProcessPosix.spawnCloexecDefaultDarwin
        }
        if flags != 0 {
            let fRc: i32 = switch Target.os { case .macOS, .iOS, .linux { posix_spawnattr_setflags(attr, flags) } }
            if fRc != 0 { return false }
        }
        if newProcessGroup {
            let pRc: i32 = switch Target.os { case .macOS, .iOS, .linux { posix_spawnattr_setpgroup(attr, 0) } }
            if pRc != 0 { return false }
        }
        true
    }

    @target(posix)
    private static fun spawnWiredPosix(
        _ executable: Str,
        _ argv: Span<u64>,
        _ envp: Span<u64>,
        _ cwd: Str,
        stdinReadFd: i32,
        stdinWriteFd: i32,
        stdoutReadFd: i32,
        stdoutWriteFd: i32,
        stderrReadFd: i32,
        stderrWriteFd: i32,
        newProcessGroup: bool,
        pidOut: inout Span<i32>
    ) -> i32
    spec { effects io.process; requires pidOut.count >= 1 } {
        var acts = Span<u64>(stack: 48)
        var attr = Span<u64>(stack: 48)
        if posix_spawn_file_actions_init(acts.ptr) != 0 { return -1 }
        defer { let _d: i32 = posix_spawn_file_actions_destroy(acts.ptr) }
        if posix_spawnattr_init(attr.ptr) != 0 { return -1 }
        defer { let _da: i32 = posix_spawnattr_destroy(attr.ptr) }
        let w0: bool = ProcessPosix.wireOneStream(acts.ptr, childFd: stdinReadFd, otherFd: stdinWriteFd, targetFd: 0)
        let w1: bool = w0 && ProcessPosix.wireOneStream(acts.ptr, childFd: stdoutWriteFd, otherFd: stdoutReadFd, targetFd: 1)
        let w2: bool = w1 && ProcessPosix.wireOneStream(acts.ptr, childFd: stderrWriteFd, otherFd: stderrReadFd, targetFd: 2)
        if !w2 || !ProcessPosix.applySpawnAttrAndChdir(acts.ptr, attr.ptr, cwd, newProcessGroup: newProcessGroup) {
            return -1
        }
        pidOut[0] = 0
        posix_spawnp(pidOut.ptr, executable, acts.ptr, attr.ptr, argv.ptr, envp.ptr)
    }

    /// Spawns `executable` via `posix_spawnp` with CWE-403 `POSIX_SPAWN_CLOEXEC_DEFAULT` (Darwin),
    /// safe `fd != targetFd` `dup2` guards, optional `cwd`, and fail-closed action error checks.
    pub static fun spawnWiredInDir(
        _ executable: Str,
        _ argv: Span<u64>,
        _ envp: Span<u64>,
        _ cwd: Str,
        stdinReadFd: i32,
        stdinWriteFd: i32,
        stdoutReadFd: i32,
        stdoutWriteFd: i32,
        stderrReadFd: i32,
        stderrWriteFd: i32,
        newProcessGroup: bool,
        pidOut: inout Span<i32>
    ) -> i32
    spec { effects io.process; requires pidOut.count >= 1 } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux {
                ProcessPosix.spawnWiredPosix(
                    executable, argv, envp, cwd,
                    stdinReadFd: stdinReadFd, stdinWriteFd: stdinWriteFd,
                    stdoutReadFd: stdoutReadFd, stdoutWriteFd: stdoutWriteFd,
                    stderrReadFd: stderrReadFd, stderrWriteFd: stderrWriteFd,
                    newProcessGroup: newProcessGroup, &pidOut
                )
            }
        }
    }

    /// Spawns `executable` via `posix_spawnp` with wired stdin/stdout/stderr pipe FDs and optional process-group isolation.
    pub static fun spawnWired(
        _ executable: Str, _ argv: Span<u64>, _ envp: Span<u64>,
        stdinReadFd: i32, stdinWriteFd: i32, stdoutReadFd: i32, stdoutWriteFd: i32,
        stderrReadFd: i32, stderrWriteFd: i32, newProcessGroup: bool, pidOut: inout Span<i32>
    ) -> i32
    spec { effects io.process; requires pidOut.count >= 1 } {
        ProcessPosix.spawnWiredInDir(
            executable, argv, envp, "",
            stdinReadFd: stdinReadFd, stdinWriteFd: stdinWriteFd,
            stdoutReadFd: stdoutReadFd, stdoutWriteFd: stdoutWriteFd,
            stderrReadFd: stderrReadFd, stderrWriteFd: stderrWriteFd,
            newProcessGroup: newProcessGroup, &pidOut
        )
    }
}

suite "std.process.posix — Pipe, PollFd Packing, Cloexec & Event-Driven Wait" {
    test "packPollFd round-trips fd/events and openPipe transfers bytes cleanly" {
        let w: u64 = ProcessPosix.packPollFd(fd: 7, events: ProcessPosix.pollIn)
        expect((w & 0xFFFF_FFFF) == 7 && ((w >> 32) & 0xFFFF) == 1 && ProcessPosix.pollRevents(w) == 0)

        var fds = Span<i32>(stack: 2)
        expect(ProcessPosix.openPipe(&fds, nonBlockRead: true, nonBlockWrite: true))
        defer {
            ProcessPosix.closeIfOpen(fds[0])
            ProcessPosix.closeIfOpen(fds[1])
        }
        let msg: Span<u8> = "pipe-ok"
        let nw: i64 = ProcessPosix.rawWrite(fds[1], msg.ptr, msg.count)
        var rx = Span<u8>(stack: 16)
        let nr: i64 = ProcessPosix.rawRead(fds[0], rx.ptr, 16)
        expect(nw == 7 && nr == 7 && rx[0] == 'p' && rx[6] == 'k')
    }
}
