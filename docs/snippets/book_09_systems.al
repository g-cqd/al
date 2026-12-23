mod docs.snippets.book_09_systems

// al:region simd_blend
use al.std.intrinsics.simd

pub fun blendRGBA(_ a: Simd4<f32>, _ b: Simd4<f32>, alpha: f32) -> Simd4<f32> {
    let t: Simd4<f32> = Simd4<f32>.splat(alpha)
    let inv: Simd4<f32> = Simd4<f32>.splat(1.0 - alpha)
    b.fma(t, a.mul(inv))
}
// al:endregion simd_blend

// al:region byte_slab
pub linear struct ByteSlab {
    let base: u64
    pub let size: usize

    pub init(size: usize) spec { effects unsafe } {
        let cap: usize = size == 0 ? 64 : size
        Self(base: UnsafeRawBuffer.alloc(bytes: cap as u64), size: cap)
    }

    pub fun readU8(at index: usize) -> u8 spec { effects unsafe } {
        if self.base == 0 || index >= self.size { return 0 }
        UnsafeRawBuffer.load<u8>(self.base, at: index as u64)
    }

    pub consuming fun release() spec { effects unsafe } {
        if self.base != 0 { UnsafeRawBuffer.free(self.base) }
    }
}
// al:endregion byte_slab

// al:region platform_caps
pub struct PlatformCaps {
    pub static let isApple: bool = Target.os != .linux
    pub static let isMacOS: bool = Target.os == .macOS

    pub static fun rtldDefault() -> u64 {
        switch Target.os {
            case .macOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .iOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .linux { 0 }
        }
    }
}
// al:endregion platform_caps

test "systems snippets execute cleanly" {
    let slab: ByteSlab = unsafe { ByteSlab(size: 64) }
    expect(slab.size == 64)
    unsafe { slab.release() }
    let a: Simd4<f32> = Simd4<f32>.splat(2.0)
    let b: Simd4<f32> = Simd4<f32>.splat(6.0)
    let mid: Simd4<f32> = blendRGBA(a, b, alpha: 0.5)
    expect(mid.lane(0) == 4.0)
    expect(PlatformCaps.rtldDefault() == 0xFFFF_FFFF_FFFF_FFFE || PlatformCaps.rtldDefault() == 0)
}
