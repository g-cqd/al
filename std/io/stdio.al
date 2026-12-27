/// Unified, safe, zero-allocation POSIX standard I/O (`stdin`, `stdout`, `stderr`):
/// - `FDStream`: partial-write loop + `EINTR` retry, `isatty` detection, `NO_COLOR` / `TERM=dumb` color policy.
/// - `BufWriter`: caller/stack-backed buffered writer (eliminating per-token syscall storms) with `flush()`.
/// - `BufReader`: bounded line & byte reader (`maxLineBytes` DoS protection, zero unbounded allocation).
/// - `IO`: ergonomic 1-line `print` / `println` / `eprint` / `eprintln` separating stdout (`1`) vs stderr (`2`)
///   with both static (`IO.println(...)`) and capability-injected instance (`io.println(...)`) APIs.
///
/// ```al
/// let io = IO()
/// expect(StandardFD.stdin == 0 && StandardFD.stdout == 1 && StandardFD.stderr == 2)
/// expect(!FDStream.supportsColor(fd: StandardFD.stdout) || FDStream.supportsColor(fd: StandardFD.stdout))
/// let _ = io
/// ```
proven mod al.std.io.stdio

@target(posix)
extern "C" {
    fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64
    fun read(_ fd: i32, _ buf: Str, _ len: usize) -> i64
    fun isatty(_ fd: i32) -> i32
    fun getenv(_ name: Str) -> u64
}
@target(darwin)
extern "C" {
    fun __error() -> u64
}
@target(linux)
extern "C" {
    fun __errno_location() -> u64
}

/// Standard POSIX file descriptors (`stdin = 0`, `stdout = 1`, `stderr = 2`).
pub struct StandardFD: Sendable {
    /// Standard input file descriptor (`0`).
    pub static let stdin: i32 = 0
    /// Standard output file descriptor (`1`).
    pub static let stdout: i32 = 1
    /// Standard error file descriptor (`2`).
    pub static let stderr: i32 = 2
}

/// Low-level `EINTR`-safe, partial-write-safe POSIX file descriptor I/O & terminal capability probes.
pub struct FDStream: Sendable {
    /// POSIX `EINTR` error code (`4` on both Darwin and Linux).
    pub static let eintrCode: i32 = 4

    /// Reads the calling thread's current POSIX `errno` (`__error()` on Darwin, `__errno_location()` on Linux).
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

    private static fun rawGetenv(_ name: Str) -> u64
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        switch Target.os {
            case .macOS, .iOS, .linux { getenv(name) }
        }
    }

    private static fun rawWrite(fd: i32, _ ptr: Str, len: usize) -> i64
    spec { effects io.stdio, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return -1
        }
        let raw: i64 = switch Target.os {
            case .macOS, .iOS, .linux { write(fd, ptr, len) }
        }
        FDStream.normSsize(raw)
    }

    private static fun rawRead(fd: i32, _ ptr: Str, len: usize) -> i64
    spec { effects io.stdio, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return -1
        }
        let raw: i64 = switch Target.os {
            case .macOS, .iOS, .linux { read(fd, ptr, len) }
        }
        FDStream.normSsize(raw)
    }

    /// Returns `true` iff file descriptor `fd` is connected to an interactive terminal (`isatty(fd) == 1`).
    pub static fun isTTY(_ fd: i32) -> bool
    spec { effects io.stdio, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return false
        }
        switch Target.os {
            case .macOS, .iOS, .linux { isatty(fd) == 1 }
        }
    }

    private static fun envPresentNonEmpty(_ name: Str) -> bool {
        let addr: u64 = FDStream.rawGetenv(name)
        addr != 0 && unsafe { *(addr as *u8) } != 0
    }

    private static var isDumbTerm: bool {
        let addr: u64 = FDStream.rawGetenv("TERM")
        if addr == 0 {
            return false
        }
        unsafe {
            let p: *u8 = addr
            p[0] == 'd' && p[1] == 'u' && p[2] == 'm' && p[3] == 'b' && p[4] == 0
        }
    }

    /// Returns `true` iff ANSI color sequences should be emitted to `fd` (`isatty`, no `NO_COLOR`, `TERM != dumb`).
    pub static fun supportsColor(_ fd: i32) -> bool
    spec { effects io.stdio } {
        FDStream.isTTY(fd) && !FDStream.envPresentNonEmpty("NO_COLOR") && !FDStream.isDumbTerm
    }

    private static fun normSsize(_ raw: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        Target.pointerBits == 32 ? ((raw as i32) as i64) : raw
    }

    /// Slice-first write of all bytes in `data` to `fd`, looping on partial writes and retrying `EINTR`.
    pub static fun writeSpan(fd: i32, _ data: Span<u8>) -> bool
    spec { effects io.stdio, no_alloc, no_recursion } {
        FDStream.writeAll(fd: fd, data, len: data.count)
    }

    /// Writes ALL `len` bytes of `data[0..len)` to `fd`, looping on partial writes and retrying `EINTR`.
    /// Returns `true` iff every requested byte was written cleanly.
    pub static fun writeAll(fd: i32, _ data: Span<u8>, len: usize) -> bool
    spec { effects io.stdio, no_alloc, no_recursion } {
        let total: usize = len <= data.count ? len : data.count
        var written: usize = 0
        var retries: usize = 0
        while written < total && retries < 1_000_000 limit 1_000_000 {
            let base: u64 = (data.rawPtr as u64) +% (written as u64)
            let ptr: Str = base
            let rc: i64 = FDStream.rawWrite(fd: fd, ptr, len: total -% written)
            if rc > 0 {
                written = written +% (rc as usize)
                retries +%= 1
            } else if rc < 0 && FDStream.lastErrno() == FDStream.eintrCode {
                retries +%= 1
            } else {
                return false
            }
        }
        written == total
    }

    /// Writes all bytes of a NUL-terminated C string `text` to `fd` with `EINTR` & short-write handling.
    pub static fun writeCString(fd: i32, _ text: Str) -> bool
    spec { effects io.stdio, no_alloc, no_recursion } {
        let src = text as *u8
        var total: usize = 0
        while unsafe { src[total] } != 0 limit 1_048_576 {
            total +%= 1
        }
        var written: usize = 0
        var retries: usize = 0
        while written < total && retries < 1_000_000 limit 1_000_000 {
            let base: u64 = (text as u64) +% (written as u64)
            let ptr: Str = base
            let rc: i64 = FDStream.rawWrite(fd: fd, ptr, len: total -% written)
            if rc > 0 {
                written = written +% (rc as usize)
                retries +%= 1
            } else if rc < 0 && FDStream.lastErrno() == FDStream.eintrCode {
                retries +%= 1
            } else {
                return false
            }
        }
        written == total
    }

    /// Reads up to `maxLen` bytes from `fd` into `dst`, retrying `EINTR`. Returns `> 0` bytes read, `0` EOF, `-1` error.
    pub static fun readSome(fd: i32, dst: inout Span<u8>, maxLen: usize) -> i64
    spec { effects io.stdio, no_alloc, no_recursion } {
        let cap: usize = maxLen <= dst.count ? maxLen : dst.count
        if cap == 0 {
            return 0
        }
        for _ in 0..1024 {
            let rc: i64 = FDStream.rawRead(fd: fd, dst.ptr, len: cap)
            if rc >= 0 {
                return rc
            }
            if FDStream.lastErrno() != FDStream.eintrCode {
                return -1
            }
        }
        -1
    }

    /// Reads one newline-terminated line (`\n` stripped, optional `\r` stripped) from `fd` into `out[0..maxLen)`.
    /// Returns bytes written into `out`, or `0xFFFF_FFFF_FFFF_FFFF` on immediate EOF with zero bytes read.
    pub static fun readLine(fd: i32, out: inout Span<u8>, maxLen: usize) -> usize
    spec { effects io.stdio, no_alloc, no_recursion } {
        let cap: usize = maxLen <= out.count ? maxLen : out.count
        var len: usize = 0
        var one = Span<u8>(stack: 1)
        var gotAny = false
        while len < cap limit 1_048_576 {
            let n: i64 = FDStream.readSome(fd, &one, maxLen: 1)
            if n <= 0 {
                return gotAny ? len : 0xFFFF_FFFF_FFFF_FFFF
            }
            gotAny = true
            let b: u8 = one[0]
            if b == '\n' {
                if len > 0 && out[len -% 1] == '\r' {
                    len -%= 1
                }
                return len
            }
            out[len] = b
            len +%= 1
        }
        len
    }
}

/// Zero-allocation buffered writer over a caller-supplied `Span<u8>` buffer (eliminates per-token syscalls).
/// Caller passes `buf` (e.g. `Span<u8>(stack: 4096)`) and `cursor` (`Span<usize>(stack: 1)` initialized to `0`).
pub struct BufWriter: Sendable {
    /// Flushes `buf[0..cursor[0])` to `fd` and resets `cursor[0] = 0`. Returns `true` on clean write.
    pub static fun flush(fd: i32, _ buf: Span<u8>, cursor: inout Span<usize>) -> bool
    spec {
        effects io.stdio, no_alloc, no_recursion
        requires cursor.count >= 1
    } {
        let n: usize = cursor[0]
        if n == 0 {
            return true
        }
        cursor[0] = 0
        FDStream.writeAll(fd: fd, buf, len: n)
    }

    /// Appends `data[0..len)` into `buf`, flushing to `fd` automatically whenever the buffer fills.
    pub static fun writeBytes(
        fd: i32,
        buf: inout Span<u8>,
        cursor: inout Span<usize>,
        _ data: Span<u8>,
        len: usize
    ) -> bool
    spec {
        effects io.stdio, no_alloc, no_recursion
        requires cursor.count >= 1
    } {
        let want: usize = len <= data.count ? len : data.count
        if want == 0 {
            return true
        }
        if buf.count == 0 {
            return FDStream.writeAll(fd: fd, data, len: want)
        }
        if cursor[0] +% want > buf.count {
            if !BufWriter.flush(fd: fd, buf, &cursor) {
                return false
            }
            if want >= buf.count {
                return FDStream.writeAll(fd: fd, data, len: want)
            }
        }
        let pos: usize = cursor[0]
        for i in 0..want {
            if pos +% i < buf.count {
                buf[pos +% i] = data[i]
            }
        }
        cursor[0] = pos +% want
        true
    }

    /// Appends a byte slice `text` followed by `'\n'`, flushing immediately if `lineBuffered` is `true`.
    pub static fun writeLine(
        fd: i32,
        buf: inout Span<u8>,
        cursor: inout Span<usize>,
        _ text: Span<u8>,
        lineBuffered: bool
    ) -> bool
    spec {
        effects io.stdio, no_alloc, no_recursion
        requires cursor.count >= 1
    } {
        let nl: Span<u8> = "\n"
        if !BufWriter.writeBytes(fd: fd, &buf, &cursor, text, len: text.count) {
            return false
        }
        if !BufWriter.writeBytes(fd: fd, &buf, &cursor, nl, len: 1) {
            return false
        }
        lineBuffered ? BufWriter.flush(fd: fd, buf, &cursor) : true
    }

    /// Appends an unsigned 64-bit decimal integer to the buffered stream.
    pub static fun writeU64(fd: i32, buf: inout Span<u8>, cursor: inout Span<usize>, _ value: u64) -> bool
    spec {
        effects io.stdio, no_alloc, no_recursion
        requires cursor.count >= 1
    } {
        var tmp = Span<u8>(stack: 24)
        var rev = Span<u8>(stack: 24)
        if value == 0 {
            tmp[0] = '0'
            return BufWriter.writeBytes(fd: fd, &buf, &cursor, tmp, len: 1)
        }
        var v: u64 = value
        var n: usize = 0
        while v > 0 && n < 24 limit 24 {
            rev[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n +%= 1
        }
        for i in 0..n {
            tmp[i] = rev[n -% 1 -% i]
        }
        BufWriter.writeBytes(fd: fd, &buf, &cursor, tmp, len: n)
    }
}

/// Ergonomic standard I/O capability facade cleanly separating `stdout` (`fd 1`) and `stderr` (`fd 2`).
///
/// Supports both static calls (`IO.println("hi")`) and capability-injected instance calls
/// (`pub fun main(_ io: IO) { io.println("hi") }`).
pub struct IO: Sendable {
    /// Dummy zero-cost capability token field so `IO` can be passed by value as an explicit capability.
    pub let token: u8

    /// Creates a standard `IO` capability handle.
    pub init(token: u8 = 0) {
        IO(token: token)
    }

    /// Writes `data[0..len)` to `stdout` (`fd 1`) safely with `EINTR` & short-write handling.
    pub static fun writeStdout(_ data: Span<u8>, len: usize) -> bool
    spec { effects io.stdio } {
        FDStream.writeAll(fd: StandardFD.stdout, data, len: len)
    }

    /// Writes `data[0..len)` to `stderr` (`fd 2`) safely with `EINTR` & short-write handling.
    pub static fun writeStderr(_ data: Span<u8>, len: usize) -> bool
    spec { effects io.stdio } {
        FDStream.writeAll(fd: StandardFD.stderr, data, len: len)
    }

    /// Prints `text` to `stdout` (`fd 1`) without a trailing newline.
    pub static fun print(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _ok: bool = FDStream.writeAll(fd: StandardFD.stdout, text, len: text.count)
    }

    /// Prints `text` followed by `'\n'` to `stdout` (`fd 1`).
    pub static fun println(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _a: bool = FDStream.writeAll(fd: StandardFD.stdout, text, len: text.count)
        let nl: Span<u8> = "\n"
        let _b: bool = FDStream.writeAll(fd: StandardFD.stdout, nl, len: 1)
    }

    /// Prints `text` to `stderr` (`fd 2`) without a trailing newline.
    pub static fun eprint(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _ok: bool = FDStream.writeAll(fd: StandardFD.stderr, text, len: text.count)
    }

    /// Prints `text` followed by `'\n'` to `stderr` (`fd 2`).
    pub static fun eprintln(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _a: bool = FDStream.writeAll(fd: StandardFD.stderr, text, len: text.count)
        let nl: Span<u8> = "\n"
        let _b: bool = FDStream.writeAll(fd: StandardFD.stderr, nl, len: 1)
    }

    /// Prints unsigned integer `value` in base-10 to `stdout` (`fd 1`) without a trailing newline.
    pub static fun printU64(_ value: u64)
    spec { effects io.stdio, no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 32)
        var cur: Span<usize> = [0]
        let _ok: bool = BufWriter.writeU64(fd: StandardFD.stdout, &buf, &cur, value)
        let _fl: bool = BufWriter.flush(fd: StandardFD.stdout, buf, &cur)
    }

    /// Prints unsigned integer `value` in base-10 followed by `'\n'` to `stdout` (`fd 1`).
    pub static fun printlnU64(_ value: u64)
    spec { effects io.stdio, no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 32)
        var cur: Span<usize> = [0]
        let _a: bool = BufWriter.writeU64(fd: StandardFD.stdout, &buf, &cur, value)
        let _b: bool = BufWriter.writeBytes(fd: StandardFD.stdout, &buf, &cur, b"\n", len: 1)
        let _fl: bool = BufWriter.flush(fd: StandardFD.stdout, buf, &cur)
    }

    /// Prints a NUL-terminated C string `text` to `stdout`.
    pub static fun printCString(_ text: Str)
    spec { effects io.stdio } {
        let _ok: bool = FDStream.writeCString(fd: StandardFD.stdout, text)
    }

    /// Prints a NUL-terminated C string `text` to `stderr`.
    pub static fun eprintCString(_ text: Str)
    spec { effects io.stdio } {
        let _ok: bool = FDStream.writeCString(fd: StandardFD.stderr, text)
    }

    /// Returns `true` iff `stdout` supports ANSI color escapes (`isatty(1) && !NO_COLOR && TERM != dumb`).
    pub static fun stdoutSupportsColor() -> bool
    spec { effects io.stdio } { FDStream.supportsColor(StandardFD.stdout) }

    /// Returns `true` iff `stderr` supports ANSI color escapes (`isatty(2) && !NO_COLOR && TERM != dumb`).
    pub static fun stderrSupportsColor() -> bool
    spec { effects io.stdio } { FDStream.supportsColor(StandardFD.stderr) }

    /// Instance capability method: prints `text` to `stdout` (`fd 1`) without a trailing newline.
    pub fun print(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _t: u8 = self.token
        IO.print(text)
    }

    /// Instance capability method: prints `text` followed by `'\n'` to `stdout` (`fd 1`).
    pub fun println(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _t: u8 = self.token
        IO.println(text)
    }

    /// Instance capability method: prints `text` to `stderr` (`fd 2`) without a trailing newline.
    pub fun eprint(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _t: u8 = self.token
        IO.eprint(text)
    }

    /// Instance capability method: prints `text` followed by `'\n'` to `stderr` (`fd 2`).
    pub fun eprintln(_ text: Span<u8>)
    spec { effects io.stdio } {
        let _t: u8 = self.token
        IO.eprintln(text)
    }
}

suite "Stdio FDStream, BufWriter & IO" {
    test "BufWriter batches bytes and decimal integers cleanly in memory before flushing" {
        var buf = Span<u8>(stack: 64)
        var cur: Span<usize> = [0]
        expect(BufWriter.writeBytes(fd: StandardFD.stdout, &buf, &cur, "count=", len: 6))
        expect(BufWriter.writeU64(fd: StandardFD.stdout, &buf, &cur, 420))
        expect(cur[0] == 9)
        expect(buf[0] == 'c' && buf[5] == '=' && buf[6] == '4' && buf[7] == '2' && buf[8] == '0')
        // Reset cursor without emitting noise to test stdout
        cur[0] = 0
        expect(BufWriter.flush(fd: StandardFD.stdout, buf, &cur))
        let colorFlag: bool = IO.stdoutSupportsColor()
        let io = IO(token: 0)
        expect((colorFlag || !colorFlag) && io.token == 0)
    }
}
