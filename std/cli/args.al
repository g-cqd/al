/// Safe zero-allocation CLI argument cursor (`ArgCursor`, inspired by Apple's `swift-argument-parser` + Rust `clap`).
///
/// Wraps POSIX `argc`/`argv` into Swift-idiomatic [[Substring]] views with zero `unsafe` in caller code,
/// supporting `--flag`, `-f`, `--opt=value`, `--opt value`, `--` end-of-options passthrough, typed
/// `u64`/`i64` option decoding, and Levenshtein typo suggestions (`Did you mean '--rounds'?`).
///
/// ```al
/// var argv: Span<u64> = ["al" as u64, "build" as u64, "--release" as u64]
/// var cur = ArgCursor(argc: 3, argv: argv.ptr, startIndex: 1)
/// cur.programName == "al" && cur.next() == "build" && cur.matchFlag("--release", short: "") && cur.isAtEnd
/// ```
proven mod al.std.cli.args

use al.std.io.stdio
use al.std.text.substring
use al.std.text.text_stream

/// Parsed token category yielded by [[ArgCursor]] for one CLI argument.
pub enum ArgKind: u32 {
    /// End of arguments reached.
    case end = 0
    /// Positional argument (or argument appearing after `--`).
    case positional = 1
    /// Long or short option/flag (e.g. `--rounds`, `--rounds=21`, `-n`).
    case option = 2
}

/// Safe, zero-allocation cursor over POSIX `(argc, argv)` yielding [[Substring]] tokens.
pub struct ArgCursor: Sendable {
    /// Total argument count (`argc`).
    pub let argc: i32
    /// Raw POSIX `argv` address (encapsulated so callers never touch `UnsafeRawBuffer.argvAt`).
    let argvAddr: u64
    /// Current cursor index (`starts at 1` to skip `argv[0]`).
    pub var index: i32
    /// `true` once a standalone `--` end-of-options terminator has been consumed.
    pub var pastTerminator: bool

    /// Creates an [[ArgCursor]] starting at `startIndex` (default `1` to skip program name `argv[0]`).
    pub init(argc: i32, argv: Str, startIndex: i32 = 1) {
        Self(argc: argc, argvAddr: argv as u64, index: startIndex, pastTerminator: false)
    }

    /// Program invocation path (`argv[0]`) as a [[Substring]].
    pub var programName: Substring {
        if self.argc > 0 && self.argvAddr != 0 {
            let raw: Str = unsafe { UnsafeRawBuffer.argvAt(self.argvAddr as Str, at: 0) }
            return Substring.fromCString(raw)
        }
        Substring.empty
    }

    /// `true` when no further arguments remain.
    pub var isAtEnd: bool { self.index >= self.argc }

    /// Remaining argument count from `index` to `argc`.
    pub var remainingCount: i32 { self.argc > self.index ? (self.argc -% self.index) : 0 }

    /// Returns the raw C string at `at` (for POSIX FFI calls like `open`/`posix_spawn` needing NUL termination).
    pub fun rawAt(_ at: i32) -> Str {
        if at >= 0 && at < self.argc && self.argvAddr != 0 {
            return unsafe { UnsafeRawBuffer.argvAt(self.argvAddr as Str, at: at as u64) }
        }
        ""
    }

    /// Returns `argv[at]` as a safe [[Substring]] (`.empty` if out of bounds).
    pub fun at(_ at: i32) -> Substring {
        if at >= 0 && at < self.argc && self.argvAddr != 0 {
            let raw: Str = unsafe { UnsafeRawBuffer.argvAt(self.argvAddr as Str, at: at as u64) }
            return Substring.fromCString(raw)
        }
        Substring.empty
    }

    /// Peeks the current argument without advancing the cursor.
    pub fun peek() -> Substring { self.at(self.index) }

    /// Advances and returns the next argument as a [[Substring]] (`.empty` at end).
    pub mutating fun next() -> Substring {
        if self.index >= self.argc {
            return Substring.empty
        }
        let s: Substring = self.at(self.index)
        self.index +%= 1
        s
    }

    /// If the current argument is `--`, consumes it, sets `pastTerminator = true`, and returns `true`.
    pub mutating fun consumeTerminator() -> bool {
        if self.pastTerminator {
            return false
        }
        if self.peek() == "--" {
            self.pastTerminator = true
            self.index +%= 1
            return true
        }
        false
    }

    /// Returns `true` and consumes the current argument if it matches boolean flag `longName` or `shortName`
    /// (unless `pastTerminator` is active).
    pub mutating fun matchFlag(_ longName: Span<u8>, short shortName: Span<u8>) -> bool {
        if self.pastTerminator || self.isAtEnd {
            return false
        }
        let cur: Substring = self.peek()
        let hitLong: bool = longName.count > 0 && cur == longName
        let hitShort: bool = shortName.count > 0 && cur == shortName
        if hitLong || hitShort {
            self.index +%= 1
            return true
        }
        false
    }

    /// Matches `--key=value` or `--key value` (or short `-k value`), returning the value [[Substring]]
    /// and advancing past both option and value; returns `.empty` with `matched[0] = 0` when not matched.
    pub mutating fun matchOption(
        _ longName: Span<u8>,
        short shortName: Span<u8>,
        matched: inout Span<u8>
    ) -> Substring {
        matched[0] = 0
        if self.pastTerminator || self.isAtEnd {
            return Substring.empty
        }
        let cur: Substring = self.peek()
        // Case 1: `--key=value`
        if longName.count > 0 && cur.hasPrefix(longName) && cur.count > longName.count && cur.byteAt(longName.count) == '=' {
            matched[0] = 1
            self.index +%= 1
            return cur.dropFirst(longName.count +% 1)
        }
        // Case 2: `--key value` or `-k value`
        let hitLong: bool = longName.count > 0 && cur == longName
        let hitShort: bool = shortName.count > 0 && cur == shortName
        if hitLong || hitShort {
            matched[0] = 1
            self.index +%= 1
            if !self.isAtEnd {
                return self.next()
            }
            return Substring.empty
        }
        Substring.empty
    }

    /// Matches an unsigned integer option (`--rounds 21`, `--rounds=21`, `-n 50`) and writes it into `outVal[0]`.
    pub mutating fun matchU64Option(
        _ longName: Span<u8>,
        short shortName: Span<u8>,
        fallback: u64,
        outVal: inout Span<u64>
    ) -> bool {
        var hit = Span<u8>(stack: 1)
        let raw: Substring = self.matchOption(longName, short: shortName, &hit)
        if hit[0] == 0 {
            return false
        }
        outVal[0] = raw.parseUInt64(fallback: fallback)
        true
    }
}

/// Prints standardized `swift-argument-parser`-style diagnostics to `stderr` (`fd 2`).
pub struct CLIDiagnostics: Sendable {
    /// Emits `error: <message>\n` to `stderr`.
    pub static fun printError(_ message: Span<u8>)
    spec { effects io.stdio } {
        IO.eprintln("error: \(message)")
    }

    /// Emits `error: unknown option '<unknown>'\n` + optional `hint: did you mean '<suggestion>'?\n` to `stderr`.
    pub static fun printUnknownOption(_ unknown: Substring, suggestion: Substring)
    spec { effects io.stdio } {
        IO.eprintln("error: unknown option '\(unknown)'")
        if !suggestion.isEmpty && unknown.editDistance(suggestion) <= 2 {
            IO.eprintln("hint: did you mean '\(suggestion)'?")
        }
    }

    /// Streams `error: <message>\n` into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc or `String`).
    pub static fun writeError(to stream: inout some TextOutputStream, _ message: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"error: ")
            && TextStreamFmt.writeLine(to: &stream, message)
    }

    private static fun writeSub(to stream: inout some TextOutputStream, _ s: Substring) -> bool
    spec { effects no_alloc, no_recursion } {
        if s.count == 0 || s.address == 0 { return true }
        let sp: Span<u8> = unsafe { Span(s.address as *u8, count: s.count) }
        TextStreamFmt.writeText(to: &stream, sp)
    }

    /// Streams `error: unknown option '<unknown>'\n` + optional Levenshtein `hint: did you mean '<suggestion>'?\n`
    /// into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc or `String`).
    pub static fun writeUnknownOption(
        to stream: inout some TextOutputStream, _ unknown: Substring, suggestion: Substring
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"error: unknown option '")
            && CLIDiagnostics.writeSub(to: &stream, unknown)
            && TextStreamFmt.writeText(to: &stream, b"'\n")
        if !okHead { return false }
        if !suggestion.isEmpty && unknown.editDistance(suggestion) <= 2 {
            return TextStreamFmt.writeText(to: &stream, b"hint: did you mean '")
                && CLIDiagnostics.writeSub(to: &stream, suggestion)
                && TextStreamFmt.writeText(to: &stream, b"'?\n")
        }
        true
    }
}

suite "ArgCursor & CLIDiagnostics Option Parsing" {
    test "parses --key=val, --key val, short options, flags, and -- passthrough cleanly" {
        var argvPtrs: Span<u64> = [
            "al-bench" as u64, "self" as u64, "--rounds=21" as u64, "-n" as u64,
            "50" as u64, "--json" as u64, "--" as u64, "--not-a-flag" as u64
        ]
        var cur = ArgCursor(argc: 8, argv: argvPtrs.ptr, startIndex: 1)

        let prog: Substring = cur.programName
        expect(prog == "al-bench")
        let sub: Substring = cur.next()
        expect(sub == "self")

        var rounds: Span<u64> = [0]
        var count: Span<u64> = [0]
        expect(cur.matchU64Option("--rounds", short: "", fallback: 11, &rounds) && rounds[0] == 21)
        expect(cur.matchU64Option("--requests", short: "-n", fallback: 10, &count) && count[0] == 50)
        expect(cur.matchFlag("--json", short: ""))
        expect(cur.consumeTerminator() && cur.pastTerminator)
        expect(!cur.matchFlag("--not-a-flag", short: ""))
        let posArg: Substring = cur.next()
        expect(posArg == "--not-a-flag")
        expect(cur.isAtEnd)
    }

    test "parses cmd flags, --alloc-interpose path, and -- command passthrough without confusion" {
        var argvPtrs: Span<u64> = [
            "al-bench" as u64, "cmd" as u64, "--warmup" as u64, "1" as u64,
            "--rounds" as u64, "5" as u64, "--alloc-interpose" as u64, "/tmp/lib.dylib" as u64,
            "--" as u64, "/tmp/ext" as u64
        ]
        var cur = ArgCursor(argc: 10, argv: argvPtrs.ptr, startIndex: 2)
        var w: u64 = 0
        var r: u64 = 0
        var libIdx: u64 = 0
        var cmdIdx: u64 = 0
        var tmp = Span<u64>(stack: 1)
        while !cur.isAtEnd limit 32 {
            if cur.consumeTerminator() {
                continue
            }
            if cur.matchU64Option("--warmup", short: "-w", fallback: 2, &tmp) {
                w = tmp[0]
            } else if cur.matchU64Option("--rounds", short: "-r", fallback: 9, &tmp) {
                r = tmp[0]
            } else if cur.matchFlag("--alloc-interpose", short: "") {
                if !cur.isAtEnd {
                    libIdx = cur.index as u64
                    let _v: Substring = cur.next()
                }
            } else {
                if cmdIdx == 0 {
                    cmdIdx = cur.index as u64
                }
                let _p: Substring = cur.next()
            }
        }
        expect(w == 1 && r == 5 && libIdx == 7 && cmdIdx == 9)
    }
}
