/// Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.
///
/// ```al
/// expect(Posix.boundedChunk(4096, maximumChunk: 65536) == 4096)
/// expect(Posix.sliceFits(1024, offset: 512, count: 512))
/// ```
proven mod al.std.io.posix

use al.std.core.protocols

/// Typed POSIX I/O error mapped from `errno`.
pub enum POSIXError: i32, Error, Sendable {
    case notFound = 2
    case interrupted = 4
    case ioFailure = 5
    case invalidFileDescriptor = 9
    case wouldBlock = 35
    case permission = 13
    case alreadyExists = 17
    case invalidArgument = 22
    case brokenPipe = 32
    case unknown = 255

    /// Numeric POSIX `errno` error code.
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .notFound { 2 } case .interrupted { 4 } case .ioFailure { 5 } case .invalidFileDescriptor { 9 }
            case .permission { 13 } case .alreadyExists { 17 } case .invalidArgument { 22 }
            case .brokenPipe { 32 } case .wouldBlock { 35 } case .unknown { 255 }
        }
    }

    /// Human-readable POSIX diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .notFound { "no such file or directory" } case .interrupted { "interrupted system call" }
            case .ioFailure { "input/output error" } case .invalidFileDescriptor { "bad file descriptor" }
            case .permission { "permission denied" } case .alreadyExists { "file exists" }
            case .invalidArgument { "invalid argument" } case .brokenPipe { "broken pipe" }
            case .wouldBlock { "resource temporarily unavailable" } case .unknown { "unknown POSIX error" }
        }
    }

    /// Maps a raw Darwin `errno` integer to a typed `POSIXError` tag.
    pub static fun fromErrno(_ code: i32) -> i32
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
pub struct Posix: Sendable {
    /// Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.
    pub static fun oRdonly() -> i32
    spec { ensures result == 0x0000 } { 0x0000 }
    /// Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.
    pub static fun oWronly() -> i32
    spec { ensures result == 0x0001 } { 0x0001 }
    /// Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.
    pub static fun oRdwr() -> i32
    spec { ensures result == 0x0002 } { 0x0002 }
    /// Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.
    pub static fun oCreat() -> i32
    spec { ensures result == 0x0200 } { 0x0200 }
    /// Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.
    pub static fun oTrunc() -> i32
    spec { ensures result == 0x0400 } { 0x0400 }
    /// Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.
    pub static fun oCloexec() -> i32
    spec { ensures result == 0x01000000 } { 0x01000000 }

    /// Standard input file descriptor (`STDIN_FILENO = 0`).
    pub static fun standardInputDescriptor() -> i32
    spec { ensures result == 0 } { 0 }
    /// Standard output file descriptor (`STDOUT_FILENO = 1`).
    pub static fun standardOutputDescriptor() -> i32
    spec { ensures result == 1 } { 1 }
    /// Standard error file descriptor (`STDERR_FILENO = 2`).
    pub static fun standardErrorDescriptor() -> i32
    spec { ensures result == 2 } { 2 }

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.
    pub static fun boundedChunk(_ remaining: usize, maximumChunk: usize) -> usize
    spec {
        requires maximumChunk > 0
        ensures result <= remaining
        ensures result <= maximumChunk
    } {
        remaining < maximumChunk ? remaining : maximumChunk
    }

    /// Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.
    pub static fun sliceFits(_ bufferLength: usize, offset: usize, count: usize) -> bool
    spec {
        ensures result == (offset <= bufferLength && count <= bufferLength - offset)
    } {
        offset <= bufferLength && count <= (bufferLength - offset)
    }
}

suite "Posix I/O Bounds" {
    test "Posix.bounded_chunk clamps to remaining and max_chunk" {
        expect(Posix.boundedChunk(4096, maximumChunk: 65536) == 4096)
        expect(Posix.boundedChunk(100000, maximumChunk: 65536) == 65536)
    }

    test "Posix.slice_fits rejects out-of-bounds and wraparound slices" {
        expect(Posix.sliceFits(1024, offset: 512, count: 512))
        expect(!Posix.sliceFits(1024, offset: 512, count: 513))
        expect(!Posix.sliceFits(1024, offset: 2048, count: 0))
    }

    test "POSIXError.from_errno and POSIX open/stdio constants match Darwin ABI" {
        expect(POSIXError.fromErrno(2) == 2)
        expect(POSIXError.fromErrno(999) == 255)
        expect(Posix.oRdonly() == 0)
        expect(Posix.oWronly() == 1)
        expect(Posix.oRdwr() == 2)
        expect(Posix.oCreat() == 0x0200)
        expect(Posix.oTrunc() == 0x0400)
        expect(Posix.oCloexec() == 0x01000000)
        expect(Posix.standardInputDescriptor() == 0)
        expect(Posix.standardOutputDescriptor() == 1)
        expect(Posix.standardErrorDescriptor() == 2)
    }
}
