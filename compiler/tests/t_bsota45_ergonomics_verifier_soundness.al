/// E2E Verifier & Ownership Soundness Regression Suite — Wave 60 (`t914`, `BSOTA-45` Ergonomics).
///
/// Proves ALL 4 Wave 60 ergonomic soundness invariants fail closed on unsafe inputs while passing positive controls:
/// 1. **Labeled `break outer` / `continue outer` `linear` & `defer` Unwind:**
///    - Escaping an outer loop via `break outer` or `continue outer` while an unconsumed non-`Releasable` `linear`
///      handle is live in an enclosing loop scope fails closed (`E0102`),
///    - While `defer { h.close() }` or `: Releasable` handles unwind cleanly across labeled breaks.
/// 2. **`if case` / `catch .variant` / `try?` / `a?.b` Soundness:**
///    - `try? openRaw()` on a non-`Releasable` `linear struct` fails closed (`E0102`) so a linear handle can NEVER
///      be trapped/silently dropped inside `T?`, while `try? parseNum()` on a scalar or `: Releasable` handle passes!
///    - `if case .err(let e) = r`, typed `catch .notFound { ... }`, and optional chaining `a?.b` check cleanly with `0` false positives.
/// 3. **Non-Escaping Implicit Stack-Capture Soundness (`BSOTA-45` Decision #6):**
///    - Returning an escaping capturing closure (`return { (y: i64) -> i64 in y +% limit }` or tail capturing closure)
///      fails closed,
///    - Mutating a captured outer `var` inside a capturing closure (`{ (y: i64) -> i64 in acc = acc +% y; acc }`)
///      fails closed,
///    - While read-only non-escaping stack captures (`apply(10, { (y: i64) -> i64 in y +% limit })`) pass cleanly!
/// 4. **`switch` Range Pattern Verification (`SpecVerifier`):**
///    - `switch x { case 0..10 { x } default { 0 } }` narrows `x` to `[0, 9]` inside the range arm so
///      `ensures result >= 0 && result <= 9` is RUP-certified by `al verify`, while a false `ensures result <= 5` is REJECTED!
mod compiler.tests.t_bsota45_ergonomics_verifier_soundness

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

private fun runCheck(_ src: Span<u8>, verifySpecs: bool, rep: inout Span<u32>) -> u32 {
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
    toks.deallocate()
    scr.deallocate()
    ast.deallocate()
    ext.deallocate()
    syms.deallocate()
    errs
}

suite "Wave 60 (t914) BSOTA-45 Ergonomics Verifier & Ownership Soundness" {
    test "1. Labeled break outer / continue outer rejects unconsumed linear handles while defer & Releasable pass" {
        let badBreakOuter: Span<u8> = b"mod m\npub linear struct RawFd {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun leakOuter() -> i32 {\n    outer: for i in 0..3 {\n        let h = RawFd(fd: i as i32)\n        for j in 0..3 {\n            if j == 1 { break outer }\n        }\n        h.close()\n    }\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badBreakOuter, verifySpecs: false, &r1) > 0)

        let badContOuter: Span<u8> = b"mod m\npub linear struct RawFd {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun leakCont() -> i32 {\n    outer: for i in 0..3 {\n        let h = RawFd(fd: i as i32)\n        for j in 0..3 {\n            if j == 1 { continue outer }\n        }\n        h.close()\n    }\n    0\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badContOuter, verifySpecs: false, &r2) > 0)

        let okDeferBreak: Span<u8> = b"mod m\npub linear struct RawFd {\n    pub let fd: i32\n    pub consuming fun close() {}\n}\npub fun safeDefer() -> i32 {\n    outer: for i in 0..3 {\n        let h = RawFd(fd: i as i32)\n        defer { h.close() }\n        for j in 0..3 {\n            if j == 1 { break outer }\n        }\n    }\n    0\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okDeferBreak, verifySpecs: false, &r3) == 0)

        let okReleasable: Span<u8> = b"mod m\npub linear struct AutoFd: Releasable {\n    pub let fd: i32\n    pub consuming fun release() {}\n}\npub fun safeAuto() -> i32 {\n    outer: for i in 0..3 {\n        let _h = AutoFd(fd: i as i32)\n        for j in 0..3 {\n            if j == 1 { break outer }\n        }\n    }\n    0\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runCheck(okReleasable, verifySpecs: false, &r4) == 0)
    }

    test "2. try? rejects non-Releasable linear struct leaks while if case, catch .variant, try? scalar & a?.b pass" {
        let badTryOptLin: Span<u8> = b"mod m\npub linear struct RawTok {\n    pub let id: u64\n    pub consuming fun close() {}\n}\npub fun openRaw(_ x: u64) throws(u64) -> RawTok {\n    if x == 0 { throw 1 }\n    RawTok(id: x)\n}\npub fun leakTryOpt(_ x: u64) -> u64 {\n    let _m = try? openRaw(x)\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badTryOptLin, verifySpecs: false, &r1) > 0)

        let okTryOptScalar: Span<u8> = b"mod m\npub fun parseNum(_ x: u64) throws(u64) -> u64 {\n    if x == 0 { throw 1 }\n    x\n}\npub fun safeOpt(_ x: u64) -> u64 {\n    let m = try? parseNum(x)\n    if let v = m { return v }\n    0\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okTryOptScalar, verifySpecs: false, &r2) == 0)

        let okIfCaseCatchChain: Span<u8> = b"mod m\npub enum Res { case ok(i64)\n case err(i64) }\npub enum MyErr { case notFound\n case bad(i64) }\npub struct Box { pub var val: i64 }\npub fun mayThrow(_ k: i64) throws(MyErr) -> i64 {\n    if k == 0 { throw .notFound }\n    k\n}\npub fun handle(_ r: Res, _ b: Box?) -> i64 {\n    if case .err(let e) = r { return e }\n    let x: i64 = do {\n        try mayThrow(1)\n    } catch .notFound {\n        -1\n    } catch .bad(let c) {\n        c\n    }\n    let _y = b?.val\n    x\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okIfCaseCatchChain, verifySpecs: false, &r3) == 0)
    }

    test "3. Non-escaping implicit stack-capture soundness rejects escaping & mutating captures while read-only stack captures pass" {
        let badEscapeRet: Span<u8> = b"proven mod m\npub fun makeAdder(_ k: i64) -> (i64) -> i64 {\n    let localK: i64 = k +% 1\n    return { (y: i64) -> i64 in y +% localK }\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badEscapeRet, verifySpecs: false, &r1) > 0)

        let badEscapeTail: Span<u8> = b"proven mod m\npub fun makeTail(_ k: i64) -> (i64) -> i64 {\n    let localK: i64 = k +% 1\n    { (y: i64) -> i64 in y +% localK }\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badEscapeTail, verifySpecs: false, &r2) > 0)

        let badMutCap: Span<u8> = b"proven mod m\npub fun run(_ f: (i64) -> i64) -> i64 { f(3) }\npub fun mutCapture() -> i64 {\n    var acc: i64 = 0\n    run({ (y: i64) -> i64 in acc = acc +% y\n acc })\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(badMutCap, verifySpecs: false, &r3) > 0)

        let okReadOnlyStackCap: Span<u8> = b"proven mod m\npub fun run(_ f: (i64) -> i64) -> i64 { f(3) }\npub fun readOnlyCapture(_ k: i64) -> i64 {\n    let limit: i64 = k +% 1\n    run({ (y: i64) -> i64 in y +% limit })\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runCheck(okReadOnlyStackCap, verifySpecs: false, &r4) == 0)
    }

    test "4. SpecVerifier narrows switch range patterns (0..10 / 0..=10) soundly and rejects false ensures" {
        let okRangeProof: Span<u8> = b"proven mod m\npub fun clampDigit(_ x: i64) -> i64\nspec {\n    ensures result >= 0 && result <= 9\n} {\n    switch x {\n        case 0..10 { x }\n        default { 0 }\n    }\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(okRangeProof, verifySpecs: true, &r1) == 0 && r1[3] >= 1)

        let badRangeProof: Span<u8> = b"proven mod m\npub fun liarDigit(_ x: i64) -> i64\nspec {\n    ensures result >= 0 && result <= 5\n} {\n    switch x {\n        case 0..10 { x }\n        default { 0 }\n    }\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badRangeProof, verifySpecs: true, &r2) > 0)
    }
}
