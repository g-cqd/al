mod al.std.io.posix

/// POSIX `open(2)` flags normalized for Darwin / Apple Silicon (macOS arm64).
pub fun o_rdonly() -> i32 { 0x0000 }
pub fun o_wronly() -> i32 { 0x0001 }
pub fun o_rdwr() -> i32   { 0x0002 }
pub fun o_creat() -> i32  { 0x0200 }
pub fun o_trunc() -> i32  { 0x0400 }
pub fun o_cloexec() -> i32 { 0x01000000 }

/// Standard POSIX file descriptors.
pub fun fd_stdin() -> i32  { 0 }
pub fun fd_stdout() -> i32 { 1 }
pub fun fd_stderr() -> i32 { 2 }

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
}

/// Maps a raw Darwin `errno` integer to a typed `IoErr` tag.
pub fun errno_to_io_tag(_ code: i32) -> i32 {
    switch code {
        case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }
        default { 255 }
    }
}

/// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.
///
/// Verified by FormalSAT across all 32-bit portable `usize` values.
pub fun bounded_io_chunk(_ remaining: usize, max_chunk: usize) -> usize
spec {
    requires max_chunk > 0
    ensures  result <= remaining
    ensures  result <= max_chunk
} {
    remaining < max_chunk ? remaining : max_chunk
}

/// Validates that a write sub-slice `[offset, offset + count)` fits inside `buf_len` without overflow.
///
/// Verified by FormalSAT: `true` guarantees `offset <= buf_len && count <= buf_len - offset`.
pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool
spec {
    ensures result == (offset <= buf_len && count <= buf_len - offset)
} {
    offset <= buf_len && count <= (buf_len - offset)
}

test "bounded_io_chunk clamps to remaining and max_chunk" {
    bounded_io_chunk(4096, max_chunk: 65536) == 4096
        && bounded_io_chunk(100000, max_chunk: 65536) == 65536
}

test "slice_fits rejects out-of-bounds and wraparound slices" {
    slice_fits(1024, offset: 512, count: 512)
        && !slice_fits(1024, offset: 512, count: 513)
        && !slice_fits(1024, offset: 2048, count: 0)
}
