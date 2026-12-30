/// Hardened `0700` Content-Addressed Script Cache & Dynamic I/O (`BSOTA-39`, `BSOTA-44A`, `t902`).
///
/// Reuses `DriverCache` (`O_NOFOLLOW`, `0600` SHA-256 sidecars) and `DriverScriptMeta` (comment-safe PEP-723
/// + transitive local-import cache hashing) for `~4.6 ms` warm script execution via `execve`, scrubbed
/// compiler & child envs (`CWE-426`), symlink/FIFO-safe `fstat` reading (`F-14`), and temp cleanup (`F-13`).
mod compiler.driver.al_script_cache

use compiler.driver.al_cache
use compiler.driver.al_fs
use compiler.driver.al_paths
use compiler.driver.al_script_meta

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun lstat(_ path: Str, _ statBuf: Str) -> i32
    fun fstat(_ fd: i32, _ statBuf: Str) -> i32
    fun mkdir(_ path: Str, _ mode: i32) -> i32
    fun rmdir(_ path: Str) -> i32
    fun chmod(_ path: Str, _ mode: i32) -> i32
    fun rename(_ oldPath: Str, _ newPath: Str) -> i32
    fun unlink(_ path: Str) -> i32
    fun getpid() -> i32
    fun getuid() -> u32
    fun getenv(_ name: Str) -> Str
    fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
    fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
    fun dlsym(_ handle: Str, _ sym: Str) -> Str
    fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun execve(_ path: Str, _ argv: Str, _ envp: Str) -> i32
}

/// Content-addressed native script cache, PEP-723 facade, and dynamic script I/O helpers.
pub struct DriverScriptCache {
    private static fun openReadNoFollowFlags() -> i32 { Target.os == .linux ? (Target.arch == .arm64 ? 32_768 : 131_072) : 256 }
    private static fun openDirNoFollowFlags() -> i32 { Target.os == .linux ? (Target.arch == .arm64 ? 49_152 : 196_608) : 1_048_832 }
    private static fun openNonBlockReadFlags() -> i32 { Target.os == .linux ? 0x0008_0800 : 0x0100_0004 }
    private static fun statSize(_ st: Span<u64>) -> usize { Target.os == .linux ? (st[6] as usize) : (st[12] as usize) }
    private static fun statMtimeSec(_ st: Span<u64>) -> u64 { Target.os == .linux ? st[11] : st[6] }
    private static fun ensureDir0700(_ path: Str) { let _m: i32 = mkdir(path, 448) }
    private static fun optFlagStr(_ optLevel: u32) -> Str { optLevel == 0 ? "-O0" : (optLevel == 1 ? "-O1" : (optLevel == 3 ? "-O3" : "-O2")) }

    private static fun statModeAndUid(_ st: Span<u64>, out: inout Span<u32>) {
        if Target.os == .linux {
            let mWord: u64 = Target.arch == .arm64 ? st[2] : st[3]
            let uWord: u64 = Target.arch == .arm64 ? st[3] : (st[3] >> 32)
            out[0] = (mWord & 0xFFFF) as u32
            out[1] = (uWord & 0xFFFF_FFFF) as u32
            return
        }
        out[0] = ((st[0] >> 32) & 0xFFFF) as u32
        out[1] = (st[2] & 0xFFFF_FFFF) as u32
    }

    private static fun isEintr() -> bool {
        let fnPtr: Str = dlsym(DriverPaths.rtldDefault(), Target.os == .linux ? "__errno_location" : "__error")
        if (fnPtr as u64) == 0 { return false }
        let eAddr: u64 = unsafe { UnsafeRawBuffer.call0(fnPtr) }
        eAddr != 0 && unsafe { *(eAddr as *i32) } == 4
    }

    private static fun openRegularFd(_ path: Str, sizeOut: inout Span<usize>) -> i32 {
        let fd: i32 = open(path, DriverScriptCache.openNonBlockReadFlags(), 0)
        if fd < 0 { return -1 }
        var st = Span<u64>(stack: 24)
        var mu = Span<u32>(stack: 2)
        if fstat(fd, st.ptr) != 0 { let _c0: i32 = close(fd)
            return -1 }
        DriverScriptCache.statModeAndUid(st, &mu)
        let sz: usize = DriverScriptCache.statSize(st)
        if (mu[0] & 0xF000) != 0x8000 || sz > 536_870_912 { let _c1: i32 = close(fd)
            return -1 }
        sizeOut[0] = sz
        fd
    }

    /// Returns exact byte size of `path` via `open(O_NONBLOCK|O_CLOEXEC)` + `fstat` (`S_ISREG`; follows symlinks, rejects FIFOs, `F-14`).
    pub static fun fileSizeOf(_ path: Str) -> usize {
        var szBox = Span<usize>(stack: 1)
        let fd: i32 = DriverScriptCache.openRegularFd(path, &szBox)
        if fd < 0 { return 0xFFFF_FFFF }
        let _c: i32 = close(fd)
        szBox[0]
    }

    /// Reads the entire regular file at `path` into a dynamically sized heap `Span<u8>` (follows symlinks, rejects FIFOs, retries `EINTR`, `F-14`).
    pub static fun readFileDynamic(_ path: Str, outLen: inout Span<usize>) -> Span<u8> {
        outLen[0] = 0xFFFF_FFFF
        var szBox = Span<usize>(stack: 1)
        let fd: i32 = DriverScriptCache.openRegularFd(path, &szBox)
        if fd < 0 { return Span<u8>.allocate(count: 16) }
        let cap: usize = szBox[0] +% 64
        var buf = Span<u8>.allocate(count: cap)
        var total: usize = 0
        while total < cap limit 262_144 {
            let dst: Span<u8> = buf[total..cap]
            let n: i64 = read(fd, dst.ptr, dst.count)
            if n == 0 { break }
            if n < 0 {
                if DriverScriptCache.isEintr() { continue }
                let _c2: i32 = close(fd)
                return buf
            }
            total +%= (n as usize)
        }
        let _c3: i32 = close(fd)
        outLen[0] = total
        buf
    }

    /// Reads all bytes from stdin (`fd = 0`) into a dynamically growing heap `Span<u8>` (up to `256 MiB`, caller MUST `deallocate()`).
    pub static fun readStdinDynamic(outLen: inout Span<usize>) -> Span<u8> {
        var cap: usize = 4096
        var buf = Span<u8>.allocate(count: cap)
        var total: usize = 0
        while cap <= 268_435_456 limit 262_144 {
            if total +% 4096 > cap {
                let nextCap: usize = cap *% 2
                if nextCap > 268_435_456 { break }
                var next = Span<u8>.allocate(count: nextCap)
                for i in 0..total { next[i] = buf[i] }
                buf.deallocate()
                buf = next
                cap = nextCap
            }
            let dst: Span<u8> = buf[total..cap]
            let n: i64 = read(0, dst.ptr, dst.count)
            if n == 0 { break }
            if n < 0 { if DriverScriptCache.isEintr() { continue }
                break }
            total +%= (n as usize)
        }
        outLen[0] = total
        buf
    }

    /// Reads one line from stdin into `line` (stripping `\r`/`\n`), setting `eofOut[0] = 1` on EOF.
    pub static fun readStdinLine(line: inout Span<u8>, eofOut: inout Span<u8>) -> usize {
        var n: usize = 0
        eofOut[0] = 0
        while n +% 1 < line.count limit line.count {
            var ch = Span<u8>(stack: 1)
            let nr: i64 = read(0, ch.ptr, 1)
            if nr < 0 && DriverScriptCache.isEintr() { continue }
            if nr != 1 { eofOut[0] = 1
                break }
            if ch[0] == '\n' { break }
            if ch[0] != '\r' { line[n] = ch[0]
                n +%= 1 }
        }
        n
    }

    /// Parses optional PEP-723 `// /// script ... // ///` header (`meta[0]=opt, [1]=proven, [2]=capMask, [3]=hasDeps`).
    pub static fun parseScriptMeta(_ src: Span<u8>, len: usize, defaultOpt: u32, meta: inout Span<u32>) {
        DriverScriptMeta.parseScriptMeta(src, len: len, defaultOpt: defaultOpt, &meta)
    }

    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }

    private static fun putU64Dec(_ val: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = val
        if v == 0 { tmp[0] = '0'
            n = 1 }
        while v > 0 && n < 22 limit 22 {
            tmp[n] = (48 +% ((v % 10) & 0xFF)) as u8
            v = v / 10
            n +%= 1
        }
        var k: usize = n
        while k > 0 && pos[0] < out.count limit 22 {
            k -%= 1
            out[pos[0]] = tmp[k]
            pos[0] +%= 1
        }
    }

    private static fun checkOwnedStat(_ fd: i32, wantDir: bool) -> bool {
        if fd < 0 { return false }
        var st = Span<u64>(stack: 24)
        let okStat: bool = fstat(fd, st.ptr) == 0
        let _c: i32 = close(fd)
        if !okStat { return false }
        var mu = Span<u32>(stack: 2)
        DriverScriptCache.statModeAndUid(st, &mu)
        if mu[1] != getuid() { return false }
        wantDir ? ((mu[0] & 63) == 0) : ((mu[0] & 0xF000) == 0x8000 && (mu[0] & 18) == 0)
    }

    /// Verifies `dirPath` is a real owner-only `0700` directory (not a symlink, not group/world-writable).
    pub static fun verifyPrivateDir(_ dirPath: Str) -> bool {
        DriverScriptCache.checkOwnedStat(open(dirPath, DriverScriptCache.openDirNoFollowFlags(), 0), wantDir: true)
    }

    /// Verifies `path` is a real regular file owned by current user and NOT group/world-writable (`O_NOFOLLOW`).
    pub static fun verifyOwnerExecutable(_ path: Str) -> bool {
        DriverScriptCache.checkOwnedStat(open(path, DriverScriptCache.openReadNoFollowFlags(), 0), wantDir: false)
    }

    private static fun isAbsEnvPath(_ s: Str) -> bool { (s as u64) != 0 && (s as *u8)[0] == 47 }

    private static fun appendDirStep(_ seg: Str, dirOut: inout Span<u8>, pos: inout Span<usize>) {
        DriverScriptCache.putStr(seg, &dirOut, &pos)
        DriverScriptCache.ensureDir0700(dirOut.ptr)
    }

    /// Resolves and verifies user-private `0700` script cache directory (`$XDG_CACHE_HOME/al/scripts`, `$HOME/.cache/al/scripts`, or isolated `$TMPDIR/al_sc`).
    pub static fun resolveCacheDir(sbMode: u32, dirOut: inout Span<u8>) -> bool {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if sbMode != 0 {
            let envTmp: Str = getenv("TMPDIR")
            DriverScriptCache.putStr(DriverScriptCache.isAbsEnvPath(envTmp) ? envTmp : "/tmp", &dirOut, &pos)
            DriverScriptCache.putStr("/al_sc_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getuid() as u64, &dirOut, &pos)
            DriverScriptCache.putStr("_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getpid() as u64, &dirOut, &pos)
            dirOut[pos[0]] = 0
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            return DriverScriptCache.verifyPrivateDir(dirOut.ptr)
        }
        let xdg: Str = getenv("XDG_CACHE_HOME")
        let home: Str = getenv("HOME")
        if DriverScriptCache.isAbsEnvPath(xdg) {
            DriverScriptCache.appendDirStep(xdg, &dirOut, &pos)
            DriverScriptCache.appendDirStep("/al", &dirOut, &pos)
            DriverScriptCache.putStr("/scripts", &dirOut, &pos)
        } else if DriverScriptCache.isAbsEnvPath(home) {
            DriverScriptCache.putStr(home, &dirOut, &pos)
            DriverScriptCache.appendDirStep("/.cache", &dirOut, &pos)
            DriverScriptCache.appendDirStep("/al", &dirOut, &pos)
            DriverScriptCache.putStr("/scripts", &dirOut, &pos)
        } else {
            DriverScriptCache.putStr("/tmp/al_sc_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getuid() as u64, &dirOut, &pos)
        }
        dirOut[pos[0]] = 0
        DriverScriptCache.ensureDir0700(dirOut.ptr)
        DriverScriptCache.verifyPrivateDir(dirOut.ptr)
    }

    /// Computes 64-hex-char content-addressed SHA-256 key (`al-script-v2`) over compiler identity, target, metadata, `AL_STD_DIR`, local `use` deps, and wrapped source (`F-05`).
    pub static fun computeScriptKeyHex(_ selfBin: Str, _ wrapped: Span<u8>, wLen: usize, _ meta: Span<u32>, sbMode: u32, keyHex: inout Span<u8>) {
        var srcHex = Span<u8>(stack: 65)
        DriverCache.sha256HexBytes(wrapped, dataLen: wLen, &srcHex)
        var st = Span<u64>(stack: 24)
        let hasSelf: bool = lstat(selfBin, st.ptr) == 0
        var hdr = Span<u8>.allocate(count: 8192)
        defer { hdr.deallocate() }
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScriptCache.putStr("al-script-v2:", &hdr, &pos)
        DriverScriptCache.putU64Dec(Target.os == .linux ? 3 : 1, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec(Target.arch == .x86_64 ? 2 : 1, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec((hasSelf ? DriverScriptCache.statSize(st) : 0) as u64, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec(hasSelf ? DriverScriptCache.statMtimeSec(st) : 0, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec(((meta[0] << 16) | (meta[1] << 12) | (meta[2] << 4) | sbMode) as u64, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        for i in 0..64 { if pos[0] < hdr.count { hdr[pos[0]] = srcHex[i]
            pos[0] +%= 1 } }
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptMeta.foldLocalImports(wrapped, wLen: wLen, &hdr, &pos)
        DriverCache.sha256HexBytes(hdr, dataLen: pos[0], &keyHex)
    }

    private static fun hasEnvPrefix(_ entry: Str, _ pfx: Str, pLen: usize) -> bool {
        let p: *u8 = entry
        let q: *u8 = pfx
        for i in 0..pLen { if p[i] == 0 || p[i] != q[i] { return false } }
        true
    }

    private static fun isDangerousEnv(_ entry: Str) -> bool {
        DriverScriptCache.hasEnvPrefix(entry, "DYLD_", pLen: 5) || DriverScriptCache.hasEnvPrefix(entry, "LD_PRELOAD=", pLen: 11)
            || DriverScriptCache.hasEnvPrefix(entry, "LD_LIBRARY_PATH=", pLen: 16) || DriverScriptCache.hasEnvPrefix(entry, "IFS=", pLen: 4)
    }

    /// Copies process `environ` while scrubbing `DYLD_*`, `LD_PRELOAD`, `LD_LIBRARY_PATH`, and `IFS` (`CWE-426`, `F-05`).
    pub static fun buildScrubbedEnv(envOut: inout Span<u64>) -> usize {
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        if (hostEnv as u64) == 0 { envOut[0] = 0
            return 0 }
        let envPtr = hostEnv as *u64
        var outN: usize = 0
        var i: usize = 0
        while outN +% 1 < envOut.count limit 65_536 {
            let entry: u64 = envPtr[i]
            if entry == 0 { break }
            if !DriverScriptCache.isDangerousEnv(entry as Str) { envOut[outN] = entry
                outN +%= 1 }
            i +%= 1
        }
        envOut[outN] = 0
        outN
    }

    private static fun buildCacheFilePath(_ dir: Str, _ keyHex: Span<u8>, _ suffix: Str, out: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScriptCache.putStr(dir, &out, &pos)
        DriverScriptCache.putStr("/", &out, &pos)
        for i in 0..64 { if pos[0] < out.count { out[pos[0]] = keyHex[i]
            pos[0] +%= 1 } }
        DriverScriptCache.putStr(suffix, &out, &pos)
        if pos[0] < out.count { out[pos[0]] = 0 }
    }

    private static fun buildTmpPath(_ dir: Str, _ keyHex: Span<u8>, pid: u32, _ ext: Str, out: inout Span<u8>) {
        var sfx = Span<u8>(stack: 64)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScriptCache.putStr(".tmp.", &sfx, &pos)
        DriverScriptCache.putU64Dec(pid as u64, &sfx, &pos)
        DriverScriptCache.putStr(ext, &sfx, &pos)
        if pos[0] < sfx.count { sfx[pos[0]] = 0 }
        DriverScriptCache.buildCacheFilePath(dir, keyHex, sfx.ptr, &out)
    }

    private static fun spawnCaptureLog(_ binPath: Str, _ argv: Span<u64>, _ logPath: Str) -> i32 {
        let rtld: Str = DriverPaths.rtldDefault()
        let initFn: Str = dlsym(rtld, "posix_spawn_file_actions_init")
        let openFn: Str = dlsym(rtld, "posix_spawn_file_actions_addopen")
        let dupFn: Str = dlsym(rtld, "posix_spawn_file_actions_adddup2")
        let destFn: Str = dlsym(rtld, "posix_spawn_file_actions_destroy")
        var acts = Span<u8>(stack: 128)
        var hasActs = false
        if (initFn as u64) != 0 && (openFn as u64) != 0 && (dupFn as u64) != 0 && unsafe { UnsafeRawBuffer.call1(initFn, acts.rawPtr as u64) } == 0 {
            let _o: u64 = unsafe { UnsafeRawBuffer.call5(openFn, acts.rawPtr as u64, 1, logPath as u64, Target.os == .linux ? 0x0241 : 0x0601, 384) }
            let _d: u64 = unsafe { UnsafeRawBuffer.call3(dupFn, acts.rawPtr as u64, 1, 2) }
            hasActs = true
        }
        var envBuf = Span<u64>.allocate(count: 16_384)
        defer { envBuf.deallocate() }
        let _en: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        let rc: i32 = posix_spawn(pidBuf.ptr, binPath, hasActs ? acts.ptr : nullPtr, nullPtr, argv.ptr, envBuf.ptr)
        if hasActs && (destFn as u64) != 0 { let _ds: u64 = unsafe { UnsafeRawBuffer.call1(destFn, acts.rawPtr as u64) } }
        if rc != 0 { return -1 }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        (statusBuf[0] & 0x7F) != 0 ? 1 : (((statusBuf[0] >> 8) & 0xFF) as i32)
    }

    private static fun compileScriptToTmpBin(_ selfBin: Str, _ srcPath: Str, _ tmpBin: Str, _ logPath: Str, optLevel: u32) -> i32 {
        var args = Span<u64>(stack: 10)
        args[0] = selfBin as u64
        args[1] = "build" as u64
        args[2] = DriverScriptCache.optFlagStr(optLevel) as u64
        args[3] = "--auto" as u64
        args[4] = srcPath as u64
        args[5] = "-o" as u64
        args[6] = tmpBin as u64
        args[7] = 0
        let brc: i32 = DriverScriptCache.spawnCaptureLog(selfBin, args, logPath)
        if brc != 0 {
            var nBox = Span<usize>(stack: 1)
            var buf: Span<u8> = DriverScriptCache.readFileDynamic(logPath, &nBox)
            if nBox[0] != 0xFFFF_FFFF && nBox[0] > 0 { let _w: i64 = write(2, buf.ptr, nBox[0]) }
            buf.deallocate()
        }
        let _u: i32 = unlink(logPath)
        brc
    }

    private static fun runSandboxedJit(_ selfBin: Str, _ cacheDir: Str, _ keyHex: Span<u8>, _ wrapped: Span<u8>, wLen: usize, _ sbCfg: Span<u32>, _ fwdArgv: Span<u64>) -> i32 {
        var srcPath = Span<u8>(stack: 2048)
        DriverScriptCache.buildTmpPath(cacheDir, keyHex, pid: getpid() as u32, ".al", &srcPath)
        if !DriverFS.writeExclusivePrivate(srcPath.ptr, wrapped, byteCount: wLen) { let _rd0: i32 = rmdir(cacheDir)
            return 1 }
        var fwdN: usize = 0
        while fwdN < 16_777_216 && fwdArgv[fwdN] != 0 limit 16_777_216 { fwdN +%= 1 }
        var args = Span<u64>.allocate(count: fwdN +% 8)
        defer { args.deallocate() }
        args[0] = selfBin as u64
        args[1] = (sbCfg[0] == 2 ? (sbCfg[1] != 0 ? "--sandbox=loopback" : "--sandbox=strict") : "--sandbox=auto") as u64
        args[2] = "run" as u64
        args[3] = "--auto" as u64
        args[4] = srcPath.ptr as u64
        var k: usize = 5
        if fwdN > 1 { args[k] = "--" as u64
            k +%= 1
            for j in 1..fwdN { args[k] = fwdArgv[j]
                k +%= 1 } }
        args[k] = 0
        var envBuf = Span<u64>.allocate(count: 16_384)
        defer { envBuf.deallocate() }
        let _en: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        let rc: i32 = DriverScriptCache.spawnWithEnv(selfBin, args, envBuf.ptr)
        let _u: i32 = unlink(srcPath.ptr)
        let _rd: i32 = rmdir(cacheDir)
        rc < 0 ? 1 : rc
    }

    private static fun spawnWithEnv(_ binPath: Str, _ fwdArgv: Span<u64>, _ envp: Str) -> i32 {
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        if posix_spawn(pidBuf.ptr, binPath, nullPtr, nullPtr, fwdArgv.ptr, envp) != 0 { return -1 }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        (statusBuf[0] & 0x7F) != 0 ? 1 : (((statusBuf[0] >> 8) & 0xFF) as i32)
    }

    private static fun ensureCachedBinary(_ selfBin: Str, _ cacheDir: Str, _ keyHex: Span<u8>, _ wrapped: Span<u8>, wLen: usize, optLevel: u32, noCache: bool, binPath: inout Span<u8>) -> i32 {
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, ".bin", &binPath)
        if !noCache && DriverScriptCache.verifyOwnerExecutable(binPath.ptr) && DriverCache.verifyExeManifest(binPath.ptr, keyHex) { return 0 }
        let pid = getpid() as u32
        var srcPath = Span<u8>(stack: 2048)
        var tmpBin = Span<u8>(stack: 2048)
        var logPath = Span<u8>(stack: 2048)
        DriverScriptCache.buildTmpPath(cacheDir, keyHex, pid: pid, ".al", &srcPath)
        DriverScriptCache.buildTmpPath(cacheDir, keyHex, pid: pid, ".bin", &tmpBin)
        DriverScriptCache.buildTmpPath(cacheDir, keyHex, pid: pid, ".log", &logPath)
        if !DriverFS.writeExclusivePrivate(srcPath.ptr, wrapped, byteCount: wLen) { return 1 }
        let brc: i32 = DriverScriptCache.compileScriptToTmpBin(selfBin, srcPath.ptr, tmpBin.ptr, logPath.ptr, optLevel: optLevel)
        let _us: i32 = unlink(srcPath.ptr)
        if brc != 0 { let _ub: i32 = unlink(tmpBin.ptr)
            return brc }
        let _cm: i32 = chmod(tmpBin.ptr, 448)
        if !noCache {
            if rename(tmpBin.ptr, binPath.ptr) != 0 { let _ub2: i32 = unlink(tmpBin.ptr)
                return 1 }
            let _wm: bool = DriverCache.writeExeManifest(binPath.ptr, keyHex)
        } else { let _cp: usize = DriverFS.copyStr(tmpBin.ptr, &binPath, at: 0) }
        0
    }

    /// Compiles (or hits `0700` content-SHA-256 cache) and executes a script binary with full `argv`, scrubbed env, and optional sandbox.
    pub static fun buildAndExec(_ selfBin: Str, _ wrapped: Span<u8>, wLen: usize, _ meta: Span<u32>, _ sbCfg: Span<u32>, _ scriptPath: Str, _ fwdArgv: Span<u64>, noCache: bool, replaceProc: bool) -> i32 {
        var cacheDir = Span<u8>(stack: 2048)
        if !DriverScriptCache.resolveCacheDir(sbMode: sbCfg[0], &cacheDir) { DriverFS.printStr("al script: refusing unsafe script cache directory (must be 0700 user-owned)\n")
            return 1 }
        var keyHex = Span<u8>(stack: 65)
        DriverScriptCache.computeScriptKeyHex(selfBin, wrapped, wLen: wLen, meta, sbMode: sbCfg[0], &keyHex)
        if sbCfg[0] != 0 { return DriverScriptCache.runSandboxedJit(selfBin, cacheDir.ptr, keyHex, wrapped, wLen: wLen, sbCfg, fwdArgv) }
        var binPath = Span<u8>(stack: 2048)
        let crc: i32 = DriverScriptCache.ensureCachedBinary(selfBin, cacheDir.ptr, keyHex, wrapped, wLen: wLen, optLevel: meta[0], noCache: noCache, &binPath)
        if crc != 0 { return crc }
        var envBuf = Span<u64>.allocate(count: 16_384)
        defer { envBuf.deallocate() }
        let _en: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        if replaceProc && !noCache { let _ex: i32 = execve(binPath.ptr, fwdArgv.ptr, envBuf.ptr)
            return 126 }
        let rc: i32 = DriverScriptCache.spawnWithEnv(binPath.ptr, fwdArgv, envBuf.ptr)
        if noCache { let _u: i32 = unlink(binPath.ptr) }
        rc < 0 ? 1 : rc
    }
}

test "DriverScriptCache parses PEP-723 header (comment-safe) and enforces 0700 dir verification" {
    let hdr: Span<u8> = b"#!/usr/bin/env al\n// /// script\n// optimize = \"release\"\n// proven = true\n// capabilities = [\"io.stdio\", \"io.fs\"]\n// dependencies = []\n// ///\nIO.println(\"hi\")\n"
    var meta = Span<u32>(stack: 4)
    DriverScriptCache.parseScriptMeta(hdr, len: hdr.count, defaultOpt: 0, &meta)
    expect(meta[0] == 2 && meta[1] == 1 && meta[2] == 3 && meta[3] == 0)
    let depBypass: Span<u8> = b"// /// script\n// dependencies = [\"evil@1.0\"] # []\n// ///\n"
    DriverScriptCache.parseScriptMeta(depBypass, len: depBypass.count, defaultOpt: 1, &meta)
    expect(meta[3] == 1)
    expect(!DriverScriptCache.verifyPrivateDir("/tmp"))
}
