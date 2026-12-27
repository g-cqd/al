/// High-level safe subprocess execution (`al.std.process.process`):
/// - **Zero shell injection by construction:** passes structured `argv` directly to `posix_spawn(2)`.
/// - **Zero pipe deadlock (`BSOTA-40` S1):** unified non-blocking `64 KiB` `poll(2)` multiplex loop over
///   `(stdinWriteFd, stdoutReadFd, stderrReadFd)` with `SIGPIPE` suppression (`F_SETNOSIGPIPE` / `SIG_IGN`) —
///   handles `256 KiB+` bidirectional filters (`/bin/cat`, `grep`, `sort`) cleanly in milliseconds!
/// - **Event-driven child-exit reaping (`0 Hz` spin):** uses `kqueue(EVFILT_PROC)` on Darwin / `pidfd_open` on Linux.
/// - **Process-group timeout teardown:** kills entire child PGID (`-pid`) via `SIGTERM -> killGraceMs -> SIGKILL`.
///
/// ```al
/// let args: Span<u64> = ["hello" as u64]
/// let out: ProcessOutput = try Process.run("/bin/echo", args: args)
/// out.succeeded && out.stdout().count == 6
/// ```
proven mod al.std.process.process

use al.std.bench.clock
use al.std.io.posix
use al.std.process.posix
use al.std.process.types
use al.std.text.string
use al.std.text.substring

/// Linear RAII result of a completed subprocess invocation (auto-frees captured stdout/stderr on scope exit).
pub linear struct ProcessOutput {
    pub let exit: ProcessExit
    pub var stdoutBuf: String
    pub var stderrBuf: String
    pub let elapsedNs: u64

    /// Borrowed `Substring` view of captured stdout.
    pub fun stdout() -> Substring { self.stdoutBuf.asSubstring() }

    /// Borrowed `Substring` view of captured stderr.
    pub fun stderr() -> Substring { self.stderrBuf.asSubstring() }

    /// `true` iff the process exited cleanly with status `0` and did not time out.
    pub var succeeded: bool { self.exit.succeeded }

    /// Consumes and releases heap memory held by the captured stdout and stderr buffers.
    pub consuming fun release() {
        self.stdoutBuf.release()
        self.stderrBuf.release()
    }
}

/// Safe POSIX subprocess runner with unified non-blocking stdin/stdout/stderr `poll(2)` and PGID timeouts.
pub struct Process: Sendable {
    private static let readChunkBytes: usize = 65_536

    private static fun buildArgv(_ executable: Str, _ args: Span<u64>, argvOut: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires argvOut.count >= 258 } {
        if args.count > 256 { return false }
        argvOut[0] = executable as u64
        for i in 0..args.count { argvOut[i +% 1] = args[i] }
        argvOut[args.count +% 1] = 0
        true
    }

    private static fun buildEnvp(_ policy: EnvPolicy, envpOut: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires envpOut.count >= 8 } {
        switch policy {
            case .cleared { envpOut[0] = 0 }
            case .minimal {
                let p: Str = "PATH=/usr/local/bin:/usr/bin:/bin:/opt/homebrew/bin"
                let lang: Str = "LANG=C.UTF-8"
                let lc: Str = "LC_ALL=C.UTF-8"
                envpOut[0] = p as u64
                envpOut[1] = lang as u64
                envpOut[2] = lc as u64
                envpOut[3] = 0
            }
        }
    }

    private static fun drainFdOnce(
        _ fd: i32, maxBytes: usize, scratch: inout Span<u8>, dst: inout String, truncated: inout Span<u8>, closed: inout Span<u8>
    )
    spec { effects io.process; requires scratch.count >= 65_536 && truncated.count >= 1 && closed.count >= 1 } {
        var rIdx: usize = 0
        while rIdx < 32 limit 32 {
            let n: i64 = ProcessPosix.rawRead(fd, scratch.ptr, Process.readChunkBytes)
            if n > 0 {
                let got = n as usize
                if dst.count < maxBytes {
                    let room: usize = maxBytes -% dst.count
                    let take: usize = got <= room ? got : room
                    dst.appendBytes(scratch[0..take])
                    if take < got { truncated[0] = 1 }
                } else {
                    truncated[0] = 1
                }
                rIdx +%= 1
                continue
            }
            if n == 0 { closed[0] = 1
                break }
            let err: i32 = Posix.lastErrno()
            if err == Posix.eintrCode() { continue }
            closed[0] = err == Posix.eagainCode() ? 2 : 1
            break
        }
    }

    private static fun writeStdinStep(
        _ fds: inout Span<i32>, _ stdinData: Span<u8>, offBox: inout Span<usize>
    )
    spec { effects io.process; requires fds.count >= 3 && offBox.count >= 1 } {
        if fds[0] < 0 { return }
        var wIter: usize = 0
        while wIter < 32 && offBox[0] < stdinData.count limit 32 {
            let rem: usize = stdinData.count -% offBox[0]
            let chunk: usize = rem > Process.readChunkBytes ? Process.readChunkBytes : rem
            let slice: Span<u8> = stdinData[offBox[0]..(offBox[0] +% chunk)]
            let nw: i64 = ProcessPosix.rawWrite(fds[0], slice.ptr, chunk)
            if nw > 0 {
                offBox[0] +%= (nw as usize)
                wIter +%= 1
                continue
            }
            if nw == 0 {
                ProcessPosix.closeIfOpen(fds[0])
                fds[0] = -1
            }
            break
        }
        if offBox[0] >= stdinData.count && fds[0] >= 0 {
            ProcessPosix.closeIfOpen(fds[0])
            fds[0] = -1
        }
    }

    private static fun closeStdinOnPeerHup(rev: i16, fds: inout Span<i32>)
    spec { effects io.process; requires fds.count >= 3 } {
        if (rev & (ProcessPosix.pollErr | ProcessPosix.pollHup | ProcessPosix.pollNval)) != 0 && fds[0] >= 0 {
            ProcessPosix.closeIfOpen(fds[0])
            fds[0] = -1
        }
    }

    private static fun packMultiplexFds(_ fds: Span<i32>, pfds: inout Span<u64>, roles: inout Span<u8>) -> u32
    spec { effects no_alloc, no_recursion; requires fds.count >= 3 && pfds.count >= 3 && roles.count >= 3 } {
        var nfds: u32 = 0
        if fds[0] >= 0 {
            pfds[nfds as usize] = ProcessPosix.packPollFd(fd: fds[0], events: ProcessPosix.pollOut)
            roles[nfds as usize] = 0
            nfds +%= 1
        }
        if fds[1] >= 0 {
            pfds[nfds as usize] = ProcessPosix.packPollFd(fd: fds[1], events: ProcessPosix.pollIn)
            roles[nfds as usize] = 1
            nfds +%= 1
        }
        if fds[2] >= 0 {
            pfds[nfds as usize] = ProcessPosix.packPollFd(fd: fds[2], events: ProcessPosix.pollIn)
            roles[nfds as usize] = 2
            nfds +%= 1
        }
        nfds
    }

    private static fun checkAndEnforceTimeout(
        _ pid: i32, nowNs: u64, deadlineNs: u64, hasDeadline: bool, _ limits: ProcessLimits, st: inout Span<u64>
    )
    spec { effects io.process; requires st.count >= 3 } {
        if !hasDeadline || nowNs < deadlineNs { return }
        if st[0] == 0 {
            st[0] = 1
            st[1] = nowNs +% (limits.killGraceMs *% 1_000_000)
            ProcessPosix.signalProcess(pid, sig: ProcessPosix.sigTerm, isolated: limits.newProcessGroup)
            return
        }
        if st[2] == 0 && nowNs >= st[1] {
            st[2] = 1
            ProcessPosix.signalProcess(pid, sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup)
        }
    }

    private static fun drainStreamSlot(
        rev: i16, fds: inout Span<i32>, slot: usize, maxBytes: usize, scratch: inout Span<u8>, dst: inout String, trunc: inout Span<u8>
    )
    spec { effects io.process; requires fds.count >= 3 && slot < 3 && scratch.count >= 65_536 && trunc.count >= 1 } {
        if fds[slot] < 0 { return }
        var closed = Span<u8>(stack: 1)
        Process.drainFdOnce(fds[slot], maxBytes: maxBytes, &scratch, &dst, &trunc, &closed)
        let hupErr: bool = (rev & (ProcessPosix.pollHup | ProcessPosix.pollErr)) != 0
        if closed[0] == 1 || (rev & ProcessPosix.pollNval) != 0 || (hupErr && closed[0] != 0) {
            ProcessPosix.closeIfOpen(fds[slot])
            fds[slot] = -1
        }
    }

    private static fun handlePollEvents(
        nfds: u32, _ pfds: Span<u64>, _ roles: Span<u8>, _ stdinData: Span<u8>, maxBytes: usize,
        fds: inout Span<i32>, inOff: inout Span<usize>,
        scratch: inout Span<u8>, outBuf: inout String, errBuf: inout String, trunc: inout Span<u8>
    )
    spec { effects io.process; requires pfds.count >= 3 && roles.count >= 3 && fds.count >= 3 && inOff.count >= 1 && scratch.count >= 65_536 && trunc.count >= 1 } {
        for i in 0..(nfds as usize) {
            let rev: i16 = ProcessPosix.pollRevents(pfds[i])
            if rev == 0 { continue }
            let role: u8 = roles[i]
            if role == 0 {
                Process.closeStdinOnPeerHup(rev, &fds)
                if fds[0] >= 0 && (rev & ProcessPosix.pollOut) != 0 { Process.writeStdinStep(&fds, stdinData, &inOff) }
            } else if role == 1 {
                Process.drainStreamSlot(rev, &fds, slot: 1, maxBytes: maxBytes, &scratch, &outBuf, &trunc)
            } else {
                Process.drainStreamSlot(rev, &fds, slot: 2, maxBytes: maxBytes, &scratch, &errBuf, &trunc)
            }
        }
    }

    private static fun pollWaitSliceMs(nowNs: u64, deadlineNs: u64, hasDeadline: bool, _ killSt: Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires killSt.count >= 3 } {
        if killSt[0] != 0 && killSt[2] == 0 {
            return ProcessValidate.nextPollSliceMs(nowNs: nowNs, deadlineNs: killSt[1], hasDeadline: true)
        }
        hasDeadline ? ProcessValidate.nextPollSliceMs(nowNs: nowNs, deadlineNs: deadlineNs, hasDeadline: true) : -1
    }

    private static fun tryReapOrEventWait(
        _ pid: i32, nfds: u32, deadlineNs: u64, hasDl: bool, _ killSt: Span<u64>,
        fds: inout Span<i32>, waitSt: inout Span<i32>
    ) -> bool
    spec { effects io.process; requires killSt.count >= 3 && fds.count >= 3 && waitSt.count >= 1 } {
        let wr: i32 = ProcessPosix.rawWaitpid(pid, waitSt.ptr, ProcessPosix.wNoHang)
        if wr == pid {
            ProcessPosix.closeIfOpen(fds[0])
            fds[0] = -1
            return true
        }
        if nfds == 0 {
            let wMs: i32 = Process.pollWaitSliceMs(nowNs: BenchClock.nowNanoseconds(), deadlineNs: deadlineNs, hasDeadline: hasDl, killSt)
            ProcessPosix.waitPidEventDriven(pid, timeoutMs: wMs)
        }
        false
    }

    private static fun multiplexAndWait(
        _ pid: i32,
        fds: inout Span<i32>,
        _ stdinData: Span<u8>,
        _ limits: ProcessLimits,
        startNs: u64,
        outBuf: inout String,
        errBuf: inout String,
        exitOut: inout Span<i32>,
        flagsOut: inout Span<u8>
    )
    spec { effects io.process; requires fds.count >= 3 && exitOut.count >= 1 && flagsOut.count >= 2 } {
        let hasDl: bool = limits.timeoutMs > 0
        let deadlineNs: u64 = hasDl ? (startNs +% (limits.timeoutMs *% 1_000_000)) : 0
        var inOff = Span<usize>(stack: 1)
        var pfds = Span<u64>(stack: 3)
        var roles = Span<u8>(stack: 3)
        var scratch = Span<u8>(heap: 65_536)
        defer { scratch.deallocate() }
        var trunc = Span<u8>(stack: 1)
        var killSt = Span<u64>(stack: 3)
        var waitSt = Span<i32>(stack: 1)
        var reaped = false

        while !reaped || fds[0] >= 0 || fds[1] >= 0 || fds[2] >= 0 limit 200_000_000 {
            let nowNs: u64 = BenchClock.nowNanoseconds()
            Process.checkAndEnforceTimeout(pid, nowNs: nowNs, deadlineNs: deadlineNs, hasDeadline: hasDl, limits, &killSt)
            let nfds: u32 = Process.packMultiplexFds(fds, &pfds, &roles)
            if nfds > 0 {
                let sliceMs: i32 = Process.pollWaitSliceMs(nowNs: nowNs, deadlineNs: deadlineNs, hasDeadline: hasDl, killSt)
                if ProcessPosix.rawPoll(pfds.ptr, nfds, sliceMs < 0 ? 250 : sliceMs) > 0 {
                    Process.handlePollEvents(nfds: nfds, pfds, roles, stdinData, maxBytes: limits.maxOutputBytes, &fds, &inOff, &scratch, &outBuf, &errBuf, &trunc)
                }
            }
            if !reaped {
                reaped = Process.tryReapOrEventWait(pid, nfds: nfds, deadlineNs: deadlineNs, hasDl: hasDl, killSt, &fds, &waitSt)
            }
        }
        ProcessPosix.closeIfOpen(fds[0])
        ProcessPosix.closeIfOpen(fds[1])
        ProcessPosix.closeIfOpen(fds[2])
        exitOut[0] = waitSt[0]
        flagsOut[0] = killSt[0] != 0 ? 1 : 0
        flagsOut[1] = trunc[0]
    }

    private static fun closePipes(_ inP: Span<i32>, _ outP: Span<i32>, _ errP: Span<i32>)
    spec { effects io.process; requires inP.count >= 2 && outP.count >= 2 && errP.count >= 2 } {
        ProcessPosix.closeIfOpen(inP[0])
        ProcessPosix.closeIfOpen(inP[1])
        ProcessPosix.closeIfOpen(outP[0])
        ProcessPosix.closeIfOpen(outP[1])
        ProcessPosix.closeIfOpen(errP[0])
        ProcessPosix.closeIfOpen(errP[1])
    }

    /// Executes `executable` with structured `argv`, custom `envp`, optional `cwd`, optional `stdinData`, and `limits`.
    /// Uses unified non-blocking `64 KiB` `poll(2)` multiplexing so `256 KiB+` bidirectional I/O never deadlocks.
    pub static fun runConfigured(
        _ executable: Str,
        args: Span<u64>,
        envp: Span<u64>,
        useCustomEnv: bool,
        cwd: Str,
        stdinData: Span<u8>,
        hasStdin: bool,
        limits: ProcessLimits
    ) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        var argv = Span<u64>(stack: 258)
        guard Process.buildArgv(executable, args, &argv) else { throw .tooManyArgs }
        var defaultEnv = Span<u64>(stack: 8)
        Process.buildEnvp(limits.envPolicy, &defaultEnv)
        var inPipe = Span<i32>(stack: 2)
        var outPipe = Span<i32>(stack: 2)
        var errPipe = Span<i32>(stack: 2)
        inPipe[0] = -1
        inPipe[1] = -1
        outPipe[0] = -1
        outPipe[1] = -1
        errPipe[0] = -1
        errPipe[1] = -1
        let okIn: bool = !hasStdin || ProcessPosix.openPipe(&inPipe, nonBlockRead: false, nonBlockWrite: true)
        let okOut: bool = okIn && ProcessPosix.openPipe(&outPipe, nonBlockRead: true, nonBlockWrite: false)
        let okErr: bool = okOut && ProcessPosix.openPipe(&errPipe, nonBlockRead: true, nonBlockWrite: false)
        if !okErr {
            Process.closePipes(inPipe, outPipe, errPipe)
            throw .pipeFailed
        }
        let t0: u64 = BenchClock.nowNanoseconds()
        var pidBox = Span<i32>(stack: 1)
        let src: i32 = ProcessPosix.spawnWiredInDir(
            executable, argv, useCustomEnv ? envp : defaultEnv, cwd,
            stdinReadFd: inPipe[0], stdinWriteFd: inPipe[1],
            stdoutReadFd: outPipe[0], stdoutWriteFd: outPipe[1],
            stderrReadFd: errPipe[0], stderrWriteFd: errPipe[1],
            newProcessGroup: limits.newProcessGroup, &pidBox
        )
        if src != 0 {
            Process.closePipes(inPipe, outPipe, errPipe)
            throw .spawnFailed
        }
        ProcessPosix.closeIfOpen(inPipe[0])
        ProcessPosix.closeIfOpen(outPipe[1])
        ProcessPosix.closeIfOpen(errPipe[1])
        let initCap: usize = limits.maxOutputBytes < 4096 ? limits.maxOutputBytes : 4096
        var outBuf = String(capacity: initCap)
        var errBuf = String(capacity: 512)
        var ioFds = Span<i32>(stack: 3)
        ioFds[0] = hasStdin ? inPipe[1] : -1
        ioFds[1] = outPipe[0]
        ioFds[2] = errPipe[0]
        var exitBox = Span<i32>(stack: 1)
        var flags = Span<u8>(stack: 2)
        Process.multiplexAndWait(
            pidBox[0], &ioFds, stdinData, limits, startNs: t0, &outBuf, &errBuf, &exitBox, &flags
        )
        let exit = ProcessExit.fromWaitStatus(exitBox[0], timedOut: flags[0] != 0, truncated: flags[1] != 0)
        ProcessOutput(exit: exit, stdoutBuf: consume outBuf, stderrBuf: consume errBuf, elapsedNs: BenchClock.nowNanoseconds() -% t0)
    }

    /// Executes `executable` with structured `args`, optional `stdinData`, and `limits`.
    pub static fun runWithInput(
        _ executable: Str,
        args: Span<u64>,
        stdinData: Span<u8>,
        hasStdin: bool,
        limits: ProcessLimits
    ) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        var emptyEnv = Span<u64>(stack: 1)
        Process.runConfigured(
            executable, args: args, envp: emptyEnv, useCustomEnv: false,
            cwd: "", stdinData: stdinData, hasStdin: hasStdin, limits: limits
        )
    }

    /// Executes `executable` with structured `args` and safe default `ProcessLimits` (zero shell).
    pub static fun run(_ executable: Str, args: Span<u64>) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        var emptyIn = Span<u8>(stack: 1)
        Process.runWithInput(executable, args: args, stdinData: emptyIn[0..0], hasStdin: false, limits: ProcessLimits.defaults())
    }

    /// Executes `executable` with structured `args` and custom `limits` (zero shell).
    pub static fun runWithLimits(_ executable: Str, args: Span<u64>, limits: ProcessLimits) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        var emptyIn = Span<u8>(stack: 1)
        Process.runWithInput(executable, args: args, stdinData: emptyIn[0..0], hasStdin: false, limits: limits)
    }

    /// Explicit opt-in shell execution (`/bin/sh -c <script>`) audited as a `@trustedBoundary`.
    @trustedBoundary("shell")
    pub static fun shell(_ script: Str, limits: ProcessLimits) throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        let cFlag: Str = "-c"
        let argv: Span<u64> = [cFlag as u64, script as u64]
        var emptyIn = Span<u8>(stack: 1)
        Process.runWithInput("/bin/sh", args: argv, stdinData: emptyIn[0..0], hasStdin: false, limits: limits)
    }
}

suite "std.process — Deadlock-Free Bidirectional Stdin/Stdout/Stderr, Timeouts & Caps" {
    test "Process.run executes echo, captures stdout/stderr, and handles non-zero exit codes" {
        let arg: Str = "hello-al"
        let args: Span<u64> = [arg as u64]
        let okEcho: bool = do {
            let res: ProcessOutput = try Process.run("/bin/echo", args: args)
            let s: Substring = res.stdout()
            res.succeeded && s.count == 9 && s.byteAt(0) == 'h' && s.byteAt(7) == 'l' && s.byteAt(8) == '\n'
        } catch _ { false }
        expect(okEcho)

        var noArgs = Span<u64>(stack: 1)
        let failCode: i32 = do {
            let res: ProcessOutput = try Process.run("/usr/bin/false", args: noArgs[0..0])
            res.exit.code
        } catch _ { -1 }
        expect(failCode == 1)
    }

    test "Process.runWithInput streams 256 KiB through /bin/cat with zero deadlock and enforces timeout + output cap" {
        var big = Span<u8>(heap: 262_144)
        for i in 0..262_144 { big[i] = (65 +% ((i % 26) as u8)) }
        var emptyArgs = Span<u64>(stack: 1)
        let catLim: ProcessLimits = ProcessLimits.bounded(maxOutputBytes: 524_288, timeoutMs: 2_000, killGraceMs: 50)
        let ok256k: bool = do {
            let res: ProcessOutput = try Process.runWithInput("/bin/cat", args: emptyArgs[0..0], stdinData: big, hasStdin: true, limits: catLim)
            let s: Substring = res.stdout()
            res.succeeded && !res.exit.outputTruncated && s.count == 262_144 && s.byteAt(0) == 'A' && s.byteAt(262_143) == big[262_143]
        } catch _ { false }
        expect(ok256k)

        let sleepArg: Str = "5"
        let sleepArgs: Span<u64> = [sleepArg as u64]
        let fastLim: ProcessLimits = ProcessLimits.bounded(maxOutputBytes: 4096, timeoutMs: 100, killGraceMs: 50)
        let didTimeout: bool = do {
            let res: ProcessOutput = try Process.runWithLimits("/bin/sleep", args: sleepArgs, limits: fastLim)
            res.exit.timedOut && !res.succeeded
        } catch _ { false }
        expect(didTimeout)

        let capLim: ProcessLimits = ProcessLimits.bounded(maxOutputBytes: 64, timeoutMs: 5_000, killGraceMs: 50)
        let didCap: bool = do {
            let res: ProcessOutput = try Process.shell("yes aaaaaaaaaa | head -n 50", limits: capLim)
            res.stdout().count == 64 && res.exit.outputTruncated
        } catch _ { false }
        expect(didCap)
    }
}
