/// Linker `-l <name>` / `-l<name>` and `-L <dir>` / `-L<dir>` flag validation & collection (`W84-A`).
///
/// Parses up to `16` extra linker flags safely without shell interpolation and passes raw C-string
/// `(flag, value)` pairs straight into `posix_spawn` `argv` for `/usr/bin/ld` (macOS) and `/usr/bin/clang` (Linux).
mod compiler.driver.al_link_args

use compiler.driver.al_fs

/// Validated linker `-l` / `-L` flag collector for `al build`, `al test`, and `al run`.
pub struct DriverLinkArgs {
    /// Returns `true` for two-token linker flags (`-l` or `-L`).
    pub static fun isValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "-l") || DriverFS.strEquals(arg, "-L")
    }

    /// Returns `true` for attached single-token linker flags (`-l<name>` or `-L<dir>`).
    pub static fun isInlineFlag(_ arg: Str) -> bool {
        let p = arg as *u8
        p[0] == 45 && (p[1] == 108 || p[1] == 76) && p[2] != 0
    }

    private static fun isLibNameByte(_ b: u8) -> bool {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57)
            || b == 95 || b == 46 || b == 43 || b == 45
    }

    /// Validates a library name for `-l`: non-empty, `<= 128` bytes, no leading `-`, ASCII `[A-Za-z0-9_.+-]`.
    pub static fun isSafeLibName(_ name: Str) -> bool {
        let p = name as *u8
        let len: usize = DriverFS.strLength(name)
        guard len >= 1, len <= 128, p[0] != 45 else { return false }
        for i in 0..len {
            if !DriverLinkArgs.isLibNameByte(p[i]) { return false }
        }
        true
    }

    /// Validates a search directory for `-L`: non-empty, `<= 512` bytes, no leading `-`, printable non-control bytes.
    pub static fun isSafeLibDir(_ dir: Str) -> bool {
        let p = dir as *u8
        let len: usize = DriverFS.strLength(dir)
        guard len >= 1, len <= 512, p[0] != 45 else { return false }
        for i in 0..len {
            if p[i] < 32 || p[i] == 127 { return false }
        }
        true
    }

    private static fun mixHash(_ h: u64, kind: u64, _ val: Str) -> u64 {
        var acc: u64 = (h ^ kind) *% 1_099_511_628_211
        let p = val as *u8
        let len: usize = DriverFS.strLength(val)
        for i in 0..len {
            acc = (acc ^ (p[i] as u64)) *% 1_099_511_628_211
        }
        acc
    }

    private static fun pushPair(isLib: bool, _ val: Str, outBuf: inout Span<u64>) -> bool {
        let ok: bool = isLib ? DriverLinkArgs.isSafeLibName(val) : DriverLinkArgs.isSafeLibDir(val)
        let n = outBuf[0] as usize
        guard ok, n +% 2 <= 32 else {
            outBuf[33] = 1
            return false
        }
        outBuf[1 +% n] = (isLib ? "-l" : "-L") as u64
        outBuf[2 +% n] = val as u64
        outBuf[0] = (n +% 2) as u64
        outBuf[34] = DriverLinkArgs.mixHash(outBuf[34], kind: isLib ? 108 : 76, val)
        true
    }

    /// Scans `argv[2..argc)` (stopping at `--`) for `-l`/`-L` flags into `outBuf` (`count >= 36`).
    /// `outBuf[0]` = argv token count (`0..32`), `outBuf[1..1+n)` = alternating flag/value C strings,
    /// `outBuf[33]` = error flag (`0` ok, `1` invalid/overflow), `outBuf[34]` = manifest hash.
    pub static fun collect(argc: i32, _ argv: Str, outBuf: inout Span<u64>) -> bool {
        outBuf[0] = 0
        outBuf[33] = 0
        outBuf[34] = 14_695_981_039_346_656_037
        let nArgs = argc > 0 ? (argc as usize) : 0
        var i: usize = 2
        while i < nArgs limit nArgs +% 1 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(arg, "--") { break }
            if DriverLinkArgs.isValueFlag(arg) {
                guard i +% 1 < nArgs else {
                    outBuf[33] = 1
                    return false
                }
                let val: Str = unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }
                if !DriverLinkArgs.pushPair(isLib: (arg as *u8)[1] == 108, val, &outBuf) { return false }
                i +%= 2
                continue
            }
            if DriverLinkArgs.isInlineFlag(arg) {
                let val = ((arg as u64) +% 2) as Str
                if !DriverLinkArgs.pushPair(isLib: (arg as *u8)[1] == 108, val, &outBuf) { return false }
            }
            i +%= 1
        }
        true
    }

    /// Collects `-l`/`-L` flags or prints a clear diagnostic and returns `false`.
    pub static fun collectOrPrintErr(argc: i32, _ argv: Str, outBuf: inout Span<u64>) -> bool {
        if DriverLinkArgs.collect(argc: argc, argv, &outBuf) { return true }
        DriverFS.printStr("al: invalid -l/-L linker argument (expected non-empty safe name/dir, max 16)\n")
        false
    }

    /// Returns `outBuf.rawPtr as u64` when non-empty, else `0`.
    pub static fun ptrIfNonEmpty(_ outBuf: Span<u64>) -> u64 { outBuf[0] != 0 ? (outBuf.rawPtr as u64) : 0 }

    /// Returns `true` iff no extra linker flags or manifest/timings flags block the seal fast-hit cache.
    pub static fun canTrySeal(_ outBuf: Span<u64>, extFlags: u64) -> bool { outBuf[0] == 0 && (extFlags & 6) == 0 }

    /// Stores the `outBuf` raw pointer (`0` when empty) into `fileMeta[32_800..32_801]`.
    pub static fun stampMetaPtr(extraPtr: u64, fileMeta: inout Span<u32>) {
        if fileMeta.count < 32_802 { return }
        fileMeta[32_800] = (extraPtr & 0xFFFF_FFFF) as u32
        fileMeta[32_801] = (extraPtr >> 32) as u32
    }

    /// Reads the `outBuf` pointer from `fileMeta[32_800..32_801]` (`0` when unset).
    pub static fun extraPtrFromMeta(_ fileMeta: Span<u32>) -> u64 {
        fileMeta.count >= 32_802 ? ((fileMeta[32_800] as u64) | ((fileMeta[32_801] as u64) << 32)) : 0
    }

    /// Returns `true` iff at least one `-l` or `-L` linker flag is active in `fileMeta`.
    pub static fun hasExtra(_ fileMeta: Span<u32>) -> bool {
        let p: u64 = DriverLinkArgs.extraPtrFromMeta(fileMeta)
        if p == 0 { return false }
        let buf: Span<u64> = unsafe { Span(p as *u64, count: 36) }
        buf[0] != 0
    }

    /// Returns the FNV-1a manifest hash of collected linker flags (`0` when unset).
    pub static fun manifestHash(extraPtr: u64) -> u64 {
        if extraPtr == 0 { return 0 }
        let buf: Span<u64> = unsafe { Span(extraPtr as *u64, count: 36) }
        buf[0] != 0 ? buf[34] : 0
    }

    /// Appends collected `-L`/`-l` argv pointers from `extraPtr` into `args` starting at `idx`, leaving room for trailing NUL.
    pub static fun appendToArgs(extraPtr: u64, args: inout Span<u64>, at idx: usize) -> usize {
        if extraPtr == 0 { return idx }
        let buf: Span<u64> = unsafe { Span(extraPtr as *u64, count: 36) }
        let n = (buf[0] <= 32 ? buf[0] : 32) as usize
        var cur: usize = idx
        for i in 0..n {
            if cur +% 1 >= args.count { break }
            args[cur] = buf[1 +% i]
            cur +%= 1
        }
        cur
    }
}

test "DriverLinkArgs validates -l/-L names and collects separate/attached flags safely" {
    expect(DriverLinkArgs.isValueFlag("-l") && DriverLinkArgs.isValueFlag("-L") && !DriverLinkArgs.isValueFlag("-lz"))
    expect(DriverLinkArgs.isInlineFlag("-lz") && DriverLinkArgs.isInlineFlag("-L/usr/lib") && !DriverLinkArgs.isInlineFlag("-l"))
    expect(DriverLinkArgs.isSafeLibName("z") && DriverLinkArgs.isSafeLibName("sqlite3") && DriverLinkArgs.isSafeLibName("c++"))
    expect(!DriverLinkArgs.isSafeLibName("") && !DriverLinkArgs.isSafeLibName("-evil") && !DriverLinkArgs.isSafeLibName("a b") && !DriverLinkArgs.isSafeLibName("a;rm"))
    expect(DriverLinkArgs.isSafeLibDir("/usr/lib") && DriverLinkArgs.isSafeLibDir("/opt/homebrew/lib"))
    expect(!DriverLinkArgs.isSafeLibDir("") && !DriverLinkArgs.isSafeLibDir("-Lbad"))

    var argv = Span<u64>(stack: 10)
    argv[0] = "al" as u64
    argv[1] = "test" as u64
    argv[2] = "-L" as u64
    argv[3] = "/usr/lib" as u64
    argv[4] = "-lz" as u64
    argv[5] = "-l" as u64
    argv[6] = "sqlite3" as u64
    argv[7] = "--" as u64
    argv[8] = "-l" as u64
    argv[9] = "-ignored-after-dash" as u64
    var out = Span<u64>(stack: 36)
    expect(DriverLinkArgs.collect(argc: 10, argv.ptr, &out) && out[0] == 6 && out[33] == 0)
    expect(DriverFS.strEquals(out[1] as Str, "-L") && DriverFS.strEquals(out[2] as Str, "/usr/lib"))
    expect(DriverFS.strEquals(out[3] as Str, "-l") && DriverFS.strEquals(out[4] as Str, "z"))
    expect(DriverFS.strEquals(out[5] as Str, "-l") && DriverFS.strEquals(out[6] as Str, "sqlite3"))

    var linkArgv = Span<u64>(stack: 16)
    let endIdx: usize = DriverLinkArgs.appendToArgs(out.rawPtr as u64, &linkArgv, at: 2)
    expect(endIdx == 8 && DriverFS.strEquals(linkArgv[2] as Str, "-L") && DriverFS.strEquals(linkArgv[7] as Str, "sqlite3"))
}
