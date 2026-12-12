mod al.std.io.file

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).
native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64
native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production
/// and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.
pub protocol FileSystem {
    fun is_in_memory() -> bool
    fun default_mode() -> u32
    spec {
        ensures result == 420
    }
}

/// Linear POSIX file descriptor handle — must be explicitly closed or moved.
pub linear struct File {
    let fd: i32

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
}

/// Live Darwin / POSIX `FileSystem` backed directly by `open`/`write`/`read`/`close`/`unlink`.
pub struct PosixFileSystem: FileSystem {
    pub fun is_in_memory() -> bool { false }
    pub fun default_mode() -> u32
    spec {
        ensures result == 420
    } {
        File.default_mode()
    }
}

/// Zero-disk deterministic `FileSystem` test double with call counters and `errno` fault injection.
pub struct InMemoryFileSystem: FileSystem {
    var open_count: u32
    var bytes_written: usize
    var injected_errno: i32

    pub fun is_in_memory() -> bool { true }

    pub fun default_mode() -> u32
    spec {
        ensures result == 420
    } {
        420
    }

    pub fun create() -> InMemoryFileSystem {
        InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)
    }

    pub fun inject_failure(mut self, errno_code: i32) {
        self.injected_errno = errno_code
    }

    pub fun record_write(mut self, byte_len: usize) -> i32 {
        if self.injected_errno != 0 {
            let err: i32 = self.injected_errno
            self.injected_errno = 0
            return -err
        }
        self.open_count += 1
        self.bytes_written += byte_len
        0
    }
}

suite "FileSystem Protocol (PosixFileSystem & InMemoryFileSystem)" {
    test "InMemoryFileSystem records writes and injects deterministic POSIX failures without touching disk" {
        var fs: InMemoryFileSystem = InMemoryFileSystem.create()
        let ok: i32 = fs.record_write(64)
        fs.inject_failure(errno_code: 13)  // EACCES
        let denied: i32 = fs.record_write(64)
        let recovered: i32 = fs.record_write(32)
        InMemoryFileSystem.is_in_memory()
            && !PosixFileSystem.is_in_memory()
            && ok == 0
            && denied == -13
            && recovered == 0
            && fs.open_count == 2
            && fs.bytes_written == 96
    }

    serialized test "PosixFileSystem writes and reads a real file via native open/write/read/close/unlink" {
        let wfd: i32 = open("/tmp/al-pure-posix-io-test.bin", File.write_create_flags(), PosixFileSystem.default_mode())
        let wrote: i64 = write(wfd, "al-2026!", 8)
        let c1: i32 = close(wfd)

        let rfd: i32 = open("/tmp/al-pure-posix-io-test.bin", File.read_only_flags(), 0)
        var buf: Span<u8> = StackBuf.alloc(16)
        let got: i64 = read(rfd, mut buf, 8)
        let c2: i32 = close(rfd)
        let unl: i32 = unlink("/tmp/al-pure-posix-io-test.bin")

        wfd >= 0 && wrote == 8 && c1 == 0
            && rfd >= 0 && got == 8 && c2 == 0 && unl == 0
            && buf[0] == 'a' && buf[1] == 'l' && buf[7] == '!'
    }
}
