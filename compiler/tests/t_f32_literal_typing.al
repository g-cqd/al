/// Differential verification for contextual `f32` float-literal typing (`t609`, GeneralsX Wave 6).
///
/// Proves that unsuffixed float literals (`1.0`, `0.1`, `-1.0`, `0.5`) combined with `f32` operands
/// in `+`, `-`, `*`, `/`, `<`, `<=`, `>`, `>=`, `==`, `!=` stay in pure 32-bit IEEE-754 `f32`
/// (`0` ULP drift vs explicit `let one: f32 = 1.0`, `0` `fcvt d, s`), while `f64` expressions keep full 64-bit precision.
proven mod compiler.tests.t_f32_literal_typing

use al.std.intrinsics.simd

@export("C")
pub fun subFromOneF32(_ fy: f32) -> f32
spec { effects no_alloc, no_recursion } {
    1.0 - fy
}

@export("C")
pub fun lerpF32(_ a: f32, _ b: f32, _ t: f32) -> f32
spec { effects no_alloc, no_recursion } {
    (1.0 - t) * a + t * b
}

test "Unsuffixed float literals narrow contextually to f32 (0 ULP drift) while preserving f64 precision" {
    let fy: f32 = 0.33333334
    let one: f32 = 1.0
    let tenth: f32 = 0.1
    let negOne: f32 = -1.0
    let half: f32 = 0.5

    // 1. Differential 0-ULP check: `1.0 - fy` vs `one - fy`
    let rLit: f32 = 1.0 - fy
    let rExp: f32 = one - fy
    expect(Math.f32ToBits(rLit) == Math.f32ToBits(rExp))
    expect(Math.f32ToBits(subFromOneF32(fy)) == Math.f32ToBits(rExp))

    // 2. Addition, multiplication, division, unary negative literal, and chained `(1.0 - fy) * 0.5`
    expect(Math.f32ToBits(fy + 0.1) == Math.f32ToBits(fy + tenth))
    expect(Math.f32ToBits(0.1 * fy) == Math.f32ToBits(tenth * fy))
    expect(Math.f32ToBits(fy / 0.1) == Math.f32ToBits(fy / tenth))
    expect(Math.f32ToBits(-1.0 * fy) == Math.f32ToBits(negOne * fy))
    expect(Math.f32ToBits((1.0 - fy) * 0.5) == Math.f32ToBits((one - fy) * half))
    expect(Math.f32ToBits(lerpF32(2.0, 6.0, 0.25)) == Math.f32ToBits(3.0))

    // 3. Comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`) against unsuffixed literals
    let q: f32 = 0.25
    expect(q < 0.5 && q <= 0.25 && 0.5 > q && 0.25 >= q && q == 0.25 && q != 0.5)
    expect(1.0 - fy > 0.6 && 1.0 - fy < 0.7)

    // 4. Pure `f64` literals & mixed `f64` peers MUST preserve full 64-bit IEEE-754 precision!
    let dSum: f64 = 0.1 + 0.2
    let fSum: f32 = tenth + 0.2
    expect(Math.f64ToBits(dSum) != Math.f64ToBits(fSum as f64))
    let dPeer: f64 = 1.0
    let dTiny: f64 = dPeer + 0.000000000001
    expect(dTiny > dPeer)
}
