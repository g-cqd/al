/// `al doctor` Toolchain Diagnostics Command (`compiler.driver.al_doctor`).
///
/// Checks and reports the health of the installed `al` toolchain:
///   - `al` executable directory (via `_NSGetExecutablePath` / `/proc/self/exe` + `realpath`)
///   - `std/` standard library root resolution
///   - `libLLVM` dynamic library discovery & loadability
///   - host linker (`/usr/bin/ld` or `/usr/bin/cc`) & macOS SDK presence
///   - sibling `al-bench` binary availability
///   - optional project `al.toml` presence in current working directory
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

/// Standalone `al doctor` & `al --version` CLI handler.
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

    /// Canonical SemVer + deterministic build tag (`+w89`, updated each wave alongside `al.toml` & annotated git tag `v0.89.0`).
    pub static var versionString: Str { "0.89.0+w89" }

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

    /// Handles `al doctor`, `al --version`, and `al -V` standalone commands.
    pub static fun tryStandalone(argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "doctor") {
            let argvPtr = argv as *u64
            for i in 2..argc {
                let a = argvPtr[i as usize] as Str
                if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") {
                    DriverFS.printStr("usage: al doctor  (checks exe-dir, stdlib, libLLVM, linker, SDK, al-bench & al.toml [link])\n")
                    return 0
                }
            }
            return DriverDoctor.runDoctor()
        }
        if DriverFS.strEquals(cmd, "--version") || DriverFS.strEquals(cmd, "-V") || DriverFS.strEquals(cmd, "version") {
            DriverFS.printStr("al ")
            DriverFS.printStr(DriverDoctor.versionString)
            DriverFS.printStr("\n")
            return 0
        }
        -1
    }
}

test "DriverDoctor reports non-empty versionString and checks CWD [link] summary cleanly" {
    expect(DriverFS.strLength(DriverDoctor.versionString) > 0)
    var buf = Span<u8>(stack: 256)
    let rc: i32 = DriverLinkManifest.inspectCwd(&buf)
    expect(rc >= 0 && DriverFS.strLength(buf.ptr) > 0)
}
