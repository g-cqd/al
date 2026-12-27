/// Self-Hosted C11-Seed-Safe OS Sandbox Driver (`compile-strict`, `test-jit`, `test-loopback`).
///
/// Implements BSOTA-8 Rev 2 (`SH-C13..SH-C17`) directly inside `compiler/driver/` with ZERO `al.std.*`
/// imports (`W0207` safe), ZERO `pub static let`, ZERO `Span = [...]` literals, and 100% ISO C11 parity:
/// - **macOS:** Dynamic `dlsym(RTLD_DEFAULT, "sandbox_init_with_parameters")` + `-D P0..Pn` parameter
///   interning (zero user paths inline in SBPL!), narrowed `mach-lookup` (explicitly blocking
///   `mDNSResponder`, `SecurityServer`, `securityd.xpc`, `pasteboard.1`, `nsurlsessiond`),
///   `(deny network*)` or loopback-only, and nested-sandbox invariant check (`SH-C13 #3`).
/// - **Linux:** Dynamic `dlsym(RTLD_DEFAULT, "syscall")` Landlock LSM ABI v1..v5 (`444`/`445`/`446`)
///   + `PR_SET_NO_NEW_PRIVS` + classic `seccomp-bpf` (`aarch64` & `x86_64`) blocking `socket`/`connect`/`ptrace`.
mod compiler.driver.al_sandbox

use compiler.driver.al_fs
use compiler.driver.al_paths

extern "C" {
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun getenv(_ name: Str) -> Str
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
}

/// C11-seed-safe OS sandbox flag parser, SBPL/Landlock compiler & in-process enforcer.
pub struct DriverSandbox {
    pub static fun modeOff() -> u32 { 0 }
    pub static fun modeAuto() -> u32 { 1 }
    pub static fun modeStrict() -> u32 { 2 }
    pub static fun exitStrictFail() -> i32 { 25 }

    private static fun parseModeWord(_ val: Str, sbCfg: inout Span<u32>) -> bool {
        if DriverFS.strEquals(val, "off") { sbCfg[0] = 0
            return true }
        if DriverFS.strEquals(val, "auto") { sbCfg[0] = 1
            return true }
        if DriverFS.strEquals(val, "strict") { sbCfg[0] = 2
            return true }
        if DriverFS.strEquals(val, "loopback") { sbCfg[0] = 2
            sbCfg[1] = 1
            return true }
        false
    }

    private static fun hasSandboxEqPrefix(_ arg: Str) -> bool {
        let p = arg as *u8
        p[0] == 45 && p[1] == 45 && p[2] == 115 && p[3] == 97 && p[4] == 110
            && p[5] == 100 && p[6] == 98 && p[7] == 111 && p[8] == 120 && p[9] == 61
    }

    private static fun tryEqFlag(_ arg: Str, sbCfg: inout Span<u32>) -> u32 {
        if DriverFS.strEquals(arg, "--sandbox=off") { sbCfg[0] = 0
            return 1 }
        if DriverFS.strEquals(arg, "--sandbox=auto") { sbCfg[0] = 1
            return 1 }
        if DriverFS.strEquals(arg, "--sandbox=strict") { sbCfg[0] = 2
            return 1 }
        if DriverFS.strEquals(arg, "--sandbox=loopback") {
            sbCfg[0] = 2
            sbCfg[1] = 1
            return 1
        }
        if DriverFS.strEquals(arg, "--sandbox-net=loopback") {
            if sbCfg[0] == 0 { sbCfg[0] = 2 }
            sbCfg[1] = 1
            return 1
        }
        if DriverFS.strEquals(arg, "--sandbox-net=none") { sbCfg[1] = 0
            return 1 }
        if DriverSandbox.hasSandboxEqPrefix(arg) { sbCfg[2] = 1
            return 1 }
        0
    }

    private static fun isSandboxStopArg(_ arg: Str) -> bool {
        if DriverFS.strEquals(arg, "--") || DriverFS.strEquals(arg, "-") { return true }
        let n: usize = DriverFS.strLength(arg)
        n >= 4 && (arg as *u8)[n -% 3] == '.' && (arg as *u8)[n -% 2] == 'a' && (arg as *u8)[n -% 1] == 'l'
    }

    private static fun copyRemainingArgs(nArgs: usize, startIdx: usize, _ argv: Str, cleanArgv: inout Span<u64>, outStart: usize) -> usize {
        var i: usize = startIdx
        var outIdx: usize = outStart
        while i < nArgs && outIdx < cleanArgv.count limit nArgs +% 1 {
            cleanArgv[outIdx] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64
            outIdx +%= 1
            i +%= 1
        }
        if outIdx < cleanArgv.count { cleanArgv[outIdx] = 0 }
        outIdx
    }

    private static fun tryStepSandboxArg(i: usize, nArgs: usize, _ argv: Str, _ arg: Str, sbCfg: inout Span<u32>) -> usize {
        if DriverSandbox.tryEqFlag(arg, &sbCfg) != 0 { return 1 }
        if !DriverFS.strEquals(arg, "--sandbox") { return 0 }
        if i +% 1 < nArgs {
            if !DriverSandbox.parseModeWord(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }, &sbCfg) { sbCfg[2] = 1 }
            return 2
        }
        sbCfg[2] = 1
        1
    }

    /// Strips `--sandbox*` flags from `argv[0..argc)` into `cleanArgv`, stopping at `--`, `-`, or the first
    /// `.al` script path so trailing user/script arguments can NEVER override an earlier `--sandbox=strict` (`F-01`).
    pub static fun stripSandboxArgs(argc: i32, _ argv: Str, cleanArgv: inout Span<u64>, sbCfg: inout Span<u32>) -> i32 {
        sbCfg[0] = 0
        sbCfg[1] = 0
        sbCfg[2] = 0
        let nArgs = argc as usize
        var outIdx: usize = 0
        var i: usize = 0
        var afterEval = false
        while i < nArgs limit nArgs +% 1 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if i >= 1 && !afterEval {
                if DriverSandbox.isSandboxStopArg(arg) { return DriverSandbox.copyRemainingArgs(nArgs: nArgs, startIdx: i, argv, &cleanArgv, outStart: outIdx) as i32 }
                let step: usize = DriverSandbox.tryStepSandboxArg(i: i, nArgs: nArgs, argv, arg, &sbCfg)
                if step != 0 { i +%= step
                    continue }
                if DriverFS.strEquals(arg, "-e") { afterEval = true }
            }
            if outIdx < cleanArgv.count { cleanArgv[outIdx] = arg as u64
                outIdx +%= 1 }
            i +%= 1
        }
        if outIdx < cleanArgv.count { cleanArgv[outIdx] = 0 }
        outIdx as i32
    }

    private static fun putStr(out: inout Span<u8>, at pos: usize, _ text: Str) -> usize {
        let n: usize = DriverFS.strLength(text)
        if pos > out.count || n > out.count -% pos { return out.count +% 1 }
        for i in 0..n { out[pos +% i] = (text as *u8)[i] }
        pos +% n
    }
    private static fun putDec(out: inout Span<u8>, at pos: usize, _ val: usize) -> usize {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: usize = val
        if v == 0 { tmp[0] = 48
            n = 1 }
        else { for _ in 0..12 { if v == 0 { break }
            tmp[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1 } }
        if pos > out.count || n > out.count -% pos { return out.count +% 1 }
        for i in 0..n { out[pos +% i] = tmp[n -% 1 -% i] }
        pos +% n
    }
    private static fun isSafePath(_ buf: Span<u8>, len: usize) -> bool {
        if len == 0 || len > buf.count || buf[0] != 47 { return false }
        for i in 0..len { let b: u8 = buf[i]
            if b < 32 || b == 127 { return false } }
        true
    }
    private static fun copyDirname(_ raw: Str, out: inout Span<u8>) -> usize {
        let n: usize = DriverFS.strLength(raw)
        var lastSlash: usize = 0xFFFF_FFFF
        for i in 0..n { if (raw as *u8)[i] == 47 { lastSlash = i } }
        if lastSlash == 0xFFFF_FFFF { out[0] = 46
            out[1] = 0
            return 1 }
        let dLen: usize = lastSlash == 0 ? 1 : lastSlash
        if dLen +% 1 >= out.count { return 0 }
        for i in 0..dLen { out[i] = (raw as *u8)[i] }
        out[dLen] = 0
        dLen
    }

    /// Resolves `rawPath` (or its parent directory if `wantDir`) via libc `realpath`, storing NUL-terminated path into `pool`.
    private static fun internPath(
        _ rawPath: Str, wantDir: bool, rwFlag: u32,
        pool: inout Span<u8>, poolPos: inout Span<usize>,
        pOffs: inout Span<u32>, pModes: inout Span<u32>, pCnt: inout Span<usize>
    ) {
        if (rawPath as u64) == 0 || (rawPath as *u8)[0] == 0 || pCnt[0] >= pOffs.count { return }
        var dirBuf = Span<u8>(stack: 4096)
        var target: Str = rawPath
        if wantDir {
            if DriverSandbox.copyDirname(rawPath, &dirBuf) == 0 { return }
            target = dirBuf.ptr
        }
        var resolved = Span<u8>(stack: 4096)
        let rpFn: Str = dlsym(DriverPaths.rtldDefault(), "realpath")
        if (rpFn as u64) == 0 { return }
        let res: u64 = unsafe { UnsafeRawBuffer.call2(rpFn, target as u64, resolved.ptr as u64) }
        if res == 0 { return }
        let rLen: usize = DriverFS.strLength(resolved.ptr)
        if !DriverSandbox.isSafePath(resolved, len: rLen) { return }
        let off: usize = poolPos[0]
        if off > pool.count || rLen +% 1 > pool.count -% off { return }
        for i in 0..rLen { pool[off +% i] = resolved[i] }
        pool[off +% rLen] = 0
        let idx: usize = pCnt[0]
        pOffs[idx] = off as u32
        pModes[idx] = rwFlag
        poolPos[0] = off +% rLen +% 1
        pCnt[0] = idx +% 1
    }

    /// Emits canonical macOS Seatbelt SBPL into `sbplOut[0..len]` using `-D P0..Pn` parameters (zero inline paths!).
    pub static fun compileSbpl(
        allowJit: bool, allowLoopback: bool, _ pModes: Span<u32>, pCount: usize, sbplOut: inout Span<u8>
    ) -> usize {
        var p: usize = DriverSandbox.putStr(&sbplOut, at: 0, "(version 1)\n(deny default)\n(import \"dyld-support.sb\")\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow sysctl-read process-fork signal file-read-metadata ipc-posix-shm ipc-posix-sem)\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* (literal \"/dev/null\" \"/dev/urandom\" \"/dev/random\" \"/dev/dtracehelper\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-write* (literal \"/dev/null\" \"/dev/dtracehelper\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* file-map-executable process-exec (subpath \"/System\" \"/Library/Apple\" \"/Library/Developer\" \"/Applications/Xcode.app\" \"/opt/homebrew\" \"/usr/lib\" \"/usr/bin\" \"/usr/share\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* file-map-executable process-exec (regex #\"^/Applications/Xcode[^/]*\\.app(/|$)\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* (subpath \"/private/var/db/timezone\" \"/private/var/select\" \"/Library/Preferences\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* (regex #\"^/private/var/folders/[^/]+/[^/]+/C/com\\.apple\\.DeveloperTools(/|$)\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow file-read* file-write* (regex #\"^/private/var/folders/[^/]+/[^/]+/T/xcrun_db[^/]*$\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(deny mach-lookup (global-name \"com.apple.mDNSResponder\" \"com.apple.SecurityServer\" \"com.apple.securityd.xpc\" \"com.apple.pasteboard.1\" \"com.apple.nsurlsessiond\"))\n")
        p = DriverSandbox.putStr(&sbplOut, at: p, "(allow mach-lookup (global-name \"com.apple.system.logger\" \"com.apple.bsd.dirhelper\"))\n")
        if allowJit {
            p = DriverSandbox.putStr(&sbplOut, at: p, "(allow dynamic-code-generation)\n")
        }
        if allowLoopback {
            p = DriverSandbox.putStr(&sbplOut, at: p, "(allow network* (local ip \"localhost:*\") (remote ip \"localhost:*\"))\n")
        } else {
            p = DriverSandbox.putStr(&sbplOut, at: p, "(deny network*)\n")
        }
        for i in 0..pCount {
            let opStr: Str = pModes[i] != 0
                ? "(allow file-read* file-write* (subpath (param \"P"
                : "(allow file-read* file-map-executable (subpath (param \"P"
            p = DriverSandbox.putStr(&sbplOut, at: p, opStr)
            p = DriverSandbox.putDec(&sbplOut, at: p, i)
            p = DriverSandbox.putStr(&sbplOut, at: p, "\")))\n")
            if p >= sbplOut.count { return 0 }
        }
        if p >= sbplOut.count { return 0 }
        sbplOut[p] = 0
        p
    }

    /// Creates a unique owner-only (`0700`) per-invocation temp directory and pins `TMPDIR` to it
    /// so strict sandboxes NEVER grant blanket write access to `/tmp` or shared `$TMPDIR`.
    private static fun prepareIsolatedTmpDir(outBuf: inout Span<u8>) -> bool {
        let rtld: Str = DriverPaths.rtldDefault()
        let mkdirFn: Str = dlsym(rtld, "mkdir")
        let setenvFn: Str = dlsym(rtld, "setenv")
        if (mkdirFn as u64) == 0 || (setenvFn as u64) == 0 { return false }
        let envTmp: Str = getenv("TMPDIR")
        let base: Str = ((envTmp as u64) != 0 && (envTmp as *u8)[0] == 47) ? envTmp : "/tmp"
        var bLen: usize = DriverFS.strLength(base)
        while bLen > 1 && (base as *u8)[bLen -% 1] == 47 limit 64 { bLen -%= 1 }
        if bLen +% 48 >= outBuf.count { return false }
        for i in 0..bLen { outBuf[i] = (base as *u8)[i] }
        var pos: usize = DriverSandbox.putStr(&outBuf, at: bLen, "/al_sb_")
        let pidFn: Str = dlsym(rtld, "getpid")
        let pid: u64 = (pidFn as u64) != 0 ? unsafe { UnsafeRawBuffer.call0(pidFn) } : 0
        pos = DriverSandbox.putDec(&outBuf, at: pos, (pid & 0xFFFF_FFFF) as usize)
        pos = DriverSandbox.putStr(&outBuf, at: pos, "_")
        let clkFn: Str = dlsym(rtld, "clock_gettime")
        var ts = Span<u64>(stack: 2)
        if (clkFn as u64) != 0 { let _c: u64 = unsafe { UnsafeRawBuffer.call2(clkFn, 6, ts.rawPtr as u64) } }
        pos = DriverSandbox.putDec(&outBuf, at: pos, ((ts[1] ^ (ts[0] << 7)) & 0x0FFF_FFFF) as usize)
        if pos >= outBuf.count { return false }
        outBuf[pos] = 0
        let _mk: u64 = unsafe { UnsafeRawBuffer.call2(mkdirFn, outBuf.ptr as u64, 448) }
        let _se: u64 = unsafe { UnsafeRawBuffer.call3(setenvFn, "TMPDIR" as u64, outBuf.ptr as u64, 1) }
        true
    }

    private static fun putBpfInsn(buf: inout Span<u8>, at idx: usize, code: u16, jt: u8, jf: u8, k: u32) {
        let b: usize = idx *% 8
        buf[b] = (code & 0xFF) as u8
        buf[b +% 1] = ((code >> 8) & 0xFF) as u8
        buf[b +% 2] = jt
        buf[b +% 3] = jf
        buf[b +% 4] = (k & 0xFF) as u8
        buf[b +% 5] = ((k >> 8) & 0xFF) as u8
        buf[b +% 6] = ((k >> 16) & 0xFF) as u8
        buf[b +% 7] = ((k >> 24) & 0xFF) as u8
    }

    private static fun fillSeccompFilter(isArm: bool, allowLoopback: bool, bpf: inout Span<u8>) -> usize {
        let denyCnt: usize = allowLoopback ? 3 : 5
        let archK: u32 = isArm ? 0xC000_00B7 : 0xC000_003E
        let p0: u32 = isArm ? 117 : 101
        let p1: u32 = isArm ? 40 : 165
        let p2: u32 = isArm ? 280 : 321
        DriverSandbox.putBpfInsn(&bpf, at: 0, code: 0x20, jt: 0, jf: 0, k: 4)
        DriverSandbox.putBpfInsn(&bpf, at: 1, code: 0x15, jt: 1, jf: 0, k: archK)
        DriverSandbox.putBpfInsn(&bpf, at: 2, code: 0x06, jt: 0, jf: 0, k: 0x8000_0000)
        DriverSandbox.putBpfInsn(&bpf, at: 3, code: 0x20, jt: 0, jf: 0, k: 0)
        DriverSandbox.putBpfInsn(&bpf, at: 4, code: 0x15, jt: denyCnt as u8, jf: 0, k: p0)
        DriverSandbox.putBpfInsn(&bpf, at: 5, code: 0x15, jt: (denyCnt -% 1) as u8, jf: 0, k: p1)
        DriverSandbox.putBpfInsn(&bpf, at: 6, code: 0x15, jt: (denyCnt -% 2) as u8, jf: 0, k: p2)
        if !allowLoopback {
            DriverSandbox.putBpfInsn(&bpf, at: 7, code: 0x15, jt: 2, jf: 0, k: isArm ? 198 : 41)
            DriverSandbox.putBpfInsn(&bpf, at: 8, code: 0x15, jt: 1, jf: 0, k: isArm ? 203 : 42)
        }
        DriverSandbox.putBpfInsn(&bpf, at: 4 +% denyCnt, code: 0x06, jt: 0, jf: 0, k: 0x7FFF_0000)
        DriverSandbox.putBpfInsn(&bpf, at: 5 +% denyCnt, code: 0x06, jt: 0, jf: 0, k: 0x0005_0001)
        6 +% denyCnt
    }

    /// Installs classic Linux `seccomp-bpf` (`PR_SET_SECCOMP` `SECCOMP_MODE_FILTER`) blocking `ptrace`/`mount`/`bpf`
    /// plus `socket`/`connect` when `!allowLoopback` (protecting Linux kernels `< 6.7` / Landlock ABI `< 4`, `F-02`).
    private static fun installLinuxSeccomp(_ sysFn: Str, allowLoopback: bool) -> bool {
        let isArm: bool = Target.arch == .arm64
        var bpf = Span<u8>(stack: 128)
        let nInsns: usize = DriverSandbox.fillSeccompFilter(isArm: isArm, allowLoopback: allowLoopback, &bpf)
        var prog = Span<u64>(stack: 2)
        prog[0] = nInsns as u64
        prog[1] = bpf.rawPtr as u64
        (unsafe { UnsafeRawBuffer.call6(sysFn, isArm ? 167 : 157, 22, 2, prog.rawPtr as u64, 0, 0) } as i64) == 0
    }
    /// Removes `path` if empty (`F-13`).
    pub static fun cleanupIsolatedTmpDir(_ path: Str) {
        if (path as u64) == 0 || (path as *u8)[0] == 0 { return }
        let rmdirFn: Str = dlsym(DriverPaths.rtldDefault(), "rmdir")
        if (rmdirFn as u64) != 0 { let _r: u64 = unsafe { UnsafeRawBuffer.call1(rmdirFn, path as u64) } }
    }

    private static fun collectParams(
        outPath: Str, cacheDir: Str, firstFile: Str,
        pool: inout Span<u8>, pOffs: inout Span<u32>, pModes: inout Span<u32>
    ) -> usize {
        var poolPos = Span<usize>(stack: 1)
        var pCnt = Span<usize>(stack: 1)
        poolPos[0] = 0
        pCnt[0] = 0
        var cwdBuf = Span<u8>(stack: 4096)
        let cwdFn: Str = dlsym(DriverPaths.rtldDefault(), "getcwd")
        if (cwdFn as u64) != 0 && unsafe { UnsafeRawBuffer.call2(cwdFn, cwdBuf.ptr as u64, 4096) } != 0 {
            DriverSandbox.internPath(cwdBuf.ptr, wantDir: false, rwFlag: 0, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        }
        let stdEnv: Str = getenv("AL_STD_DIR")
        if (stdEnv as u64) != 0 {
            DriverSandbox.internPath(stdEnv, wantDir: false, rwFlag: 0, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        }
        var sbTmp = Span<u8>(stack: 4096)
        if DriverSandbox.prepareIsolatedTmpDir(&sbTmp) {
            DriverSandbox.internPath(sbTmp.ptr, wantDir: false, rwFlag: 1, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        }
        DriverSandbox.internPath(outPath, wantDir: true, rwFlag: 1, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        DriverSandbox.internPath(cacheDir, wantDir: false, rwFlag: 1, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        DriverSandbox.internPath(firstFile, wantDir: true, rwFlag: 0, &pool, &poolPos, &pOffs, &pModes, &pCnt)
        pCnt[0]
    }

    private static fun checkAlreadySandboxed(_ rtld: Str, sbMode: u32) -> i32 {
        let chkFn: Str = dlsym(rtld, "sandbox_check")
        let pidFn: Str = dlsym(rtld, "getpid")
        if (chkFn as u64) == 0 || (pidFn as u64) == 0 { return -1 }
        let pid: u64 = unsafe { UnsafeRawBuffer.call0(pidFn) }
        if unsafe { UnsafeRawBuffer.call3(chkFn, pid, 0, 0) } == 0 { return -1 }
        if sbMode == 1 { return 0 }
        let probeFd: i32 = open("/private/etc/hosts", 0, 0)
        if (probeFd as u32) < 0x8000_0000 {
            let _c: i32 = close(probeFd)
            return DriverSandbox.exitStrictFail()
        }
        0
    }

    private static fun applyMacOS(
        sbMode: u32, allowJit: bool, allowLoopback: bool, outPath: Str, cacheDir: Str, firstFile: Str
    ) -> i32 {
        let rtld: Str = DriverPaths.rtldDefault()
        let nested: i32 = DriverSandbox.checkAlreadySandboxed(rtld, sbMode: sbMode)
        if nested >= 0 { return nested }
        let initFn: Str = dlsym(rtld, "sandbox_init_with_parameters")
        if (initFn as u64) == 0 { return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        var pool = Span<u8>(stack: 16_384)
        var pOffs = Span<u32>(stack: 16)
        var pModes = Span<u32>(stack: 16)
        let pCount: usize = DriverSandbox.collectParams(outPath, cacheDir, firstFile, &pool, &pOffs, &pModes)
        var sbpl = Span<u8>(stack: 8_192)
        if DriverSandbox.compileSbpl(allowJit: allowJit, allowLoopback: allowLoopback, pModes, pCount: pCount, &sbpl) == 0 { return DriverSandbox.exitStrictFail() }
        var keyPool = Span<u8>(stack: 128)
        var paramPtrs = Span<u64>(stack: 34)
        var kp: usize = 0
        for i in 0..pCount {
            let ks: usize = kp
            keyPool[kp] = 80
            kp = DriverSandbox.putDec(&keyPool, at: kp +% 1, i)
            keyPool[kp] = 0
            kp +%= 1
            paramPtrs[i *% 2] = (keyPool.ptr as u64) +% (ks as u64)
            paramPtrs[i *% 2 +% 1] = (pool.ptr as u64) +% (pOffs[i] as u64)
        }
        paramPtrs[pCount *% 2] = 0
        var errOut = Span<u64>(stack: 1)
        errOut[0] = 0
        let rc: u64 = unsafe { UnsafeRawBuffer.call4(initFn, sbpl.ptr as u64, 0, paramPtrs.ptr as u64, errOut.ptr as u64) }
        if errOut[0] != 0 {
            let freeFn: Str = dlsym(rtld, "sandbox_free_error")
            if (freeFn as u64) != 0 { let _f: u64 = unsafe { UnsafeRawBuffer.call1(freeFn, errOut[0]) } }
        }
        rc == 0 ? 0 : (sbMode == 2 ? DriverSandbox.exitStrictFail() : 0)
    }

    private static fun addLinuxOnePath(_ sysFn: Str, rsFd: i64, fsMask: u64, _ pStr: Str, access: u64, isDir: bool) {
        let fd: i32 = open(pStr, 0x0028_0000, 0)
        if (fd as u32) >= 0x8000_0000 { return }
        var pbAttr = Span<u64>(stack: 2)
        pbAttr[0] = access & fsMask
        pbAttr[1] = (fd as u32) as u64
        let rc = unsafe { UnsafeRawBuffer.call6(sysFn, 445, rsFd as u64, 1, pbAttr.ptr as u64, 0, 0) } as i64
        if rc < 0 && isDir {
            pbAttr[0] = ((access & 2) != 0 ? 16390 : 4) & fsMask
            let _r2: u64 = unsafe { UnsafeRawBuffer.call6(sysFn, 445, rsFd as u64, 1, pbAttr.ptr as u64, 0, 0) }
        }
        let _cl: i32 = close(fd)
    }

    private static fun addLinuxSystemPaths(_ sysFn: Str, rsFd: i64, fsMask: u64) {
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/usr", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/lib", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/lib64", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/bin", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/etc/ld.so.conf.d", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/etc/alternatives", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/proc/self", access: 13, isDir: true)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/etc/ld.so.cache", access: 4, isDir: false)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/etc/ld.so.conf", access: 4, isDir: false)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/dev/urandom", access: 4, isDir: false)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/dev/random", access: 4, isDir: false)
        DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, "/dev/null", access: 16390, isDir: false)
    }

    private static fun addLinuxPathRules(_ sysFn: Str, rsFd: i64, fsMask: u64, _ pool: Span<u8>, _ pOffs: Span<u32>, _ pModes: Span<u32>, pCount: usize) {
        DriverSandbox.addLinuxSystemPaths(sysFn, rsFd: rsFd, fsMask: fsMask)
        for i in 0..pCount {
            let pStr = ((pool.ptr as u64) +% (pOffs[i] as u64)) as Str
            DriverSandbox.addLinuxOnePath(sysFn, rsFd: rsFd, fsMask: fsMask, pStr, access: pModes[i] != 0 ? 0x7FFE : 13, isDir: true)
        }
    }

    private static fun linuxFsMask(abi: i64) -> u64 {
        var fsMask: u64 = 0x1FFF
        if abi >= 2 { fsMask |= 8192 }
        if abi >= 3 { fsMask |= 16384 }
        if abi >= 5 { fsMask |= 32768 }
        fsMask
    }

    private static fun enforceLinuxRuleset(_ sysFn: Str, rsFd: i64, sbMode: u32, allowLoopback: bool, abi: i64) -> i32 {
        let sysPrctl: u64 = Target.arch == .arm64 ? 167 : 157
        let nnp = unsafe { UnsafeRawBuffer.call6(sysFn, sysPrctl, 38, 1, 0, 0, 0) } as i64
        if nnp != 0 { let _c1: i32 = close(rsFd as i32)
            return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        let rr = unsafe { UnsafeRawBuffer.call6(sysFn, 446, rsFd as u64, 0, 0, 0, 0) } as i64
        let _c2: i32 = close(rsFd as i32)
        if rr != 0 { return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        let secOk: bool = DriverSandbox.installLinuxSeccomp(sysFn, allowLoopback: allowLoopback)
        (!secOk && !allowLoopback && abi < 4 && sbMode == 2) ? DriverSandbox.exitStrictFail() : 0
    }

    private static fun applyLinux(sbMode: u32, allowLoopback: bool, outPath: Str, cacheDir: Str, firstFile: Str) -> i32 {
        let sysFn: Str = dlsym(DriverPaths.rtldDefault(), "syscall")
        if (sysFn as u64) == 0 { return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        let abi = unsafe { UnsafeRawBuffer.call6(sysFn, 444, 0, 0, 1, 0, 0) } as i64
        if abi <= 0 { return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        let fsMask: u64 = DriverSandbox.linuxFsMask(abi: abi)
        var attr = Span<u64>(stack: 2)
        attr[0] = fsMask
        attr[1] = (!allowLoopback && abi >= 4) ? 3 : 0
        let rsFd = unsafe { UnsafeRawBuffer.call6(sysFn, 444, attr.ptr as u64, 16, 0, 0, 0) } as i64
        if rsFd < 0 { return sbMode == 2 ? DriverSandbox.exitStrictFail() : 0 }
        var pool = Span<u8>(stack: 16_384)
        var pOffs = Span<u32>(stack: 16)
        var pModes = Span<u32>(stack: 16)
        let pCount: usize = DriverSandbox.collectParams(outPath, cacheDir, firstFile, &pool, &pOffs, &pModes)
        DriverSandbox.addLinuxPathRules(sysFn, rsFd: rsFd, fsMask: fsMask, pool, pOffs, pModes, pCount: pCount)
        DriverSandbox.enforceLinuxRuleset(sysFn, rsFd: rsFd, sbMode: sbMode, allowLoopback: allowLoopback, abi: abi)
    }

    /// Enforces OS sandbox policy for the active `al` CLI invocation (`0` = ok, `25` = strict failure).
    pub static fun applyForCli(
        sbMode: u32, allowLoopback: bool, modeCode: u32, outPath: Str, cacheDir: Str, firstFile: Str
    ) -> i32 {
        if sbMode == 0 { return 0 }
        let allowJit: bool = modeCode == 8 || modeCode == 9
        let rc: i32 = Target.os == .macOS
            ? DriverSandbox.applyMacOS(sbMode: sbMode, allowJit: allowJit, allowLoopback: allowLoopback, outPath, cacheDir, firstFile)
            : (Target.os == .linux
                ? DriverSandbox.applyLinux(sbMode: sbMode, allowLoopback: allowLoopback, outPath, cacheDir, firstFile)
                : (sbMode == 2 ? DriverSandbox.exitStrictFail() : 0))
        if rc != 0 { DriverFS.printStr("al sandbox: strict OS confinement failed\n") }
        rc
    }
}
test "DriverSandbox parses --sandbox flags & compiles parameterized SBPL with zero inline paths" {
    var sbpl = Span<u8>(stack: 8_192)
    var pModes = Span<u32>(stack: 4)
    pModes[0] = 0
    pModes[1] = 1
    let n: usize = DriverSandbox.compileSbpl(allowJit: false, allowLoopback: false, pModes, pCount: 2, &sbpl)
    expect(n > 200 && sbpl[n] == 0)
    var cfg = Span<u32>(stack: 4)
    expect(DriverSandbox.tryEqFlag("--sandbox=strict", &cfg) == 1 && cfg[0] == 2 && cfg[1] == 0)
    expect(DriverSandbox.tryEqFlag("--sandbox-net=loopback", &cfg) == 1 && cfg[1] == 1)
    expect(DriverSandbox.tryEqFlag("--sandbox=bogus", &cfg) == 1 && cfg[2] == 1)
}
