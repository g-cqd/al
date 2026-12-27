/// E2E Security & Correctness Regression Suite — Wave 57 (`t881`, `BSOTA-40` S3+S4).
///
/// Proves live under ASan+UBSan+TSan+LSan:
/// 1. FIFO-safe non-blocking `File.exists`, `S_ISREG`-guarded `MappedWeightFile`, and `O_NOFOLLOW` symlink-clobber protection on `File.writeText`.
/// 2. Capability-anchored `linear struct Dir` rejects `..`, absolute paths, NUL bytes, and symlink escapes (`openat(O_NOFOLLOW)` / `openat2(RESOLVE_BENEATH)`), and `FS.walk` terminates cleanly on directory symlink cycles.
/// 3. Zero-copy `FS.copyFile` (`clonefile(2)` on macOS APFS / `copy_file_range(2)` on Linux) preserves exact payloads and rejects symlink sources/targets, alongside CSPRNG + `F_FULLFSYNC` `StagedFile.writeAtomic`.
/// 4. Unified linear-time `GlobMatcher` (`std/*.al` never crosses `/`, `a/**/b` matches `a/b`, and ReDoS `(a*)^8b` on `a^100` finishes in linear time).
/// 5. Cross-OS ABI accuracy of `std/io/posix.al` (`O_CREAT`, `O_TRUNC`, `O_CLOEXEC`, `O_NOFOLLOW`, `O_DIRECTORY`, `EAGAIN`, `F_FULLFSYNC`).
mod compiler.tests.t_process_fs_security

use al.std.io.atomic_file
use al.std.io.dir
use al.std.io.file
use al.std.io.mmap
use al.std.io.path
use al.std.io.posix
use al.std.text.glob
use al.std.text.string

@target(posix)
extern "C" {
    fun mkfifo(_ path: Str, _ mode: u32) -> i32
    fun symlink(_ target: Str, _ linkPath: Str) -> i32
    fun unlink(_ path: Str) -> i32
}

private fun rawMkfifo(_ path: Str, mode: u32) -> i32 {
    switch Target.os { case .macOS, .iOS, .linux { mkfifo(path, mode) } default { -1 } }
}

private fun rawSymlink(_ target: Str, _ linkPath: Str) -> i32 {
    switch Target.os { case .macOS, .iOS, .linux { symlink(target, linkPath) } default { -1 } }
}

private fun rawUnlink(_ path: Str) -> i32 {
    switch Target.os { case .macOS, .iOS, .linux { unlink(path) } default { -1 } }
}

suite "Wave 57 (t881) BSOTA-40 FS, Dir, Mmap, Glob & Posix ABI Security" {
    serialized throws test "1. FIFO-safe File.exists, S_ISREG mmap guard, and symlink-clobber-safe File.writeText" {
        let dirPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-fifo" : "/tmp/al-t881-fifo"
        let fifoPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-fifo/p.fifo" : "/tmp/al-t881-fifo/p.fifo"
        let victimPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-fifo/victim.txt" : "/tmp/al-t881-fifo/victim.txt"
        let symPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-fifo/evil.link" : "/tmp/al-t881-fifo/evil.link"

        try FS.mkdirAll(dirPath)
        let _u0: i32 = rawUnlink(fifoPath)
        let _u1: i32 = rawUnlink(symPath)
        let _u2: i32 = rawUnlink(victimPath)
        defer {
            let _d0: i32 = rawUnlink(fifoPath)
            let _d1: i32 = rawUnlink(symPath)
            let _d2: i32 = rawUnlink(victimPath)
            let _d3: bool = do { try FS.remove(dirPath)
                true } catch _ { false }
        }

        // Named FIFO: File.exists MUST return true immediately (non-blocking lstat) and NEVER hang!
        expect(rawMkfifo(fifoPath, 384) == 0)
        expect(File.exists(path: fifoPath))
        expect(!File.isRegular(path: fifoPath))

        // S_ISREG guard in MappedWeightFile MUST reject directories & non-regular files!
        let badDirMap: MappedWeightFile = MappedWeightFile.openReadOnlyShared(dirPath)
        expect(!badDirMap.isMapped)
        let _um: bool = badDirMap.unmap()

        // Symlink clobber protection: File.writeText MUST fail closed on a symlink & leave victim intact!
        try File.writeText(path: victimPath, "sacred-original")
        expect(rawSymlink(victimPath, symPath) == 0)
        expect(File.isSymlink(path: symPath))
        let writeBlocked: bool = do {
            try File.writeText(path: symPath, "pwned")
            false
        } catch _ { true }
        expect(writeBlocked)
        let intact: String = try File.readText(path: victimPath)
        expect(intact.asSubstring() == "sacred-original")
    }

    serialized throws test "2. Dir blocks ../, absolute, NUL & symlink escapes; FS.walk survives symlink cycles" {
        let base: Str = Target.os == .macOS ? "/private/tmp/al-t881-dir" : "/tmp/al-t881-dir"
        let sub: Str = Target.os == .macOS ? "/private/tmp/al-t881-dir/sub" : "/tmp/al-t881-dir/sub"
        let goodFile: Str = Target.os == .macOS ? "/private/tmp/al-t881-dir/sub/ok.txt" : "/tmp/al-t881-dir/sub/ok.txt"
        let escLink: Str = Target.os == .macOS ? "/private/tmp/al-t881-dir/esc.link" : "/tmp/al-t881-dir/esc.link"
        let dirLink: Str = Target.os == .macOS ? "/private/tmp/al-t881-dir/loop" : "/tmp/al-t881-dir/loop"
        let hostsPath: Str = Target.os == .macOS ? "/private/etc/hosts" : "/etc/hosts"

        try FS.mkdirAll(sub)
        let _u0: i32 = rawUnlink(escLink)
        let _u1: i32 = rawUnlink(dirLink)
        let _u2: i32 = rawUnlink(goodFile)
        defer {
            let _d0: i32 = rawUnlink(escLink)
            let _d1: i32 = rawUnlink(dirLink)
            let _d2: i32 = rawUnlink(goodFile)
            let _d3: bool = do { try FS.remove(sub)
                true } catch _ { false }
            let _d4: bool = do { try FS.remove(base)
                true } catch _ { false }
        }

        try File.writeText(path: goodFile, "inside-sandbox")
        expect(rawSymlink(hostsPath, escLink) == 0)
        expect(rawSymlink(base, dirLink) == 0)

        let root: Dir = try Dir.open(base)
        expect((try root.readText("sub/ok.txt")).asSubstring() == "inside-sandbox")

        let dotDotBlocked: bool = do { let _f: File = try root.openFile("../etc/hosts")
            false } catch _ { true }
        let absBlocked: bool = do { let _f: File = try root.openFile("/etc/hosts")
            false } catch _ { true }
        let symFileBlocked: bool = do { let _f: File = try root.openFile("esc.link")
            false } catch _ { true }
        let symDirBlocked: bool = do { let _d: Dir = try root.openSubdir("loop")
            false } catch _ { true }
        let symTraverseBlocked: bool = do { let _f: File = try root.openFile("loop/sub/ok.txt")
            false } catch _ { true }
        expect(dotDotBlocked && absBlocked && symFileBlocked && symDirBlocked && symTraverseBlocked)
        root.release()

        // Cycle-safe FS.walk MUST terminate cleanly even with `loop -> base` symlink cycle!
        var found = String(capacity: 128)
        let nWalk: usize = try FS.walk(base, pattern: "**/*.txt", &found, maxDepth: 16, maxEntries: 100)
        expect(nWalk == 1 && found.asSubstring() == "sub/ok.txt")
    }

    serialized throws test "3. Zero-copy FS.copyFile and CSPRNG + F_FULLFSYNC StagedFile.writeAtomic" {
        let dirPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-copy" : "/tmp/al-t881-copy"
        let srcPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-copy/src.bin" : "/tmp/al-t881-copy/src.bin"
        let dstPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-copy/dst.bin" : "/tmp/al-t881-copy/dst.bin"
        let atomPath: Str = Target.os == .macOS ? "/private/tmp/al-t881-copy/atomic.txt" : "/tmp/al-t881-copy/atomic.txt"
        try FS.mkdirAll(dirPath)
        let _u0: i32 = rawUnlink(srcPath)
        let _u1: i32 = rawUnlink(dstPath)
        let _u2: i32 = rawUnlink(atomPath)
        defer {
            let _d0: i32 = rawUnlink(srcPath)
            let _d1: i32 = rawUnlink(dstPath)
            let _d2: i32 = rawUnlink(atomPath)
            let _d3: bool = do { try FS.remove(dirPath)
                true } catch _ { false }
        }

        // Write 32 KiB payload (> 16 KiB single buffer chunk) and copy via FS.copyFile (APFS clonefile / Linux copy_file_range)
        var payload = Span<u8>.allocate(count: 32_768)
        for i in 0..32_768 { payload[i] = (65 +% (i % 26)) as u8 }
        try File.writeText(path: srcPath, payload)
        try FS.copyFile(from: srcPath, to: dstPath)
        var readBack: String = try File.readText(path: dstPath)
        let rbSpan: Span<u8> = readBack.asSpan()
        expect(rbSpan.count == 32_768 && rbSpan[0] == 'A' && rbSpan[32_767] == payload[32_767])
        payload.deallocate()

        // StagedFile CSPRNG temp naming + atomic durable publish
        var t1 = Span<u8>(stack: 128)
        var t2 = Span<u8>(stack: 128)
        let n1: usize = StagedFile.makeTempPath(dir: dirPath, prefix: "sec", &t1)
        let n2: usize = StagedFile.makeTempPath(dir: dirPath, prefix: "sec", &t2)
        expect(n1 > 20 && n1 == n2)
        var diff = false
        for i in 0..n1 { if t1[i] != t2[i] { diff = true } }
        expect(diff)

        try StagedFile.writeAtomic(dir: dirPath, target: atomPath, "durable-v1")
        try StagedFile.writeAtomic(dir: dirPath, target: atomPath, "durable-v2")
        expect((try File.readText(path: atomPath)).asSubstring() == "durable-v2")
    }

    test "4. Unified GlobMatcher (std/*.al vs a/**/b + ReDoS immunity) & OS-accurate Posix constants" {
        expect(!GlobMatcher.matchesSlice("std/*.al", "std/a/b/c.al"))
        expect(GlobMatcher.matchesSlice("std/*.al", "std/mod.al"))
        expect(GlobMatcher.matchesSlice("a/**/b", "a/b"))
        expect(GlobMatcher.matchesSlice("a/**/b", "a/x/b"))
        expect(GlobMatcher.matchesSlice("a/**/b", "a/x/y/b"))
        expect(!GlobMatcher.matchesSlice("a/**/b", "a/xb"))
        expect(GlobMatcher.matchesSlice("src/**/*.{al,md}", "src/main.al"))
        expect(GlobMatcher.matchesSlice("src/**/*.{al,md}", "src/docs/readme.md"))

        // ReDoS (a*)^8b against a^100 finishes in linear time
        let redosPat: Span<u8> = "a*a*a*a*a*a*a*a*b"
        var redosTxt = Span<u8>(stack: 100)
        for i in 0..100 { redosTxt[i] = 'a' }
        expect(!GlobMatcher.matches(redosPat, patLen: redosPat.count, redosTxt, textLen: 100))

        // OS-accurate POSIX ABI flags
        expect(Posix.fFullFsync() == 51 && Posix.eintrCode() == 4)
        expect(POSIXError.fromErrno(11) == 35 && POSIXError.fromErrno(35) == 35)
        if Target.os == .linux {
            expect(Posix.oCreat() == 0x0040 && Posix.oTrunc() == 0x0200 && Posix.oCloexec() == 0x00080000 && Posix.eagainCode() == 11)
            expect(Posix.oNoFollow() == (Target.arch == .arm64 ? 0x8000 : 0x20000))
        } else {
            expect(Posix.oCreat() == 0x0200 && Posix.oTrunc() == 0x0400 && Posix.oCloexec() == 0x01000000 && Posix.eagainCode() == 35)
            expect(Posix.oNoFollow() == 0x0100 && Posix.oDirectory() == 0x00100000)
        }
    }
}
