/// Wave 92–94 (`t1108` / `t1114` / `t1119`): Modern `al init` / `al new` Scaffolding (`--bin`, `--lib`, `--ui`, & `--cli`) Tests.
proven mod compiler.tests.t_w92_init_scaffold

use compiler.driver.al_fs
use compiler.driver.al_init_scaffold
use compiler.driver.al_link_args

private fun containsBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion; requires hayLen <= hay.count } {
    guard needle.count > 0, hayLen >= needle.count else { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var eq = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                eq = false
                break
            }
        }
        if eq { return true }
    }
    false
}

suite "W92-D..W94-D: Modern al init / al new Scaffolding (--bin, --lib, --ui, --cli)" {
    test "1. Scaffolded al.toml contains commented [link]/[link.macos]/[link.linux] (+ [bundle.macos] for --ui) with 0 active link flags" {
        var toml = Span<u8>(stack: 2048)
        let n: usize = DriverInitScaffold.formatManifestToml("demo-app", isLib: false, &toml)
        expect(n > 200)
        expect(containsBytes(toml, hayLen: n, b"name = \"demo-app\""))
        expect(containsBytes(toml, hayLen: n, b"entry = \"src/main.al\""))
        expect(containsBytes(toml, hayLen: n, b"# [link]"))
        expect(containsBytes(toml, hayLen: n, b"# [link.macos]"))
        expect(containsBytes(toml, hayLen: n, b"# [link.linux]"))

        // Commented [link] examples must parse with 0 active link flags (preserving warm seal & doctor ok!)
        var linkBuf = Span<u64>(stack: 36)
        var pool = Span<u8>(stack: 512)
        DriverLinkArgs.initBuf(&linkBuf)
        expect(DriverLinkManifest.parseToml(toml[0..n], &linkBuf, &pool) && linkBuf[0] == 0 && linkBuf[33] == 0)

        var libToml = Span<u8>(stack: 2048)
        let ln: usize = DriverInitScaffold.formatManifestToml("demo-lib", isLib: true, &libToml)
        expect(containsBytes(libToml, hayLen: ln, b"entry = \"src/lib.al\""))

        // --ui manifest includes commented [bundle.macos] with sanitized bundle_id + commented [link]
        var uiToml = Span<u8>(stack: 2048)
        let un: usize = DriverInitScaffold.formatManifestTomlForKind("my-glass-app", kind: 2, &uiToml)
        expect(containsBytes(uiToml, hayLen: un, b"# [bundle.macos]"))
        expect(containsBytes(uiToml, hayLen: un, b"# display_name = \"my-glass-app\""))
        expect(containsBytes(uiToml, hayLen: un, b"# bundle_id = \"dev.al.my_glass_app\""))
        expect(containsBytes(uiToml, hayLen: un, b"# [link.macos]"))
        DriverLinkArgs.initBuf(&linkBuf)
        expect(DriverLinkManifest.parseToml(uiToml[0..un], &linkBuf, &pool) && linkBuf[0] == 0 && linkBuf[33] == 0)

        // --cli manifest uses src/main.al & commented [link] with 0 active link flags
        var cliToml = Span<u8>(stack: 2048)
        let cn: usize = DriverInitScaffold.formatManifestTomlForKind("my-cli-tool", kind: 3, &cliToml)
        expect(containsBytes(cliToml, hayLen: cn, b"name = \"my-cli-tool\"") && containsBytes(cliToml, hayLen: cn, b"entry = \"src/main.al\""))
        DriverLinkArgs.initBuf(&linkBuf)
        expect(DriverLinkManifest.parseToml(cliToml[0..cn], &linkBuf, &pool) && linkBuf[0] == 0 && linkBuf[33] == 0)
    }

    test "2. Scaffolded --bin, --lib, --ui, and --cli sources sanitize hyphenated names and use modern proven mod idioms" {
        var modBuf = Span<u8>(stack: 64)
        let mn: usize = DriverInitScaffold.sanitizeModuleIdent("acme-cli-2", &modBuf)
        expect(mn == 10 && DriverFS.strEquals(modBuf.ptr, "acme_cli_2"))

        var binSrc = Span<u8>(stack: 2048)
        let bn: usize = DriverInitScaffold.formatTemplateSource("acme-cli", isLib: false, &binSrc)
        expect(containsBytes(binSrc, hayLen: bn, b"proven mod acme_cli.main"))
        expect(containsBytes(binSrc, hayLen: bn, b"effects no_alloc, no_recursion"))
        expect(containsBytes(binSrc, hayLen: bn, b"spec { effects io.stdio }"))
        expect(containsBytes(binSrc, hayLen: bn, b"IO.println(\"Hello from acme-cli!\")"))
        expect(containsBytes(binSrc, hayLen: bn, b"test \"twice doubles bounded inputs\""))

        var libSrc = Span<u8>(stack: 2048)
        let ln: usize = DriverInitScaffold.formatTemplateSource("acme-lib", isLib: true, &libSrc)
        expect(containsBytes(libSrc, hayLen: ln, b"proven mod acme_lib.lib"))
        expect(containsBytes(libSrc, hayLen: ln, b"effects no_alloc, no_recursion"))
        expect(containsBytes(libSrc, hayLen: ln, b"test \"add sums bounded inputs\""))

        var uiSrc = Span<u8>(stack: 3072)
        let un: usize = DriverInitScaffold.formatTemplateSourceForKind("my-glass-app", kind: 2, &uiSrc)
        expect(containsBytes(uiSrc, hayLen: un, b"proven mod my_glass_app.main"))
        expect(containsBytes(uiSrc, hayLen: un, b".appearance(.system)"))
        expect(containsBytes(uiSrc, hayLen: un, b"UITheme.system("))
        expect(containsBytes(uiSrc, hayLen: un, b"UIStyleEnv.defaults()"))
        expect(containsBytes(uiSrc, hayLen: un, b"AppleButton("))
        expect(containsBytes(uiSrc, hayLen: un, b"test \"stepCounter stays within [0, 999]"))

        var cliSrc = Span<u8>(stack: 3072)
        let cn: usize = DriverInitScaffold.formatTemplateSourceForKind("my-cli-tool", kind: 3, &cliSrc)
        expect(containsBytes(cliSrc, hayLen: cn, b"proven mod my_cli_tool.main"))
        expect(containsBytes(cliSrc, hayLen: cn, b"use al.std.cli.command"))
        expect(containsBytes(cliSrc, hayLen: cn, b"CommandConfiguration("))
        expect(containsBytes(cliSrc, hayLen: cn, b"CommandHelp.writeHeader("))
        expect(containsBytes(cliSrc, hayLen: cn, b"TextSpanSink(buffer: buf)"))
        expect(containsBytes(cliSrc, hayLen: cn, b"test \"appConfig renders --version and --help"))
    }
}
