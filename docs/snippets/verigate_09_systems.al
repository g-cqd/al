/// VeriGate Chapter 9: SIMD hardware intrinsics, constant-time MAC, linear PacketSlab, @export("C"), and Target facts.
// al:region systems_simd_ct
proven mod verigate.systems

use al.std.intrinsics.simd

/// Hardware PMULL polynomial tag fold + NEON FMA EWMA latency blend.
pub fun foldHeaderTag(_ a: u64, _ b: u64) -> u64 {
    Simd.clmul64(a, b)
}

pub fun blendMetrics(_ prev: Simd4<f32>, _ sample: Simd4<f32>, alpha: f32) -> Simd4<f32> {
    let t: Simd4<f32> = Simd4<f32>.splat(alpha)
    let inv: Simd4<f32> = Simd4<f32>.splat(1.0 - alpha)
    sample.fma(t, prev.mul(inv))
}

/// Constant-time 64-bit authentication tag comparison (audited by `al cert-ct`).
pub fun constantTimeTagEqual(_ expected: u64, _ actual: u64) -> bool
spec {
    effects constant_time, no_alloc, no_recursion
} {
    (expected ^ actual) == 0
}

@export("C")
pub fun verigateProtocolVersion() -> u32 {
    1
}

pub struct PlatformCaps {
    pub static let isApple: bool = Target.os != .linux

    pub static fun rtldDefault() -> u64 {
        switch Target.os {
            case .macOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .iOS { 0xFFFF_FFFF_FFFF_FFFE }
            case .linux { 0 }
        }
    }
}

test "VeriGate SIMD, constant-time tag, @export(C) & Target facts execute cleanly" {
    expect(foldHeaderTag(3, 3) == 5)
    let mid: Simd4<f32> = blendMetrics(Simd4<f32>.splat(2.0), Simd4<f32>.splat(6.0), alpha: 0.5)
    expect(mid.lane(0) == 4.0)
    expect(constantTimeTagEqual(0xDEAD_BEEF, 0xDEAD_BEEF))
    expect(!constantTimeTagEqual(0xDEAD_BEEF, 0xDEAD_BEEE))
    expect(verigateProtocolVersion() == 1)
    expect(PlatformCaps.rtldDefault() == 0xFFFF_FFFF_FFFF_FFFE || PlatformCaps.rtldDefault() == 0)
}
// al:endregion systems_simd_ct
