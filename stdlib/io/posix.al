/// Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.
mod al.std.io.posix

/// Typed POSIX I/O error mapped from `errno`.
pub enum IoErr: i32 {
    case not_found      = 2
    case interrupted    = 4
    case io_failure     = 5
    case bad_fd         = 9
    case would_block    = 35
    case permission     = 13
    case already_exists = 17
    case invalid_arg    = 22
    case broken_pipe    = 32
    case unknown        = 255

    /// Maps a raw Darwin `errno` integer to a typed `IoErr` tag.
    pub fun from_errno(_ code: i32) -> i32
    spec {
        ensures result >= 2 && result <= 255
    } {
        switch code {
            case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }
            default { 255 }
        }
    }
}

/// POSIX / Darwin file descriptor constants & verified slice/chunk bounds.
pub struct Posix {
    /// Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.
    pub fun o_rdonly() -> i32
    spec { ensures result == 0x0000 } { 0x0000 }
    /// Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.
    pub fun o_wronly() -> i32
    spec { ensures result == 0x0001 } { 0x0001 }
    /// Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.
    pub fun o_rdwr() -> i32
    spec { ensures result == 0x0002 } { 0x0002 }
    /// Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.
    pub fun o_creat() -> i32
    spec { ensures result == 0x0200 } { 0x0200 }
    /// Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.
    pub fun o_trunc() -> i32
    spec { ensures result == 0x0400 } { 0x0400 }
    /// Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.
    pub fun o_cloexec() -> i32
    spec { ensures result == 0x01000000 } { 0x01000000 }

    /// Standard input file descriptor (`STDIN_FILENO = 0`).
    pub fun fd_stdin() -> i32
    spec { ensures result == 0 } { 0 }
    /// Standard output file descriptor (`STDOUT_FILENO = 1`).
    pub fun fd_stdout() -> i32
    spec { ensures result == 1 } { 1 }
    /// Standard error file descriptor (`STDERR_FILENO = 2`).
    pub fun fd_stderr() -> i32
    spec { ensures result == 2 } { 2 }

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.
    pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize
    spec {
        requires max_chunk > 0
        ensures  result <= remaining
        ensures  result <= max_chunk
    } {
        remaining < max_chunk ? remaining : max_chunk
    }

    /// Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.
    pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool
    spec {
        ensures result == (offset <= buf_len && count <= buf_len - offset)
    } {
        offset <= buf_len && count <= (buf_len - offset)
    }
}

suite "Posix I/O Bounds" {
    test "Posix.bounded_chunk clamps to remaining and max_chunk" {
        Posix.bounded_chunk(4096, max_chunk: 65536) == 4096
            && Posix.bounded_chunk(100000, max_chunk: 65536) == 65536
    }

    test "Posix.slice_fits rejects out-of-bounds and wraparound slices" {
        Posix.slice_fits(1024, offset: 512, count: 512)
            && !Posix.slice_fits(1024, offset: 512, count: 513)
            && !Posix.slice_fits(1024, offset: 2048, count: 0)
    }

    test "IoErr.from_errno and POSIX open/stdio constants match Darwin ABI" {
        IoErr.from_errno(2) == 2
            && IoErr.from_errno(999) == 255
            && Posix.o_rdonly() == 0
            && Posix.o_wronly() == 1
            && Posix.o_rdwr() == 2
            && Posix.o_creat() == 0x0200
            && Posix.o_trunc() == 0x0400
            && Posix.o_cloexec() == 0x01000000
            && Posix.fd_stdin() == 0
            && Posix.fd_stdout() == 1
            && Posix.fd_stderr() == 2
    }
}
