/// Wave 86 (`t1075` / `W86-A`): Declarative `al.toml` `[link]` Section (`libs`, `lib_dirs`, `frameworks`) Tests.
proven mod compiler.tests.t_w86_manifest_link_section

use compiler.driver.al_fs
use compiler.driver.al_link_args

suite "W86-A: Declarative al.toml [link] Parsing, Merging & Fail-Closed Security" {
    test "1. Parses multiline arrays, comments, trailing commas, single/double quotes, and ignores non-[link] sections" {
        let toml: Span<u8> = b"# Project manifest\n[package]\nname = \"demo\"\nlibs = [\"ignored_pkg_key\"]\n\n[link]\n# Link against SQLite & zlib\nlibs = [\"sqlite3\", 'z',]\nlib_dirs = [\n    \"/opt/homebrew/lib\", # Homebrew ARM64\n    '/usr/local/lib',\n]\nframeworks = [\n    \"CoreFoundation\",\n    \"Security\", # trailing comma ok\n]\nfuture_key = [\"ignored\"]\n\n[bundle.macos]\nbundle_id = \"dev.al.demo\"\nframeworks = [\"IgnoredAfterSection\"]\n"
        var buf = Span<u64>(stack: 36)
        var pool = Span<u8>(stack: 1024)
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseToml(toml, &buf, &pool) && buf[0] == 12 && buf[33] == 0)
        expect(DriverFS.strEquals(buf[1] as Str, "-l") && DriverFS.strEquals(buf[2] as Str, "sqlite3"))
        expect(DriverFS.strEquals(buf[3] as Str, "-l") && DriverFS.strEquals(buf[4] as Str, "z"))
        expect(DriverFS.strEquals(buf[5] as Str, "-L") && DriverFS.strEquals(buf[6] as Str, "/opt/homebrew/lib"))
        expect(DriverFS.strEquals(buf[7] as Str, "-L") && DriverFS.strEquals(buf[8] as Str, "/usr/local/lib"))
        expect(DriverFS.strEquals(buf[9] as Str, "-framework") && DriverFS.strEquals(buf[10] as Str, "CoreFoundation"))
        expect(DriverFS.strEquals(buf[11] as Str, "-framework") && DriverFS.strEquals(buf[12] as Str, "Security"))

        // Merging CLI flags appends cleanly after manifest entries and updates manifestHash
        let hManifest: u64 = DriverLinkArgs.manifestHash(buf.rawPtr as u64)
        var argv = Span<u64>(stack: 6)
        argv[0] = "al" as u64
        argv[1] = "build" as u64
        argv[2] = "-lm" as u64
        argv[3] = "-framework" as u64
        argv[4] = "Metal" as u64
        argv[5] = "main.al" as u64
        expect(DriverLinkArgs.appendFromArgv(argc: 6, argv.ptr, &buf) && buf[0] == 16 && buf[33] == 0)
        expect(DriverFS.strEquals(buf[13] as Str, "-l") && DriverFS.strEquals(buf[14] as Str, "m"))
        expect(DriverFS.strEquals(buf[15] as Str, "-framework") && DriverFS.strEquals(buf[16] as Str, "Metal"))
        expect(DriverLinkArgs.manifestHash(buf.rawPtr as u64) != hManifest)

        // Linux target skips all 3 -framework pairs while keeping libs & lib_dirs
        var linArgs = Span<u64>(stack: 24)
        let linEnd: usize = DriverLinkArgs.appendToArgsForTarget(buf.rawPtr as u64, isLinux: true, &linArgs, at: 0)
        expect(linEnd == 10 && DriverFS.strEquals(linArgs[8] as Str, "-l") && DriverFS.strEquals(linArgs[9] as Str, "m"))

        // Manifest without [link] produces 0 entries (preserves warm seal fast-hit!)
        let noLink: Span<u8> = b"[package]\nname = \"clean\"\nversion = \"1.0.0\"\n"
        var emptyBuf = Span<u64>(stack: 36)
        DriverLinkArgs.initBuf(&emptyBuf)
        expect(DriverLinkManifest.parseToml(noLink, &emptyBuf, &pool) && emptyBuf[0] == 0 && DriverLinkArgs.canTrySeal(emptyBuf, extFlags: 0))
    }

    test "2. Fails closed on unsafe lib/dir/framework names, unclosed arrays, non-array values, and >16 overflow" {
        var buf = Span<u64>(stack: 36)
        var pool = Span<u8>(stack: 1024)

        let badLib: Span<u8> = b"[link]\nlibs = [\"-evil\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badLib, &buf, &pool) && buf[33] == 1)

        let badDir: Span<u8> = b"[link]\nlib_dirs = [\"-rpath\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badDir, &buf, &pool) && buf[33] == 1)

        let badFw: Span<u8> = b"[link]\nframeworks = [\"../bad\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badFw, &buf, &pool) && buf[33] == 1)

        let unclosedArr: Span<u8> = b"[link]\nlibs = [\"z\"\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(unclosedArr, &buf, &pool) && buf[33] == 1)

        let badSyntax: Span<u8> = b"[link]\nlibs = \"z\"\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(badSyntax, &buf, &pool) && buf[33] == 1)

        let tooMany: Span<u8> = b"[link]\nlibs = [\"a\",\"b\",\"c\",\"d\",\"e\",\"f\",\"g\",\"h\",\"i\",\"j\",\"k\",\"l\",\"m\",\"n\",\"o\",\"p\",\"q\"]\n"
        DriverLinkArgs.initBuf(&buf)
        expect(!DriverLinkManifest.parseToml(tooMany, &buf, &pool) && buf[33] == 1)
    }
}
