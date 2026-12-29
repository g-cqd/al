/// Wave 81 (`t1051` / `BSOTA-56 W81-B`): Buffer-Free & `TextOutputStream` Ergonomics for
/// `ISO8601` (`std/time/iso8601.al`), `Path` (`std/io/path.al`), and `TerminalSanitizer`
/// (`std/text/terminal_sanitize.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_time_path_term

use al.std.io.path
use al.std.text.string
use al.std.text.substring
use al.std.text.terminal_sanitize
use al.std.text.text_stream
use al.std.time.iso8601

private fun writeAuditEntry(to out: inout some TextOutputStream, ts: i64, rawMsg: Span<u8>) -> bool {
    var tsBuf = Span<u8>(stack: 20)
    guard ts >= ISO8601.minimumSeconds(), ts <= ISO8601.maximumSeconds() else { return false }
    let tn: usize = ISO8601.format(ts, &tsBuf, at: 0)
    var cleanBuf = Span<u8>(stack: 64)
    let cn: usize = TerminalSanitizer.writeSafe(&cleanBuf, at: 0, rawMsg)
    out.write(text: b"[") && out.write(text: tsBuf[0..tn]) && out.write(text: b"] ") && out.write(text: cleanBuf[0..cn])
}

suite "BSOTA-56 W81-B — Buffer-Free & TextOutputStream ISO8601, Path & TerminalSanitizer" {
    throws test "ISO8601.write (TextSpanSink 0-alloc + String), formatString & 1-arg parse round-trip cleanly" {
        let sample: i64 = 1797178520
        var sb = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: sb)
        expect(ISO8601.write(to: &sink, sample) && sink.written == b"2026-12-13T16:15:20Z")

        var strOut = String(capacity: 32)
        expect(ISO8601.write(to: &strOut, sample) && strOut.utf8 == b"2026-12-13T16:15:20Z")
        strOut.release()

        let formatted: String = ISO8601.formatString(sample)
        expect(formatted.utf8 == b"2026-12-13T16:15:20Z")
        expect((try ISO8601.parse(formatted.utf8)) == sample)
        expect((try ISO8601.parse(b"2026-12-13T17:15:20.500+01:00")) == sample)
        expect((try RFC3339.parse(b"1970-01-01T00:00:00Z")) == 0)
        formatted.release()

        // Out-of-range fails closed
        let emptyOor: String = ISO8601.formatString(999_999_999_999)
        expect(emptyOor.isEmpty && !ISO8601.write(to: &sink, 999_999_999_999))
        emptyOor.release()
    }

    test "Path zero-copy Substring slice helpers & buffer-free joinString / joinConfinedString enforce confinement" {
        let full: Span<u8> = b"/Users/gc/al/compiler/main.al"
        expect(Path.basenameSlice(full) == "main.al")
        expect(Path.dirnameSlice(full) == "/Users/gc/al/compiler")
        expect(Path.extensionSlice(full) == "al")
        expect(Path.stemSlice(full) == "main")
        expect(Path.extensionSlice(b"/repo/.gitignore").isEmpty && Path.stemSlice(b"/repo/.gitignore") == ".gitignore")
        expect(Path.dirnameSlice(b"plain.txt").isEmpty && Path.basenameSlice(b"/") == "/")

        let joined: String = Path.joinString(b"/opt/al/", b"bin/al")
        expect(joined.utf8 == b"/opt/al/bin/al")
        joined.release()

        let absOverride: String = Path.joinString(b"/opt/al", b"/etc/hosts")
        expect(absOverride.utf8 == b"/etc/hosts")
        absOverride.release()

        if let safe = Path.joinConfinedString(root: b"/srv/www/", rel: b"assets/app.wasm") {
            expect(safe.utf8 == b"/srv/www/assets/app.wasm")
            safe.release()
        } else { expect(false) }

        // Traversal, absolute escape & NUL byte attacks MUST return nil!
        expect(Path.joinConfinedString(root: b"/srv/www", rel: b"../etc/passwd") == nil)
        expect(Path.joinConfinedString(root: b"/srv/www", rel: b"a/../../secret") == nil)
        expect(Path.joinConfinedString(root: b"/srv/www", rel: b"/etc/passwd") == nil)
        let nulRel: Span<u8> = [0x61, 0x00, 0x62]
        expect(Path.joinConfinedString(root: b"/srv/www", rel: nulRel) == nil)
    }

    test "TerminalSanitizer.writeSafe (TextSpanSink + String) & sanitize strip CSI, OSC 52, C1 & BiDi with 0 leaks" {
        // Hostile payload: "ok" + CSI "\x1b[31m" + "_" + OSC 52 "\x1b]52;c;ZGF0YQ==\x07" + UTF-8 C1 CSI "\xc2\x9b2J" + BiDi RLO "\xe2\x80\xae" + "!"
        let hostile: Span<u8> = [
            0x6F, 0x6B,
            0x1B, 0x5B, 0x33, 0x31, 0x6D,
            0x5F,
            0x1B, 0x5D, 0x35, 0x32, 0x3B, 0x63, 0x3B, 0x5A, 0x07,
            0xC2, 0x9B, 0x32, 0x4A,
            0xE2, 0x80, 0xAE,
            0x21
        ]
        var sb = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: sb)
        expect(TerminalSanitizer.writeSafe(to: &sink, hostile) && sink.written == b"ok_!" && TerminalSanitizer.isClean(sink.written))

        var strSink = String(capacity: 32)
        expect(TerminalSanitizer.writeSafe(to: &strSink, hostile) && strSink.utf8 == b"ok_!")
        strSink.release()

        let owned: String = TerminalSanitizer.sanitize(hostile)
        expect(owned.utf8 == b"ok_!" && TerminalSanitizer.isClean(owned.utf8))
        owned.release()

        // Preserves \n and \t ONLY when allowNewlineTab: true
        let withNl: Span<u8> = b"a\tb\nc"
        let sNo: String = TerminalSanitizer.sanitize(withNl, allowNewlineTab: false)
        let sYes: String = TerminalSanitizer.sanitize(withNl, allowNewlineTab: true)
        expect(sNo.utf8 == b"abc" && sYes.utf8 == b"a\tb\nc")
        sNo.release()
        sYes.release()

        // Unified TextOutputStream audit line matches identically across stack TextSpanSink & heap String
        var aBuf = Span<u8>(stack: 64)
        var aSink = TextSpanSink(buffer: aBuf)
        var aStr = String(capacity: 64)
        expect(writeAuditEntry(to: &aSink, ts: 0, rawMsg: hostile) && writeAuditEntry(to: &aStr, ts: 0, rawMsg: hostile))
        expect(aSink.written == aStr.utf8 && aSink.written == b"[1970-01-01T00:00:00Z] ok_!")
        aStr.release()
    }
}
