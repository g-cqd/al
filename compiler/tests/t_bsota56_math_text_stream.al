/// Wave 87 (`t1082` / `BSOTA-56 W87-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `Decimal64` (`std/math/decimal.al`), `UInt128`/`Int128` (`std/math/wide_int.al`), and
/// `Point2D`/`Size`/`Rect` (`std/math/geometry.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_math_text_stream

use al.std.math.decimal
use al.std.math.geometry
use al.std.math.wide_int
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W87-B — Decimal64, UInt128/Int128 & Geometry TextOutputStreamable" {
    test "Decimal64 TextOutputStreamable matches identically on TextSpanSink (0-alloc) & SSO String (positive, zero, negative)" {
        let pos = Decimal64(units: 123, fracTicks: 45)
        let zero = Decimal64(units: 0, fracTicks: 0)
        let neg: Decimal64 = Decimal64(units: 0, fracTicks: 0) - Decimal64(units: 42, fracTicks: 75)

        var b1 = Span<u8>(stack: 32)
        var s1 = TextSpanSink(buffer: b1)
        expect(pos.write(to: &s1) && s1.written == b"123.0045")
        var posStr: String = pos.toString()
        defer { posStr.release() }
        expect(posStr.utf8 == b"123.0045")

        var b2 = Span<u8>(stack: 16)
        var s2 = TextSpanSink(buffer: b2)
        expect(zero.write(to: &s2) && s2.written == b"0.0000")
        var zStr: String = zero.toString()
        defer { zStr.release() }
        expect(zStr.utf8 == b"0.0000")

        var b3 = Span<u8>(stack: 32)
        var s3 = TextSpanSink(buffer: b3)
        expect(neg.write(to: &s3) && s3.written == b"-42.0075")
        var nStr: String = neg.toString()
        defer { nStr.release() }
        expect(nStr.utf8 == b"-42.0075")
    }

    test "UInt128 & Int128 TextOutputStreamable decimal + hex work for 0, 2^64, u128.max, negative & i128.min (0 __divti3, 0 leaks)" {
        let uZero = UInt128(0)
        let u2p64: UInt128 = UInt128.fromLimbs(high: 1, low: 0)
        let uMax: UInt128 = UInt128.fromLimbs(high: 0xFFFF_FFFF_FFFF_FFFF, low: 0xFFFF_FFFF_FFFF_FFFF)

        var sb = Span<u8>(stack: 48)
        var sink = TextSpanSink(buffer: sb)
        expect(uZero.write(to: &sink) && sink.written == b"0")
        var sZero: String = uZero.toString()
        var sZeroH: String = uZero.toHexString()
        defer { sZero.release()
            sZeroH.release() }
        expect(sZero.utf8 == b"0" && sZeroH.utf8 == b"0")

        var sb2 = Span<u8>(stack: 48)
        var sink2 = TextSpanSink(buffer: sb2)
        expect(u2p64.write(to: &sink2) && sink2.written == b"18446744073709551616")
        var s2p64: String = u2p64.toString()
        var s2p64H: String = u2p64.toHexString()
        defer { s2p64.release()
            s2p64H.release() }
        expect(s2p64.utf8 == b"18446744073709551616" && s2p64H.utf8 == b"10000000000000000")

        var sb3 = Span<u8>(stack: 48)
        var sink3 = TextSpanSink(buffer: sb3)
        expect(uMax.write(to: &sink3) && sink3.written == b"340282366920938463463374607431768211455")
        var sMax: String = uMax.toString()
        var sMaxH: String = uMax.toHexString()
        defer { sMax.release()
            sMaxH.release() }
        expect(sMax.utf8 == sink3.written && sMaxH.utf8 == b"ffffffffffffffffffffffffffffffff")

        let iNeg = Int128(-9_876_543_210)
        let iMin = Int128(-170141183460469231731687303715884105728)
        var sNeg: String = iNeg.toString()
        var sMin: String = iMin.toString()
        defer { sNeg.release()
            sMin.release() }
        expect(sNeg.utf8 == b"-9876543210")
        expect(sMin.utf8 == b"-170141183460469231731687303715884105728")
        var sbMin = Span<u8>(stack: 48)
        var sinkMin = TextSpanSink(buffer: sbMin)
        expect(iMin.write(to: &sinkMin) && sinkMin.written == sMin.utf8)
    }

    test "Point2D, Size & Rect TextOutputStreamable stream identically to TextSpanSink (0-alloc) & String" {
        let pt = Point2D(x: -12.5, y: 34.25)
        let sz = Size(width: 960.0, height: 620.5)
        let rc = Rect(x: 10.0, y: 20.5, width: 100.0, height: 40.25)

        var pb = Span<u8>(stack: 32)
        var pSink = TextSpanSink(buffer: pb)
        expect(pt.write(to: &pSink) && pSink.written == b"(-12.50, 34.25)")
        var pStr: String = pt.toString()
        defer { pStr.release() }
        expect(pStr.utf8 == pSink.written)

        var sb = Span<u8>(stack: 32)
        var sSink = TextSpanSink(buffer: sb)
        expect(sz.write(to: &sSink) && sSink.written == b"960.00x620.50")
        var sStr: String = sz.toString()
        defer { sStr.release() }
        expect(sStr.utf8 == sSink.written)

        var rb = Span<u8>(stack: 64)
        var rSink = TextSpanSink(buffer: rb)
        expect(rc.write(to: &rSink) && rSink.written == b"Rect(10.00, 20.50, 100.00, 40.25)")
        var rStr: String = rc.toString()
        defer { rStr.release() }
        expect(rStr.utf8 == rSink.written)
    }
}
