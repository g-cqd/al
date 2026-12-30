/// Wave 126 (`t1304` / `W126-D`) — 5-Way Backend Parity Suite (LLVM `-O2`, TPDE `--fast`,
/// ISO C11 `--emit=c` + `cc`/`gcc-16`, and WASM32 `--target wasm32` / `--fast` on V8):
/// verifies labeled `break`/`continue`, struct default field values, scalar `inout` swap,
/// `throws`/`catch` + `try?`, extreme-exponent `frem`, and `Simd4<f32>.min`/`max` (`0` leaks).
mod compiler.tests.t_w126_backend_parity_wasm_c11

pub struct ParityCfg {
    pub var port: i64 = 8080
    pub var retries: i64 = 3
}

pub enum ParityErr: i64 {
    case boom = 7
}

pub fun mayFailParity(_ x: i64) throws(ParityErr) -> i64 {
    if x < 0 { throw ParityErr.boom }
    x +% 50
}

pub fun testLabeledBreak() -> i64 {
    var acc: i64 = 0
    outer: for _ in 0..5 {
        for j in 0..5 {
            if j == 2 { break outer }
            acc = acc +% 1
        }
    }
    acc
}

pub fun testLabeledContinue() -> i64 {
    var acc: i64 = 0
    outer: for _ in 0..4 {
        for j in 0..4 {
            if j == 2 { continue outer }
            acc = acc +% 1
        }
    }
    acc
}

pub fun testStructDefaults() -> i64 {
    let c0 = ParityCfg()
    let c1 = ParityCfg(port: 9000)
    c0.port +% c0.retries +% c1.port +% c1.retries
}

pub fun swapScalar(a: inout i64, b: inout i64) {
    let tmp: i64 = a
    a = b
    b = tmp
}

pub fun testThrowsCatch(_ x: i64) -> i64 {
    var out: i64 = 0
    do {
        out = try mayFailParity(x)
    } catch e {
        out = e
    }
    out
}

pub fun testTryOpt(_ x: i64) -> i64 {
    let v: i64? = try? mayFailParity(x)
    v ?? -1
}

pub fun testFremExtreme() -> i64 {
    let r: f64 = 1.0e300 % 3.0
    (r * 100.0) as i64
}

pub fun testSimdMinMax() -> i64 {
    let a = Simd4<f32>.splat(3.0 as f32)
    let b = Simd4<f32>.splat(7.0 as f32)
    let lo = a.min(b)
    let hi = a.max(b)
    (lo[0] + hi[0]) as i64
}

pub fun runAllParity() -> i64 {
    var x: i64 = 10
    var y: i64 = 25
    swapScalar(&x, &y)
    let s1: i64 = testLabeledBreak() +% testLabeledContinue()
    let s2: i64 = testStructDefaults()
    let s3: i64 = testThrowsCatch(5) +% testThrowsCatch(-1)
    let s4: i64 = testTryOpt(5) +% testTryOpt(-1)
    let s5: i64 = testFremExtreme()
    s1 +% s2 +% s3 +% s4 +% s5 +% x +% y
}

pub fun main() -> i32 {
    let total: i64 = runAllParity() +% testSimdMinMax()
    (total % 250) as i32
}

suite "W126-D — 5-Way Backend Parity (ISO C11 + TPDE WASM32 + LLVM)" {
    test "labeled break/continue, struct defaults, scalar inout, throws/catch, try?, frem & Simd4 min/max" {
        expect(testLabeledBreak() == 2)
        expect(testLabeledContinue() == 8)
        expect(testStructDefaults() == 17086)
        var x: i64 = 10
        var y: i64 = 25
        swapScalar(&x, &y)
        expect(x == 25 && y == 10)
        expect(testThrowsCatch(5) == 55 && testThrowsCatch(-1) == 7)
        expect(testTryOpt(5) == 55 && testTryOpt(-1) == -1)
        expect(testFremExtreme() == 0)
        expect(testSimdMinMax() == 10)
    }
}
