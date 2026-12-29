/// Wave 84 + 85 + 100 (`t1065`/`t1070`/`t1147`): Linker `-l <lib>`, `-L <dir>`, and macOS `-framework <Name>` Passthrough Tests (64-flag limit).
proven mod compiler.tests.t_w84_link_lib_flags

use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_llvm_opt

suite "W84-A + W85-A + W100-C: -l / -L / -framework Linker Flag Validation, Collection & 64-Flag Cap" {
    test "1. Accepts safe -l/-L/-framework flags and rejects unsafe names, missing values, and >64 overflow" {
        expect(DriverLinkArgs.isValueFlag("-l") && DriverLinkArgs.isValueFlag("-L") && DriverLinkArgs.isValueFlag("-framework") && !DriverLinkArgs.isValueFlag("-o"))
        expect(DriverLinkArgs.isInlineFlag("-lz") && DriverLinkArgs.isInlineFlag("-L/usr/lib") && !DriverLinkArgs.isInlineFlag("-O3"))
        expect(DriverLlvmOpt.isCliValueFlag("-l") && DriverLlvmOpt.isCliValueFlag("-L"))
        expect(DriverCliAux.isFlag("-lz") && DriverCliAux.isFlag("-L/opt/homebrew/lib"))

        // Safe names, directories & Apple frameworks
        expect(DriverLinkArgs.isSafeLibName("z") && DriverLinkArgs.isSafeLibName("sqlite3") && DriverLinkArgs.isSafeLibName("c++") && DriverLinkArgs.isSafeLibName("foo_bar-1.2"))
        expect(DriverLinkArgs.isSafeLibDir("/usr/lib") && DriverLinkArgs.isSafeLibDir("/opt/homebrew/lib"))
        expect(DriverLinkArgs.isSafeFrameworkName("CoreFoundation") && DriverLinkArgs.isSafeFrameworkName("Security") && DriverLinkArgs.isSafeFrameworkName("Metal_2"))

        // Reject shell/flag/path-traversal/whitespace/empty injection
        expect(!DriverLinkArgs.isSafeLibName("") && !DriverLinkArgs.isSafeLibName("-Wl,--evil") && !DriverLinkArgs.isSafeLibName("z;rm") && !DriverLinkArgs.isSafeLibName("foo bar") && !DriverLinkArgs.isSafeLibName("../z"))
        expect(!DriverLinkArgs.isSafeLibDir("") && !DriverLinkArgs.isSafeLibDir("-rpath"))
        expect(!DriverLinkArgs.isSafeFrameworkName("") && !DriverLinkArgs.isSafeFrameworkName("../bad") && !DriverLinkArgs.isSafeFrameworkName("-evil") && !DriverLinkArgs.isSafeFrameworkName("Core.Foundation"))

        // Collect mixed -L, -l, and -framework flags and stop at `--`
        var argv = Span<u64>(stack: 14)
        argv[0] = "al" as u64
        argv[1] = "build" as u64
        argv[2] = "--auto" as u64
        argv[3] = "-L" as u64
        argv[4] = "/usr/lib" as u64
        argv[5] = "-L/opt/homebrew/lib" as u64
        argv[6] = "-framework" as u64
        argv[7] = "CoreFoundation" as u64
        argv[8] = "-l" as u64
        argv[9] = "sqlite3" as u64
        argv[10] = "-lz" as u64
        argv[11] = "main.al" as u64
        argv[12] = "--" as u64
        argv[13] = "-framework" as u64
        var buf = Span<u64>(stack: 136)
        expect(DriverLinkArgs.collect(argc: 14, argv.ptr, &buf) && buf[0] == 10 && buf[129] == 0)
        let h1: u64 = DriverLinkArgs.manifestHash(buf.rawPtr as u64)
        expect(h1 != 0)
        // Changing framework name changes manifestHash so .alkey invalidates cleanly
        argv[7] = "Security" as u64
        var buf2 = Span<u64>(stack: 136)
        expect(DriverLinkArgs.collect(argc: 14, argv.ptr, &buf2) && DriverLinkArgs.manifestHash(buf2.rawPtr as u64) != h1)

        // Missing value after trailing `-l` or `-framework` fails cleanly
        var badArgv = Span<u64>(stack: 4)
        badArgv[0] = "al" as u64
        badArgv[1] = "test" as u64
        badArgv[2] = "-l" as u64
        expect(!DriverLinkArgs.collect(argc: 3, badArgv.ptr, &buf) && buf[129] == 1)
        badArgv[2] = "-framework" as u64
        expect(!DriverLinkArgs.collect(argc: 3, badArgv.ptr, &buf) && buf[129] == 1)
        badArgv[3] = "../bad" as u64
        expect(!DriverLinkArgs.collect(argc: 4, badArgv.ptr, &buf) && buf[129] == 1)

        // Leading `-` library name & >64 link flags overflow fail cleanly
        badArgv[2] = "-l--evil" as u64
        expect(!DriverLinkArgs.collect(argc: 3, badArgv.ptr, &buf) && buf[129] == 1)
        var many = Span<u64>(stack: 70)
        many[0] = "al" as u64
        many[1] = "build" as u64
        for k in 0..65 { many[2 +% k] = "-lz" as u64 }
        expect(DriverLinkArgs.collect(argc: 66, many.ptr, &buf) && buf[0] == 128 && buf[129] == 0)
        expect(!DriverLinkArgs.collect(argc: 67, many.ptr, &buf) && buf[129] == 1)
    }

    test "2. parseCliArgs skips -l/-L/-framework without mistaking names for .al files, and target filtering keeps Linux portable" {
        var argv = Span<u64>(stack: 10)
        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "--auto" as u64
        argv[3] = "-L" as u64
        argv[4] = "/usr/lib" as u64
        argv[5] = "-framework" as u64
        argv[6] = "CoreFoundation" as u64
        argv[7] = "-l" as u64
        argv[8] = "z" as u64
        argv[9] = "foo.al" as u64
        var parsed = Span<u64>(stack: 8)
        DriverCliAux.parseCliArgs(argc: 10, argv.ptr, modeCode: 8, &parsed)
        expect(parsed[0] == 1 && DriverFS.strEquals(parsed[4] as Str, "foo.al"))

        var buf = Span<u64>(stack: 136)
        expect(DriverLinkArgs.collect(argc: 10, argv.ptr, &buf) && buf[0] == 6)
        var fileMeta = Span<u32>.allocate(count: 32_804)
        defer { fileMeta.deallocate() }
        expect(!DriverLinkArgs.hasExtra(fileMeta))
        DriverLinkArgs.stampMetaPtr(extraPtr: buf.rawPtr as u64, &fileMeta)
        expect(DriverLinkArgs.hasExtra(fileMeta))

        // macOS emits -L /usr/lib -framework CoreFoundation -l z
        var macOut = Span<u64>(stack: 12)
        let macEnd: usize = DriverLinkArgs.appendToArgsForTarget(DriverLinkArgs.extraPtrFromMeta(fileMeta), isLinux: false, &macOut, at: 1)
        expect(macEnd == 7 && DriverFS.strEquals(macOut[3] as Str, "-framework") && DriverFS.strEquals(macOut[4] as Str, "CoreFoundation") && DriverFS.strEquals(macOut[5] as Str, "-l") && DriverFS.strEquals(macOut[6] as Str, "z"))

        // Linux skips -framework CoreFoundation cleanly while keeping -L /usr/lib and -l z
        var linOut = Span<u64>(stack: 12)
        let linEnd: usize = DriverLinkArgs.appendToArgsForTarget(DriverLinkArgs.extraPtrFromMeta(fileMeta), isLinux: true, &linOut, at: 1)
        expect(linEnd == 5 && DriverFS.strEquals(linOut[1] as Str, "-L") && DriverFS.strEquals(linOut[2] as Str, "/usr/lib") && DriverFS.strEquals(linOut[3] as Str, "-l") && DriverFS.strEquals(linOut[4] as Str, "z"))
    }
}
