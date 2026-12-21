/// Self-hosted AX-2 `invariant { ... }` parser & formal verifier test suite (positive + adversarial).
mod compiler.verify.invariant_tests

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.invariant_verify

/// Helper running full pure-`al` lex -> parse -> `InvariantVerifier.verifyModuleInvariants` on `bytes`.
pub struct InvariantTestHarness {
    pub static fun run(_ bytes: Span<u8>, rep: inout Span<u32>) -> u32 {
        if bytes.count > 1_000_000 {
            return 998
        }
        var toks: Span<u64> = Span<u64>(stack: 512)
        var scratch: Span<u8> = Span<u8>(stack: 16)
        let _tn: usize = al_lex_tokenize(bytes, &toks, &scratch)
        var ast: Span<u32> = Span<u32>(stack: 1024)
        var extra: Span<u32> = Span<u32>(stack: 512)
        var st: Span<u32> = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(bytes, toks, &ast, &extra, &st)
        if st[3] != 0 || root == 0 {
            return 999
        }
        InvariantVerifier.verifyModuleInvariants(bytes, toks, ast, extra, moduleRoot: root, &rep)
    }
}

test "AX-2 self-host: valid struct & actor invariant blocks pass and certify RUP proofs" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let okStruct: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  let cap: u64\n  invariant {\n    self.head < 64\n    self.cap <= 64\n  }\n  pub mutating fun reset() {\n    self.head = 0\n  }\n}\n",
        &rep
    )
    let okActor: u32 = InvariantTestHarness.run(
        b"mod t\npub actor Vault {\n  private var bal: u64\n  invariant { self.bal <= 1000 }\n  pub mutating fun zero() { self.bal = 0 }\n}\n",
        &rep
    )
    expect(okStruct == 0)
    expect(okActor == 0)
    expect(rep[3] >= 2)
}

test "AX-2 self-host R3: pub var field in invariant is rejected" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let errs: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Leaky {\n  pub var head: u64\n  invariant { self.head < 64 }\n}\n",
        &rep
    )
    expect(errs > 0)
}

test "AX-2 self-host R1: contradictory & irreflexive invariants are rejected" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let e1: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Bad1 {\n  private var x: u64\n  invariant {\n    self.x < 5\n    self.x > 10\n  }\n}\n",
        &rep
    )
    let e2: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Bad2 {\n  private var x: u64\n  invariant { self.x < self.x }\n}\n",
        &rep
    )
    expect(e1 > 0)
    expect(e2 > 0)
}

test "AX-2 self-host R4: mutating method violating or unprovably mutating invariant fails closed" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let eViol: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub mutating fun smash() { self.head = 99 }\n}\n",
        &rep
    )
    let eBranch: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub mutating fun sneaky(flag: bool) {\n    if flag { self.head = 99 }\n  }\n}\n",
        &rep
    )
    let eUnk: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub mutating fun setAny(v: u64) { self.head = v }\n}\n",
        &rep
    )
    let eEarlyRet: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub mutating fun sneakyRet(f: bool) {\n    self.head = 99\n    if f { return }\n    self.head = 0\n  }\n}\n",
        &rep
    )
    let eBadInit: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub init() {}\n}\n",
        &rep
    )
    let okInit: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: u64\n  invariant { self.head < 64 }\n  pub init() { self.head = 0 }\n}\n",
        &rep
    )
    expect(eViol > 0)
    expect(eBranch > 0)
    expect(eUnk > 0)
    expect(eEarlyRet > 0)
    expect(eBadInit > 0)
    expect(okInit == 0)
}

test "RT-AX-2P1: all 7 thread-11 exploits (defer order, field-vs-field, extend, inout arg, self=, i64.max, false, ctor)" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    // 1. defer ordering bypass: defer { self.x = 999 } runs AFTER self.x = 0!
    let eDefer: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x >= 0 && self.x < 10 }\n  pub mutating fun breakViaDefer() {\n    defer { self.x = 999 }\n    self.x = 0\n  }\n}\n",
        &rep
    )
    // 2. field-vs-field relational invariant: bad fails, valid passes!
    let eRelBad: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: i64\n  private var cap: i64\n  invariant { self.head < self.cap }\n  pub mutating fun breakRing() {\n    self.head = 999\n    self.cap = 1\n  }\n}\n",
        &rep
    )
    let okRel: u32 = InvariantTestHarness.run(
        b"mod t\npub struct Ring {\n  private var head: i64\n  private var cap: i64\n  invariant { self.head < self.cap }\n  pub mutating fun reset() {\n    self.head = 0\n    self.cap = 64\n  }\n}\n",
        &rep
    )
    // 3. extend S method bypass
    let eExt: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n}\nextend S {\n  pub mutating fun breakExt() { self.x = 999 }\n}\n",
        &rep
    )
    // 4. inout self.x call arg & whole self = S(x: 999) bypass
    let eMutArg: u32 = InvariantTestHarness.run(
        b"mod t\nfun bump(v: inout i64) { v = 999 }\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n  pub mutating fun breakArg() { bump(&self.x) }\n}\n",
        &rep
    )
    let eSelfAssign: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n  pub mutating fun breakSelf() { self = S(x: 999) }\n}\n",
        &rep
    )
    // 5. R1 i64.max overflow & invariant { false }
    let eMax: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x > 9223372036854775807 && self.x < 0 }\n}\n",
        &rep
    )
    let eFalse: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { false }\n}\n",
        &rep
    )
    // 6. Memberwise S(x: 999) construction bypass (and valid S(x: 5) passes!)
    let eCtorBad: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n}\npub fun main() -> i32 {\n  let s: S = S(x: 999)\n  0\n}\n",
        &rep
    )
    let okCtor: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n}\npub fun main() -> i32 {\n  let s: S = S(x: 5)\n  0\n}\n",
        &rep
    )
    expect(eDefer > 0)
    expect(eRelBad > 0)
    expect(okRel == 0)
    expect(eExt > 0)
    expect(eMutArg > 0)
    expect(eSelfAssign > 0)
    expect(eMax > 0)
    expect(eFalse > 0)
    expect(eCtorBad > 0)
    expect(okCtor == 0)
}

test "RT-AX-2P1-v2: init+memberwise S(x: 999), ternary ctor, 17th defer overflow & 2-field cycle" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    // H-1: S defines `init()`, caller constructs memberwise `S(x: 999)`
    let eInitCtor: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n  pub init() { self.x = 0 }\n}\npub fun f() -> i32 {\n  let s: S = S(x: 999)\n  0\n}\n",
        &rep
    )
    // H-2: memberwise `S(x: 999)` hidden inside ternary
    let eTern: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n}\npub fun f() -> i32 {\n  let s: S = true ? S(x: 999) : S(x: 0)\n  0\n}\n",
        &rep
    )
    // M-1: 17th defer fails closed!
    let eDef17: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var x: i64\n  invariant { self.x < 10 }\n  pub mutating fun f() {\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { let _a: i32 = 1 }\n    defer { self.x = 999 }\n    self.x = 0\n  }\n}\n",
        &rep
    )
    // M-2: 2-field relational cycle `self.a < self.b && self.b < self.a`
    let eCycle: u32 = InvariantTestHarness.run(
        b"mod t\npub struct S {\n  private var a: i64\n  private var b: i64\n  invariant { self.a < self.b && self.b < self.a }\n}\n",
        &rep
    )
    expect(eInitCtor > 0)
    expect(eTern > 0)
    expect(eDef17 > 0)
    expect(eCycle > 0)
}
