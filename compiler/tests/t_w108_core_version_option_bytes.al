/// End-to-End Cross-Platform Regression Suite — Wave 108 (`v0.108.0`, `t1188`):
/// `TextOutputStreamable` `SemVer`, Full 64-Bit `Bytes` (`putSigned`/`putHex`/`writeHex`), &
/// `ObjectPool<T>` / `ObjectHandle` Streaming + Capacity Ergonomics (`0` leaks).
proven mod compiler.tests.t_w108_core_version_option_bytes

use al.std.core.bytes
use al.std.core.object_pool
use al.std.text.string
use al.std.text.text_stream
use al.std.tools.pkg

test "t1188 #1: SemVer TextOutputStreamable & inline-SSO toString() parity (0 leaks)" {
    let v = SemVer(major: 0, minor: 108, patch: 0)
    var buf = Span<u8>(stack: 32)
    var sink = TextSpanSink(buffer: buf)
    expect(v.write(to: &sink) && sink.written == b"0.108.0")

    let s: String = v.toString()
    expect(s.isInlineSSO && s.utf8 == b"0.108.0")

    let big = SemVer(major: 123_456, minor: 789_012, patch: 345_678)
    let bigS: String = big.toString()
    expect(!bigS.isInlineSSO && bigS.utf8 == b"123456.789012.345678")
}

test "t1188 #2: Bytes full 64-bit putSigned (i64.min/i64.max), putDecimal (u64.max), putHex & writeHex (0 leaks)" {
    var out = Span<u8>(stack: 64)
    let i64Min = (0x8000_0000_0000_0000 as u64) as i64
    let i64Max: i64 = 9_223_372_036_854_775_807
    let pMin: usize = Bytes.putSigned(&out, at: 0, i64Min)
    expect(pMin == 20 && Bytes.equals(out, at: 0, len: 20, b"-9223372036854775808"))

    let pMax: usize = Bytes.putSigned(&out, at: 20, i64Max)
    expect(pMax == 39 && Bytes.equals(out, at: 20, len: 19, b"9223372036854775807"))

    var outU = Span<u8>(stack: 32)
    let u64Max: u64 = 0xFFFF_FFFF_FFFF_FFFF
    let pU: usize = Bytes.putDecimal(&outU, at: 0, u64Max)
    expect(pU == 20 && Bytes.equals(outU, at: 0, len: 20, b"18446744073709551615"))

    // putHex & zero-alloc Bytes.writeHex parity across TextSpanSink and String
    let raw: Span<u8> = [0x00, 0xAB, 0xCD, 0xEF, 0x42]
    var hexBuf = Span<u8>(stack: 16)
    let pH: usize = Bytes.putHex(&hexBuf, at: 0, raw)
    expect(pH == 10 && Bytes.equals(hexBuf, at: 0, len: 10, b"00abcdef42"))

    var sBuf = Span<u8>(stack: 16)
    var sink = TextSpanSink(buffer: sBuf)
    expect(Bytes.writeHex(to: &sink, raw) && sink.written == b"00abcdef42")

    var hexStr = String(capacity: 16)
    expect(Bytes.writeHex(to: &hexStr, raw) && hexStr.isInlineSSO && hexStr.utf8 == b"00abcdef42")
}

test "t1188 #3: ObjectPool<u64> & ObjectHandle writeSummary/summaryString & remainingCapacity (0 leaks)" {
    var pool = ObjectPool<u64>(capacity: 64)
    defer { pool.release() }
    expect(pool.isEmpty && !pool.isFull && pool.remainingCapacity == 64)

    let h0: ObjectHandle = pool.insert(100)
    let h1: ObjectHandle = pool.insert(200)
    expect(pool.count == 2 && pool.remainingCapacity == 62)

    var hBuf = Span<u8>(stack: 64)
    var hSink = TextSpanSink(buffer: hBuf)
    expect(h1.write(to: &hSink) && hSink.written == b"ObjectHandle(idx=1, gen=1)")
    expect(h1.toString().utf8 == hSink.written)
    expect(ObjectHandle.null.toString().utf8 == b"ObjectHandle(null)")

    var pBuf = Span<u8>(stack: 64)
    var pSink = TextSpanSink(buffer: pBuf)
    expect(pool.writeSummary(to: &pSink) && pSink.written == b"ObjectPool(live=2/64, stride=8)")
    expect(pool.summaryString().utf8 == pSink.written)
    expect(pool.remove(h0) && pool.remainingCapacity == 63)
}
