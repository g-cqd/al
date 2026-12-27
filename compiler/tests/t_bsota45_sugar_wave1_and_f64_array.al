/// Wave 59 (`t901` + `t908`) Regression Suite:
/// 1. `t901`: Bit-exact IEEE-754 `Array<f64>`, `Array<f32>`, and `Dictionary<i64, f64>` lowering (`10.5`, `-0.0`, `pi`).
/// 2. `BSOTA-45 E5`: Struct field defaults (`ServerCfg()`, partial overrides `ServerCfg(host: "...")`, `ServerCfg(port: 9090)`).
/// 3. `BSOTA-45 C6`: Safe `"\(myStruct)"` interpolation dispatching `CustomStringConvertible.description()`.
/// 4. `BSOTA-45 A2`: Swift `SE-0345` optional shorthand (`if let x`, `guard let x else`, `while let x`).
/// 5. `BSOTA-45 F1`: `al.std.core.result` (`Result<T, E>` storage bridge into `throws(E)`).
proven mod compiler.tests.t_bsota45_sugar_wave1_and_f64_array

use al.std.collections.array
use al.std.collections.dictionary
use al.std.core.protocols
use al.std.core.result

pub struct ServerCfg {
    pub var host: Str = "localhost"
    pub var port: u16 = 8080
    pub var tls: bool = true
    pub var timeout: f64 = 2.5
}

pub struct TagBadge: CustomStringConvertible {
    pub let code: u32

    pub fun description() -> Str
    spec { effects no_alloc, no_recursion }
    {
        self.code == 1 ? "badge:alpha" : "badge:beta"
    }
}

private enum ParseErr {
    case empty
    case range
}

private fun guardShorthandDouble(_ opt: i64?) -> i64
spec { effects no_alloc, no_recursion }
{
    guard let opt else { return -1 }
    opt *% 2
}

private fun extractRes(_ r: Result<i64, ParseErr>) throws(ParseErr) -> i64
spec { effects no_alloc, no_recursion }
{
    try r.get()
}

private fun addFive(_ x: i64) -> i64
spec { effects no_alloc, no_recursion }
{
    x +% 5
}

test "t901: Array<f64>, Array<f32>, and Dictionary<i64, f64> preserve bit-exact IEEE-754 floats" {
    var a = Array<f64>(capacity: 4)
    a.append(10.5)
    a.append(-0.0)
    a.append(3.141592653589793)
    expect(a.count == 3)
    expect(a[0] == 10.5)
    expect(a.get(0) == 10.5)
    // Verify -0.0 preserves its IEEE-754 sign bit (1.0 / -0.0 == -inf < 0.0)
    expect(a[1] == 0.0 && (1.0 / a[1]) < 0.0)
    expect(a[2] == 3.141592653589793)
    expect(a.get(2) == 3.141592653589793)

    a[0] = -42.25
    expect(a[0] == -42.25)
    let popped: f64 = a.pop() ?? 0.0
    expect(popped == 3.141592653589793)

    var lit: Array<f64> = [10.5, -0.0, 2.718281828459045]
    expect(lit[0] == 10.5 && (1.0 / lit[1]) < 0.0 && lit[2] == 2.718281828459045)

    var f32s = Array<f32>(capacity: 2)
    f32s.append(1.25)
    f32s.append(-0.5)
    expect(f32s[0] == 1.25 && f32s[1] == -0.5)

    var d = Dictionary<i64, f64>(capacity: 4)
    d.set(1, 2.718281828459045)
    d[2] = 6.283185307179586
    expect((d.get(1) ?? 0.0) == 2.718281828459045)
    expect(d[2] == 6.283185307179586)
}

test "BSOTA-45 E5: struct field defaults populate omitted fields cleanly in Cfg() and partial overrides" {
    let c0 = ServerCfg()
    expect((c0.host as *u8)[0] == 'l' && c0.port == 8080 && c0.tls && c0.timeout == 2.5)

    let c1 = ServerCfg(host: "127.0.0.1")
    expect((c1.host as *u8)[0] == '1' && c1.port == 8080 && c1.tls && c1.timeout == 2.5)

    let c2 = ServerCfg(port: 9090, tls: false)
    expect((c2.host as *u8)[0] == 'l' && c2.port == 9090 && !c2.tls && c2.timeout == 2.5)
}

test "BSOTA-45 C6: CustomStringConvertible struct interpolation dispatches description() safely" {
    let b1 = TagBadge(code: 1)
    let b2 = TagBadge(code: 2)
    let s1: Span<u8> = "x=\(b1)"
    let s2: Span<u8> = "y=\(b2)"
    expect(s1.count == 13 && s1[0] == 'x' && s1[2] == 'b' && s1[8] == 'a')
    expect(s2.count == 12 && s2[0] == 'y' && s2[2] == 'b' && s2[8] == 'b')
}

test "BSOTA-45 A2: SE-0345 if let x, guard let x else, and while let x shorthand" {
    var maybe: i64? = 21
    var got: i64 = 0
    if let maybe { got = maybe +% 1 }
    expect(got == 22)

    var noneV: i64?
    var missed = true
    if let noneV { missed = false
        let _u: i64 = noneV }
    expect(missed)

    expect(guardShorthandDouble(maybe) == 42)
    expect(guardShorthandDouble(noneV) == -1)

    var cur: i64? = 42
    var acc: i64 = 0
    while let cur limit 8 {
        acc +%= cur
        break
    }
    expect(acc == 42)

    var emptyCur: i64?
    while let emptyCur limit 8 {
        acc +%= emptyCur
        break
    }
    expect(acc == 42)
}

test "BSOTA-45 F1: Result<T, E> bridges cleanly with throws(E) via .get() and .map()" {
    let okR: Result<i64, ParseErr> = Result.ok(37)
    let errR: Result<i64, ParseErr> = Result.err(ParseErr.range)
    let mapped: Result<i64, ParseErr> = okR.map(addFive)
    expect(mapped.isOk && !mapped.isErr && mapped.getOr(0) == 42)
    expect(errR.isErr && !errR.isOk && errR.getOr(99) == 99)

    var v: i64 = 0
    do { v = try extractRes(mapped) } catch _ { v = -1 }
    expect(v == 42)

    var ec: u64 = 99
    do { let _x: i64 = try extractRes(errR) } catch e { ec = e }
    expect(ec == 1)
}
