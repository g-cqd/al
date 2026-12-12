# io/file.al · Source · al

> Syntax-highlighted source code for al.std.io.file (io/file.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. io/file.al

SOURCE · al.std.io.file

## io/file.al

Linear POSIX file handles ([`File`](/fr/api/al-std-io-file/file)) with typed `throws(IoError)`, production [`PosixFileSystem`](/fr/api/al-std-io-file/posixfilesystem), and zero-disk [`InMemoryFileSystem`](/fr/api/al-std-io-file/inmemoryfilesystem).

[← Back to al.std.io.file API](https://g-cqd.github.io/al/fr/api/al-std-io-file) [View io/file.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

Jump to definition

[IoError :12](https://g-cqd.github.io/al/fr/api/source/io-file-al#L12) [FileSystem :21](https://g-cqd.github.io/al/fr/api/source/io-file-al#L21) [File :30](https://g-cqd.github.io/al/fr/api/source/io-file-al#L30) [PosixFileSystem :91](https://g-cqd.github.io/al/fr/api/source/io-file-al#L91) [InMemoryFileSystem :105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105)

```al
/// Linear POSIX file handles (`File`) with typed `throws(IoError)`, production `PosixFileSystem`, and zero-disk `InMemoryFileSystem`.
mod al.std.io.file

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64
native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Typed error enum for POSIX & in-memory file system operations.
pub enum IoError {
    case open_failed
    case write_failed
    case read_failed
    case permission_denied(i32)
}

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production
/// and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.
pub protocol FileSystem {
    fun is_in_memory() -> bool
    fun default_mode() -> u32
    spec {
        ensures result == 420
    }
}

/// Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).
pub linear struct File {
    let fd: i32

    /// Returns the underlying open POSIX file descriptor integer.
    ///
    /// @returns Host OS file descriptor (`>= 0`).
    pub fun raw_fd(self) -> i32 { self.fd }

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).
    pub fun default_mode() -> u32
    spec {
        ensures result == 420
    } {
        420
    }

    /// Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).
    pub fun write_create_flags() -> i32 {
        0x0001 | 0x0200 | 0x0400 | 0x01000000
    }

    /// Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).
    pub fun read_only_flags() -> i32 {
        0x0000 | 0x01000000
    }

    /// Opens a file for atomic write/create, throwing `IoError.open_failed` on error.
    pub fun create_write(path: Str) throws(IoError) -> File {
        let fd: i32 = open(path, File.write_create_flags(), File.default_mode())
        if fd < 0 { throw IoError.open_failed }
        File(fd: fd)
    }

    /// Opens an existing file read-only, throwing `IoError.open_failed` on error.
    pub fun open_read(path: Str) throws(IoError) -> File {
        let fd: i32 = open(path, File.read_only_flags(), 0)
        if fd < 0 { throw IoError.open_failed }
        File(fd: fd)
    }

    /// Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.
    pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {
        let n: i64 = write(self.fd, data, len)
        if n != (len as i64) { throw IoError.write_failed }
        n
    }

    /// Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.
    pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64 {
        let n: i64 = read(self.fd, mut buf, len)
        if n < 0 { throw IoError.read_failed }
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
    pub fun is_in_memory() -> bool { false }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub fun default_mode() -> u32
    spec {
        ensures result == 420
    } {
        File.default_mode()
    }
}

/// Zero-disk deterministic [[FileSystem]] test double with call counters and typed [[IoError]] fault injection.
pub struct InMemoryFileSystem: FileSystem {
    var open_count: u32
    var bytes_written: usize
    var injected_errno: i32

    /// Returns `true` because [[InMemoryFileSystem]] never touches host disk storage.
    pub fun is_in_memory() -> bool { true }

    /// Default safe POSIX file mode (`0644` = `420`).
    pub fun default_mode() -> u32
    spec {
        ensures result == 420
    } {
        File.default_mode()
    }

    /// Creates a clean zero-disk [[InMemoryFileSystem]] test double.
    ///
    /// @returns Empty test double with zero writes and no injected fault.
    pub fun create() -> InMemoryFileSystem {
        InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)
    }

    /// Arms a one-shot POSIX `errno` fault thrown by the next [[InMemoryFileSystem.record_write]].
    ///
    /// @param errno_code POSIX `errno` integer to surface via `IoError.permission_denied`.
    pub fun inject_failure(mut self, errno_code: i32) {
        self.injected_errno = errno_code
    }

    /// Records a simulated write of `byte_len` bytes, or throws `IoError.permission_denied` if armed.
    ///
    /// @param byte_len Simulated number of bytes written.
    /// @throws IoError `permission_denied(errno_code)` when a fault was injected.
    pub fun record_write(mut self, byte_len: usize) throws(IoError) {
        if self.injected_errno != 0 {
            let err: i32 = self.injected_errno
            self.injected_errno = 0
            throw IoError.permission_denied(err)
        }
        self.open_count += 1
        self.bytes_written += byte_len
    }
}

suite "FileSystem Protocol (Linear File + Typed throws(IoError) & InMemoryFileSystem)" {
    throws test "InMemoryFileSystem records writes and throws deterministic typed IoError without touching disk" {
        var fs: InMemoryFileSystem = InMemoryFileSystem.create()
        try fs.record_write(64)
        fs.inject_failure(errno_code: 13)  // EACCES
        let caught_errno: i32 = do {
            try fs.record_write(32)
            0
        } catch err {
            switch err {
                case .permission_denied(code) { code }
                default { -1 }
            }
        }
        try fs.record_write(16)
        fs.open_count == 2 && fs.bytes_written == 80 && caught_errno == 13
    }

    serialized throws test "Linear File writes & reads a real file via throws(IoError) + defer { f.release() }" {
        let path: Str = "/tmp/al-pure-posix-io-test.txt"
        defer { let _u: i32 = unlink(path) }

        let wf: File = try File.create_write(path: path)
        defer { wf.release() }
        let wrote: i64 = try wf.write_str("al-pure-posix", len: 13)

        let rf: File = try File.open_read(path: path)
        defer { rf.release() }
        var buf: Span<u8> = StackBuf.alloc(32)
        let nread: i64 = try rf.read_into(mut buf, len: 13)

        let missing_caught: bool = do {
            let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")
            defer { bad.release() }
            false
        } catch err {
            switch err {
                case .open_failed { true }
                default { false }
            }
        }

        wrote == 13 && nread == 13 && buf[0] == 97 && buf[1] == 108 && buf[12] == 120 && missing_caught
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
