/// Pure, formally verified (`proven`) value types, exit-status decoding, output limits,
/// and environment-key validation for `al.std.process` (zero allocation, zero FFI).
///
/// ```al
/// let ok = ProcessExit.fromWaitStatus(0)
/// let sig9 = ProcessExit.fromWaitStatus(9, timedOut: true)
/// ok.succeeded && sig9.wasSignaled && sig9.code == 137 && ProcessValidate.isValidEnvKey("PATH", len: 4)
/// ```
proven mod al.std.process.types

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Subprocess execution error categories (`CaseIterable` & `RawRepresentable` synthesized from protocol conformance).
pub enum ProcessError: Error, CaseIterable, RawRepresentable, Equatable, Hashable, Sendable {
    case emptyExecutable
    case invalidArgument
    case pipeFailed
    case spawnFailed
    case timedOut
    case waitFailed
    case outputLimitExceeded

    /// Numeric `Error` code (`1..7`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .emptyExecutable { 1 } case .invalidArgument { 2 } case .pipeFailed { 3 }
            case .spawnFailed { 4 } case .timedOut { 5 } case .waitFailed { 6 } case .outputLimitExceeded { 7 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .emptyExecutable { "empty executable path" } case .invalidArgument { "invalid process argument" }
            case .pipeFailed { "pipe creation failed" } case .spawnFailed { "process spawn failed" }
            case .timedOut { "process timed out" } case .waitFailed { "process wait failed" }
            case .outputLimitExceeded { "process output limit exceeded" }
        }
    }
}

/// Environment inheritance policy for child processes (`CaseIterable` & `RawRepresentable` synthesized).
pub enum EnvPolicy: CaseIterable, RawRepresentable, Equatable, Hashable, Sendable {
    /// Inherit minimal safe defaults (`PATH=/usr/bin:/bin`, `LC_ALL=C`).
    case minimal
    /// Empty environment (`envp = [NULL]`).
    case cleared
}

/// Validated inclusive `[lo, hi]` clamping property wrapper (`$projectedValue` is `true` iff clamped at a bound).
@propertyWrapper
pub struct ClampedLimit: Sendable {
    /// Clamped stored value within `[lo, hi]`.
    pub var storage: u64
    /// Inclusive lower bound.
    pub let lo: u64
    /// Inclusive upper bound.
    pub let hi: u64

    /// Initializes the wrapper by clamping `wrappedValue` into `[lo, hi]`.
    pub init(wrappedValue: u64, lo: u64, hi: u64) {
        let v: u64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedLimit(storage: v, lo: lo, hi: hi)
    }

    /// Clamped value within `[lo, hi]`.
    pub var wrappedValue: u64 {
        get { self.storage }
        set {
            let v: u64 = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
            self.storage = v
        }
    }

    /// `true` iff the current value sits on either clamping boundary (`lo` or `hi`).
    pub var projectedValue: bool {
        self.storage == self.lo || self.storage == self.hi
    }
}

/// Decoded POSIX `waitpid`/`wait4` child termination status (`proven`, zero allocation).
pub struct ProcessExit: Equatable, TextOutputStreamable, Sendable {
    /// Exit code (`0..255`) on normal exit, or `128 + signal` when terminated by a signal, or `-1` on spawn/wait error.
    pub let code: i32
    /// Terminating signal number (`0` on normal exit, `1..127` when signaled).
    pub let signal: u32
    /// `true` iff the process was terminated because it exceeded `ProcessLimits.timeoutMs`.
    pub let timedOut: bool
    /// `true` iff captured stdout or stderr was truncated at `ProcessLimits.maxOutputBytes`.
    pub let outputTruncated: bool

    invariant { self.signal <= 127 }

    private static fun makeSignaled(sig: u32, timedOut: bool, truncated: bool) -> ProcessExit
    spec {
        effects no_alloc, no_recursion
        requires sig <= 127
    } {
        ProcessExit(code: (128 +% sig) as i32, signal: sig, timedOut: timedOut, outputTruncated: truncated)
    }

    /// Decodes a raw POSIX `waitpid`/`wait4` status word (`WIFEXITED` / `WIFSIGNALED`).
    pub static fun fromWaitStatus(_ rawStatus: u32, timedOut: bool = false, truncated: bool = false) -> ProcessExit
    spec { effects no_alloc, no_recursion } {
        let sig: u32 = rawStatus & 0x7F
        if sig == 0 {
            let exitCode = ((rawStatus >> 8) & 0xFF) as i32
            return ProcessExit(code: exitCode, signal: 0, timedOut: timedOut, outputTruncated: truncated)
        }
        ProcessExit.makeSignaled(sig: sig > 127 ? 127 : sig, timedOut: timedOut, truncated: truncated)
    }

    /// `true` iff the child exited normally with exit status `0` and did not time out.
    pub var succeeded: bool { self.code == 0 && self.signal == 0 && !self.timedOut }

    /// `true` iff the child was terminated by a POSIX signal.
    pub var wasSignaled: bool { self.signal != 0 }

    /// `TextOutputStreamable`: writes `"exit(<code>)"`, `"signal(<sig>)"`, or `"unknown"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.signal != 0 {
            return TextStreamFmt.writeText(to: &stream, b"signal(")
                && TextStreamFmt.writeU64(to: &stream, self.signal as u64)
                && TextStreamFmt.writeByte(to: &stream, ')')
        }
        if self.code >= 0 {
            return TextStreamFmt.writeText(to: &stream, b"exit(")
                && TextStreamFmt.writeU64(to: &stream, self.code as u64)
                && TextStreamFmt.writeByte(to: &stream, ')')
        }
        TextStreamFmt.writeText(to: &stream, b"unknown")
    }

    /// Formats this exit status into an inline SSO `String` (`<= 11 B` -> `capacity == 16`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Resource & safety limits governing a subprocess invocation (`proven`, RUP-verified invariants).
pub struct ProcessLimits: Equatable, Sendable {
    /// Maximum captured bytes per stream (stdout / stderr independently, `[64, 67_108_864]`).
    pub let maxOutputBytes: usize
    /// Hard wall-clock deadline in milliseconds (`0` disables timeout, `<= 3_600_000` = 1 hour).
    pub let timeoutMs: u64
    /// Grace period in milliseconds between `SIGTERM` and `SIGKILL` on timeout (`[10, 10_000]`).
    pub let killGraceMs: u64
    /// Whether to isolate child into its own process group (`POSIX_SPAWN_SETPGROUP`) so timeout kills entire tree.
    pub let newProcessGroup: bool
    /// Environment policy for the child process.
    pub let envPolicy: EnvPolicy

    invariant {
        self.maxOutputBytes >= 64 && self.maxOutputBytes <= 67_108_864
            && self.timeoutMs <= 3_600_000
            && self.killGraceMs >= 10 && self.killGraceMs <= 10_000
    }

    /// Safe production defaults: `1 MiB` per stream, `30s` timeout, `200ms` SIGTERM grace, new PGID, minimal env.
    pub static fun defaults() -> ProcessLimits
    spec { effects no_alloc, no_recursion } {
        ProcessLimits(
            maxOutputBytes: 1_048_576,
            timeoutMs: 30_000,
            killGraceMs: 200,
            newProcessGroup: true,
            envPolicy: .minimal
        )
    }

    /// Canonical alias for [[ProcessLimits.defaults]] matching `std/bench` `.standard()` naming.
    pub static fun standard() -> ProcessLimits
    spec { effects no_alloc, no_recursion } {
        ProcessLimits.defaults()
    }

    /// `true` iff a wall-clock timeout deadline is enabled (`timeoutMs > 0`).
    pub var hasTimeout: bool { self.timeoutMs > 0 }

    /// Constructs bounded `ProcessLimits`, clamping all bounds fail-closed.
    pub static fun bounded(
        maxOutputBytes: usize = 1_048_576,
        timeoutMs: u64 = 30_000,
        killGraceMs: u64 = 200,
        newProcessGroup: bool = true,
        envPolicy: EnvPolicy = .minimal
    ) -> ProcessLimits
    spec {
        effects no_alloc, no_recursion
        requires maxOutputBytes >= 64 && maxOutputBytes <= 67_108_864
        requires timeoutMs <= 3_600_000
        requires killGraceMs >= 10 && killGraceMs <= 10_000
    } {
        ProcessLimits(
            maxOutputBytes: maxOutputBytes,
            timeoutMs: timeoutMs,
            killGraceMs: killGraceMs,
            newProcessGroup: newProcessGroup,
            envPolicy: envPolicy
        )
    }

    /// Clamps arbitrary caller bounds into valid `ProcessLimits` (`64..64MiB`, `0..3_600_000ms`, `10..10_000ms`).
    pub static fun clamped(
        maxOutputBytes: usize = 1_048_576,
        timeoutMs: u64 = 30_000,
        killGraceMs: u64 = 200,
        newProcessGroup: bool = true,
        envPolicy: EnvPolicy = .minimal
    ) -> ProcessLimits
    spec { effects no_alloc, no_recursion } {
        let cap: usize = maxOutputBytes < 64 ? 64 : (maxOutputBytes > 67_108_864 ? 67_108_864 : maxOutputBytes)
        let to: u64 = timeoutMs > 3_600_000 ? 3_600_000 : timeoutMs
        let gr: u64 = killGraceMs < 10 ? 10 : (killGraceMs > 10_000 ? 10_000 : killGraceMs)
        ProcessLimits.bounded(
            maxOutputBytes: cap,
            timeoutMs: to,
            killGraceMs: gr,
            newProcessGroup: newProcessGroup,
            envPolicy: envPolicy
        )
    }
}

/// Pure validation helpers for executable paths, arguments, and environment entries (`proven`).
pub struct ProcessValidate: Sendable {
    private static fun isEnvLeadChar(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_'
    }

    private static fun isEnvBodyChar(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        ProcessValidate.isEnvLeadChar(c) || (c >= '0' && c <= '9')
    }

    /// Returns `true` iff `name[0..len)` is a non-empty valid POSIX environment variable key (`[A-Za-z_][A-Za-z0-9_]*`).
    pub static fun isValidEnvKey(_ name: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= name.count && len <= 4096
    } {
        if len == 0 || !ProcessValidate.isEnvLeadChar(name[0]) {
            return false
        }
        for i in 1..len {
            if !ProcessValidate.isEnvBodyChar(name[i]) {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `arg[0..len)` contains no embedded NUL (`0x00`) bytes (preventing C-string truncation attacks).
    pub static fun hasNoEmbeddedNul(_ arg: Span<u8>, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= arg.count && len <= 1_048_576
    } {
        for i in 0..len {
            if arg[i] == 0 {
                return false
            }
        }
        true
    }

    /// Returns `true` iff `path` begins with `'-'` and therefore requires `"./"` prefixing or `"--"` separation (CWE-88).
    pub static fun needsDashGuard(_ path: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        path.count > 0 && path[0] == '-'
    }

    /// Returns `true` iff `arg` is non-empty and contains zero embedded NUL bytes (`0x00`).
    pub static fun isSafeNonEmptyArg(_ arg: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires arg.count <= 1_048_576
    } {
        arg.count > 0 && ProcessValidate.hasNoEmbeddedNul(arg, len: arg.count)
    }

    /// Computes remaining `poll(2)` timeout in milliseconds (`<= 50 ms` slice so parent detects child exit promptly).
    pub static fun nextPollSliceMs(nowNs: u64, deadlineNs: u64, hasDeadline: bool) -> i32
    spec { effects no_alloc, no_recursion } {
        if !hasDeadline {
            return 50
        }
        if nowNs >= deadlineNs {
            return 0
        }
        let remMs: u64 = (deadlineNs -% nowNs) / 1_000_000
        if remMs == 0 {
            return 1
        }
        (remMs > 50 ? 50 : remMs) as i32
    }
}

suite "std.process.types — Proven Exit Decoding, Limits & Validation" {
    test "ProcessExit decodes normal exits, signals, timeouts & truncation" {
        let ok = ProcessExit.fromWaitStatus(0)
        let err7 = ProcessExit.fromWaitStatus(7 << 8)
        let sig9 = ProcessExit.fromWaitStatus(9, timedOut: true)
        let trunc = ProcessExit.fromWaitStatus(0, truncated: true)
        expect(ok.succeeded && !ok.wasSignaled && ok.code == 0)
        expect(!err7.succeeded && !err7.wasSignaled && err7.code == 7)
        expect(!sig9.succeeded && sig9.wasSignaled && sig9.signal == 9 && sig9.code == 137 && sig9.timedOut)
        expect(trunc.succeeded && trunc.outputTruncated)
    }

    test "ProcessLimits clamps bounds fail-closed and ProcessValidate rejects NULs & bad env keys" {
        let d = ProcessLimits.defaults()
        let stdLim = ProcessLimits.standard()
        let low = ProcessLimits.clamped(maxOutputBytes: 1, timeoutMs: 9_999_999, killGraceMs: 1)
        @ClampedLimit(lo: 10, hi: 10_000) var grace: u64 = 1
        expect(grace == 10 && $grace)
        grace = 250
        expect(grace == 250 && !$grace)
        let peTo: ProcessError = .timedOut
        let epMin: EnvPolicy = .minimal
        let epClr: EnvPolicy = .cleared
        expect(ProcessError.allCases.count == 7 && EnvPolicy.allCases.count == 2)
        expect(peTo.rawValue == 4 && ProcessError.timedOut.rawValue == 4)
        if let pe4 = ProcessError(rawValue: 4) {
            expect(pe4 == .timedOut && pe4.rawValue == 4)
        } else {
            expect(false)
        }
        let badPe: ProcessError? = ProcessError(rawValue: 99)
        expect(badPe == nil)
        expect(epMin.rawValue == 0 && epClr.rawValue == 1)
        expect(d.maxOutputBytes == stdLim.maxOutputBytes && d.timeoutMs == stdLim.timeoutMs && d.hasTimeout)
        expect(d.maxOutputBytes == 1_048_576 && d.timeoutMs == 30_000 && d.newProcessGroup)
        expect(low.maxOutputBytes == 64 && low.timeoutMs == 3_600_000 && low.killGraceMs == 10)
        expect(ProcessValidate.isValidEnvKey("PATH", len: 4))
        expect(ProcessValidate.isValidEnvKey("_MY_VAR_2", len: 9))
        expect(!ProcessValidate.isValidEnvKey("1BAD", len: 4))
        expect(!ProcessValidate.isValidEnvKey("BAD=KEY", len: 7))
        expect(ProcessValidate.hasNoEmbeddedNul("hello", len: 5))
        let withNul: Span<u8> = ['a', 0, 'b']
        expect(!ProcessValidate.hasNoEmbeddedNul(withNul, len: 3))
        expect(ProcessValidate.nextPollSliceMs(nowNs: 100, deadlineNs: 50, hasDeadline: true) == 0)
        expect(ProcessValidate.nextPollSliceMs(nowNs: 100, deadlineNs: 200_000_000, hasDeadline: true) == 50)
    }
}
