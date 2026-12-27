/// Cross-OS POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping,
/// `struct stat` ABI decoders (Darwin + Linux `arm64`/`x86_64`), and `FormalSAT`-proven slice/chunk bounds.
///
/// ```al
/// expect(Posix.boundedChunk(4096, maximumChunk: 65536) == 4096)
/// expect(Posix.sliceFits(1024, offset: 512, count: 512))
/// ```
proven mod al.std.io.posix

use al.std.core.protocols

@target(darwin)
extern "C" {
    fun __error() -> u64
    fun fchflags(_ fd: i32, _ flags: u32) -> i32
}
@target(linux)
extern "C" {
    fun __errno_location() -> u64
    fun syscall(_ nr: i64, _ a1: i64 = 0, _ a2: i64 = 0, _ a3: i64 = 0, _ a4: i64 = 0, _ a5: i64 = 0) -> i64
}

/// Typed POSIX I/O error mapped from `errno`.
pub enum POSIXError: i32, Error, Sendable {
    case notFound = 2
    case interrupted = 4
    case ioFailure = 5
    case invalidFileDescriptor = 9
    case permission = 13
    case alreadyExists = 17
    case invalidArgument = 22
    case brokenPipe = 32
    case wouldBlock = 35
    case unknown = 255

    /// Numeric canonical POSIX error code.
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

    /// Maps a host OS `errno` integer (Darwin or Linux, normalizing `EAGAIN=11` on Linux to `35`) to a `POSIXError` tag.
    pub static fun fromErrno(_ code: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 2 && result <= 255
    } {
        if code == 11 {
            return 35
        }
        switch code {
            case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }
            default { 255 }
        }
    }
}

/// Cross-OS POSIX file descriptor constants, `struct stat` decoders & verified slice/chunk bounds.
pub struct Posix: Sendable {
    /// Canonical Linux `syscall(2)` dispatcher (unified 6-arg `i64` ABI matching `landlock`, `openat2`, and `pidfd_open`).
    /// Returns `-1` on non-Linux targets (Darwin / freestanding `wasm32`) without emitting any `@syscall` import.
    pub static fun linuxSyscall(
        _ nr: i64, a1: i64 = 0, a2: i64 = 0, a3: i64 = 0, a4: i64 = 0, a5: i64 = 0
    ) -> i64
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .linux { syscall(nr, a1, a2, a3, a4, a5) }
            default { -1 }
        }
    }

    /// Reads the calling thread's current POSIX `errno` (`__error()` on Darwin, `__errno_location()` on Linux, `0` on WASM32).
    pub static fun lastErrno() -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        let addr: u64 = switch Target.os {
            case .linux { __errno_location() }
            case .macOS, .iOS { __error() }
        }
        addr == 0 ? 0 : unsafe { *(addr as *i32) }
    }

    /// POSIX `open(2)` flag `O_RDONLY` (`0x0000`).
    pub static fun oRdonly() -> i32 spec { effects no_alloc, no_recursion; ensures result == 0x0000 } { 0x0000 }
    /// POSIX `open(2)` flag `O_WRONLY` (`0x0001`).
    pub static fun oWronly() -> i32 spec { effects no_alloc, no_recursion; ensures result == 0x0001 } { 0x0001 }
    /// POSIX `open(2)` flag `O_RDWR` (`0x0002`).
    pub static fun oRdwr() -> i32 spec { effects no_alloc, no_recursion; ensures result == 0x0002 } { 0x0002 }

    /// OS-accurate `O_CREAT` (`0x0040` on Linux, `0x0200` on Darwin).
    pub static fun oCreat() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x0040 || result == 0x0200 } {
        Target.os == .linux ? 0x0040 : 0x0200
    }

    /// OS-accurate `O_EXCL` (`0x0080` on Linux, `0x0800` on Darwin).
    pub static fun oExcl() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x0080 || result == 0x0800 } {
        Target.os == .linux ? 0x0080 : 0x0800
    }

    /// OS-accurate `O_TRUNC` (`0x0200` on Linux, `0x0400` on Darwin).
    pub static fun oTrunc() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x0200 || result == 0x0400 } {
        Target.os == .linux ? 0x0200 : 0x0400
    }

    /// OS-accurate `O_CLOEXEC` (`0x00080000` on Linux, `0x01000000` on Darwin).
    pub static fun oCloexec() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x00080000 || result == 0x01000000 } {
        Target.os == .linux ? 0x00080000 : 0x01000000
    }

    /// OS- and architecture-accurate `O_NOFOLLOW` (Linux `arm64`: `0x8000`, Linux `x86_64`: `0x20000`, Darwin: `0x0100`).
    pub static fun oNoFollow() -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 0x00008000 : 0x00020000
        }
        0x0100
    }

    /// OS- and architecture-accurate `O_DIRECTORY` (Linux `arm64`: `0x4000`, Linux `x86_64`: `0x10000`, Darwin: `0x00100000`).
    pub static fun oDirectory() -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 0x00004000 : 0x00010000
        }
        0x00100000
    }

    /// OS-accurate `O_NONBLOCK` (`0x00000800` on Linux, `0x0004` on Darwin).
    pub static fun oNonblock() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x00000800 || result == 0x0004 } {
        Target.os == .linux ? 0x00000800 : 0x0004
    }

    /// OS-accurate `EAGAIN` / `EWOULDBLOCK` (`11` on Linux, `35` on Darwin).
    pub static fun eagainCode() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 11 || result == 35 } {
        Target.os == .linux ? 11 : 35
    }

    /// POSIX `EINTR` (`4` on both Darwin and Linux).
    pub static fun eintrCode() -> i32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }

    /// Darwin `fcntl(2)` command `F_FULLFSYNC` (`51`) forcing drive platter/NVMe cache flush.
    pub static fun fFullFsync() -> i32 spec { effects no_alloc, no_recursion; ensures result == 51 } { 51 }

    /// OS-accurate `AT_REMOVEDIR` for `unlinkat(2)` (`0x0200` on Linux, `0x0080` on Darwin).
    pub static fun atRemoveDir() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x0200 || result == 0x0080 } {
        Target.os == .linux ? 0x0200 : 0x0080
    }

    /// OS-accurate `AT_SYMLINK_NOFOLLOW` for `fstatat(2)` (`0x0100` on Linux, `0x0020` on Darwin).
    pub static fun atSymlinkNoFollow() -> i32
    spec { effects no_alloc, no_recursion; ensures result == 0x0100 || result == 0x0020 } {
        Target.os == .linux ? 0x0100 : 0x0020
    }

    /// Darwin BSD `UF_IMMUTABLE` user-immutable flag (`0x0002`).
    pub static fun ufImmutable() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x0002 } { 0x0002 }
    /// Darwin BSD `SF_IMMUTABLE` system-immutable flag (`0x0002_0000`).
    pub static fun sfImmutable() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x0002_0000 } { 0x0002_0000 }
    /// Darwin macOS SIP `SF_RESTRICTED` flag (`0x0008_0000`).
    pub static fun sfRestricted() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x0008_0000 } { 0x0008_0000 }

    /// Cross-OS wrapper for BSD `fchflags(2)` (macOS/iOS only; returns `-1` on Linux and `wasm32`).
    pub static fun fchflags(fd: i32, flags: u32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS { fchflags(fd, flags) }
            default { -1 }
        }
    }

    /// Standard input file descriptor (`STDIN_FILENO = 0`).
    pub static fun standardInputDescriptor() -> i32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// Standard output file descriptor (`STDOUT_FILENO = 1`).
    pub static fun standardOutputDescriptor() -> i32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Standard error file descriptor (`STDERR_FILENO = 2`).
    pub static fun standardErrorDescriptor() -> i32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }

    private static fun readU16LE(_ b: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off + 2 <= b.count } {
        (b[off] as u32) | ((b[off +% 1] as u32) << 8)
    }

    private static fun readU32LE(_ b: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } {
        (b[off] as u32) | ((b[off +% 1] as u32) << 8) | ((b[off +% 2] as u32) << 16) | ((b[off +% 3] as u32) << 24)
    }

    private static fun readU64LE(_ b: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off + 8 <= b.count } {
        (Posix.readU32LE(b, at: off) as u64) | ((Posix.readU32LE(b, at: off +% 4) as u64) << 32)
    }

    /// Decodes `st_mode` from a raw `stat`/`lstat`/`fstat` buffer (`>= 144` bytes) across Darwin and Linux `arm64`/`x86_64`.
    pub static fun statMode(_ buf: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        if Target.os == .linux {
            return Target.arch == .arm64 ? Posix.readU32LE(buf, at: 16) : Posix.readU32LE(buf, at: 24)
        }
        Posix.readU16LE(buf, at: 4)
    }

    /// Returns `true` iff `st_mode` in `buf` indicates a regular file (`S_ISREG`).
    pub static fun statIsRegular(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        (Posix.statMode(buf) & 0xF000) == 0x8000
    }

    /// Returns `true` iff `st_mode` in `buf` indicates a directory (`S_ISDIR`).
    pub static fun statIsDir(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        (Posix.statMode(buf) & 0xF000) == 0x4000
    }

    /// Returns `true` iff `st_mode` in `buf` indicates a symbolic link (`S_ISLNK`).
    pub static fun statIsSymlink(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        (Posix.statMode(buf) & 0xF000) == 0xA000
    }

    /// Decodes `st_dev` from a raw `stat` buffer (`>= 128` bytes).
    pub static fun statDev(_ buf: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        Target.os == .linux ? Posix.readU64LE(buf, at: 0) : (Posix.readU32LE(buf, at: 0) as u64)
    }

    /// Decodes `st_ino` from a raw `stat` buffer (`>= 128` bytes; offset `8` on Darwin arm64 & Linux `arm64`/`x86_64`).
    pub static fun statIno(_ buf: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        buf.count >= 128 ? Posix.readU64LE(buf, at: 8) : 0
    }

    /// Decodes `st_size` from a raw `stat` buffer (`>= 128` bytes; offset `96` on Darwin, `48` on Linux).
    pub static fun statSize(_ buf: Span<u8>) -> i64
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        (Target.os == .linux ? Posix.readU64LE(buf, at: 48) : Posix.readU64LE(buf, at: 96)) as i64
    }

    /// Decodes `st_uid` from a raw `stat` buffer (`>= 128` bytes; offset `16` Darwin, `24` Linux arm64, `28` Linux x86_64).
    pub static fun statUid(_ buf: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        if Target.os == .linux {
            return Target.arch == .arm64 ? Posix.readU32LE(buf, at: 24) : Posix.readU32LE(buf, at: 28)
        }
        Posix.readU32LE(buf, at: 16)
    }

    /// Decodes `st_nlink` from a raw `stat` buffer (`>= 128` bytes; `u16@6` Darwin, `u32@20` Linux arm64, `u64@16` Linux x86_64).
    pub static fun statNlink(_ buf: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        if Target.os == .linux {
            return Target.arch == .arm64 ? (Posix.readU32LE(buf, at: 20) as u64) : Posix.readU64LE(buf, at: 16)
        }
        Posix.readU16LE(buf, at: 6) as u64
    }

    /// Decodes macOS BSD `st_flags` (`UF_IMMUTABLE`/`SF_IMMUTABLE`/`SF_RESTRICTED`) from `buf` (`u32@116` on Darwin, `0` on Linux/WASM).
    pub static fun statFlags(_ buf: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 || Target.os == .linux { return 0 }
        Posix.readU32LE(buf, at: 116)
    }

    /// Decodes `st_blocks` (512-byte disk blocks allocated) from `buf` (`i64@104` Darwin, `i64@64` Linux).
    pub static fun statBlocks(_ buf: Span<u8>) -> i64
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        (Target.os == .linux ? Posix.readU64LE(buf, at: 64) : Posix.readU64LE(buf, at: 104)) as i64
    }

    /// Decodes `st_mtime` whole seconds from `buf` (`i64@48` Darwin, `i64@88` Linux).
    pub static fun statMtimeSec(_ buf: Span<u8>) -> i64
    spec { effects no_alloc, no_recursion } {
        if buf.count < 128 { return 0 }
        (Target.os == .linux ? Posix.readU64LE(buf, at: 88) : Posix.readU64LE(buf, at: 48)) as i64
    }

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= maximumChunk`.
    pub static fun boundedChunk(_ remaining: usize, maximumChunk: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires maximumChunk > 0
        ensures result <= remaining
        ensures result <= maximumChunk
    } {
        remaining < maximumChunk ? remaining : maximumChunk
    }

    /// Validates that `[offset, offset + count)` fits inside `bufferLength` without wraparound.
    pub static fun sliceFits(_ bufferLength: usize, offset: usize, count: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (offset <= bufferLength && count <= bufferLength - offset)
    } {
        offset <= bufferLength && count <= (bufferLength - offset)
    }
}

suite "Posix I/O Bounds & Cross-OS ABI" {
    test "Posix.boundedChunk clamps to remaining and maximumChunk" {
        expect(Posix.boundedChunk(4096, maximumChunk: 65536) == 4096)
        expect(Posix.boundedChunk(100000, maximumChunk: 65536) == 65536)
    }

    test "Posix.sliceFits rejects out-of-bounds and wraparound slices" {
        expect(Posix.sliceFits(1024, offset: 512, count: 512))
        expect(!Posix.sliceFits(1024, offset: 512, count: 513))
        expect(!Posix.sliceFits(1024, offset: 2048, count: 0))
    }

    test "POSIXError.fromErrno and POSIX open/stdio constants match host OS ABI" {
        expect(POSIXError.fromErrno(2) == 2)
        expect(POSIXError.fromErrno(11) == 35)
        expect(POSIXError.fromErrno(Posix.eagainCode()) == 35)
        expect(POSIXError.fromErrno(999) == 255)
        expect(Posix.oRdonly() == 0 && Posix.oWronly() == 1 && Posix.oRdwr() == 2)
        if Target.os == .linux {
            expect(Posix.oCreat() == 0x0040 && Posix.oTrunc() == 0x0200 && Posix.oCloexec() == 0x00080000)
            expect(Posix.eagainCode() == 11)
        } else {
            expect(Posix.oCreat() == 0x0200 && Posix.oTrunc() == 0x0400 && Posix.oCloexec() == 0x01000000)
            expect(Posix.oNoFollow() == 0x0100 && Posix.oDirectory() == 0x00100000 && Posix.eagainCode() == 35)
        }
        expect(Posix.standardInputDescriptor() == 0 && Posix.standardOutputDescriptor() == 1 && Posix.standardErrorDescriptor() == 2)
    }
}
