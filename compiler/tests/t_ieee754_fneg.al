/// E2E Regression Suite — `t748` IEEE-754 Unary Float Negation (`-x` -> LLVM `fneg`).
///
/// Verifies bit-exact sign-bit flipping on `+0.0`, `-0.0`, finite values, `NaN`, and SIMD float
/// vectors (`Simd4<f32>`, `Simd2<f64>`, `Simd8<f32>`) across `-O0`, `-O2`, `-O3`, `--sanitize=all`,
/// and `al emit-llvm` (`fneg float` / `fneg double`).
proven mod al.compiler.tests.t_ieee754_fneg

@export("al_fneg32")
pub fun negF32(_ x: f32) -> f32 spec { effects no_alloc, no_recursion } { -x }

@export("al_fneg64")
pub fun negF64(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { -x }

pub fun negSimd4F32(_ v: Simd4<f32>) -> Simd4<f32> spec { effects no_alloc, no_recursion } { -v }
pub fun negSimd2F64(_ v: Simd2<f64>) -> Simd2<f64> spec { effects no_alloc, no_recursion } { -v }
pub fun negSimd8F32(_ v: Simd8<f32>) -> Simd8<f32> spec { effects no_alloc, no_recursion } { -v }

test "IEEE-754 f32 unary negation flips sign bit on +0.0, -0.0, finite values, and NaN" {
    let z32: f32 = 0.0
    let nz32: f32 = negF32(z32)
    expect(nz32.bitPattern == 0x8000_0000)
    expect((-z32).bitPattern == 0x8000_0000)
    expect((-nz32).bitPattern == 0x0000_0000)
    expect(negF32(nz32).bitPattern == 0x0000_0000)

    let litNegZero32: f32 = -0.0
    expect(litNegZero32.bitPattern == 0x8000_0000)

    let v32: f32 = 3.5
    expect((-v32) == -3.5 && (-v32).bitPattern == (v32.bitPattern ^ 0x8000_0000))

    let nan32: f32 = f32.nan
    let negNan32: f32 = -nan32
    expect(negNan32.bitPattern == (nan32.bitPattern ^ 0x8000_0000))
    expect((-negNan32).bitPattern == nan32.bitPattern)
}

test "IEEE-754 f64 unary negation flips sign bit on +0.0, -0.0, finite values, and NaN" {
    let z64: f64 = 0.0
    let nz64: f64 = negF64(z64)
    expect(nz64.bitPattern == 0x8000_0000_0000_0000)
    expect((-z64).bitPattern == 0x8000_0000_0000_0000)
    expect((-nz64).bitPattern == 0x0000_0000_0000_0000)
    expect(negF64(nz64).bitPattern == 0x0000_0000_0000_0000)

    let litNegZero64: f64 = -0.0
    expect(litNegZero64.bitPattern == 0x8000_0000_0000_0000)

    let v64: f64 = 3.5
    expect((-v64) == -3.5 && (-v64).bitPattern == (v64.bitPattern ^ 0x8000_0000_0000_0000))

    let nan64: f64 = f64.nan
    let negNan64: f64 = -nan64
    expect(negNan64.bitPattern == (nan64.bitPattern ^ 0x8000_0000_0000_0000))
    expect((-negNan64).bitPattern == nan64.bitPattern)
}

test "IEEE-754 SIMD float unary negation preserves -0.0 sign bit across Simd4<f32>, Simd2<f64>, and Simd8<f32>" {
    let z4: Simd4<f32> = Simd4<f32>.splat(0.0)
    let nz4: Simd4<f32> = -z4
    expect(nz4[0].bitPattern == 0x8000_0000 && nz4[3].bitPattern == 0x8000_0000)
    expect((-nz4)[0].bitPattern == 0x0000_0000)

    let z2: Simd2<f64> = Simd2<f64>.splat(0.0)
    let nz2: Simd2<f64> = -z2
    expect(nz2[0].bitPattern == 0x8000_0000_0000_0000 && nz2[1].bitPattern == 0x8000_0000_0000_0000)
    expect((-nz2)[0].bitPattern == 0x0000_0000_0000_0000)

    let z8: Simd8<f32> = Simd8<f32>.splat(0.0)
    let nz8: Simd8<f32> = -z8
    expect(nz8[0].bitPattern == 0x8000_0000 && nz8[7].bitPattern == 0x8000_0000)
    expect((-nz8)[7].bitPattern == 0x0000_0000)
}
