/// Crash-safe file replacement: write a staging file, flush it, rename it over the target, flush the directory.
///
/// `StagedFile` is linear, so every staged replacement must end in exactly one of `commit` (publish) or
/// `abandon` (discard): forgetting either is a compile error. `commit` performs the durable sequence in
/// order, so a crash at any point leaves either the old or the new content at the target, never a mix.
/// The staging file must be in the same directory as the target (rename is only atomic within one file
/// system), and `commit` / `abandon` must be given the same paths as `begin` (struct fields cannot hold
/// `Str` yet, so the handle keeps only the descriptor).
///
/// On macOS, `fsync` hands data to the drive but does not force the drive's own cache; full flushing
/// needs `fcntl(F_FULLFSYNC)`, which is variadic and not callable through `native fun` yet.
///
/// ```al
/// let stage: Str = "/tmp/al-atomic-doctest.tmp"
/// let f: StagedFile = try StagedFile.begin(staging: stage)
/// defer on_error { f.abandon(staging: stage) }
/// let _w: i64 = try f.writeString(b"ok", len: 2)
/// f.abandon(staging: stage)
/// expect(true)
/// ```
proven mod al.std.io.atomic_file

use al.std.io.file

native fun fsync(_ fd: i32) -> i32
native fun rename(_ from: Str, _ to: Str) -> i32
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// A replacement in progress: the staging file is open for writing.
pub linear struct StagedFile {
    let fd: i32

    /// Exclusively creates `staging` (`O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`) so pre-existing symlinks
    /// or racing files at the staging path can NEVER be followed or truncated.
    pub static fun begin(staging: Str) throws(IOError) -> StagedFile
    spec { effects io.fs } {
        let fd: i32 = open(staging, File.writeExclusiveNoFollowFlags(), File.defaultMode())
        if fd < 0 {
            throw .openFailed
        }
        StagedFile(fd: fd)
    }

    /// Appends `len` bytes of `data` to the staging file (bounds-checked against `data.count`).
    pub fun writeString(_ data: Span<u8>, len: usize) throws(IOError) -> i64
    spec {
        effects io.fs
        requires len <= data.count
    } {
        if len > data.count {
            throw .writeFailed
        }
        let n: i64 = write(self.fd, data, len)
        if n != (len as i64) {
            throw .writeFailed
        }
        n
    }

    /// Publishes the staged content: flush the file, close it, rename `staging` over `target`, flush `dir`.
    /// On failure before the rename, the staging file is removed and `target` is left as it was.
    pub consuming fun commit(staging: Str, target: Str, dir: Str) throws(IOError)
    spec { effects io.fs } {
        let synced: i32 = fsync(self.fd)
        let closed: i32 = close(self.fd)
        if synced != 0 || closed != 0 {
            let _u: i32 = unlink(staging)
            throw .writeFailed
        }
        if rename(staging, target) != 0 {
            let _u: i32 = unlink(staging)
            throw .writeFailed
        }
        let dfd: i32 = open(dir, File.readOnlyFlags(), 0)
        if dfd < 0 {
            throw .openFailed
        }
        let directorySynced: i32 = fsync(dfd)
        let _c: i32 = close(dfd)
        if directorySynced != 0 {
            throw .writeFailed
        }
    }

    /// Discards the staged content; the target is untouched.
    pub consuming fun abandon(staging: Str)
    spec { effects io.fs } {
        let _c: i32 = close(self.fd)
        let _u: i32 = unlink(staging)
    }
}

suite "Atomic file replacement" {
    serialized throws test "commit publishes the new content at the target and removes the staging file" {
        let target: Str = "/tmp/al-atomic-target.txt"
        let staging: Str = "/tmp/al-atomic-target.txt.staging"
        defer {
            let _u: i32 = unlink(target)
        }
        let _u0: i32 = unlink(staging)
        let old: StagedFile = try StagedFile.begin(staging: staging)
        defer on_error {
            old.abandon(staging: staging)
        }
        let _w0: i64 = try old.writeString("old", len: 3)
        try old.commit(staging: staging, target: target, dir: "/tmp")

        let next: StagedFile = try StagedFile.begin(staging: staging)
        defer on_error {
            next.abandon(staging: staging)
        }
        let _w1: i64 = try next.writeString("replaced", len: 8)
        try next.commit(staging: staging, target: target, dir: "/tmp")

        let rf: File = try File.openRead(path: target)
        var buf = Span<u8>(stack: 16)
        let n: i64 = try rf.readInto(&buf, len: 16)
        let stagingRemoved: bool = do {
            let _probe: File = try File.openRead(path: staging)
            false
        } catch _ {
            true
        }
        expect(n == 8)
        expect(buf[0] == 'r')
        expect(buf[7] == 'd')
        expect(stagingRemoved)
    }

    serialized throws test "abandon leaves the target untouched" {
        let target: Str = "/tmp/al-atomic-keep.txt"
        let staging: Str = "/tmp/al-atomic-keep.txt.staging"
        defer {
            let _u: i32 = unlink(target)
        }
        let _u0: i32 = unlink(staging)
        let first: StagedFile = try StagedFile.begin(staging: staging)
        defer on_error {
            first.abandon(staging: staging)
        }
        let _w0: i64 = try first.writeString("keep", len: 4)
        try first.commit(staging: staging, target: target, dir: "/tmp")

        let dropped: StagedFile = try StagedFile.begin(staging: staging)
        defer on_error {
            dropped.abandon(staging: staging)
        }
        let _w1: i64 = try dropped.writeString("discarded", len: 9)
        dropped.abandon(staging: staging)

        let rf: File = try File.openRead(path: target)
        var buf = Span<u8>(stack: 16)
        let n: i64 = try rf.readInto(&buf, len: 16)
        expect(n == 4)
        expect(buf[0] == 'k')
        expect(buf[3] == 'p')
    }
}
