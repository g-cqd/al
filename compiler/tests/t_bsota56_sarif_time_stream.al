/// Wave 87 (`t1081` — `BSOTA-56 W87-A`) Verification Suite:
/// 1. `SarifRenderer` `TextOutputStream` streaming (`writeFinding`, `writeSarif`, `writeText`, `toJsonString`)
///    across 0-alloc `TextSpanSink` and owned `String` with RFC 8259 JSON escaping;
/// 2. `CalendarDate` (`CivilDate`) `TextOutputStreamable` (`YYYY-MM-DD`, zero-padded & negative years) & inline SSO `toString()`;
/// 3. `Duration` `TextOutputStreamable` (`writeHuman`, `toHumanString`) across `ns` / `us` / `ms` / `s` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_sarif_time_stream

use al.std.core.bytes
use al.std.diagnostics.sarif
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use al.std.time.clock
use al.std.time.date

suite "Wave 87 t1081 (BSOTA-56 W87-A): SARIF 2.1.0, CalendarDate & Duration TextOutputStream" {
    test "SarifRenderer writeFinding, writeSarif, writeText & toJsonString match identically on TextSpanSink & String" {
        let strs: Span<u8> = #"dead_storea.alunused "x"\n"#.utf8
        let meta: Span<u32> = [
            2, 12, 4, 0, 10, 10, 4, 14, 12, 0,
            1, 20, 1, 0, 10, 10, 4, 14, 12, 1
        ]
        var buf = Span<u8>(stack: 1024)
        var sSink = TextSpanSink(buffer: buf)
        var sStr = String(capacity: 512)
        expect(SarifRenderer.writeSarif(to: &sSink, toolName: b"al-lint", strs, meta, count: 2))
        expect(SarifRenderer.writeSarif(to: &sStr, toolName: b"al-lint", strs, meta, count: 2))
        let jStr: String = SarifRenderer.toJsonString(b"al-lint", strs, meta, count: 2)
        var legacy = Span<u8>(stack: 1024)
        let legN: usize = SarifRenderer.renderSarif(b"al-lint", strs, meta, count: 2, &legacy)
        expect(sSink.count == sStr.count && sSink.count == jStr.count && sSink.count == legN)
        expect(Bytes.equals(sSink.written, at: 0, len: legN, legacy[0..legN]))
        expect(Bytes.equals(sSink.written, at: 0, len: sSink.count, sStr.asSpan()))

        var tSink = TextSpanSink(buffer: buf)
        var tStr = String()
        expect(SarifRenderer.writeText(to: &tSink, strs, meta, count: 2) && SarifRenderer.writeText(to: &tStr, strs, meta, count: 2))
        expect(tSink.count == tStr.count && Substring(tSink.written).hasPrefix("a.al:12:4: error dead_store: "))

        // Standalone writeFinding with quote & control-byte JSON escaping
        var fSink = TextSpanSink(buffer: buf)
        let badMsg: Span<u8> = [0x61, '"', '\\', 0x07, 0x62]
        expect(SarifRenderer.writeFinding(to: &fSink, severity: FindingSeverity.warning(), line: 7, col: 3, ruleId: b"W001", fileUri: b"x.al", message: badMsg, suppressed: true))
        expect(Substring(fSink.written).hasPrefix(#"{"ruleId":"W001","level":"warning","message":{"text":"a\"\\\u0007b"}"#))
        expect(Substring(fSink.written).hasSuffix(#""suppressions":[{"kind":"inSource"}]}"#))
    }

    test "CalendarDate (CivilDate) conforms to TextOutputStreamable (YYYY-MM-DD) with 0-alloc SSO toString()" {
        let d1 = CivilDate(year: 2026, month: 4, day: 9)
        let d2 = CivilDate(year: 5, month: 1, day: 2)
        let dNeg = CivilDate(year: -44, month: 3, day: 15)

        var buf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: buf)
        var sOut = String()
        expect(TextStreamFmt.writeValue(d1, to: &sink) && TextStreamFmt.writeValue(d1, to: &sOut))
        let s1: String = d1.toString()
        let s2: String = d2.toString()
        let sNeg: String = dNeg.toString()
        expect(Substring(sink.written) == "2026-04-09" && Bytes.equals(sink.written, at: 0, len: 10, sOut.asSpan()))
        expect(s1.equalsString("2026-04-09", count: 10) && s1.capacity == 16)
        expect(s2.equalsString("0005-01-02", count: 10) && s2.capacity == 16)
        expect(sNeg.equalsString("-0044-03-15", count: 11) && sNeg.capacity == 16)
    }

    test "Duration writeHuman, TextOutputStreamable & SSO toHumanString format ns/us/ms/s accurately" {
        let dNs: Duration = Duration.nanoseconds(420)
        let dUs: Duration = Duration.nanoseconds(12_500)
        let dMs: Duration = Duration.nanoseconds(1_250_000)
        let dSec: Duration = Duration.nanoseconds(2_500_000_000)
        expect(dNs < dUs && dUs < dMs && dMs < dSec)

        var bNs = Span<u8>(stack: 32)
        var bUs = Span<u8>(stack: 32)
        var bMs = Span<u8>(stack: 32)
        var bSec = Span<u8>(stack: 32)
        var kNs = TextSpanSink(buffer: bNs)
        var kUs = TextSpanSink(buffer: bUs)
        var kMs = TextSpanSink(buffer: bMs)
        var kSec = TextSpanSink(buffer: bSec)
        expect(dNs.writeHuman(to: &kNs) && dUs.writeHuman(to: &kUs) && TextStreamFmt.writeValue(dMs, to: &kMs) && TextStreamFmt.writeValue(dSec, to: &kSec))
        expect(Substring(kNs.written) == "420 ns" && Substring(kUs.written) == "12.50 us" && Substring(kMs.written) == "1.25 ms" && Substring(kSec.written) == "2.50 s")

        let sNs: String = dNs.toHumanString()
        let sUs: String = dUs.toHumanString()
        let sMs: String = dMs.toHumanString()
        let sSec: String = dSec.toHumanString()
        expect(sNs.equalsString("420 ns", count: 6) && sNs.capacity == 16)
        expect(sUs.equalsString("12.50 us", count: 8) && sUs.capacity == 16)
        expect(sMs.equalsString("1.25 ms", count: 7) && sMs.capacity == 16)
        expect(sSec.equalsString("2.50 s", count: 6) && sSec.capacity == 16)
    }
}
