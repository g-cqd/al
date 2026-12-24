/// `al` Manifest-Driven Project Lifecycle (`al new`, `al init`, `al clean`, zero-arg `al build|run|test|verify|check|lint`).
///
/// Reads `[package]` metadata (`name`, `version`, `entry`) from `al.toml` and dispatches
/// standard project workflows cleanly without requiring explicit source file paths on every invocation.
mod compiler.driver.al_project

use compiler.driver.al_fs
use compiler.driver.al_llvm_link

native fun mkdir(_ path: Str, _ mode: i32) -> i32

/// `al.toml` project manifest parser and developer lifecycle CLI driver.
pub struct DriverProject {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun isValueFlag(_ prev: Str) -> bool {
        DriverFS.strEquals(prev, "-o") || DriverFS.strEquals(prev, "--target")
            || DriverFS.strEquals(prev, "--cache") || DriverFS.strEquals(prev, "--filter")
            || DriverFS.strEquals(prev, "--timeout") || DriverFS.strEquals(prev, "--message-format")
            || DriverFS.strEquals(prev, "--color") || DriverFS.strEquals(prev, "--min-os")
            || DriverFS.strEquals(prev, "--sanitize") || DriverFS.strEquals(prev, "--seed")
    }

    private static fun hasAlArg(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..argc {
            let a = argvPtr[i as usize] as Str
            let ap = a as *u8
            if ap[0] != 0 && ap[0] != '-' && !DriverProject.isValueFlag(argvPtr[(i -% 1) as usize] as Str) {
                return true
            }
        }
        false
    }

    private static fun matchKeyAt(_ buf: Span<u8>, at: usize, _ key: Span<u8>) -> bool {
        guard at +% key.count <= buf.count else { return false }
        for i in 0..key.count {
            if buf[at +% i] != key[i] {
                return false
            }
        }
        true
    }

    private static fun skipHorizWs(_ buf: Span<u8>, from: usize, eol: usize) -> usize {
        var p: usize = from
        for p < eol && (buf[p] == ' ' || buf[p] == '\t') limit 256 {
            p +%= 1
        }
        p
    }

    private static fun extractQuotedAt(_ buf: Span<u8>, from: usize, eol: usize, out: inout Span<u8>) -> usize {
        var p: usize = DriverProject.skipHorizWs(buf, from: from, eol: eol)
        guard p < eol && buf[p] == '=' else { return 0 }
        p = DriverProject.skipHorizWs(buf, from: p +% 1, eol: eol)
        guard p < eol && buf[p] == '"' else { return 0 }
        p +%= 1
        var o: usize = 0
        for p < eol && buf[p] != '"' && o +% 1 < out.count limit 512 {
            out[o] = buf[p]
            o +%= 1
            p +%= 1
        }
        out[o] = 0
        o
    }

    /// Extracts a quoted string value for `key` (e.g. `b"name"`, `b"version"`, `b"entry"`)
    /// from the `[package]` section of `al.toml` bytes `buf`. Returns byte length (excluding NUL).
    pub static fun extractPackageField(_ buf: Span<u8>, _ key: Span<u8>, out: inout Span<u8>) -> usize {
        var cur: usize = 0
        var inPkg: bool = true
        for cur < buf.count limit 65_536 {
            var eol: usize = cur
            for eol < buf.count && buf[eol] != '\n' limit 4096 {
                eol +%= 1
            }
            let lo: usize = DriverProject.skipHorizWs(buf, from: cur, eol: eol)
            if lo < eol && buf[lo] == '[' {
                inPkg = DriverProject.matchKeyAt(buf, at: lo, b"[package]")
            } else if inPkg && DriverProject.matchKeyAt(buf, at: lo, key) {
                let got: usize = DriverProject.extractQuotedAt(buf, from: lo +% key.count, eol: eol, &out)
                if got > 0 {
                    return got
                }
            }
            cur = eol < buf.count ? (eol +% 1) : buf.count
        }
        0
    }

    /// Reads `al.toml` from cwd and resolves `name`, `version`, and `entry` (defaulting to `"app"`, `"0.1.0"`, `"src/main.al"`).
    pub static fun readManifest(nameOut: inout Span<u8>, verOut: inout Span<u8>, entryOut: inout Span<u8>) -> bool {
        var buf = Span<u8>(stack: 8192)
        let n: usize = DriverFS.readFileInto("al.toml", &buf, at: 0)
        guard n != 0xFFFF_FFFF && n > 0 && n <= buf.count else { return false }
        let sl: Span<u8> = buf[0..n]
        if DriverProject.extractPackageField(sl, b"name", &nameOut) == 0 {
            let _c: usize = DriverFS.copyStr("app", &nameOut, at: 0)
        }
        if DriverProject.extractPackageField(sl, b"version", &verOut) == 0 {
            let _c: usize = DriverFS.copyStr("0.1.0", &verOut, at: 0)
        }
        if DriverProject.extractPackageField(sl, b"entry", &entryOut) == 0 {
            let _c: usize = DriverFS.copyStr("src/main.al", &entryOut, at: 0)
        }
        true
    }

    private static fun joinPath(_ dirPrefix: Str, _ rel: Str, out: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if DriverFS.strLength(dirPrefix) > 0 {
            DriverProject.putStr(dirPrefix, &out, &pos)
            DriverProject.putStr("/", &out, &pos)
        }
        DriverProject.putStr(rel, &out, &pos)
    }

    private static fun writeTemplateSource(_ dirPrefix: Str, _ pkgName: Str, isLib: bool) -> bool {
        var src = Span<u8>(stack: 1024)
        var sp = Span<usize>(stack: 1)
        sp[0] = 0
        DriverProject.putStr("proven mod ", &src, &sp)
        DriverProject.putStr(pkgName, &src, &sp)
        if isLib {
            DriverProject.putStr(".lib\n\n/// Adds two bounded integers.\npub fun add(_ a: i64, _ b: i64) -> i64\nspec {\n    requires a >= 0 && a <= 1_000_000 && b >= 0 && b <= 1_000_000\n    ensures result == a + b\n} {\n    a + b\n}\n\ntest \"add works\" {\n    expect(add(2, 3) == 5)\n}\n", &src, &sp)
        } else {
            DriverProject.putStr(".main\n\nuse al.std.io.stdio\n\n/// Doubles a bounded integer.\npub fun twice(_ x: i64) -> i64\nspec {\n    requires x >= 0 && x <= 1_000_000\n    ensures result == x + x\n} {\n    x + x\n}\n\npub fun main() -> i32 {\n    IO.println(\"Hello from ", &src, &sp)
            DriverProject.putStr(pkgName, &src, &sp)
            DriverProject.putStr("!\")\n    twice(21) == 42 ? 0 : 1\n}\n\ntest \"twice works\" {\n    expect(twice(21) == 42)\n}\n", &src, &sp)
        }
        var pathBuf = Span<u8>(stack: 512)
        DriverProject.joinPath(dirPrefix, isLib ? "src/lib.al" : "src/main.al", &pathBuf)
        DriverFS.writeFile(pathBuf.ptr, src, byteCount: sp[0])
    }

    private static fun writeProjectFiles(_ dirPrefix: Str, _ pkgName: Str, isLib: bool) -> bool {
        var pathBuf = Span<u8>(stack: 512)
        if DriverFS.strLength(dirPrefix) > 0 {
            let _m0: i32 = mkdir(dirPrefix, 493)
        }
        DriverProject.joinPath(dirPrefix, "src", &pathBuf)
        let _m1: i32 = mkdir(pathBuf.ptr, 493)
        var toml = Span<u8>(stack: 1024)
        var tp = Span<usize>(stack: 1)
        tp[0] = 0
        DriverProject.putStr("[package]\nname = \"", &toml, &tp)
        DriverProject.putStr(pkgName, &toml, &tp)
        DriverProject.putStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"", &toml, &tp)
        DriverProject.putStr(isLib ? "src/lib.al" : "src/main.al", &toml, &tp)
        DriverProject.putStr("\"\n\n[format]\nindent_width = 4\nline_length = 120\n\n[lint]\nfile_length = 500\n", &toml, &tp)
        DriverProject.joinPath(dirPrefix, "al.toml", &pathBuf)
        guard DriverFS.writeFile(pathBuf.ptr, toml, byteCount: tp[0]) else { return false }
        DriverProject.writeTemplateSource(dirPrefix, pkgName, isLib: isLib)
    }

    private static fun runNewOrInit(t0: u64, isNew: bool, argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        var pkgName: Str = "al_app"
        var isLib: bool = false
        for i in 2..argc {
            let a = argvPtr[i as usize] as Str
            let ap = a as *u8
            if DriverFS.strEquals(a, "--lib") {
                isLib = true
            } else if !DriverFS.strEquals(a, "--bin") && ap[0] != '-' {
                pkgName = a
            }
        }
        if isNew && argc < 3 {
            DriverFS.printStr("usage: al new <name> [--lib|--bin]\n")
            return 2
        }
        guard DriverProject.writeProjectFiles(isNew ? pkgName : "", pkgName, isLib: isLib) else {
            DriverFS.printStr(isNew ? "al new: failed to create project\n" : "al init: failed to initialize project\n")
            return 1
        }
        DriverFS.printStr(isNew ? "al new: created " : "al init: initialized ")
        DriverFS.printStr(pkgName)
        DriverFS.printStr(isLib ? " (library) (" : " (binary) (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun runClean(t0: u64) -> i32 {
        var rmArgs = Span<u64>(stack: 8)
        rmArgs[0] = "/bin/rm" as u64
        rmArgs[1] = "-rf" as u64
        rmArgs[2] = "build" as u64
        rmArgs[3] = ".al-cache" as u64
        rmArgs[4] = "dist" as u64
        rmArgs[5] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait("/bin/rm", rmArgs)
        DriverFS.printStr("al clean: removed build/, .al-cache/, dist/ (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        rc
    }

    private static fun isManifestMode(_ cmd: Str) -> bool {
        DriverFS.strEquals(cmd, "build") || DriverFS.strEquals(cmd, "run")
            || DriverFS.strEquals(cmd, "test") || DriverFS.strEquals(cmd, "verify")
            || DriverFS.strEquals(cmd, "check") || DriverFS.strEquals(cmd, "lint")
    }

    private static fun hasOutFlag(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..argc {
            if DriverFS.strEquals(argvPtr[i as usize] as Str, "-o") {
                return true
            }
        }
        false
    }

    private static fun dispatchManifestCmd(argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entry = Span<u8>(stack: 256)
        guard DriverProject.readManifest(&pkgName, &pkgVer, &entry) else { return -1 }
        let argvPtr = argv as *u64
        let selfBin = argvPtr[0] as Str
        var args = Span<u64>(stack: 64)
        var outBin = Span<u8>(stack: 256)
        args[0] = selfBin as u64
        args[1] = cmd as u64
        var o: usize = 2
        if !DriverFS.strEquals(cmd, "lint") {
            args[o] = "--auto" as u64
            o +%= 1
        }
        var isRelease: bool = false
        for i in 2..argc {
            if o >= 56 { break }
            let a = argvPtr[i as usize] as Str
            if DriverFS.strEquals(a, "--release") {
                isRelease = true
            } else {
                args[o] = a as u64
                o +%= 1
            }
        }
        if isRelease && (DriverFS.strEquals(cmd, "build") || DriverFS.strEquals(cmd, "run")) {
            args[o] = "-O3" as u64
            o +%= 1
        }
        if DriverFS.strEquals(cmd, "build") && !DriverProject.hasOutFlag(argc: argc, argv) {
            let _m: i32 = mkdir("build", 493)
            DriverProject.joinPath("build", pkgName.ptr, &outBin)
            args[o] = "-o" as u64
            args[o +% 1] = outBin.ptr as u64
            o +%= 2
        }
        args[o] = entry.ptr as u64
        args[o +% 1] = 0
        DriverLlvmLink.spawnAndWait(selfBin, args)
    }

    /// Handles `al new`, `al init`, `al clean`, and zero-file `al build|run|test|verify|check|lint` in an `al.toml` project.
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "new") {
            return DriverProject.runNewOrInit(t0: t0, isNew: true, argc: argc, argv)
        }
        if DriverFS.strEquals(cmd, "init") {
            return DriverProject.runNewOrInit(t0: t0, isNew: false, argc: argc, argv)
        }
        if DriverFS.strEquals(cmd, "clean") {
            return DriverProject.runClean(t0: t0)
        }
        if DriverProject.isManifestMode(cmd) && !DriverProject.hasAlArg(argc: argc, argv) {
            return DriverProject.dispatchManifestCmd(argc: argc, argv, cmd)
        }
        -1
    }
}
