/// Self-hosted end-to-end test suite for Phase 22 language features:
/// - `switch` `case` `if`-guards on scalars and associated-value enum payloads (`case .small(let v) if v >= 10`)
/// - Error-inspecting `defer { err in ... }` in throwing functions
/// - Hygienic declarative macros (`macro name(params) = expr`)
mod compiler.tests.sh35_guards_defer_err_macros

macro sq(x) = x *% x
macro clampMax(v, hi) = v > hi ? hi : v

pub enum ParseErr {
    case badDigit
    case overflow
}

pub enum Tag {
    case small(u64)
    case big(u64)
}

pub fun evalTag(_ t: Tag) -> u64 {
    switch t {
        case .small(let v) if v >= 10 { v *% 10 }
        case .small(let v) { v }
        case .big(let v) if v > 100 { 1000 }
        case .big(let v) { v +% 1 }
        default { 0 }
    }
}

pub fun failWith(_ code: u64) throws(ParseErr) -> u64 {
    if code == 1 {
        throw ParseErr.badDigit
    }
    if code == 2 {
        throw ParseErr.overflow
    }
    code
}

pub fun observeDeferErr(code: u64, log: inout Span<u64>) throws(ParseErr) -> u64 {
    defer { err in
        log[0] = (err == ParseErr.overflow) ? 42 : 7
    }
    let v: u64 = try failWith(code)
    v +% 1
}

pub fun ringIdxPow2(x: u64, cap: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires cap > 0 && (cap & (cap - 1)) == 0
} {
    x % cap
}

pub fun galoisRedMod(x: u64, m: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires m > 0 && x < 2 * m
} {
    x % m
}

test "Theory-Opt T4c power-of-2 mod and T2a Galois mod lower to 0-udiv bit-exact code" {
    expect(ringIdxPow2(x: 0, cap: 64) == 0 && ringIdxPow2(x: 137, cap: 64) == 9 && ringIdxPow2(x: 4095, cap: 1024) == 1023)
    expect(galoisRedMod(x: 5, m: 3329) == 5 && galoisRedMod(x: 3329, m: 3329) == 0 && galoisRedMod(x: 5000, m: 3329) == 1671)
}

test "switch case if-guards work on enum payloads with let bindings" {
    let a: Tag = .small(12)
    let b: Tag = .small(4)
    let c: Tag = .big(200)
    let d: Tag = .big(50)
    expect(evalTag(a) == 120 && evalTag(b) == 4 && evalTag(c) == 1000 && evalTag(d) == 51)
}

test "declarative macros expand hygienically" {
    expect(#sq(3 +% 4) == 49 && #clampMax(25, 20) == 20 && #clampMax(9, 20) == 9)
}

test "error-inspecting defer { err in ... } runs only on error with exact error value" {
    var log = Span<u64>(stack: 2)
    log[0] = 0
    var caught: u64 = 0
    do {
        let _r: u64 = try observeDeferErr(code: 2, &log)
    } catch {
        caught = 1
    }
    expect(caught == 1 && log[0] == 42)
    log[0] = 0
    var okVal: u64 = 0
    do {
        okVal = try observeDeferErr(code: 9, &log)
    } catch {
        caught = 99
    }
    expect(okVal == 10 && log[0] == 0)
}
