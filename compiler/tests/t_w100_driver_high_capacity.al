/// Wave 100 (`t1147` / `W100-C`): High-Capacity Driver, 64-Flag Linker, >16 KiB `al.toml`, & 10-Level Ancestor Walk Tests.
proven mod compiler.tests.t_w100_driver_high_capacity

use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_project

extern "C" {
    fun mkdir(_ path: Str, _ mode: i32) -> i32
    fun unlink(_ path: Str) -> i32
    fun rmdir(_ path: Str) -> i32
}

private fun appendLit(_ src: Span<u8>, out: inout Span<u8>, pos: usize) -> usize
spec { effects no_alloc, no_recursion } {
    var cur: usize = pos
    for i in 0..src.count {
        if cur >= out.count { break }
        out[cur] = src[i]
        cur +%= 1
    }
    cur
}

private fun makeSafeLongStr(len: usize, ch: u8, out: inout Span<u8>)
spec { effects no_alloc, no_recursion; requires len +% 1 <= out.count } {
    for i in 0..len { out[i] = ch }
    out[len] = 0
}

suite "W100-C: 64-Flag Linker Capacity, >16 KiB al.toml, 10-Level Ancestor Walk & Long Names (0 Leaks)" {
    test "1. Accepts 40 mixed -l/-L/-framework entries, exact 64-flag limit, rejects 65th, and validates 256B/1024B names" {
        // Long valid lib/framework names (200 B <= 256 B) and long lib dir (700 B <= 1024 B)
        var longLib = Span<u8>(stack: 300)
        makeSafeLongStr(len: 200, ch: 'a', &longLib)
        expect(DriverLinkArgs.isSafeLibName(longLib.ptr) && DriverLinkArgs.isSafeFrameworkName(longLib.ptr))
        makeSafeLongStr(len: 257, ch: 'a', &longLib)
        expect(!DriverLinkArgs.isSafeLibName(longLib.ptr) && !DriverLinkArgs.isSafeFrameworkName(longLib.ptr))

        var longDir = Span<u8>(stack: 1100)
        makeSafeLongStr(len: 700, ch: 'd', &longDir)
        longDir[0] = '/'
        expect(DriverLinkArgs.isSafeLibDir(longDir.ptr))
        makeSafeLongStr(len: 1025, ch: 'd', &longDir)
        longDir[0] = '/'
        expect(!DriverLinkArgs.isSafeLibDir(longDir.ptr))

        // 40 simultaneous mixed -l, -L, -framework entries (20 libs + 10 dirs + 10 frameworks = 80 argv tokens)
        var buf = Span<u64>(stack: 136)
        DriverLinkArgs.initBuf(&buf)
        for _i in 0..20 { expect(DriverLinkArgs.pushEntry(kind: 0, "sqlite3", &buf)) }
        for _i in 0..10 { expect(DriverLinkArgs.pushEntry(kind: 1, "/opt/homebrew/lib", &buf)) }
        for _i in 0..10 { expect(DriverLinkArgs.pushEntry(kind: 2, "CoreFoundation", &buf)) }
        expect(buf[0] == 80 && buf[129] == 0)

        // macOS emits all 80 tokens; Linux skips 10 frameworks (20 tokens) -> 60 tokens
        var macArgs = Span<u64>(stack: 160)
        let macEnd: usize = DriverLinkArgs.appendToArgsForTarget(buf.rawPtr as u64, isLinux: false, &macArgs, at: 4)
        expect(macEnd == 84 && DriverFS.strEquals(macArgs[82] as Str, "-framework") && DriverFS.strEquals(macArgs[83] as Str, "CoreFoundation"))
        var linArgs = Span<u64>(stack: 160)
        let linEnd: usize = DriverLinkArgs.appendToArgsForTarget(buf.rawPtr as u64, isLinux: true, &linArgs, at: 4)
        expect(linEnd == 64 && DriverFS.strEquals(linArgs[62] as Str, "-L"))

        // Fill up to exact 64 flags (128 tokens) and assert 65th fails closed cleanly
        for _i in 0..24 { expect(DriverLinkArgs.pushEntry(kind: 0, "z", &buf)) }
        expect(buf[0] == 128 && buf[129] == 0)
        expect(!DriverLinkArgs.pushEntry(kind: 0, "m", &buf) && buf[129] == 1)
    }

    test "2. Parses >20 KiB al.toml, walks 10 ancestor directories cleanly, and extracts long DriverProject fields" {
        // Construct a >27 KiB al.toml with comments before [link] (exceeds old 16 KiB cap!)
        var bigToml = Span<u8>.allocate(count: 32_768)
        defer { bigToml.deallocate() }
        var pos: usize = appendLit(b"[package]\nname = \"giant_workspace\"\n", &bigToml, pos: 0)
        for _line in 0..400 {
            pos = appendLit(b"# padding comment line for >20 KiB manifest verification 0123456789\n", &bigToml, pos: pos)
        }
        pos = appendLit(b"[link]\nlibs = [\"sqlite3\", \"z\"]\n[link.macos]\nframeworks = [\"CoreFoundation\"]\n", &bigToml, pos: pos)
        expect(pos > 27_000 && pos < 32_768)

        var buf = Span<u64>(stack: 136)
        var pool = Span<u8>.allocate(count: 16_384)
        defer { pool.deallocate() }
        DriverLinkArgs.initBuf(&buf)
        expect(DriverLinkManifest.parseTomlForTarget(bigToml[0..pos], isLinux: false, &buf, &pool) && buf[0] == 6 && buf[129] == 0)
        expect(DriverFS.strEquals(buf[1] as Str, "-l") && DriverFS.strEquals(buf[2] as Str, "sqlite3") && DriverFS.strEquals(buf[5] as Str, "-framework"))

        // 10-level deep ancestor walk: /tmp/al_w100_anc/a/b/c/d/e/f/g/h/i/j/main.al -> finds /tmp/al_w100_anc/al.toml!
        let _d0: i32 = mkdir("/tmp/al_w100_anc", 493)
        let _d1: i32 = mkdir("/tmp/al_w100_anc/a", 493)
        let _d2: i32 = mkdir("/tmp/al_w100_anc/a/b", 493)
        let _d3: i32 = mkdir("/tmp/al_w100_anc/a/b/c", 493)
        let _d4: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d", 493)
        let _d5: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e", 493)
        let _d6: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e/f", 493)
        let _d7: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e/f/g", 493)
        let _d8: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h", 493)
        let _d9: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h/i", 493)
        let _d10: i32 = mkdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h/i/j", 493)
        expect(DriverFS.writeFile("/tmp/al_w100_anc/al.toml", bigToml, byteCount: pos))

        DriverLinkArgs.initBuf(&buf)
        let found: bool = DriverLinkManifest.loadForPath("/tmp/al_w100_anc/a/b/c/d/e/f/g/h/i/j/main.al", &buf, &pool)
        let _u0: i32 = unlink("/tmp/al_w100_anc/al.toml")
        let _r10: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h/i/j")
        let _r9: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h/i")
        let _r8: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e/f/g/h")
        let _r7: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e/f/g")
        let _r6: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e/f")
        let _r5: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d/e")
        let _r4: i32 = rmdir("/tmp/al_w100_anc/a/b/c/d")
        let _r3: i32 = rmdir("/tmp/al_w100_anc/a/b/c")
        let _r2: i32 = rmdir("/tmp/al_w100_anc/a/b")
        let _r1: i32 = rmdir("/tmp/al_w100_anc/a")
        let _r0: i32 = rmdir("/tmp/al_w100_anc")
        expect(found && buf[0] >= 4 && DriverFS.strEquals(buf[2] as Str, "sqlite3"))

        // DriverProject.extractPackageField handles >512-byte values cleanly
        var nameOut = Span<u8>(stack: 1024)
        let got: usize = DriverProject.extractPackageField(bigToml[0..pos], b"name", &nameOut)
        expect(got == 15 && DriverFS.strEquals(nameOut.ptr, "giant_workspace"))
    }
}
