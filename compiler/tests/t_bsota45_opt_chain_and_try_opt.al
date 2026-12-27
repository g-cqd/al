/// Wave 60 (`t910`, `BSOTA-45` Decision #3) Regression Suite:
/// 1. Optional chaining: `a?.b`, `a?.b?.c`, `a?.method(...)`, `cfg?.host ?? "localhost"`, `if let h = cfg?.host`,
///    and short-circuit non-evaluation of side effects when receiver is `nil`.
/// 2. `try? expr` (`throws(E) -> T?`, zero hidden allocations): `i64?`, `f64?`, `bool?`, `Str?`, `Span<u8>?`, `Struct?`,
///    composing with `??` (`(try? parsePositive(...)) ?? -1`) and `if let v = try? parsePositive(...)`.
proven mod compiler.tests.t_bsota45_opt_chain_and_try_opt

pub struct ChainLeaf {
    pub let value: i64
    pub let label: Str

    pub fun scaled(_ factor: i64, _ calls: inout Span<i64>) -> i64
    spec { effects no_alloc, no_recursion; requires calls.count >= 1 }
    {
        calls[0] +%= 1
        self.value *% factor
    }
}

pub struct ChainMid {
    pub let leaf: ChainLeaf?
}

pub struct ChainRoot {
    pub let mid: ChainMid?
    pub let host: Str
    pub let port: i64
}

private enum ParseOptErr {
    case badInput
    case nonPositive
}

private fun parsePositive(_ x: i64) throws(ParseOptErr) -> i64
spec { effects no_alloc, no_recursion }
{
    if x < 0 { throw ParseOptErr.badInput }
    if x == 0 { throw ParseOptErr.nonPositive }
    x *% 2
}

private fun parseFloatOpt(_ ok: bool) throws(ParseOptErr) -> f64
spec { effects no_alloc, no_recursion }
{
    if !ok { throw ParseOptErr.badInput }
    3.25
}

private fun parseBoolOpt(_ ok: bool) throws(ParseOptErr) -> bool
spec { effects no_alloc, no_recursion }
{
    if !ok { throw ParseOptErr.badInput }
    true
}

private fun parseStrOpt(_ ok: bool) throws(ParseOptErr) -> Str
spec { effects no_alloc, no_recursion }
{
    if !ok { throw ParseOptErr.badInput }
    "hello_try_opt"
}

private fun parseSpanOpt(_ ok: bool) throws(ParseOptErr) -> Span<u8>
spec { effects no_alloc, no_recursion }
{
    if !ok { throw ParseOptErr.badInput }
    b"span_ok"
}

private fun parseLeafOpt(_ ok: bool) throws(ParseOptErr) -> ChainLeaf
spec { effects no_alloc, no_recursion }
{
    if !ok { throw ParseOptErr.badInput }
    ChainLeaf(value: 77, label: "leaf77")
}

test "t910: optional chaining a?.b, a?.b?.c, cfg?.host ?? fallback, and if let h = cfg?.host" {
    var someCfg: ChainRoot? = ChainRoot(mid: ChainMid(leaf: ChainLeaf(value: 42, label: "ok")), host: "127.0.0.1", port: 8080)
    var nilCfg: ChainRoot?
    var partialCfg: ChainRoot? = ChainRoot(mid: nil, host: "partial", port: 9090)

    let h1: Str = someCfg?.host ?? "localhost"
    let h2: Str = nilCfg?.host ?? "localhost"
    expect((h1 as *u8)[0] == '1' && (h2 as *u8)[0] == 'l')

    let p1: i64 = someCfg?.port ?? 0
    let p2: i64 = nilCfg?.port ?? 1234
    expect(p1 == 8080 && p2 == 1234)

    let deep1: i64 = someCfg?.mid?.leaf?.value ?? 0
    let deep2: i64 = partialCfg?.mid?.leaf?.value ?? -5
    let deep3: i64 = nilCfg?.mid?.leaf?.value ?? -9
    expect(deep1 == 42 && deep2 == -5 && deep3 == -9)

    let lbl1: Str = someCfg?.mid?.leaf?.label ?? "none"
    let lbl2: Str = partialCfg?.mid?.leaf?.label ?? "none"
    expect((lbl1 as *u8)[0] == 'o' && (lbl2 as *u8)[0] == 'n')

    var seenPort: i64 = 0
    if let p = someCfg?.port { seenPort = p }
    expect(seenPort == 8080)

    var missedPort = true
    if let p = nilCfg?.port {
        missedPort = false
        let _u: i64 = p
    }
    expect(missedPort)
}

test "t910: optional chaining a?.method(...) short-circuits side effects when receiver is nil" {
    var calls = Span<i64>(stack: 1)
    var nilLeaf: ChainLeaf?
    let rNil: i64 = nilLeaf?.scaled(3, &calls) ?? -1
    expect(rNil == -1 && calls[0] == 0)

    var someLeaf: ChainLeaf? = ChainLeaf(value: 14, label: "x")
    let rSome: i64 = someLeaf?.scaled(3, &calls) ?? -1
    expect(rSome == 42 && calls[0] == 1)

    var nilRoot: ChainRoot?
    let rChainNil: i64 = nilRoot?.mid?.leaf?.scaled(2, &calls) ?? -2
    expect(rChainNil == -2 && calls[0] == 1)

    var okRoot: ChainRoot? = ChainRoot(mid: ChainMid(leaf: ChainLeaf(value: 21, label: "y")), host: "h", port: 1)
    let rChainOk: i64 = okRoot?.mid?.leaf?.scaled(2, &calls) ?? -2
    expect(rChainOk == 42 && calls[0] == 2)
}

test "t910: try? expr converts throws(E) -> T? across i64/f64/bool/Str/Span/Struct and composes with ?? and if let" {
    let okN: i64 = (try? parsePositive(21)) ?? -1
    let badN1: i64 = (try? parsePositive(-5)) ?? -1
    let badN2: i64 = (try? parsePositive(0)) ?? -2
    expect(okN == 42 && badN1 == -1 && badN2 == -2)

    var boundOk: i64 = 0
    if let v = try? parsePositive(15) { boundOk = v }
    expect(boundOk == 30)

    var boundErr = true
    if let v = try? parsePositive(-1) {
        boundErr = false
        let _u: i64 = v
    }
    expect(boundErr)

    expect(((try? parseFloatOpt(true)) ?? 0.0) == 3.25)
    expect(((try? parseFloatOpt(false)) ?? 9.5) == 9.5)

    expect(((try? parseBoolOpt(true)) ?? false) == true)
    expect(((try? parseBoolOpt(false)) ?? false) == false)

    let sOk: Str = (try? parseStrOpt(true)) ?? "fallback"
    let sErr: Str = (try? parseStrOpt(false)) ?? "fallback"
    expect((sOk as *u8)[0] == 'h' && (sErr as *u8)[0] == 'f')

    let defSp: Span<u8> = b"def"
    let spOk: Span<u8> = (try? parseSpanOpt(true)) ?? defSp
    let spErr: Span<u8> = (try? parseSpanOpt(false)) ?? defSp
    expect(spOk.count == 7 && spOk[0] == 's')
    expect(spErr.count == 3 && spErr[0] == 'd')

    let lfOk: ChainLeaf = (try? parseLeafOpt(true)) ?? ChainLeaf(value: 0, label: "z")
    let lfErr: ChainLeaf = (try? parseLeafOpt(false)) ?? ChainLeaf(value: 9, label: "z")
    expect(lfOk.value == 77 && lfErr.value == 9)
}
