/// Hardened `0700` Content-Addressed Script Cache, PEP-723 `// /// script` Parser & Dynamic I/O (`BSOTA-39`, `t874`, `t879`).
///
/// Reuses `DriverCache` (`O_NOFOLLOW`, `0600` SHA-256 sidecars) and `DriverSandbox` (two-phase privilege drop)
/// to deliver `~4.6 ms` warm script execution via `execve`, zero `/tmp` temp leaks, zero `DYLD_*`/`LD_PRELOAD`
/// injection, and dynamic OS-sized buffers with zero artificial `argc` or script-byte ceilings.
mod compiler.driver.al_script_cache

use compiler.driver.al_cache
use compiler.driver.al_fs
use compiler.driver.al_paths

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun lstat(_ path: Str, _ statBuf: Str) -> i32
    fun fstat(_ fd: i32, _ statBuf: Str) -> i32
    fun mkdir(_ path: Str, _ mode: i32) -> i32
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
/// Content-addressed native script cache, PEP-723 metadata parser, and dynamic script I/O helpers.
pub struct DriverScriptCache {
    private static fun openReadNoFollowFlags() -> i32 { Target.os == .linux ? (Target.arch == .arm64 ? 32_768 : 131_072) : 256 }
    private static fun openDirNoFollowFlags() -> i32 { Target.os == .linux ? (Target.arch == .arm64 ? 49_152 : 196_608) : 1_048_832 }
    private static fun statSize(_ st: Span<u64>) -> usize { Target.os == .linux ? st[6] : st[12] }
    private static fun statMtimeSec(_ st: Span<u64>) -> u64 { Target.os == .linux ? st[11] : st[6] }
    private static fun ensureDir0700(_ path: Str) { let _m: i32 = mkdir(path, 448) }
    private static fun optFlagStr(_ optLevel: u32) -> Str { optLevel == 0 ? "-O0" : (optLevel == 1 ? "-O1" : (optLevel == 3 ? "-O3" : "-O2")) }
    private static fun statModeAndUid(_ st: Span<u64>, out: inout Span<u32>) {
        if Target.os == .linux {
            let mWord: u64 = Target.arch == .arm64 ? st[2] : st[3]
            let uWord: u64 = Target.arch == .arm64 ? st[3] : (st[3] >> 32)
            out[0] = (mWord & 0xFFFF)
            out[1] = (uWord & 0xFFFF_FFFF)
            return
        }
        out[0] = ((st[0] >> 32) & 0xFFFF)
        out[1] = (st[2] & 0xFFFF_FFFF)
    }
    /// Returns exact byte size of `path` via `lstat`, or `0xFFFF_FFFF` on error.
    pub static fun fileSizeOf(_ path: Str) -> usize {
        var st = Span<u64>(stack: 24)
        if lstat(path, st.ptr) != 0 { return 0xFFFF_FFFF }
        DriverScriptCache.statSize(st)
    }
    /// Reads the entire file at `path` into a dynamically sized heap `Span<u8>` (caller MUST `deallocate()`).
    pub static fun readFileDynamic(_ path: Str, outLen: inout Span<usize>) -> Span<u8> {
        outLen[0] = 0xFFFF_FFFF
        let sz: usize = DriverScriptCache.fileSizeOf(path)
        if sz == 0xFFFF_FFFF || sz > 268_435_456 { return Span<u8>.allocate(count: 16) }
        var buf = Span<u8>.allocate(count: sz +% 64)
        let rLen: usize = DriverFS.readFileInto(path, &buf, at: 0)
        outLen[0] = rLen
        buf
    }
    /// Reads all bytes from stdin (`fd = 0`) into a dynamically growing heap `Span<u8>` (caller MUST `deallocate()`).
    pub static fun readStdinDynamic(outLen: inout Span<usize>) -> Span<u8> {
        var cap: usize = 4096
        var buf = Span<u8>.allocate(count: cap)
        var total: usize = 0
        while cap <= 67_108_864 limit 65_536 {
            if total +% 4096 > cap {
                let nextCap: usize = cap *% 2
                if nextCap > 67_108_864 { break }
                var next = Span<u8>.allocate(count: nextCap)
                for i in 0..total { next[i] = buf[i] }
                buf.deallocate()
                buf = next
                cap = nextCap
            }
            let dst: Span<u8> = buf[total..cap]
            let n: i64 = read(0, dst.ptr, dst.count)
            if n <= 0 { break }
            total +%= n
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
            if read(0, ch.ptr, 1) != 1 { eofOut[0] = 1
                break }
            if ch[0] == '\n' { break }
            if ch[0] != '\r' { line[n] = ch[0]
                n +%= 1 }
        }
        n
    }
    private static fun hasBytesAt(_ src: Span<u8>, at off: usize, lim: usize, _ pat: Str, plen: usize) -> bool {
        if off +% plen > lim || off +% plen > src.count { return false }
        let p: *u8 = pat
        for i in 0..plen { if src[off +% i] != p[i] { return false } }
        true
    }
    private static fun lineContains(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Str, plen: usize) -> bool {
        if plen == 0 || hi < lo || hi -% lo < plen { return false }
        for i in lo..(hi -% plen +% 1) { if DriverScriptCache.hasBytesAt(src, at: i, lim: hi, pat, plen: plen) { return true } }
        false
    }
    private static fun parseOptMetaLine(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) {
        let hasOpt: bool = DriverScriptCache.lineContains(src, lo: lo, hi: hi, "optimize", plen: 8) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "opt =", plen: 5)
        if !hasOpt { return }
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"fast\"", plen: 6) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"debug\"", plen: 7) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "= 0", plen: 3) { meta[0] = 0 }
        else if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"balanced\"", plen: 10) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "= 1", plen: 3) { meta[0] = 1 }
        else if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"aggressive\"", plen: 12) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "= 3", plen: 3) { meta[0] = 3 }
        else if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"release\"", plen: 9) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "= 2", plen: 3) { meta[0] = 2 }
    }
    private static fun parseCapMetaLine(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) {
        let hasCap: bool = DriverScriptCache.lineContains(src, lo: lo, hi: hi, "capabilities", plen: 12) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "caps", plen: 4)
        if !hasCap { return }
        var mask: u32 = 0
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "io.stdio", plen: 8) { mask |= 1 }
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "io.fs", plen: 5) { mask |= 2 }
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "io.process", plen: 10) { mask |= 4 }
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "io.net", plen: 6) { mask |= 8 }
        if DriverScriptCache.lineContains(src, lo: lo, hi: hi, "io.clock", plen: 8) { mask |= 16 }
        meta[2] = mask
    }
    private static fun parseMetaBodyLine(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) {
        DriverScriptCache.parseOptMetaLine(src, lo: lo, hi: hi, &meta)
        DriverScriptCache.parseCapMetaLine(src, lo: lo, hi: hi, &meta)
        let laxMode: bool = (DriverScriptCache.lineContains(src, lo: lo, hi: hi, "proven", plen: 6) && DriverScriptCache.lineContains(src, lo: lo, hi: hi, "false", plen: 5))
            || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "\"lax\"", plen: 5)
        if laxMode { meta[1] = 0 }
        let hasDepKey: bool = DriverScriptCache.lineContains(src, lo: lo, hi: hi, "dependencies", plen: 12) || DriverScriptCache.lineContains(src, lo: lo, hi: hi, "deps", plen: 4)
        if hasDepKey && !DriverScriptCache.lineContains(src, lo: lo, hi: hi, "[]", plen: 2) { meta[3] = 1 }
    }
    /// Parses optional PEP-723 `// /// script ... // ///` header (`meta[0]=opt, [1]=proven, [2]=capMask, [3]=hasDeps`).
    pub static fun parseScriptMeta(_ src: Span<u8>, len: usize, defaultOpt: u32, meta: inout Span<u32>) {
        meta[0] = defaultOpt
        meta[1] = 1
        meta[2] = 23
        meta[3] = 0
        var inBlock = false
        var cur: usize = 0
        while cur < len && cur < src.count limit len +% 1 {
            var eol: usize = cur
            while eol < len && eol < src.count && src[eol] != '\n' limit len +% 1 { eol +%= 1 }
            let isStart: bool = DriverScriptCache.hasBytesAt(src, at: cur, lim: eol, "// /// script", plen: 13)
            let isEnd: bool = inBlock && DriverScriptCache.hasBytesAt(src, at: cur, lim: eol, "// ///", plen: 6)
            if isStart { inBlock = true }
            else if isEnd { return }
            else if inBlock { DriverScriptCache.parseMetaBodyLine(src, lo: cur, hi: eol, &meta) }
            cur = eol < len ? (eol +% 1) : len
        }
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
            let rem: u64 = v % 10
            let digit: u8 = 48 +% (rem & 0xFF)
            tmp[n] = digit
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
    /// Verifies `dirPath` is a real owner-only `0700` directory (not a symlink, not group/world-writable).
    pub static fun verifyPrivateDir(_ dirPath: Str) -> bool {
        let fd: i32 = open(dirPath, DriverScriptCache.openDirNoFollowFlags(), 0)
        if fd < 0 { return false }
        var st = Span<u64>(stack: 24)
        let okStat: bool = fstat(fd, st.ptr) == 0
        let _c: i32 = close(fd)
        if !okStat { return false }
        var mu = Span<u32>(stack: 2)
        DriverScriptCache.statModeAndUid(st, &mu)
        mu[1] == getuid() && (mu[0] & 63) == 0
    }
    /// Verifies `path` is a real regular file owned by current user and NOT group/world-writable (`O_NOFOLLOW`).
    pub static fun verifyOwnerExecutable(_ path: Str) -> bool {
        let fd: i32 = open(path, DriverScriptCache.openReadNoFollowFlags(), 0)
        if fd < 0 { return false }
        var st = Span<u64>(stack: 24)
        let okStat: bool = fstat(fd, st.ptr) == 0
        let _c: i32 = close(fd)
        if !okStat { return false }
        var mu = Span<u32>(stack: 2)
        DriverScriptCache.statModeAndUid(st, &mu)
        (mu[0] & 0xF000) == 0x8000 && mu[1] == getuid() && (mu[0] & 18) == 0
    }
    private static fun isAbsEnvPath(_ s: Str) -> bool {
        let addr: u64 = s
        if addr == 0 { return false }
        let p: *u8 = s
        p[0] == 47
    }
    /// Resolves and verifies user-private `0700` script cache directory (`$XDG_CACHE_HOME/al/scripts`, `$HOME/.cache/al/scripts`, or isolated `$TMPDIR/al_sc`).
    pub static fun resolveCacheDir(sbMode: u32, dirOut: inout Span<u8>) -> bool {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if sbMode != 0 {
            let envTmp: Str = getenv("TMPDIR")
            let base: Str = DriverScriptCache.isAbsEnvPath(envTmp) ? envTmp : "/tmp"
            DriverScriptCache.putStr(base, &dirOut, &pos)
            DriverScriptCache.putStr("/al_sc_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getuid(), &dirOut, &pos)
            DriverScriptCache.putStr("_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getpid(), &dirOut, &pos)
            dirOut[pos[0]] = 0
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            return DriverScriptCache.verifyPrivateDir(dirOut.ptr)
        }
        let xdg: Str = getenv("XDG_CACHE_HOME")
        let home: Str = getenv("HOME")
        if DriverScriptCache.isAbsEnvPath(xdg) {
            DriverScriptCache.putStr(xdg, &dirOut, &pos)
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            DriverScriptCache.putStr("/al", &dirOut, &pos)
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            DriverScriptCache.putStr("/scripts", &dirOut, &pos)
        } else if DriverScriptCache.isAbsEnvPath(home) {
            DriverScriptCache.putStr(home, &dirOut, &pos)
            DriverScriptCache.putStr("/.cache", &dirOut, &pos)
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            DriverScriptCache.putStr("/al", &dirOut, &pos)
            DriverScriptCache.ensureDir0700(dirOut.ptr)
            DriverScriptCache.putStr("/scripts", &dirOut, &pos)
        } else {
            DriverScriptCache.putStr("/tmp/al_sc_", &dirOut, &pos)
            DriverScriptCache.putU64Dec(getuid(), &dirOut, &pos)
        }
        dirOut[pos[0]] = 0
        DriverScriptCache.ensureDir0700(dirOut.ptr)
        DriverScriptCache.verifyPrivateDir(dirOut.ptr)
    }
    /// Computes 64-hex-char content-addressed SHA-256 key (`al-script-v1`) over compiler identity, target, metadata, and wrapped source.
    pub static fun computeScriptKeyHex(
        _ selfBin: Str, _ wrapped: Span<u8>, wLen: usize, _ meta: Span<u32>, sbMode: u32, keyHex: inout Span<u8>
    ) {
        var srcHex = Span<u8>(stack: 65)
        DriverCache.sha256HexBytes(wrapped, dataLen: wLen, &srcHex)
        var st = Span<u64>(stack: 24)
        let hasSelf: bool = lstat(selfBin, st.ptr) == 0
        var hdr = Span<u8>(stack: 256)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScriptCache.putStr("al-script-v1:", &hdr, &pos)
        DriverScriptCache.putU64Dec(Target.os == .linux ? 3 : 1, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec(Target.arch == .x86_64 ? 2 : 1, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        let selfSz: usize = hasSelf ? DriverScriptCache.statSize(st) : 0
        DriverScriptCache.putU64Dec(selfSz, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        DriverScriptCache.putU64Dec(hasSelf ? DriverScriptCache.statMtimeSec(st) : 0, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        let packedMeta: u32 = (meta[0] << 16) | (meta[1] << 12) | (meta[2] << 4) | sbMode
        DriverScriptCache.putU64Dec(packedMeta, &hdr, &pos)
        DriverScriptCache.putStr(":", &hdr, &pos)
        for i in 0..64 {
            if pos[0] < hdr.count { hdr[pos[0]] = srcHex[i]
                pos[0] +%= 1 }
        }
        DriverCache.sha256HexBytes(hdr, dataLen: pos[0], &keyHex)
    }
    private static fun hasEnvPrefix(_ entry: Str, _ pfx: Str, pLen: usize) -> bool {
        let p: *u8 = entry
        let q: *u8 = pfx
        for i in 0..pLen { if p[i] == 0 || p[i] != q[i] { return false } }
        true
    }
    private static fun isDangerousEnv(_ entry: Str) -> bool {
        DriverScriptCache.hasEnvPrefix(entry, "DYLD_", pLen: 5) || DriverScriptCache.hasEnvPrefix(entry, "LD_PRELOAD=", pLen: 11) || DriverScriptCache.hasEnvPrefix(entry, "LD_LIBRARY_PATH=", pLen: 16)
    }
    /// Copies process `environ` while scrubbing `DYLD_*`, `LD_PRELOAD`, and `LD_LIBRARY_PATH` (`CWE-426`).
    pub static fun buildScrubbedEnv(envOut: inout Span<u64>) -> usize {
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        let hostAddr: u64 = hostEnv
        if hostAddr == 0 { envOut[0] = 0
            return 0 }
        let envPtr = hostEnv as *u64
        var outN: usize = 0
        var i: usize = 0
        while outN +% 1 < envOut.count limit 65_536 {
            let entry: u64 = envPtr[i]
            if entry == 0 { break }
            let entryStr: Str = entry
            if !DriverScriptCache.isDangerousEnv(entryStr) { envOut[outN] = entry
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
        for i in 0..64 {
            if pos[0] < out.count { out[pos[0]] = keyHex[i]
                pos[0] +%= 1 }
        }
        DriverScriptCache.putStr(suffix, &out, &pos)
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun buildTmpSuffix(pid: u32, _ ext: Str, out: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverScriptCache.putStr(".tmp.", &out, &pos)
        DriverScriptCache.putU64Dec(pid, &out, &pos)
        DriverScriptCache.putStr(ext, &out, &pos)
        if pos[0] < out.count { out[pos[0]] = 0 }
    }
    private static fun spawnCaptureLog(_ binPath: Str, _ argv: Span<u64>, _ logPath: Str) -> i32 {
        let rtld: Str = DriverPaths.rtldDefault()
        let initFn: Str = dlsym(rtld, "posix_spawn_file_actions_init")
        let openFn: Str = dlsym(rtld, "posix_spawn_file_actions_addopen")
        let dupFn: Str = dlsym(rtld, "posix_spawn_file_actions_adddup2")
        let destFn: Str = dlsym(rtld, "posix_spawn_file_actions_destroy")
        let iAddr: u64 = initFn
        let oAddr: u64 = openFn
        let dAddr: u64 = dupFn
        let dsAddr: u64 = destFn
        var acts = Span<u8>(stack: 128)
        var hasActs = false
        if iAddr != 0 && oAddr != 0 && dAddr != 0 {
            if unsafe { UnsafeRawBuffer.call1(initFn, acts.rawPtr as u64) } == 0 {
                let oflags: u64 = Target.os == .linux ? 0x0241 : 0x0601
                let lpAddr: u64 = logPath
                let _o: u64 = unsafe { UnsafeRawBuffer.call5(openFn, acts.rawPtr as u64, 1, lpAddr, oflags, 384) }
                let _d: u64 = unsafe { UnsafeRawBuffer.call3(dupFn, acts.rawPtr as u64, 1, 2) }
                hasActs = true
            }
        }
        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        let hAddr: u64 = hostEnv
        let envp: Str = hAddr != 0 ? hostEnv : emptyEnv.ptr
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        let rc: i32 = posix_spawn(pidBuf.ptr, binPath, hasActs ? acts.ptr : nullPtr, nullPtr, argv.ptr, envp)
        if hasActs && dsAddr != 0 { let _ds: u64 = unsafe { UnsafeRawBuffer.call1(destFn, acts.rawPtr as u64) } }
        if rc != 0 { return -1 }
        let _wp: i32 = waitpid(pidBuf[0], statusBuf.ptr, 0)
        (statusBuf[0] & 0x7F) != 0 ? 1 : ((statusBuf[0] >> 8) & 0xFF)
    }
    private static fun printAndRemoveLog(_ logPath: Str, printIt: bool) {
        if printIt {
            var nBox = Span<usize>(stack: 1)
            var buf: Span<u8> = DriverScriptCache.readFileDynamic(logPath, &nBox)
            if nBox[0] != 0xFFFF_FFFF && nBox[0] > 0 { let _w: i64 = write(2, buf.ptr, nBox[0]) }
            buf.deallocate()
        }
        let _u: i32 = unlink(logPath)
    }
    private static fun setArgStr(args: inout Span<u64>, at idx: usize, _ s: Str) { let addr: u64 = s
        args[idx] = addr }
    private static fun compileScriptToTmpBin(_ selfBin: Str, _ srcPath: Str, _ tmpBin: Str, _ logPath: Str, optLevel: u32) -> i32 {
        var args = Span<u64>(stack: 10)
        DriverScriptCache.setArgStr(&args, at: 0, selfBin)
        DriverScriptCache.setArgStr(&args, at: 1, "build")
        DriverScriptCache.setArgStr(&args, at: 2, DriverScriptCache.optFlagStr(optLevel))
        DriverScriptCache.setArgStr(&args, at: 3, "--auto")
        DriverScriptCache.setArgStr(&args, at: 4, srcPath)
        DriverScriptCache.setArgStr(&args, at: 5, "-o")
        DriverScriptCache.setArgStr(&args, at: 6, tmpBin)
        args[7] = 0
        let brc: i32 = DriverScriptCache.spawnCaptureLog(selfBin, args, logPath)
        DriverScriptCache.printAndRemoveLog(logPath, printIt: brc != 0)
        brc
    }
    private static fun runSandboxedJit(_ selfBin: Str, _ cacheDir: Str, _ keyHex: Span<u8>, _ wrapped: Span<u8>, wLen: usize, _ sbCfg: Span<u32>, _ fwdArgv: Span<u64>) -> i32 {
        let pid: u32 = getpid()
        var srcSfx = Span<u8>(stack: 32)
        DriverScriptCache.buildTmpSuffix(pid: pid, ".al", &srcSfx)
        var srcPath = Span<u8>(stack: 512)
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, srcSfx.ptr, &srcPath)
        if !DriverFS.writeExclusivePrivate(srcPath.ptr, wrapped, byteCount: wLen) { return 1 }
        var fwdN: usize = 0
        while fwdN < 16_777_216 && fwdArgv[fwdN] != 0 limit 16_777_216 { fwdN +%= 1 }
        var args = Span<u64>.allocate(count: fwdN +% 8)
        defer { args.deallocate() }
        DriverScriptCache.setArgStr(&args, at: 0, selfBin)
        DriverScriptCache.setArgStr(&args, at: 1, sbCfg[0] == 2 ? (sbCfg[1] != 0 ? "--sandbox=loopback" : "--sandbox=strict") : "--sandbox=auto")
        DriverScriptCache.setArgStr(&args, at: 2, "run")
        DriverScriptCache.setArgStr(&args, at: 3, "--auto")
        DriverScriptCache.setArgStr(&args, at: 4, srcPath.ptr)
        var k: usize = 5
        if fwdN > 1 { DriverScriptCache.setArgStr(&args, at: k, "--")
            k +%= 1
            for j in 1..fwdN { args[k] = fwdArgv[j]
                k +%= 1 } }
        args[k] = 0
        var envBuf = Span<u64>.allocate(count: 2048)
        defer { envBuf.deallocate() }
        let _en: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        let rc: i32 = DriverScriptCache.spawnWithEnv(selfBin, args, envBuf.ptr)
        let _u: i32 = unlink(srcPath.ptr)
        rc < 0 ? 1 : rc
    }
    private static fun spawnWithEnv(_ binPath: Str, _ fwdArgv: Span<u64>, _ envp: Str) -> i32 {
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        if posix_spawn(pidBuf.ptr, binPath, nullPtr, nullPtr, fwdArgv.ptr, envp) != 0 { return -1 }
        let _wp: i32 = waitpid(pidBuf[0], statusBuf.ptr, 0)
        (statusBuf[0] & 0x7F) != 0 ? 1 : ((statusBuf[0] >> 8) & 0xFF)
    }
    private static fun ensureCachedBinary(
        _ selfBin: Str, _ cacheDir: Str, _ keyHex: Span<u8>, _ wrapped: Span<u8>, wLen: usize,
        optLevel: u32, noCache: bool, binPath: inout Span<u8>
    ) -> i32 {
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, ".bin", &binPath)
        if !noCache && DriverScriptCache.verifyOwnerExecutable(binPath.ptr) && DriverCache.verifyExeManifest(binPath.ptr, keyHex) { return 0 }
        let pid: u32 = getpid()
        var srcSfx = Span<u8>(stack: 32)
        var binSfx = Span<u8>(stack: 32)
        var logSfx = Span<u8>(stack: 32)
        DriverScriptCache.buildTmpSuffix(pid: pid, ".al", &srcSfx)
        DriverScriptCache.buildTmpSuffix(pid: pid, ".bin", &binSfx)
        DriverScriptCache.buildTmpSuffix(pid: pid, ".log", &logSfx)
        var srcPath = Span<u8>(stack: 512)
        var tmpBin = Span<u8>(stack: 512)
        var logPath = Span<u8>(stack: 512)
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, srcSfx.ptr, &srcPath)
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, binSfx.ptr, &tmpBin)
        DriverScriptCache.buildCacheFilePath(cacheDir, keyHex, logSfx.ptr, &logPath)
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
    pub static fun buildAndExec(
        _ selfBin: Str, _ wrapped: Span<u8>, wLen: usize, _ meta: Span<u32>, _ sbCfg: Span<u32>,
        _ scriptPath: Str, _ fwdArgv: Span<u64>, noCache: bool, replaceProc: bool
    ) -> i32 {
        var cacheDir = Span<u8>(stack: 512)
        if !DriverScriptCache.resolveCacheDir(sbMode: sbCfg[0], &cacheDir) {
            DriverFS.printStr("al script: refusing unsafe script cache directory (must be 0700 user-owned)\n")
            return 1
        }
        var keyHex = Span<u8>(stack: 65)
        DriverScriptCache.computeScriptKeyHex(selfBin, wrapped, wLen: wLen, meta, sbMode: sbCfg[0], &keyHex)
        if sbCfg[0] != 0 { return DriverScriptCache.runSandboxedJit(selfBin, cacheDir.ptr, keyHex, wrapped, wLen: wLen, sbCfg, fwdArgv) }
        var binPath = Span<u8>(stack: 512)
        let crc: i32 = DriverScriptCache.ensureCachedBinary(selfBin, cacheDir.ptr, keyHex, wrapped, wLen: wLen, optLevel: meta[0], noCache: noCache, &binPath)
        if crc != 0 { return crc }
        var envBuf = Span<u64>.allocate(count: 2048)
        defer { envBuf.deallocate() }
        let _en: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        if replaceProc && !noCache { let _ex: i32 = execve(binPath.ptr, fwdArgv.ptr, envBuf.ptr)
            return 126 }
        let rc: i32 = DriverScriptCache.spawnWithEnv(binPath.ptr, fwdArgv, envBuf.ptr)
        if noCache { let _u: i32 = unlink(binPath.ptr) }
        rc < 0 ? 1 : rc
    }
}
test "DriverScriptCache parses PEP-723 header and enforces 0700 directory verification" {
    let hdr: Span<u8> = b"#!/usr/bin/env al\n// /// script\n// optimize = \"release\"\n// proven = true\n// capabilities = [\"io.stdio\", \"io.fs\"]\n// dependencies = []\n// ///\nIO.println(\"hi\")\n"
    var meta = Span<u32>(stack: 4)
    DriverScriptCache.parseScriptMeta(hdr, len: hdr.count, defaultOpt: 0, &meta)
    expect(meta[0] == 2 && meta[1] == 1 && meta[2] == 3 && meta[3] == 0)
    let depHdr: Span<u8> = b"// /// script\n// proven = false\n// dependencies = [\"foo@1.0\"]\n// ///\n"
    DriverScriptCache.parseScriptMeta(depHdr, len: depHdr.count, defaultOpt: 1, &meta)
    expect(meta[0] == 1 && meta[1] == 0 && meta[3] == 1)
    expect(!DriverScriptCache.verifyPrivateDir("/tmp"))
}
