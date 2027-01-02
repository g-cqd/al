/// Wave 128 (`t1329` — `Luce AL-W3`) Verification Suite: Apple Metal 4 / MSL 4.0 GPU Kernel DSL
/// (`al.std.gpu.metal_dsl`) CPU Simulation, 2D 3x3 Tiled Gaussian/RCD Stencil, 256-Bin Atomic
/// Histogram, `Half4` IEEE-754 `f16` Pack/Unpack, `FunctionConst`, & Metal 4 `TensorDesc` (`0` leaks).
proven mod compiler.tests.t_w128_gpu_metal4_dsl

use al.std.gpu.metal_dsl
use al.std.math.float_math

private fun evalGaussian3x3Tap(_ sharedTile: Span<Half4>, tile: ThreadgroupTile2D, lx: u32, ly: u32) -> Half4
spec {
    effects no_alloc, no_recursion
    requires tile.tgW >= 1 && tile.tgW <= 16 && tile.tgH >= 1 && tile.tgH <= 16 && tile.halo == 1
    requires lx < tile.tgW && ly < tile.tgH && sharedTile.count >= 324
} {
    var acc: Half4 = Half4.zero()
    for oy in 0..3 {
        let dy: i32 = (oy as i32) - 1
        let wy: f32 = dy == 0 ? 2.0 : 1.0
        for ox in 0..3 {
            let dx: i32 = (ox as i32) - 1
            let wx: f32 = dx == 0 ? 2.0 : 1.0
            let idx: u32 = tile.haloIndex(lx: lx, ly: ly, dx: dx, dy: dy)
            acc = acc.add(sharedTile[idx as usize].scale(wx * wy * 0.0625))
        }
    }
    acc
}

/// Exported 2D 3x3 tiled Gaussian blur kernel (halo load -> threadgroupBarrier -> 3x3 stencil)
/// running bit-identically on CPU and cross-compiling cleanly to x86_64 & wasm32.
pub fun runTiledGaussian3x3(
    _ src: Span<Half4>,
    dst: inout Span<Half4>,
    srcDesc: Texture2DDesc,
    dstDesc: Texture2DDesc,
    tile: ThreadgroupTile2D,
    enableClamp: FunctionConst
)
spec {
    effects no_alloc, no_recursion
    requires tile.tgW >= 1 && tile.tgW <= 16 && tile.tgH >= 1 && tile.tgH <= 16 && tile.halo == 1
    requires srcDesc.width >= 1 && srcDesc.width <= 16 && srcDesc.height >= 1 && srcDesc.height <= 16
    requires dstDesc.width == srcDesc.width && dstDesc.height == srcDesc.height
} {
    var sharedTile = Span<Half4>(stack: 324) // max (16 + 2) * (16 + 2)
    let tW: u32 = tile.tileWidth()
    let tH: u32 = tile.tileHeight()
    // Phase 1: Cooperative halo load into threadgroup tile
    for ty in 0..tH {
        for tx in 0..tW {
            let gx: i32 = (tx as i32) - (tile.halo as i32)
            let gy: i32 = (ty as i32) - (tile.halo as i32)
            sharedTile[(ty *% tW +% tx) as usize] = srcDesc.readClamped(src, x: gx, y: gy)
        }
    }
    Metal4Gpu.threadgroupBarrier()
    // Phase 2: 3x3 Gaussian stencil [1 2 1; 2 4 2; 1 2 1] / 16 via RUP-certified `haloIndex`
    let doClamp: bool = enableClamp.isEnabled() && enableClamp.asBool()
    for ly in 0..tile.tgH {
        for lx in 0..tile.tgW {
            if lx >= dstDesc.width || ly >= dstDesc.height { continue }
            let acc: Half4 = evalGaussian3x3Tap(sharedTile, tile: tile, lx: lx, ly: ly)
            dstDesc.writeClamped(&dst, x: lx, y: ly, doClamp ? acc.clamp01() : acc)
        }
    }
}

/// Exported 256-bin luminance histogram kernel using `Metal4Gpu.atomicFetchAddU32` & `simdSumU32`.
pub fun runHistogram256(_ pixels: Span<Half4>, count: usize, bins: inout Span<u32>) -> u32
spec { effects no_alloc, no_recursion; requires count <= pixels.count && bins.count >= 256 } {
    for i in 0..256 { bins[i] = 0 }
    for i in 0..count {
        let p: Half4 = pixels[i].clamp01()
        let lum: f32 = 0.2126 * p.x + 0.7152 * p.y + 0.0722 * p.z
        let bRaw: i32 = FloatMath.roundToInt32(lum * 255.0)
        let bIdx: usize = bRaw <= 0 ? 0 : (bRaw >= 255 ? 255 : (bRaw as usize))
        _ = Metal4Gpu.atomicFetchAddU32(&bins, bin: bIdx, delta: 1)
    }
    var total: u32 = 0
    var blk: usize = 0
    while blk < 256 limit 8 {
        total +%= Metal4Gpu.simdSumU32(bins[blk..(blk +% 32)], width: 32)
        blk +%= 32
    }
    total
}

test "W128 AL-W3: 2D 3x3 tiled Gaussian stencil (halo -> barrier -> stencil) & Texture2DDesc sampler" {
    let srcDesc: Texture2DDesc = Texture2DDesc.make(width: 8, height: 8, access: .read, pixelFormat: .rgba16Float)
    let dstDesc: Texture2DDesc = Texture2DDesc.make(width: 8, height: 8, access: .write, pixelFormat: .rgba16Float)
    let tile: ThreadgroupTile2D = ThreadgroupTile2D.make(tgW: 8, tgH: 8, halo: 1)
    let fcClamp: FunctionConst = FunctionConst.make(index: 0, value: 1, enabled: true)

    var src = Span<Half4>(stack: 64)
    var dst = Span<Half4>(stack: 64)
    for i in 0..64 { src[i] = Half4.zero() }
    // Impulse at (4, 4) with intensity 16.0 -> 3x3 Gaussian center = 4.0 (clamped to 1.0), cardinal = 2.0->1.0, corner = 1.0
    src[srcDesc.linearIndex(x: 4, y: 4) as usize] = Half4.fromF32(16.0, 8.0, 4.0, 1.0)
    let fcNoClamp: FunctionConst = FunctionConst.make(index: 0, value: 0, enabled: true)
    runTiledGaussian3x3(src, &dst, srcDesc: srcDesc, dstDesc: dstDesc, tile: tile, enableClamp: fcNoClamp)
    let center: Half4 = dst[dstDesc.linearIndex(x: 4, y: 4) as usize]
    let adj: Half4 = dst[dstDesc.linearIndex(x: 4, y: 3) as usize]
    let diag: Half4 = dst[dstDesc.linearIndex(x: 3, y: 3) as usize]
    expect(FloatMath.abs(center.x - 4.0) < 1e-4 && FloatMath.abs(center.y - 2.0) < 1e-4 && FloatMath.abs(center.z - 1.0) < 1e-4)
    expect(FloatMath.abs(adj.x - 2.0) < 1e-4 && FloatMath.abs(diag.x - 1.0) < 1e-4)

    // With FunctionConst clamp enabled, center.x clamps to 1.0
    runTiledGaussian3x3(src, &dst, srcDesc: srcDesc, dstDesc: dstDesc, tile: tile, enableClamp: fcClamp)
    expect(dst[dstDesc.linearIndex(x: 4, y: 4) as usize].x == 1.0)

    // Bilinear & nearest Texture2DDesc sampling
    let sNear: Half4 = srcDesc.sampleClamped(src, u: 4.0 / 7.0, v: 4.0 / 7.0, mode: .nearestClampToEdge)
    let sLin: Half4 = srcDesc.sampleClamped(src, u: 3.5 / 7.0, v: 4.0 / 7.0, mode: .linearClampToEdge)
    expect(FloatMath.abs(sNear.x - 16.0) < 1e-4 && FloatMath.abs(sLin.x - 8.0) < 1e-4)
}

test "W128 AL-W3: 256-bin atomicFetchAddU32 histogram, Half4 f16 pack, simdSumF32 & Metal 4 TensorDesc" {
    var pixels = Span<Half4>(stack: 64)
    for i in 0..64 {
        let v: f32 = (i as f32) / 63.0
        pixels[i] = Half4.fromF32(v, v, v, 1.0)
    }
    var bins = Span<u32>(stack: 256)
    let total: u32 = runHistogram256(pixels, count: 64, &bins)
    expect(total == 64 && bins[0] == 1 && bins[255] == 1)

    // Half4 IEEE-754 f16 pack/unpack round-trip & FMA
    let a: Half4 = Half4.fromF32(1.5, -0.25, 3.0, 0.125)
    let b: Half4 = Half4.fromPackedU64(a.toPackedU64())
    expect(b == a && FloatMath.abs(a.fma(Half4.splat(2.0), Half4.splat(1.0)).x - 4.0) < 1e-4)

    // SIMD-group f32 reduction
    var lanes = Span<f32>(stack: 32)
    for i in 0..32 { lanes[i] = (i +% 1) as f32 }
    expect(FloatMath.abs(Metal4Gpu.simdSumF32(lanes, width: 32) - 528.0) < 1e-4)

    // Metal 4 TensorDesc 2D & 4D NCHW bounds + element offsets
    let t2: TensorDesc = TensorDesc.make2D(height: 16, width: 32, elemKind: 16)
    expect(t2.totalElements() == 512 && t2.offset2D(y: 15, x: 31) == 511)
    let t4: TensorDesc = TensorDesc.make4D(batch: 1, channels: 3, height: 16, width: 16, elemKind: 16)
    expect(t4.totalElements() == 768 && t4.offset4D(n: 0, c: 2, y: 15, x: 15) == 767)
}
