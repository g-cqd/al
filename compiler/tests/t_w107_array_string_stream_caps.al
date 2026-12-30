/// End-to-End Cross-Platform Regression Suite — Wave 107 (`v0.107.0`, `t1183`):
/// High-Scale `Array<T>`, 24-Byte SSO -> 128 KiB Heap `String`, & `TextSpanSink` Helpers (`0` leaks):
/// 1. `Array<u64>` scaling to `65,536` elements + `remainingCapacity` + `writeSummary` (`TextSpanSink` 0-alloc & `String`).
/// 2. `String` 24-byte inline SSO (`<= 16 B`, `isInlineSSO == true`) promoting cleanly to a `131,072`-byte heap string
///    (`isInlineSSO == false`, `remainingCapacity`, `reserveCapacity`).
/// 3. `TextSpanSink.{isEmpty,remainingCapacity,isFull,reset}` + full 20-digit `u64.max` & `i64.min` formatting.
proven mod compiler.tests.t_w107_array_string_stream_caps

use al.std.collections.array
use al.std.text.string
use al.std.text.text_stream

test "t1183 #1: Array<u64> scales to 65,536 elements + remainingCapacity + writeSummary parity (0 leaks)" {
    var xs = Array<u64>()
    defer { xs.release() }
    expect(xs.isEmpty && xs.remainingCapacity == 0)

    for i in 0..65_536 {
        xs.append(i as u64)
    }
    expect(xs.count == 65_536 && xs.capacity == 65_536 && xs.remainingCapacity == 0)
    expect(xs[0] == 0 && xs[32_768] == 32_768 && xs[65_535] == 65_535)

    var sBuf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: sBuf)
    expect(xs.writeSummary(to: &sink))
    expect(sink.written == b"Array(count=65536, capacity=65536)")

    var str = String(capacity: 64)
    expect(xs.writeSummary(to: &str))
    expect(str.utf8 == sink.written)
}

test "t1183 #2: 24-byte SSO String (<=16B) promotes cleanly to 131,072-byte heap String (0 leaks)" {
    var s: String = "0123456789abcdef"
    expect(s.count == 16 && s.capacity == 16 && s.isInlineSSO && s.remainingCapacity == 0)

    // Promote cleanly to 131,072-byte (128 KiB) heap string via bulk chunk appends!
    s.clear()
    expect(s.isEmpty && s.isInlineSSO && s.remainingCapacity == 16)
    let chunk: Span<u8> = b"0123456789abcdef0123456789abcdef"
    for _ in 0..4096 {
        s.appendBytes(chunk)
    }
    expect(s.count == 131_072 && !s.isInlineSSO && !s.didOverflow && s.capacity >= 131_072)
    expect(s[0] == '0' && s[15] == 'f' && s[131_071] == 'f')
    expect(s.remainingCapacity == s.capacity -% s.count)

    // Explicit reserveCapacity honors SSO when <= 16 and promotes cleanly when > 16
    var r = String()
    expect(r.reserveCapacity(16) && r.isInlineSSO)
    expect(r.reserveCapacity(2048) && !r.isInlineSSO && r.capacity >= 2048 && r.remainingCapacity == r.capacity)
}

test "t1183 #3: TextSpanSink isEmpty/remainingCapacity/isFull/reset & full 20-digit u64.max formatting (0 leaks)" {
    var buf = Span<u8>(stack: 20)
    var sink = TextSpanSink(buffer: buf)
    expect(sink.isEmpty && !sink.isFull && sink.remainingCapacity == 20)

    let u64Max: u64 = 0xFFFF_FFFF_FFFF_FFFF
    expect(TextStreamFmt.writeU64(to: &sink, u64Max))
    expect(!sink.isEmpty && sink.isFull && sink.remainingCapacity == 0)
    expect(sink.written == b"18446744073709551615")

    // Exact overflow refusal leaves sink unchanged
    expect(!TextStreamFmt.writeByte(to: &sink, '!') && sink.count == 20)

    // Reset restores full capacity in O(1) and formats i64.min (20 chars) cleanly
    sink.reset()
    expect(sink.isEmpty && !sink.isFull && sink.remainingCapacity == 20)
    let i64Min = (0x8000_0000_0000_0000 as u64) as i64
    expect(TextStreamFmt.writeI64(to: &sink, i64Min))
    expect(sink.isFull && sink.written == b"-9223372036854775808")
}
