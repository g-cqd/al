/// Linear POSIX file handles (`File`) with typed `throws(IOError)`, production `PosixFileSystem`, and zero-disk `InMemoryFileSystem`.
proven mod al.std.io.file

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string_builder
use al.std.text.substring

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime).
target(posix)
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
target(posix)
native fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
target(posix)
native fun read(_ fd: i32, buf: inout Span<u8>, _ len: usize) -> i64
target(posix)
native fun close(_ fd: i32) -> i32
target(posix)
native fun unlink(_ path: Str) -> i32

/// Typed error enum for POSIX & in-memory file system operations.
pub enum IOError: Error, Sendable {
    case openFailed
    case writeFailed
    case readFailed
    case permissionDenied(i32)

    /// Numeric `Error` code (`1..4`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .openFailed { 1 } case .writeFailed { 2 }
            case .readFailed { 3 } case .permissionDenied(_) { 4 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .openFailed { "file open failed" } case .writeFailed { "file write failed" }
            case .readFailed { "file read failed" } case .permissionDenied(_) { "permission denied" }
        }
    }
}

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production
/// and injects `InMemoryFileSystem` (zero-disk + fault injection) in tests.
pub protocol FileSystem {
    static var isInMemory: bool { get }
    static fun defaultMode() -> u32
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
    pub var rawFileDescriptor: i32 spec { ensures result == self.fd } { self.fd }

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).
    pub static fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        420
    }

    /// Combined OS `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).
    pub static fun writeCreateFlags() -> i32
    spec { ensures result != 0 } {
        if Target.os == .linux {
            0x0001 | 0x0040 | 0x0200 | 0x00080000
        } else {
            0x0001 | 0x0200 | 0x0400 | 0x01000000
        }
    }

    /// Combined OS `open(2)` flags for safe exclusive non-symlink creation
    /// (`O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`).
    pub static fun writeExclusiveNoFollowFlags() -> i32
    spec { ensures result != 0 } {
        if Target.os == .linux {
            let noFollow: i32 = Target.arch == .arm64 ? 0x00008000 : 0x00020000
            0x0001 | 0x0040 | 0x0080 | noFollow | 0x00080000
        } else {
            0x0001 | 0x0200 | 0x0800 | 0x0100 | 0x01000000
        }
    }

    /// Combined OS `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).
    pub static fun readOnlyFlags() -> i32
    spec { ensures result != 0 } {
        Target.os == .linux ? 0x00080000 : 0x01000000
    }

    private static fun rawOpen(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { open(path, flags, mode) }
        }
    }

    private static fun rawWrite(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { write(fd, buf, len) }
        }
    }

    private static fun rawRead(_ fd: i32, buf: inout Span<u8>, _ len: usize) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { read(fd, &buf, len) }
        }
    }

    private static fun rawClose(_ fd: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { close(fd) }
        }
    }

    private static fun rawUnlink(_ path: Str) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { unlink(path) }
        }
    }

    /// Opens a file for atomic write/create, throwing `IOError.open_failed` on error.
    pub static fun createWrite(path: Str) throws(IOError) -> File
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.writeCreateFlags(), File.defaultMode())
        if fd < 0 {
            throw .openFailed
        }
        File(fd: fd)
    }

    /// Opens an existing file read-only, throwing `IOError.open_failed` on error.
    pub static fun openRead(path: Str) throws(IOError) -> File
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.readOnlyFlags(), 0)
        if fd < 0 {
            throw .openFailed
        }
        File(fd: fd)
    }

    /// Writes `len` bytes from `data`, throwing `IOError.writeFailed` on out-of-bounds length or short/failed write.
    pub fun writeString(_ data: Span<u8>, len: usize) throws(IOError) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if len > data.count {
            throw .writeFailed
        }
        let n: i64 = File.rawWrite(self.fd, data, len)
        if n != (len as i64) {
            throw .writeFailed
        }
        n
    }

    /// Reads up to `len` bytes into `buf`, throwing `IOError.readFailed` on out-of-bounds length or syscall error.
    pub fun readInto(buf: inout Span<u8>, len: usize) throws(IOError) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if len > buf.count {
            throw .readFailed
        }
        let n: i64 = File.rawRead(self.fd, &buf, len)
        if n < 0 {
            throw .readFailed
        }
        n
    }

    /// Consumes this linear `File` handle and closes the POSIX file descriptor.
    pub consuming fun release()
    spec { effects io.fs } {
        let _c: i32 = File.rawClose(self.fd)
    }

    /// Python-style one-liner: writes `text` to `path` atomically (`O_CREAT|O_TRUNC`), throwing `IOError` on failure.
    pub static fun writeText(path: Str, _ text: Span<u8>) throws(IOError)
    spec { effects io.fs } {
        let wf: File = try File.createWrite(path: path)
        var sent: usize = 0
        for sent < text.count limit 1_048_576 {
            let chunk: Span<u8> = text[sent..text.count]
            let nw: i64 = File.rawWrite(wf.fd, chunk, chunk.count)
            if nw <= 0 {
                throw .writeFailed
            }
            sent = sent +% (nw as usize)
        }
    }

    /// Python-style one-liner: reads an entire file up to `maxBytes` (default `16 MiB`) into a RAII `StringBuilder`.
    pub static fun readText(path: Str, maxBytes: usize = 16_777_216) throws(IOError) -> StringBuilder
    spec { effects io.fs } {
        let rf: File = try File.openRead(path: path)
        var out = StringBuilder(capacity: 256)
        var scratch = Span<u8>(stack: 4096)
        for _ in 0..4096 {
            let n: i64 = File.rawRead(rf.fd, &scratch, scratch.count)
            if n < 0 {
                throw .readFailed
            }
            if n == 0 {
                break
            }
            let got = n as usize
            if out.count +% got > maxBytes {
                throw .readFailed
            }
            out.append(scratch[0..got])
        }
        out
    }

    /// Returns `true` iff `path` can be opened for reading.
    pub static fun exists(path: Str) -> bool
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.readOnlyFlags(), 0)
        if fd < 0 {
            return false
        }
        let _c: i32 = File.rawClose(fd)
        true
    }
}

/// Live Darwin / POSIX [[FileSystem]] backed directly by `open`/`write`/`read`/`close`/`unlink`.
pub struct PosixFileSystem: FileSystem, Sendable {
    /// Returns `false` because [[PosixFileSystem]] writes directly to the host OS filesystem.
    pub static var isInMemory: bool
    spec { ensures result == false } { false }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub static fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        File.defaultMode()
    }
}

/// Zero-disk deterministic [[FileSystem]] test double with call counters and typed [[IOError]] fault injection.
pub struct InMemoryFileSystem: FileSystem {
    var openCount: u32
    var bytesWritten: usize
    var injectedErrno: i32

    /// Returns `true` because [[InMemoryFileSystem]] never touches host disk storage.
    pub static var isInMemory: bool
    spec { ensures result == true } { true }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub static fun defaultMode() -> u32
    spec {
        ensures result == 420
    } {
        File.defaultMode()
    }

    /// Creates a clean zero-disk [[InMemoryFileSystem]] test double.
    ///
    /// @returns Empty test double with zero writes and no injected fault.
    pub init()
    spec {
        ensures result.openCount == 0
        ensures result.bytesWritten == 0
        ensures result.injectedErrno == 0
    } {
        InMemoryFileSystem(openCount: 0, bytesWritten: 0, injectedErrno: 0)
    }

    /// Arms a one-shot POSIX `errno` fault thrown by the next [[InMemoryFileSystem.recordWrite]].
    ///
    /// ```al
    /// var fs: InMemoryFileSystem = InMemoryFileSystem()
    /// fs.injectFailure(errnoCode: 13)
    /// let code: i32 = do {
    ///     try fs.recordWrite(16)
    ///     0
    /// } catch err {
    ///     switch err {
    ///         case .permissionDenied(c) { c }
    ///         default { -1 }
    ///     }
    /// }
    /// code == 13 && InMemoryFileSystem.isInMemory
    /// ```
    ///
    /// @param errnoCode POSIX `errno` integer to surface via [[IOError.permissionDenied]].
    pub mutating fun injectFailure(errnoCode: i32) {
        self.injectedErrno = errnoCode
    }

    /// Records a simulated write of `count` bytes, or throws `IOError.permission_denied` if armed.
    ///
    /// @param count Simulated number of bytes written.
    /// @throws IOError `permission_denied(errno_code)` when a fault was injected.
    pub mutating fun recordWrite(count: usize) throws(IOError)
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

suite "FileSystem Protocol (Linear File + Typed throws(IOError) & InMemoryFileSystem)" {
    throws test "InMemoryFileSystem records writes and throws deterministic typed IOError without touching disk" {
        var fs = InMemoryFileSystem()
        try fs.recordWrite(64)
        fs.injectFailure(errnoCode: 13) // EACCES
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
        expect(!PosixFileSystem.isInMemory)
        expect(InMemoryFileSystem.isInMemory)
        expect(fs.openCount == 2)
        expect(fs.bytesWritten == 80)
        expect(caughtErrno == 13)
    }

    serialized throws test "Linear File writes & reads a real file via throws(IOError) with automatic release" {
        let path: Str = "/tmp/al-posix-io-test.txt"
        defer {
            let _u: i32 = File.rawUnlink(path)
        }

        let wf: File = try File.createWrite(path: path)
        let wfFileDescriptor: i32 = wf.rawFileDescriptor
        let wrote: i64 = try wf.writeString("al-file-posix", len: 13)

        let rf: File = try File.openRead(path: path)
        var buf = Span<u8>(stack: 32)
        let nread: i64 = try rf.readInto(&buf, len: 13)

        let missingCaught: bool = do {
            let _bad: File = try File.openRead(path: "/nonexistent/al-path-should-fail")
            false
        } catch err {
            switch err {
                case .openFailed { true }
                default { false }
            }
        }

        expect(wfFileDescriptor >= 0)
        expect(wrote == 13)
        expect(nread == 13)
        expect(buf[0] == 'a')
        expect(buf[1] == 'l')
        expect(buf[12] == 'x')
        expect(missingCaught)
    }

    serialized throws test "File.writeText, File.readText & File.exists provide Python-like scripting ergonomics" {
        let path: Str = "/tmp/al-file-text-ergo.txt"
        defer {
            let _u: i32 = File.rawUnlink(path)
        }
        let _rm0: i32 = File.rawUnlink(path)
        expect(!File.exists(path: path))
        try File.writeText(path: path, "hello scripting\nline 2\n")
        expect(File.exists(path: path))
        let content: StringBuilder = try File.readText(path: path)
        expect(content.asSubstring() == "hello scripting\nline 2\n")
    }
}
