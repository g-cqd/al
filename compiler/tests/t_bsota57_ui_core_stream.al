/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W98-C` (`t1137`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/ui/core/{layout,input,surface,virtual_window}.al` (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_bsota57_ui_core_stream

use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.input
use al.std.ui.core.layout
use al.std.ui.core.surface
use al.std.ui.core.virtual_window

test "t1137 #1: ProposedSize & VisibleRange TextOutputStreamable parity (TextSpanSink & String, 0 leaks)" {
    let p: ProposedSize = ProposedSize(width: 200.0, height: 100.0).inset(dx: 10.0, dy: 20.0)
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(p.write(to: &s1))
    expect(s1.written == b"ProposedSize(width=180.00, height=60.00)" && p.toString().utf8 == s1.written)

    let vr: VisibleRange = VirtualWindow.visibleRangePoints(
        scrollOffset: 440.0, viewportHeight: 800.0, rowHeight: 44.0, itemCount: 1_000, overscan: 2
    )
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(vr.write(to: &s2))
    expect(s2.written == b"VisibleRange(8..31, count=23)" && vr.toString().utf8 == s2.written)
}

test "t1137 #2: UIEvent TextOutputStreamable parity across pointer, scroll, and keyDown events (0 leaks)" {
    let ptr: UIEvent = UIEvent.pointer(EventKind.pointerDown, x: 42.5, y: 120.0)
    var b1 = Span<u8>(stack: 64)
    var s1 = TextSpanSink(buffer: b1)
    expect(ptr.write(to: &s1))
    expect(s1.written == b"UIEvent(kind=pointerDown, x=42.5, y=120.0)" && ptr.toString().utf8 == s1.written)

    let wh: UIEvent = UIEvent.wheel(x: 10.0, y: 20.0, deltaY: -12.5)
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(wh.write(to: &s2))
    expect(s2.written == b"UIEvent(kind=scroll, x=10.0, y=20.0, dy=-12.5)" && wh.toString().utf8 == s2.written)

    let kd: UIEvent = UIEvent.keyDown(KeyCode.tab, modifiers: 0x2_0000)
    var b3 = Span<u8>(stack: 64)
    var s3 = TextSpanSink(buffer: b3)
    expect(kd.write(to: &s3))
    expect(s3.written == b"UIEvent(kind=keyDown, key=48, mods=0x20000)" && kd.toString().utf8 == s3.written)
}

test "t1137 #3: SurfaceMetrics & linear SoftwareSurface borrow-streaming parity (0 leaks)" {
    let m = SurfaceMetrics(width: 640, height: 480, scale: 2.0, presentedFrames: 12, skippedFrames: 4)
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(m.write(to: &s1))
    expect(s1.written == b"SurfaceMetrics(640x480@2.0x, presented=12, skipped=4)" && m.toString().utf8 == s1.written)

    let surf = SoftwareSurface(width: 64, height: 48, scale: 1.0)
    defer { surf.release() }
    var b2 = Span<u8>(stack: 96)
    var s2 = TextSpanSink(buffer: b2)
    expect(surf.write(to: &s2))
    expect(s2.written == b"SurfaceMetrics(64x48@1.0x, presented=0, skipped=0)" && surf.toString().utf8 == s2.written)
}
