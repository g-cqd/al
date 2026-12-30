/// Native Parallel Process-Per-Suite Test Runner (`BSOTA-16` Phase 2, `W107-B`: `64` jobs / `128` forwarded flags).
///
/// Powers `al test [-j N|--jobs N] [--partition slice:m/n|hash:m/n] [--strict-targets] [--filter pat] [--json] <dir|files...>`:
/// - Reuses `DriverDiscover` (`collectAlFiles`, `sortPaths`, `hasTestBlock`, `parsePartition`, `matchesPartition`)
/// - Runs a bounded `-j N` (default `4`, clamped `1..64`) process-per-suite pool via `posix_spawn` + `waitpid(-1, ...)`
/// - Quiet-pass / verbose-failure per-slot log capture (never deadlocks on large output; clean JSON under `--json`)
/// - Propagates `--strict-targets` (`AL_TEST_STRICT_TARGETS=1`) for BOTH single-file and parallel directory runs.
mod compiler.driver.al_runner

use compiler.driver.al_affected
use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_llvm_opt
use compiler.driver.al_matrix
use compiler.driver.al_paths

/// Bounded parallel process-per-suite test runner (`al test <dir>`).
pub struct DriverRunner {
    private static fun posixSym(_ sym: Str) -> Str {
        let rtld: Str = DriverPaths.rtldDefault()
        dlsym(rtld, sym)
    }

    private static fun parsePosInt(_ s: Str) -> u32 {
        let n: usize = DriverFS.strLength(s)
        if n == 0 || n > 6 { return 0 }
        let p = s as *u8
        var v: u32 = 0
        for i in 0..n {
            let c: u8 = p[i]
            if c < '0' || c > '9' { return 0 }
            v = v *% 10 +% ((c -% '0') as u32)
        }
        v
    }

    private static fun hasPrefix(_ s: Str, _ pfx: Str) -> bool {
        let n: usize = DriverFS.strLength(pfx)
        let sn: usize = DriverFS.strLength(s)
        if sn < n { return false }
        for i in 0..n { if (s as *u8)[i] != (pfx as *u8)[i] { return false } }
        true
    }

    /// Parses `-j=N` or `--jobs=N` inline flag, returning `0` if not matched.
    pub static fun parseInlineJobs(_ arg: Str) -> u32 {
        if DriverRunner.hasPrefix(arg, "-j=") {
            return DriverRunner.parsePosInt(((arg as u64) +% 3) as Str)
        }
        if DriverRunner.hasPrefix(arg, "--jobs=") {
            return DriverRunner.parsePosInt(((arg as u64) +% 7) as Str)
        }
        0
    }

    /// Returns `true` iff `arg` is `-j` or `--jobs` (value-taking parallelism flag).
    pub static fun isJobsValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "-j") || DriverFS.strEquals(arg, "--jobs")
    }

    /// Returns `true` iff `arg` is a runner-only value flag (`-j`, `--jobs`, `--partition`, or `--since`).
    pub static fun isRunnerValueFlag(_ arg: Str) -> bool {
        DriverRunner.isJobsValueFlag(arg) || DriverFS.strEquals(arg, "--partition") || DriverFS.strEquals(arg, "--since")
    }

    /// Returns `true` iff `arg` is a runner-only boolean flag (`--strict-targets`, `--emit-matrix`, `--affected`, `--classify`, or `-j=N`/`--jobs=N`).
    pub static fun isRunnerInlineFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--strict-targets") || DriverFS.strEquals(arg, "--emit-matrix")
            || DriverFS.strEquals(arg, "--affected") || DriverFS.strEquals(arg, "--classify")
            || DriverRunner.parseInlineJobs(arg) != 0
    }

    /// Sets `AL_TEST_STRICT_TARGETS=1` in the process environment if `--strict-targets` is present in `argv[2..argc)`.
    pub static fun applyStrictTargetsEnv(argc: i32, _ argv: Str) {
        let argvPtr = argv as *u64
        for i in 2..(argc as usize) {
            if DriverFS.strEquals(argvPtr[i] as Str, "--strict-targets") {
                let seFn: Str = DriverRunner.posixSym("setenv")
                if (seFn as u64) != 0 {
                    let _r: u64 = unsafe { UnsafeRawBuffer.call3(seFn, "AL_TEST_STRICT_TARGETS" as u64, "1" as u64, 1) }
                }
                return
            }
        }
    }

    private static fun isForwardedValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--filter") || DriverFS.strEquals(arg, "--timeout")
            || DriverFS.strEquals(arg, "--target") || DriverFS.strEquals(arg, "--sanitize")
            || DriverFS.strEquals(arg, "-l") || DriverFS.strEquals(arg, "-L") || DriverFS.strEquals(arg, "-framework")
    }

    private static fun isRunnerSkippedFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--auto") || DriverFS.strEquals(arg, "--json")
            || DriverFS.strEquals(arg, "--message-format=json") || DriverRunner.parseInlineJobs(arg) != 0
    }

    private static fun pushFwdFlag(val: u64, fwdFlags: inout Span<u64>, fwdCnt: inout Span<u32>) {
        let fc = fwdCnt[0] as usize
        if fc < fwdFlags.count {
            fwdFlags[fc] = val
            fwdCnt[0] +%= 1
        }
    }

    private static fun parseRunnerAffectedFlag(_ arg: Str, i: usize, nArgs: usize, cfg: inout Span<u32>) -> usize {
        if DriverFS.strEquals(arg, "--affected") { cfg[6] = 1
            cfg[2] = 1
            return 1 }
        if DriverFS.strEquals(arg, "--since") && i +% 1 < nArgs { cfg[7] = (i +% 1) as u32
            return 2 }
        if DriverFS.strEquals(arg, "--json") || DriverFS.strEquals(arg, "--message-format=json") { cfg[1] = 1
            return 1 }
        0
    }

    /// Maximum concurrent test-suite jobs (`64`).
    pub static fun maxJobsCap() -> u32 { 64 }

    /// Maximum forwarded flag tokens (`128`, enough for `64` `-l`/`-L`/`-framework` pairs).
    pub static fun maxForwardedFlags() -> usize { 128 }

    private static fun parseRunnerMetaFlag(
        _ argvPtr: *u64, i: usize, nArgs: usize, cfg: inout Span<u32>, partCfg: inout Span<u32>
    ) -> usize {
        let arg = argvPtr[i] as Str
        if DriverRunner.isJobsValueFlag(arg) && i +% 1 < nArgs {
            let jv: u32 = DriverRunner.parsePosInt(argvPtr[i +% 1] as Str)
            cfg[0] = jv == 0 ? 0 : (jv > 64 ? 64 : jv)
            cfg[2] = 1
            return 2
        }
        let inlJ: u32 = DriverRunner.parseInlineJobs(arg)
        if inlJ != 0 { cfg[0] = inlJ > 64 ? 64 : inlJ
            cfg[2] = 1
            return 1 }
        if DriverFS.strEquals(arg, "--partition") && i +% 1 < nArgs {
            if !DriverDiscover.parsePartition(argvPtr[i +% 1] as Str, &partCfg) { cfg[3] = 1 }
            cfg[2] = 1
            return 2
        }
        DriverRunner.parseRunnerAffectedFlag(arg, i: i, nArgs: nArgs, &cfg)
    }

    private static fun parseOneRunnerFlag(
        _ argvPtr: *u64, i: usize, nArgs: usize, cfg: inout Span<u32>, partCfg: inout Span<u32>,
        fwdFlags: inout Span<u64>, fwdCnt: inout Span<u32>
    ) -> usize {
        let consumed: usize = DriverRunner.parseRunnerMetaFlag(argvPtr, i: i, nArgs: nArgs, &cfg, &partCfg)
        if consumed != 0 { return consumed }
        let arg = argvPtr[i] as Str
        if DriverRunner.isForwardedValueFlag(arg) && i +% 1 < nArgs {
            DriverRunner.pushFwdFlag(argvPtr[i], &fwdFlags, &fwdCnt)
            DriverRunner.pushFwdFlag(argvPtr[i +% 1], &fwdFlags, &fwdCnt)
            return 2
        }
        if !DriverRunner.isRunnerSkippedFlag(arg) {
            DriverRunner.pushFwdFlag(argvPtr[i], &fwdFlags, &fwdCnt)
        }
        1
    }

    /// Parses runner flags into `cfg`: `[0]=jobs (1..64, default 4, 0=invalid)`, `[1]=isJson`, `[2]=explicitMulti`, `[3]=badPart`, `[4]=hasDir`, `[5]=posCount`.
    pub static fun parseRunnerArgs(
        argc: i32, _ argv: Str, cfg: inout Span<u32>, partCfg: inout Span<u32>,
        fwdFlags: inout Span<u64>, fwdCnt: inout Span<u32>
    ) {
        let argvPtr = argv as *u64
        cfg[0] = 4
        cfg[1] = 0
        cfg[2] = 0
        cfg[3] = 0
        cfg[4] = 0
        cfg[5] = 0
        fwdCnt[0] = 0
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit 1024 {
            let arg = argvPtr[i] as Str
            if (arg as *u8)[0] == '-' {
                i +%= DriverRunner.parseOneRunnerFlag(argvPtr, i: i, nArgs: nArgs, &cfg, &partCfg, &fwdFlags, &fwdCnt)
                continue
            }
            cfg[5] +%= 1
            if DriverDiscover.isDirectory(arg) { cfg[4] = 1 }
            i +%= 1
        }
    }

    /// Returns `true` iff `cfg` requests parallel suite runner execution (any directory arg, or explicit `-j`/`--partition` with `!= 1` or multi-file args).
    pub static fun shouldUseRunner(_ cfg: Span<u32>) -> bool {
        cfg[4] != 0 || cfg[2] != 0 || cfg[5] == 0
    }

    private static fun collectRunnerInputs(
        argc: i32, _ argv: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>
    ) {
        let argvPtr = argv as *u64
        var hadPos = false
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit 1024 {
            let arg = argvPtr[i] as Str
            if (DriverRunner.isRunnerValueFlag(arg) || DriverRunner.isForwardedValueFlag(arg) || DriverLlvmOpt.isCliValueFlag(arg)) && i +% 1 < nArgs {
                i +%= 2
                continue
            }
            if (arg as *u8)[0] == '-' {
                i +%= 1
                continue
            }
            hadPos = true
            DriverDiscover.collectAlFiles(arg, &pathPool, &pathOffs, &meta)
            i +%= 1
        }
        if !hadPos { DriverDiscover.collectAlFiles(".", &pathPool, &pathOffs, &meta) }
    }

    private static fun selectPartitionedTests(
        _ pathPool: Span<u8>, _ allOffs: Span<u32>, allCnt: usize, _ partCfg: Span<u32>,
        selectedOffs: inout Span<u32>
    ) -> usize {
        var readBuf = Span<u8>.allocate(count: 1_048_576)
        var testOffs = Span<u32>.allocate(count: allCnt +% 1)
        defer { readBuf.deallocate() }
        defer { testOffs.deallocate() }
        var kept: usize = 0
        for i in 0..allCnt {
            let off = allOffs[i] as usize
            let pStr: Str = pathPool[off..pathPool.count].ptr
            let nBytes: usize = DriverFS.readFileInto(pStr, &readBuf, at: 0)
            if nBytes != 0xFFFF_FFFF && DriverDiscover.hasTestBlock(readBuf[0..nBytes]) {
                testOffs[kept] = allOffs[i]
                kept +%= 1
            }
        }
        var outN: usize = 0
        for i in 0..kept {
            let off = testOffs[i] as usize
            let pStr: Str = pathPool[off..pathPool.count].ptr
            let pSlice: Span<u8> = pathPool[off..(off +% DriverFS.strLength(pStr))]
            if DriverDiscover.matchesPartition(idx: i, total: kept, pSlice, partCfg) {
                selectedOffs[outN] = testOffs[i]
                outN +%= 1
            }
        }
        outN
    }

    private static fun appendU32Ascii(val: u32, out: inout Span<u8>, at pos0: usize) -> usize {
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            digits[0] = '0'
            n = 1
        } else {
            while v > 0 && n < 24 limit 24 {
                digits[n] = ('0' +% ((v % 10) as u8)) as u8
                v = v / 10
                n +%= 1
            }
        }
        var pos: usize = pos0
        for k in 0..n {
            if pos +% 1 < out.count {
                out[pos] = digits[n -% 1 -% k]
                pos +%= 1
            }
        }
        out[pos] = 0
        pos
    }

    private static fun formatSlotLogPath(parentPid: u32, slot: usize, out: inout Span<u8>) {
        var p: usize = DriverFS.copyStr("/tmp/al_tr_", &out, at: 0)
        if p > 0 && out[p -% 1] == 0 { p -%= 1 }
        p = DriverRunner.appendU32Ascii(parentPid, &out, at: p)
        if p +% 1 < out.count { out[p] = '_'
            p +%= 1 }
        p = DriverRunner.appendU32Ascii(slot as u32, &out, at: p)
        let _e: usize = DriverFS.copyStr(".log", &out, at: p)
    }

    private static fun setupSpawnLogActs(_ logPath: Str, acts: inout Span<u8>) -> bool {
        let initFn: Str = DriverRunner.posixSym("posix_spawn_file_actions_init")
        let openFn: Str = DriverRunner.posixSym("posix_spawn_file_actions_addopen")
        let dupFn: Str = DriverRunner.posixSym("posix_spawn_file_actions_adddup2")
        if (initFn as u64) == 0 || (openFn as u64) == 0 || (dupFn as u64) == 0 { return false }
        if unsafe { UnsafeRawBuffer.call1(initFn, acts.rawPtr as u64) } != 0 { return false }
        let oflags: u64 = Target.os == .linux ? 0x0241 : 0x0601
        let _o: u64 = unsafe { UnsafeRawBuffer.call5(openFn, acts.rawPtr as u64, 1, logPath as u64, oflags, 384) }
        let _d: u64 = unsafe { UnsafeRawBuffer.call3(dupFn, acts.rawPtr as u64, 1, 2) }
        true
    }

    private static fun spawnSuiteInSlot(
        _ selfBin: Str, _ suitePath: Str, _ fwdFlags: Span<u64>, fwdCnt: usize, _ logPath: Str
    ) -> i32 {
        var cArgv = Span<u64>(stack: 160)
        cArgv[0] = selfBin as u64
        cArgv[1] = "test" as u64
        cArgv[2] = "--auto" as u64
        var idx: usize = 3
        for k in 0..fwdCnt {
            if idx +% 2 < cArgv.count {
                cArgv[idx] = fwdFlags[k]
                idx +%= 1
            }
        }
        cArgv[idx] = suitePath as u64
        cArgv[idx +% 1] = 0

        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        let envp: Str = (hostEnv as u64) != 0 ? hostEnv : emptyEnv.ptr

        var acts = Span<u8>(stack: 128)
        let hasActs: bool = DriverRunner.setupSpawnLogActs(logPath, &acts)
        var pidBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        let spawnRc: i32 = posix_spawn(pidBuf.ptr, selfBin, hasActs ? acts.ptr : nullPtr, nullPtr, cArgv.ptr, envp)
        if hasActs {
            let destFn: Str = DriverRunner.posixSym("posix_spawn_file_actions_destroy")
            if (destFn as u64) != 0 { let _de: u64 = unsafe { UnsafeRawBuffer.call1(destFn, acts.rawPtr as u64) } }
        }
        spawnRc == 0 ? (pidBuf[0] as i32) : -1
    }

    private static fun printFailureLog(_ suitePath: Str, rc: i32, _ logPath: Str) {
        DriverFS.printStr("[FAIL] ")
        DriverFS.printStr(suitePath)
        DriverFS.printStr(" (exit ")
        DriverFS.printU32(rc as u32)
        DriverFS.printStr(")\n")
        var buf = Span<u8>.allocate(count: 65_536)
        let n: usize = DriverFS.readFileInto(logPath, &buf, at: 0)
        if n != 0xFFFF_FFFF && n > 0 {
            let cap: usize = n < 65_535 ? n : 65_535
            buf[cap] = 0
            DriverFS.printStr(buf.ptr)
        }
        buf.deallocate()
    }

    private static fun findFreeSlot(_ slotPids: Span<i32>, maxJobs: usize) -> usize {
        for s in 0..maxJobs { if slotPids[s] == 0 { return s } }
        maxJobs
    }

    private static fun reapOneChild(
        _ pathPool: Span<u8>, _ selectedOffs: Span<u32>, parentPid: u32, maxJobs: usize, isJson: bool,
        slotPids: inout Span<i32>, slotIdx: inout Span<u32>, counts: inout Span<u32>
    ) {
        var statusBuf = Span<u32>(stack: 2)
        let donePid: i32 = waitpid(-1, statusBuf.ptr, 0)
        if donePid <= 0 { return }
        let rc: i32 = (statusBuf[0] & 0x7F) != 0 ? 128 : (((statusBuf[0] >> 8) & 0xFF) as i32)
        var logBuf = Span<u8>(stack: 256)
        for s in 0..maxJobs {
            if slotPids[s] == donePid {
                let sIdx = slotIdx[s] as usize
                let pStr: Str = pathPool[(selectedOffs[sIdx] as usize)..pathPool.count].ptr
                DriverRunner.formatSlotLogPath(parentPid: parentPid, slot: s, &logBuf)
                if rc == 0 { counts[0] +%= 1 }
                else {
                    counts[1] +%= 1
                    if !isJson { DriverRunner.printFailureLog(pStr, rc: rc, logBuf.ptr) }
                }
                let _u: i32 = unlink(logBuf.ptr)
                slotPids[s] = 0
                if counts[2] > 0 { counts[2] -%= 1 }
                return
            }
        }
    }

    private static fun printRunnerSummary(t0: u64, passed: u32, failed: u32, total: u32, isJson: bool) {
        if isJson {
            DriverFS.printStr("{\"passed\":")
            DriverFS.printU32(passed)
            DriverFS.printStr(",\"failed\":")
            DriverFS.printU32(failed)
            DriverFS.printStr(",\"total\":")
            DriverFS.printU32(total)
            DriverFS.printStr("}\n")
            return
        }
        DriverFS.printStr("al test: ")
        DriverFS.printU32(passed)
        DriverFS.printStr("/")
        DriverFS.printU32(total)
        DriverFS.printStr(" suites passed, ")
        DriverFS.printU32(failed)
        DriverFS.printStr(" failed (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    private static fun executePool(
        _ selfBin: Str, _ pathPool: Span<u8>, _ selectedOffs: Span<u32>, total: usize,
        _ fwdFlags: Span<u64>, fwdCnt: usize, maxJobs: usize, isJson: bool
    ) -> i32 {
        let t0: u64 = DriverFS.nowNs()
        let gpFn: Str = DriverRunner.posixSym("getpid")
        let parentPid: u32 = (gpFn as u64) != 0 ? (unsafe { UnsafeRawBuffer.call0(gpFn) } as u32) : 1
        var slotPids = Span<i32>(stack: 64)
        var slotIdx = Span<u32>(stack: 64)
        var counts = Span<u32>(stack: 3)
        var logBuf = Span<u8>(stack: 256)
        var next: usize = 0
        while next < total || counts[2] > 0 limit 65_536 {
            while next < total && (counts[2] as usize) < maxJobs limit 64 {
                let s: usize = DriverRunner.findFreeSlot(slotPids, maxJobs: maxJobs)
                if s >= maxJobs { break }
                let pStr: Str = pathPool[(selectedOffs[next] as usize)..pathPool.count].ptr
                DriverRunner.formatSlotLogPath(parentPid: parentPid, slot: s, &logBuf)
                let pid: i32 = DriverRunner.spawnSuiteInSlot(selfBin, pStr, fwdFlags, fwdCnt: fwdCnt, logBuf.ptr)
                if pid > 0 {
                    slotPids[s] = pid
                    slotIdx[s] = next as u32
                    counts[2] +%= 1
                } else {
                    counts[1] +%= 1
                    if !isJson { DriverRunner.printFailureLog(pStr, rc: 127, logBuf.ptr) }
                }
                next +%= 1
            }
            if counts[2] > 0 {
                DriverRunner.reapOneChild(pathPool, selectedOffs, parentPid: parentPid, maxJobs: maxJobs, isJson: isJson, &slotPids, &slotIdx, &counts)
            }
        }
        DriverRunner.printRunnerSummary(t0: t0, passed: counts[0], failed: counts[1], total: total as u32, isJson: isJson)
        counts[1] == 0 ? 0 : 4
    }

    /// Runs `al test [--emit-matrix] [--target csv|group] [-j N] [--partition ...] [--strict-targets] [--json] <dir|files...>`, returning `-1` for single-file default runs.
    pub static fun tryRunParallelSuites(_ selfBin: Str, argc: i32, _ argv: Str) -> i32 {
        let emRc: i32 = DriverMatrix.tryRunEmitMatrix(argc: argc, argv)
        if emRc >= 0 { return emRc }
        let fanRc: i32 = DriverMatrix.tryRunMultiTargetFanOut(selfBin, argc: argc, argv)
        if fanRc >= 0 { return fanRc }
        var cfg = Span<u32>(stack: 8)
        var partCfg = Span<u32>(stack: 4)
        var fwdFlags = Span<u64>(stack: 128)
        var fwdCnt = Span<u32>(stack: 1)
        DriverRunner.parseRunnerArgs(argc: argc, argv, &cfg, &partCfg, &fwdFlags, &fwdCnt)
        if !DriverRunner.shouldUseRunner(cfg) { return -1 }
        if cfg[0] == 0 {
            DriverFS.printStr("al test: invalid -j/--jobs count (expected positive integer)\n")
            return 2
        }
        if cfg[3] != 0 {
            DriverFS.printStr("al test: invalid --partition spec (expected slice:m/n or hash:m/n)\n")
            return 2
        }
        var pathPool = Span<u8>.allocate(count: 2_097_152)
        var allOffs = Span<u32>.allocate(count: 16_384)
        var selectedOffs = Span<u32>.allocate(count: 16_384)
        defer { pathPool.deallocate() }
        defer { allOffs.deallocate() }
        defer { selectedOffs.deallocate() }
        var meta = Span<u32>(stack: 2)
        DriverRunner.collectRunnerInputs(argc: argc, argv, &pathPool, &allOffs, &meta)
        let allCnt = meta[0] as usize
        DriverDiscover.sortPaths(pathPool, &allOffs, count: allCnt)
        var candCnt: usize = allCnt
        if cfg[6] != 0 {
            let sinceRef: Str = cfg[7] != 0 ? ((argv as *u64)[cfg[7] as usize] as Str) : "HEAD~1"
            candCnt = DriverAffected.filterAffectedOffs(pathPool, allOffs, allCnt: allCnt, sinceRef, &selectedOffs)
            for k in 0..candCnt { allOffs[k] = selectedOffs[k] }
        }
        let total: usize = DriverRunner.selectPartitionedTests(pathPool, allOffs, allCnt: candCnt, partCfg, &selectedOffs)
        DriverRunner.executePool(selfBin, pathPool, selectedOffs, total: total, fwdFlags, fwdCnt: fwdCnt[0] as usize, maxJobs: cfg[0] as usize, isJson: cfg[1] != 0)
    }
}

test "DriverRunner parses -j/--jobs, --strict-targets, and inline runner flags cleanly" {
    expect(DriverRunner.isJobsValueFlag("-j") && DriverRunner.isJobsValueFlag("--jobs") && !DriverRunner.isJobsValueFlag("--json"))
    expect(DriverRunner.parseInlineJobs("-j=8") == 8 && DriverRunner.parseInlineJobs("--jobs=12") == 12)
    expect(DriverRunner.parseInlineJobs("-j=0") == 0 && DriverRunner.parseInlineJobs("--jobs=abc") == 0)
    expect(DriverRunner.isRunnerInlineFlag("--strict-targets") && DriverRunner.isRunnerInlineFlag("-j=4"))
    var cfg = Span<u32>(stack: 8)
    cfg[4] = 0
    cfg[2] = 0
    cfg[5] = 1
    expect(!DriverRunner.shouldUseRunner(cfg))
    cfg[4] = 1
    expect(DriverRunner.shouldUseRunner(cfg))
}
