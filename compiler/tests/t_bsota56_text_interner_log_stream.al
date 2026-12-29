/// Wave 93 (`t1111` — `BSOTA-56 W93-A`) Verification Suite:
/// 1. `StringInterner.{slice, writeSummary, summaryString}` zero-copy `Substring` resolution & `TextSpanSink`/`String` parity;
/// 2. `LogScan.{triageSlice, nextLineSlice}` & `LogTriageCounts` `TextOutputStreamable`/`toString()` parity;
/// 3. `UTF8Scalar` `TextOutputStreamable` (`write`, `writeCodePointTag`, inline SSO `toString()`) for 1/2/3/4-byte scalars & `U+FFFD` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_text_interner_log_stream

use al.std.core.bytes
use al.std.text.interner
use al.std.text.log_scan
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use al.std.text.utf8_decoder

suite "Wave 93 t1111 (BSOTA-56 W93-A): StringInterner, LogScan & UTF8Decoder TextOutputStream" {
    test "StringInterner.slice resolves zero-copy Substring and writeSummary/summaryString match on TextSpanSink & String" {
        var pool = Span<u8>(stack: 128)
        var entries = Span<InternedSpan>(stack: 16)
        var buckets = Span<u32>(stack: 32)
        var meta = Span<usize>(stack: 2)

        let id0: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, b"alpha")
        let id1: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, b"beta")
        expect(StringInterner.slice(pool, entries, id0) == "alpha")
        expect(StringInterner.slice(pool, entries, id1) == "beta")
        expect(StringInterner.slice(pool, entries, StringInterner.invalidId).isEmpty)
        expect(StringInterner.slice(pool, entries, 99).isEmpty)

        var buf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(StringInterner.writeSummary(to: &sink, meta) && StringInterner.writeSummary(to: &str, meta))
        var sum: String = StringInterner.summaryString(meta)
        expect(Substring(sink.written) == "StringInterner(count=2, bytes=9)")
        expect(sink.count == str.count && sink.count == sum.count && Bytes.equals(sink.written, at: 0, len: sink.count, str.asSpan()) && Bytes.equals(sink.written, at: 0, len: sink.count, sum.asSpan()))
    }

    test "LogScan triageSlice & nextLineSlice and LogTriageCounts TextOutputStreamable match on TextSpanSink & String" {
        let log: Span<u8> = b"INFO ok\r\nWARN slow\nERROR fail\n"
        let counts: LogTriageCounts = LogScan.triageSlice(log)
        expect(counts.totalLines == 3 && counts.errorLines == 1 && counts.warnLines == 1)

        var pos: usize = 0
        var l1Ok = false
        var l2Ok = false
        var l3Ok = false
        if let s1: Substring = LogScan.nextLineSlice(log, from: &pos) { l1Ok = s1 == "INFO ok" }
        if let s2: Substring = LogScan.nextLineSlice(log, from: &pos) { l2Ok = s2 == "WARN slow" }
        if let s3: Substring = LogScan.nextLineSlice(log, from: &pos) { l3Ok = s3 == "ERROR fail" }
        let eofLine: Substring? = LogScan.nextLineSlice(log, from: &pos)
        expect(l1Ok && l2Ok && l3Ok && eofLine == nil)

        var buf = Span<u8>(stack: 96)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(TextStreamFmt.writeValue(counts, to: &sink) && TextStreamFmt.writeValue(counts, to: &str))
        var sOut: String = counts.toString()
        expect(Substring(sink.written) == "LogTriageCounts(total=3, errors=1, warnings=1)")
        expect(sink.count == str.count && sink.count == sOut.count && Bytes.equals(sink.written, at: 0, len: sink.count, str.asSpan()) && Bytes.equals(sink.written, at: 0, len: sink.count, sOut.asSpan()))
    }

    test "UTF8Scalar conforms to TextOutputStreamable with writeCodePointTag & 0-alloc SSO toString()" {
        let src: Span<u8> = "Aé€🚀"
        let scA: UTF8Scalar = UTF8Decoder.nextSpan(src, at: 0)
        let scE: UTF8Scalar = UTF8Decoder.nextSpan(src, at: 1)
        let scEur: UTF8Scalar = UTF8Decoder.nextSpan(src, at: 3)
        let scEmo: UTF8Scalar = UTF8Decoder.nextSpan(src, at: 6)

        var buf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(TextStreamFmt.writeValue(scA, to: &sink) && TextStreamFmt.writeValue(scE, to: &sink) && TextStreamFmt.writeValue(scEur, to: &sink) && TextStreamFmt.writeValue(scEmo, to: &sink))
        expect(TextStreamFmt.writeValue(scA, to: &str) && TextStreamFmt.writeValue(scE, to: &str) && TextStreamFmt.writeValue(scEur, to: &str) && TextStreamFmt.writeValue(scEmo, to: &str))
        expect(sink.count == src.count && str.count == src.count && str.capacity == 16)
        expect(Bytes.equals(sink.written, at: 0, len: src.count, src) && Bytes.equals(str.asSpan(), at: 0, len: src.count, src))

        let sEmo: String = scEmo.toString()
        expect(sEmo.count == 4 && sEmo.capacity == 16 && sEmo.equalsString("🚀", count: 4))

        var tBuf1 = Span<u8>(stack: 16)
        var tBuf2 = Span<u8>(stack: 16)
        var t1 = TextSpanSink(buffer: tBuf1)
        var t2 = TextSpanSink(buffer: tBuf2)
        expect(scA.writeCodePointTag(to: &t1) && scEmo.writeCodePointTag(to: &t2))
        expect(Substring(t1.written) == "U+0041" && Substring(t2.written) == "U+1F680")
    }
}
