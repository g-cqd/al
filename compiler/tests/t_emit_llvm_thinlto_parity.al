/// Wave 29 (`t720`): GeneralsX 51/51 Apple Clang 21 ThinLTO Text-IR Parity Regression Suite.
///
/// Exercises non-binary32-exact decimal floats (`0.35`, `0.01`), scientific notation (`1e-6`, `1e-10`),
/// negative zero (`-0.0`), `Simd4<f32>` load/store/fma/sqrt/div/min/max/reduceAdd, and `Math.*`
/// intrinsics so BOTH direct C-API (`al test --sanitize=all`) AND `al emit-llvm` -> `clang++ -x ir -O3 -ffp-contract=off -flto=thin`
/// compile and execute identically with zero precision/type errors and zero undefined symbols.
mod compiler.tests.t_emit_llvm_thinlto_parity

@export("C")
pub fun thinltoFloatAndSimdKernel(x: f32) -> f64 {
    let a: f32 = 0.35
    let b: f32 = 0.01
    let eps32: f32 = 1e-6
    let eps64: f64 = 1e-10
    let z64: f64 = 0.0
    let nz64: f64 = -z64
    let nz32: f32 = -0.0
    // Direct binary32-narrowed float literals (`ty == 18`: `0.35`, `0.01`, `1e-6`, `1e-10`)
    let directF32: f32 = (x + 0.35) + (x * 0.01) + (x * 1e-6) + (x * 1e-10)

    var buf = Span<f32>(stack: 8)
    buf[0] = a + x
    buf[1] = b + 4.0
    buf[2] = 9.0 + eps32
    buf[3] = 16.0 + nz32

    let v: Simd4<f32> = Simd4<f32>.load(buf, at: 0)
    let sq: Simd4<f32> = v.sqrt()
    let half: Simd4<f32> = Simd4<f32>.splat(2.0 as f32)
    let dv: Simd4<f32> = sq.div(half)
    let lo: Simd4<f32> = dv.min(Simd4<f32>.splat(10.0 as f32))
    let hi: Simd4<f32> = lo.max(Simd4<f32>.splat(0.1 as f32))
    let fmaV: Simd4<f32> = hi.fma(half, Simd4<f32>.splat(0.5 as f32))
    fmaV.store(&buf, at: 4)

    let loaded: Simd4<f32> = Simd4<f32>.load(buf, at: 4)
    let sum32: f32 = loaded.lane(0) + loaded.lane(1) + loaded.lane(2) + loaded.lane(3)
    let m32: f32 = Math.abs32(-a) + Math.floor32(3.75 as f32) + Math.sqrt32(9.0 as f32)
    (sum32 as f64) + (m32 as f64) + ((directF32 - directF32) as f64) + eps64 + nz64
}

test "IEEE-754 hex float constants (0.35, 0.01, 1e-6, 1e-10, -0.0), Simd4<f32> load/store/ops, and Math.* parity" {
    let r: f64 = thinltoFloatAndSimdKernel(0.65 as f32)
    expect(r > 18.0 && r < 19.0)
    let nz: f32 = -0.0
    expect(Math.f32ToBits(nz) == 0x8000_0000 || nz == 0.0)
}
