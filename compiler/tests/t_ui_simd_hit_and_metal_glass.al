/// Wave 129 (`t1325` / `W129-4`): Exhaustive differential parity & contract suite for
/// `SimdHitTest` (`std/ui/core/simd_hit.al`) and `MetalGlassPipeline` (`std/graphics/render/metal_glass.al`).
///
/// Covers node counts `0, 1, 3, 4, 5, 15, 16, 17, 64, 129, 4096` (overlapping Z-order,
/// passthrough flags, exact half-open boundaries, `NaN` coords), `unionDirtyRects` SIMD/scalar
/// parity, and `GlassParams`/`MetalGlassPipeline` RUP contracts + MSL 3.0 shader invariants (`0` leaks).
proven mod t_ui_simd_hit_and_metal_glass

use al.std.graphics.render.metal_glass
use al.std.text.string
use al.std.ui.core.simd_hit

private fun fillGridNodes(
    count: usize,
    xs: inout Span<f32>, ys: inout Span<f32>, ws: inout Span<f32>, hs: inout Span<f32>, flags: inout Span<u32>
)
spec {
    effects no_alloc, no_recursion
    requires count <= xs.count && count <= ys.count && count <= ws.count && count <= hs.count && count <= flags.count
} {
    for i in 0..count {
        let col = (i % 64) as f32
        let row = (i / 64) as f32
        xs[i] = col * 16.0
        ys[i] = row * 16.0
        ws[i] = 24.0
        hs[i] = 24.0
        flags[i] = ((i % 3) == 0) ? 0 : 1
    }
}

private fun verifyParityForCount(_ count: usize) -> bool {
    let cap: usize = count == 0 ? 1 : count
    var xs = Span<f32>.allocate(count: cap)
    defer { xs.deallocate() }
    var ys = Span<f32>.allocate(count: cap)
    defer { ys.deallocate() }
    var ws = Span<f32>.allocate(count: cap)
    defer { ws.deallocate() }
    var hs = Span<f32>.allocate(count: cap)
    defer { hs.deallocate() }
    var flags = Span<u32>.allocate(count: cap)
    defer { flags.deallocate() }
    fillGridNodes(count: count, &xs, &ys, &ws, &hs, &flags)
    if count >= 4 {
        let topIdx: usize = count - 1
        xs[topIdx] = 16.0
        ys[topIdx] = 0.0
        ws[topIdx] = 40.0
        hs[topIdx] = 40.0
        flags[topIdx] = (count % 2 == 0) ? 1 : 0
    }
    let probesX: Span<f32> = [-5.0, 0.0, 16.0, 23.999, 24.0, 32.0, 56.0, 100.0, 512.0, 1008.0, 1031.5, 1032.0]
    let probesY: Span<f32> = [-5.0, 0.0, 16.0, 23.999, 24.0, 32.0, 56.0, 100.0, 512.0, 1008.0, 1031.5, 1032.0]
    for p in 0..probesX.count {
        let px: f32 = probesX[p]
        let py: f32 = probesY[p]
        let got: i32 = SimdHitTest.hitTestTopmost(px: px, py: py, xs, ys, ws, hs, flags, count: count)
        let exp: i32 = SimdHitTest.hitTestTopmostScalar(px: px, py: py, xs, ys, ws, hs, flags, count: count)
        if got != exp { return false }
    }
    true
}

private fun containsSubstr(_ hay: Str, _ needle: Span<u8>) -> bool {
    var owned = String(stringLiteral: hay)
    defer { owned.release() }
    let hb: Span<u8> = owned.asSpan()
    if needle.count == 0 { return true }
    if needle.count > hb.count { return false }
    let lim: usize = hb.count - needle.count + 1
    for i in 0..lim {
        var matched: bool = true
        for j in 0..needle.count {
            if hb[i + j] != needle[j] {
                matched = false
                break
            }
        }
        if matched { return true }
    }
    false
}

suite "Wave 129 SimdHitTest and MetalGlassPipeline exhaustive verification" {
    test "differential SIMD vs scalar parity across 0, 1, 3, 4, 5, 15, 16, 17, 64, 129, 4096 nodes" {
        let counts: Span<usize> = [0, 1, 3, 4, 5, 15, 16, 17, 64, 129, 4096]
        for c in 0..counts.count {
            expect(verifyParityForCount(counts[c]))
        }
    }

    test "exact half-open edges, passthrough stacks, and NaN coordinates match scalar" {
        let nanF: f32 = Math.bitsToF32(0x7FC0_0000)
        var xs = Span<f32>(stack: 16)
        var ys = Span<f32>(stack: 16)
        var ws = Span<f32>(stack: 16)
        var hs = Span<f32>(stack: 16)
        var flags = Span<u32>(stack: 16)
        for i in 0..16 {
            xs[i] = 10.0
            ys[i] = 20.0
            ws[i] = 30.0
            hs[i] = 40.0
            flags[i] = (i == 5 || i == 11) ? 1 : 0
        }
        xs[11] = nanF
        flags[14] = 1
        ws[14] = 0.0
        flags[15] = 0
        expect(SimdHitTest.hitTestTopmost(px: 10.0, py: 20.0, xs, ys, ws, hs, flags, count: 16) == 5)
        expect(SimdHitTest.hitTestTopmost(px: 40.0, py: 20.0, xs, ys, ws, hs, flags, count: 16) == -1)
        expect(SimdHitTest.hitTestTopmost(px: 15.0, py: 60.0, xs, ys, ws, hs, flags, count: 16) == -1)
        expect(SimdHitTest.hitTestTopmost(px: nanF, py: 25.0, xs, ys, ws, hs, flags, count: 16) == -1)
        expect(SimdHitTest.hitTestTopmost(px: 15.0, py: nanF, xs, ys, ws, hs, flags, count: 16) == -1)
        expect(SimdHitTest.hitTestTopmost(px: 10.0, py: 20.0, xs, ys, ws, hs, flags, count: 16) == SimdHitTest.hitTestTopmostScalar(px: 10.0, py: 20.0, xs, ys, ws, hs, flags, count: 16))
        expect(SimdHitTest.hitTestTopmost(px: nanF, py: 25.0, xs, ys, ws, hs, flags, count: 16) == SimdHitTest.hitTestTopmostScalar(px: nanF, py: 25.0, xs, ys, ws, hs, flags, count: 16))
    }

    test "unionDirtyRects matches scalar across empty, sparse, full-4-wide, and NaN dirty nodes" {
        let nanF: f32 = Math.bitsToF32(0x7FC0_0000)
        var xs = Span<f32>.allocate(count: 129)
        defer { xs.deallocate() }
        var ys = Span<f32>.allocate(count: 129)
        defer { ys.deallocate() }
        var ws = Span<f32>.allocate(count: 129)
        defer { ws.deallocate() }
        var hs = Span<f32>.allocate(count: 129)
        defer { hs.deallocate() }
        var flags = Span<u32>.allocate(count: 129)
        defer { flags.deallocate() }
        fillGridNodes(count: 129, &xs, &ys, &ws, &hs, &flags)
        xs[5] = nanF
        ws[6] = -10.0
        var dirty = Span<u64>(stack: 3)
        dirty[0] = 0
        dirty[1] = 0
        dirty[2] = 0
        var rSimd = Span<f32>(stack: 4)
        var rScal = Span<f32>(stack: 4)
        expect(!SimdHitTest.unionDirtyRects(xs, ys, ws, hs, dirty, count: 129, &rSimd))
        expect(!SimdHitTest.unionDirtyRectsScalar(xs, ys, ws, hs, dirty, count: 129, &rScal))
        dirty[0] = 0x0000_0000_000F_00FF
        dirty[1] = 0xF000_0000_0000_000F
        dirty[2] = 0x0000_0000_0000_0001
        let okV: bool = SimdHitTest.unionDirtyRects(xs, ys, ws, hs, dirty, count: 129, &rSimd)
        let okS: bool = SimdHitTest.unionDirtyRectsScalar(xs, ys, ws, hs, dirty, count: 129, &rScal)
        expect(okV && okS)
        expect(rSimd[0] == rScal[0] && rSimd[1] == rScal[1] && rSimd[2] == rScal[2] && rSimd[3] == rScal[3])
    }

    test "MetalGlassPipeline MSL 3.0 shaders and RUP contracts" {
        let down: Str = MetalGlassPipeline.kawaseDownsampleMsl()
        let up: Str = MetalGlassPipeline.kawaseUpsampleMsl()
        let glass: Str = MetalGlassPipeline.liquidGlassFragmentMsl()
        expect(containsSubstr(down, b"kernel void kawase_downsample"))
        expect(containsSubstr(down, b"0.125f"))
        expect(containsSubstr(up, b"kernel void kawase_upsample"))
        expect(containsSubstr(up, b"1.0f / 12.0f"))
        expect(containsSubstr(glass, b"vertex GlassVOut glass_vertex"))
        expect(containsSubstr(glass, b"fragment float4 liquid_glass_fragment"))
        expect(containsSubstr(glass, b"pow(saturate(1.0f + d / 20.0f), 2.5f)"))
        expect(containsSubstr(glass, b"glass_dither"))
        let dMin: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 1, height: 1)
        let d4K: (u32, u32) = MetalGlassPipeline.computeDownsampleDims(width: 3840, height: 2160)
        expect(dMin.0 == 1 && dMin.1 == 1 && d4K.0 == 1920 && d4K.1 == 1080)
        let f: GlassParams = GlassParams.frosted(scale: 3.0)
        expect(f.blurRadiusPx == 18.0 && f.scale == 3.0 && MetalGlassPipeline.kawasePassCount(blurRadiusPx: 18) == 3)
        expect(MetalGlassPipeline.kawaseTexelOffset(blurRadiusPx: 18.0, scale: 2.0, passIndex: 1) >= 0.5)
    }
}
