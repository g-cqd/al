/// Wave 84 (`t1066` — `BSOTA-56 W84-B`) Verification Suite:
/// 1. `ByteScan` safe zero-copy `Substring` companions (`slice`, `restSlice`, `takeUntilByte`, `takeUntilAny2`, `skipSpacesSlice`);
/// 2. `UTF8.writeCodePoint` (`TextSpanSink` 0-alloc & `String` parity), `UTF8.encodeString` (1/2/3/4-byte emoji inline SSO,
///    surrogate `0xD800..0xDFFF` & `> 0x10FFFF` rejection), & `UTF8.isValidSlice`;
/// 3. `AsciiNum.writeU64`/`writeI64`/`writeHex64` (`TextSpanSink` & `String`, incl. `i64.min`/`u64.max`) +
///    `AsciiNum.parseU64Value`/`parseI64Value` (exact boundary + overflow/malformed rejection) — all with `0` leaks!
proven mod compiler.tests.t_bsota56_text_scan_utf8_num

use al.std.core.bytes
use al.std.text.ascii_num
use al.std.text.scan
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use al.std.text.utf8

suite "Wave 84 t1066 (BSOTA-56 W84-B): Zero-Copy ByteScan, UTF8 & AsciiNum TextOutputStream Ergonomics" {
    test "ByteScan zero-copy Substring helpers slice, skipSpacesSlice, takeUntilByte/Any2 & restSlice safely" {
        let line: Span<u8> = b"   \tkey=value;tail"
        let trimmed: Substring = ByteScan.skipSpacesSlice(line, from: 0)
        expect(trimmed == "key=value;tail")
        let key: Substring = ByteScan.takeUntilByte(line, from: 4, needle: '=')
        expect(key == "key")
        let val: Substring = ByteScan.takeUntilAny2(line, from: 8, ';', '\n')
        expect(val == "value")
        expect(ByteScan.restSlice(line, from: 14) == "tail")
        expect(ByteScan.slice(line, start: 4, end: 13) == "key=value")
        // Out-of-bounds clamping fails safe to empty Substring
        expect(ByteScan.restSlice(line, from: 999).count == 0 && ByteScan.slice(line, start: 20, end: 5).count == 0)
    }

    test "UTF8.writeCodePoint & encodeString handle 1/2/3/4-byte scalars (0-alloc SSO) and reject surrogates" {
        var buf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        // 'A' (1B) + 'é' U+00E9 (2B) + '€' U+20AC (3B) + '🚀' U+1F680 (4B) = 10 bytes
        expect(UTF8.writeCodePoint(to: &sink, 0x41) && UTF8.writeCodePoint(to: &sink, 0xE9) && UTF8.writeCodePoint(to: &sink, 0x20AC) && UTF8.writeCodePoint(to: &sink, 0x1F680))
        expect(UTF8.writeCodePoint(to: &str, 0x41) && UTF8.writeCodePoint(to: &str, 0xE9) && UTF8.writeCodePoint(to: &str, 0x20AC) && UTF8.writeCodePoint(to: &str, 0x1F680))
        expect(sink.count == 10 && str.count == 10 && str.capacity == 16 && UTF8.isValidSlice(sink.written))
        expect(Bytes.equals(sink.written, at: 0, len: 10, str.asSpan()))
        expect(sink.written[0] == 'A' && sink.written[1] == 0xC3 && sink.written[2] == 0xA9 && sink.written[6] == 0xF0 && sink.written[9] == 0x80)

        // Reject surrogates (0xD800, 0xDFFF) and > 0x10_FFFF without writing bytes
        var badSink = TextSpanSink(buffer: buf)
        expect(!UTF8.writeCodePoint(to: &badSink, 0xD800) && !UTF8.writeCodePoint(to: &badSink, 0xDFFF) && !UTF8.writeCodePoint(to: &badSink, 0x11_0000))
        expect(badSink.count == 0)
        expect(UTF8.encodeString(0xD800) == nil && UTF8.encodeString(0x11_0000) == nil)

        var okRocket = false
        if let r: String = UTF8.encodeString(0x1F680) {
            okRocket = r.count == 4 && r.capacity == 16 && r.equalsString("🚀", count: 4)
            r.release()
        }
        expect(okRocket)
    }

    test "AsciiNum TextOutputStream writers & parseU64Value/parseI64Value handle i64.min, i64.max, u64.max & overflow" {
        var buf = Span<u8>(stack: 64)
        let minI64: i64 = -9_223_372_036_854_775_807 -% 1
        var sMin = TextSpanSink(buffer: buf)
        var strMin = String()
        expect(AsciiNum.writeI64(to: &sMin, minI64) && AsciiNum.writeI64(to: &strMin, minI64))
        expect(Substring(sMin.written) == "-9223372036854775808" && Bytes.equals(sMin.written, at: 0, len: 20, strMin.asSpan()))

        var sMax = TextSpanSink(buffer: buf)
        var strMax = String()
        expect(AsciiNum.writeU64(to: &sMax, 0xFFFF_FFFF_FFFF_FFFF) && AsciiNum.writeU64(to: &strMax, 0xFFFF_FFFF_FFFF_FFFF))
        expect(Substring(sMax.written) == "18446744073709551615" && Bytes.equals(sMax.written, at: 0, len: 20, strMax.asSpan()))

        var sHex = TextSpanSink(buffer: buf)
        var strHex = String()
        expect(AsciiNum.writeHex64(to: &sHex, 0xDEAD_BEEF) && AsciiNum.writeHex64(to: &strHex, 0xDEAD_BEEF))
        expect(Substring(sHex.written) == "deadbeef" && strHex.equalsString("deadbeef", count: 8) && strHex.capacity == 16)

        // parseU64Value & parseI64Value exact boundary + overflow/garbage rejection
        var okU = false
        if let u: u64 = AsciiNum.parseU64Value(b"18446744073709551615") { okU = u == 0xFFFF_FFFF_FFFF_FFFF }
        var okMin = false
        if let im: i64 = AsciiNum.parseI64Value(b"-9223372036854775808") { okMin = im == minI64 }
        var okMax = false
        if let ix: i64 = AsciiNum.parseI64Value(b"9223372036854775807") { okMax = ix == 9_223_372_036_854_775_807 }
        expect(okU && okMin && okMax)
        expect(AsciiNum.parseU64Value(b"18446744073709551616") == nil && AsciiNum.parseU64Value(b"") == nil && AsciiNum.parseU64Value(b"12x") == nil)
        expect(AsciiNum.parseI64Value(b"-9223372036854775809") == nil && AsciiNum.parseI64Value(b"9223372036854775808") == nil && AsciiNum.parseI64Value(b"--1") == nil)
    }
}
