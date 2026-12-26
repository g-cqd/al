/// `al.std.process.pipeline` — Multi-stage subprocess pipelines (`a | b`) built on `posix_spawn(2)`.
///
/// Wires stage-1 `stdout` directly into stage-2 `stdin` via a kernel `pipe(2)` with `FD_CLOEXEC`,
/// spawns both stages without `fork()`, drains stage-2 `stdout` + `stderr` concurrently via `poll(2)`,
/// and reaps both children cleanly with process-group timeout teardown.
///
/// ```al
/// let msg: Str = "hello"
/// let a1: Span<u64> = [msg as u64]
/// let lo: Str = "a-z"
/// let hi: Str = "A-Z"
/// let a2: Span<u64> = [lo as u64, hi as u64]
/// let ok: bool = do {
///     let out: PipelineOutput = try ProcessPipeline.pipe2(exe1: "/bin/echo", args1: a1, exe2: "/usr/bin/tr", args2: a2)
///     out.succeeded && out.stdout() == "HELLO\n"
/// } catch _ {
///     false
/// }
/// ok
/// ```
proven mod al.std.process.pipeline

use al.std.bench.clock
use al.std.process.posix
use al.std.process.process
use al.std.process.types
use al.std.text.string_builder
use al.std.text.substring

/// Linear RAII result of a two-stage pipeline (`stage1 | stage2`).
pub linear struct PipelineOutput {
    /// Exit status of stage 1 (`producer`).
    pub let firstExit: ProcessExit
    /// Exit status of stage 2 (`consumer`).
    pub let secondExit: ProcessExit
    /// Captured stdout of stage 2.
    pub var stdoutBuf: StringBuilder
    /// Captured stderr of stage 2.
    pub var stderrBuf: StringBuilder

    /// Borrowed `Substring` view of final pipeline stdout.
    pub fun stdout() -> Substring { self.stdoutBuf.asSubstring() }

    /// Borrowed `Substring` view of final pipeline stderr.
    pub fun stderr() -> Substring { self.stderrBuf.asSubstring() }

    /// `true` iff BOTH stages exited cleanly with status `0` (`set -o pipefail` semantics).
    pub var succeeded: bool { self.firstExit.succeeded && self.secondExit.succeeded }

    /// Releases both captured output buffers.
    pub consuming fun release() {
        self.stdoutBuf.release()
        self.stderrBuf.release()
    }
}

/// Safe shell-free subprocess pipeline runner (`set -o pipefail` semantics).
pub struct ProcessPipeline: Sendable {
    private static fun rawRead(_ fd: i32, _ buf: Str, _ len: usize) -> i64 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { read(fd, buf, len) } }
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

    private static fun makeArgv(_ exe: Str, _ args: Span<u64>, outArgv: inout Span<u64>)
    spec { requires outArgv.count >= args.count + 2 } {
        outArgv[0] = exe as u64
        for i in 0..args.count {
            outArgv[i +% 1] = args[i]
        }
        outArgv[args.count +% 1] = 0
    }

    private static fun buildMinimalEnv(_ policy: EnvPolicy, outEnv: inout Span<u64>)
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

    private static fun closeAll(_ a: Span<i32>, _ b: Span<i32>, _ c: Span<i32>)
    spec { effects io.process } {
        ProcessPosix.closeIfOpen(a[0])
        ProcessPosix.closeIfOpen(a[1])
        ProcessPosix.closeIfOpen(b[0])
        ProcessPosix.closeIfOpen(b[1])
        ProcessPosix.closeIfOpen(c[0])
        ProcessPosix.closeIfOpen(c[1])
    }

    private static fun drainPipeFd(_ fd: i32, buf: inout StringBuilder, maxBytes: usize, truncated: inout bool, scratch: inout Span<u8>) -> bool {
        var eof = false
        for _ in 0..64 {
            let n: i64 = ProcessPipeline.rawRead(fd, scratch.ptr, scratch.count)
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

    private static fun pollOne(fd: inout i32, revents: i16, buf: inout StringBuilder, maxBytes: usize, truncated: inout bool, scratch: inout Span<u8>)
    spec { effects io.process } {
        if fd < 0 {
            return
        }
        let readable: i16 = ProcessPosix.pollIn | ProcessPosix.pollHup | ProcessPosix.pollErr
        if (revents & readable) != 0 {
            if ProcessPipeline.drainPipeFd(fd, &buf, maxBytes: maxBytes, &truncated, &scratch) {
                ProcessPosix.closeIfOpen(fd)
                fd = -1
            }
        } else if (revents & ProcessPosix.pollNval) != 0 {
            fd = -1
        }
    }

    private static fun reapWait(_ pid: i32, statusBuf: inout Span<u32>, done: inout bool) {
        if done {
            return
        }
        let wr: i32 = ProcessPipeline.rawWaitpid(pid, statusBuf.ptr, ProcessPosix.wNoHang)
        if wr == pid || wr < 0 {
            done = true
            if wr < 0 {
                statusBuf[0] = 0
            }
        }
    }

    private static fun enforcePipeTimeout(
        pid1: i32, pid2: i32, now: u64, deadlineNs: u64, limits: ProcessLimits,
        done1: bool, done2: bool, timedOut: inout bool, outFd: inout i32, errFd: inout i32
    )
    spec { effects io.process } {
        if limits.timeoutMs == 0 || now < deadlineNs || (done1 && done2) {
            return
        }
        timedOut = true
        ProcessPosix.signalProcess(pid1, sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup)
        ProcessPosix.signalProcess(pid2, sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup)
        ProcessPosix.closeIfOpen(outFd)
        ProcessPosix.closeIfOpen(errFd)
        outFd = -1
        errFd = -1
    }

    private static fun pollTwoStreams(
        outFd: inout i32, errFd: inout i32, now: u64, deadlineNs: u64, limits: ProcessLimits,
        outBuf: inout StringBuilder, errBuf: inout StringBuilder, truncated: inout bool,
        scratch: inout Span<u8>, pfds: inout Span<u64>
    )
    spec { effects io.process } {
        if outFd < 0 && errFd < 0 {
            return
        }
        pfds[0] = ProcessPosix.packPollFd(fd: outFd, events: ProcessPosix.pollIn)
        pfds[1] = ProcessPosix.packPollFd(fd: errFd, events: ProcessPosix.pollIn)
        let slice: i32 = ProcessValidate.nextPollSliceMs(nowNs: now, deadlineNs: deadlineNs, hasDeadline: limits.timeoutMs > 0)
        let _pr: i32 = ProcessPipeline.rawPoll(pfds.ptr, 2, slice)
        ProcessPipeline.pollOne(&outFd, revents: ProcessPosix.pollRevents(pfds[0]), &outBuf, maxBytes: limits.maxOutputBytes, &truncated, &scratch)
        ProcessPipeline.pollOne(&errFd, revents: ProcessPosix.pollRevents(pfds[1]), &errBuf, maxBytes: limits.maxOutputBytes, &truncated, &scratch)
    }

    private static fun finishReap(
        pid1: i32, pid2: i32, done1: bool, done2: bool,
        outFd: i32, errFd: i32, timedOut: bool, truncated: bool,
        st1: inout Span<u32>, st2: inout Span<u32>
    ) -> u32
    spec { effects io.process } {
        if !done1 {
            let _w1: i32 = ProcessPipeline.rawWaitpid(pid1, st1.ptr, 0)
        }
        if !done2 {
            let _w2: i32 = ProcessPipeline.rawWaitpid(pid2, st2.ptr, 0)
        }
        ProcessPosix.closeIfOpen(outFd)
        ProcessPosix.closeIfOpen(errFd)
        let f0: u32 = timedOut ? 1 : 0
        let f1: u32 = truncated ? 2 : 0
        f0 | f1
    }

    private static fun collectTwo(
        pid1: i32,
        pid2: i32,
        outFd0: i32,
        errFd0: i32,
        limits: ProcessLimits,
        startNs: u64,
        outBuf: inout StringBuilder,
        errBuf: inout StringBuilder,
        st1: inout Span<u32>,
        st2: inout Span<u32>
    ) -> u32
    spec { effects io.process } {
        var outFd: i32 = outFd0
        var errFd: i32 = errFd0
        var scratch = Span<u8>(stack: 4096)
        var pfds = Span<u64>(stack: 2)
        var done1 = false
        var done2 = false
        var timedOut = false
        var truncated = false
        let deadlineNs: u64 = startNs +% (limits.timeoutMs *% 1_000_000)

        for _ in 0..2_000_000 {
            let allClosed: bool = outFd < 0 && errFd < 0
            if allClosed && done1 && done2 {
                break
            }
            let now: u64 = BenchClock.nowNanoseconds()
            ProcessPipeline.enforcePipeTimeout(
                pid1: pid1, pid2: pid2, now: now, deadlineNs: deadlineNs, limits: limits,
                done1: done1, done2: done2, &timedOut, &outFd, &errFd
            )
            ProcessPipeline.pollTwoStreams(&outFd, &errFd, now: now, deadlineNs: deadlineNs, limits: limits, &outBuf, &errBuf, &truncated, &scratch, &pfds)
            ProcessPipeline.reapWait(pid1, &st1, &done1)
            ProcessPipeline.reapWait(pid2, &st2, &done2)
            if allClosed && (!done1 || !done2) {
                ProcessPipeline.rawUsleep(1_000)
            }
        }
        ProcessPipeline.finishReap(
            pid1: pid1, pid2: pid2, done1: done1, done2: done2,
            outFd: outFd, errFd: errFd, timedOut: timedOut, truncated: truncated, &st1, &st2
        )
    }

    private static fun spawnPair(
        exe1: Str, _ argv1: Span<u64>,
        exe2: Str, _ argv2: Span<u64>,
        _ envp: Span<u64>,
        _ midPipe: Span<i32>, _ outPipe: Span<i32>, _ errPipe: Span<i32>,
        newProcessGroup: bool,
        pid1: inout Span<i32>,
        pid2: inout Span<i32>
    ) -> bool
    spec { effects io.process } {
        let rc1: i32 = ProcessPosix.spawnWired(
            exe1, argv1, envp,
            stdinReadFd: -1, stdinWriteFd: -1,
            stdoutReadFd: midPipe[0], stdoutWriteFd: midPipe[1],
            stderrReadFd: -1, stderrWriteFd: -1,
            newProcessGroup: newProcessGroup, &pid1
        )
        let rc2: i32 = rc1 == 0
            ? ProcessPosix.spawnWired(
                exe2, argv2, envp,
                stdinReadFd: midPipe[0], stdinWriteFd: midPipe[1],
                stdoutReadFd: outPipe[0], stdoutWriteFd: outPipe[1],
                stderrReadFd: errPipe[0], stderrWriteFd: errPipe[1],
                newProcessGroup: newProcessGroup, &pid2
            )
            : -1
        ProcessPosix.closeIfOpen(midPipe[0])
        ProcessPosix.closeIfOpen(midPipe[1])
        ProcessPosix.closeIfOpen(outPipe[1])
        ProcessPosix.closeIfOpen(errPipe[1])
        if rc1 == 0 && rc2 == 0 {
            return true
        }
        ProcessPosix.closeIfOpen(outPipe[0])
        ProcessPosix.closeIfOpen(errPipe[0])
        if rc1 == 0 {
            ProcessPosix.signalProcess(pid1[0], sig: ProcessPosix.sigKill, isolated: newProcessGroup)
            var dummy = Span<u32>(stack: 2)
            let _w: i32 = ProcessPipeline.rawWaitpid(pid1[0], dummy.ptr, 0)
        }
        false
    }

    /// Runs `exe1(args1) | exe2(args2)` connected directly via a kernel pipe (zero shell).
    pub static fun pipe2(
        exe1: Str, args1: Span<u64>,
        exe2: Str, args2: Span<u64>,
        limits: ProcessLimits = ProcessLimits.defaults()
    ) throws(ProcessError) -> PipelineOutput
    spec { effects io.process } {
        if Target.arch == .wasm32 {
            throw .spawnFailed
        }
        if Substring.fromCString(exe1).isEmpty || Substring.fromCString(exe2).isEmpty {
            throw .emptyExecutable
        }
        var argv1 = Span<u64>(capacity: args1.count +% 2)
        var argv2 = Span<u64>(capacity: args2.count +% 2)
        ProcessPipeline.makeArgv(exe1, args1, &argv1)
        ProcessPipeline.makeArgv(exe2, args2, &argv2)
        var envp = Span<u64>(stack: 4)
        ProcessPipeline.buildMinimalEnv(limits.envPolicy, &envp)

        var midPipe: Span<i32> = [-1, -1]
        var outPipe: Span<i32> = [-1, -1]
        var errPipe: Span<i32> = [-1, -1]
        let okPipes: bool = ProcessPosix.openCloexecPipe(&midPipe, nonBlockRead: false)
            && ProcessPosix.openCloexecPipe(&outPipe, nonBlockRead: true)
            && ProcessPosix.openCloexecPipe(&errPipe, nonBlockRead: true)
        if !okPipes {
            ProcessPipeline.closeAll(midPipe, outPipe, errPipe)
            throw .pipeFailed
        }

        var pid1 = Span<i32>(stack: 2)
        var pid2 = Span<i32>(stack: 2)
        let t0: u64 = BenchClock.nowNanoseconds()
        if !ProcessPipeline.spawnPair(exe1, argv1, exe2, argv2, envp, midPipe, outPipe, errPipe, newProcessGroup: limits.newProcessGroup, &pid1, &pid2) {
            throw .spawnFailed
        }

        var outBuf = StringBuilder(capacity: 256)
        var errBuf = StringBuilder(capacity: 128)
        var st1 = Span<u32>(stack: 2)
        var st2 = Span<u32>(stack: 2)
        let flags: u32 = ProcessPipeline.collectTwo(
            pid1: pid1[0], pid2: pid2[0], outFd0: outPipe[0], errFd0: errPipe[0],
            limits: limits, startNs: t0, &outBuf, &errBuf, &st1, &st2
        )
        let timedOut: bool = (flags & 1) != 0
        let truncated: bool = (flags & 2) != 0
        PipelineOutput(
            firstExit: ProcessExit.fromWaitStatus(st1[0], timedOut: timedOut),
            secondExit: ProcessExit.fromWaitStatus(st2[0], timedOut: timedOut, truncated: truncated),
            stdoutBuf: consume outBuf,
            stderrBuf: consume errBuf
        )
    }
}

suite "std.process.pipeline — Zero-Shell Kernel Pipe2 Execution" {
    throws test "pipes /bin/echo into /usr/bin/tr without invoking a shell" {
        let msg: Str = "hello al pipeline"
        let a1: Span<u64> = [msg as u64]
        let lower: Str = "a-z"
        let upper: Str = "A-Z"
        let a2: Span<u64> = [lower as u64, upper as u64]
        let res: PipelineOutput = try ProcessPipeline.pipe2(exe1: "/bin/echo", args1: a1, exe2: "/usr/bin/tr", args2: a2)
        expect(res.succeeded)
        expect(res.firstExit.succeeded && res.secondExit.succeeded)
        expect(res.stdout() == "HELLO AL PIPELINE\n")
        expect(res.stderr().isEmpty)
    }

    throws test "enforces pipefail semantics when stage 1 fails & rejects empty executables" {
        var emptyArgs = Span<u64>(stack: 1)
        let noArgs: Span<u64> = emptyArgs[0..0]
        let failPipe: PipelineOutput = try ProcessPipeline.pipe2(
            exe1: "/usr/bin/false", args1: noArgs,
            exe2: "/bin/cat", args2: noArgs
        )
        expect(!failPipe.succeeded && !failPipe.firstExit.succeeded && failPipe.secondExit.succeeded)

        let rejectedEmpty: bool = do {
            let _r: PipelineOutput = try ProcessPipeline.pipe2(exe1: "", args1: noArgs, exe2: "/bin/cat", args2: noArgs)
            false
        } catch _ { true }
        expect(rejectedEmpty)
    }
}
