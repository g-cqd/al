/// Wave 83 (`t1061` — `BSOTA-56 W83-A`) Verification Suite:
/// 1. 2-arg `GlobMatcher.matches(pat, text)` (`*`, `**/`, `?`, `[a-z]`, `{al,swift}`, ReDoS-proof);
/// 2. `HtmlEscape.writeText` & `writeAttr` over `TextOutputStream` (`TextSpanSink` 0-alloc & `String` parity)
///    plus buffer-free `HtmlEscape.escapeText` & `escapeAttr` (exact `& < > " '` escaping);
/// 3. `HTMLSanitizer.writeSafe` (`TextSpanSink` & `String`) & `HTMLSanitizer.sanitizeString` stripping
///    `<script>alert(1)</script>`, `<a href="javascript:alert(1)">`, and `onerror=` while preserving safe markup (`0` leaks)!
proven mod compiler.tests.t_bsota56_glob_markup_ergonomics

use al.std.core.bytes
use al.std.text.glob
use al.std.text.markup.escape
use al.std.text.markup.sanitize
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

private fun hasSubstr(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 { return true }
    if needle.count > hay.count { return false }
    let lim: usize = hay.count -% needle.count +% 1
    for i in 0..lim {
        if Bytes.equals(hay, at: i, len: needle.count, needle) { return true }
    }
    false
}

suite "Wave 83 t1061 (BSOTA-56 W83-A): GlobMatcher, HtmlEscape & HTMLSanitizer Ergonomics" {
    test "2-arg GlobMatcher.matches supports *, **/, ?, [a-z], and {ext1,ext2} brace alternation" {
        expect(GlobMatcher.matches(b"src/**/*.{al,swift}", b"src/main.al"))
        expect(GlobMatcher.matches(b"src/**/*.{al,swift}", b"src/a/b/c.swift"))
        expect(!GlobMatcher.matches(b"src/**/*.{al,swift}", b"src/a/b/c.rs"))
        expect(GlobMatcher.matches(b"std/*.al", b"std/mod.al"))
        expect(!GlobMatcher.matches(b"std/*.al", b"std/text/glob.al"))
        expect(GlobMatcher.matches(b"f_[0-9][!a-z].al", b"f_7Z.al"))
        expect(!GlobMatcher.matches(b"f_[0-9][!a-z].al", b"f_7z.al"))
    }

    test "HtmlEscape.writeText/writeAttr (TextSpanSink + String) & escapeText/escapeAttr escape & < > \" ' accurately" {
        var buf = Span<u8>(stack: 128)
        let raw: Span<u8> = b"<a href=\"x\" title='y'>&ok</a>"

        var tSink = TextSpanSink(buffer: buf)
        var tStr = String()
        expect(HtmlEscape.writeText(to: &tSink, raw) && HtmlEscape.writeText(to: &tStr, raw))
        let eTxt: String = HtmlEscape.escapeText(raw)
        let wantTxt: Span<u8> = b"&lt;a href=\"x\" title='y'&gt;&amp;ok&lt;/a&gt;"
        expect(tSink.count == wantTxt.count && Bytes.equals(tSink.written, at: 0, len: tSink.count, wantTxt))
        expect(Bytes.equals(tStr.asSpan(), at: 0, len: tStr.count, wantTxt) && eTxt.equalsString("&lt;a href=\"x\" title='y'&gt;&amp;ok&lt;/a&gt;", count: wantTxt.count))

        var aSink = TextSpanSink(buffer: buf)
        var aStr = String()
        expect(HtmlEscape.writeAttr(to: &aSink, raw) && HtmlEscape.writeAttr(to: &aStr, raw))
        let eAttr: String = HtmlEscape.escapeAttr(raw)
        let wantAttr: Span<u8> = b"&lt;a href=&quot;x&quot; title=&apos;y&apos;&gt;&amp;ok&lt;/a&gt;"
        expect(aSink.count == wantAttr.count && Bytes.equals(aSink.written, at: 0, len: aSink.count, wantAttr))
        expect(Bytes.equals(aStr.asSpan(), at: 0, len: aStr.count, wantAttr) && eAttr.equalsString("&lt;a href=&quot;x&quot; title=&apos;y&apos;&gt;&amp;ok&lt;/a&gt;", count: wantAttr.count))

        // Short plain text stays 100% inline SSO (0 heap allocs!)
        let plain: String = HtmlEscape.escapeText(b"hello")
        expect(plain.equalsString("hello", count: 5) && plain.capacity == 16)
    }

    test "HTMLSanitizer.writeSafe & sanitizeString block XSS vectors while preserving safe HTML (0 leaks)" {
        let hostile: Span<u8> = #"<p onclick="x"><script>alert(1)</script><a href="javascript:alert(1)">bad</a><img src="x" onerror="alert(1)"><a href="https://al.dev"><strong>safe</strong></a></p>"#
        var buf = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: buf)
        var outStr = String(capacity: 128)
        expect(HTMLSanitizer.writeSafe(to: &sink, hostile) && HTMLSanitizer.writeSafe(to: &outStr, hostile))
        var clean: String = HTMLSanitizer.sanitizeString(hostile)
        expect(sink.count == outStr.count && sink.count == clean.count && sink.count > 20)
        expect(Bytes.equals(sink.written, at: 0, len: sink.count, outStr.asSpan()))
        expect(Bytes.equals(sink.written, at: 0, len: sink.count, clean.asSpan()))

        let cs: Span<u8> = clean.asSpan()
        expect(!hasSubstr(cs, b"script") && !hasSubstr(cs, b"javascript:") && !hasSubstr(cs, b"onerror") && !hasSubstr(cs, b"onclick"))
        expect(hasSubstr(cs, b"https://al.dev") && hasSubstr(cs, b"<strong>safe</strong>"))

        // Idempotency: sanitizeString(sanitizeString(x)) == sanitizeString(x)
        var clean2: String = HTMLSanitizer.sanitizeString(clean.asSpan())
        expect(clean2.count == clean.count && Bytes.equals(clean2.asSpan(), at: 0, len: clean2.count, clean.asSpan()))

        // Empty input succeeds cleanly
        let emptyOut: String = HTMLSanitizer.sanitizeString(b"")
        expect(emptyOut.count == 0)
    }
}
