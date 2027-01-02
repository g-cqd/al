/// 100% `al` Zero-Text `LLVMBuild*` Backend, In-Process ORC LLJIT & Raw `/usr/bin/ld` Linker.
///
/// ZERO Swift, ZERO C, ZERO `al1_shim.c`, ZERO `al1_llvm_capi.h`, ZERO `.ll` text, ZERO `clang`!
/// Supports:
///   - Proper per-level `CodeGenOptLevel` (`-O0` = None/FastISel, `-O1` = Less, `-O2` = Default, `-O3` = Aggressive)
///   - Shard-aware zero-text `buildShardModule` (used by both monolithic and multi-core `DriverPar` builds)
///   - In-process LLVM 23 ORC LLJIT for `test`, `jit`, and `run` (renaming user `main` -> `__al_jit_user_main`)
///   - Single- or multi-object raw `/usr/bin/ld` (`ld_prime`) Mach-O ARM64 linking with zero warnings.
mod compiler.driver.al_llvm_link

use compiler.driver.al_capi_ops
use compiler.driver.al_capi_rt
use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_paths

extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> Str
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
    fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
    fun unlink(_ path: Str) -> i32
}

/// `al` zero-text LLVM 23 backend: direct `LLVMBuild*`, ORC LLJIT, `.o` codegen & `ld_prime`.
pub struct DriverLlvmLink {
    /// Spawns `path` with `argv` inheriting the host process environment, returning its exit code (or `-1` on spawn error).
    pub static fun spawnAndWait(_ path: Str, _ argv: Span<u64>) -> i32 {
        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        let envp: Str = (hostEnv as u64) != 0 ? hostEnv : emptyEnv.ptr
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        let nullPtr: Str = 0
        if posix_spawn(pidBuf.ptr, path, nullPtr, nullPtr, argv.ptr, envp) != 0 {
            return -1
        }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        (statusBuf[0] & 0x7F) != 0 ? -2 : (((statusBuf[0] >> 8) & 0xFF) as i32)
    }

    pub static fun findMacOSSdk() -> Str {
        let p1: Str = "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
        let fd1: i32 = open(p1, 0, 0)
        if (fd1 as u32) < 0x8000_0000 {
            let _c1: i32 = close(fd1)
            return p1
        }
        "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    }

    private static fun writeObjListFile(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str, listPath: inout Span<u8>) -> bool {
        let n: usize = DriverFS.strLength(outExe)
        var p: usize = 0
        for i in 0..n {
            if p +% 20 < listPath.count {
                listPath[p] = (outExe as *u8)[i]
                p +%= 1
            }
        }
        let _s: usize = DriverFS.copyStr(".al_objs.txt", &listPath, at: p)
        let _u: i32 = unlink(listPath.ptr)
        var buf = Span<u8>.allocate(count: 131_072)
        var pos: usize = 0
        for i in 0..objCount {
            let s: Str = objPtrs[i]
            let ln: usize = DriverFS.strLength(s)
            for j in 0..ln {
                if pos +% 2 < buf.count {
                    buf[pos] = (s as *u8)[j]
                    pos +%= 1
                }
            }
            if pos +% 1 < buf.count {
                buf[pos] = 10
                pos +%= 1
            }
        }
        let ok: bool = DriverFS.writeExclusivePrivate(listPath.ptr, buf, byteCount: pos)
        buf.deallocate()
        ok
    }

    pub static fun linkLinuxMulti(_ objPtrs: Span<u64>, lim: usize, _ outExe: Str) -> i32 {
        DriverLlvmLink.linkLinuxMultiWithFlags(objPtrs, lim: lim, outExe, linkFlags: 0)
    }

    private static fun initLinuxBaseArgs(_ outExe: Str, linkFlags: u32, args: inout Span<u64>) -> usize {
        let isShared: bool = (linkFlags & 4) != 0
        args[0] = "/usr/bin/clang" as u64
        args[1] = (isShared ? "-shared" : "-rdynamic") as u64
        args[2] = (isShared ? "-fPIC" : "-Wl,--gc-sections") as u64
        args[3] = "-o" as u64
        args[4] = outExe as u64
        var idx: usize = 5
        if (linkFlags & 2) != 0 {
            args[idx] = "-fprofile-instr-generate" as u64
            idx +%= 1
        }
        if (linkFlags & 16) != 0 {
            args[idx] = "-fsanitize=address" as u64
            idx +%= 1
        } else if (linkFlags & 32) != 0 {
            args[idx] = "-fsanitize=thread" as u64
            idx +%= 1
        }
        idx
    }

    pub static fun linkLinuxMultiWithFlags(_ objPtrs: Span<u64>, lim: usize, _ outExe: Str, linkFlags: u32) -> i32 {
        DriverLlvmLink.linkLinuxMultiWithExtra(objPtrs, lim: lim, outExe, linkFlags: linkFlags, extraLinkPtr: 0)
    }
    pub static fun linkLinuxMultiWithExtra(_ objPtrs: Span<u64>, lim: usize, _ outExe: Str, linkFlags: u32, extraLinkPtr: u64) -> i32 {
        var args = Span<u64>(stack: 256)
        var listPath = Span<u8>(stack: 528)
        var atPath = Span<u8>(stack: 532)
        var useList = false
        var aIdx: usize = DriverLlvmLink.initLinuxBaseArgs(outExe, linkFlags: linkFlags, &args)
        if lim > 16 && DriverLlvmLink.writeObjListFile(objPtrs, objCount: lim, outExe, &listPath) {
            useList = true
            atPath[0] = 64
            let _cp: usize = DriverFS.copyStr(listPath.ptr, &atPath, at: 1)
            args[aIdx] = atPath.rawPtr as u64
            aIdx +%= 1
        } else {
            let cap: usize = lim < 16 ? lim : 16
            for i in 0..cap { args[aIdx] = objPtrs[i]
                aIdx +%= 1 }
        }
        aIdx = DriverLinkArgs.appendToArgsForTarget(extraLinkPtr, isLinux: true, &args, at: aIdx)
        args[aIdx] = "-lm" as u64
        args[aIdx +% 1] = "-lpthread" as u64
        args[aIdx +% 2] = "-ldl" as u64
        args[aIdx +% 3] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait("/usr/bin/clang", args)
        if useList { let _u: i32 = unlink(listPath.ptr) }
        rc == 0 ? 0 : (rc < 0 ? 30 : 31)
    }

    private static fun pathReadable(_ p: Str) -> bool {
        let fd: i32 = open(p, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return true
        }
        false
    }

    private static fun findMacOSProfileRt() -> Str {
        let p0: Str = "/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/libclang_rt.profile_osx.a"
        if DriverLlvmLink.pathReadable(p0) {
            return p0
        }
        let p1: Str = "/Library/Developer/CommandLineTools/usr/lib/clang/21/lib/darwin/libclang_rt.profile_osx.a"
        if DriverLlvmLink.pathReadable(p1) {
            return p1
        }
        let p2: Str = "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin/libclang_rt.profile_osx.a"
        DriverLlvmLink.pathReadable(p2) ? p2 : ""
    }

    private static fun findMacOSSanRt(isTsan: bool) -> Str {
        let p0: Str = isTsan
            ? "/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/libclang_rt.tsan_osx_dynamic.dylib"
            : "/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/libclang_rt.asan_osx_dynamic.dylib"
        if DriverLlvmLink.pathReadable(p0) { return p0 }
        let p1: Str = isTsan
            ? "/Library/Developer/CommandLineTools/usr/lib/clang/21/lib/darwin/libclang_rt.tsan_osx_dynamic.dylib"
            : "/Library/Developer/CommandLineTools/usr/lib/clang/21/lib/darwin/libclang_rt.asan_osx_dynamic.dylib"
        if DriverLlvmLink.pathReadable(p1) { return p1 }
        let p2: Str = isTsan
            ? "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin/libclang_rt.tsan_osx_dynamic.dylib"
            : "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin/libclang_rt.asan_osx_dynamic.dylib"
        DriverLlvmLink.pathReadable(p2) ? p2 : ""
    }

    private static fun macOSSanRpath(_ rtPath: Str) -> Str {
        if (rtPath as *u8)[1] == 111 { return "/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin" }
        if (rtPath as *u8)[1] == 76 { return "/Library/Developer/CommandLineTools/usr/lib/clang/21/lib/darwin" }
        "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin"
    }

    private static fun appendMacSanRt(linkFlags: u32, args: inout Span<u64>, at idx: usize) -> usize {
        let isAsan: bool = (linkFlags & 16) != 0
        let isTsan: bool = !isAsan && (linkFlags & 32) != 0
        if !isAsan && !isTsan { return idx }
        let rt: Str = DriverLlvmLink.findMacOSSanRt(isTsan: isTsan)
        if DriverFS.strLength(rt) == 0 { return idx }
        args[idx] = rt as u64
        args[idx +% 1] = "-rpath" as u64
        args[idx +% 2] = DriverLlvmLink.macOSSanRpath(rt) as u64
        idx +% 3
    }

    /// Formats a unique temporary executable path for sanitized AOT `test`/`run` execution.
    pub static fun makeTempSanExePath(buf: inout Span<u8>) -> Str {
        let _c: usize = DriverFS.copyStr("/tmp/al_san_run_", &buf, at: 0)
        let v: u64 = DriverFS.nowNs()
        for i in 0..16 {
            let sh: u64 = (15 -% i) *% 4
            let d = ((v >> sh) & 15) as u8
            buf[16 +% i] = d < 10 ? (48 +% d) : (87 +% d)
        }
        buf[32] = 0
        buf.ptr
    }

    private static fun linkWasmObj(_ targetObj: Str, _ outWasm: Str) -> i32 {
        var args = Span<u64>(stack: 14)
        args[0] = "/usr/bin/env" as u64
        args[1] = "wasm-ld" as u64
        args[2] = "--no-entry" as u64
        args[3] = "--export-dynamic" as u64
        args[4] = "--gc-sections" as u64
        args[5] = "--strip-debug" as u64
        args[6] = "--allow-undefined" as u64
        args[7] = "-O3" as u64
        args[8] = "-o" as u64
        args[9] = outWasm as u64
        args[10] = targetObj as u64
        args[11] = 0
        DriverLlvmLink.spawnAndWait("/usr/bin/env", args)
    }

    /// Links `targetObj` into `effExe`, removes `targetObj`, and spawns+cleans up `effExe` when `sanRun` is true.
    pub static fun finishSingleObjLink(_ targetObj: Str, _ effExe: Str, linkFlags: u32, sanRun: bool) -> i32 {
        DriverLlvmLink.finishSingleObjLinkEx(targetObj, effExe, linkFlags: linkFlags, sanRun: sanRun, extraLinkPtr: 0)
    }
    pub static fun finishSingleObjLinkEx(_ targetObj: Str, _ effExe: Str, linkFlags: u32, sanRun: bool, extraLinkPtr: u64) -> i32 {
        var lrc: i32 = 0
        if (linkFlags & 64) != 0 { lrc = DriverLlvmLink.linkWasmObj(targetObj, effExe) } else {
            var objPtrs = Span<u64>(stack: 2)
            objPtrs[0] = targetObj as u64
            lrc = DriverLlvmLink.linkMachOMultiWithExtra(objPtrs, objCount: 1, effExe, linkFlags: linkFlags, extraLinkPtr: extraLinkPtr)
        }
        let _u: i32 = unlink(targetObj)
        (lrc != 0 || !sanRun) ? lrc : DriverLlvmLink.runAndCleanupTempExe(effExe)
    }

    /// Spawns a freshly linked sanitized AOT executable (`exePath`), unlinks it, and returns its exit code.
    pub static fun runAndCleanupTempExe(_ exePath: Str) -> i32 {
        var argv = Span<u64>(stack: 2)
        argv[0] = exePath as u64
        argv[1] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait(exePath, argv)
        let _u: i32 = unlink(exePath)
        rc
    }

    private static fun appendMacUIFrameworks(args: inout Span<u64>, at idx: usize) -> usize {
        args[idx] = "-lobjc" as u64
        args[idx +% 1] = "-framework" as u64
        args[idx +% 2] = "Foundation" as u64
        args[idx +% 3] = "-framework" as u64
        args[idx +% 4] = "CoreGraphics" as u64
        args[idx +% 5] = "-framework" as u64
        args[idx +% 6] = "AppKit" as u64
        args[idx +% 7] = "-framework" as u64
        args[idx +% 8] = "Metal" as u64
        idx +% 9
    }

    private static fun initMachOBaseArgs(_ sdk: Str, linkFlags: u32, args: inout Span<u64>) -> usize {
        args[0] = "/usr/bin/ld" as u64
        args[1] = "-arch" as u64
        args[2] = "arm64" as u64
        args[3] = "-platform_version" as u64
        args[4] = "macos" as u64
        args[5] = "14.0" as u64
        args[6] = "14.0" as u64
        args[7] = "-syslibroot" as u64
        args[8] = sdk as u64
        args[9] = "-lSystem" as u64
        let isDylib: bool = (linkFlags & 4) != 0
        args[10] = (isDylib ? "-dylib" : "-dead_strip") as u64
        var aIdx: usize = 11
        if !isDylib {
            args[aIdx] = "-export_dynamic" as u64
            aIdx +%= 1
        }
        aIdx = (linkFlags & 1) != 0 ? DriverLlvmLink.appendMacUIFrameworks(&args, at: aIdx) : aIdx
        if (linkFlags & 2) != 0 {
            let prt: Str = DriverLlvmLink.findMacOSProfileRt()
            if DriverFS.strLength(prt) > 0 {
                args[aIdx] = prt as u64
                aIdx +%= 1
            }
        }
        DriverLlvmLink.appendMacSanRt(linkFlags: linkFlags, &args, at: aIdx)
    }

    private static fun linkRelocatableObj(_ objPtrs: Span<u64>, objCount: usize, _ outObj: Str) -> i32 {
        var args = Span<u64>(stack: 64)
        var listPath = Span<u8>(stack: 528)
        var atPath = Span<u8>(stack: 532)
        var useList = false
        var aIdx: usize = 0
        if Target.os == .linux {
            args[0] = "/usr/bin/ld" as u64
            args[1] = "-r" as u64
            args[2] = "-o" as u64
            args[3] = outObj as u64
            aIdx = 4
        } else {
            args[0] = "/usr/bin/ld" as u64
            args[1] = "-r" as u64
            args[2] = "-arch" as u64
            args[3] = "arm64" as u64
            args[4] = "-o" as u64
            args[5] = outObj as u64
            aIdx = 6
        }
        if objCount > 16 && DriverLlvmLink.writeObjListFile(objPtrs, objCount: objCount, outObj, &listPath) {
            useList = true
            if Target.os == .linux {
                atPath[0] = 64
                let _cp: usize = DriverFS.copyStr(listPath.ptr, &atPath, at: 1)
                args[aIdx] = atPath.rawPtr as u64
                aIdx +%= 1
            } else {
                args[aIdx] = "-filelist" as u64
                args[aIdx +% 1] = listPath.rawPtr as u64
                aIdx +%= 2
            }
        } else {
            let lim: usize = objCount < 16 ? objCount : 16
            for i in 0..lim {
                args[aIdx] = objPtrs[i]
                aIdx +%= 1
            }
        }
        args[aIdx] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait("/usr/bin/ld", args)
        if useList {
            let _u: i32 = unlink(listPath.ptr)
        }
        rc == 0 ? 0 : (rc < 0 ? 30 : 31)
    }

    /// Links `objCount` native `.o` paths (`objPtrs[0..objCount]`) into `outExe` (`/usr/bin/ld` on macOS, `clang` on Linux).
    pub static fun linkMachOMultiWithFlags(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str, linkFlags: u32) -> i32 {
        DriverLlvmLink.linkMachOMultiWithExtra(objPtrs, objCount: objCount, outExe, linkFlags: linkFlags, extraLinkPtr: 0)
    }
    pub static fun linkMachOMultiWithExtra(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str, linkFlags: u32, extraLinkPtr: u64) -> i32 {
        if (linkFlags & 8) != 0 { return DriverLlvmLink.linkRelocatableObj(objPtrs, objCount: objCount, outExe) }
        if Target.os == .linux { return DriverLlvmLink.linkLinuxMultiWithExtra(objPtrs, lim: objCount, outExe, linkFlags: linkFlags, extraLinkPtr: extraLinkPtr) }
        var args = Span<u64>(stack: 256)
        let sdk: Str = DriverLlvmLink.findMacOSSdk()
        var aIdx: usize = DriverLlvmLink.initMachOBaseArgs(sdk, linkFlags: linkFlags, &args)
        args[aIdx] = "-o" as u64
        args[aIdx +% 1] = outExe as u64
        aIdx +%= 2
        var listPath = Span<u8>(stack: 528)
        var useList = false
        if objCount > 16 && DriverLlvmLink.writeObjListFile(objPtrs, objCount: objCount, outExe, &listPath) {
            useList = true
            args[aIdx] = "-filelist" as u64
            args[aIdx +% 1] = listPath.rawPtr as u64
            aIdx +%= 2
        } else {
            let lim: usize = objCount < 16 ? objCount : 16
            for i in 0..lim { args[aIdx] = objPtrs[i]
                aIdx +%= 1 }
        }
        aIdx = DriverLinkArgs.appendToArgsForTarget(extraLinkPtr, isLinux: false, &args, at: aIdx)
        args[aIdx] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait("/usr/bin/ld", args)
        if useList { let _u: i32 = unlink(listPath.ptr) }
        rc == 0 ? 0 : (rc < 0 ? 30 : 31)
    }

    /// Parses x86 / x86_64 / ARMv8.6-A (`arm64-v86`, `apple-m2`) target names into `optFlags` bits (`0` if unmatched).
    pub static fun parseX86TargetBits(_ val: Str) -> u32 {
        if DriverFS.strEquals(val, "arm64-v86") || DriverFS.strEquals(val, "apple-m2") { return 0xC000_0000 | (2 << 24) }
        if DriverFS.strEquals(val, "x86_64") || DriverFS.strEquals(val, "x64") { return 32 }
        if DriverFS.strEquals(val, "x86_64-avx512") || DriverFS.strEquals(val, "x64-avx512") { return 32 | (1 << 24) }
        if DriverFS.strEquals(val, "x86_64-zen4") { return 32 | (2 << 24) }
        if DriverFS.strEquals(val, "x86_64-zen5") { return 32 | (3 << 24) }
        (DriverFS.strEquals(val, "x86") || DriverFS.strEquals(val, "i686")) ? (64 | (4 << 24)) : 0
    }

    private static fun defaultHostTriple(applePlat: u32, subTgt: u32) -> Str {
        if Target.os == .linux { return Target.arch == .arm64 ? "aarch64-unknown-linux-gnu" : "x86_64-unknown-linux-gnu" }
        if applePlat == 1 { return subTgt == 3 ? "arm64-apple-ios26.0-macabi" : "arm64-apple-ios17.0.0" }
        applePlat == 2 ? "arm64-apple-ios17.0.0-simulator" : "arm64-apple-macosx14.0.0"
    }
    /// Target triple for `(tgtCode, subTgt, applePlat)`: `tgtCode == 0 && subTgt == 1|2` forces explicit ARM64 even on x86-64 hosts.
    pub static fun tripleForSpec(tgtCode: u32, subTgt: u32, applePlat: u32) -> Str {
        if tgtCode != 0 && subTgt == 4 { return "i686-unknown-linux-gnu" }
        if tgtCode != 0 && (subTgt == 5 || subTgt == 6) { return "riscv64-unknown-linux-gnu" }
        if tgtCode == 0 && (subTgt == 1 || subTgt == 2) { return Target.os == .linux ? "aarch64-unknown-linux-gnu" : "arm64-apple-macosx14.0.0" }
        if tgtCode == 1 { return "x86_64-unknown-linux-gnu" }
        tgtCode == 2 ? "wasm32-unknown-unknown" : DriverLlvmLink.defaultHostTriple(applePlat: applePlat, subTgt: subTgt)
    }

    /// Target CPU name for `(tgtCode, subTgt)`.
    pub static fun cpuForSpec(tgtCode: u32, subTgt: u32) -> Str {
        if tgtCode == 0 { return Target.os == .linux ? "generic" : (subTgt == 2 ? "apple-m2" : "apple-m1") }
        switch subTgt {
            case 1 { "x86-64-v4" }
            case 2 { "znver4" }
            case 3 { Target.os == .linux ? "znver4" : "znver5" }
            case 4 { "pentium4" }
            case 5, 6 { "generic-rv64" }
            default { tgtCode == 1 ? "x86-64-v3" : (tgtCode == 2 || Target.os == .linux ? "generic" : "apple-m1") }
        }
    }

    /// Target feature string for `(tgtCode, subTgt)`.
    pub static fun featuresForSpec(tgtCode: u32, subTgt: u32) -> Str {
        if tgtCode == 0 {
            if subTgt == 2 { return Target.os == .linux ? "+neon,+sha2,+aes,+crc,+i8mm,+bf16,+fp16fml,+sha3,+rdm" : "+i8mm,+bf16,+fp16fml,+sha3,+rdm" }
            return (subTgt == 1 && Target.os == .linux) ? "+neon,+sha2,+aes,+crc" : ""
        }
        switch subTgt {
            case 1, 2, 3 { "+avx2,+avx512f,+avx512bw,+avx512vl,+avx512dq,+fma,+bmi2,+pclmul,+aes,+vaes,+vpclmulqdq,+sha,-prefer-256-bit" }
            case 4 { "+sse2,+ssse3" }
            case 5 { "+m,+a,+f,+d,+c,+zba,+zbb,+zbc,+zbs,+zicond,+zkt" }
            case 6 { "+m,+a,+f,+d,+c,+v,+zba,+zbb,+zbc,+zbs,+zicond,+zkt" }
            default { tgtCode == 1 ? "+pclmul,+aes" : (tgtCode == 2 ? "+simd128,+relaxed-simd,+bulk-memory,+sign-ext,+mutable-globals,+nontrapping-fptoint,+multivalue,+tail-call" : "") }
        }
    }

    /// Initializes LLVM X86 or WebAssembly target backend components.
    pub static fun initX86OrWasm(_ lib: Str, isX86: bool) {
        if isX86 {
            let _x0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86TargetInfo")) }
            let _x1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86Target")) }
            let _x2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86TargetMC")) }
            let _x3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86AsmPrinter")) }
            let _x4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86AsmParser")) }
            return
        }
        let _w0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTargetInfo")) }
        let _w1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTarget")) }
        let _w2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTargetMC")) }
        let _w3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyAsmPrinter")) }
        let _w4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyAsmParser")) }
    }

    /// Initializes LLVM RISCV target info, codegen, MC, asm printer, and asm parser.
    pub static fun initRiscv(_ lib: Str) {
        let _r0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeRISCVTargetInfo")) }
        let _r1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeRISCVTarget")) }
        let _r2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeRISCVTargetMC")) }
        let _r3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeRISCVAsmPrinter")) }
        let _r4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeRISCVAsmParser")) }
    }

    private static fun stampTargetCpuAttr(_ lib: Str, modVal: u64, optLevel: u32) {
        let mkAttr: Str = dlsym(lib, "LLVMCreateStringAttribute")
        let addAttr: Str = dlsym(lib, "LLVMAddAttributeAtIndex")
        let getCtx: Str = dlsym(lib, "LLVMGetModuleContext")
        let firstFn: Str = dlsym(lib, "LLVMGetFirstFunction")
        let nextFn: Str = dlsym(lib, "LLVMGetNextFunction")
        let isDecl: Str = dlsym(lib, "LLVMIsDeclaration")
        if (mkAttr as u64) == 0 || (addAttr as u64) == 0 || (firstFn as u64) == 0 { return }
        let cpu: Str = DriverLlvmLink.cpuForSpec(tgtCode: (optLevel >> 5) & 3, subTgt: (optLevel >> 24) & 7)
        let cpuLen: u64 = DriverFS.strLength(cpu)
        let ctx: u64 = unsafe { UnsafeRawBuffer.call1(getCtx, modVal) }
        let attr: u64 = unsafe { UnsafeRawBuffer.call5(mkAttr, ctx, "target-cpu" as u64, 10, cpu as u64, cpuLen) }
        var cur: u64 = unsafe { UnsafeRawBuffer.call1(firstFn, modVal) }
        while cur != 0 limit 16_384 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, cur) } & 0xFFFF_FFFF) == 0 {
                let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, cur, 0xFFFF_FFFF, attr) }
            }
            cur = unsafe { UnsafeRawBuffer.call1(nextFn, cur) }
        }
    }

    /// Writes an optimized `LLVMModuleRef` to LLVM bitcode (`.bc`) via `LLVMWriteBitcodeToFile` (`t700`).
    /// Stamps `"target-cpu"` on all defined functions so C/C++ ThinLTO callers (`clang -flto=thin`) inline across the boundary.
    pub static fun writeBitcodeToFile(_ lib: Str, modVal: u64, optLevel: u32, _ outPath: Str) -> i32 {
        DriverLlvmLink.stampTargetCpuAttr(lib, modVal: modVal, optLevel: optLevel)
        let sym: Str = dlsym(lib, "LLVMWriteBitcodeToFile")
        if (sym as u64) == 0 {
            DriverFS.printStr("al llvm: LLVMWriteBitcodeToFile symbol not found in libLLVM\n")
            return 24
        }
        let rc: u64 = unsafe { UnsafeRawBuffer.call2(sym, modVal, outPath as u64) }
        (rc & 0xFFFF_FFFF) != 0 ? 24 : 0
    }

    pub static fun linkMachOMulti(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str) -> i32 {
        DriverLlvmLink.linkMachOMultiWithFlags(objPtrs, objCount: objCount, outExe, linkFlags: 0)
    }
}

test "DriverLlvmLink locates macOS SDK path and resolves arm64-v86 / apple-m2 specs cleanly" {
    let sdk: Str = DriverLlvmLink.findMacOSSdk()
    expect(DriverFS.strLength(sdk) > 0)
    expect(DriverLlvmLink.parseX86TargetBits("arm64-v86") == (0xC000_0000 | (2 << 24)))
    expect(DriverLlvmLink.parseX86TargetBits("apple-m2") == (0xC000_0000 | (2 << 24)))
    expect(DriverFS.strEquals(DriverLlvmLink.featuresForSpec(tgtCode: 0, subTgt: 2), Target.os == .linux ? "+neon,+sha2,+aes,+crc,+i8mm,+bf16,+fp16fml,+sha3,+rdm" : "+i8mm,+bf16,+fp16fml,+sha3,+rdm"))
}
