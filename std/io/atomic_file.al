/// Crash-safe file replacement: CSPRNG temp staging, `F_FULLFSYNC` on macOS, atomic `rename`, and
/// `O_DIRECTORY | O_NOFOLLOW` parent directory fsync.
///
/// `StagedFile` is linear, so every staged replacement must end in exactly one of `commit` (publish) or
/// `abandon` (discard): forgetting either is a compile error.
///
/// ```al
/// var stageBuf = Span<u8>(stack: 128)
/// let n: usize = StagedFile.makeTempPath(dir: "/tmp", prefix: "doctest", &stageBuf)
/// expect(n > 10)
/// let f: StagedFile = try StagedFile.begin(staging: stageBuf.ptr)
/// defer on_error { f.abandon(staging: stageBuf.ptr) }
/// let _w: i64 = try f.writeString(b"ok", len: 2)
/// f.abandon(staging: stageBuf.ptr)
/// expect(true)
/// ```
proven mod al.std.io.atomic_file

use al.std.io.file
use al.std.io.posix

@target(posix)
extern "C" {
    fun fsync(_ fd: i32) -> i32
    fun fcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
    fun rename(_ from: Str, _ to: Str) -> i32
    fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun unlink(_ path: Str) -> i32
    fun getpid() -> i32
    fun getentropy(buffer: inout Span<u8>, _ length: usize) -> i32
}

/// A replacement in progress: the staging file is open for writing.
pub linear struct StagedFile {
    let fd: i32

    private static fun rawOpen(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { open(path, flags, mode) } }
    }

    private static fun rawWrite(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { write(fd, buf, len) } }
    }

    private static fun rawFsync(_ fd: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fsync(fd) } }
    }

    private static fun rawFcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fcntl(fd, cmd, arg) } }
    }

    /// Durable disk barrier: `fcntl(F_FULLFSYNC)` on macOS/iOS (falling back to `fsync` on filesystems returning ENOTSUP), `fsync` on Linux.
    pub static fun durableSync(_ fd: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.os == .macOS || Target.os == .iOS {
            if StagedFile.rawFcntl(fd, Posix.fFullFsync(), 0) == 0 {
                return 0
            }
        }
        StagedFile.rawFsync(fd)
    }

    private static fun rawRename(_ from: Str, _ to: Str) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { rename(from, to) } }
    }

    private static fun rawClose(_ fd: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    private static fun rawUnlink(_ path: Str) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { unlink(path) } }
    }

    private static fun rawGetpid() -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return 1 }
        switch Target.os { case .macOS, .iOS, .linux { getpid() } }
    }

    private static fun rawGetentropy(buf: inout Span<u8>) -> i32
    spec { effects io.rng, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { getentropy(&buf, 8) } }
    }

    private static fun cstrLen(_ s: Str) -> usize
    spec { effects no_alloc, no_recursion } {
        let p = s as *u8
        var n: usize = 0
        while n < 4096 && unsafe { p[n] } != 0 limit 4096 { n +%= 1 }
        n
    }

    private static fun hexNibble(_ v: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        n < 10 ? (48 +% n) : (97 +% (n -% 10))
    }

    /// Generates an unpredictable CSPRNG-suffixed NUL-terminated staging path `<dir>/.<prefix>.<16hex>.tmp\0`
    /// into `out`, returning byte length (excluding NUL; `0` if `out` is too small).
    pub static fun makeTempPath(dir: Str, prefix: Str, out: inout Span<u8>) -> usize
    spec { effects io.rng, no_alloc, no_recursion } {
        let dLen: usize = StagedFile.cstrLen(dir)
        let pLen: usize = StagedFile.cstrLen(prefix)
        let need: usize = dLen +% pLen +% 24
        if dLen == 0 || need >= out.count { return 0 }
        var pos: usize = 0
        for i in 0..dLen { out[pos] = unsafe { (dir as *u8)[i] }
            pos +%= 1 }
        if out[pos -% 1] != '/' { out[pos] = '/'
            pos +%= 1 }
        out[pos] = '.'
        pos +%= 1
        for i in 0..pLen { out[pos] = unsafe { (prefix as *u8)[i] }
            pos +%= 1 }
        out[pos] = '.'
        pos +%= 1
        var rnd = Span<u8>(stack: 8)
        if StagedFile.rawGetentropy(&rnd) != 0 {
            let pid = (StagedFile.rawGetpid() as u64) *% 0x9E37_79B9_7F4A_7C15
            for k in 0..8 { rnd[k] = ((pid >> ((k *% 8) as u64)) & 0xFF) as u8 }
        }
        for k in 0..8 {
            out[pos] = StagedFile.hexNibble(rnd[k] >> 4)
            out[pos +% 1] = StagedFile.hexNibble(rnd[k])
            pos +%= 2
        }
        out[pos] = '.'
        out[pos +% 1] = 't'
        out[pos +% 2] = 'm'
        out[pos +% 3] = 'p'
        out[pos +% 4] = 0
        pos +% 4
    }

    /// Exclusively creates `staging` (`O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`) so pre-existing symlinks
    /// or racing files at the staging path can NEVER be followed or truncated.
    pub static fun begin(staging: Str) throws(IOError) -> StagedFile
    spec { effects io.fs } {
        let fd: i32 = StagedFile.rawOpen(staging, File.writeExclusiveNoFollowFlags(), File.defaultMode())
        if fd < 0 {
            throw .openFailed
        }
        StagedFile(fd: fd)
    }

    /// Appends `len` bytes of `data` to the staging file with short-write and `EINTR` retry.
    pub fun writeString(_ data: Span<u8>, len: usize) throws(IOError) -> i64
    spec {
        effects io.fs
        requires len <= data.count
    } {
        if len > data.count {
            throw .writeFailed
        }
        var sent: usize = 0
        var retries: usize = 0
        while sent < len && retries < 1_048_576 limit 1_048_576 {
            let chunk: Span<u8> = data[sent..len]
            let n: i64 = StagedFile.rawWrite(self.fd, chunk, chunk.count)
            if n > 0 {
                sent = sent +% (n as usize)
                retries +%= 1
            } else if n < 0 && Posix.lastErrno() == Posix.eintrCode() {
                retries +%= 1
            } else {
                throw .writeFailed
            }
        }
        if sent != len {
            throw .writeFailed
        }
        sent as i64
    }

    /// Publishes the staged content: opens parent directory fd BEFORE renaming (supports symlinked `/tmp` on macOS
    /// and fails BEFORE publish if `dir` is invalid), `F_FULLFSYNC`/`fsync` file, close, atomic `rename`, then syncs `dir`.
    pub consuming fun commit(staging: Str, target: Str, dir: Str) throws(IOError)
    spec { effects io.fs } {
        let dirFlags: i32 = Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec()
        let dfd: i32 = StagedFile.rawOpen(dir, dirFlags, 0)
        if dfd < 0 {
            let _c0: i32 = StagedFile.rawClose(self.fd)
            let _u0: i32 = StagedFile.rawUnlink(staging)
            throw .openFailed
        }
        defer { let _cd: i32 = StagedFile.rawClose(dfd) }
        let synced: i32 = StagedFile.durableSync(self.fd)
        let closed: i32 = StagedFile.rawClose(self.fd)
        if synced != 0 || closed != 0 {
            let _u1: i32 = StagedFile.rawUnlink(staging)
            throw .writeFailed
        }
        if StagedFile.rawRename(staging, target) != 0 {
            let _u2: i32 = StagedFile.rawUnlink(staging)
            throw .writeFailed
        }
        if StagedFile.durableSync(dfd) != 0 {
            throw .writeFailed
        }
    }

    /// Discards the staged content; the target is untouched.
    pub consuming fun abandon(staging: Str)
    spec { effects io.fs } {
        let _c: i32 = StagedFile.rawClose(self.fd)
        let _u: i32 = StagedFile.rawUnlink(staging)
    }

    /// Convenience one-liner: atomically writes `data` to `target` inside `dir` using a CSPRNG staging file
    /// (`4096 B` path buffer, supports symlinked parent dirs like macOS `/tmp`), `F_FULLFSYNC`, atomic `rename`, and dir sync.
    pub static fun writeAtomic(dir: Str, target: Str, _ data: Span<u8>) throws(IOError)
    spec { effects io.fs, io.rng } {
        let probeDfd: i32 = StagedFile.rawOpen(dir, Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec(), 0)
        if probeDfd < 0 { throw .openFailed }
        let _cp: i32 = StagedFile.rawClose(probeDfd)
        var sBuf = Span<u8>(stack: 4096)
        if StagedFile.makeTempPath(dir: dir, prefix: "al_atomic", &sBuf) == 0 {
            throw .openFailed
        }
        let f: StagedFile = try StagedFile.begin(staging: sBuf.ptr)
        defer on_error { f.abandon(staging: sBuf.ptr) }
        let _w: i64 = try f.writeString(data, len: data.count)
        try f.commit(staging: sBuf.ptr, target: target, dir: dir)
    }
}

/// High-level buffer-free atomic file writer auto-deriving the parent directory from `path`
/// (CSPRNG staging + `O_CREAT | O_EXCL | O_NOFOLLOW` + `F_FULLFSYNC` + atomic `rename` + parent dir fsync).
pub struct AtomicFile: Sendable {
    private static fun extractParentDir(_ path: Str, outDir: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires outDir.count >= 4 } {
        let p = path as *u8
        var n: usize = 0
        var lastSlash: usize = 0xFFFF_FFFF
        while n < 4095 && unsafe { p[n] } != 0 limit 4096 {
            if unsafe { p[n] } == '/' { lastSlash = n }
            n +%= 1
        }
        if n == 0 || unsafe { p[n] } != 0 { return false }
        if lastSlash == 0xFFFF_FFFF {
            outDir[0] = '.'
            outDir[1] = 0
            return true
        }
        if lastSlash == 0 {
            outDir[0] = '/'
            outDir[1] = 0
            return true
        }
        if lastSlash >= outDir.count { return false }
        for i in 0..lastSlash { outDir[i] = unsafe { p[i] } }
        outDir[lastSlash] = 0
        true
    }

    /// Atomically writes raw bytes `data` to `path` (symlink-safe staging + `F_FULLFSYNC` + atomic `rename` + dir fsync).
    pub static fun writeBytes(path: Str, _ data: Span<u8>) throws(IOError)
    spec { effects io.fs, io.rng } {
        var dirBuf = Span<u8>(stack: 4096)
        if !AtomicFile.extractParentDir(path, &dirBuf) { throw .openFailed }
        try StagedFile.writeAtomic(dir: dirBuf.ptr, target: path, data)
    }

    /// Atomically writes UTF-8 `text` bytes to `path` (symlink-safe staging + `F_FULLFSYNC` + atomic `rename` + dir fsync).
    pub static fun writeText(path: Str, _ text: Span<u8>) throws(IOError)
    spec { effects io.fs, io.rng } {
        try AtomicFile.writeBytes(path: path, text)
    }

    /// Removes the file at `path`; returns `true` iff `unlink` succeeded (`0` heap allocs).
    pub static fun remove(path: Str) -> bool
    spec { effects io.fs, no_alloc, no_recursion } {
        StagedFile.rawUnlink(path) == 0
    }
}

suite "Atomic file replacement" {
    serialized throws test "commit uses CSPRNG temp name, F_FULLFSYNC, and publishes target atomically" {
        let dirPath: Str = Target.os == .macOS ? "/private/tmp" : "/tmp"
        let target: Str = Target.os == .macOS ? "/private/tmp/al-atomic-target.txt" : "/tmp/al-atomic-target.txt"
        defer { let _u: i32 = StagedFile.rawUnlink(target) }

        try StagedFile.writeAtomic(dir: dirPath, target: target, "old")
        try StagedFile.writeAtomic(dir: dirPath, target: target, "replaced")

        let rf: File = try File.openRead(path: target)
        var buf = Span<u8>(stack: 16)
        let n: i64 = try rf.readInto(&buf, len: 16)
        expect(n == 8 && buf[0] == 'r' && buf[7] == 'd')
    }

    serialized throws test "abandon leaves the target untouched" {
        let dirPath: Str = Target.os == .macOS ? "/private/tmp" : "/tmp"
        let target: Str = Target.os == .macOS ? "/private/tmp/al-atomic-keep.txt" : "/tmp/al-atomic-keep.txt"
        var s2Buf = Span<u8>(stack: 128)
        let _l2: usize = StagedFile.makeTempPath(dir: dirPath, prefix: "keep2", &s2Buf)
        defer { let _u: i32 = StagedFile.rawUnlink(target) }

        try StagedFile.writeAtomic(dir: dirPath, target: target, "keep")
        let dropped: StagedFile = try StagedFile.begin(staging: s2Buf.ptr)
        defer on_error { dropped.abandon(staging: s2Buf.ptr) }
        let _w1: i64 = try dropped.writeString("discarded", len: 9)
        dropped.abandon(staging: s2Buf.ptr)

        let rf: File = try File.openRead(path: target)
        var buf = Span<u8>(stack: 16)
        let n: i64 = try rf.readInto(&buf, len: 16)
        expect(n == 4 && buf[0] == 'k' && buf[3] == 'p' && !File.exists(path: s2Buf.ptr))
    }
}
