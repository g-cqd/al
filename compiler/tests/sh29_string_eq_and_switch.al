/// Self-hosted P2B-1 regression suite (`compiler/tests/sh29_string_eq_and_switch.al`):
/// 1. `==` and `!=` on `Str`, `Span<u8>`, and `Substring` (value equality, never pointer identity!)
/// 2. Native `switch` on `Str`, `Span<u8>`, and `Substring` with single & multi-case string patterns
///    (`case "-h", "--help"`, `case "self"`, `default`)
/// 3. Implicit `"..."` string literal -> `Substring` coercion in bindings, returns & call arguments!
safe mod compiler.tests.sh29_string_eq_and_switch

use al.std.text.substring

fun classifyFlag(_ flag: Substring) -> i64 {
    switch flag {
        case "-h", "--help" { 1 }
        case "self" { 2 }
        case "cmd", "http" { 3 }
        default { 0 }
    }
}

fun classifySpan(_ s: Span<u8>) -> i64 {
    switch s {
        case "alpha" { 10 }
        case "beta", "gamma" { 20 }
        default { -1 }
    }
}

fun classifyCStr(_ s: Str) -> i64 {
    switch s {
        case "ok" { 100 }
        case "err", "fail" { 200 }
        default { 0 }
    }
}

fun greetingSubstring() -> Substring {
    "hello"
}

suite "compiler.tests.sh29_string_eq_and_switch — P2B String ==, switch & Substring Coercion" {
    test "Substring, Span<u8>, and Str support == / != value equality across heap/stack slices" {
        var buf = Span<u8>(stack: 8)
        buf[0] = 's'
        buf[1] = 'e'
        buf[2] = 'l'
        buf[3] = 'f'
        let sub = Substring.fromRange(buf, from: 0, to: 4)
        let sub2: Substring = "self"
        let subOther: Substring = "http"
        expect(sub == "self")
        expect(sub != "http")
        expect("self" == sub)
        expect(sub == sub2)
        expect(sub != subOther)
        let sp: Span<u8> = buf[0..4]
        expect(sp == "self")
        expect(sp != "other")
        expect("self" == sp)
        let lit: Str = "self"
        expect(lit == "self")
        expect(lit != "cmd")
    }

    test "native switch on Substring, Span<u8>, and Str handles multi-case & default arms" {
        var buf = Span<u8>(stack: 8)
        buf[0] = '-'
        buf[1] = '-'
        buf[2] = 'h'
        buf[3] = 'e'
        buf[4] = 'l'
        buf[5] = 'p'
        let helpSub = Substring.fromRange(buf, from: 0, to: 6)
        expect(classifyFlag(helpSub) == 1)
        expect(classifyFlag("-h") == 1)
        expect(classifyFlag("self") == 2)
        expect(classifyFlag("http") == 3)
        expect(classifyFlag("unknown") == 0)
        expect(classifySpan("alpha".utf8) == 10)
        expect(classifySpan("gamma".utf8) == 20)
        expect(classifySpan("zzz".utf8) == -1)
        expect(classifyCStr("ok") == 100)
        expect(classifyCStr("fail") == 200)
        expect(classifyCStr("none") == 0)
    }

    test "implicit string literal -> Substring coercion works in bindings, returns, and call arguments" {
        let g: Substring = greetingSubstring()
        expect(g.count == 5)
        expect(g == "hello")
        let empty: Substring = ""
        expect(empty.isEmpty && empty == "")
    }
}
