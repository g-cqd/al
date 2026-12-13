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
mod al.std.io.atomic_file

use al.std.io.file

native fun fsync(_ fd: i32) -> i32
native fun rename(_ from: Str, _ to: Str) -> i32
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// A replacement in progress: the staging file is open for writing.
pub linear struct StagedFile {
    let fd: i32

    /// Creates (or truncates) `staging` to receive the new content of a file in the same directory.
    pub fun begin(staging: Str) throws(IoError) -> StagedFile {
        let fd: i32 = open(staging, File.write_create_flags(), File.default_mode())
        if fd < 0 { throw IoError.open_failed }
        StagedFile(fd: fd)
    }

    /// Appends `len` bytes of `data` to the staging file.
    pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {
        let n: i64 = write(self.fd, data, len)
        if n != (len as i64) { throw IoError.write_failed }
        n
    }

    /// Publishes the staged content: flush the file, close it, rename `staging` over `target`, flush `dir`.
    /// On failure before the rename, the staging file is removed and `target` is left as it was.
    pub fun commit(move self, staging: Str, target: Str, dir: Str) throws(IoError) {
        let synced: i32 = fsync(self.fd)
        let closed: i32 = close(self.fd)
        if synced != 0 || closed != 0 {
            let _u: i32 = unlink(staging)
            throw IoError.write_failed
        }
        if rename(staging, target) != 0 {
            let _u: i32 = unlink(staging)
            throw IoError.write_failed
        }
        let dfd: i32 = open(dir, File.read_only_flags(), 0)
        if dfd < 0 { throw IoError.open_failed }
        let dir_synced: i32 = fsync(dfd)
        let _c: i32 = close(dfd)
        if dir_synced != 0 { throw IoError.write_failed }
    }

    /// Discards the staged content; the target is untouched.
    pub fun abandon(move self, staging: Str) {
        let _c: i32 = close(self.fd)
        let _u: i32 = unlink(staging)
    }
}

suite "Atomic file replacement" {
    serialized throws test "commit publishes the new content at the target and removes the staging file" {
        let target: Str = "/tmp/al-atomic-target.txt"
        let staging: Str = "/tmp/al-atomic-target.txt.staging"
        defer { let _u: i32 = unlink(target) }
        let old: StagedFile = try StagedFile.begin(staging: staging)
        let _w0: i64 = try old.write_str("old", len: 3)
        try old.commit(staging: staging, target: target, dir: "/tmp")

        let next: StagedFile = try StagedFile.begin(staging: staging)
        let _w1: i64 = try next.write_str("replaced", len: 8)
        try next.commit(staging: staging, target: target, dir: "/tmp")

        let rf: File = try File.open_read(path: target)
        defer { rf.release() }
        var buf: Span<u8> = StackBuf.alloc(16)
        let n: i64 = try rf.read_into(mut buf, len: 16)
        let staging_gone: bool = do {
            let probe: File = try File.open_read(path: staging)
            probe.release()
            false
        } catch _ {
            true
        }
        n == 8 && buf[0] == 114 && buf[7] == 100 && staging_gone
    }

    serialized throws test "abandon leaves the target untouched" {
        let target: Str = "/tmp/al-atomic-keep.txt"
        let staging: Str = "/tmp/al-atomic-keep.txt.staging"
        defer { let _u: i32 = unlink(target) }
        let first: StagedFile = try StagedFile.begin(staging: staging)
        let _w0: i64 = try first.write_str("keep", len: 4)
        try first.commit(staging: staging, target: target, dir: "/tmp")

        let dropped: StagedFile = try StagedFile.begin(staging: staging)
        let _w1: i64 = try dropped.write_str("discarded", len: 9)
        dropped.abandon(staging: staging)

        let rf: File = try File.open_read(path: target)
        defer { rf.release() }
        var buf: Span<u8> = StackBuf.alloc(16)
        let n: i64 = try rf.read_into(mut buf, len: 16)
        n == 4 && buf[0] == 107 && buf[3] == 112
    }
}
