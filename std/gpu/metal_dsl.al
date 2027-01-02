/// Apple Metal 4 / MSL 4.0 GPU Kernel DSL & CPU-Testable Reference Semantics (`al.std.gpu.metal_dsl`).
///
/// Provides 16-byte GPU-aligned `@repr(C)` types (`Half4`, `Texture2DDesc`, `ThreadgroupTile2D`,
/// `FunctionConst`, Metal 4 `TensorDesc` for `metal::tensor` shader ML/denoising), RUP-certified
/// tile/halo/texture/tensor bounds (`0` OOB traps), and CPU-executable warp/atomic builtins
/// (`threadgroupBarrier`, `simdSumF32`, `simdSumU32`, `atomicFetchAddU32`) — zero unpadded `float3`.
///
/// ```al
/// let tile: ThreadgroupTile2D = ThreadgroupTile2D.make(tgW: 16, tgH: 16, halo: 1)
/// let idx: u32 = tile.haloIndex(lx: 0, ly: 0, dx: -1, dy: -1)
/// let h: Half4 = Half4.fromPackedU64(Half4.fromF32(1.0, 0.5, -2.0, 1.0).toPackedU64())
/// expect(idx == 0 && tile.tileElements() == 324 && h.x == 1.0 && h.z == -2.0)
/// ```
proven mod al.std.gpu.metal_dsl

use al.std.core.protocols
use al.std.math.float_math

/// Texture access qualifier mirroring MSL `metal::access::{read, write, sample}`.
pub enum TexAccess: u32, Equatable, Sendable {
    case read = 0
    case write = 1
    case sample = 2
}

/// Canonical Apple Metal `MTLPixelFormat` discriminators.
pub enum PixelFormat: u32, Equatable, Sendable {
    case r16Float = 25
    case r32Uint = 53
    case bgra8Unorm = 80
    case rgba16Float = 115
    case rgba32Float = 125
}

/// Hardware texture sampler filter & address mode mirroring MSL `metal::sampler`.
pub enum SamplerMode: u32, Equatable, Sendable {
    case linearClampToEdge = 0
    case nearestClampToEdge = 1
    case linearRepeat = 2
}

/// 16-byte GPU-aligned 4-lane half-precision color/vector (`@repr(C)`, matches Metal `float4`/`half4` ABI).
@repr(C)
pub struct Half4: Equatable, Sendable {
    pub let x: f32
    pub let y: f32
    pub let z: f32
    pub let w: f32

    pub static fun zero() -> Half4 spec { effects no_alloc, no_recursion } { Half4(x: 0.0, y: 0.0, z: 0.0, w: 0.0) }
    pub static fun splat(_ v: f32) -> Half4 spec { effects no_alloc, no_recursion } { Half4(x: v, y: v, z: v, w: v) }

    /// Constructs a `Half4` quantized through exact IEEE-754 `binary16` (`f16`) precision on all 4 lanes.
    pub static fun fromF32(_ x: f32, _ y: f32, _ z: f32, _ w: f32) -> Half4
    spec { effects no_alloc, no_recursion } {
        Half4(
            x: Math.f16BitsToF32(Math.f32ToF16Bits(x)),
            y: Math.f16BitsToF32(Math.f32ToF16Bits(y)),
            z: Math.f16BitsToF32(Math.f32ToF16Bits(z)),
            w: Math.f16BitsToF32(Math.f32ToF16Bits(w))
        )
    }

    /// Packs all 4 lanes into 64-bit IEEE-754 `binary16` wire layout (`[h0 | h1<<16 | h2<<32 | h3<<48]`).
    pub fun toPackedU64() -> u64 spec { effects no_alloc, no_recursion } {
        let b0: u16 = Math.f32ToF16Bits(self.x)
        let b1: u16 = Math.f32ToF16Bits(self.y)
        let b2: u16 = Math.f32ToF16Bits(self.z)
        let b3: u16 = Math.f32ToF16Bits(self.w)
        (b0 as u64) | ((b1 as u64) << 16) | ((b2 as u64) << 32) | ((b3 as u64) << 48)
    }

    /// Unpacks 64-bit packed `half4` storage into a 16-byte aligned `Half4`.
    pub static fun fromPackedU64(_ packed: u64) -> Half4 spec { effects no_alloc, no_recursion } {
        Half4(
            x: Math.f16BitsToF32((packed & 0xFFFF) as u16),
            y: Math.f16BitsToF32(((packed >> 16) & 0xFFFF) as u16),
            z: Math.f16BitsToF32(((packed >> 32) & 0xFFFF) as u16),
            w: Math.f16BitsToF32(((packed >> 48) & 0xFFFF) as u16)
        )
    }

    pub fun add(_ o: Half4) -> Half4 spec { effects no_alloc, no_recursion } { Half4(x: self.x + o.x, y: self.y + o.y, z: self.z + o.z, w: self.w + o.w) }
    pub fun mul(_ o: Half4) -> Half4 spec { effects no_alloc, no_recursion } { Half4(x: self.x * o.x, y: self.y * o.y, z: self.z * o.z, w: self.w * o.w) }
    pub fun scale(_ s: f32) -> Half4 spec { effects no_alloc, no_recursion } { Half4(x: self.x * s, y: self.y * s, z: self.z * s, w: self.w * s) }
    pub fun fma(_ b: Half4, _ c: Half4) -> Half4 spec { effects no_alloc, no_recursion } {
        Half4(x: Math.fma32(self.x, b.x, c.x), y: Math.fma32(self.y, b.y, c.y), z: Math.fma32(self.z, b.z, c.z), w: Math.fma32(self.w, b.w, c.w))
    }
    pub fun clamp01() -> Half4 spec { effects no_alloc, no_recursion } {
        Half4(
            x: FloatMath.clamp(FloatMath.sanitize(self.x, fallback: 0.0), lower: 0.0, upper: 1.0),
            y: FloatMath.clamp(FloatMath.sanitize(self.y, fallback: 0.0), lower: 0.0, upper: 1.0),
            z: FloatMath.clamp(FloatMath.sanitize(self.z, fallback: 0.0), lower: 0.0, upper: 1.0),
            w: FloatMath.clamp(FloatMath.sanitize(self.w, fallback: 1.0), lower: 0.0, upper: 1.0)
        )
    }
}

/// 16-byte GPU-aligned 2D texture descriptor (`@repr(C)`) with RUP-certified coordinate indexing & CPU simulation.
@repr(C)
pub struct Texture2DDesc: Equatable, Sendable {
    pub let width: u32
    pub let height: u32
    pub let access: u32
    pub let pixelFormat: u32

    /// Constructs a valid `Texture2DDesc` clamped to Metal 2D limits (`[1, 16384] x [1, 16384]`).
    pub static fun make(width: u32, height: u32, access: TexAccess = .read, pixelFormat: PixelFormat = .rgba16Float) -> Texture2DDesc
    spec { effects no_alloc, no_recursion } {
        let w: u32 = width == 0 ? 1 : (width > 16_384 ? 16_384 : width)
        let h: u32 = height == 0 ? 1 : (height > 16_384 ? 16_384 : height)
        Texture2DDesc(width: w, height: h, access: access.rawValue, pixelFormat: pixelFormat.rawValue)
    }

    /// RUP-certified row-major texel linear index (`0 <= result < width * height`).
    pub fun linearIndex(x: u32, y: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires self.width >= 1 && self.width <= 16_384 && self.height >= 1 && self.height <= 16_384
        requires x < self.width && y < self.height
        ensures result < self.width * self.height
    } {
        y * self.width + x
    }

    /// Clamps signed coordinates `(x, y)` into `[0, width - 1] x [0, height - 1]`.
    pub fun clampCoord(x: i32, y: i32, outXY: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires self.width >= 1 && self.height >= 1 && outXY.count >= 2
        ensures outXY[0] < self.width && outXY[1] < self.height
    } {
        let maxX = (self.width -% 1) as i32
        let maxY = (self.height -% 1) as i32
        let cx: i32 = x < 0 ? 0 : (x > maxX ? maxX : x)
        let cy: i32 = y < 0 ? 0 : (y > maxY ? maxY : y)
        outXY[0] = cx as u32
        outXY[1] = cy as u32
    }

    /// Safe clamp-to-edge texel read (`texture2d::read`) for CPU kernel simulation (`0` traps).
    pub fun readClamped(_ pixels: Span<Half4>, x: i32, y: i32) -> Half4
    spec { effects no_alloc, no_recursion } {
        if self.width == 0 || self.height == 0 || self.width > 16_384 || self.height > 16_384 { return Half4.zero() }
        var xy = Span<u32>(stack: 2)
        self.clampCoord(x: x, y: y, &xy)
        let idx = self.linearIndex(x: xy[0], y: xy[1]) as usize
        idx < pixels.count ? pixels[idx] : Half4.zero()
    }

    /// Safe bounds-checked texel write (`texture2d::write`, no-op when out of bounds or not writable).
    pub fun writeClamped(pixels: inout Span<Half4>, x: u32, y: u32, _ value: Half4)
    spec { effects no_alloc, no_recursion } {
        if self.access != TexAccess.write.rawValue || self.width == 0 || self.height == 0 || self.width > 16_384 || self.height > 16_384 { return }
        if x >= self.width || y >= self.height { return }
        let idx = self.linearIndex(x: x, y: y) as usize
        if idx < pixels.count { pixels[idx] = value }
    }

    private static fun wrapCoord(_ v: f32, mode: SamplerMode) -> f32 spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(v, fallback: 0.0)
        if mode == SamplerMode.linearRepeat {
            let fl: f32 = FloatMath.floor(s)
            return FloatMath.clamp(s - fl, lower: 0.0, upper: 1.0)
        }
        FloatMath.clamp(s, lower: 0.0, upper: 1.0)
    }

    /// CPU reference implementation of MSL `texture2d::sample(sampler, float2(u, v))` (nearest & bilinear).
    pub fun sampleClamped(_ pixels: Span<Half4>, u: f32, v: f32, mode: SamplerMode = .linearClampToEdge) -> Half4
    spec { effects no_alloc, no_recursion } {
        if self.width == 0 || self.height == 0 || self.width > 16_384 || self.height > 16_384 { return Half4.zero() }
        let uu: f32 = Texture2DDesc.wrapCoord(u, mode: mode)
        let vv: f32 = Texture2DDesc.wrapCoord(v, mode: mode)
        let fx: f32 = uu * ((self.width -% 1) as f32)
        let fy: f32 = vv * ((self.height -% 1) as f32)
        if mode == SamplerMode.nearestClampToEdge {
            return self.readClamped(pixels, x: FloatMath.roundToInt32(fx), y: FloatMath.roundToInt32(fy))
        }
        let fxFloor: f32 = FloatMath.floor(fx)
        let fyFloor: f32 = FloatMath.floor(fy)
        let x0: i32 = FloatMath.roundToInt32(fxFloor)
        let y0: i32 = FloatMath.roundToInt32(fyFloor)
        let tx: f32 = FloatMath.clamp(fx - fxFloor, lower: 0.0, upper: 1.0)
        let ty: f32 = FloatMath.clamp(fy - fyFloor, lower: 0.0, upper: 1.0)
        let c00: Half4 = self.readClamped(pixels, x: x0, y: y0)
        let c10: Half4 = self.readClamped(pixels, x: x0 +% 1, y: y0)
        let c01: Half4 = self.readClamped(pixels, x: x0, y: y0 +% 1)
        let c11: Half4 = self.readClamped(pixels, x: x0 +% 1, y: y0 +% 1)
        let top: Half4 = c00.scale(1.0 - tx).add(c10.scale(tx))
        let bot: Half4 = c01.scale(1.0 - tx).add(c11.scale(tx))
        top.scale(1.0 - ty).add(bot.scale(ty))
    }
}

/// 16-byte GPU-aligned 2D threadgroup shared-memory tile descriptor with halo padding (`@repr(C)`).
@repr(C)
pub struct ThreadgroupTile2D: Equatable, Sendable {
    pub let tgW: u32
    pub let tgH: u32
    pub let halo: u32
    pub let reserved: u32

    /// Constructs a bounded 2D threadgroup tile (`tgW/tgH in [1, 64]`, `halo in [0, 8]`).
    pub static fun make(tgW: u32, tgH: u32, halo: u32 = 1) -> ThreadgroupTile2D
    spec { effects no_alloc, no_recursion } {
        let w: u32 = tgW == 0 ? 1 : (tgW > 64 ? 64 : tgW)
        let h: u32 = tgH == 0 ? 1 : (tgH > 64 ? 64 : tgH)
        let hl: u32 = halo > 8 ? 8 : halo
        ThreadgroupTile2D(tgW: w, tgH: h, halo: hl, reserved: 0)
    }

    /// Total padded tile width `tgW + 2 * halo`.
    pub fun tileWidth() -> u32
    spec { effects no_alloc, no_recursion; requires self.tgW <= 64 && self.halo <= 8 } {
        self.tgW + 2 * self.halo
    }

    /// Total padded tile height `tgH + 2 * halo`.
    pub fun tileHeight() -> u32
    spec { effects no_alloc, no_recursion; requires self.tgH <= 64 && self.halo <= 8 } {
        self.tgH + 2 * self.halo
    }

    /// Total shared-memory elements `(tgW + 2 * halo) * (tgH + 2 * halo)`.
    pub fun tileElements() -> u32
    spec { effects no_alloc, no_recursion; requires self.tgW <= 64 && self.tgH <= 64 && self.halo <= 8 } {
        (self.tgW + 2 * self.halo) * (self.tgH + 2 * self.halo)
    }

    /// RUP-certified 2D stencil halo index `(ly + halo + dy) * tileW + (lx + halo + dx)`,
    /// formally proved `< (tgW + 2 * halo) * (tgH + 2 * halo)` for every valid local thread & stencil tap!
    pub fun haloIndex(lx: u32, ly: u32, dx: i32, dy: i32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires self.tgW >= 1 && self.tgW <= 64 && self.tgH >= 1 && self.tgH <= 64 && self.halo <= 8
        requires lx < self.tgW && ly < self.tgH
        requires dx >= -(self.halo as i32) && dx <= (self.halo as i32)
        requires dy >= -(self.halo as i32) && dy <= (self.halo as i32)
        ensures result < (self.tgW + 2 * self.halo) * (self.tgH + 2 * self.halo)
    } {
        let tx = ((lx as i32) + (self.halo as i32) + dx) as u32
        let ty = ((ly as i32) + (self.halo as i32) + dy) as u32
        ty * (self.tgW + 2 * self.halo) + tx
    }
}

/// 16-byte GPU-aligned Metal specialization constant descriptor (`[[function_constant(index)]]`, `@repr(C)`).
@repr(C)
pub struct FunctionConst: Equatable, Sendable {
    pub let index: u32
    pub let value: u32
    pub let flags: u32
    pub let reserved: u32

    pub static fun make(index: u32, value: u32, enabled: bool = true) -> FunctionConst
    spec { effects no_alloc, no_recursion } {
        FunctionConst(index: index, value: value, flags: enabled ? 1 : 0, reserved: 0)
    }
    pub fun isEnabled() -> bool spec { effects no_alloc, no_recursion } { (self.flags & 1) != 0 }
    pub fun asBool() -> bool spec { effects no_alloc, no_recursion } { self.value != 0 }
}

/// 32-byte (2 x 16B) Metal 4 (`-std=metal4.0`) `metal::tensor` 2D/4D descriptor for shader ML & denoising (`@repr(C)`).
@repr(C)
pub struct TensorDesc: Equatable, Sendable {
    pub let dim0: u32
    pub let dim1: u32
    pub let dim2: u32
    pub let dim3: u32
    pub let stride0: u32
    pub let stride1: u32
    pub let stride2: u32
    pub let elemKind: u32

    /// Constructs a 2D `[1, 1, height, width]` Metal 4 tensor descriptor (`elemKind`: `16`=f16, `32`=f32).
    pub static fun make2D(height: u32, width: u32, elemKind: u32 = 16) -> TensorDesc
    spec { effects no_alloc, no_recursion } {
        let h: u32 = height == 0 ? 1 : (height > 4096 ? 4096 : height)
        let w: u32 = width == 0 ? 1 : (width > 4096 ? 4096 : width)
        TensorDesc(dim0: 1, dim1: 1, dim2: h, dim3: w, stride0: h *% w, stride1: h *% w, stride2: w, elemKind: elemKind)
    }

    /// Constructs a 4D NCHW `[batch, channels, height, width]` Metal 4 tensor descriptor (`<= 256` per axis).
    pub static fun make4D(batch: u32, channels: u32, height: u32, width: u32, elemKind: u32 = 16) -> TensorDesc
    spec { effects no_alloc, no_recursion } {
        let n: u32 = batch == 0 ? 1 : (batch > 256 ? 256 : batch)
        let c: u32 = channels == 0 ? 1 : (channels > 256 ? 256 : channels)
        let h: u32 = height == 0 ? 1 : (height > 256 ? 256 : height)
        let w: u32 = width == 0 ? 1 : (width > 256 ? 256 : width)
        let s1: u32 = h *% w
        TensorDesc(dim0: n, dim1: c, dim2: h, dim3: w, stride0: c *% s1, stride1: s1, stride2: w, elemKind: elemKind)
    }

    /// Total logical tensor element count (`dim0 * dim1 * dim2 * dim3`).
    pub fun totalElements() -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.dim0 <= 4096 && self.dim1 <= 4096 && self.dim2 <= 4096 && self.dim3 <= 4096
    } {
        ((self.dim0 as u64) * (self.dim1 as u64)) * ((self.dim2 as u64) * (self.dim3 as u64))
    }

    /// RUP-certified 2D tensor element offset (`0 <= result < dim2 * dim3`).
    pub fun offset2D(y: u32, x: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires self.dim2 >= 1 && self.dim2 <= 4096 && self.dim3 >= 1 && self.dim3 <= 4096
        requires y < self.dim2 && x < self.dim3
        ensures result < self.dim2 * self.dim3
    } {
        y * self.dim3 + x
    }

    /// RUP-certified 4D NCHW tensor element offset (`0 <= result < dim0 * dim1 * dim2 * dim3`).
    pub fun offset4D(n: u32, c: u32, y: u32, x: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.dim0 >= 1 && self.dim0 <= 256 && self.dim1 >= 1 && self.dim1 <= 256
        requires self.dim2 >= 1 && self.dim2 <= 256 && self.dim3 >= 1 && self.dim3 <= 256
        requires n < self.dim0 && c < self.dim1 && y < self.dim2 && x < self.dim3
        ensures result < ((self.dim0 as u64) * (self.dim1 as u64)) * ((self.dim2 as u64) * (self.dim3 as u64))
    } {
        let hw: u64 = (self.dim2 as u64) * (self.dim3 as u64)
        let chw: u64 = (self.dim1 as u64) * hw
        (n as u64) * chw + (c as u64) * hw + (y as u64) * (self.dim3 as u64) + (x as u64)
    }
}

/// CPU-executable reference semantics for MSL 4.0 threadgroup barriers, SIMD-group reductions, and atomics.
pub struct Metal4Gpu: Sendable {
    /// Synchronization point mirroring MSL `threadgroup_barrier(mem_flags::mem_threadgroup)`.
    pub static fun threadgroupBarrier() spec { effects no_alloc, no_recursion } { return }

    /// SIMD-group `f32` sum mirroring MSL `simd_sum(x)` across `width` active lanes (`<= 32`).
    pub static fun simdSumF32(_ lanes: Span<f32>, width: usize = 32) -> f32
    spec { effects no_alloc, no_recursion } {
        let n: usize = width <= lanes.count ? (width <= 32 ? width : 32) : (lanes.count <= 32 ? lanes.count : 32)
        var acc: f32 = 0.0
        for i in 0..n { acc = acc + lanes[i] }
        acc
    }

    /// SIMD-group `u32` sum mirroring MSL `simd_sum(x)` across `width` active lanes (`<= 32`).
    pub static fun simdSumU32(_ lanes: Span<u32>, width: usize = 32) -> u32
    spec { effects no_alloc, no_recursion } {
        let n: usize = width <= lanes.count ? (width <= 32 ? width : 32) : (lanes.count <= 32 ? lanes.count : 32)
        var acc: u32 = 0
        for i in 0..n { acc +%= lanes[i] }
        acc
    }

    /// Safe bounds-checked atomic fetch-add mirroring MSL `atomic_fetch_add_explicit(&bins[bin], delta, memory_order_relaxed)`.
    pub static fun atomicFetchAddU32(bins: inout Span<u32>, bin: usize, delta: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bin < bins.count
        ensures bin < bins.count
    } {
        let prev: u32 = bins[bin]
        bins[bin] = prev +% delta
        prev
    }
}

#assert(reflect.sizeOf(Half4) == 16)
#assert(reflect.sizeOf(Texture2DDesc) == 16)
#assert(reflect.sizeOf(ThreadgroupTile2D) == 16)
#assert(reflect.sizeOf(FunctionConst) == 16)
#assert(reflect.sizeOf(TensorDesc) == 32)

suite "al.std.gpu.metal_dsl — MSL 4.0 GPU Types, RUP Tile/Texture/Tensor Bounds & Builtins" {
    test "Half4 IEEE-754 f16 pack/unpack, Texture2DDesc, ThreadgroupTile2D, TensorDesc & Metal4Gpu" {
        let c: Half4 = Half4.fromF32(1.0, 0.5, -2.25, 0.0)
        let u: Half4 = Half4.fromPackedU64(c.toPackedU64())
        expect(u == c && u.x == 1.0 && u.y == 0.5 && u.z == -2.25 && u.w == 0.0)

        let tex: Texture2DDesc = Texture2DDesc.make(width: 8, height: 4, access: .read)
        expect(tex.linearIndex(x: 7, y: 3) == 31)

        let tile: ThreadgroupTile2D = ThreadgroupTile2D.make(tgW: 16, tgH: 16, halo: 1)
        expect(tile.tileWidth() == 18 && tile.tileHeight() == 18 && tile.tileElements() == 324)
        expect(tile.haloIndex(lx: 0, ly: 0, dx: -1, dy: -1) == 0 && tile.haloIndex(lx: 15, ly: 15, dx: 1, dy: 1) == 323)

        let td: TensorDesc = TensorDesc.make4D(batch: 2, channels: 4, height: 8, width: 8)
        expect(td.totalElements() == 512 && td.offset4D(n: 1, c: 3, y: 7, x: 7) == 511)

        var bins = Span<u32>(stack: 4)
        expect(Metal4Gpu.atomicFetchAddU32(&bins, bin: 2, delta: 5) == 0 && bins[2] == 5)
    }
}
