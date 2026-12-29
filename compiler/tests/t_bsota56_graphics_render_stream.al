/// End-to-End Regression Suite — `BSOTA-56 W93-C` (`t1113`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/graphics/render/{oklab,glass_style,window_style}.al` (`0` leaks).
proven mod compiler.tests.t_bsota56_graphics_render_stream

use al.std.graphics.render.glass_style
use al.std.graphics.render.oklab
use al.std.graphics.render.window_style
use al.std.text.string
use al.std.text.text_stream

test "t1113 #1: ColorRGB, OKLab & OKLCH TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let rgb = ColorRGB.rgb(0.25, 0.5, 0.75, a: 1.0)
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(rgb.write(to: &s1))
    expect(s1.written == b"ColorRGB(r=0.250, g=0.500, b=0.750, a=1.000)" && rgb.toString().utf8 == s1.written)

    let lab = OKLab(l: 0.625, a: -0.125, b: 0.05)
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(lab.write(to: &s2))
    expect(s2.written == b"OKLab(L=0.625, a=-0.125, b=0.050)" && lab.toString().utf8 == s2.written)

    let lch = OKLCH(l: 0.7, c: 0.25, h: 145.0)
    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(lch.write(to: &s3))
    expect(s3.written == b"OKLCH(L=0.700, C=0.250, H=145.000)" && lch.toString().utf8 == s3.written)
}

test "t1113 #2: BlurRecipe & ClearGlassStyle TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let blur: BlurRecipe = BlurRecipe.uniform(radius: 16.0, saturation: 1.25)
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(blur.write(to: &s1))
    expect(s1.written == b"BlurRecipe(radius=16.00, sat=1.25, scale=0.25)" && blur.toString().utf8 == s1.written)

    let clear: ClearGlassStyle = .clear
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(clear.write(to: &s2))
    expect(s2.written == b"ClearGlassStyle(blur=2.00, rimDepth=42.00, rimHeight=18.00, lift=0.13)")
    expect(clear.toString().utf8 == s2.written)
}

test "t1113 #3: WindowStyle TextOutputStreamable parity across solidOpaque, material & clearLiquidGlass (0 leaks)" {
    let solid: WindowStyle = .solidOpaque
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(solid.write(to: &s1))
    expect(s1.written == b"WindowStyle(kind=opaque, clear=false, tint=0x101015ff, blur=0.0)")
    expect(solid.toString().utf8 == s1.written)

    let glass: WindowStyle = .clearLiquidGlass
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(glass.write(to: &s2))
    expect(s2.written == b"WindowStyle(kind=liquidGlass, clear=true, tint=0x14182438, blur=0.0)")
    expect(glass.toString().utf8 == s2.written)

    let mat: WindowStyle = WindowStyle.material(MaterialThickness.sidebar, tintRGBA: 0x0, blurRadius: 12.5)
    expect(mat.toString().utf8 == b"WindowStyle(kind=systemMaterial, clear=false, tint=0x0, blur=12.5)")
}
