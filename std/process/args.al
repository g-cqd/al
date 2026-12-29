/// Zero-allocation CLI argument helpers (`al.std.process.args`) (`proven`).
///
/// Wraps `(argc: i32, argv: Str)` from `pub fun main(argc: i32, argv: Str) -> i32` using typed
/// `*u64` / `*u8` pointers so standalone `al` CLI binaries parse positional args and `--flag`
/// options cleanly without any C wrapper.
proven mod al.std.process.args

use al.std.text.substring
use al.std.text.text_stream

/// Stateless zero-allocation CLI argument parser over `(argc, argv)`.
pub struct ProcessArgs: Sendable {
    /// Returns the number of arguments (`0` if `argc <= 0`).
    pub static fun count(argc: i32) -> usize
    spec { effects no_alloc, no_recursion } {
        argc > 0 ? (argc as usize) : 0
    }

    /// Returns the `index`-th C-string argument from `argv`, or `""` if out of bounds.
    pub static fun at(argc: i32, _ argv: Str, index: usize) -> Str
    spec { effects no_alloc, no_recursion } {
        let n: usize = ProcessArgs.count(argc: argc)
        guard index < n && (argv as u64) != 0 else { return "" }
        let ptrs = argv as *u64
        let raw: u64 = ptrs[index]
        raw != 0 ? (raw as Str) : ""
    }

    /// Returns the byte length of NUL-terminated string `s` (bounded to `65_536`).
    pub static fun length(_ s: Str) -> usize
    spec { effects no_alloc, no_recursion } {
        guard (s as u64) != 0 else { return 0 }
        let p = s as *u8
        var n: usize = 0
        while p[n] != 0 limit 65_536 {
            n +%= 1
        }
        n
    }

    /// Returns `true` iff NUL-terminated string `s` equals byte slice `expected`.
    pub static fun equals(_ s: Str, _ expected: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires expected.count <= 65_536 } {
        guard (s as u64) != 0 else { return expected.count == 0 }
        let p = s as *u8
        for i in 0..expected.count {
            if p[i] == 0 || p[i] != expected[i] {
                return false
            }
        }
        p[expected.count] == 0
    }

    /// Copies the `index`-th CLI argument into `dst`, returning byte count (or `0` if out of bounds).
    pub static fun copyAt(argc: i32, _ argv: Str, index: usize, dst: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let s: Str = ProcessArgs.at(argc: argc, argv, index: index)
        let len: usize = ProcessArgs.length(s)
        let p = s as *u8
        let lim: usize = len <= dst.count ? len : dst.count
        for i in 0..lim {
            dst[i] = p[i]
        }
        lim
    }

    /// Returns `true` iff `flag` (e.g. `b"--utun"`) appears anywhere in `argv[1..argc)`.
    pub static fun hasFlag(argc: i32, _ argv: Str, _ flag: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires flag.count <= 65_536 } {
        let n: usize = ProcessArgs.count(argc: argc)
        for i in 1..n {
            if ProcessArgs.equals(ProcessArgs.at(argc: argc, argv, index: i), flag) {
                return true
            }
        }
        false
    }

    /// Returns the value following `flag` (e.g. `--port 4500` -> `"4500"`), or `""` if absent.
    pub static fun optionValue(argc: i32, _ argv: Str, _ flag: Span<u8>) -> Str
    spec { effects no_alloc, no_recursion; requires flag.count <= 65_536 } {
        let n: usize = ProcessArgs.count(argc: argc)
        for i in 1..n {
            if i +% 1 < n && ProcessArgs.equals(ProcessArgs.at(argc: argc, argv, index: i), flag) {
                return ProcessArgs.at(argc: argc, argv, index: i +% 1)
            }
        }
        ""
    }

    /// Parses an unsigned base-10 integer from `s`, returning `fallback` on empty, invalid, or overflowing input.
    pub static fun parseU64(_ s: Str, fallback: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let len: usize = ProcessArgs.length(s)
        guard len > 0 && len <= 20 else { return fallback }
        let p = s as *u8
        var acc: u64 = 0
        for i in 0..len {
            let b: u8 = p[i]
            guard b >= '0' && b <= '9' else { return fallback }
            let d = (b -% '0') as u64
            let maxBefore: u64 = (0xFFFF_FFFF_FFFF_FFFF -% d) / 10
            guard acc <= maxBefore else { return fallback }
            acc = acc *% 10 +% d
        }
        acc
    }

    /// Returns a zero-copy `Substring` viewing `argv[index]` (`.empty` if out of bounds, `no_alloc`).
    pub static fun sliceAt(argc: i32, _ argv: Str, index: usize) -> Substring
    spec { effects no_alloc, no_recursion } {
        let s: Str = ProcessArgs.at(argc: argc, argv, index: index)
        let len: usize = ProcessArgs.length(s)
        len > 0 ? Substring(address: s as u64, count: len) : Substring.empty
    }

    /// Streams space-separated `argv[0..argc)` directly into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeArgv(to stream: inout some TextOutputStream, argc: i32, _ argv: Str) -> bool
    spec { effects no_alloc, no_recursion } {
        let n: usize = ProcessArgs.count(argc: argc)
        for i in 0..n {
            if i > 0 && !TextStreamFmt.writeByte(to: &stream, ' ') { return false }
            let s: Str = ProcessArgs.at(argc: argc, argv, index: i)
            let len: usize = ProcessArgs.length(s)
            if len > 0 && !TextStreamFmt.writeText(to: &stream, unsafe { Span(s as *u8, count: len) }) { return false }
        }
        true
    }
}

test "ProcessArgs parses flags, option values, overflow-safe u64, and NUL-safe equals cleanly" {
    expect(ProcessArgs.count(argc: -1) == 0 && ProcessArgs.count(argc: 3) == 3)
    expect(ProcessArgs.equals("--utun", b"--utun") && !ProcessArgs.equals("--utun", b"--tcp"))
    expect(!ProcessArgs.equals("a", b"a\x00b"))
    expect(ProcessArgs.parseU64("4500", fallback: 0) == 4500)
    expect(ProcessArgs.parseU64("18446744073709551615", fallback: 0) == 0xFFFF_FFFF_FFFF_FFFF)
    expect(ProcessArgs.parseU64("18446744073709551616", fallback: 777) == 777)
    expect(ProcessArgs.parseU64("invalid", fallback: 99) == 99)
}
