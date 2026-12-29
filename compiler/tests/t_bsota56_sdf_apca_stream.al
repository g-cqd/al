/// End-to-End Regression Suite — `BSOTA-56 W94-C` (`t1118`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/graphics/sdf/{sdf,signed_distance}.al` and `std/graphics/render/apca.al` (`0` leaks).
proven mod compiler.tests.t_bsota56_sdf_apca_stream

use al.std.graphics.render.apca
use al.std.graphics.sdf.sdf
use al.std.graphics.sdf.signed_distance
use al.std.text.string
use al.std.text.text_stream

test "t1118 #1: CornerCurve & SignedDistanceSample TextOutputStreamable parity (TextSpanSink & String, 0 leaks)" {
    let cont: CornerCurve = CornerCurve.appleContinuous()
    let circ: CornerCurve = CornerCurve.circular()
    let cham: CornerCurve = CornerCurve.chamfer()

    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(cont.write(to: &s1) && s1.written == b"CornerCurve(mode=appleContinuous, exponent=4.00)")
    expect(cont.toString().utf8 == s1.written)
    expect(circ.toString().utf8 == b"CornerCurve(mode=circular, exponent=2.00)")
    expect(cham.toString().utf8 == b"CornerCurve(mode=superellipse, exponent=1.00)")

    let inSamp: SignedDistanceSample = SignedDistance.sampleRoundedBox(0.0, 0.0, 20.0, 10.0, 4.0)
    let outSamp: SignedDistanceSample = SignedDistance.sampleSquircle(30.0, 0.0, 20.0, 10.0, 4.0)
    expect(inSamp.inside && inSamp.coverage == 1.0 && !outSamp.inside && outSamp.coverage == 0.0)

    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(inSamp.write(to: &s2))
    expect(s2.written == b"SignedDistanceSample(distance=-10.00, coverage=1.00, inside=true)")
    expect(inSamp.toString().utf8 == s2.written)

    var b3 = Span<u8>(stack: 96)
    var s3 = TextSpanSink(buffer: b3)
    expect(outSamp.write(to: &s3))
    expect(s3.written == b"SignedDistanceSample(distance=10.00, coverage=0.00, inside=false)")
    expect(outSamp.toString().utf8 == s3.written)
}

test "t1118 #2: APCA ContrastReport, SRGBColor & ColorVisionDeficiency TextOutputStreamable parity (0 leaks)" {
    let black = SRGBColor.fromRGBA(0x0000_00FF)
    let white = SRGBColor.fromRGBA(0xFFFF_FFFF)
    let gray = SRGBColor.fromRGBA(0x8080_80FF)

    var bRgb = Span<u8>(stack: 48)
    var sRgb = TextSpanSink(buffer: bRgb)
    expect(white.write(to: &sRgb) && sRgb.written == b"SRGBColor(r=1.000, g=1.000, b=1.000)")
    expect(white.toString().utf8 == sRgb.written)

    let cvd: ColorVisionDeficiency = .deuteranopia
    var bCvd = Span<u8>(stack: 32)
    var sCvd = TextSpanSink(buffer: bCvd)
    expect(cvd.write(to: &sCvd) && sCvd.written == b"deuteranopia" && cvd.toString().utf8 == sCvd.written)

    let aaa: ContrastReport = APCAContrast.report(text: black, background: white)
    let failRep: ContrastReport = APCAContrast.report(text: gray, background: gray)
    expect(aaa.tier == 3 && aaa.wcagRatio > 20.9 && aaa.apcaLc > 100.0)
    expect(failRep.tier == 0 && failRep.wcagRatio == 1.0 && failRep.apcaLc == 0.0)

    var bAaa = Span<u8>(stack: 96)
    var sAaa = TextSpanSink(buffer: bAaa)
    expect(aaa.write(to: &sAaa) && aaa.toString().utf8 == sAaa.written)

    var bFail = Span<u8>(stack: 96)
    var sFail = TextSpanSink(buffer: bFail)
    expect(failRep.write(to: &sFail))
    expect(sFail.written == b"ContrastReport(wcag=1.00, apcaLc=0.00, tier=Fail)")
    expect(failRep.toString().utf8 == sFail.written)
}
