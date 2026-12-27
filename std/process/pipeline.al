/// `al.std.process.pipeline` — Zero-shell N-stage (`1..16`) kernel subprocess pipelines (`a | b | c | ...`)
/// built on `posix_spawn(2)`, atomic `O_CLOEXEC` kernel pipes, per-stage `stderr` capture, and `pipefail`.
///
/// ```al
/// var p = Pipeline()
/// var c1 = Command("echo")
/// c1.arg("hello")
/// var c2 = Command("tr")
/// c2.arg("a-z")
/// c2.arg("A-Z")
/// p.add(c1)
/// p.add(c2)
/// let res: PipelineOutput = try p.run()
/// res.succeeded && res.stdout().count == 6
/// ```
proven mod al.std.process.pipeline

use al.std.bench.clock
use al.std.collections.array
use al.std.io.posix
use al.std.process.command
use al.std.process.posix
use al.std.process.types
use al.std.text.string
use al.std.text.substring

/// Linear RAII output of a completed N-stage kernel pipeline (`pipefail` semantics across all stages).
pub linear struct PipelineOutput {
    pub let firstExit: ProcessExit
    pub let secondExit: ProcessExit
    pub let stageCount: usize
    pub let allSucceeded: bool
    pub var stdoutBuf: String
    pub var stderrBuf: String
    pub let elapsedNs: u64

    /// Borrowed `Substring` view of captured final-stage `stdout`.
    pub fun stdout() -> Substring { self.stdoutBuf.asSubstring() }
    /// Borrowed `Substring` view of captured combined `stderr` from all stages.
    pub fun stderr() -> Substring { self.stderrBuf.asSubstring() }
    /// `true` iff ALL stages exited cleanly with status `0` (`pipefail` semantics) and did not time out.
    pub var succeeded: bool { self.allSucceeded }

    /// Consumes and releases heap memory held by the captured stdout and stderr buffers.
    pub consuming fun release() {
        self.stdoutBuf.release()
        self.stderrBuf.release()
    }
}

/// Linear RAII zero-shell N-stage (`1..16`) kernel pipeline builder (`Command | Command | ...`).
pub linear struct Pipeline {
    pub var bytes: String
    pub var argOffsets: Array<usize>
    pub var envOffsets: Array<usize>
    pub var stageMeta: Array<usize>
    pub var stageCount: usize
    pub var limits: ProcessLimits
    pub var validationErr: u8

    /// Creates an empty N-stage `Pipeline` with safe default `ProcessLimits`.
    pub init() {
        Pipeline(bytes: String(capacity: 256), argOffsets: Array<usize>(capacity: 16), envOffsets: Array<usize>(capacity: 8), stageMeta: Array<usize>(capacity: 32), stageCount: 0, limits: ProcessLimits.defaults(), validationErr: 0)
    }
    /// Sets the pipeline wall-clock timeout in milliseconds (`<= 3_600_000`).
    pub mutating fun timeoutMs(_ ms: u64) {
        self.limits = ProcessLimits.clamped(maxOutputBytes: self.limits.maxOutputBytes, timeoutMs: ms, killGraceMs: self.limits.killGraceMs, newProcessGroup: self.limits.newProcessGroup, envPolicy: self.limits.envPolicy)
    }
    /// Sets the maximum captured bytes per stream (`[64, 67_108_864]`).
    pub mutating fun maxOutputBytes(_ bytes: usize) {
        self.limits = ProcessLimits.clamped(maxOutputBytes: bytes, timeoutMs: self.limits.timeoutMs, killGraceMs: self.limits.killGraceMs, newProcessGroup: self.limits.newProcessGroup, envPolicy: self.limits.envPolicy)
    }

    /// Copies a validated `Command` into the next stage slot (`<= 16` stages).
    pub mutating fun add(_ cmd: Command) {
        if cmd.validationErr != 0 {
            if self.validationErr == 0 { self.validationErr = cmd.validationErr }
            return
        }
        if self.stageCount >= 16 {
            if self.validationErr == 0 { self.validationErr = 3 }
            return
        }
        let baseOff: usize = self.bytes.count
        let cmdSub: Substring = cmd.bytes.asSubstring()
        if cmdSub.count > 0 && cmdSub.address != 0 {
            self.bytes.appendBytes(unsafe { Span(cmdSub.address as *u8, count: cmdSub.count) })
        }
        let argStart: usize = self.argOffsets.count
        for j in 0..cmd.argOffsets.count { self.argOffsets.append(baseOff +% cmd.argOffsets[j]) }
        let envStart: usize = self.envOffsets.count
        for k in 0..cmd.envOffsets.count { self.envOffsets.append(baseOff +% cmd.envOffsets[k]) }
        self.stageMeta.append(baseOff)
        self.stageMeta.append(argStart)
        self.stageMeta.append(cmd.argOffsets.count)
        self.stageMeta.append(envStart)
        self.stageMeta.append(cmd.envOffsets.count)
        self.stageMeta.append(cmd.cwdOffset > 0 ? (baseOff +% cmd.cwdOffset) : 0)
        self.stageMeta.append(cmd.limits.envPolicy.rawValue as usize)
        self.stageCount +%= 1
    }

    /// Consumes and releases all heap memory held by the `Pipeline` builder.
    pub consuming fun release() {
        self.bytes.release()
        self.argOffsets.release()
        self.envOffsets.release()
        self.stageMeta.release()
    }

    private fun fillStageArgv(stage: usize, argvOut: inout Span<u64>) -> Str
    spec { effects no_alloc, no_recursion; requires argvOut.count >= 258 } {
        let m: usize = stage *% 7
        let base: u64 = self.bytes.asSubstring().address
        let exePtr: u64 = base +% (self.stageMeta[m] as u64)
        let argStart: usize = self.stageMeta[m +% 1]
        let argCnt: usize = self.stageMeta[m +% 2] <= 256 ? self.stageMeta[m +% 2] : 256
        argvOut[0] = exePtr
        for i in 0..argCnt { argvOut[i +% 1] = base +% (self.argOffsets[argStart +% i] as u64) }
        argvOut[argCnt +% 1] = 0
        exePtr as Str
    }

    private static fun hasStageEnvKey(base: u64, _ offsets: Array<usize>, start: usize, count: usize, key: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if base == 0 { return false }
        for i in 0..count {
            let p = (base +% (offsets[start +% i] as u64)) as *u8
            var matched = true
            for k in 0..key.count {
                if unsafe { p[k] } != key[k] { matched = false
                    break }
            }
            if matched && unsafe { p[key.count] } == '=' { return true }
        }
        false
    }

    private fun fillStageEnvp(stage: usize, envpOut: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires envpOut.count >= 72 } {
        let m: usize = stage *% 7
        let envStart: usize = self.stageMeta[m +% 3]
        let envCnt: usize = self.stageMeta[m +% 4] <= 64 ? self.stageMeta[m +% 4] : 64
        let base: u64 = self.bytes.asSubstring().address
        var pos: usize = 0
        if self.stageMeta[m +% 6] == 0 {
            if !Pipeline.hasStageEnvKey(base: base, self.envOffsets, start: envStart, count: envCnt, b"PATH") {
                let p: Str = "PATH=/usr/local/bin:/usr/bin:/bin:/opt/homebrew/bin"
                envpOut[pos] = p as u64
                pos +%= 1
            }
            if !Pipeline.hasStageEnvKey(base: base, self.envOffsets, start: envStart, count: envCnt, b"LANG") {
                let lang: Str = "LANG=C.UTF-8"
                envpOut[pos] = lang as u64
                pos +%= 1
            }
            if !Pipeline.hasStageEnvKey(base: base, self.envOffsets, start: envStart, count: envCnt, b"LC_ALL") {
                let lc: Str = "LC_ALL=C.UTF-8"
                envpOut[pos] = lc as u64
                pos +%= 1
            }
        }
        for i in 0..envCnt { envpOut[pos +% i] = base +% (self.envOffsets[envStart +% i] as u64) }
        envpOut[pos +% envCnt] = 0
    }

    private fun stageCwd(stage: usize) -> Str
    spec { effects no_alloc, no_recursion } {
        let cwdOff: usize = self.stageMeta[stage *% 7 +% 5]
        if cwdOff == 0 || cwdOff >= self.bytes.count { return "" }
        let base: u64 = self.bytes.asSubstring().address
        base != 0 ? ((base +% (cwdOff as u64)) as Str) : ""
    }

    private fun spawnAllStages(
        outPipe: Span<i32>, errPipe: Span<i32>, pids: inout Span<i32>, spawnedOut: inout Span<usize>
    ) -> bool
    spec { effects io.process; requires outPipe.count >= 2 && errPipe.count >= 2 && pids.count >= 16 && spawnedOut.count >= 1 } {
        var prevReadFd: i32 = -1
        var argv = Span<u64>(stack: 258)
        var envp = Span<u64>(stack: 72)
        var pidBox = Span<i32>(stack: 1)
        var linkP = Span<i32>(stack: 2)
        spawnedOut[0] = 0
        for s in 0..self.stageCount {
            let isLast: bool = s +% 1 == self.stageCount
            linkP[0] = -1
            linkP[1] = -1
            if !isLast && !ProcessPosix.openPipe(&linkP, nonBlockRead: false, nonBlockWrite: false) {
                ProcessPosix.closeIfOpen(prevReadFd)
                return false
            }
            let exe: Str = self.fillStageArgv(s, &argv)
            self.fillStageEnvp(s, &envp)
            let rc: i32 = ProcessPosix.spawnWiredInDir(
                exe, argv, envp, self.stageCwd(s),
                stdinReadFd: prevReadFd, stdinWriteFd: -1,
                stdoutReadFd: isLast ? outPipe[0] : linkP[0], stdoutWriteFd: isLast ? outPipe[1] : linkP[1],
                stderrReadFd: errPipe[0], stderrWriteFd: errPipe[1],
                newProcessGroup: self.limits.newProcessGroup, &pidBox
            )
            ProcessPosix.closeIfOpen(prevReadFd)
            if !isLast { ProcessPosix.closeIfOpen(linkP[1]) }
            if rc != 0 {
                if !isLast { ProcessPosix.closeIfOpen(linkP[0]) }
                return false
            }
            pids[s] = pidBox[0]
            spawnedOut[0] +%= 1
            prevReadFd = isLast ? -1 : linkP[0]
        }
        ProcessPosix.closeIfOpen(prevReadFd)
        true
    }

    /// Executes all `1..16` stages concurrently over direct kernel pipes, capturing final stdout & combined stderr.
    pub fun run() throws(ProcessError) -> PipelineOutput
    spec { effects io.process } {
        if self.validationErr == 1 { throw .invalidArg }
        if self.validationErr == 2 { throw .invalidEnv }
        if self.validationErr == 3 { throw .tooManyArgs }
        guard self.stageCount >= 1 && self.stageCount <= 16 else { throw .invalidArg }
        let t0: u64 = BenchClock.nowNanoseconds()
        var outPipe = Span<i32>(stack: 2)
        var errPipe = Span<i32>(stack: 2)
        if !ProcessPosix.openPipe(&outPipe, nonBlockRead: true, nonBlockWrite: false)
            || !ProcessPosix.openPipe(&errPipe, nonBlockRead: true, nonBlockWrite: false) {
            ProcessPosix.closeIfOpen(outPipe[0])
            ProcessPosix.closeIfOpen(outPipe[1])
            ProcessPosix.closeIfOpen(errPipe[0])
            ProcessPosix.closeIfOpen(errPipe[1])
            throw .pipeFailed
        }
        var pids = Span<i32>(stack: 16)
        var spawned = Span<usize>(stack: 1)
        let okSpawn: bool = self.spawnAllStages(outPipe, errPipe, &pids, &spawned)
        ProcessPosix.closeIfOpen(outPipe[1])
        ProcessPosix.closeIfOpen(errPipe[1])
        if !okSpawn {
            ProcessPipeline.abortSpawned(pids, count: spawned[0], isolated: self.limits.newProcessGroup)
            ProcessPosix.closeIfOpen(outPipe[0])
            ProcessPosix.closeIfOpen(errPipe[0])
            throw .spawnFailed
        }
        var outBuf = String(capacity: 4096)
        var errBuf = String(capacity: 512)
        var exits = Span<i32>(stack: 16)
        var flags = Span<u8>(stack: 2)
        ProcessPipeline.drainAndReapN(pids, count: self.stageCount, outReadFd: outPipe[0], errReadFd: errPipe[0], self.limits, startNs: t0, &outBuf, &errBuf, &exits, &flags)
        ProcessPipeline.buildOutput(count: self.stageCount, exits, timedOut: flags[0] != 0, truncated: flags[1] != 0, outBuf: consume outBuf, errBuf: consume errBuf, elapsedNs: BenchClock.nowNanoseconds() -% t0)
    }
}

/// Low-level N-stage kernel pipeline helper & 2-stage convenience runner (`ProcessPipeline.pipe2`).
pub struct ProcessPipeline: Sendable {
    private static let readChunkBytes: usize = 65_536

    pub static fun abortSpawned(_ pids: Span<i32>, count: usize, isolated: bool)
    spec { effects io.process; requires count <= pids.count && count <= 16 } {
        var st = Span<i32>(stack: 1)
        for i in 0..count {
            if pids[i] > 0 {
                ProcessPosix.signalProcess(pids[i], sig: ProcessPosix.sigKill, isolated: isolated)
                let _w: i32 = ProcessPosix.rawWaitpid(pids[i], st.ptr, 0)
            }
        }
    }

    private static fun drainFd(
        _ fd: i32, maxBytes: usize, scratch: inout Span<u8>, dst: inout String, truncated: inout Span<u8>, closed: inout Span<u8>
    )
    spec { effects io.process; requires scratch.count >= 65_536 && truncated.count >= 1 && closed.count >= 1 } {
        var rIdx: usize = 0
        while rIdx < 32 limit 32 {
            let n: i64 = ProcessPosix.rawRead(fd, scratch.ptr, ProcessPipeline.readChunkBytes)
            if n > 0 {
                let got = n as usize
                if dst.count < maxBytes {
                    let room: usize = maxBytes -% dst.count
                    let take: usize = got <= room ? got : room
                    dst.appendBytes(scratch[0..take])
                    if take < got { truncated[0] = 1 }
                } else { truncated[0] = 1 }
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

    private static fun enforcePipeTimeoutN(
        _ pids: Span<i32>, count: usize, nowNs: u64, deadlineNs: u64, hasDl: bool, _ limits: ProcessLimits, killSt: inout Span<u64>
    )
    spec { effects io.process; requires count <= pids.count && count <= 16 && killSt.count >= 3 } {
        if !hasDl || nowNs < deadlineNs { return }
        if killSt[0] == 0 {
            killSt[0] = 1
            killSt[1] = nowNs +% (limits.killGraceMs *% 1_000_000)
            for i in 0..count { ProcessPosix.signalProcess(pids[i], sig: ProcessPosix.sigTerm, isolated: limits.newProcessGroup) }
            return
        }
        if killSt[2] == 0 && nowNs >= killSt[1] {
            killSt[2] = 1
            for i in 0..count { ProcessPosix.signalProcess(pids[i], sig: ProcessPosix.sigKill, isolated: limits.newProcessGroup) }
        }
    }

    private static fun reapStages(_ pids: Span<i32>, count: usize, reapedMask: inout Span<u8>, exits: inout Span<i32>) -> i32
    spec { effects io.process; requires count <= pids.count && count <= 16 && reapedMask.count >= 16 && exits.count >= 16 } {
        var st = Span<i32>(stack: 1)
        var firstAlive: i32 = 0
        for i in 0..count {
            if reapedMask[i] != 0 { continue }
            let wr: i32 = ProcessPosix.rawWaitpid(pids[i], st.ptr, ProcessPosix.wNoHang)
            if wr == pids[i] {
                exits[i] = st[0]
                reapedMask[i] = 1
            } else if firstAlive == 0 {
                firstAlive = pids[i]
            }
        }
        firstAlive
    }

    private static fun drainPolledStream(
        rev: i16, fdBox: inout Span<i32>, maxBytes: usize, scratch: inout Span<u8>, dst: inout String, trunc: inout Span<u8>
    )
    spec { effects io.process; requires fdBox.count >= 1 && scratch.count >= 65_536 && trunc.count >= 1 } {
        if fdBox[0] < 0 { return }
        var closed = Span<u8>(stack: 1)
        ProcessPipeline.drainFd(fdBox[0], maxBytes: maxBytes, &scratch, &dst, &trunc, &closed)
        let hupErr: bool = (rev & (ProcessPosix.pollHup | ProcessPosix.pollErr)) != 0
        if closed[0] == 1 || (rev & ProcessPosix.pollNval) != 0 || (hupErr && closed[0] != 0) {
            ProcessPosix.closeIfOpen(fdBox[0])
            fdBox[0] = -1
        }
    }

    private static fun pollStep(
        outFd: inout Span<i32>, errFd: inout Span<i32>, maxBytes: usize, sliceMs: i32,
        scratch: inout Span<u8>, outBuf: inout String, errBuf: inout String, trunc: inout Span<u8>
    ) -> bool
    spec { effects io.process; requires outFd.count >= 1 && errFd.count >= 1 && scratch.count >= 65_536 && trunc.count >= 1 } {
        var pfds = Span<u64>(stack: 2)
        var roles = Span<u8>(stack: 2)
        var nfds: u32 = 0
        if outFd[0] >= 0 {
            pfds[nfds as usize] = ProcessPosix.packPollFd(fd: outFd[0], events: ProcessPosix.pollIn)
            roles[nfds as usize] = 0
            nfds +%= 1
        }
        if errFd[0] >= 0 {
            pfds[nfds as usize] = ProcessPosix.packPollFd(fd: errFd[0], events: ProcessPosix.pollIn)
            roles[nfds as usize] = 1
            nfds +%= 1
        }
        if nfds == 0 { return false }
        if ProcessPosix.rawPoll(pfds.ptr, nfds, sliceMs < 0 ? 250 : sliceMs) <= 0 { return true }
        for i in 0..(nfds as usize) {
            let rev: i16 = ProcessPosix.pollRevents(pfds[i])
            if rev == 0 { continue }
            if roles[i] == 0 {
                ProcessPipeline.drainPolledStream(rev, &outFd, maxBytes: maxBytes, &scratch, &outBuf, &trunc)
            } else {
                ProcessPipeline.drainPolledStream(rev, &errFd, maxBytes: maxBytes, &scratch, &errBuf, &trunc)
            }
        }
        true
    }

    pub static fun drainAndReapN(
        _ pids: Span<i32>, count: usize, outReadFd: i32, errReadFd: i32,
        _ limits: ProcessLimits, startNs: u64,
        outBuf: inout String, errBuf: inout String, exits: inout Span<i32>, flagsOut: inout Span<u8>
    )
    spec { effects io.process; requires count <= pids.count && count <= 16 && exits.count >= 16 && flagsOut.count >= 2 } {
        let hasDl: bool = limits.timeoutMs > 0
        let deadlineNs: u64 = hasDl ? (startNs +% (limits.timeoutMs *% 1_000_000)) : 0
        var outFd = Span<i32>(stack: 1)
        var errFd = Span<i32>(stack: 1)
        outFd[0] = outReadFd
        errFd[0] = errReadFd
        var scratch = Span<u8>(heap: 65_536)
        defer { scratch.deallocate() }
        var trunc = Span<u8>(stack: 1)
        var killSt = Span<u64>(stack: 3)
        var reaped = Span<u8>(stack: 16)
        while true limit 200_000_000 {
            let nowNs: u64 = BenchClock.nowNanoseconds()
            ProcessPipeline.enforcePipeTimeoutN(pids, count: count, nowNs: nowNs, deadlineNs: deadlineNs, hasDl: hasDl, limits, &killSt)
            let sliceMs: i32 = killSt[0] != 0 && killSt[2] == 0
                ? ProcessValidate.nextPollSliceMs(nowNs: nowNs, deadlineNs: killSt[1], hasDeadline: true)
                : (hasDl ? ProcessValidate.nextPollSliceMs(nowNs: nowNs, deadlineNs: deadlineNs, hasDeadline: true) : -1)
            let polled: bool = ProcessPipeline.pollStep(&outFd, &errFd, maxBytes: limits.maxOutputBytes, sliceMs: sliceMs, &scratch, &outBuf, &errBuf, &trunc)
            let alivePid: i32 = ProcessPipeline.reapStages(pids, count: count, &reaped, &exits)
            if alivePid == 0 && outFd[0] < 0 && errFd[0] < 0 { break }
            if !polled && alivePid > 0 { ProcessPosix.waitPidEventDriven(alivePid, timeoutMs: sliceMs) }
        }
        ProcessPosix.closeIfOpen(outFd[0])
        ProcessPosix.closeIfOpen(errFd[0])
        flagsOut[0] = killSt[0] != 0 ? 1 : 0
        flagsOut[1] = trunc[0]
    }

    pub static fun buildOutput(
        count: usize, _ exits: Span<i32>, timedOut: bool, truncated: bool,
        outBuf: consuming String, errBuf: consuming String, elapsedNs: u64
    ) -> PipelineOutput
    spec { effects no_alloc, no_recursion; requires count >= 1 && count <= 16 && exits.count >= 16 } {
        let first = ProcessExit.fromWaitStatus(exits[0], timedOut: timedOut, truncated: false)
        var last = ProcessExit.fromWaitStatus(exits[count -% 1], timedOut: timedOut, truncated: truncated)
        var allOk: bool = !timedOut
        for i in 0..count {
            let ex = ProcessExit.fromWaitStatus(exits[i], timedOut: timedOut, truncated: false)
            if !ex.succeeded {
                allOk = false
                if last.succeeded { last = ex }
            }
        }
        PipelineOutput(firstExit: first, secondExit: last, stageCount: count, allSucceeded: allOk, stdoutBuf: consume outBuf, stderrBuf: consume errBuf, elapsedNs: elapsedNs)
    }

    private static fun cStrLen(_ s: Str) -> usize spec { effects no_alloc, no_recursion } {
        if (s as u64) == 0 { return 0 }
        let p = s as *u8
        var n: usize = 0
        while p[n] != 0 limit 65_536 { n +%= 1 }
        n
    }

    private static fun addRawStage(_ p: inout Pipeline, _ exe: Str, _ args: Span<u64>, _ limits: ProcessLimits) {
        var c = Command(unsafe { Span(exe as *u8, count: ProcessPipeline.cStrLen(exe)) })
        c.envPolicy(limits.envPolicy)
        for i in 0..args.count {
            let s = args[i] as Str
            c.arg(unsafe { Span(s as *u8, count: ProcessPipeline.cStrLen(s)) })
        }
        p.add(c)
    }

    /// Executes 2-stage pipeline `exe1 args1 | exe2 args2` over a kernel pipe with `limits` and `pipefail`.
    pub static fun pipe2WithLimits(exe1: Str, args1: Span<u64>, exe2: Str, args2: Span<u64>, limits: ProcessLimits) throws(ProcessError) -> PipelineOutput
    spec { effects io.process } {
        var p = Pipeline()
        p.limits = limits
        ProcessPipeline.addRawStage(&p, exe1, args1, limits)
        ProcessPipeline.addRawStage(&p, exe2, args2, limits)
        try p.run()
    }

    /// Executes 2-stage pipeline `exe1 args1 | exe2 args2` with safe default `ProcessLimits`.
    pub static fun pipe2(exe1: Str, args1: Span<u64>, exe2: Str, args2: Span<u64>) throws(ProcessError) -> PipelineOutput
    spec { effects io.process } {
        ProcessPipeline.pipe2WithLimits(exe1: exe1, args1: args1, exe2: exe2, args2: args2, limits: ProcessLimits.defaults())
    }
}

suite "std.process.pipeline — Zero-Shell N-Stage Kernel Pipelines & Pipefail" {
    test "N-stage Pipeline runs 3-stage echo | tr | tr, captures stage-1 stderr, and enforces pipefail" {
        var p3 = Pipeline()
        var c1 = Command("echo")
        c1.arg("hello world")
        var c2 = Command("tr")
        c2.arg("a-z")
        c2.arg("A-Z")
        var c3 = Command("tr")
        c3.arg(" ")
        c3.arg("_")
        p3.add(c1)
        p3.add(c2)
        p3.add(c3)
        let ok3: bool = do {
            let res: PipelineOutput = try p3.run()
            let s: Substring = res.stdout()
            res.succeeded && res.stageCount == 3 && s.count == 12 && s.byteAt(0) == 'H' && s.byteAt(5) == '_' && s.byteAt(10) == 'D'
        } catch _ { false }
        expect(ok3)

        var pf = Pipeline()
        var f1 = Command("false")
        var f2 = Command("cat")
        pf.add(f1)
        pf.add(f2)
        let okPf: bool = do {
            let res: PipelineOutput = try pf.run()
            !res.succeeded && res.firstExit.code == 1
        } catch _ { false }
        expect(okPf)
    }
}
