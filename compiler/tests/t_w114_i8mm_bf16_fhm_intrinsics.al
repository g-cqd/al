/// Wave 114 (`t1215` — `W114-A`) Verification Suite: Hardware `FEAT_I8MM`, `FEAT_BF16`, & `FEAT_FHM` Intrinsics.
///
/// Proves exact hardware ARM64 lowering (single `smmla`, `ummla`, `usdot`, `bfdot`, `fmlal`, `fmlal2`
/// instructions on Apple Silicon M2–M6 / ARMv8.6-A) and portable fallbacks across x86_64/WASM32/RISC-V 64:
/// 1. `Simd4<u32>.smmla`: 2x2x8 signed int8 matrix multiply-accumulate with mixed signs;
/// 2. `Simd4<u32>.ummla`: 2x2x8 unsigned uint8 matrix multiply-accumulate (values > 127);
/// 3. `Simd4<u32>.usdot`: 4-lane unsigned x signed byte dot product;
/// 4. `Simd4<f32>.bfdot`: 4-lane packed BF16 dot product;
/// 5. `Simd4<f32>.fmlal` & `.fmlal2`: widening FP16 even/odd lane multiply-accumulate.
proven mod compiler.tests.t_w114_i8mm_bf16_fhm_intrinsics

/// Exported `FEAT_I8MM` kernels (lower to 1 ARM64 `smmla` / `ummla` / `usdot` instruction each).
pub fun kernelSmmla(_ acc: Simd4<u32>, _ a: Simd16<u8>, _ b: Simd16<u8>) -> Simd4<u32>
spec { effects no_alloc, no_recursion } { acc.smmla(a, b) }

pub fun kernelUmmla(_ acc: Simd4<u32>, _ a: Simd16<u8>, _ b: Simd16<u8>) -> Simd4<u32>
spec { effects no_alloc, no_recursion } { acc.ummla(a, b) }

pub fun kernelUsdot(_ acc: Simd4<u32>, _ a: Simd16<u8>, _ b: Simd16<u8>) -> Simd4<u32>
spec { effects no_alloc, no_recursion } { acc.usdot(a, b) }

/// Exported `FEAT_BF16` kernel (lowers to 1 ARM64 `bfdot` instruction).
pub fun kernelBfdot(_ acc: Simd4<f32>, _ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd4<f32>
spec { effects no_alloc, no_recursion } { acc.bfdot(a, b) }

/// Exported `FEAT_FHM` kernel (lowers to ARM64 `fmlal` + `fmlal2`).
pub fun kernelFhmDot(_ acc: Simd4<f32>, _ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd4<f32>
spec { effects no_alloc, no_recursion } { acc.fmlal(a, b).fmlal2(a, b) }

private fun packBf16(_ lo: f32, _ hi: f32) -> u32
spec { effects no_alloc, no_recursion } {
    (Math.f32ToBits(lo) >> 16) | (Math.f32ToBits(hi) & 0xFFFF_0000)
}

private fun packF16(_ evenLo: f32, _ oddHi: f32) -> u32
spec { effects no_alloc, no_recursion } {
    (Math.f32ToF16Bits(evenLo) as u32) | ((Math.f32ToF16Bits(oddHi) as u32) << 16)
}

test "W114 FEAT_I8MM smmla, ummla, and usdot compute exact 2x2x8 GEMM and mixed-sign dot products" {
    // 1. SMMLA: A = [[1,-2,3,-4,5,-6,7,-8], [-1,1,-1,1,-1,1,-1,1]], B^T = [[2;8], [1..8]], acc = [10,20,30,40]
    let sa: Simd16<u8> = Simd16<u8>.make(1, 0xFE, 3, 0xFC, 5, 0xFA, 7, 0xF8, 0xFF, 1, 0xFF, 1, 0xFF, 1, 0xFF, 1)
    let sb: Simd16<u8> = Simd16<u8>.make(2, 2, 2, 2, 2, 2, 2, 2, 1, 2, 3, 4, 5, 6, 7, 8)
    let sRes: Simd4<u32> = kernelSmmla(Simd4<u32>.make(10, 20, 30, 40), sa, sb)
    expect((sRes.lane(0) as i32) == 2 && (sRes.lane(1) as i32) == -16)
    expect((sRes.lane(2) as i32) == 30 && (sRes.lane(3) as i32) == 44)

    // 2. UMMLA: A = [[200;8], [1..8]], B^T = [[10;8], [255,0,0,0,0,0,0,1]], acc = [1,2,3,4]
    let ua: Simd16<u8> = Simd16<u8>.make(200, 200, 200, 200, 200, 200, 200, 200, 1, 2, 3, 4, 5, 6, 7, 8)
    let ub: Simd16<u8> = Simd16<u8>.make(10, 10, 10, 10, 10, 10, 10, 10, 255, 0, 0, 0, 0, 0, 0, 1)
    let uRes: Simd4<u32> = kernelUmmla(Simd4<u32>.make(1, 2, 3, 4), ua, ub)
    expect(uRes.lane(0) == 16_001 && uRes.lane(1) == 51_202 && uRes.lane(2) == 363 && uRes.lane(3) == 267)

    // 3. USDOT: unsigned a x signed b per 4-byte group
    let da: Simd16<u8> = Simd16<u8>.make(200, 200, 200, 200, 250, 0, 100, 50, 255, 255, 255, 255, 10, 20, 30, 40)
    let db: Simd16<u8> = Simd16<u8>.make(0xFF, 0xFF, 0xFF, 0xFF, 2, 127, 0xFD, 4, 1, 1, 1, 1, 0xFE, 3, 0xFC, 5)
    let dRes: Simd4<u32> = kernelUsdot(Simd4<u32>.make(1000, 0, 5, 100), da, db)
    expect((dRes.lane(0) as i32) == 200 && (dRes.lane(1) as i32) == 400)
    expect((dRes.lane(2) as i32) == 1025 && (dRes.lane(3) as i32) == 220)
}

test "W114 FEAT_BF16 bfdot and FEAT_FHM fmlal/fmlal2 compute exact packed float dot products" {
    let acc: Simd4<f32> = Simd4<f32>.make(1.0, -2.0, 0.5, 100.0)

    // 1. BFDOT: 4 lanes of (lo * lo + hi * hi) + acc
    let ba: Simd4<u32> = Simd4<u32>.make(packBf16(2.0, 3.0), packBf16(-1.5, 4.0), packBf16(0.25, 8.0), packBf16(10.0, -2.0))
    let bb: Simd4<u32> = Simd4<u32>.make(packBf16(4.0, 5.0), packBf16(2.0, -0.5), packBf16(4.0, 0.125), packBf16(3.0, 5.0))
    let bfRes: Simd4<f32> = kernelBfdot(acc, ba, bb)
    expect(bfRes.lane(0) == 24.0 && bfRes.lane(1) == -7.0 && bfRes.lane(2) == 2.5 && bfRes.lane(3) == 120.0)

    // 2. FHM FMLAL (low 4 FP16 lanes 0..3) & FMLAL2 (high 4 FP16 lanes 4..7)
    // fa = [2.0, 3.0, -1.5, 4.0 | 0.25, 8.0, 10.0, -2.0]
    // fb = [4.0, 5.0,  2.0,-0.5 | 4.0, 0.125, 3.0, 5.0]
    let fa: Simd4<u32> = Simd4<u32>.make(packF16(2.0, 3.0), packF16(-1.5, 4.0), packF16(0.25, 8.0), packF16(10.0, -2.0))
    let fb: Simd4<u32> = Simd4<u32>.make(packF16(4.0, 5.0), packF16(2.0, -0.5), packF16(4.0, 0.125), packF16(3.0, 5.0))
    let loOnly: Simd4<f32> = acc.fmlal(fa, fb)
    expect(loOnly.lane(0) == 9.0 && loOnly.lane(1) == 13.0 && loOnly.lane(2) == -2.5 && loOnly.lane(3) == 98.0)
    let fullFhm: Simd4<f32> = kernelFhmDot(acc, fa, fb)
    expect(fullFhm.lane(0) == 10.0 && fullFhm.lane(1) == 14.0 && fullFhm.lane(2) == 27.5 && fullFhm.lane(3) == 88.0)
}
