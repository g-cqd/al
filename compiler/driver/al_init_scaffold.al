/// Project scaffolding templates & generators for `al init` and `al new` (`W92-D`..`W95-D`).
///
/// Supports all 5 Day-1 starter templates:
///   - `--bin` (`kind = 0`): verified binary entry point (`src/main.al`)
///   - `--lib` (`kind = 1`): verified library module (`src/lib.al`)
///   - `--ui`  (`kind = 2`): Apple-native `WindowGroup` `.appearance(.system)` + `UITheme.system(...)` + `AppleButton`
///   - `--cli` (`kind = 3`): zero-dependency `CommandConfiguration` + `CommandHelp` + `TextSpanSink`
///   - `--wasm` (`kind = 4`): zero-alloc `@export("C")` WebAssembly32 module (`src/lib.al`, `--target wasm32`)
/// Sanitizes hyphenated package names (`my-app` -> `my_app`) into valid `al` module identifiers,
/// and emits commented `[bundle.macos]` (for `--ui`) and `[link]`/`[link.macos]`/`[link.linux]` sections in `al.toml`.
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

    /// Formats a modern `al.toml` manifest for `kind` (`0 = bin`, `1 = lib`, `2 = ui app`, `3 = cli`, `4 = wasm`).
    pub static fun formatManifestTomlForKind(_ pkgName: Str, kind: u32, out: inout Span<u8>) -> usize {
        var tp = Span<usize>(stack: 1)
        tp[0] = 0
        DriverInitScaffold.putStr("[package]\nname = \"", &out, &tp)
        DriverInitScaffold.putStr(pkgName, &out, &tp)
        DriverInitScaffold.putStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"", &out, &tp)
        DriverInitScaffold.putStr((kind == 1 || kind == 4) ? "src/lib.al" : "src/main.al", &out, &tp)
        DriverInitScaffold.putStr("\"\n\n[format]\nindent_width = 4\nline_length = 120\n\n[lint]\nfile_length = 500\n", &out, &tp)
        if kind == 2 {
            var modBuf = Span<u8>(stack: 128)
            let _mn: usize = DriverInitScaffold.sanitizeModuleIdent(pkgName, &modBuf)
            DriverInitScaffold.putStr("\n# Optional macOS .app bundle configuration (`al bundle --app --sign -`):\n# [bundle.macos]\n# display_name = \"", &out, &tp)
            DriverInitScaffold.putStr(pkgName, &out, &tp)
            DriverInitScaffold.putStr("\"\n# bundle_id = \"dev.al.", &out, &tp)
            DriverInitScaffold.putStr(modBuf.ptr, &out, &tp)
            DriverInitScaffold.putStr("\"\n# version = \"0.1.0\"\n# min_macos = \"15.0\"\n", &out, &tp)
        }
        DriverInitScaffold.putStr("\n# Optional declarative native linking (used by `al build`, `al test`, `al run`, & `al doctor`):\n# [link]\n# libs = [\"sqlite3\", \"z\"]\n# lib_dirs = [\"/opt/homebrew/lib\"]\n#\n# [link.macos]\n# frameworks = [\"CoreFoundation\", \"Security\"]\n#\n# [link.linux]\n# libs = [\"dl\"]\n", &out, &tp)
        tp[0]
    }

    /// Formats a modern `al.toml` manifest with commented `[link]`/`[link.macos]`/`[link.linux]` guidance.
    pub static fun formatManifestToml(_ pkgName: Str, isLib: bool, out: inout Span<u8>) -> usize {
        DriverInitScaffold.formatManifestTomlForKind(pkgName, kind: isLib ? 1 : 0, &out)
    }

    private static fun appendUiTemplate(_ pkgName: Str, _ modIdent: Str, out: inout Span<u8>, sp: inout Span<usize>) {
        DriverInitScaffold.putStr("/// ", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(" — Apple-native declarative `al` UI starter (`BSOTA-57`).\nproven mod ", &out, &sp)
        DriverInitScaffold.putStr(modIdent, &out, &sp)
        DriverInitScaffold.putStr(".main\n\nuse al.std.ui.controls.components\nuse al.std.ui.core.theme\nuse al.std.ui.dsl.dsl\nuse al.std.ui.dsl.environment\nuse al.std.ui.dsl.scene_dsl\nuse al.std.ui.dsl.view\n\n/// Clamps the counter cleanly within `[0, 999]` (RUP-proven, zero heap allocation).\npub fun stepCounter(_ value: i64, delta: i64) -> i64\nspec {\n    effects no_alloc, no_recursion\n    requires value >= 0 && value <= 999 && delta >= -1 && delta <= 1\n    ensures result >= 0 && result <= 999\n} {\n    let next: i64 = value + delta\n    next < 0 ? 0 : (next > 999 ? 999 : next)\n}\n\npub fun main() -> i32\nspec { effects io.window, io.clock } {\n    var count: i64 = 0\n    let styleEnv: UIStyleEnv = UIStyleEnv.defaults().withControlSize(.regular)\n    let wg: WindowGroup = WindowGroup().defaultSize(width: 360.0, height: 240.0).appearance(.system).controlSize(.regular)\n    wg.run(title: \"", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr("\") {\n        let theme: UITheme = UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)\n        VStack(spacing: 14.0) {\n            Text(\"", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr("\")\n                .font(size: TypographyScale.caption)\n                .tracking(0.6)\n                .alignment(.center)\n                .foregroundColor(theme.mutedText)\n            TextInt(count, size: 52.0)\n                .tracking(-1.0)\n                .alignment(.center)\n                .foregroundColor(theme.primaryText)\n                .flex(1.0)\n            HStack(spacing: 10.0) {\n                AppleButton(\"-\", style: .bordered, theme: theme, size: 20.0, styleEnv: styleEnv) { count = stepCounter(count, delta: -1) }.flex(1.0)\n                AppleButton(\"Reset\", style: .borderedProminent, role: .destructive, theme: theme, styleEnv: styleEnv) { count = 0 }.flex(1.0)\n                AppleButton(\"+\", style: .borderedProminent, theme: theme, size: 20.0, styleEnv: styleEnv) { count = stepCounter(count, delta: 1) }.flex(1.0)\n            }\n        }\n            .padding(20.0)\n            .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)\n    }\n}\n\ntest \"stepCounter stays within [0, 999] and WindowGroup defaults to .system\" {\n    let wg: WindowGroup = WindowGroup().defaultSize(width: 360.0, height: 240.0).appearance(.system)\n    expect(stepCounter(0, delta: -1) == 0 && stepCounter(41, delta: 1) == 42 && stepCounter(999, delta: 1) == 999)\n    expect(wg.appearanceMode == ThemeMode.system && wg.width == 360.0 && wg.height == 240.0)\n}\n", &out, &sp)
    }

    private static fun appendCliTemplate(_ pkgName: Str, _ modIdent: Str, out: inout Span<u8>, sp: inout Span<usize>) {
        DriverInitScaffold.putStr("/// ", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(" — zero-dependency verified `al` CLI tool.\nproven mod ", &out, &sp)
        DriverInitScaffold.putStr(modIdent, &out, &sp)
        DriverInitScaffold.putStr(".main\n\nuse al.std.cli.command\nuse al.std.io.stdio\nuse al.std.text.substring\nuse al.std.text.text_stream\n\n/// Declarative command metadata for `", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr("`.\npub fun appConfig() -> CommandConfiguration\nspec { effects no_alloc, no_recursion } {\n    CommandConfiguration(\n        commandName: \"", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr("\",\n        abstract: \"Verified zero-dependency CLI written in al\",\n        version: \"0.1.0\",\n        usage: \"", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(" [--help | --version]\"\n    )\n}\n\n/// Renders full `--help` text into any `TextOutputStream` (zero heap allocation).\npub fun writeHelp(to stream: inout some TextOutputStream) -> bool\nspec { effects no_alloc, no_recursion } {\n    CommandHelp.writeHeader(to: &stream, appConfig())\n        && CommandHelp.writeSection(to: &stream, b\"OPTIONS\")\n        && CommandHelp.writeRow(to: &stream, b\"-h, --help\", help: b\"Show this help message\")\n        && CommandHelp.writeRow(to: &stream, b\"-V, --version\", help: b\"Print version information\")\n}\n\npub fun main() -> i32\nspec { effects io.stdio } {\n    var buf = Span<u8>(stack: 512)\n    var sink = TextSpanSink(buffer: buf)\n    guard writeHelp(to: &sink) else { return 1 }\n    IO.writeStdout(buf, len: sink.count) ? 0 : 1\n}\n\ntest \"appConfig renders --version and --help zero-alloc via TextSpanSink\" {\n    var buf = Span<u8>(stack: 512)\n    var vSink = TextSpanSink(buffer: buf)\n    expect(CommandHelp.writeVersion(to: &vSink, appConfig()))\n    expect(Substring(vSink.written) == \"", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(" 0.1.0\\n\")\n\n    var hSink = TextSpanSink(buffer: buf)\n    expect(writeHelp(to: &hSink))\n    expect(Substring(hSink.written).hasPrefix(\"OVERVIEW: Verified zero-dependency CLI\"))\n}\n", &out, &sp)
    }

    private static fun appendWasmTemplate(_ pkgName: Str, _ modIdent: Str, out: inout Span<u8>, sp: inout Span<usize>) {
        DriverInitScaffold.putStr("/// ", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(" — zero-alloc WebAssembly module (`proven mod`, `--target wasm32`).\nproven mod ", &out, &sp)
        DriverInitScaffold.putStr(modIdent, &out, &sp)
        DriverInitScaffold.putStr(".wasm\n\n/// Adds two non-negative bounded integers with RUP-proven overflow freedom (`i32` WASM32 ABI).\n@export(\"C\")\npub fun addClamped(_ a: i32, _ b: i32) -> i32\nspec {\n    effects no_alloc, no_recursion\n    requires a >= 0 && a <= 1_000_000 && b >= 0 && b <= 1_000_000\n    ensures result == a + b\n} {\n    a + b\n}\n\n/// Computes the `n`-th Fibonacci number for `0 <= n <= 40` (`i32` WASM32 ABI, zero heap allocation).\n@export(\"C\")\npub fun fib(_ n: i32) -> i32\nspec {\n    effects no_alloc, no_recursion\n    requires n >= 0 && n <= 40\n} {\n    var a: i32 = 0\n    var b: i32 = 1\n    var i: i32 = 0\n    while i < n limit 41 {\n        let next: i32 = a +% b\n        a = b\n        b = next\n        i +%= 1\n    }\n    a\n}\n\ntest \"WASM exports addClamped and fib produce exact zero-alloc results\" {\n    expect(addClamped(20, 22) == 42 && addClamped(0, 1_000_000) == 1_000_000)\n    expect(fib(0) == 0 && fib(1) == 1 && fib(10) == 55)\n}\n", &out, &sp)
    }

    /// Formats a modern `proven mod` starter file for `kind` (`0 = bin`, `1 = lib`, `2 = ui app`, `3 = cli`, `4 = wasm`).
    pub static fun formatTemplateSourceForKind(_ pkgName: Str, kind: u32, out: inout Span<u8>) -> usize {
        var modBuf = Span<u8>(stack: 128)
        let _mn: usize = DriverInitScaffold.sanitizeModuleIdent(pkgName, &modBuf)
        var sp = Span<usize>(stack: 1)
        sp[0] = 0
        if kind == 2 {
            DriverInitScaffold.appendUiTemplate(pkgName, modBuf.ptr, &out, &sp)
            return sp[0]
        }
        if kind == 3 {
            DriverInitScaffold.appendCliTemplate(pkgName, modBuf.ptr, &out, &sp)
            return sp[0]
        }
        if kind == 4 {
            DriverInitScaffold.appendWasmTemplate(pkgName, modBuf.ptr, &out, &sp)
            return sp[0]
        }
        DriverInitScaffold.putStr("/// ", &out, &sp)
        DriverInitScaffold.putStr(pkgName, &out, &sp)
        DriverInitScaffold.putStr(kind == 1 ? " — verified `al` library module.\nproven mod " : " — verified `al` binary entry point.\nproven mod ", &out, &sp)
        DriverInitScaffold.putStr(modBuf.ptr, &out, &sp)
        if kind == 1 {
            DriverInitScaffold.putStr(".lib\n\n/// Adds two bounded integers (RUP-proven overflow-free, zero heap allocation).\npub fun add(_ a: i64, _ b: i64) -> i64\nspec {\n    effects no_alloc, no_recursion\n    requires a >= 0 && a <= 1_000_000 && b >= 0 && b <= 1_000_000\n    ensures result == a + b\n} {\n    a + b\n}\n\ntest \"add sums bounded inputs\" {\n    expect(add(0, 0) == 0 && add(2, 3) == 5)\n}\n", &out, &sp)
        } else {
            DriverInitScaffold.putStr(".main\n\nuse al.std.io.stdio\n\n/// Doubles a bounded integer (RUP-proven overflow-free, zero heap allocation).\npub fun twice(_ x: i64) -> i64\nspec {\n    effects no_alloc, no_recursion\n    requires x >= 0 && x <= 1_000_000\n    ensures result == x + x\n} {\n    x + x\n}\n\npub fun main() -> i32\nspec { effects io.stdio } {\n    IO.println(\"Hello from ", &out, &sp)
            DriverInitScaffold.putStr(pkgName, &out, &sp)
            DriverInitScaffold.putStr("!\")\n    twice(21) == 42 ? 0 : 1\n}\n\ntest \"twice doubles bounded inputs\" {\n    expect(twice(0) == 0 && twice(21) == 42)\n}\n", &out, &sp)
        }
        sp[0]
    }

    /// Formats a modern `proven mod` starter file (`src/main.al` or `src/lib.al`) that passes lint/check/verify/test/run.
    pub static fun formatTemplateSource(_ pkgName: Str, isLib: bool, out: inout Span<u8>) -> usize {
        DriverInitScaffold.formatTemplateSourceForKind(pkgName, kind: isLib ? 1 : 0, &out)
    }

    /// Writes `al.toml` and `src/main.al` (or `src/lib.al`) for `kind` (`0 = bin`, `1 = lib`, `2 = ui app`).
    pub static fun writeProjectFilesForKind(_ dirPrefix: Str, _ pkgName: Str, kind: u32, force: bool) -> bool {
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
        let tLen: usize = DriverInitScaffold.formatManifestTomlForKind(pkgName, kind: kind, &toml)
        DriverInitScaffold.joinPath(dirPrefix, "al.toml", &pathBuf)
        guard DriverFS.writeFile(pathBuf.ptr, toml, byteCount: tLen) else { return false }
        DriverInitScaffold.joinPath(dirPrefix, (kind == 1 || kind == 4) ? "src/lib.al" : "src/main.al", &pathBuf)
        if !force && DriverInitScaffold.fileExists(pathBuf.ptr) { return true }
        var src = Span<u8>(stack: 3072)
        let sLen: usize = DriverInitScaffold.formatTemplateSourceForKind(pkgName, kind: kind, &src)
        DriverFS.writeFile(pathBuf.ptr, src, byteCount: sLen)
    }

    /// Returns an aligned table of all 5 Day-1 starter templates for `al init --list` / `al new --list`.
    pub static fun templateListText() -> Str {
        "Available `al` project templates (`al init [name] <flag>` / `al new <name> <flag>`):\n  --bin   (default)  Verified binary entry point (`src/main.al`, `proven mod`, `IO.println`)\n  --lib              Verified library module (`src/lib.al`, RUP-proven `add`, zero alloc)\n  --ui               Apple-native declarative UI app (`WindowGroup .system`, `UITheme`, `AppleButton`)\n  --cli              Zero-dependency CLI tool (`CommandConfiguration`, `CommandHelp`, `TextSpanSink`)\n  --wasm             Zero-alloc WebAssembly32 module (`src/lib.al`, `@export(\"C\")`, `--target wasm32`)\n"
    }

    /// Writes `al.toml` and `src/main.al` (or `src/lib.al`) into `dirPrefix` (empty = cwd).
    pub static fun writeProjectFiles(_ dirPrefix: Str, _ pkgName: Str, isLib: bool, force: bool) -> bool {
        DriverInitScaffold.writeProjectFilesForKind(dirPrefix, pkgName, kind: isLib ? 1 : 0, force: force)
    }
}

test "DriverInitScaffold formats bin/lib/ui/cli/wasm al.toml & sources and sanitizes hyphenated module names" {
    var modBuf = Span<u8>(stack: 64)
    let mn: usize = DriverInitScaffold.sanitizeModuleIdent("my-glass-app", &modBuf)
    expect(mn == 12 && DriverFS.strEquals(modBuf.ptr, "my_glass_app"))
    var toml = Span<u8>(stack: 2048)
    let tn: usize = DriverInitScaffold.formatManifestTomlForKind("my-glass-app", kind: 2, &toml)
    expect(tn > 300)
    var src = Span<u8>(stack: 3072)
    let sn: usize = DriverInitScaffold.formatTemplateSourceForKind("my-glass-app", kind: 2, &src)
    let cn: usize = DriverInitScaffold.formatTemplateSourceForKind("my-cli-tool", kind: 3, &src)
    let wn: usize = DriverInitScaffold.formatTemplateSourceForKind("my-wasm-mod", kind: 4, &src)
    expect(sn > 1000 && cn > 900 && wn > 600 && DriverFS.strLength(DriverInitScaffold.templateListText()) > 200)
}
