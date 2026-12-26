/// `al` Relocatable Toolchain Path & Binary Discovery (`compiler.driver.al_paths`).
///
/// Resolves the running `al` executable's canonical directory via macOS `_NSGetExecutablePath`
/// (loaded via `dlsym(RTLD_DEFAULT, "_NSGetExecutablePath")` so Linux builds remain clean) or
/// Linux `readlink("/proc/self/exe", ...)` + `realpath(...)`, and locates:
///   - `std/` root (`AL_STD_DIR`, `<exe_dir>/../share/al/std`, `<exe_dir>/../std`, `~/.local/share/al/std`, Homebrew prefixes)
///   - sibling `al-bench` binary (`<exe_dir>/al-bench` or `build/al-bench`)
///   - `libLLVM` shared library (`AL_LLVM_LIB`, `<exe_dir>/../lib/libLLVM.*`, Homebrew, system)
mod compiler.driver.al_paths

extern "C" {
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
    fun getenv(_ name: Str) -> Str
}

/// Relocatable executable, stdlib, and sibling-tool path resolver.
pub struct DriverPaths {
    private static fun strLength(_ text: Str) -> usize {
        let p = text as *u8
        var n: usize = 0
        while p[n] != 0 limit 4096 {
            n +%= 1
        }
        n
    }

    /// Returns the OS-appropriate `RTLD_DEFAULT` handle (`0` on Linux, `-2` on Darwin).
    pub static fun rtldDefault() -> Str {
        let v: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        v as Str
    }

    /// Returns the host process `char **environ` pointer (or `0` if unavailable) so `posix_spawn` inherits env vars.
    pub static fun resolveProcessEnviron() -> Str {
        let rtld: Str = DriverPaths.rtldDefault()
        if Target.os == .linux {
            let envSym: Str = dlsym(rtld, "environ")
            guard (envSym as u64) != 0 else { return 0 as Str }
            let envPtr = envSym as *u64
            return envPtr[0] as Str
        }
        let getEnvFn: Str = dlsym(rtld, "_NSGetEnviron")
        guard (getEnvFn as u64) != 0 else { return 0 as Str }
        let envPtrAddr: u64 = unsafe { UnsafeRawBuffer.call0(getEnvFn) }
        guard envPtrAddr != 0 else { return 0 as Str }
        let envPtr = envPtrAddr as *u64
        envPtr[0] as Str
    }

    private static fun resolveRawExePath(outBuf: inout Span<u8>) -> usize {
        let rtld: Str = DriverPaths.rtldDefault()
        let maxLen: usize = outBuf.count > 1 ? (outBuf.count -% 1) : 0
        guard maxLen >= 64 else { return 0 }
        if Target.os == .linux {
            let rlFn: Str = dlsym(rtld, "readlink")
            guard (rlFn as u64) != 0 else { return 0 }
            let rl: u64 = unsafe { UnsafeRawBuffer.call3(rlFn, "/proc/self/exe" as u64, outBuf.rawPtr as u64, maxLen as u64) }
            if rl > 0 && rl <= (maxLen as u64) {
                outBuf[rl as usize] = 0
                return rl as usize
            }
            return 0
        }
        let fnPtr: Str = dlsym(rtld, "_NSGetExecutablePath")
        guard (fnPtr as u64) != 0 else { return 0 }
        var szBuf = Span<u32>(stack: 2)
        szBuf[0] = maxLen as u32
        let rc: u64 = unsafe { UnsafeRawBuffer.call2(fnPtr, outBuf.rawPtr as u64, szBuf.rawPtr as u64) }
        rc == 0 ? DriverPaths.strLength(outBuf.ptr) : 0
    }

    /// Writes the canonical executable path of the running `al` binary into `outPath` (`>= 4096` bytes recommended).
    /// Returns byte length (excluding NUL), or `0` if unavailable.
    pub static fun resolveExePath(outPath: inout Span<u8>) -> usize {
        guard outPath.count >= 64 else { return 0 }
        var rawBuf = Span<u8>(stack: 4096)
        guard DriverPaths.resolveRawExePath(&rawBuf) > 0 else { return 0 }
        var realBuf = Span<u8>(stack: 4096)
        let rpFn: Str = dlsym(DriverPaths.rtldDefault(), "realpath")
        let rp: u64 = (rpFn as u64) != 0 ? unsafe { UnsafeRawBuffer.call2(rpFn, rawBuf.rawPtr as u64, realBuf.rawPtr as u64) } : 0
        let srcPtr: Str = rp != 0 ? realBuf.ptr : rawBuf.ptr
        let sp = srcPtr as *u8
        let n: usize = DriverPaths.strLength(srcPtr)
        guard n > 0 && n < outPath.count else { return 0 }
        for i in 0..n {
            outPath[i] = sp[i]
        }
        outPath[n] = 0
        n
    }

    private static fun copyDirSlice(_ srcPtr: Str, outDir: inout Span<u8>) -> usize {
        let sp = srcPtr as *u8
        let fullLen: usize = DriverPaths.strLength(srcPtr)
        var lastSlash: usize = 0
        var hasSlash: bool = false
        for i in 0..fullLen {
            if sp[i] == '/' {
                lastSlash = i
                hasSlash = true
            }
        }
        guard hasSlash && lastSlash < outDir.count else { return 0 }
        let dirLen: usize = lastSlash == 0 ? 1 : lastSlash
        for i in 0..dirLen {
            outDir[i] = sp[i]
        }
        outDir[dirLen] = 0
        dirLen
    }

    /// Writes the canonical directory containing the running `al` executable into `outDir`.
    /// Returns byte length (excluding NUL), or `0` if unavailable.
    pub static fun resolveExeDir(outDir: inout Span<u8>) -> usize {
        guard outDir.count >= 64 else { return 0 }
        var exePath = Span<u8>(stack: 4096)
        guard DriverPaths.resolveExePath(&exePath) > 0 else { return 0 }
        DriverPaths.copyDirSlice(exePath.ptr, &outDir)
    }

    private static fun pathExists(_ path: Str) -> bool {
        let fd: i32 = open(path, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return true
        }
        false
    }

    private static fun joinTwo(_ base: Str, _ suffix: Str, dst: inout Span<u8>) -> usize {
        let bp = base as *u8
        let sp = suffix as *u8
        let bLen: usize = DriverPaths.strLength(base)
        let sLen: usize = DriverPaths.strLength(suffix)
        guard bLen +% sLen +% 1 < dst.count else { return 0 }
        for i in 0..bLen {
            dst[i] = bp[i]
        }
        for j in 0..sLen {
            dst[bLen +% j] = sp[j]
        }
        dst[bLen +% sLen] = 0
        bLen +% sLen
    }

    private static fun probeStdDir(_ dir: Str, outDir: inout Span<u8>) -> usize {
        var probe = Span<u8>(stack: 1024)
        if DriverPaths.joinTwo(dir, "/core/bytes.al", &probe) == 0 {
            return 0
        }
        if !DriverPaths.pathExists(probe.ptr) {
            return 0
        }
        DriverPaths.joinTwo(dir, "", &outDir)
    }

    private static fun probeStdUnderBase(_ base: Str, _ rel: Str, outDir: inout Span<u8>) -> usize {
        var cand = Span<u8>(stack: 1024)
        if DriverPaths.joinTwo(base, rel, &cand) == 0 {
            return 0
        }
        DriverPaths.probeStdDir(cand.ptr, &outDir)
    }

    private static fun resolveStdFromEnvOrCwd(outDir: inout Span<u8>) -> usize {
        let envStd: Str = getenv("AL_STD_DIR")
        if (envStd as u64) != 0 && (envStd as *u8)[0] != 0 {
            let n1: usize = DriverPaths.probeStdDir(envStd, &outDir)
            if n1 > 0 { return n1 }
            let n2: usize = DriverPaths.probeStdUnderBase(envStd, "/std", &outDir)
            if n2 > 0 { return n2 }
        }
        DriverPaths.probeStdDir("std", &outDir)
    }

    private static fun resolveStdFromSystem(outDir: inout Span<u8>) -> usize {
        let envHome: Str = getenv("HOME")
        if (envHome as u64) != 0 && (envHome as *u8)[0] != 0 {
            let nHome: usize = DriverPaths.probeStdUnderBase(envHome, "/.local/share/al/std", &outDir)
            if nHome > 0 { return nHome }
        }
        let nBrew: usize = DriverPaths.probeStdDir("/opt/homebrew/share/al/std", &outDir)
        if nBrew > 0 { return nBrew }
        DriverPaths.probeStdDir("/usr/local/share/al/std", &outDir)
    }

    /// Resolves the `std` directory in priority order:
    /// 1. `AL_STD_DIR` (`<dir>` or `<dir>/std`)
    /// 2. `./std` (in-repo dev workflow)
    /// 3. `<exe_dir>/../share/al/std` (installed relocatable prefix, e.g. `~/.local/bin/al` or Homebrew)
    /// 4. `<exe_dir>/../std` (build/al in a repo checkout run from another cwd)
    /// 5. `$HOME/.local/share/al/std`
    /// 6. `/opt/homebrew/share/al/std` and `/usr/local/share/al/std`
    pub static fun resolveStdDir(outDir: inout Span<u8>) -> usize {
        let n0: usize = DriverPaths.resolveStdFromEnvOrCwd(&outDir)
        if n0 > 0 { return n0 }
        var exeDir = Span<u8>(stack: 1024)
        if DriverPaths.resolveExeDir(&exeDir) > 0 {
            let nShare: usize = DriverPaths.probeStdUnderBase(exeDir.ptr, "/../share/al/std", &outDir)
            if nShare > 0 { return nShare }
            let nRepo: usize = DriverPaths.probeStdUnderBase(exeDir.ptr, "/../std", &outDir)
            if nRepo > 0 { return nRepo }
        }
        DriverPaths.resolveStdFromSystem(&outDir)
    }

    /// Creates a unique private temp path `<tmpdir>/<prefix>_<pid>_<ns><suffix>` in `outPath` (never follows symlinks).
    pub static fun makeUniqueTmpPath(_ prefix: Str, _ suffix: Str, outPath: inout Span<u8>) -> usize {
        let envTmp: Str = getenv("TMPDIR")
        let base: Str = ((envTmp as u64) != 0 && (envTmp as *u8)[0] != 0) ? envTmp : "/tmp"
        var n: usize = DriverPaths.joinTwo(base, "/", &outPath)
        guard n > 0 else { return 0 }
        let p0: usize = DriverPaths.joinTwo(outPath.ptr, prefix, &outPath)
        guard p0 > 0 else { return 0 }
        let rtld: Str = DriverPaths.rtldDefault()
        let pidFn: Str = dlsym(rtld, "getpid")
        let pid: u64 = (pidFn as u64) != 0 ? unsafe { UnsafeRawBuffer.call0(pidFn) } : 0
        var ts = Span<u64>(stack: 2)
        let clkFn: Str = dlsym(rtld, "clock_gettime")
        if (clkFn as u64) != 0 {
            let _c: u64 = unsafe { UnsafeRawBuffer.call2(clkFn, 6, ts.rawPtr as u64) }
        }
        let tag: u64 = (pid *% 1_000_000_007) ^ ts[1] ^ (ts[0] << 17)
        var pos: usize = p0
        if pos +% 20 >= outPath.count { return 0 }
        for d in 0..16 {
            let nib = ((tag >> ((60 -% (d *% 4)) as u64)) & 15) as u8
            outPath[pos] = nib < 10 ? (48 +% nib) : (97 +% (nib -% 10))
            pos +%= 1
        }
        outPath[pos] = 0
        DriverPaths.joinTwo(outPath.ptr, suffix, &outPath)
    }

    private static fun isAsciiLetter(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
    }

    /// Returns `true` iff `name` is a valid package identifier `[A-Za-z_][A-Za-z0-9_-]*` (`1..64` chars).
    pub static fun isValidPkgIdent(_ name: Str) -> bool {
        let p = name as *u8
        let len: usize = DriverPaths.strLength(name)
        guard len >= 1 && len <= 64 && (DriverPaths.isAsciiLetter(p[0]) || p[0] == '_') else { return false }
        for i in 1..len {
            let b: u8 = p[i]
            guard DriverPaths.isAsciiLetter(b) || (b >= '0' && b <= '9') || b == '_' || b == '-' else { return false }
        }
        true
    }

    /// Resolves a sibling tool binary (e.g., `"al-bench"`) next to the running `al` executable.
    pub static fun resolveSiblingBin(_ name: Str, outPath: inout Span<u8>) -> usize {
        var exeDir = Span<u8>(stack: 1024)
        let dLen: usize = DriverPaths.resolveExeDir(&exeDir)
        if dLen == 0 {
            return 0
        }
        var slashName = Span<u8>(stack: 128)
        if DriverPaths.joinTwo("/", name, &slashName) == 0 {
            return 0
        }
        let n: usize = DriverPaths.joinTwo(exeDir.ptr, slashName.ptr, &outPath)
        if n > 0 && DriverPaths.pathExists(outPath.ptr) {
            return n
        }
        0
    }
}
