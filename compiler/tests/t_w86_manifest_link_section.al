/// Wave 86 + 88 + 100 (`t1075`/`t1088`/`t1147`): Declarative `al.toml` `[link]`, `[link.macos]`, & `[link.linux]` Tests (64-flag limit).
proven mod compiler.tests.t_w86_manifest_link_section

use compiler.driver.al_fs
use compiler.driver.al_link_args

suite "W86-A + W88-D + W100-C: Declarative al.toml [link] / [link.macos] / [link.linux] Parsing & Security" {
    test "1. Parses multiline [link] + OS-scoped [link.macos]/[link.linux], merges CLI flags, and ignores other sections" {
        let toml: Span<u8> = b"# Project manifest\n[package]\nname = \"demo\"\nlibs = [\"ignored_pkg_key\"]\n\n[link]\n# Link against SQLite & zlib\nlibs = [\"sqlite3\", 'z',]\nlib_dirs = [\n    \"/opt/homebrew/lib\", # Homebrew ARM64\n    '/usr/local/lib',\n]\nfuture_key = [\"ignored\"]\n\n[link.macos]\nframeworks = [\n    \"CoreFoundation\",\n    \"Security\", # trailing comma ok\n]\n\n[link.linux]\nlibs = [\"dl\", \"rt\"]\nlib_dirs = [\"/usr/lib/x86_64-linux-gnu\"]\n\n[bundle.macos]\nbundle_id = \"dev.al.demo\"\nframeworks = [\"IgnoredAfterSection\"]\n"
        var macBuf = Span<u64>(stack: 136)
        var macPool = Span<u8>(stack: 1024)
        DriverLinkArgs.initBuf(&macBuf)
        expect(DriverLinkManifest.parseTomlForTarget(toml, isLinux: false, &macBuf, &macPool) && macBuf[0] == 12 && macBuf[129] == 0)
        expect(DriverFS.strEquals(macBuf[1] as Str, "-l") && DriverFS.strEquals(macBuf[2] as Str, "sqlite3"))
        expect(DriverFS.strEquals(macBuf[3] as Str, "-l") && DriverFS.strEquals(macBuf[4] as Str, "z"))
        expect(DriverFS.strEquals(macBuf[5] as Str, "-L") && DriverFS.strEquals(macBuf[6] as Str, "/opt/homebrew/lib"))
        expect(DriverFS.strEquals(macBuf[7] as Str, "-L") && DriverFS.strEquals(macBuf[8] as Str, "/usr/local/lib"))
        expect(DriverFS.strEquals(macBuf[9] as Str, "-framework") && DriverFS.strEquals(macBuf[10] as Str, "CoreFoundation"))
        expect(DriverFS.strEquals(macBuf[11] as Str, "-framework") && DriverFS.strEquals(macBuf[12] as Str, "Security"))

        // Linux target selects [link] + [link.linux] and completely skips [link.macos]
        var linBuf = Span<u64>(stack: 136)
        var linPool = Span<u8>(stack: 1024)
        DriverLinkArgs.initBuf(&linBuf)
        expect(DriverLinkManifest.parseTomlForTarget(toml, isLinux: true, &linBuf, &linPool) && linBuf[0] == 14 && linBuf[129] == 0)
        expect(DriverFS.strEquals(linBuf[9] as Str, "-l") && DriverFS.strEquals(linBuf[10] as Str, "dl"))
        expect(DriverFS.strEquals(linBuf[11] as Str, "-l") && DriverFS.strEquals(linBuf[12] as Str, "rt"))
        expect(DriverFS.strEquals(linBuf[13] as Str, "-L") && DriverFS.strEquals(linBuf[14] as Str, "/usr/lib/x86_64-linux-gnu"))

        // Merging CLI flags appends cleanly after manifest entries and updates manifestHash
        let hManifest: u64 = DriverLinkArgs.manifestHash(macBuf.rawPtr as u64)
        var argv = Span<u64>(stack: 6)
        argv[0] = "al" as u64
        argv[1] = "build" as u64
        argv[2] = "-lm" as u64
        argv[3] = "-framework" as u64
        argv[4] = "Metal" as u64
        argv[5] = "main.al" as u64
        expect(DriverLinkArgs.appendFromArgv(argc: 6, argv.ptr, &macBuf) && macBuf[0] == 16 && macBuf[129] == 0)
        expect(DriverFS.strEquals(macBuf[13] as Str, "-l") && DriverFS.strEquals(macBuf[14] as Str, "m"))
        expect(DriverFS.strEquals(macBuf[15] as Str, "-framework") && DriverFS.strEquals(macBuf[16] as Str, "Metal"))
        expect(DriverLinkArgs.manifestHash(macBuf.rawPtr as u64) != hManifest)

        // Manifest without [link] produces 0 entries (preserves warm seal fast-hit!)
        let noLink: Span<u8> = b"[package]\nname = \"clean\"\nversion = \"1.0.0\"\n"
        var emptyBuf = Span<u64>(stack: 136)
        DriverLinkArgs.initBuf(&emptyBuf)
        expect(DriverLinkManifest.parseToml(noLink, &emptyBuf, &macPool) && emptyBuf[0] == 0 && DriverLinkArgs.canTrySeal(emptyBuf, extFlags: 0))
    }

    test "2. Fails closed on unsafe entries in [link]/[link.macos]/[link.linux], unclosed arrays, bad syntax, and >64 overflow" {
        var buf = Span<u64>(stack: 136)
        var pool = Span<u8>(stack: 4096)

        let badLib: Span<u8> = b"[link]\nlibs = [\"-evil\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badLib, &buf, &pool) && buf[129] == 1)

        let badDir: Span<u8> = b"[link]\nlib_dirs = [\"-rpath\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badDir, &buf, &pool) && buf[129] == 1)

        let badMacFw: Span<u8> = b"[link.macos]\nframeworks = [\"../bad\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseTomlForTarget(badMacFw, isLinux: false, &buf, &pool) && buf[129] == 1)
        // Inactive OS section does not interfere on the opposite OS
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(badMacFw, isLinux: true, &buf, &pool) && buf[0] == 0)

        let badLinuxLib: Span<u8> = b"[link.linux]\nlibs = [\"-Wl,--bad\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseTomlForTarget(badLinuxLib, isLinux: true, &buf, &pool) && buf[129] == 1)
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(badLinuxLib, isLinux: false, &buf, &pool) && buf[0] == 0)

        let unclosedArr: Span<u8> = b"[link]\nlibs = [\"z\"\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(unclosedArr, &buf, &pool) && buf[129] == 1)

        let badSyntax: Span<u8> = b"[link]\nlibs = \"z\"\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badSyntax, &buf, &pool) && buf[129] == 1)

        // 65 libs exceeds the raised 64-flag limit and fails closed cleanly
        let tooMany: Span<u8> = b"[link]\nlibs = [\"a1\",\"a2\",\"a3\",\"a4\",\"a5\",\"a6\",\"a7\",\"a8\",\"a9\",\"a10\",\"a11\",\"a12\",\"a13\",\"a14\",\"a15\",\"a16\",\"a17\",\"a18\",\"a19\",\"a20\",\"a21\",\"a22\",\"a23\",\"a24\",\"a25\",\"a26\",\"a27\",\"a28\",\"a29\",\"a30\",\"a31\",\"a32\",\"a33\",\"a34\",\"a35\",\"a36\",\"a37\",\"a38\",\"a39\",\"a40\",\"a41\",\"a42\",\"a43\",\"a44\",\"a45\",\"a46\",\"a47\",\"a48\",\"a49\",\"a50\",\"a51\",\"a52\",\"a53\",\"a54\",\"a55\",\"a56\",\"a57\",\"a58\",\"a59\",\"a60\",\"a61\",\"a62\",\"a63\",\"a64\",\"a65\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(tooMany, &buf, &pool) && buf[129] == 1)
    }
}
