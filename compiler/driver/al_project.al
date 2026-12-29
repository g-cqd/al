/// `al` Manifest-Driven Project Lifecycle (`al new`, `al init`, `al clean`, zero-arg `al build|run|test|verify|check|lint`).
///
/// Reads `[package]` metadata (`name`, `version`, `entry`) from `al.toml`, strictly validates
/// package identifiers and relative paths against traversal/argument injection, and dispatches
/// standard project workflows cleanly via the canonical `al` executable path.
mod compiler.driver.al_project

use compiler.checker.target_prop
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths
use compiler.lint.style_config

extern "C" fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
extern "C" fun close(_ fd: i32) -> i32
extern "C" fun mkdir(_ path: Str, _ mode: i32) -> i32

/// `al.toml` project manifest parser, input validator, and developer lifecycle CLI driver.
pub struct DriverProject {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun fileExists(_ path: Str) -> bool {
        let fd: i32 = open(path, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return true
        }
        false
    }

    /// Returns `true` iff any CLI argument in `argv[2..argc)` is `--help` or `-h`.
    pub static fun hasHelpFlag(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..argc {
            let a = argvPtr[i as usize] as Str
            if DriverFS.strEquals(a, "--help") || DriverFS.strEquals(a, "-h") {
                return true
            }
        }
        false
    }

    /// Resolves the canonical `al` executable path into `buf`, falling back to `argv[0]`.
    pub static fun resolveSelfBin(_ argv: Str, buf: inout Span<u8>) -> Str {
        if DriverPaths.resolveExePath(&buf) > 0 {
            return buf.ptr
        }
        let argvPtr = argv as *u64
        argvPtr[0] as Str
    }

    private static fun isAsciiAlpha(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
    }

    private static fun isAsciiAlnum(_ b: u8) -> bool {
        DriverProject.isAsciiAlpha(b) || (b >= '0' && b <= '9')
    }

    /// Strictly validates a package identifier (`[A-Za-z_][A-Za-z0-9_-]*`, length `1..64`).
    pub static fun isValidPkgName(_ name: Str) -> bool {
        let p = name as *u8
        let len: usize = DriverFS.strLength(name)
        guard len >= 1 && len <= 64 else { return false }
        guard DriverProject.isAsciiAlpha(p[0]) || p[0] == '_' else { return false }
        for i in 1..len {
            let b: u8 = p[i]
            guard DriverProject.isAsciiAlnum(b) || b == '_' || b == '-' else { return false }
        }
        true
    }

    /// Strictly validates a version string (`[0-9A-Za-z][0-9A-Za-z._+-]*`, length `1..48`).
    pub static fun isValidVersion(_ ver: Str) -> bool {
        let p = ver as *u8
        let len: usize = DriverFS.strLength(ver)
        guard len >= 1 && len <= 48 && DriverProject.isAsciiAlnum(p[0]) else { return false }
        for i in 1..len {
            let b: u8 = p[i]
            guard DriverProject.isAsciiAlnum(b) || b == '.' || b == '_' || b == '+' || b == '-' else { return false }
        }
        true
    }

    private static fun isDotDotAt(_ p: *u8, at i: usize, len: usize) -> bool {
        guard p[i] == '.' && i +% 1 < len && p[i +% 1] == '.' else { return false }
        (i == 0 || p[i -% 1] == '/') && (i +% 2 == len || p[i +% 2] == '/')
    }

    /// Rejects empty paths, leading `-` (flag injection), leading `/` (unless `allowAbs`), and `..` traversal components.
    pub static fun isSafePath(_ path: Str, allowAbs: bool) -> bool {
        let p = path as *u8
        let len: usize = DriverFS.strLength(path)
        guard len >= 1 && len <= 512 && p[0] != '-' else { return false }
        guard allowAbs || p[0] != '/' else { return false }
        for i in 0..len {
            guard p[i] != '\\' && p[i] >= 32 && !DriverProject.isDotDotAt(p, at: i, len: len) else { return false }
        }
        true
    }

    private static fun isValueFlag(_ prev: Str) -> bool {
        DriverFS.strEquals(prev, "-o") || DriverFS.strEquals(prev, "--target")
            || DriverFS.strEquals(prev, "--cache") || DriverFS.strEquals(prev, "--filter")
            || DriverFS.strEquals(prev, "--timeout") || DriverFS.strEquals(prev, "--message-format")
            || DriverFS.strEquals(prev, "--color") || DriverFS.strEquals(prev, "--min-os")
            || DriverFS.strEquals(prev, "--sanitize") || DriverFS.strEquals(prev, "--seed")
            || DriverFS.strEquals(prev, "-l") || DriverFS.strEquals(prev, "-L")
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
            if buf[at +% i] != key[i] { return false }
        }
        true
    }

    private static fun skipHorizWs(_ buf: Span<u8>, from: usize, eol: usize) -> usize {
        var p: usize = from
        while p < eol && (buf[p] == ' ' || buf[p] == '\t') limit 256 { p +%= 1 }
        p
    }

    private static fun extractQuotedAt(_ buf: Span<u8>, from: usize, eol: usize, out: inout Span<u8>) -> usize {
        var p: usize = DriverProject.skipHorizWs(buf, from: from, eol: eol)
        guard p < eol && buf[p] == '=' else { return 0 }
        p = DriverProject.skipHorizWs(buf, from: p +% 1, eol: eol)
        guard p < eol && buf[p] == '"' else { return 0 }
        p +%= 1
        var o: usize = 0
        while p < eol && buf[p] != '"' && o +% 1 < out.count limit 512 {
            out[o] = buf[p]
            o +%= 1
            p +%= 1
        }
        out[o] = 0
        o
    }

    /// Extracts a quoted string value for `key` from `[package]` in `al.toml` bytes `buf`.
    pub static fun extractPackageField(_ buf: Span<u8>, _ key: Span<u8>, out: inout Span<u8>) -> usize {
        var cur: usize = 0
        var inPkg: bool = true
        while cur < buf.count limit 65_536 {
            var eol: usize = cur
            while eol < buf.count && buf[eol] != '\n' limit 4096 { eol +%= 1 }
            let lo: usize = DriverProject.skipHorizWs(buf, from: cur, eol: eol)
            if lo < eol && buf[lo] == '[' {
                inPkg = DriverProject.matchKeyAt(buf, at: lo, b"[package]")
            } else if inPkg && DriverProject.matchKeyAt(buf, at: lo, key) {
                let got: usize = DriverProject.extractQuotedAt(buf, from: lo +% key.count, eol: eol, &out)
                if got > 0 { return got }
            }
            cur = eol < buf.count ? (eol +% 1) : buf.count
        }
        0
    }

    private static fun copyBracketedValue(_ buf: Span<u8>, from: usize, out: inout Span<u8>) -> usize {
        var p: usize = from
        var o: usize = 0
        while p < buf.count && buf[p] != ']' && o +% 1 < out.count limit 512 {
            out[o] = buf[p]
            o +%= 1
            p +%= 1
        }
        out[o] = 0
        (p < buf.count && buf[p] == ']') ? o : 0
    }

    private static fun parseTargetsValueAt(_ buf: Span<u8>, from: usize, eol: usize, out: inout Span<u8>) -> usize {
        var p: usize = DriverProject.skipHorizWs(buf, from: from, eol: eol)
        if p >= eol || buf[p] != '=' { return 0 }
        p = DriverProject.skipHorizWs(buf, from: p +% 1, eol: eol)
        if p >= eol { return 0 }
        if buf[p] == '"' { return DriverProject.extractQuotedAt(buf, from: from, eol: eol, &out) }
        buf[p] == '[' ? DriverProject.copyBracketedValue(buf, from: p +% 1, &out) : 0
    }

    /// Extracts `[package] targets = "all"` or `targets = ["arm64", "x86_64", "wasm32"]` from `al.toml` bytes `buf`.
    pub static fun extractPackageTargets(_ buf: Span<u8>, out: inout Span<u8>) -> usize {
        var cur: usize = 0
        var inPkg: bool = true
        while cur < buf.count limit 65_536 {
            var eol: usize = cur
            while eol < buf.count && buf[eol] != '\n' limit 4096 { eol +%= 1 }
            let lo: usize = DriverProject.skipHorizWs(buf, from: cur, eol: eol)
            if lo < eol && buf[lo] == '[' {
                inPkg = DriverProject.matchKeyAt(buf, at: lo, b"[package]")
            } else if inPkg && DriverProject.matchKeyAt(buf, at: lo, b"targets") {
                let got: usize = DriverProject.parseTargetsValueAt(buf, from: lo +% 7, eol: eol, &out)
                if got > 0 { return got }
            }
            cur = eol < buf.count ? (eol +% 1) : buf.count
        }
        0
    }

    /// Parses a CLI `--target <val>` CSV string (`"all"`, `"arm64,x86_64,wasm32"`, ...) into an encoded `TargetProp` context mask (`0` if invalid).
    pub static fun parseTargetCsvStr(_ val: Str) -> u32 {
        let n: usize = DriverFS.strLength(val)
        if n == 0 { return 0 }
        let sp: Span<u8> = unsafe { Span(val as *u8, count: n) }
        let m: u32 = TargetProp.parseCsvTargetMask(sp)
        m != 0 ? TargetProp.encodeCtxMask(m) : 0
    }

    /// Resolves `rep[10]` for `al check`/`al verify`: explicit `--target` (`host`/CSV/`all`) > explicit `optFlags` target > nearest `al.toml` `[package] targets` > default `--target all`.
    pub static fun resolveCheckTargetMask(optFlags: u32, cliCtxMask: u32) -> u32 {
        if cliCtxMask != 0 { return cliCtxMask }
        let tf: u32 = (optFlags >> 5) & 3
        if tf != 0 { return tf == 1 ? 0x1007 : 0x1000 }
        let tomlM: u32 = DriverProject.loadNearestTargetMask()
        tomlM != 0 ? tomlM : TargetProp.encodeCtxMask(TargetProp.allMask())
    }

    private static fun tryLoadTargetsAt(_ path: Str, buf: inout Span<u8>) -> u32 {
        let n: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if n == 0xFFFF_FFFF || n == 0 || n > buf.count { return 0 }
        var tBuf = Span<u8>(stack: 512)
        let tn: usize = DriverProject.extractPackageTargets(buf[0..n], &tBuf)
        if tn == 0 { return 0 }
        let m: u32 = TargetProp.parseCsvTargetMask(tBuf[0..tn])
        m != 0 ? TargetProp.encodeCtxMask(m) : 0
    }

    /// Loads `[package] targets` from the nearest `al.toml` (up to 4 ancestor levels), returning an encoded `TargetProp` mask (`0` if unset).
    pub static fun loadNearestTargetMask() -> u32 {
        var tomlBuf = Span<u8>.allocate(count: 65_536)
        defer { tomlBuf.deallocate() }
        let m0: u32 = DriverProject.tryLoadTargetsAt("al.toml", &tomlBuf)
        if m0 != 0 { return m0 }
        let m1: u32 = DriverProject.tryLoadTargetsAt("../al.toml", &tomlBuf)
        if m1 != 0 { return m1 }
        let m2: u32 = DriverProject.tryLoadTargetsAt("../../al.toml", &tomlBuf)
        if m2 != 0 { return m2 }
        DriverProject.tryLoadTargetsAt("../../../al.toml", &tomlBuf)
    }

    private static fun tryLoadTomlAt(_ path: Str, buf: inout Span<u8>, cfg: inout Span<u32>) -> bool {
        let n: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if n != 0xFFFF_FFFF && n > 0 && n <= buf.count {
            AlStyleConfig.parseToml(buf[0..n], &cfg)
            return true
        }
        false
    }

    /// Loads the nearest `al.toml` (up to 4 ancestor levels, 64 KiB cap) into `cfg[0..16)`.
    pub static fun loadNearestStyleToml(cfg: inout Span<u32>) {
        var tomlBuf = Span<u8>.allocate(count: 65_536)
        defer { tomlBuf.deallocate() }
        if DriverProject.tryLoadTomlAt("al.toml", &tomlBuf, &cfg) { return }
        if DriverProject.tryLoadTomlAt("../al.toml", &tomlBuf, &cfg) { return }
        if DriverProject.tryLoadTomlAt("../../al.toml", &tomlBuf, &cfg) { return }
        let _ok: bool = DriverProject.tryLoadTomlAt("../../../al.toml", &tomlBuf, &cfg)
    }

    /// Reads `al.toml` (up to `65_536` B) from cwd and validates `name`, `version`, and `entry`.
    pub static fun readManifest(nameOut: inout Span<u8>, verOut: inout Span<u8>, entryOut: inout Span<u8>) -> bool {
        var buf = Span<u8>.allocate(count: 65_536)
        defer { buf.deallocate() }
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

    private static fun writeTemplateSource(_ dirPrefix: Str, _ pkgName: Str, isLib: bool, force: bool) -> bool {
        var pathBuf = Span<u8>(stack: 512)
        DriverProject.joinPath(dirPrefix, isLib ? "src/lib.al" : "src/main.al", &pathBuf)
        if !force && DriverProject.fileExists(pathBuf.ptr) {
            return true
        }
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
        DriverFS.writeFile(pathBuf.ptr, src, byteCount: sp[0])
    }

    private static fun writeProjectFiles(_ dirPrefix: Str, _ pkgName: Str, isLib: bool, force: bool) -> bool {
        var pathBuf = Span<u8>(stack: 512)
        DriverProject.joinPath(dirPrefix, "al.toml", &pathBuf)
        if !force && DriverProject.fileExists(pathBuf.ptr) {
            DriverFS.printStr("al: al.toml already exists (pass --force to overwrite)\n")
            return false
        }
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
        DriverProject.writeTemplateSource(dirPrefix, pkgName, isLib: isLib, force: force)
    }

    private static fun parseNewInitFlags(argc: i32, _ argv: Str, nameOut: inout Span<u8>) -> u32 {
        let argvPtr = argv as *u64
        var flags: u32 = 0
        for i in 2..argc {
            let a = argvPtr[i as usize] as Str
            let ap = a as *u8
            if DriverFS.strEquals(a, "--lib") {
                flags = flags | 1
            } else if DriverFS.strEquals(a, "--force") {
                flags = flags | 2
            } else if !DriverFS.strEquals(a, "--bin") && ap[0] != '-' {
                let _c: usize = DriverFS.copyStr(a, &nameOut, at: 0)
                flags = flags | 4
            }
        }
        flags
    }

    private static fun runNewOrInit(t0: u64, isNew: bool, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) {
            DriverFS.printStr(isNew ? "usage: al new <name> [--lib|--bin] [--force]\n" : "usage: al init [name] [--lib|--bin] [--force]\n")
            return 0
        }
        var nameBuf = Span<u8>(stack: 128)
        let _d: usize = DriverFS.copyStr("al_app", &nameBuf, at: 0)
        let flags: u32 = DriverProject.parseNewInitFlags(argc: argc, argv, &nameBuf)
        let isLib: bool = (flags & 1) != 0
        let force: bool = (flags & 2) != 0
        let hasName: bool = (flags & 4) != 0
        if isNew && !hasName {
            DriverFS.printStr("usage: al new <name> [--lib|--bin]\n")
            return 2
        }
        guard DriverProject.isValidPkgName(nameBuf.ptr) else {
            DriverFS.printStr("al: invalid package name (expected [A-Za-z_][A-Za-z0-9_-]*)\n")
            return 2
        }
        guard DriverProject.writeProjectFiles(isNew ? nameBuf.ptr : "", nameBuf.ptr, isLib: isLib, force: force) else {
            return 1
        }
        DriverFS.printStr(isNew ? "al new: created " : "al init: initialized ")
        DriverFS.printStr(nameBuf.ptr)
        DriverFS.printStr(isLib ? " (library) (" : " (binary) (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun runClean(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if DriverProject.hasHelpFlag(argc: argc, argv) {
            DriverFS.printStr("usage: al clean  (removes build/, .al-cache/, dist/)\n")
            return 0
        }
        var rmArgs = Span<u64>(stack: 8)
        rmArgs[0] = "/bin/rm" as u64
        rmArgs[1] = "-rf" as u64
        rmArgs[2] = "--" as u64
        rmArgs[3] = "build" as u64
        rmArgs[4] = ".al-cache" as u64
        rmArgs[5] = "dist" as u64
        rmArgs[6] = 0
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
            if DriverFS.strEquals(argvPtr[i as usize] as Str, "-o") { return true }
        }
        false
    }

    private static fun appendManifestArgs(
        argc: i32, _ argv: Str, _ cmd: Str, _ pkgName: Str, _ entry: Str,
        args: inout Span<u64>, outBin: inout Span<u8>
    ) {
        let argvPtr = argv as *u64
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
            DriverProject.joinPath("build", pkgName, &outBin)
            args[o] = "-o" as u64
            args[o +% 1] = outBin.ptr as u64
            o +%= 2
        }
        args[o] = entry as u64
        args[o +% 1] = 0
    }

    private static fun dispatchManifestCmd(argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        var pkgName = Span<u8>(stack: 128)
        var pkgVer = Span<u8>(stack: 64)
        var entry = Span<u8>(stack: 256)
        guard DriverProject.readManifest(&pkgName, &pkgVer, &entry) else { return -1 }
        guard DriverProject.isValidPkgName(pkgName.ptr) && DriverProject.isSafePath(entry.ptr, allowAbs: false) else {
            DriverFS.printStr("al: invalid package name or entry path in al.toml\n")
            return 2
        }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        var args = Span<u64>(stack: 64)
        var outBin = Span<u8>(stack: 256)
        args[0] = selfBin as u64
        args[1] = cmd as u64
        DriverProject.appendManifestArgs(argc: argc, argv, cmd, pkgName.ptr, entry.ptr, &args, &outBin)
        DriverLlvmLink.spawnAndWait(selfBin, args)
    }

    /// Handles `al new`, `al init`, `al clean`, and zero-file `al build|run|test|verify|check|lint` in an `al.toml` project.
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "new") { return DriverProject.runNewOrInit(t0: t0, isNew: true, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "init") { return DriverProject.runNewOrInit(t0: t0, isNew: false, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "clean") { return DriverProject.runClean(t0: t0, argc: argc, argv) }
        if DriverProject.isManifestMode(cmd) && !DriverProject.hasAlArg(argc: argc, argv) && !DriverProject.hasHelpFlag(argc: argc, argv) {
            return DriverProject.dispatchManifestCmd(argc: argc, argv, cmd)
        }
        -1
    }
}
