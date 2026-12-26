/// E2E Regression Suite — `@export("C")` / `@export("sym")`, `Simd4<f32>.min`/`.max`,
/// `0b` Binary & `0o` Octal Literals, Multiple `pub async fun` in One Module, and `*p as T` Precedence.
mod al.compiler.tests.t_export_c_bindgen_ftz

pub struct MlExportOps {
    @export("al_p28_add_scaled")
    pub static fun addScaled(_ a: i64, _ b: i64, scale: i64) -> i64
    spec {
        requires scale > 0
    } {
        (a +% b) *% scale
    }
}

@export("al_p28_clamp_f32")
pub fun clampF32(_ x: f32, lo: f32, hi: f32) -> f32 {
    let vx: Simd4<f32> = Simd4<f32>.splat(x)
    let vlo: Simd4<f32> = Simd4<f32>.splat(lo)
    let vhi: Simd4<f32> = Simd4<f32>.splat(hi)
    vx.max(vlo).min(vhi).lane(0)
}

pub async fun asyncFirst(_ x: u64) -> u64 {
    x +% 10
}

pub async fun asyncSecond(_ x: u64) -> u64 {
    x *% 3
}

test "@export(\"C\") / @export(\"sym\") wrappers & Simd4<f32>.min/.max" {
    expect(MlExportOps.addScaled(3, 4, scale: 6) == 42)
    let a: Simd4<f32> = Simd4<f32>.make(1.0, 5.0, -2.0, 8.0)
    let b: Simd4<f32> = Simd4<f32>.make(3.0, 2.0, 4.0, 6.0)
    let mn: Simd4<f32> = a.min(b)
    let mx: Simd4<f32> = a.max(b)
    expect(mn.lane(0) > 0.99 && mn.lane(0) < 1.01)
    expect(mn.lane(1) > 1.99 && mn.lane(1) < 2.01)
    expect(mn.lane(2) < -1.99 && mn.lane(2) > -2.01)
    expect(mx.lane(0) > 2.99 && mx.lane(0) < 3.01)
    expect(mx.lane(3) > 7.99 && mx.lane(3) < 8.01)
    let cl: f32 = clampF32(15.0, lo: 0.0, hi: 10.0)
    expect(cl > 9.99 && cl < 10.01)
    expect(al_p28_add_scaled(3, 4, scale: 6) == 42)
}

test "0b binary & 0o octal literals, *p as T precedence, and multiple pub async fun" {
    let binVal: u8 = 0b1010_0101
    let octVal: u32 = 0o755
    expect(binVal == 165 && octVal == 493)

    var bytes: Span<u8> = [0b0100_0001, 66, 67]
    let p: *u8 = bytes.rawPtr
    let first = *p as u64
    expect(first == 65)

    let r1: u64 = asyncFirst(5)
    let r2: u64 = asyncSecond(7)
    expect(r1 == 15 && r2 == 21)
}
