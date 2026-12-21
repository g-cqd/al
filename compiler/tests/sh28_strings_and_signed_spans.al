/// Self-hosted P2A regression suite (`compiler/tests/sh28_strings_and_signed_spans.al`):
/// 1. Multiline `"""..."""` strings with Swift-style closing-delimiter dedent & line continuation `\`
/// 2. Raw `#"..."#` / `##"..."##` strings (suppresses `\` escapes, allows `\#n` / `\##n` & literal `"`)
/// 3. Large string literals > 1024 bytes (previously silently truncated at 1024B!)
/// 4. Signed `Span<i64>` & `Span<i32>` element loads preserving signed `<` / `>` / `>=` comparisons (`slt`/`sgt`!)
safe mod compiler.tests.sh28_strings_and_signed_spans

suite "compiler.tests.sh28_strings_and_signed_spans — P2A Strings & Signed Spans" {
    test "multiline triple-quoted string applies Swift-style dedent and strips leading/trailing delimiter newlines" {
        let doc: Span<u8> = """
            alpha
              beta
            gamma
            """.utf8
        let want: Span<u8> = "alpha\n  beta\ngamma".utf8
        expect(doc.count == want.count)
        var same = true
        for i in 0..want.count {
            if doc[i] != want[i] {
                same = false
            }
        }
        expect(same)
    }

    test "raw #\"...\"# string preserves backslashes and inner quotes while honoring \\#n" {
        let raw: Span<u8> = #"C:\new\path "quoted" \#nend"#.utf8
        // Expected: C:\new\path "quoted" <LF>end (len 25)
        expect(raw.count == 25)
        expect(raw[2] == '\\')
        expect(raw[3] == 'n')
        expect(raw[12] == '"')
        expect(raw[21] == '\n')
        expect(raw[22] == 'e')
    }

    test "single-quoted char literals decode ASCII and escapes accurately" {
        let a: u8 = 'A'
        let nl: u8 = '\n'
        let bs: u8 = '\\'
        let qt: u8 = '\''
        let dq: u8 = '"'
        expect(a == 65 && nl == 10 && bs == 92 && qt == 39 && dq == 34)
    }

    test "long string literal (>1200 bytes) is never truncated at 1024 bytes" {
        let big: Span<u8> = """
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
            0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdefXYZ
            """.utf8
        // 20 lines * 64 + 19 newlines + 3 ("XYZ") = 1302 bytes!
        expect(big.count == 1302)
        expect(big[1299] == 88 && big[1300] == 89 && big[1301] == 90)
    }

    test "Span<i64> and Span<i32> preserve signed element comparisons (slt/sgt, never ult!)" {
        var opts: Span<i64> = [2, 9, 0, -1, -42, -999]
        expect(opts[3] < 0)
        expect(opts[4] < opts[3])
        expect(opts[0] > opts[3])
        var s32: Span<i32> = [5, -1, -100]
        expect(s32[1] < 0)
        expect(s32[2] < s32[1])
        var dyn64 = Span<i64>(stack: 4)
        dyn64[0] = -7
        expect(dyn64[0] < 0)
        var dyn32 = Span<i32>(stack: 4)
        dyn32[0] = -9
        expect(dyn32[0] < 0)
    }
}
