/// Wave 89 (`t1093` / `W89-D`): `al --help` & `al doctor` `[link]` Summary Formatting Tests.
proven mod compiler.tests.t_w89_doctor_help_link

use compiler.driver.al_doctor
use compiler.driver.al_fs
use compiler.driver.al_link_args

suite "W89-D: al doctor [link] Summary Formatting & Fail-Closed Diagnostics" {
    test "1. Formats empty, single, multi-flag ([link] + [link.macos]/[link.linux]), and invalid [link] summaries zero-alloc" {
        var buf = Span<u64>(stack: 36)
        var pool = Span<u8>(stack: 1024)
        var out = Span<u8>(stack: 256)

        // Empty -> "none"
        DriverLinkArgs.initBuf(&buf)
        let n0: usize = DriverLinkArgs.formatSummary(buf, &out)
        expect(n0 == 4 && DriverFS.strEquals(out.ptr, "none"))

        // Single sqlite3 flag
        let toml1: Span<u8> = b"[link]\nlibs = [\"sqlite3\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(toml1, isLinux: false, &buf, &pool))
        let n1: usize = DriverLinkArgs.formatSummary(buf, &out)
        expect(n1 > 20 && DriverFS.strEquals(out.ptr, "1 flag(s) from al.toml: -l sqlite3"))

        // Multi-flag macOS ([link] + [link.macos])
        let tomlMulti: Span<u8> = b"[link]\nlibs = [\"z\"]\nlib_dirs = [\"/usr/lib\"]\n[link.macos]\nframeworks = [\"CoreFoundation\"]\n[link.linux]\nlibs = [\"dl\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(tomlMulti, isLinux: false, &buf, &pool))
        let n2: usize = DriverLinkArgs.formatSummary(buf, &out)
        expect(n2 > 40 && DriverFS.strEquals(out.ptr, "3 flag(s) from al.toml: -l z, -L /usr/lib, -framework CoreFoundation"))

        // Linux sees [link] + [link.linux]
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(tomlMulti, isLinux: true, &buf, &pool))
        let n3: usize = DriverLinkArgs.formatSummary(buf, &out)
        expect(n3 > 30 && DriverFS.strEquals(out.ptr, "3 flag(s) from al.toml: -l z, -L /usr/lib, -l dl"))

        // Invalid [link] formats clear fail-closed diagnostic
        let badToml: Span<u8> = b"[link]\nframeworks = [\"../bad\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseTomlForTarget(badToml, isLinux: false, &buf, &pool))
        let nBad: usize = DriverLinkArgs.formatSummary(buf, &out)
        expect(nBad > 10 && DriverFS.strEquals(out.ptr, "invalid [link] entry in al.toml"))
    }

    test "2. Truncates cleanly into tight output buffers without overflow and preserves DriverDoctor versionString" {
        var buf = Span<u64>(stack: 36)
        var pool = Span<u8>(stack: 512)
        let toml: Span<u8> = b"[link]\nlibs = [\"sqlite3\", \"z\"]\n[link.macos]\nframeworks = [\"CoreFoundation\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(toml, isLinux: false, &buf, &pool))
        var tiny = Span<u8>(stack: 16)
        let nTiny: usize = DriverLinkArgs.formatSummary(buf, &tiny)
        expect(nTiny == 15 && tiny[15] == 0)
        expect(DriverFS.strLength(DriverDoctor.versionString) > 0)
    }
}
