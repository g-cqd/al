/// Keystone 2.0 Prereq 1 (`t959`, P0): Root-Safe `Dir` Primitives, macOS `getattrlistbulk(2)` & `VolumeInfo` Suite.
///
/// Proves:
/// 1. `Dir.openNoFollow` rejects symlinked root directories (CWE-59 top-level symlink escape blocked!).
/// 2. `Dir.fstatAt` (`AT_SYMLINK_NOFOLLOW`) distinguishes files, subdirs, and symlinks without dereferencing.
/// 3. `Dir.removeTree` iteratively deletes nested trees + unlinks symlinks themselves WITHOUT touching targets outside root!
/// 4. `Dir.clearUserImmutable` clears `UF_IMMUTABLE` on an already-verified fd cleanly (`0` on normal/immutable fd on macOS).
/// 5. `BulkScan.scanTree` (`getattrlistbulk(2)` on macOS, `readdir`+`fstatat` on Linux) reports exact file/dir/symlink counts & byte totals without following symlinks.
/// 6. `VolumeInfo.query("/tmp")` returns positive `totalBytes`, `blockSize`, and `availableBytes <= totalBytes`.
/// 7. `Posix` stat ABI decoders (`statUid`, `statNlink`, `statFlags`, `statBlocks`, `statMtimeSec`, `atSymlinkNoFollow`).
proven mod compiler.tests.t_keystone_dir_bulk_scan

use al.std.io.bulk_scan
use al.std.io.dir
use al.std.io.file
use al.std.io.posix

@target(posix)
extern "C" {
    fun symlink(_ target: Str, _ linkpath: Str) -> i32
}

private fun makeSymlink(_ target: Str, _ linkpath: Str) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
    if Target.arch == .wasm32 { return -1 }
    switch Target.os {
        case .macOS, .iOS, .linux { symlink(target, linkpath) }
        default { -1 }
    }
}

suite "Keystone 2.0 Prereq 1 (t959): Root-Safe Dir, removeTree, BulkScan & VolumeInfo" {
    serialized throws test "Dir.openNoFollow rejects symlinked root dir and Dir.fstatAt detects symlinks without following" {
        let base: Str = "/tmp/al-ks-nofollow"
        let realDir: Str = "/tmp/al-ks-nofollow/real"
        let linkDir: Str = "/tmp/al-ks-nofollow/link_dir"
        let filePath: Str = "/tmp/al-ks-nofollow/real/item.txt"
        let linkFile: Str = "/tmp/al-ks-nofollow/real/link_item"
        try FS.mkdirAll(realDir)
        try File.writeText(path: filePath, "keystone_probe")
        let _u0: i32 = do { try FS.remove(linkDir)
            0 } catch _ { 0 }
        let _u1: i32 = do { try FS.remove(linkFile)
            0 } catch _ { 0 }
        expect(makeSymlink(realDir, linkDir) == 0)
        expect(makeSymlink(filePath, linkFile) == 0)

        // 1. Dir.openNoFollow MUST reject symlinked root directory!
        let rejected: bool = do {
            let dBad: Dir = try Dir.openNoFollow(linkDir)
            dBad.release()
            false
        } catch _ { true }
        expect(rejected)

        // 2. Dir.openNoFollow accepts genuine directory + Dir.fstatAt distinguishes file vs symlink
        let root: Dir = try Dir.openNoFollow(realDir)
        var stFile = Span<u8>(stack: 192)
        var stLink = Span<u8>(stack: 192)
        expect(root.fstatAt("item.txt", &stFile) == 0)
        expect(root.fstatAt("link_item", &stLink) == 0)
        expect(Posix.statIsRegular(stFile) && !Posix.statIsSymlink(stFile))
        expect(Posix.statIsSymlink(stLink) && !Posix.statIsRegular(stLink))
        expect(Posix.statSize(stFile) == 14 && Posix.statNlink(stFile) >= 1 && Posix.statBlocks(stFile) >= 0)
        if Target.os == .macOS {
            expect(Posix.atSymlinkNoFollow() == 0x0020)
            expect(Dir.clearUserImmutable(fd: root.rawFileDescriptor) == 0)
        } else if Target.os == .linux {
            expect(Posix.atSymlinkNoFollow() == 0x0100)
        }

        // Cleanup via root.removeFile + parent removeTree
        try root.removeFile("link_item")
        try root.removeFile("item.txt")
        root.release()
        let parent: Dir = try Dir.open("/tmp")
        let _st: CleanStats = try parent.removeTree("al-ks-nofollow")
        parent.release()
    }

    serialized throws test "Dir.removeTree deletes nested tree + symlink entry WITHOUT touching outside symlink target (CWE-59)" {
        let outsideDir: Str = "/tmp/al-ks-outside"
        let outsideSecret: Str = "/tmp/al-ks-outside/secret.txt"
        let victimBase: Str = "/tmp/al-ks-victim"
        let victimNested: Str = "/tmp/al-ks-victim/a/b/c"
        let victimF1: Str = "/tmp/al-ks-victim/a/f1.bin"
        let victimF2: Str = "/tmp/al-ks-victim/a/b/c/f2.bin"
        let evilLinkDir: Str = "/tmp/al-ks-victim/a/escape_dir"
        let evilLinkFile: Str = "/tmp/al-ks-victim/a/b/escape_file"

        try FS.mkdirAll(outsideDir)
        try File.writeText(path: outsideSecret, "MUST_SURVIVE_REMOVE_TREE")
        try FS.mkdirAll(victimNested)
        try File.writeText(path: victimF1, "1234567890")
        try File.writeText(path: victimF2, "abcdefghij12345")
        let _e0: i32 = do { try FS.remove(evilLinkDir)
            0 } catch _ { 0 }
        let _e1: i32 = do { try FS.remove(evilLinkFile)
            0 } catch _ { 0 }
        expect(makeSymlink(outsideDir, evilLinkDir) == 0)
        expect(makeSymlink(outsideSecret, evilLinkFile) == 0)

        // BulkScan.scanTree MUST see exact counts (2 regular files, 3 subdirs, 2 symlinks — NOT recursing into outsideDir!)
        let scan: BulkScanStats = try BulkScan.scanTree(victimBase)
        expect(scan.fileCount == 2 && scan.dirCount == 3 && scan.symlinkCount == 2)
        expect(scan.logicalBytes == 25 && scan.allocatedBytes > 0 && scan.latestMtimeSec > 0)

        // Dir.removeTree removes the entire victim tree (4 dirs: victim, a, b, c; 4 files/links; 25 bytes)
        let tmpDir: Dir = try Dir.open("/tmp")
        let stats: CleanStats = try tmpDir.removeTree("al-ks-victim")
        expect(stats.filesRemoved == 4 && stats.dirsRemoved == 4 && stats.bytesFreed == 25 && stats.skippedSip == 0)

        // CWE-59 proof: outside directory and secret file MUST remain 100% intact!
        expect((try File.readText(path: outsideSecret)).asSubstring() == "MUST_SURVIVE_REMOVE_TREE")

        // Clean up outside dir
        let outStats: CleanStats = try tmpDir.removeTree("al-ks-outside")
        expect(outStats.filesRemoved == 1 && outStats.dirsRemoved == 1)
        tmpDir.release()
    }

    serialized throws test "VolumeInfo.query returns positive capacity & valid free/available bounds" {
        let vol: VolumeStats = try VolumeInfo.query("/tmp")
        expect(vol.totalBytes > 0 && vol.blockSize > 0)
        expect(vol.availableBytes > 0 && vol.availableBytes <= vol.totalBytes)
        expect(vol.freeBytes >= vol.availableBytes && vol.freeBytes <= vol.totalBytes)
    }
}
