/// Wave 84 (`t1065` / `W84-A`): Linker `-l <lib>` / `-l<lib>` & `-L <dir>` / `-L<dir>` Passthrough Tests.
proven mod compiler.tests.t_w84_link_lib_flags

use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_llvm_opt

suite "W84-A: -l / -L Linker Flag Validation, Collection & CLI Arg-Scanning Safety" {
    test "1. Accepts safe separate & attached -l/-L flags and rejects unsafe names, missing values, and >16 overflow" {
        expect(DriverLinkArgs.isValueFlag("-l") && DriverLinkArgs.isValueFlag("-L") && !DriverLinkArgs.isValueFlag("-o"))
        expect(DriverLinkArgs.isInlineFlag("-lz") && DriverLinkArgs.isInlineFlag("-L/usr/lib") && !DriverLinkArgs.isInlineFlag("-O3"))
        expect(DriverLlvmOpt.isCliValueFlag("-l") && DriverLlvmOpt.isCliValueFlag("-L"))
        expect(DriverCliAux.isFlag("-lz") && DriverCliAux.isFlag("-L/opt/homebrew/lib"))

        // Safe names & directories
        expect(DriverLinkArgs.isSafeLibName("z") && DriverLinkArgs.isSafeLibName("sqlite3") && DriverLinkArgs.isSafeLibName("c++") && DriverLinkArgs.isSafeLibName("foo_bar-1.2"))
        expect(DriverLinkArgs.isSafeLibDir("/usr/lib") && DriverLinkArgs.isSafeLibDir("/opt/homebrew/lib"))

        // Reject shell/flag/whitespace/empty/control injection
        expect(!DriverLinkArgs.isSafeLibName(""))
        expect(!DriverLinkArgs.isSafeLibName("-Wl,--evil"))
        expect(!DriverLinkArgs.isSafeLibName("z;rm"))
        expect(!DriverLinkArgs.isSafeLibName("foo bar"))
        expect(!DriverLinkArgs.isSafeLibName("../z"))
        expect(!DriverLinkArgs.isSafeLibDir(""))
        expect(!DriverLinkArgs.isSafeLibDir("-rpath"))

        // Collect mixed separate + attached flags and stop at `--`
        var argv = Span<u64>(stack: 12)
        argv[0] = "al" as u64
        argv[1] = "build" as u64
        argv[2] = "--auto" as u64
        argv[3] = "-L" as u64
        argv[4] = "/usr/lib" as u64
        argv[5] = "-L/opt/homebrew/lib" as u64
        argv[6] = "-l" as u64
        argv[7] = "sqlite3" as u64
        argv[8] = "-lz" as u64
        argv[9] = "main.al" as u64
        argv[10] = "--" as u64
        argv[11] = "-l-after-dash" as u64
        var buf = Span<u64>(stack: 36)
        expect(DriverLinkArgs.collect(argc: 12, argv.ptr, &buf) && buf[0] == 8 && buf[33] == 0)
        expect(DriverLinkArgs.manifestHash(buf.rawPtr as u64) != 0)

        // Missing value after trailing `-l` fails cleanly
        var badArgv = Span<u64>(stack: 4)
        badArgv[0] = "al" as u64
        badArgv[1] = "test" as u64
        badArgv[2] = "-l" as u64
        expect(!DriverLinkArgs.collect(argc: 3, badArgv.ptr, &buf) && buf[33] == 1)

        // Leading `-` library name fails cleanly
        badArgv[2] = "-l--evil" as u64
        expect(!DriverLinkArgs.collect(argc: 3, badArgv.ptr, &buf) && buf[33] == 1)

        // >16 link flags overflow fails cleanly
        var many = Span<u64>(stack: 20)
        many[0] = "al" as u64
        many[1] = "build" as u64
        for k in 0..17 { many[2 +% k] = "-lz" as u64 }
        expect(!DriverLinkArgs.collect(argc: 19, many.ptr, &buf) && buf[33] == 1)
    }

    test "2. parseCliArgs skips -l/-L without mistaking library names for input .al files and stamps fileMeta" {
        var argv = Span<u64>(stack: 8)
        argv[0] = "al" as u64
        argv[1] = "test" as u64
        argv[2] = "--auto" as u64
        argv[3] = "-L" as u64
        argv[4] = "/usr/lib" as u64
        argv[5] = "-l" as u64
        argv[6] = "z" as u64
        argv[7] = "foo.al" as u64
        var parsed = Span<u64>(stack: 8)
        DriverCliAux.parseCliArgs(argc: 8, argv.ptr, modeCode: 8, &parsed)
        expect(parsed[0] == 1 && DriverFS.strEquals(parsed[4] as Str, "foo.al"))

        var buf = Span<u64>(stack: 36)
        expect(DriverLinkArgs.collect(argc: 8, argv.ptr, &buf) && buf[0] == 4)
        var fileMeta = Span<u32>.allocate(count: 32_804)
        defer { fileMeta.deallocate() }
        expect(!DriverLinkArgs.hasExtra(fileMeta))
        DriverLinkArgs.stampMetaPtr(extraPtr: buf.rawPtr as u64, &fileMeta)
        expect(DriverLinkArgs.hasExtra(fileMeta))
        var linkOut = Span<u64>(stack: 12)
        let nEnd: usize = DriverLinkArgs.appendToArgs(DriverLinkArgs.extraPtrFromMeta(fileMeta), &linkOut, at: 1)
        expect(nEnd == 5 && DriverFS.strEquals(linkOut[1] as Str, "-L") && DriverFS.strEquals(linkOut[2] as Str, "/usr/lib") && DriverFS.strEquals(linkOut[3] as Str, "-l") && DriverFS.strEquals(linkOut[4] as Str, "z"))
    }
}
