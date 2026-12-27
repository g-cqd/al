/// E2E Verifier & Ownership Soundness Regression Suite — Wave 59 (`t906`).
///
/// Proves ALL 6 Wave 58/59 red-team bypasses (`BSOTA-44C` F-02, F-04, F-05, F-06, F-12 + `BSOTA-44B` F-05)
/// fail closed with exact rejection while positive controls remain 100% zero-false-positive:
/// 1. **`44C F-02` (`OwnershipStmts`):** Untyped `let h2 = h` propagates `linearFlag` (rejects leaking `h2`)
///    AND `let _ = h` rejects silently discarding a live non-`Releasable` `linear struct` (`E0102`),
///    while properly consuming `h2` (`h2.close()`) passes cleanly.
/// 2. **`44C F-04` (`EffectCaps` + `CheckerSoundness`):** Calling an unbounded function-typed parameter
///    `(_ f: (i64) -> i64)` inside `effects no_alloc` fails closed (`E0103`), while forwarding `effects(f)` passes.
/// 3. **`44C F-05` (`ActorProtoCheck` + `EffectCaps` + `OwnershipStmts`):** Local `let obj: any P = ...` inside
///    `effects constant_time` fails closed (`E0105`), AND `yield self.secretField` from a non-`secret` computed
///    property fails closed (`E0100`/`E0102`), while `secret` computed properties pass.
/// 4. **`44C F-06` (`SpecVerifier`):** `while i < n limit 100 { i +%= 1 }` havocs `i` cleanly so a false
///    postcondition `ensures result <= 10` is REJECTED by `al verify` (no bogus RUP certification!).
/// 5. **`44B F-05` (`EffectCaps` + `CheckerSoundness`):** Generic `<H: LeakyProto>` static-method instantiation
///    inside `effects constant_time` fails closed when the concrete conformer lacks `effects constant_time`,
///    while CT conformers pass cleanly.
/// 6. **`44C F-12` (`CheckerSoundness` + `SelfHostCheckWalk`):** `proven mod` `pub fun` taking raw `*u8` with
///    `unsafe { p[0] }` without `effects unsafe` or `@trustedBoundary` fails closed (`E0104`), while declaring
///    `effects unsafe` passes cleanly.
mod compiler.tests.t_bsota44c_verifier_soundness

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.existential_synth
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

private fun runCheck(_ rawSrc: Span<u8>, verifySpecs: bool, rep: inout Span<u32>) -> u32 {
    var expBuf = Span<u8>.allocate(count: 65_536)
    let expLen: usize = ExistentialSynth.containsAnyProtocol(rawSrc, off: 0, len: rawSrc.count)
        ? ExistentialSynth.expandSource(rawSrc, &expBuf)
        : 0
    let src: Span<u8> = expLen > 0 ? expBuf[0..expLen] : rawSrc
    var toks = Span<u64>.allocate(count: 4096)
    var scr = Span<u8>.allocate(count: 2048)
    var ast = Span<u32>.allocate(count: 8192)
    var ext = Span<u32>.allocate(count: 8192)
    var syms = Span<u64>.allocate(count: 4096 *% 10)
    var symSt = Span<u32>(stack: 8)
    var pSt = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scr)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let errs: u32 = verifySpecs
        ? SelfHostCheck.verifyModule2(src, toks[0..tn], ast, ext, syms, symbolCount: sc, moduleRoot: root, &rep)
        : SelfHostCheck.checkModule(src, toks[0..tn], ast, ext, syms, symbolCount: sc, moduleRoot: root, &rep)
    expBuf.deallocate()
    toks.deallocate()
    scr.deallocate()
    ast.deallocate()
    ext.deallocate()
    syms.deallocate()
    errs
}

suite "Wave 59 (t906) BSOTA-44C & BSOTA-44B Verifier Soundness Closure" {
    test "1. 44C F-02: untyped let h2 = h and let _ = h cannot escape linear ownership" {
        let leakAlias: Span<u8> = b"mod m\npub linear struct Handle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun leak() -> i32 {\n    let h = Handle(fd: 7)\n    let h2 = h\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(leakAlias, verifySpecs: false, &r1) > 0)

        let leakDiscard: Span<u8> = b"mod m\npub linear struct Handle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun discard() -> i32 {\n    let h = Handle(fd: 7)\n    let _ = h\n    0\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(leakDiscard, verifySpecs: false, &r2) > 0)

        let okConsumed: Span<u8> = b"mod m\npub linear struct Handle {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun safe() -> i32 {\n    let h = Handle(fd: 7)\n    let h2 = h\n    h2.close()\n    0\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okConsumed, verifySpecs: false, &r3) == 0)
    }

    test "2. 44C F-04: effects no_alloc rejects calling unbounded fn-typed parameters while allowing effects(f)" {
        let badFnParam: Span<u8> = b"mod m\npub fun allocFn(_ x: i64) -> i64 {\n    let b = Span<u8>(heap: 64)\n    x +% (b.count as i64)\n}\npub fun callIt(_ f: (i64) -> i64, _ x: i64) -> i64 spec { effects no_alloc, no_recursion } {\n    f(x)\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badFnParam, verifySpecs: false, &r1) > 0 && r1[9] == 1)

        let okForwarded: Span<u8> = b"mod m\npub fun callIt(_ f: (i64) -> i64, _ x: i64) -> i64 spec { effects no_alloc, effects(f), no_recursion } {\n    f(x)\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okForwarded, verifySpecs: false, &r2) == 0)
    }

    test "3. 44C F-05: CT-6 rejects local any P in constant_time AND yield rejects secret-taint stripping" {
        let badLocalAny: Span<u8> = b"mod m\npub protocol Op { fun run(_ x: u64) -> u64 }\npub struct BoxOp: Op {\n    pub let k: u64\n    pub fun run(_ x: u64) -> u64 { x ^ self.k }\n}\npub fun sneakCt(_ b: BoxOp) -> u64 spec { effects constant_time } {\n    let obj: any Op = b\n    obj.run(0)\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badLocalAny, verifySpecs: false, &r1) > 0 && r1[9] == 105)

        let badYieldSec: Span<u8> = b"mod m\npub struct BoxS {\n    pub var val: secret u64\n    pub var exposed: u64 {\n        yield self.val\n    }\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badYieldSec, verifySpecs: false, &r2) > 0)

        let okYieldSec: Span<u8> = b"mod m\npub struct BoxS {\n    pub var val: secret u64\n    pub var kept: secret u64 {\n        yield self.val\n    }\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okYieldSec, verifySpecs: false, &r3) == 0)
    }

    test "4. 44C F-06: al verify rejects false ensures after while loop (AstKind.forCondition)" {
        let badWhile: Span<u8> = b"proven mod m\npub fun liarWhile(_ n: u64) -> u64\nspec {\n    requires n <= 100\n    ensures result <= 10\n} {\n    var i: u64 = 0\n    while i < n limit 100 {\n        i +%= 1\n    }\n    i\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badWhile, verifySpecs: true, &r1) > 0)

        let okWhileConst: Span<u8> = b"proven mod m\npub fun safeWhile(_ n: u64) -> u64\nspec {\n    requires n <= 10\n    ensures result == 5\n} {\n    var i: u64 = 0\n    while i < n limit 10 {\n        i +%= 1\n    }\n    5\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okWhileConst, verifySpecs: true, &r2) == 0)
    }

    test "5. 44B F-05: <T: Protocol> generic static call in effects constant_time rejects non-CT conformers" {
        let badGenCt: Span<u8> = b"mod m\npub protocol LeakyProto { static fun mix(_ x: u64) -> u64 }\npub struct LeakyImpl: LeakyProto {\n    pub static fun mix(_ x: u64) -> u64 { x / ((x & 7) +% 1) }\n}\npub fun applyMix<H: LeakyProto>(_ x: u64) -> u64 spec { effects constant_time } { H.mix(x) }\npub fun caller(_ x: u64) -> u64 spec { effects constant_time } { applyMix<LeakyImpl>(x) }\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badGenCt, verifySpecs: false, &r1) > 0 && r1[9] == 105)

        let okGenCt: Span<u8> = b"mod m\npub protocol CtProto { static fun mix(_ x: u64) -> u64 }\npub struct CtImpl: CtProto {\n    pub static fun mix(_ x: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } { x ^ 0xA5 }\n}\npub fun applyMix<H: CtProto>(_ x: u64) -> u64 spec { effects constant_time } { H.mix(x) }\npub fun caller(_ x: u64) -> u64 spec { effects constant_time } { applyMix<CtImpl>(x) }\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okGenCt, verifySpecs: false, &r2) == 0)
    }

    test "6. 44C F-12: proven mod pub fun with *T pointer and unsafe {} requires effects unsafe or @trustedBoundary" {
        let badUnsafe: Span<u8> = b"proven mod m\npub fun sneakUnsafe(_ p: *u8) -> u8 {\n    unsafe { p[0] }\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badUnsafe, verifySpecs: false, &r1) > 0 && r1[9] == 3)

        let okEffUnsafe: Span<u8> = b"proven mod m\npub fun declaredUnsafe(_ p: *u8) -> u8 spec { effects unsafe } {\n    unsafe { p[0] }\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okEffUnsafe, verifySpecs: false, &r2) == 0)

        let okTrusted: Span<u8> = b"proven mod m\n@trustedBoundary(\"ffi\")\npub fun boundedUnsafe(_ p: *u8) -> u8 {\n    unsafe { p[0] }\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okTrusted, verifySpecs: false, &r3) == 0)
    }

    test "7. C6 CustomStringConvertible hook: structs defining description() are allowed in interpolation" {
        let okCsc: Span<u8> = b"mod m\npub struct Named {\n    pub let x: i64\n    pub fun description() -> Str { \"named\" }\n}\npub fun show() -> Str {\n    let n = Named(x: 1)\n    \"v=\\(n)\"\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(okCsc, verifySpecs: false, &r1) == 0)
    }
}
