/// Wave 66 (`t969`, `BSOTA-48B`) Sugar & Codegen Regression Suite:
/// - `F-07`: Optional chaining `c.next()?.val` evaluates side-effecting receivers (`c.next()`) EXACTLY ONCE (`calls == 1`, NOT `2`!).
/// - `F-08`: `Span<Str>` literals & Wave-64 ternary `cond ? ["a", "b"] : ["c", "d"]` pass `LLVMVerifyModule` with exact string values.
/// - `F-10`: Default parameters on throwing vs non-throwing overloads (`calc(3)` vs `try? calc(3)`) resolve cleanly without `E0302`.
/// - `F-11`: Implicit-capture `.iter().filter { ... }.map { ... }.fold(0, +)` works in tail-return expression position (and `return`!).
/// - `F-12`: Signedness preserved on inferred `let r = b?.x ?? -2` so `"\(r)"` prints `"-2"`, NOT unsigned `"18446744073709551614"`!
proven mod compiler.tests.t_bsota48b_sugar_codegen_fixes

use al.std.collections.array
use al.std.collections.iter

pub struct OptBox {
    pub let val: i64
    pub let x: i64
}

pub struct OnceProducer {
    pub var calls: i64

    pub mutating fun next() -> OptBox?
    spec { effects no_alloc, no_recursion }
    {
        self.calls +%= 1
        OptBox(val: self.calls *% 10, x: 42)
    }

    pub mutating fun nextNil() -> OptBox?
    spec { effects no_alloc, no_recursion }
    {
        self.calls +%= 1
        nil
    }
}

pub fun calc(_ x: i64, scale: i64 = 10) -> i64
spec { effects no_alloc, no_recursion }
{
    x *% scale
}

pub fun calc(_ x: i64, scale: i64 = 10) throws(i32) -> i64
spec { effects no_alloc, no_recursion }
{
    if x < 0 { throw 1 }
    x *% scale +% 1
}

private fun tailCaptureSum(_ xs: Span<i64>, _ floor: i64, _ scale: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    xs.iter().filter { $0 > floor }.map { $0 *% scale }.fold(0, +)
}

private fun returnCaptureSum(_ xs: Span<i64>, _ floor: i64, _ bias: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    return xs.iter().filter { $0 >= floor }.map { $0 +% bias }.fold(0, +)
}

test "F-07: optional chaining evaluates side-effecting receiver c.next()?.val EXACTLY ONCE" {
    var p = OnceProducer(calls: 0)
    let v1: i64 = p.next()?.val ?? -1
    expect(v1 == 10 && p.calls == 1)

    let v2: i64 = p.next()?.val ?? -1
    expect(v2 == 20 && p.calls == 2)

    let vNil: i64 = p.nextNil()?.val ?? -7
    expect(vNil == -7 && p.calls == 3)
}

test "F-08: Span<Str> literals and ternary Span<Str> compile & preserve exact strings" {
    let xs: Span<Str> = ["alpha", "beta"]
    expect(xs.count == 2)
    let a: Str = xs[0]
    let b: Str = xs[1]
    expect((a as *u8)[0] == 'a' && (a as *u8)[4] == 'a')
    expect((b as *u8)[0] == 'b' && (b as *u8)[3] == 'a')

    let tFlag = true
    let fFlag = false
    let ys: Span<Str> = tFlag ? ["gamma", "delta"] : ["eps", "zeta"]
    let zs: Span<Str> = fFlag ? ["gamma", "delta"] : ["eps", "zeta"]
    let y0: Str = ys[0]
    let y1: Str = ys[1]
    let z0: Str = zs[0]
    let z1: Str = zs[1]
    expect(ys.count == 2 && (y0 as *u8)[0] == 'g' && (y1 as *u8)[0] == 'd')
    expect(zs.count == 2 && (z0 as *u8)[0] == 'e' && (z1 as *u8)[0] == 'z')
}

test "F-10: default parameters on throwing vs non-throwing overloads resolve cleanly without E0302" {
    let a: i64 = calc(3)
    let b: i64 = calc(3, scale: 5)
    let c: i64 = (try? calc(3)) ?? -1
    let d: i64 = (try? calc(-1)) ?? -9
    let e: i64 = (try? calc(3, scale: 5)) ?? -1
    var f: i64 = 0
    do { f = try calc(4) } catch _ { f = -1 }
    expect(a == 30 && b == 15 && c == 31 && d == -9 && e == 16 && f == 41)
}

test "F-11: implicit-capture .iter() pipeline works in tail-return and explicit return positions" {
    let xs: Span<i64> = [1, 2, 3, 4, 5]
    // > 2 -> [3, 4, 5], * 10 -> [30, 40, 50], sum == 120
    expect(tailCaptureSum(xs, 2, 10) == 120)
    // >= 3 -> [3, 4, 5], + 1 -> [4, 5, 6], sum == 15
    expect(returnCaptureSum(xs, 3, 1) == 15)
}

test "F-12: inferred let r = b?.x ?? -2 preserves signedness so interpolation prints -2" {
    var bNil: OptBox?
    let r = bNil?.x ?? -2
    let txt: Span<u8> = "\(r)"
    expect(r == -2)
    expect(txt.count == 2 && txt[0] == '-' && txt[1] == '2')

    var bSome: OptBox? = OptBox(val: 1, x: -7)
    let rSome = bSome?.x ?? -2
    let txtSome: Span<u8> = "\(rSome)"
    expect(rSome == -7)
    expect(txtSome.count == 2 && txtSome[0] == '-' && txtSome[1] == '7')
}
