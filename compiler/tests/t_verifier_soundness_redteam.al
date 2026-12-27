/// Permanent Red-Team Regression Suite for Wave 54 (`t857` — BSOTA-31 P0 F-03, F-04, F-05):
///
/// Turns ALL live verifier false-PASS exploits from `BSOTA-31` into fail-closed assertions:
/// - **F-03 (`SpecVerifier`):**
///   1. `ensures result == 12345` on `let x = helperZero(); x` MUST FAIL (`E0201`, NEVER false-PASS!);
///   2. `ensures result == 42` after un-invarianted `for i in 0..1000` MUST FAIL (`E0201`);
///   3. `ensures result == 0` on `let x = helperZero(); x` STILL PASSES via inline callee propagation!
/// - **F-04 (`SimdEquiv`):**
///   4. `bogusSimdAdd` (`let _ignored = (a +% b) >> 7; 0`) claiming `equiv(slowAdd)` MUST FAIL in BOTH standard & `--deep`;
///   5. `bogusDiff` (`let hsum = 0; hsum`) claiming `equiv(slowSub)` MUST FAIL (naming a var `hsum` cannot bypass equiv!);
///   6. Differential-tier FP reduction rejects under `--deep` (`deepFlagBit`) and never inflates RUP proof count!
/// - **F-05 (`GpuFaialWarp`):**
///   7. Compound write-write race `shared[0] += 1` & `shared[0] +%= 1` MUST FAIL under `--target metal-air`;
///   8. Non-affine race `shared[(tid / 2) as usize] = tid` MUST FAIL (never collapsed to safe `stride = 1`!);
///   9. Divergent `threadgroup_barrier()` inside `for _ in 0..(tid as usize)` AND `while i < tid` MUST FAIL!
mod compiler.tests.t_verifier_soundness_redteam

use compiler.ast.parse_mod
use compiler.driver.al1_driver
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.gpu_faial_warp
use compiler.verify.simd_equiv

fun verifySrc(_ src: Span<u8>, rep10: u32, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 32)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 99 }
    var syms = Span<u64>(stack: 512)
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    repOut[10] = rep10
    driverVerifyModule(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

suite "BSOTA-31 P0 Verifier Soundness Red-Team Regressions (F-03, F-04, F-05 — t857)" {
    test "F-03 SpecVerifier fails closed on unproved ensures after loop or helper call (never conflates UNKNOWN with PROVEN)" {
        var rep = Span<u32>(stack: 12)

        // Exploit F-03a: `ensures result == 42` after un-invarianted `for i in 0..1000` -> MUST FAIL!
        let loopLie: Span<u8> = b"proven mod p4a\npub fun lieAfterLoop() -> u64 spec { effects no_alloc, no_recursion; ensures result == 42 } {\n    var acc: u64 = 0\n    for i in 0..1000 { acc +%= i as u64 }\n    acc\n}\n"
        expect(verifySrc(loopLie, rep10: 0, &rep) > 0)

        // Exploit F-03b: `ensures result == 12345` on `let x = helperZero(); x` -> MUST FAIL!
        let callLie: Span<u8> = b"proven mod p4d\npub fun helperZero() -> i64 spec { effects no_alloc, no_recursion } { 0 }\npub fun lieViaLetCall() -> i64 spec { effects no_alloc, no_recursion; ensures result == 12345 } {\n    let x: i64 = helperZero()\n    x\n}\n"
        expect(verifySrc(callLie, rep10: 0, &rep) > 0)

        // Honest control: `ensures result == 0` on `let x = helperZero(); x` -> MUST PASS with RUP proof!
        let callTrue: Span<u8> = b"proven mod p4ok\npub fun helperZero() -> i64 spec { effects no_alloc, no_recursion } { 0 }\npub fun trueViaLetCall() -> i64 spec { effects no_alloc, no_recursion; ensures result == 0 } {\n    let x: i64 = helperZero()\n    x\n}\n"
        expect(verifySrc(callTrue, rep10: 0, &rep) == 0 && rep[3] >= 1)
    }

    test "F-04 SimdEquiv rejects bogusSimdAdd, bogusDiff, shifts & differential under --deep" {
        var rep = Span<u32>(stack: 12)

        // Exploit F-04a: `let _ignored = (a +% b) >> 7; 0` claiming equiv(slowAdd) -> MUST FAIL (both normal & --deep)!
        let bogusAdd: Span<u8> = b"proven mod p2a\npub fun slowAdd(_ a: u64, _ b: u64) -> u64 { a +% b }\npub fun bogusSimdAdd(_ a: u64, _ b: u64) -> u64 spec { equiv(slowAdd) } {\n    let _ignored: u64 = (a +% b) >> 7\n    0\n}\n"
        expect(verifySrc(bogusAdd, rep10: 0, &rep) > 0 && rep[9] == 201)
        expect(verifySrc(bogusAdd, rep10: SimdEquiv.deepFlagBit, &rep) > 0 && rep[9] == 201)

        // Exploit F-04b: `let hsum = 0; hsum` claiming equiv(slowSub) -> MUST FAIL!
        let bogusDiff: Span<u8> = b"proven mod p2b\npub fun slowSub(_ a: u64, _ b: u64) -> u64 { a -% b }\npub fun bogusDiff(_ a: u64, _ b: u64) -> u64 spec { equiv(slowSub) } {\n    let hsum: u64 = 0\n    hsum\n}\n"
        expect(verifySrc(bogusDiff, rep10: 0, &rep) > 0 && rep[9] == 201)

        // Exploit F-04c: shift difference `(a +% b) >> 1` vs `a +% b` -> MUST FAIL!
        let shiftMismatch: Span<u8> = b"proven mod p2c\npub fun slowAdd(_ a: u64, _ b: u64) -> u64 { a +% b }\npub fun shiftSimd(_ a: u64, _ b: u64) -> u64 spec { equiv(slowAdd) } { (a +% b) >> 1 }\n"
        expect(verifySrc(shiftMismatch, rep10: 0, &rep) > 0 && rep[9] == 201)

        // Control: differential FP reduction rejects under --deep (requires symbolic discharge!)
        let fpDiff: Span<u8> = b"proven mod p2fp\npub fun fpReduce(_ a: u32) -> u32 { a }\npub fun scR(_ a: u32) -> u32 { fpReduce(a) }\npub fun smR(_ a: u32) -> u32 spec { equiv(scR) } { fpReduce(a) }\n"
        expect(verifySrc(fpDiff, rep10: SimdEquiv.deepFlagBit, &rep) > 0 && rep[9] == 201)
    }

    test "F-05 GpuFaialWarp rejects compound write-write races, non-affine tid/2 indices, and tid-bounded loop barriers" {
        var rep = Span<u32>(stack: 12)
        let metal: u32 = GpuFaialWarp.metalAirFlagBit

        // Exploit F-05a: compound assignment `shared[0] += 1` & `shared[0] +%= 1` -> MUST FAIL!
        let cmpRace1: Span<u8> = b"proven mod p3a1\npub fun raceCompound(shared: inout Span<u32>, tid: u32) {\n    if shared.count > 0 { shared[0] += 1 }\n}\n"
        let cmpRace2: Span<u8> = b"proven mod p3a2\npub fun raceWrap(shared: inout Span<u32>, tid: u32) {\n    if shared.count > 0 { shared[0] +%= 1 }\n}\n"
        expect(verifySrc(cmpRace1, rep10: metal, &rep) > 0 && rep[9] == 201)
        expect(verifySrc(cmpRace2, rep10: metal, &rep) > 0 && rep[9] == 201)

        // Exploit F-05b: non-affine `shared[(tid / 2) as usize] = tid` -> MUST FAIL!
        let nonAff: Span<u8> = b"proven mod p3b\npub fun raceNonAffine(shared: inout Span<u32>, tid: u32) {\n    if shared.count > 64 { shared[(tid / 2) as usize] = tid }\n}\n"
        expect(verifySrc(nonAff, rep10: metal, &rep) > 0 && rep[9] == 201)

        // Exploit F-05c: divergent `threadgroup_barrier()` inside `for _ in 0..(tid as usize)` & `while i < tid` -> MUST FAIL!
        let divFor: Span<u8> = b"proven mod p3c1\nextern \"C\" fun threadgroup_barrier()\npub fun divBarrierFor(tid: u32) {\n    for _ in 0..(tid as usize) { threadgroup_barrier() }\n}\n"
        let divWhile: Span<u8> = b"proven mod p3c2\nextern \"C\" fun threadgroup_barrier()\npub fun divBarrierWhile(tid: u32) {\n    var i: u32 = 0\n    while i < tid limit 64 { threadgroup_barrier()\n        i +%= 1 }\n}\n"
        expect(verifySrc(divFor, rep10: metal, &rep) > 0 && rep[9] == 201)
        expect(verifySrc(divWhile, rep10: metal, &rep) > 0 && rep[9] == 201)
    }
}
