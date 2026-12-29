/// Project scaffolding templates & generators for `al init` and `al new` (`W92-D`).
///
/// Generates modern Wave-91 `proven mod` sources (`effects`, `requires`/`ensures`, `IO.println`,
/// `test`), sanitizes hyphenated package names (`my-app` -> `my_app`) into valid `al` module
/// identifiers, and emits a commented `[link]`/`[link.macos]`/`[link.linux]` section in `al.toml`.
mod compiler.driver.al_init_scaffold

use compiler.driver.al_fs

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
    fun mkdir(_ path: Str, _ mode: i32) -> i32
}

/// Zero-heap project manifest & source template formatter for `al init` / `al new`.
pub struct DriverInitScaffold {
    private static fun fileExists(_ path: Str) -> bool {
        let fd: i32 = open(path, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return true
        }
        false
    }

    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }

    private static fun joinPath(_ dir: Str, _ rel: Str, out: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if DriverFS.strLength(dir) > 0 {
            DriverInitScaffold.putStr(dir, &out, &pos)
            DriverInitScaffold.putStr("/", &out, &pos)
        }
        DriverInitScaffold.putStr(rel, &out, &pos)
    }

    /// Converts a package name (e.g. `my-app`) into a valid `al` module identifier (`my_app`).
    pub static fun sanitizeModuleIdent(_ pkgName: Str, out: inout Span<u8>) -> usize {
        if out.count == 0 { return 0 }
        let n: usize = DriverFS.strLength(pkgName)
        let p = pkgName as *u8
        var cur: usize = 0
        for i in 0..n {
            if cur +% 1 >= out.count { break }
            let b: u8 = p[i]
            out[cur] = b == 45 ? 95 : b
            cur +%= 1
        }
        out[cur] = 0
        cur
    }

    /// Formats a modern `al.toml` manifest with commented `[link]`/`[link.macos]`/`[link.linux]` guidance.
    pub static fun formatManifestToml(_ pkgName: Str, isLib: bool, out: inout Span<u8>) -> usize {
        var tp = Span<usize>(stack: 1)
        tp[0] = 0
        DriverInitScaffold.putStr("[package]\nname = \"", &out, &tp)
        DriverInitScaffold.putStr(pkgName, &out, &tp)
        DriverInitScaffold.putStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"", &out, &tp)
        DriverInitScaffold.putStr(isLib ? "src/lib.al" : "src/main.al", &out, &tp)
        DriverInitScaffold.putStr("\"\n\n[format]\nindent_width = 4\nline_length = 120\n\n[lint]\nfile_length = 500\n\n# Optional declarative native linking (used by `al build`, `al test`, `al run`, & `al doctor`):\n# [link]\n# libs = [\"sqlite3\", \"z\"]\n# lib_dirs = [\"/opt/homebrew/lib\"]\n#\n# [link.macos]\n# frameworks = [\"CoreFoundation\", \"Security\"]\n#\n# [link.linux]\n# libs = [\"dl\"]\n", &out, &tp)
        tp[0]
    }

    /// Formats a modern `proven mod` starter file (`src/main.al` or `src/lib.al`) that passes lint/check/verify/test/run.
    pub static fun formatTemplateSource(_ pkgName: Str, isLib: bool, out: inout Span<u8>) -> usize {
        var modBuf = Span<u8>(stack: 128)
        let _mn: usize = DriverInitScaffold.sanitizeModuleIdent(pkgName, &modBuf)
        var sp = Span<usize>(stack: 1)
        sp[0] = 0
        DriverInitScaffold.putStr("/// ", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(isLib ? " — verified `al` library module.\nproven mod " : " — verified `al` binary entry point.\nproven mod ", &out, &sp)
        DriverInitScaffold.putStr(modBuf.ptr, &out, &sp)
        if isLib {
            DriverInitScaffold.putStr(".lib\n\n/// Adds two bounded integers (RUP-proven overflow-free, zero heap allocation).\npub fun add(_ a: i64, _ b: i64) -> i64\nspec {\n    effects no_alloc, no_recursion\n    requires a >= 0 && a <= 1_000_000 && b >= 0 && b <= 1_000_000\n    ensures result == a + b\n} {\n    a + b\n}\n\ntest \"add sums bounded inputs\" {\n    expect(add(0, 0) == 0 && add(2, 3) == 5)\n}\n", &out, &sp)
        } else {
            DriverInitScaffold.putStr(".main\n\nuse al.std.io.stdio\n\n/// Doubles a bounded integer (RUP-proven overflow-free, zero heap allocation).\npub fun twice(_ x: i64) -> i64\nspec {\n    effects no_alloc, no_recursion\n    requires x >= 0 && x <= 1_000_000\n    ensures result == x + x\n} {\n    x + x\n}\n\npub fun main() -> i32\nspec { effects io.stdio } {\n    IO.println(\"Hello from ", &out, &sp)
            DriverInitScaffold.putStr(pkgName, &out, &sp)
            DriverInitScaffold.putStr("!\")\n    twice(21) == 42 ? 0 : 1\n}\n\ntest \"twice doubles bounded inputs\" {\n    expect(twice(0) == 0 && twice(21) == 42)\n}\n", &out, &sp)
        }
        sp[0]
    }

    /// Writes `al.toml` and `src/main.al` (or `src/lib.al`) into `dirPrefix` (empty = cwd).
    pub static fun writeProjectFiles(_ dirPrefix: Str, _ pkgName: Str, isLib: bool, force: bool) -> bool {
        var pathBuf = Span<u8>(stack: 512)
        DriverInitScaffold.joinPath(dirPrefix, "al.toml", &pathBuf)
        if !force && DriverInitScaffold.fileExists(pathBuf.ptr) {
            DriverFS.printStr("al: al.toml already exists (pass --force to overwrite)\n")
            return false
        }
        if DriverFS.strLength(dirPrefix) > 0 { let _m0: i32 = mkdir(dirPrefix, 493) }
        DriverInitScaffold.joinPath(dirPrefix, "src", &pathBuf)
        let _m1: i32 = mkdir(pathBuf.ptr, 493)
        var toml = Span<u8>(stack: 2048)
        let tLen: usize = DriverInitScaffold.formatManifestToml(pkgName, isLib: isLib, &toml)
        DriverInitScaffold.joinPath(dirPrefix, "al.toml", &pathBuf)
        guard DriverFS.writeFile(pathBuf.ptr, toml, byteCount: tLen) else { return false }
        DriverInitScaffold.joinPath(dirPrefix, isLib ? "src/lib.al" : "src/main.al", &pathBuf)
        if !force && DriverInitScaffold.fileExists(pathBuf.ptr) { return true }
        var src = Span<u8>(stack: 2048)
        let sLen: usize = DriverInitScaffold.formatTemplateSource(pkgName, isLib: isLib, &src)
        DriverFS.writeFile(pathBuf.ptr, src, byteCount: sLen)
    }
}

test "DriverInitScaffold formats al.toml with commented [link] and sanitizes hyphenated module names" {
    var modBuf = Span<u8>(stack: 64)
    let mn: usize = DriverInitScaffold.sanitizeModuleIdent("my-cool-app", &modBuf)
    expect(mn == 11 && DriverFS.strEquals(modBuf.ptr, "my_cool_app"))
    var toml = Span<u8>(stack: 2048)
    let tn: usize = DriverInitScaffold.formatManifestToml("my-cool-app", isLib: false, &toml)
    expect(tn > 200)
    var src = Span<u8>(stack: 2048)
    let sn: usize = DriverInitScaffold.formatTemplateSource("my-cool-app", isLib: false, &src)
    expect(sn > 200)
}
