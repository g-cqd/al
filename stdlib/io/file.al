mod al.std.io.file

/// Linear POSIX file handle — statically impossible to leak an open file descriptor.
///
/// On actor fault, `on_fault` invokes POSIX `close(2)` deterministically before the
/// actor's `Arena` frees.
pub linear struct File {
    let fd: i32

    /// Returns the raw POSIX descriptor for `kqueue` registration (borrows `self`, never transfers).
    pub fun raw_fd(self) -> i32 { self.fd }
}

/// Computes the standard POSIX `0o644` file creation mode (`rw-r--r--`).
pub fun default_file_mode() -> u32
spec {
    ensures result == 420
} {
    0x1A4
}

/// Builds combined `O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC` open flags for safe atomic writes.
pub fun write_create_flags() -> i32 {
    o_wronly() | o_creat() | o_trunc() | o_cloexec()
}

/// Builds `O_RDONLY | O_CLOEXEC` open flags for read-only file access.
pub fun read_only_flags() -> i32 {
    o_rdonly() | o_cloexec()
}
