/// Wave 115 (`t1221` — `W115-B`) Verification Suite: Hardware `FEAT_BF16` `bfmmla`, `FEAT_SHA3` `bcax`/`rax1`, & `FEAT_RDM` `sqrdmlah`.
///
/// Proves exact single-instruction ARM64 lowering (`bfmmla.4s`, `bcax.16b`, `rax1.2d`, `sqrdmlah.4s`) on
/// Apple Silicon M2–M6 / ARMv8.6-A and bit-exact portable fallbacks on x86_64, WASM32, & RISC-V 64 (`0` leaks):
/// 1. `Simd4<f32>.bfmmla`: 2x2x4 BF16 matrix multiply-accumulate (16 FMAs in 1 hardware instruction);
/// 2. `Simd2<u64>.bcax` & `.rax1`: Keccak/SHA-3 Chi (`a ^ (b & ~c)`) & Theta (`a ^ rotl64(b, 1)`) primitives;
/// 3. `Simd4<u32>.sqrdmlah`: Q31 fixed-point saturating rounding doubling multiply-accumulate (incl. rounding & saturation).
proven mod compiler.tests.t_w115_bfmmla_sha3_rdm_intrinsics

/// Exported `FEAT_BF16` 2x2x4 matrix multiply kernel (lowers to 1 ARM64 `bfmmla.4s`).
pub fun kernelBfmmla(_ acc: Simd4<f32>, _ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd4<f32>
spec { effects no_alloc, no_recursion } { acc.bfmmla(a, b) }

/// Exported `FEAT_SHA3` Keccak Chi & Theta kernels (lower to 1 ARM64 `bcax.16b` & `rax1.2d`).
pub fun kernelBcax(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>
spec { effects no_alloc, no_recursion } { a.bcax(b, c) }

pub fun kernelRax1(_ a: Simd2<u64>, _ b: Simd2<u64>) -> Simd2<u64>
spec { effects no_alloc, no_recursion } { a.rax1(b) }

/// Exported `FEAT_RDM` Q31 DSP kernel (lowers to 1 ARM64 `sqrdmlah.4s`).
pub fun kernelSqrdmlah(_ acc: Simd4<u32>, _ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd4<u32>
spec { effects no_alloc, no_recursion } { acc.sqrdmlah(a, b) }

private fun packBf16(_ lo: f32, _ hi: f32) -> u32
spec { effects no_alloc, no_recursion } {
    (Math.f32ToBits(lo) >> 16) | (Math.f32ToBits(hi) & 0xFFFF_0000)
}

test "W115 FEAT_BF16 bfmmla computes exact 2x2x4 BF16 matrix multiply-accumulate" {
    // A = [[1.0, 2.0, 3.0, 4.0], [-1.0, 0.5, -2.0, 4.0]]
    // B^T = [[2.0, -1.0, 0.5, 1.0], [1.0, 1.0, 1.0, 1.0]]
    // acc = [10.0, 20.0, 30.0, 40.0] -> C = [15.5, 30.0, 30.5, 41.5]
    let a: Simd4<u32> = Simd4<u32>.make(packBf16(1.0, 2.0), packBf16(3.0, 4.0), packBf16(-1.0, 0.5), packBf16(-2.0, 4.0))
    let b: Simd4<u32> = Simd4<u32>.make(packBf16(2.0, -1.0), packBf16(0.5, 1.0), packBf16(1.0, 1.0), packBf16(1.0, 1.0))
    let acc: Simd4<f32> = Simd4<f32>.make(10.0, 20.0, 30.0, 40.0)
    let res: Simd4<f32> = kernelBfmmla(acc, a, b)
    expect(res.lane(0) == 15.5 && res.lane(1) == 30.0 && res.lane(2) == 30.5 && res.lane(3) == 41.5)
}

test "W115 FEAT_SHA3 bcax and rax1 compute exact Keccak Chi and Theta steps with MSB wrap" {
    let a: Simd2<u64> = Simd2<u64>.make(0xF0F0_F0F0_1234_5678, 0x0123_4567_89AB_CDEF)
    let b: Simd2<u64> = Simd2<u64>.make(0xFFFF_0000_AAAA_5555, 0xFFFF_FFFF_FFFF_FFFF)
    let c: Simd2<u64> = Simd2<u64>.make(0x00FF_FFFF_0F0F_F0F0, 0xF0F0_F0F0_F0F0_F0F0)
    let chi: Simd2<u64> = kernelBcax(a, b, c)
    expect(chi.lane(0) == 0x0FF0_F0F0_B294_537D && chi.lane(1) == 0x0E2C_4A68_86A4_C2E0)

    let ra: Simd2<u64> = Simd2<u64>.make(0x0000_0000_0000_0000, 0x1111_2222_3333_4444)
    let rb: Simd2<u64> = Simd2<u64>.make(0x8000_0000_0000_0001, 0xC000_0000_0000_0005)
    let theta: Simd2<u64> = kernelRax1(ra, rb)
    expect(theta.lane(0) == 0x0000_0000_0000_0003 && theta.lane(1) == 0x9111_2222_3333_444F)
}

test "W115 FEAT_RDM sqrdmlah computes exact Q31 saturating rounding doubling multiply-accumulate" {
    // Lane 0: 0.125 + 0.5*0.5 = 0.375 (0x3000_0000)
    // Lane 1: 0.25 + 0.5*(-0.5) = 0.0 (0x0000_0000)
    // Lane 2: 0.75 + 0.5*0.5 = +1.0 -> saturates to INT32_MAX (0x7FFF_FFFF)
    // Lane 3: -0.75 + 0.5*(-0.5) = -1.0 -> INT32_MIN (0x8000_0000)
    let acc: Simd4<u32> = Simd4<u32>.make(0x1000_0000, 0x2000_0000, 0x6000_0000, 0xA000_0000)
    let a: Simd4<u32> = Simd4<u32>.make(0x4000_0000, 0x4000_0000, 0x4000_0000, 0x4000_0000)
    let b: Simd4<u32> = Simd4<u32>.make(0x4000_0000, 0xC000_0000, 0x4000_0000, 0xC000_0000)
    let q31: Simd4<u32> = kernelSqrdmlah(acc, a, b)
    expect(q31.lane(0) == 0x3000_0000 && q31.lane(1) == 0x0000_0000)
    expect(q31.lane(2) == 0x7FFF_FFFF && q31.lane(3) == 0x8000_0000)

    // Rounding half-up & INT32_MIN * INT32_MIN positive saturation check
    let rAcc: Simd4<u32> = Simd4<u32>.make(0, 0x7FFF_FFFF, 0x8000_0000, 0)
    let rA: Simd4<u32> = Simd4<u32>.make(0x4000_0000, 0x8000_0000, 0x8000_0000, 0x8000_0000)
    let rB: Simd4<u32> = Simd4<u32>.make(1, 0x8000_0000, 0x7FFF_FFFF, 0x8000_0000)
    let rOut: Simd4<u32> = kernelSqrdmlah(rAcc, rA, rB)
    expect(rOut.lane(0) == 1 && rOut.lane(1) == 0x7FFF_FFFF && rOut.lane(2) == 0x8000_0000 && rOut.lane(3) == 0x7FFF_FFFF)
}
