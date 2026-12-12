mod al.std.io.file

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

suite "File" {
    test "File mode and open flags match Darwin constants" {
        File.default_mode() == 420 && File.read_only_flags() == 0x01000000
    }
}
