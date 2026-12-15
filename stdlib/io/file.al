/// Linear POSIX file handles (`File`) with typed `throws(IoError)`, production `PosixFileSystem`, and zero-disk `InMemoryFileSystem`.
mod al.std.io.file

use al.std.core.ops

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Typed error enum for POSIX & in-memory file system operations.
pub enum IoError {
    case openFailed
    case writeFailed
    case readFailed
    case permissionDenied(i32)
}

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production
/// and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.
pub protocol FileSystem {
    fun isInMemory() -> bool
    fun defaultMode() -> u32
    spec {
        ensures result == 420
    }
}

/// Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).
pub linear struct File: Releasable {
    let fd: i32

    /// Returns the underlying open POSIX file descriptor integer.
    ///
    /// @returns Host OS file descriptor (`>= 0`).
    pub fun rawFileDescriptor(self) -> i32
    spec { ensures result == self.fd } { self.fd }

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).
    pub fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        420
    }

    /// Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).
    pub fun writeCreateFlags() -> i32
    spec { ensures result == (0x0001 | 0x0200 | 0x0400 | 0x01000000) } {
        0x0001 | 0x0200 | 0x0400 | 0x01000000
    }

    /// Combined Darwin `open(2)` flags for safe exclusive non-symlink creation
    /// (`O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`).
    pub fun writeExclusiveNoFollowFlags() -> i32
    spec { ensures result == (0x0001 | 0x0200 | 0x0800 | 0x0100 | 0x01000000) } {
        0x0001 | 0x0200 | 0x0800 | 0x0100 | 0x01000000
    }

    /// Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).
    pub fun readOnlyFlags() -> i32
    spec { ensures result == 0x01000000 } {
        0x0000 | 0x01000000
    }

    /// Opens a file for atomic write/create, throwing `IoError.open_failed` on error.
    pub fun createWrite(path: Str) throws(IoError) -> File {
        let fd: i32 = open(path, File.writeCreateFlags(), File.defaultMode())
        if fd < 0 { throw .openFailed }
        File(fd: fd)
    }

    /// Opens an existing file read-only, throwing `IoError.open_failed` on error.
    pub fun openRead(path: Str) throws(IoError) -> File {
        let fd: i32 = open(path, File.readOnlyFlags(), 0)
        if fd < 0 { throw .openFailed }
        File(fd: fd)
    }

    /// Writes `len` bytes from `data`, throwing `IoError.writeFailed` on out-of-bounds length or short/failed write.
    pub fun writeString(self, _ data: Span<u8>, len: usize) throws(IoError) -> i64
    spec { requires len <= data.count } {
        if len > data.count { throw .writeFailed }
        let n: i64 = write(self.fd, data, len)
        if n != (len as i64) { throw .writeFailed }
        n
    }

    /// Reads up to `len` bytes into `buf`, throwing `IoError.readFailed` on out-of-bounds length or syscall error.
    pub fun readInto(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64
    spec { requires len <= buf.count } {
        if len > buf.count { throw .readFailed }
        let n: i64 = read(self.fd, mut buf, len)
        if n < 0 { throw .readFailed }
        n
    }

    /// Consumes this linear `File` handle and closes the POSIX file descriptor.
    pub fun release(move self) {
        let _c: i32 = close(self.fd)
    }
}

/// Live Darwin / POSIX [[FileSystem]] backed directly by `open`/`write`/`read`/`close`/`unlink`.
pub struct PosixFileSystem: FileSystem {
    /// Returns `false` because [[PosixFileSystem]] writes directly to the host OS filesystem.
    pub fun isInMemory() -> bool
    spec { ensures result == false } { false }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        File.defaultMode()
    }
}

/// Zero-disk deterministic [[FileSystem]] test double with call counters and typed [[IoError]] fault injection.
pub struct InMemoryFileSystem: FileSystem {
    var openCount: u32
    var bytesWritten: usize
    var injectedErrno: i32

    /// Returns `true` because [[InMemoryFileSystem]] never touches host disk storage.
    pub fun isInMemory() -> bool
    spec { ensures result == true } { true }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        File.defaultMode()
    }

    /// Creates a clean zero-disk [[InMemoryFileSystem]] test double.
    ///
    /// @returns Empty test double with zero writes and no injected fault.
    pub fun create() -> InMemoryFileSystem
    spec {
        ensures result.openCount == 0
        ensures result.bytesWritten == 0
        ensures result.injectedErrno == 0
    } {
        InMemoryFileSystem(openCount: 0, bytesWritten: 0, injectedErrno: 0)
    }

    /// Arms a one-shot POSIX `errno` fault thrown by the next [[InMemoryFileSystem.record_write]].
    ///
    /// @param errno_code POSIX `errno` integer to surface via `IoError.permission_denied`.
    pub fun injectFailure(mut self, errnoCode: i32) {
        self.injectedErrno = errnoCode
    }

    /// Records a simulated write of `count` bytes, or throws `IoError.permission_denied` if armed.
    ///
    /// @param count Simulated number of bytes written.
    /// @throws IoError `permission_denied(errno_code)` when a fault was injected.
    pub fun recordWrite(mut self, count: usize) throws(IoError)
    spec {
        requires self.openCount < 0xFFFFFFFF
        requires self.bytesWritten <= 1_000_000_000 && count <= 1_000_000_000
    } {
        if self.injectedErrno != 0 {
            let err: i32 = self.injectedErrno
            self.injectedErrno = 0
            throw .permissionDenied(err)
        }
        self.openCount += 1
        self.bytesWritten += count
    }
}

suite "FileSystem Protocol (Linear File + Typed throws(IoError) & InMemoryFileSystem)" {
    throws test "InMemoryFileSystem records writes and throws deterministic typed IoError without touching disk" {
        var fs: InMemoryFileSystem = InMemoryFileSystem.create()
        try fs.recordWrite(64)
        fs.injectFailure(errnoCode: 13)  // EACCES
        let caughtErrno: i32 = do {
            try fs.recordWrite(32)
            0
        } catch err {
            switch err {
                case .permissionDenied(code) { code }
                default { -1 }
            }
        }
        try fs.recordWrite(16)
        !PosixFileSystem.isInMemory() && InMemoryFileSystem.isInMemory()
            && fs.openCount == 2 && fs.bytesWritten == 80 && caughtErrno == 13
    }

    serialized throws test "Linear File writes & reads a real file via throws(IoError) with automatic release" {
        let path: Str = "/tmp/al-pure-posix-io-test.txt"
        defer { let _u: i32 = unlink(path) }

        let wf: File = try File.createWrite(path: path)
        let wfFileDescriptor: i32 = wf.rawFileDescriptor()
        let wrote: i64 = try wf.writeString("al-pure-posix", len: 13)

        let rf: File = try File.openRead(path: path)
        var buf = Span<u8>(capacity: 32)
        let nread: i64 = try rf.readInto(mut buf, len: 13)

        let missingCaught: bool = do {
            let _bad: File = try File.openRead(path: "/nonexistent/al-path-should-fail")
            false
        } catch err {
            switch err {
                case .openFailed { true }
                default { false }
            }
        }

        wfFileDescriptor >= 0 && wrote == 13 && nread == 13 && buf[0] == 97 && buf[1] == 108 && buf[12] == 120 && missingCaught
    }
}
