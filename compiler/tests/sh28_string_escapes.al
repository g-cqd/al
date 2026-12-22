/// Pure-`al` self-host regression: string literals decode every escape the language accepts (`\n \r \t \0 \" \\ \'`)
/// to the same bytes as the Swift stage-0 compiler. The pure lowering used to decode only `\n`, `\"` and `\\`, so `"\r\n"`
/// produced `r` and `n` — which silently broke every wire-format test written with string literals.
proven mod compiler.tests.sh28_string_escapes

pub fun main() -> i32 { 0 }

suite "Pure-al string literal escapes" {
    test "CR, LF, HT and NUL decode to their control bytes" {
        let s: Span<u8> = "a\r\nb\tc\0d"
        expect(s.count == 8)
        expect(s[1] == 13)
        expect(s[2] == 10)
        expect(s[4] == 9)
        expect(s[6] == 0)
        expect(s[7] == 100)
    }

    test "quote, backslash and apostrophe escapes are unchanged" {
        let s: Span<u8> = "\"\\\'"
        expect(s.count == 3)
        expect(s[0] == 34)
        expect(s[1] == 92)
        expect(s[2] == 39)
    }
}
