/// Wave 85 (`t1072` / `BSOTA-56 W85-C`): Buffer-Free `File.writeBytes` / `File.appendText`
/// and `Dir.listNames` / `Dir.walkPaths` Ergonomics (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_file_dir_ergonomics

use al.std.collections.array
use al.std.io.dir
use al.std.io.file
use al.std.text.string
use al.std.text.substring

private fun lineCount(_ s: Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
    if s.count == 0 { return 0 }
    var n: usize = 1
    for i in 0..s.count { if s[i] == '\n' { n +%= 1 } }
    n
}

private fun containsBytes(_ haystack: Span<u8>, _ needle: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
    guard needle.count > 0, needle.count <= haystack.count else { return needle.count == 0 }
    let lim: usize = haystack.count -% needle.count +% 1
    for i in 0..lim {
        if haystack[i..(i +% needle.count)] == needle { return true }
    }
    false
}

suite "BSOTA-56 W85-C — Buffer-Free File.writeBytes/appendText & Dir.listNames/walkPaths" {
    serialized throws test "File.writeBytes -> File.readBytes & File.appendText multi-append -> File.readText (0 leaks)" {
        let binPath: Str = "/tmp/al-w85-bin-roundtrip.bin"
        let logPath: Str = "/tmp/al-w85-append-log.txt"
        defer {
            let _r0: bool = do { try FS.remove(binPath)
                true } catch _ { false }
            let _r1: bool = do { try FS.remove(logPath)
                true } catch _ { false }
        }
        let _c0: bool = do { try FS.remove(binPath)
            true } catch _ { false }
        let _c1: bool = do { try FS.remove(logPath)
            true } catch _ { false }

        // 1. Binary File.writeBytes -> File.readBytes roundtrip (including NUL & high bytes!)
        let payload: Span<u8> = [0x00, 0x7F, 0x80, 0xFE, 0xFF, 0x41, 0x4C, 0x0A]
        try File.writeBytes(path: binPath, payload)
        let got: Array<u8> = try File.readBytes(path: binPath)
        defer { got.release() }
        expect(got.count == payload.count)
        for i in 0..payload.count { expect(got.get(i) == payload[i]) }

        // 2. File.appendText creates on first call and appends cleanly without truncating
        try File.appendText(path: logPath, b"line-1\n")
        try File.appendText(path: logPath, b"line-2\n")
        try File.appendText(path: logPath, b"line-3\n")
        let fullText: String = try File.readText(path: logPath)
        defer { fullText.release() }
        expect(fullText.utf8 == b"line-1\nline-2\nline-3\n")
    }

    serialized throws test "Dir.listNames & Dir.walkPaths return owned Strings with *.al glob filtering & 0 leaks on error" {
        let base: Str = "/tmp/al-w85-dir-ergo"
        try FS.mkdirAll("/tmp/al-w85-dir-ergo/sub")
        try File.writeText(path: "/tmp/al-w85-dir-ergo/alpha.al", b"// a\n")
        try File.writeText(path: "/tmp/al-w85-dir-ergo/notes.txt", b"note\n")
        try File.writeText(path: "/tmp/al-w85-dir-ergo/sub/beta.al", b"// b\n")

        let names: String = try Dir.listNames(base)
        defer { names.release() }
        expect(lineCount(names.utf8) == 3)
        expect(containsBytes(names.utf8, b"alpha.al") && containsBytes(names.utf8, b"notes.txt") && containsBytes(names.utf8, b"sub"))

        let alFiles: String = try Dir.walkPaths(base, pattern: b"**/*.al")
        defer { alFiles.release() }
        expect(lineCount(alFiles.utf8) == 2)
        expect(containsBytes(alFiles.utf8, b"alpha.al") && containsBytes(alFiles.utf8, b"sub/beta.al"))
        expect(!containsBytes(alFiles.utf8, b"notes.txt"))

        // Error path must throw IOError cleanly with 0 leaks
        let missingList: bool = do {
            let _s: String = try Dir.listNames("/tmp/al-w85-nonexistent-dir-9999")
            false
        } catch _ { true }
        let missingWalk: bool = do {
            let _w: String = try Dir.walkPaths("/tmp/al-w85-nonexistent-dir-9999", pattern: b"*.al")
            false
        } catch _ { true }
        expect(missingList && missingWalk)

        // Clean up temp directory tree via capability-anchored Dir.removeTree
        let tmpDir: Dir = try Dir.open("/tmp")
        defer { tmpDir.release() }
        let stats: CleanStats = try tmpDir.removeTree(b"al-w85-dir-ergo")
        expect(stats.filesRemoved >= 3 && !File.exists(path: base))
    }
}
