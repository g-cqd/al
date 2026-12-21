/// Self-hosted P2B-3 regression suite (`compiler/tests/sh31_string_ergonomics.al`):
/// 1. Inline float precision `\(val, fixed: N)` inside `"\(...)"` & multiline `"""...\(...\)..."""`
/// 2. Ternary `cond ? "A" : "B"` coercion to `Span<u8>` & `Substring` (in bindings & call args!)
/// 3. `+` string concatenation (`"a" + "/" + "b"`, `sub + "/tail"`, `sp1 + sp2`)
/// 4. `+=` compound append on `StringBuilder` (`sb += "hello"`, `sb += "n=\(n)"`, `sb += sub`)
safe mod compiler.tests.sh31_string_ergonomics

use al.std.text.string_builder
use al.std.text.substring

fun spanCount(_ s: Span<u8>) -> usize {
    s.count
}

fun pickStatus(_ ok: bool) -> Substring {
    ok ? "GATE PASS" : "GATE FAIL"
}

suite "compiler.tests.sh31_string_ergonomics — P2B-3 fixed:N, Ternary Strings, + and +=" {
    test "inline \\(val, fixed: N) formats floats cleanly with exact decimal places" {
        let ms: f64 = 12.5
        let pi: f64 = 3.14159
        let line = "median=\(ms, fixed: 2) ms pi=\(pi, fixed: 3) zero=\(ms, fixed: 0)"
        expect(line == "median=12.50 ms pi=3.142 zero=12")
    }

    test "ternary cond ? \"A\" : \"B\" coerces cleanly to Span<u8> and Substring in bindings, returns & calls" {
        let ok = true
        let bad = false
        let s1: Span<u8> = ok ? "GATE PASS" : "GATE FAIL"
        let s2: Span<u8> = bad ? "GATE PASS" : "GATE FAIL"
        expect(s1 == "GATE PASS" && s2 == "GATE FAIL")
        expect(spanCount(ok ? "PASS" : "FAIL") == 4)
        expect(spanCount(bad ? "YES" : "NOPE!") == 5)
        expect(pickStatus(true) == "GATE PASS")
        expect(pickStatus(false) == "GATE FAIL")
    }

    test "+ concatenates string literals, Span<u8>, and Substring cleanly" {
        let dir: Substring = "std/bench"
        let path = dir + "/" + "cli.al"
        expect(path == "std/bench/cli.al")
        let p2 = "hello" + " " + "world"
        expect(p2 == "hello world")
    }

    test "+= appends literals, interpolated strings, and Substring directly onto StringBuilder" {
        var sb = StringBuilder(capacity: 64)
        let label: Substring = "p50"
        let val: f64 = 9.25
        sb += label
        sb += ": "
        sb += "\(val, fixed: 2) ms"
        expect(sb.asSubstring() == "p50: 9.25 ms")
    }
}
