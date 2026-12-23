/// Low-level POSIX `posix_spawn(2)`, `pipe(2)`, `poll(2)`, `fcntl(2)`, `kill(2)`, and `waitpid(2)` bindings
/// for `al.std.process` (Darwin arm64 & Linux x86_64/arm64 ABI-safe).
///
/// ```al
/// let w: u64 = ProcessPosix.packPollFd(fd: 7, events: ProcessPosix.pollIn)
/// (w & 0xFFFF_FFFF) == 7 && ProcessPosix.pollRevents(w) == 0
/// ```
proven mod al.std.process.posix

native fun pipe(_ fdsOut: Str) -> i32
native fun close(_ fd: i32) -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun fcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
native fun poll(_ fds: Str, _ nfds: u32, _ timeoutMs: i32) -> i32
native fun kill(_ pid: i32, _ sig: i32) -> i32
native fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
native fun usleep(_ usec: u32) -> i32

native fun posix_spawn(
    _ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str
) -> i32
native fun posix_spawnp(
    _ pidOut: Str, _ file: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str
) -> i32
native fun posix_spawn_file_actions_init(_ acts: Str) -> i32
native fun posix_spawn_file_actions_destroy(_ acts: Str) -> i32
native fun posix_spawn_file_actions_adddup2(_ acts: Str, _ fd: i32, _ newfd: i32) -> i32
native fun posix_spawn_file_actions_addclose(_ acts: Str, _ fd: i32) -> i32
native fun posix_spawnattr_init(_ attr: Str) -> i32
native fun posix_spawnattr_destroy(_ attr: Str) -> i32
native fun posix_spawnattr_setflags(_ attr: Str, _ flags: i16) -> i32
native fun posix_spawnattr_setpgroup(_ attr: Str, _ pgroup: i32) -> i32

/// Portable POSIX constants & safe wrappers for subprocess pipe/spawn/poll operations.
pub struct ProcessPosix: Sendable {
    pub static let fGetFl: i32 = 3
    pub static let fSetFl: i32 = 4
    pub static let fSetFd: i32 = 2
    pub static let fdCloexec: i32 = 1
    pub static let oNonblock: i32 = Target.os == .linux ? 2048 : 4
    pub static let pollIn: i16 = 1
    pub static let pollErr: i16 = 8
    pub static let pollHup: i16 = 16
    pub static let pollNval: i16 = 32
    pub static let wNoHang: i32 = 1
    pub static let sigTerm: i32 = 15
    pub static let sigKill: i32 = 9
    pub static let spawnSetPgroup: i16 = 2

    /// Sets `FD_CLOEXEC` and optionally `O_NONBLOCK` on file descriptor `fd`.
    pub static fun configurePipeFd(_ fd: i32, nonBlocking: bool) -> bool
    spec { effects io.process } {
        if fd < 0 {
            return false
        }
        let _ce: i32 = fcntl(fd, ProcessPosix.fSetFd, ProcessPosix.fdCloexec)
        if nonBlocking {
            let cur: i32 = fcntl(fd, ProcessPosix.fGetFl, 0)
            if cur >= 0 {
                let _nb: i32 = fcntl(fd, ProcessPosix.fSetFl, cur | ProcessPosix.oNonblock)
            }
        }
        true
    }

    /// Creates a POSIX pipe `[readFd, writeFd]` with `FD_CLOEXEC` on both ends and `O_NONBLOCK` on the read end.
    pub static fun openCloexecPipe(_ fdsOut: inout Span<i32>, nonBlockRead: bool) -> bool
    spec {
        effects io.process
        requires fdsOut.count >= 2
    } {
        fdsOut[0] = -1
        fdsOut[1] = -1
        if pipe(fdsOut.ptr) != 0 {
            return false
        }
        let _r: bool = ProcessPosix.configurePipeFd(fdsOut[0], nonBlocking: nonBlockRead)
        let _w: bool = ProcessPosix.configurePipeFd(fdsOut[1], nonBlocking: false)
        true
    }

    /// Safely closes `fd` if `fd >= 0`.
    pub static fun closeIfOpen(_ fd: i32)
    spec { effects io.process } {
        if fd >= 0 {
            let _c: i32 = close(fd)
        }
    }

    /// Packs a `struct pollfd` (`{ i32 fd, i16 events, i16 revents }`, 8 bytes) into one `u64` word.
    pub static fun packPollFd(fd: i32, events: i16) -> u64
    spec { effects no_alloc, no_recursion } {
        let fdBits = (fd as u32) as u64
        let evBits: u64 = ((events as u16) as u64) << 32
        fdBits | evBits
    }

    /// Extracts `revents` (`i16`) from a packed `struct pollfd` word.
    pub static fun pollRevents(_ word: u64) -> i16
    spec { effects no_alloc, no_recursion } {
        ((word >> 48) & 0xFFFF) as i16
    }

    /// Sends `sig` to the entire child process group (`-pid`) when `isolated == true`, else to `pid`.
    pub static fun signalProcess(_ pid: i32, sig: i32, isolated: bool)
    spec { effects io.process } {
        if pid <= 0 {
            return
        }
        let target: i32 = isolated ? (0 - pid) : pid
        let _k: i32 = kill(target, sig)
    }

    /// Spawns `executable` via `posix_spawnp` (searches `PATH` if no `/`, or exact path if `/` present)
    /// with wired stdin/stdout/stderr pipe FDs and optional process-group isolation.
    pub static fun spawnWired(
        _ executable: Str,
        _ argv: Span<u64>,
        _ envp: Span<u64>,
        stdinReadFd: i32,
        stdinWriteFd: i32,
        stdoutReadFd: i32,
        stdoutWriteFd: i32,
        stderrReadFd: i32,
        stderrWriteFd: i32,
        newProcessGroup: bool,
        pidOut: inout Span<i32>
    ) -> i32
    spec {
        effects io.process
        requires pidOut.count >= 1
    } {
        // Reserve 16 u64s (128 bytes) — ample for both Darwin (8B) and Linux glibc (80B/336B->use 48 u64s = 384B).
        var acts = Span<u64>(stack: 48)
        var attr = Span<u64>(stack: 48)
        if posix_spawn_file_actions_init(acts.ptr) != 0 {
            return -1
        }
        defer {
            let _d: i32 = posix_spawn_file_actions_destroy(acts.ptr)
        }
        if posix_spawnattr_init(attr.ptr) != 0 {
            return -1
        }
        defer {
            let _da: i32 = posix_spawnattr_destroy(attr.ptr)
        }
        if stdinReadFd >= 0 {
            let _a0: i32 = posix_spawn_file_actions_adddup2(acts.ptr, stdinReadFd, 0)
            let _c0: i32 = posix_spawn_file_actions_addclose(acts.ptr, stdinReadFd)
        }
        if stdinWriteFd >= 0 {
            let _c1: i32 = posix_spawn_file_actions_addclose(acts.ptr, stdinWriteFd)
        }
        if stdoutWriteFd >= 0 {
            let _a1: i32 = posix_spawn_file_actions_adddup2(acts.ptr, stdoutWriteFd, 1)
            let _c2: i32 = posix_spawn_file_actions_addclose(acts.ptr, stdoutWriteFd)
        }
        if stdoutReadFd >= 0 {
            let _c3: i32 = posix_spawn_file_actions_addclose(acts.ptr, stdoutReadFd)
        }
        if stderrWriteFd >= 0 {
            let _a2: i32 = posix_spawn_file_actions_adddup2(acts.ptr, stderrWriteFd, 2)
            let _c4: i32 = posix_spawn_file_actions_addclose(acts.ptr, stderrWriteFd)
        }
        if stderrReadFd >= 0 {
            let _c5: i32 = posix_spawn_file_actions_addclose(acts.ptr, stderrReadFd)
        }
        if newProcessGroup {
            let _f: i32 = posix_spawnattr_setflags(attr.ptr, ProcessPosix.spawnSetPgroup)
            let _p: i32 = posix_spawnattr_setpgroup(attr.ptr, 0)
        }
        pidOut[0] = 0
        posix_spawnp(pidOut.ptr, executable, acts.ptr, attr.ptr, argv.ptr, envp.ptr)
    }
}

suite "std.process.posix — Pipe, PollFd Packing & Cloexec" {
    test "packPollFd round-trips fd/events and openCloexecPipe transfers bytes cleanly" {
        let w: u64 = ProcessPosix.packPollFd(fd: 7, events: ProcessPosix.pollIn)
        expect((w & 0xFFFF_FFFF) == 7)
        expect(((w >> 32) & 0xFFFF) == 1)
        expect(ProcessPosix.pollRevents(w) == 0)

        var fds = Span<i32>(stack: 2)
        expect(ProcessPosix.openCloexecPipe(&fds, nonBlockRead: true))
        defer {
            ProcessPosix.closeIfOpen(fds[0])
            ProcessPosix.closeIfOpen(fds[1])
        }
        let msg: Span<u8> = "pipe-ok"
        let nw: i64 = write(fds[1], msg.ptr, msg.count)
        var rx = Span<u8>(stack: 16)
        let nr: i64 = read(fds[0], rx.ptr, 16)
        expect(nw == 7 && nr == 7 && rx[0] == 'p' && rx[6] == 'k')
    }
}
