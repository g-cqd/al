/// Linear POSIX file handles (`File`) with typed `throws(IOError)`, FIFO-safe `exists`,
/// symlink-safe `writeText`, `EINTR`-retried unbounded `readText`, and zero-disk `InMemoryFileSystem`.
proven mod al.std.io.file

use al.std.collections.array
use al.std.core.ops
use al.std.core.protocols
use al.std.io.posix
use al.std.io.stream
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Direct POSIX / Darwin `libSystem` / glibc file I/O syscalls (zero Swift runtime, gated to `@target(posix)`).
@target(posix)
extern "C" {
    fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    fun read(_ fd: i32, buf: inout Span<u8>, _ len: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun unlink(_ path: Str) -> i32
    fun lstat(_ path: Str, buf: inout Span<u8>) -> i32
    fun fstat(_ fd: i32, buf: inout Span<u8>) -> i32
}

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

/// Linear POSIX file descriptor handle — closed automatically at scope exit (`: Releasable`) or explicitly via `release()`.
pub linear struct File: Releasable, ByteReader, ByteWriter, TextOutputStream {
    let fd: i32

    /// Returns the underlying open POSIX file descriptor integer.
    pub var rawFileDescriptor: i32 spec { ensures result == self.fd } { self.fd }

    /// Constructs a linear `File` handle taking ownership of an already-open POSIX descriptor (`fd >= 0`).
    pub static fun fromRawDescriptor(_ fd: i32) throws(IOError) -> File {
        guard fd >= 0 else { throw .openFailed }
        File(fd: fd)
    }

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).
    pub static fun defaultMode() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 420 } { 420 }

    /// Combined OS `open(2)` flags for overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).
    pub static fun writeCreateFlags() -> i32
    spec { effects no_alloc, no_recursion; ensures result != 0 } {
        Posix.oWronly() | Posix.oCreat() | Posix.oTrunc() | Posix.oCloexec()
    }

    /// Combined OS `open(2)` flags for symlink-safe overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC`).
    pub static fun writeNoFollowFlags() -> i32
    spec { effects no_alloc, no_recursion; ensures result != 0 } {
        Posix.oWronly() | Posix.oCreat() | Posix.oTrunc() | Posix.oNoFollow() | Posix.oCloexec()
    }

    /// Combined OS `open(2)` flags for exclusive non-symlink creation (`O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC`).
    pub static fun writeExclusiveNoFollowFlags() -> i32
    spec { effects no_alloc, no_recursion; ensures result != 0 } {
        Posix.oWronly() | Posix.oCreat() | Posix.oExcl() | Posix.oNoFollow() | Posix.oCloexec()
    }

    /// Combined OS `open(2)` flags for symlink-safe append (`O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_CLOEXEC`).
    pub static fun appendNoFollowFlags() -> i32
    spec { effects no_alloc, no_recursion; ensures result != 0 } {
        let oAppend: i32 = Target.os == .linux ? 0x0400 : 0x0008
        Posix.oWronly() | Posix.oCreat() | oAppend | Posix.oNoFollow() | Posix.oCloexec()
    }

    /// Combined OS `open(2)` flags for read-only (`O_RDONLY | O_CLOEXEC`).
    pub static fun readOnlyFlags() -> i32
    spec { effects no_alloc, no_recursion; ensures result != 0 } {
        Posix.oRdonly() | Posix.oCloexec()
    }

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

    private static fun rawRead(_ fd: i32, buf: inout Span<u8>, _ len: usize) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { read(fd, &buf, len) } }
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

    private static fun rawLstat(_ path: Str, buf: inout Span<u8>) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { lstat(path, &buf) } }
    }

    private static fun rawFstat(_ fd: i32, buf: inout Span<u8>) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fstat(fd, &buf) } }
    }

    /// Opens a file for write/create (`O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC`), rejecting symlinks.
    pub static fun createWrite(path: Str) throws(IOError) -> File
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.writeNoFollowFlags(), File.defaultMode())
        guard fd >= 0 else { throw .openFailed }
        File(fd: fd)
    }

    /// Opens an existing file read-only (`O_RDONLY | O_CLOEXEC`), throwing `IOError.openFailed` on error.
    pub static fun openRead(path: Str) throws(IOError) -> File
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.readOnlyFlags(), 0)
        guard fd >= 0 else { throw .openFailed }
        File(fd: fd)
    }

    /// Writes `len` bytes from `data` with full short-write and `EINTR` retry loops.
    pub fun writeString(_ data: Span<u8>, len: usize) throws(IOError) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        guard len <= data.count else { throw .writeFailed }
        var sent: usize = 0
        var retries: usize = 0
        while sent < len && retries < 1_048_576 limit 1_048_576 {
            let chunk: Span<u8> = data[sent..len]
            let n: i64 = File.rawWrite(self.fd, chunk, chunk.count)
            if n > 0 {
                sent = sent +% (n as usize)
                retries +%= 1
            } else if n < 0 && Posix.lastErrno() == Posix.eintrCode() {
                retries +%= 1
            } else {
                throw .writeFailed
            }
        }
        guard sent == len else { throw .writeFailed }
        sent as i64
    }

    /// Reads up to `len` bytes into `buf`, retrying `EINTR` automatically.
    pub fun readInto(buf: inout Span<u8>, len: usize) throws(IOError) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        guard len <= buf.count else { throw .readFailed }
        for _ in 0..1024 {
            let n: i64 = File.rawRead(self.fd, &buf, len)
            if n >= 0 { return n }
            if Posix.lastErrno() != Posix.eintrCode() { throw .readFailed }
        }
        throw .readFailed
    }

    /// `ByteReader` conformance: reads up to `dst.count` bytes into `dst` with `EINTR` retry (`0` on EOF/error, `wasm32`-safe).
    pub mutating fun read(into dst: inout Span<u8>) -> usize
    spec { effects io.fs, no_alloc, no_recursion } {
        if dst.count == 0 { return 0 }
        for _ in 0..1024 {
            let n: i64 = File.rawRead(self.fd, &dst, dst.count)
            if n >= 0 { return n as usize }
            if Posix.lastErrno() != Posix.eintrCode() { return 0 }
        }
        0
    }

    /// `ByteWriter` conformance: writes `src` with `EINTR` and short-write retry, returning exact bytes written (`wasm32`-safe).
    pub mutating fun write(_ src: Span<u8>) -> usize
    spec { effects io.fs, no_alloc, no_recursion } {
        var sent: usize = 0
        var retries: usize = 0
        while sent < src.count && retries < 1_048_576 limit 1_048_576 {
            let chunk: Span<u8> = src[sent..src.count]
            let n: i64 = File.rawWrite(self.fd, chunk, chunk.count)
            if n > 0 { sent +%= (n as usize)
                retries +%= 1 }
            else if n < 0 && Posix.lastErrno() == Posix.eintrCode() { retries +%= 1 }
            else { return sent }
        }
        sent
    }

    /// `TextOutputStream` conformance: writes all UTF-8 bytes of `bytes`, returning `true` iff every byte was written.
    pub mutating fun write(text bytes: Span<u8>) -> bool
    spec { effects io.fs, no_alloc, no_recursion } {
        self.write(bytes) == bytes.count
    }

    /// Consumes this linear `File` handle and closes the POSIX file descriptor.
    pub consuming fun release()
    spec { effects io.fs } {
        let _c: i32 = File.rawClose(self.fd)
    }

    /// Writes `text` to `path` refusing symlink clobber (`O_NOFOLLOW | O_CLOEXEC`) with `EINTR` & short-write retry.
    pub static fun writeText(path: Str, _ text: Span<u8>) throws(IOError)
    spec { effects io.fs } {
        let wf: File = try File.createWrite(path: path)
        let _nw: i64 = try wf.writeString(text, len: text.count)
    }

    /// Writes binary `data` to `path` refusing symlink clobber (`O_NOFOLLOW | O_CLOEXEC`; paired with `File.readBytes`).
    pub static fun writeBytes(path: Str, _ data: Span<u8>) throws(IOError)
    spec { effects io.fs } {
        try File.writeText(path: path, data)
    }

    /// Appends `text` to `path` (`O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_CLOEXEC`, symlink-safe) with `EINTR` & short-write retry.
    pub static fun appendText(path: Str, _ text: Span<u8>) throws(IOError)
    spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, File.appendNoFollowFlags(), File.defaultMode())
        guard fd >= 0 else { throw .openFailed }
        let af: File = try File.fromRawDescriptor(fd)
        let _nw: i64 = try af.writeString(text, len: text.count)
    }

    /// Reads an entire open file up to `maxBytes` into a 1-byte-packed RAII `String` with `EINTR` retry.
    /// Pre-sizes from `fstat` (`>= 32` B minimum so `.asSubstring()` works on every file size with 1 single allocation!).
    pub static fun readAllFromFd(_ fd: i32, maxBytes: usize = 16_777_216) throws(IOError) -> String
    spec { effects io.fs } {
        var stBuf = Span<u8>(stack: 192)
        var initCap: usize = 32
        if File.rawFstat(fd, &stBuf) == 0 {
            if Posix.statIsDir(stBuf) { throw .readFailed }
            let sz: i64 = Posix.statSize(stBuf)
            if sz > 32 { initCap = (sz as usize) <= maxBytes ? (sz as usize) : maxBytes }
        }
        var out = String(capacity: initCap)
        var scratch = Span<u8>(stack: 16_384)
        var eof = false
        while !eof limit 16_777_216 {
            let n: i64 = File.rawRead(fd, &scratch, scratch.count)
            if n < 0 {
                if Posix.lastErrno() == Posix.eintrCode() { continue }
                throw .readFailed
            }
            if n == 0 {
                eof = true
            } else {
                let got = n as usize
                if got > maxBytes || out.count > maxBytes -% got { throw .readFailed }
                out.appendBytes(scratch[0..got])
            }
        }
        out
    }

    private static fun readExactLoop(_ fd: i32, _ out: inout Span<u8>) throws(IOError) -> usize
    spec { effects io.fs, no_alloc, no_recursion } {
        var total: usize = 0
        var probe = Span<u8>(stack: 1)
        for _ in 0..1_048_576 {
            if total == out.count {
                let extra: i64 = File.rawRead(fd, &probe, 1)
                if extra < 0 && Posix.lastErrno() == Posix.eintrCode() { continue }
                if extra != 0 { throw .readFailed }
                return total
            }
            var dst: Span<u8> = out[total..out.count]
            let n: i64 = File.rawRead(fd, &dst, dst.count)
            if n < 0 {
                if Posix.lastErrno() == Posix.eintrCode() { continue }
                throw .readFailed
            }
            if n == 0 { return total }
            total +%= (n as usize)
        }
        throw .readFailed
    }

    /// Reads an entire regular file into `out` with **zero heap allocations** (`effects no_alloc`).
    /// Opens with `O_NONBLOCK | O_CLOEXEC`, verifies `S_ISREG`, and throws `IOError.readFailed` if file > `out.count`.
    pub static fun readAllInto(path: Str, _ out: inout Span<u8>) throws(IOError) -> usize spec { effects io.fs, no_alloc, no_recursion } {
        let fd: i32 = File.rawOpen(path, Posix.oRdonly() | Posix.oNonblock() | Posix.oCloexec(), 0)
        if fd < 0 { throw .openFailed }
        defer { let _c: i32 = File.rawClose(fd) }
        var stBuf = Span<u8>(stack: 192)
        if File.rawFstat(fd, &stBuf) != 0 || !Posix.statIsRegular(stBuf) { throw .readFailed }
        let fileSz: i64 = Posix.statSize(stBuf)
        if fileSz > 0 && (fileSz as usize) > out.count { throw .readFailed }
        try File.readExactLoop(fd, &out)
    }

    /// Reads an entire regular file up to `maxBytes` (default `16 MiB`) into a 1-byte-packed RAII `String` (`<= 16 B` zero-alloc SSO!).
    pub static fun readText(path: Str, maxBytes: usize = 16_777_216) throws(IOError) -> String spec { effects io.fs } {
        let fd: i32 = File.rawOpen(path, Posix.oRdonly() | Posix.oNonblock() | Posix.oCloexec(), 0)
        if fd < 0 { throw .openFailed }
        defer { let _c: i32 = File.rawClose(fd) }
        var stBuf = Span<u8>(stack: 192)
        if File.rawFstat(fd, &stBuf) != 0 || !Posix.statIsRegular(stBuf) { throw .readFailed }
        try File.readAllFromFd(fd, maxBytes: maxBytes)
    }

    /// Packed 1-byte-per-byte binary file read (`8x` leaner than `Array<u8>`, `<= 16 B` zero-alloc SSO, binary/NUL-safe!).
    /// Returns a linear `String` whose `.asSpan()` has exact length `N` (NOT `8 * N`).
    pub static fun readPackedBytes(path: Str, maxBytes: usize = 16_777_216) throws(IOError) -> String spec { effects io.fs } {
        try File.readText(path: path, maxBytes: maxBytes)
    }

    /// Buffer-free binary file read into an owned `Array<u8>` (pre-sized via `fstat`).
    /// For 1-byte-per-byte packed `Span<u8>` views (`8x` less RAM) use `File.readPackedBytes` or zero-alloc `File.readAllInto`!
    pub static fun readBytes(path: Str, maxBytes: usize = 16_777_216) throws(IOError) -> Array<u8> spec { effects io.fs } {
        var packed: String = try File.readText(path: path, maxBytes: maxBytes)
        defer { packed.release() }
        let s: Span<u8> = packed.asSpan()
        var out = Array<u8>(capacity: s.count)
        for i in 0..s.count { out.append(s[i]) }
        out
    }

    /// Non-blocking existence check via `lstat(2)` — NEVER blocks on named FIFOs and works on `chmod 000` files.
    pub static fun exists(path: Str) -> bool spec { effects io.fs, no_alloc, no_recursion } {
        var stBuf = Span<u8>(stack: 192)
        File.rawLstat(path, &stBuf) == 0
    }

    /// Returns `true` iff `path` exists and is a regular file (`S_ISREG`, does not follow symlinks).
    pub static fun isRegular(path: Str) -> bool spec { effects io.fs, no_alloc, no_recursion } {
        var stBuf = Span<u8>(stack: 192)
        File.rawLstat(path, &stBuf) == 0 && Posix.statIsRegular(stBuf)
    }

    /// Returns `true` iff `path` exists and is a symbolic link (`S_ISLNK`).
    pub static fun isSymlink(path: Str) -> bool spec { effects io.fs, no_alloc, no_recursion } {
        var stBuf = Span<u8>(stack: 192)
        File.rawLstat(path, &stBuf) == 0 && Posix.statIsSymlink(stBuf)
    }
}

/// Live Darwin / POSIX [[FileSystem]] backed directly by `open`/`write`/`read`/`close`/`unlink`.
pub struct PosixFileSystem: FileSystem, Sendable {
    /// Returns `false` because [[PosixFileSystem]] writes directly to the host OS filesystem.
    pub static var isInMemory: bool spec { ensures result == false } { false }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub static fun defaultMode() -> u32 spec { ensures result == 420 } { File.defaultMode() }
}

/// Zero-disk deterministic [[FileSystem]] test double with call counters and typed [[IOError]] fault injection.
pub struct InMemoryFileSystem: FileSystem {
    var openCount: u32
    var bytesWritten: usize
    var injectedErrno: i32

    /// Returns `true` because [[InMemoryFileSystem]] never touches host disk storage.
    pub static var isInMemory: bool spec { ensures result == true } { true }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub static fun defaultMode() -> u32 spec { ensures result == 420 } { File.defaultMode() }

    /// Creates a clean zero-disk [[InMemoryFileSystem]] test double.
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
    pub mutating fun injectFailure(errnoCode: i32) {
        self.injectedErrno = errnoCode
    }

    /// Records a simulated write of `count` bytes, or throws `IOError.permissionDenied` if armed.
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
        fs.injectFailure(errnoCode: 13)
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
        expect(!PosixFileSystem.isInMemory && InMemoryFileSystem.isInMemory)
        expect(fs.openCount == 2 && fs.bytesWritten == 80 && caughtErrno == 13)
    }

    serialized throws test "Linear File writes & reads a real file via throws(IOError) with automatic release" {
        let path: Str = "/tmp/al-posix-io-test.txt"
        defer { let _u: i32 = File.rawUnlink(path) }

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

        expect(wfFileDescriptor >= 0 && wrote == 13 && nread == 13)
        expect(buf[0] == 'a' && buf[1] == 'l' && buf[12] == 'x' && missingCaught)
    }

    serialized throws test "File.writeText, File.readText & non-blocking File.exists provide hardened ergonomics" {
        let path: Str = "/tmp/al-file-text-ergo.txt"
        defer { let _u: i32 = File.rawUnlink(path) }
        let _rm0: i32 = File.rawUnlink(path)
        expect(!File.exists(path: path))
        try File.writeText(path: path, "hello scripting\nline 2\n")
        expect(File.exists(path: path) && File.isRegular(path: path) && !File.isSymlink(path: path))
        let content: String = try File.readText(path: path)
        expect(content.asSubstring() == "hello scripting\nline 2\n")
    }
}
