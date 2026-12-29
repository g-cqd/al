/// `al doctor` Toolchain Diagnostics Command (`compiler.driver.al_doctor`).
///
/// Checks and reports the health of the installed `al` toolchain in human-readable or `--json` form:
///   - `al` executable directory (via `_NSGetExecutablePath` / `/proc/self/exe` + `realpath`)
///   - `std/` standard library root resolution
///   - `libLLVM` dynamic library discovery & loadability
///   - host linker (`/usr/bin/ld` or `/usr/bin/cc`) & macOS SDK presence
///   - sibling `al-bench` binary availability
///   - optional project `al.toml` presence & `[link]`/`[link.macos]`/`[link.linux]` summary
mod compiler.driver.al_doctor

use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_llvm
use compiler.driver.al_llvm_link
use compiler.driver.al_paths

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
    fun dlclose(_ handle: Str) -> i32
}

/// Standalone `al doctor [--json]` & `al --version` CLI handler.
pub struct DriverDoctor {
    private static fun fileExists(_ path: Str) -> bool {
        let fd: i32 = open(path, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return true
        }
        false
    }

    private static fun printCheck(_ label: Str, ok: bool, _ detail: Str) {
        DriverFS.printStr(ok ? "  [ok]   " : "  [fail] ")
        DriverFS.printStr(label)
        DriverFS.printStr(": ")
        DriverFS.printStr(detail)
        DriverFS.printStr("\n")
    }

    private static fun printOptional(_ label: Str, ok: bool, _ detail: Str) {
        DriverFS.printStr(ok ? "  [ok]   " : "  [warn] ")
        DriverFS.printStr(label)
        DriverFS.printStr(": ")
        DriverFS.printStr(detail)
        DriverFS.printStr("\n")
    }

    private static fun checkPlatformSdkAndLinker() -> u32 {
        var fails: u32 = 0
        if Target.os == .linux {
            let hasCc: bool = DriverDoctor.fileExists("/usr/bin/cc") || DriverDoctor.fileExists("/usr/bin/clang")
            DriverDoctor.printCheck("linker", ok: hasCc, hasCc ? "/usr/bin/cc" : "missing /usr/bin/cc")
            if !hasCc { fails +%= 1 }
            return fails
        }
        let hasLd: bool = DriverDoctor.fileExists("/usr/bin/ld")
        DriverDoctor.printCheck("linker", ok: hasLd, hasLd ? "/usr/bin/ld" : "missing /usr/bin/ld")
        if !hasLd { fails +%= 1 }
        let sdk: Str = DriverLlvmLink.findMacOSSdk()
        let hasSdk: bool = DriverDoctor.fileExists(sdk)
        DriverDoctor.printCheck("sdk", ok: hasSdk, hasSdk ? sdk : "missing macOS CommandLineTools/Xcode SDK")
        if !hasSdk { fails +%= 1 }
        fails
    }

    private static fun platformLinkerAndSdkOk() -> bool {
        if Target.os == .linux { return DriverDoctor.fileExists("/usr/bin/cc") || DriverDoctor.fileExists("/usr/bin/clang") }
        DriverDoctor.fileExists("/usr/bin/ld") && DriverDoctor.fileExists(DriverLlvmLink.findMacOSSdk())
    }

    private static fun osName() -> Str { Target.os == .linux ? "linux" : (Target.os == .macOS ? "macos" : "unknown") }

    private static fun archName() -> Str { Target.arch == .arm64 ? "arm64" : (Target.arch == .x86_64 ? "x86_64" : "unknown") }

    private static fun appendRaw(_ s: Str, out: inout Span<u8>, at pos: usize) -> usize {
        let n: usize = DriverFS.strLength(s)
        let p = s as *u8
        var cur: usize = pos
        for i in 0..n {
            if cur +% 1 >= out.count { break }
            out[cur] = p[i]
            cur +%= 1
        }
        if cur < out.count { out[cur] = 0 }
        cur
    }

    private static fun hexNibble(_ v: u8) -> u8 {
        let d: u8 = v & 15
        d < 10 ? (48 +% d) : (87 +% d)
    }

    private static fun appendCtrlEscape(_ b: u8, out: inout Span<u8>, at pos: usize) -> usize {
        if b == 10 { return DriverDoctor.appendRaw("\\n", &out, at: pos) }
        if b == 13 { return DriverDoctor.appendRaw("\\r", &out, at: pos) }
        if b == 9 { return DriverDoctor.appendRaw("\\t", &out, at: pos) }
        var cur: usize = DriverDoctor.appendRaw("\\u00", &out, at: pos)
        if cur +% 2 < out.count {
            out[cur] = DriverDoctor.hexNibble(b >> 4)
            out[cur +% 1] = DriverDoctor.hexNibble(b & 15)
            cur +%= 2
            out[cur] = 0
        }
        cur
    }

    /// Appends `src` as an RFC 8259 JSON-escaped string (without surrounding quotes) into `out[at..)` (zero alloc).
    pub static fun appendJsonEscaped(_ src: Str, out: inout Span<u8>, at pos: usize) -> usize {
        let n: usize = DriverFS.strLength(src)
        let p = src as *u8
        var cur: usize = pos
        for i in 0..n {
            if cur +% 1 >= out.count { break }
            let b: u8 = p[i]
            if b == 34 { cur = DriverDoctor.appendRaw("\\\"", &out, at: cur) }
            else if b == 92 { cur = DriverDoctor.appendRaw("\\\\", &out, at: cur) }
            else if b < 32 { cur = DriverDoctor.appendCtrlEscape(b, &out, at: cur) }
            else { out[cur] = b
                cur +%= 1 }
        }
        if cur < out.count { out[cur] = 0 }
        cur
    }

    /// Formats a compact, RFC 8259-valid `al version --json` payload into `out` (NUL-terminated, zero heap allocs).
    pub static fun formatVersionJson(out: inout Span<u8>) -> usize {
        if out.count == 0 { return 0 }
        out[0] = 0
        var c: usize = DriverDoctor.appendRaw("{\"version\":\"", &out, at: 0)
        c = DriverDoctor.appendJsonEscaped(DriverDoctor.versionString, &out, at: c)
        c = DriverDoctor.appendRaw("\",\"os\":\"", &out, at: c)
        c = DriverDoctor.appendRaw(DriverDoctor.osName(), &out, at: c)
        c = DriverDoctor.appendRaw("\",\"arch\":\"", &out, at: c)
        c = DriverDoctor.appendRaw(DriverDoctor.archName(), &out, at: c)
        DriverDoctor.appendRaw("\"}", &out, at: c)
    }

    /// Formats a compact, RFC 8259-valid `al doctor --json` payload into `out` (NUL-terminated, zero heap allocs).
    pub static fun formatJsonReport(llvmOk: bool, stdOk: bool, linkOk: bool, allOk: bool, _ linkSummary: Str, out: inout Span<u8>) -> usize {
        if out.count == 0 { return 0 }
        out[0] = 0
        var c: usize = DriverDoctor.appendRaw("{\"version\":\"", &out, at: 0)
        c = DriverDoctor.appendJsonEscaped(DriverDoctor.versionString, &out, at: c)
        c = DriverDoctor.appendRaw("\",\"os\":\"", &out, at: c)
        c = DriverDoctor.appendRaw(DriverDoctor.osName(), &out, at: c)
        c = DriverDoctor.appendRaw("\",\"arch\":\"", &out, at: c)
        c = DriverDoctor.appendRaw(DriverDoctor.archName(), &out, at: c)
        c = DriverDoctor.appendRaw("\",\"llvm_ok\":", &out, at: c)
        c = DriverDoctor.appendRaw(llvmOk ? "true" : "false", &out, at: c)
        c = DriverDoctor.appendRaw(",\"std_ok\":", &out, at: c)
        c = DriverDoctor.appendRaw(stdOk ? "true" : "false", &out, at: c)
        c = DriverDoctor.appendRaw(",\"link_ok\":", &out, at: c)
        c = DriverDoctor.appendRaw(linkOk ? "true" : "false", &out, at: c)
        c = DriverDoctor.appendRaw(",\"link_summary\":\"", &out, at: c)
        c = DriverDoctor.appendJsonEscaped(linkSummary, &out, at: c)
        c = DriverDoctor.appendRaw("\",\"ok\":", &out, at: c)
        c = DriverDoctor.appendRaw(allOk ? "true}" : "false}", &out, at: c)
        c
    }

    /// Canonical SemVer + deterministic build tag (`+w101`, updated each wave alongside `al.toml` & annotated git tag `v0.101.0`).
    pub static var versionString: Str { "0.101.0+w101" }

    /// Runs `al doctor --json` and returns `0` when all mandatory checks pass, else `1`.
    pub static fun runDoctorJson() -> i32 {
        var exeDir = Span<u8>(stack: 1024)
        let exeOk: bool = DriverPaths.resolveExeDir(&exeDir) > 0
        var stdDir = Span<u8>(stack: 1024)
        let stdOk: bool = DriverPaths.resolveStdDir(&stdDir) > 0
        let llvmLib: Str = DriverLlvm.openLibLlvm()
        let llvmOk: bool = (llvmLib as u64) != 0
        if llvmOk { let _c: i32 = dlclose(llvmLib) }
        let platOk: bool = DriverDoctor.platformLinkerAndSdkOk()
        var linkSummary = Span<u8>(stack: 512)
        let linkOk: bool = DriverLinkManifest.inspectCwd(&linkSummary) >= 0
        let allOk: bool = exeOk && stdOk && llvmOk && platOk && linkOk
        var jsonBuf = Span<u8>(stack: 1536)
        let _n: usize = DriverDoctor.formatJsonReport(llvmOk: llvmOk, stdOk: stdOk, linkOk: linkOk, allOk: allOk, linkSummary.ptr, &jsonBuf)
        DriverFS.printStr(jsonBuf.ptr)
        DriverFS.printStr("\n")
        allOk ? 0 : 1
    }

    /// Runs `al doctor` and returns `0` if all mandatory toolchain components are healthy, else `1`.
    pub static fun runDoctor() -> i32 {
        DriverFS.printStr("al doctor (al ")
        DriverFS.printStr(DriverDoctor.versionString)
        DriverFS.printStr(")\n")
        var fails: u32 = 0
        var exeDir = Span<u8>(stack: 1024)
        let exeLen: usize = DriverPaths.resolveExeDir(&exeDir)
        DriverDoctor.printCheck("exe-dir", ok: exeLen > 0, exeLen > 0 ? exeDir.ptr : "unresolved")
        if exeLen == 0 { fails +%= 1 }

        var stdDir = Span<u8>(stack: 1024)
        let stdLen: usize = DriverPaths.resolveStdDir(&stdDir)
        DriverDoctor.printCheck("stdlib", ok: stdLen > 0, stdLen > 0 ? stdDir.ptr : "not found (set AL_STD_DIR or install share/al/std)")
        if stdLen == 0 { fails +%= 1 }

        let llvmLib: Str = DriverLlvm.openLibLlvm()
        let hasLlvm: bool = (llvmLib as u64) != 0
        DriverDoctor.printCheck("libLLVM", ok: hasLlvm, hasLlvm ? "loaded via dlopen" : "not found (install llvm@23 or set AL_LLVM_LIB)")
        if hasLlvm {
            let _c: i32 = dlclose(llvmLib)
        } else {
            fails +%= 1
        }

        fails +%= DriverDoctor.checkPlatformSdkAndLinker()

        var benchBuf = Span<u8>(stack: 1024)
        let hasBench: bool = DriverPaths.resolveSiblingBin("al-bench", &benchBuf) > 0
        DriverDoctor.printOptional("al-bench", ok: hasBench, hasBench ? benchBuf.ptr : "not next to `al` (built on demand via `al bench-suite`)")

        let hasManifest: bool = DriverDoctor.fileExists("al.toml")
        DriverDoctor.printOptional("project", ok: hasManifest, hasManifest ? "al.toml detected in cwd" : "no al.toml in cwd")

        var linkSummary = Span<u8>(stack: 512)
        let linkRc: i32 = DriverLinkManifest.inspectCwd(&linkSummary)
        DriverDoctor.printCheck("link", ok: linkRc >= 0, linkSummary.ptr)
        if linkRc < 0 { fails +%= 1 }

        DriverFS.printStr(fails == 0 ? "al doctor: all checks passed\n" : "al doctor: issues detected\n")
        fails == 0 ? 0 : 1
    }

    private static fun hasJsonFlag(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..argc {
            if DriverFS.strEquals(argvPtr[i as usize] as Str, "--json") { return true }
        }
        false
    }

    /// Handles `al doctor [--json]`, `al version [--json]`, `al --version [--json]`, and `al -V`.
    pub static fun tryStandalone(argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "doctor") {
            let argvPtr = argv as *u64
            for i in 2..argc {
                let a = argvPtr[i as usize] as Str
                if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") {
                    DriverFS.printStr("usage: al doctor [--json]  (checks exe-dir, stdlib, libLLVM, linker, SDK, al-bench & al.toml [link])\n")
                    return 0
                }
            }
            return DriverDoctor.hasJsonFlag(argc: argc, argv) ? DriverDoctor.runDoctorJson() : DriverDoctor.runDoctor()
        }
        if DriverFS.strEquals(cmd, "--version") || DriverFS.strEquals(cmd, "-V") || DriverFS.strEquals(cmd, "version") {
            if DriverDoctor.hasJsonFlag(argc: argc, argv) {
                var vBuf = Span<u8>(stack: 256)
                let _vn: usize = DriverDoctor.formatVersionJson(&vBuf)
                DriverFS.printStr(vBuf.ptr)
                DriverFS.printStr("\n")
                return 0
            }
            DriverFS.printStr("al ")
            DriverFS.printStr(DriverDoctor.versionString)
            DriverFS.printStr("\n")
            return 0
        }
        -1
    }
}

test "DriverDoctor formats RFC 8259 JSON, escapes special chars, and checks CWD [link] summary cleanly" {
    expect(DriverFS.strLength(DriverDoctor.versionString) > 0)
    var esc = Span<u8>(stack: 64)
    let en: usize = DriverDoctor.appendJsonEscaped("a\"b\\c\nd\te", &esc, at: 0)
    expect(en == 13 && DriverFS.strEquals(esc.ptr, "a\\\"b\\\\c\\nd\\te"))
    var vBuf = Span<u8>(stack: 256)
    let vn: usize = DriverDoctor.formatVersionJson(&vBuf)
    expect(vn > 25 && vBuf[0] == 123 && vBuf[vn -% 1] == 125)
    var jBuf = Span<u8>(stack: 512)
    let jn: usize = DriverDoctor.formatJsonReport(llvmOk: true, stdOk: true, linkOk: true, allOk: true, "none", &jBuf)
    expect(jn > 60 && jBuf[0] == 123 && jBuf[jn -% 1] == 125)
    var buf = Span<u8>(stack: 256)
    let rc: i32 = DriverLinkManifest.inspectCwd(&buf)
    expect(rc >= 0 && DriverFS.strLength(buf.ptr) > 0)
}
