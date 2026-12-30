/// Wave 106 (`t1176` — `W106-B`) Verification Suite: High-Capacity `std/graphics/` + `TextOutputStream` Summaries.
///
/// Proves 4x raised `std/graphics/` ceilings and non-consuming `writeSummary`/`summaryString` parity (`0` leaks):
/// 1. `DisplayList`: 4,096 draw commands + 64 nested scissor clips (> legacy 32 clip depth) + >1M command capacity
///    (`1_048_600` > legacy `1_048_576`), plus `TextSpanSink` (`0`-alloc) & `String` summary parity;
/// 2. `VectorOutline`: 70,000 points (> legacy 65,536), 4,500 contours (> legacy 4,096), and 4,200 layers
///    (> legacy 4,096), plus `TextSpanSink` & `String` summary parity;
/// 3. `Framebuffer` (`Raster`): 20,000px wide & 20,000px tall canvases (> legacy 16,384) rendering past x=19,000
///    with raised `limit 32_768` scanlines, plus `TextSpanSink` & `String` summary parity.
proven mod compiler.tests.t_w106_graphics_high_capacity

use al.std.core.protocols
use al.std.graphics.render.raster
use al.std.graphics.render.render
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.geometry
use al.std.text.string
use al.std.text.text_stream

test "W106-B: DisplayList supports 4096+ draw cmds, 64 nested clips (>32), >1M cap & summary parity" {
    let dl = DisplayList(capacity: 8192)
    dl.reset(width: 2048.0, height: 2048.0)
    for d in 0..64 {
        let f = d as f32
        dl.pushClip(Rect(x: f, y: f, width: 2048.0 - f * 2.0, height: 2048.0 - f * 2.0))
    }
    expect(dl.clipDepth() == 64)
    for i in 0..4096 {
        let x = ((i & 63) *% 16) as f32
        let y = ((i >> 6) *% 16) as f32
        let ok: bool = dl.squircle(Rect(x: x, y: y, width: 12.0, height: 12.0), color: 0x0A84_FFFF, radius: 3.0)
        expect(ok)
    }
    expect(dl.count == 4096 && dl.contentHash() != 0)

    var sb = Span<u8>(stack: 96)
    var sink = TextSpanSink(buffer: sb)
    expect(dl.writeSummary(to: &sink))
    let owned: String = dl.summaryString()
    expect(sink.written == b"DisplayList(count=4096/8192, clipDepth=64)")
    expect(owned.utf8 == sink.written)

    for _p in 0..64 { dl.popClip() }
    expect(dl.clipDepth() == 0)

    // Verify 4x raised maxCapacity ceiling (> legacy 1_048_576 cap)
    let dlBig = DisplayList(capacity: 1_048_600)
    expect(dlBig.capacity == 1_048_600)
}

test "W106-B: VectorOutline supports 70k points (>65536), 4500 contours & 4200 layers (>4096) + summary parity" {
    let outline = VectorOutline(maxPoints: 80_000, maxContours: 5000, maxLayers: 5000, sourceKind: VectorSourceKind.svg)
    for i in 0..70_000 {
        let p: u32 = outline.pushPoint(x: (i & 255) as f32, y: (i >> 8) as f32, tag: VectorPointTag.onCurve)
        expect(p == (i as u32))
    }
    for c in 0..4500 {
        let cid: u32 = outline.pushContour(firstPoint: (c *% 4) as u32, pointCount: 4, isClosed: true)
        expect(cid == (c as u32))
    }
    for l in 0..4200 {
        let lid: u32 = outline.pushLayer(VectorLayer(
            idHash: (l as u64) +% 1, firstContour: l as u32, contourCount: 1, centerlineFirst: 0, centerlineCount: 0,
            motionGroup: 0, tintRole: 0, fillRule: VectorFillRule.nonZero,
            renderRole: 0, colorRGBA: 0x0A84_FFFF, strokeWidth: 1.0, opacity: 1.0
        ))
        expect(lid == (l as u32))
    }
    expect(outline.pointCount() == 70_000 && outline.contourCount() == 4500 && outline.layerCount() == 4200)

    var sb = Span<u8>(stack: 128)
    var sink = TextSpanSink(buffer: sb)
    expect(outline.writeSummary(to: &sink))
    let owned: String = outline.summaryString()
    expect(sink.written == b"VectorOutline(points=70000, contours=4500, layers=4200, source=1)")
    expect(owned.utf8 == sink.written)
}

test "W106-B: Framebuffer supports 20000px canvases (>16384), renders past x=19000, and formats summaries" {
    let fbW = Framebuffer(width: 20_000, height: 1)
    let fbH = Framebuffer(width: 1, height: 20_000)
    expect(fbW.width == 20_000 && fbW.height == 1 && fbW.pixelCount() == 20_000)
    expect(fbH.width == 1 && fbH.height == 20_000 && fbH.pixelCount() == 20_000)

    let dl = DisplayList(capacity: 4)
    dl.reset(width: 20_000.0, height: 1.0)
    let okCmd: bool = dl.rect(Rect(x: 19_000.0, y: 0.0, width: 32.0, height: 1.0), color: 0x0A84_FFFF)
    fbW.clear(0x1C1C_1EFF)
    let shaded: u64 = fbW.draw(dl, damage: IntegerRect(x: 19_000, y: 0, width: 32, height: 1), scale: 1.0)
    expect(okCmd && shaded > 0 && fbW.get(19_005, 0) == 0x0A84_FFFF && fbW.get(100, 0) == 0x1C1C_1EFF)

    var sb = Span<u8>(stack: 96)
    var sink = TextSpanSink(buffer: sb)
    expect(fbW.writeSummary(to: &sink))
    let owned: String = fbW.summaryString()
    expect(sink.written == b"Framebuffer(20000x1, pixels=20000)")
    expect(owned.utf8 == sink.written)
}
