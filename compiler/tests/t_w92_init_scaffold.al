/// Wave 92 (`t1108` / `W92-D`): Modern `al init` / `al new` Scaffolding & Commented `[link]` Tests.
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

suite "W92-D: Modern al init / al new Scaffolding (proven mod + commented [link] + hyphen-safe module id)" {
    test "1. Scaffolded al.toml contains commented [link]/[link.macos]/[link.linux] and parses cleanly with 0 active link flags" {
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
    }

    test "2. Scaffolded binary & library sources sanitize hyphenated names and use modern proven mod + effects + tests" {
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
    }
}
