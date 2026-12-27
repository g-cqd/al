/// High-level safe subprocess execution (`al.std.process.process`):
/// - Structured `argv` via `posix_spawn(2)` (zero shell injection, zero `fork()` in multithreaded hosts)
/// - Deadlock-free simultaneous `poll(2)` draining of `stdout` + `stderr` with hard byte caps
/// - Real process-group (`-pid`) timeout enforcement (`SIGTERM` -> grace -> `SIGKILL`)
/// - Optional `stdin` payload feeding & clean `ProcessOutput` RAII linear struct
///
/// ```al
/// let arg: Str = "ok"
/// let args: Span<u64> = [arg as u64]
/// let ok: bool = do {
///     let res: ProcessOutput = try Process.run("/bin/echo", args: args)
///     res.exit.succeeded && res.stdout() == "ok\n"
/// } catch _ {
///     false
/// }
/// ok
/// ```
proven mod al.std.process.process

use al.std.bench.clock
use al.std.process.posix
use al.std.process.types
use al.std.text.string_builder
use al.std.text.substring

/// Linear RAII result of a completed subprocess invocation (auto-frees captured stdout/stderr on scope exit).
pub linear struct ProcessOutput {
    /// Decoded exit code, terminating signal, timeout flag, and truncation flag.
    pub let exit: ProcessExit
    /// Captured standard output buffer.
    pub var stdoutBuf: StringBuilder
    /// Captured standard error buffer.
    pub var stderrBuf: StringBuilder
    /// Wall-clock duration in nanoseconds from spawn to final reap.
    pub let durationNs: u64

    /// Borrowed `Substring` view of captured stdout.
    pub fun stdout() -> Substring { self.stdoutBuf.asSubstring() }

    /// Borrowed `Substring` view of captured stderr.
    pub fun stderr() -> Substring { self.stderrBuf.asSubstring() }

    /// `true` iff the child exited with status `0`, no signal, and did not time out.
    pub var succeeded: bool { self.exit.succeeded }

    /// Consumes and releases both output buffers.
    pub consuming fun release() {
        self.stdoutBuf.release()
        self.stderrBuf.release()
    }
}

/// Safe, structured subprocess runner (`Process.run`, `Process.runWithInput`, `Process.shell`).
pub struct Process: Sendable {
    private static fun rawRead(_ fd: i32, _ buf: Str, _ len: usize) -> i64 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { read(fd, buf, len) } }
    }

    private static fun rawWrite(_ fd: i32, _ buf: Str, _ len: usize) -> i64 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { write(fd, buf, len) } }
    }

    private static fun rawPoll(_ fds: Str, _ nfds: u32, _ timeoutMs: i32) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { poll(fds, nfds, timeoutMs) } }
    }

    private static fun rawWaitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { waitpid(pid, statusOut, options) } }
    }

    private static fun rawUsleep(_ usec: u32) {
        if Target.arch == .wasm32 { return }
        let _sl: i32 = switch Target.os { case .macOS, .iOS, .linux { usleep(usec) } }
    }

    private static fun buildEnv(_ policy: EnvPolicy, outEnv: inout Span<u64>)
    spec { requires outEnv.count >= 4 } {
        if policy == .cleared {
            outEnv[0] = 0
            return
        }
        let pathEnv: Str = "PATH=/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let lcEnv: Str = "LC_ALL=C"
        outEnv[0] = pathEnv as u64
        outEnv[1] = lcEnv as u64
        outEnv[2] = 0
    }

    private static fun drainFd(
        _ fd: i32,
        buf: inout StringBuilder,
        maxBytes: usize,
        truncated: inout bool,
        scratch: inout Span<u8>
    ) -> bool {
        var eof = false
        for _ in 0..64 {
            let n: i64 = Process.rawRead(fd, scratch.ptr, scratch.count)
            if n > 0 {
                let got = n as usize
                let cur: usize = buf.count
                if cur < maxBytes {
                    let room: usize = maxBytes -% cur
                    let take: usize = got <= room ? got : room
                    buf.append(scratch[0..take])
                    if got > room {
                        truncated = true
                    }
                } else {
                    truncated = true
                }
            } else if n == 0 {
                eof = true
                break
            } else {
                break
            }
        }
        eof
    }

    private static fun feedStdin(_ writeFd: i32, _ input: Span<u8>)
    spec { effects io.process } {
        if writeFd < 0 {
            return
        }
        var sent: usize = 0
        while sent < input.count limit 65_536 {
            let rem: usize = input.count -% sent
            let chunk: Span<u8> = input[sent..input.count]
            let nw: i64 = Process.rawWrite(writeFd, chunk.ptr, rem)
            if nw <= 0 {
                break
            }
            sent = sent +% (nw as usize)
        }
        ProcessPosix.closeIfOpen(writeFd)
    }

    private static fun handlePollFd(
        fd: inout i32,
        revents: i16,
        buf: inout StringBuilder,
        maxBytes: usize,
        truncated: inout bool,
        scratch: inout Span<u8>
    )
    spec { effects io.process } {
        if fd < 0 {
            return
        }
        let readable: i16 = ProcessPosix.pollIn | ProcessPosix.pollHup | ProcessPosix.pollErr
        if (revents & readable) != 0 {
            if Process.drainFd(fd, &buf, maxBytes: maxBytes, &truncated, &scratch) {
                ProcessPosix.closeIfOpen(fd)
                fd = -1
            }
        } else if (revents & ProcessPosix.pollNval) != 0 {
            fd = -1
        }
    }

    private static fun checkDeadline(
        pid: i32,
        now: u64,
        deadlineNs: u64,
        limits: ProcessLimits,
        timedOut: inout bool,
        sentTerm: inout bool,
        termAtNs: inout u64,
        outFd: inout i32,
        errFd: inout i32
    )
    spec { effects io.process } {
        if limits.timeoutMs == 0 || now < deadlineNs {
            return
        }
        timedOut = true
        if !sentTerm {
            ProcessPosix.signalProcess(pid, sig: ProcessPosix.sigTerm, isolated: limits.newProcessGroup)
            sentTerm = true
            termAtNs = now
        } else if now -% termAtNs >= (limits.killGraceMs *% 1_000_000) {
            ProcessPosix.signalProcess(pid, sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup)
            ProcessPosix.closeIfOpen(outFd)
            ProcessPosix.closeIfOpen(errFd)
            outFd = -1
            errFd = -1
        }
    }

    private static fun pollStreams(
        outFd: inout i32,
        errFd: inout i32,
        now: u64,
        deadlineNs: u64,
        limits: ProcessLimits,
        outBuf: inout StringBuilder,
        errBuf: inout StringBuilder,
        truncated: inout bool,
        scratch: inout Span<u8>,
        pfds: inout Span<u64>
    )
    spec { effects io.process } {
        if outFd < 0 && errFd < 0 {
            return
        }
        pfds[0] = ProcessPosix.packPollFd(fd: outFd, events: ProcessPosix.pollIn)
        pfds[1] = ProcessPosix.packPollFd(fd: errFd, events: ProcessPosix.pollIn)
        let slice: i32 = ProcessValidate.nextPollSliceMs(
            nowNs: now, deadlineNs: deadlineNs, hasDeadline: limits.timeoutMs > 0
        )
        let _pr: i32 = Process.rawPoll(pfds.ptr, 2, slice)
        Process.handlePollFd(&outFd, revents: ProcessPosix.pollRevents(pfds[0]), &outBuf, maxBytes: limits.maxOutputBytes, &truncated, &scratch)
        Process.handlePollFd(&errFd, revents: ProcessPosix.pollRevents(pfds[1]), &errBuf, maxBytes: limits.maxOutputBytes, &truncated, &scratch)
    }

    private static fun tryReapChild(pid: i32, outFd: i32, errFd: i32, statusBuf: inout Span<u32>, reaped: inout bool) {
        if reaped {
            return
        }
        let wr: i32 = Process.rawWaitpid(pid, statusBuf.ptr, ProcessPosix.wNoHang)
        if wr == pid || wr < 0 {
            reaped = true
            if wr < 0 {
                statusBuf[0] = 0
            }
            return
        }
        if outFd < 0 && errFd < 0 {
            Process.rawUsleep(1_000)
        }
    }

    private static fun drainAndWait(
        pid: i32,
        outFd0: i32,
        errFd0: i32,
        limits: ProcessLimits,
        startNs: u64,
        outBuf: inout StringBuilder,
        errBuf: inout StringBuilder
    ) -> ProcessExit
    spec { effects io.process } {
        var outFd: i32 = outFd0
        var errFd: i32 = errFd0
        var scratch = Span<u8>(stack: 4096)
        var pfds = Span<u64>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        var reaped = false
        var timedOut = false
        var sentTerm = false
        var termAtNs: u64 = 0
        var truncated = false
        let deadlineNs: u64 = startNs +% (limits.timeoutMs *% 1_000_000)

        for _ in 0..2_000_000 {
            if outFd < 0 && errFd < 0 && reaped {
                break
            }
            let now: u64 = BenchClock.nowNanoseconds()
            if !reaped {
                Process.checkDeadline(
                    pid: pid, now: now, deadlineNs: deadlineNs, limits: limits,
                    &timedOut, &sentTerm, &termAtNs, &outFd, &errFd
                )
            }
            Process.pollStreams(&outFd, &errFd, now: now, deadlineNs: deadlineNs, limits: limits, &outBuf, &errBuf, &truncated, &scratch, &pfds)
            Process.tryReapChild(pid: pid, outFd: outFd, errFd: errFd, &statusBuf, &reaped)
        }
        if !reaped {
            ProcessPosix.signalProcess(pid, sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup)
            let _fw: i32 = Process.rawWaitpid(pid, statusBuf.ptr, 0)
        }
        ProcessPosix.closeIfOpen(outFd)
        ProcessPosix.closeIfOpen(errFd)
        ProcessExit.fromWaitStatus(statusBuf[0], timedOut: timedOut, truncated: truncated)
    }

    private static fun closePipes(_ inPipe: Span<i32>, _ outPipe: Span<i32>, _ errPipe: Span<i32>)
    spec { effects io.process } {
        ProcessPosix.closeIfOpen(inPipe[0])
        ProcessPosix.closeIfOpen(inPipe[1])
        ProcessPosix.closeIfOpen(outPipe[0])
        ProcessPosix.closeIfOpen(outPipe[1])
        ProcessPosix.closeIfOpen(errPipe[0])
        ProcessPosix.closeIfOpen(errPipe[1])
    }

    /// Executes `executable` with structured `args` (NO shell), optional `stdin` bytes, and `limits`.
    /// `args` contains ONLY the arguments after `argv[0]` (e.g., `["-n", "hello"]`).
    pub static fun runWithInput(
        _ executable: Str,
        args: Span<u64>,
        stdinData: Span<u8>,
        hasStdin: bool,
        limits: ProcessLimits = ProcessLimits.defaults()
    ) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        if Target.arch == .wasm32 {
            throw .spawnFailed
        }
        if Substring.fromCString(executable).isEmpty {
            throw .emptyExecutable
        }
        var argv = Span<u64>(capacity: args.count +% 2)
        argv[0] = executable as u64
        for i in 0..args.count {
            argv[i +% 1] = args[i]
        }
        argv[args.count +% 1] = 0
        var envp = Span<u64>(stack: 4)
        Process.buildEnv(limits.envPolicy, &envp)

        var inPipe: Span<i32> = [-1, -1]
        var outPipe: Span<i32> = [-1, -1]
        var errPipe: Span<i32> = [-1, -1]
        let okIn: bool = !hasStdin || ProcessPosix.openCloexecPipe(&inPipe, nonBlockRead: false)
        let okOut: bool = okIn && ProcessPosix.openCloexecPipe(&outPipe, nonBlockRead: true)
        let okErr: bool = okOut && ProcessPosix.openCloexecPipe(&errPipe, nonBlockRead: true)
        if !okErr {
            Process.closePipes(inPipe, outPipe, errPipe)
            throw .pipeFailed
        }

        var pidOut = Span<i32>(stack: 2)
        let t0: u64 = BenchClock.nowNanoseconds()
        let rc: i32 = ProcessPosix.spawnWired(
            executable, argv, envp,
            stdinReadFd: inPipe[0], stdinWriteFd: inPipe[1],
            stdoutReadFd: outPipe[0], stdoutWriteFd: outPipe[1],
            stderrReadFd: errPipe[0], stderrWriteFd: errPipe[1],
            newProcessGroup: limits.newProcessGroup,
            &pidOut
        )
        ProcessPosix.closeIfOpen(inPipe[0])
        ProcessPosix.closeIfOpen(outPipe[1])
        ProcessPosix.closeIfOpen(errPipe[1])
        if rc != 0 {
            ProcessPosix.closeIfOpen(inPipe[1])
            ProcessPosix.closeIfOpen(outPipe[0])
            ProcessPosix.closeIfOpen(errPipe[0])
            throw .spawnFailed
        }
        if hasStdin {
            Process.feedStdin(inPipe[1], stdinData)
        }
        var outBuf = StringBuilder(capacity: 256)
        var errBuf = StringBuilder(capacity: 128)
        let exit: ProcessExit = Process.drainAndWait(
            pid: pidOut[0], outFd0: outPipe[0], errFd0: errPipe[0],
            limits: limits, startNs: t0, &outBuf, &errBuf
        )
        let t1: u64 = BenchClock.nowNanoseconds()
        ProcessOutput(exit: exit, stdoutBuf: consume outBuf, stderrBuf: consume errBuf, durationNs: t1 >= t0 ? (t1 -% t0) : 0)
    }

    /// Executes `executable` with structured `args` (zero shell injection).
    pub static fun run(
        _ executable: Str,
        args: Span<u64>,
        limits: ProcessLimits = ProcessLimits.defaults()
    ) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        let empty: Span<u8> = ""
        try Process.runWithInput(executable, args: args, stdinData: empty, hasStdin: false, limits: limits)
    }

    /// Explicit opt-in shell execution via `/bin/sh -c <command>` (prefer structured `Process.run` for untrusted args).
    pub static fun shell(
        _ command: Str,
        limits: ProcessLimits = ProcessLimits.defaults()
    ) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        let dashC: Str = "-c"
        let argv: Span<u64> = [dashC as u64, command as u64]
        try Process.run("/bin/sh", args: argv, limits: limits)
    }
}

suite "std.process — Safe Subprocess Execution, Stdin/Stdout/Stderr, Timeouts & Caps" {
    throws test "structured argv captures stdout without shell expansion (zero shell injection!)" {
        let arg1: Str = "hello; echo INJECTED"
        let args: Span<u64> = [arg1 as u64]
        let res: ProcessOutput = try Process.run("/bin/echo", args: args)
        expect(res.succeeded)
        expect(res.stdout() == "hello; echo INJECTED\n")
        expect(res.stderr().isEmpty)
        expect(res.durationNs > 0)
    }

    throws test "feeds stdin to /bin/cat and captures stdout + stderr simultaneously" {
        let empty: Span<u64> = []
        let payload: Span<u8> = "al-process-stdin-test\nline2"
        let res: ProcessOutput = try Process.runWithInput("/bin/cat", args: empty, stdinData: payload, hasStdin: true)
        expect(res.succeeded)
        expect(res.stdout() == "al-process-stdin-test\nline2")

        let both: ProcessOutput = try Process.shell("printf 'OUT'; printf 'ERR' >&2; exit 3")
        expect(!both.succeeded && both.exit.code == 3)
        expect(both.stdout() == "OUT")
        expect(both.stderr() == "ERR")
    }

    throws test "enforces hard PGID timeout and maxOutputBytes truncation fail-closed" {
        let fastLimit: ProcessLimits = ProcessLimits.bounded(maxOutputBytes: 64, timeoutMs: 80, killGraceMs: 25)
        let timed: ProcessOutput = try Process.shell("sleep 5", limits: fastLimit)
        expect(!timed.succeeded && timed.exit.timedOut)

        let capLimit: ProcessLimits = ProcessLimits.bounded(maxOutputBytes: 64, timeoutMs: 5_000)
        let capped: ProcessOutput = try Process.shell("printf '%0200d' 0", limits: capLimit)
        expect(capped.succeeded && capped.exit.outputTruncated && capped.stdout().count == 64)
    }
}
