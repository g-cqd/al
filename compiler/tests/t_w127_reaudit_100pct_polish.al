/// Wave 127 (`t1320` — `W127-POLISH`) Verification Suite: 100.0% Re-Audit Soundness & Completeness Polish.
///
/// Proves all 4 exact post-fix re-audit items (`0` leaks):
/// 1. `spec_safety_ext.al` (`checkSpanIndexSafety`): `requires xs.count == 1; let j = i; xs[j]` (unbounded
///    alias `j` without `j < xs.count`) is REJECTED fail-closed, while `requires xs.count == 1; xs[0]` and
///    `requires i < xs.count; let j = i; xs[j]` PASS cleanly;
/// 2. `spec_verify.al` / `spec_safety_ext.al` (`applyWhileExitBounds`): trusted `while ... invariant x >= 0 && x <= 11`
///    is re-applied post-loop so `ensures result >= 0 && result <= 11` proves under `--strict-specs`, while
///    unpreserved `while x < 100 invariant x <= 10` is STILL rejected;
/// 3. `post_ra_ct.al` (`isCallBlocked`): ARM64 unresolved external `BL #0` (`0x9400_0000`) and out-of-section `BL`
///    are REJECTED with `maskUncertifiedCall`, while valid intra-section `BL` to an audited CT helper PASSES;
/// 4. `simd_equiv.al`: lowers `<<`, `>>`, `%` (`@target(scalar) { a << 1 }` vs `@target(neon) { a >> 1 }` REJECTED;
///    signed `a % 16` vs `a & 15` REJECTED!) and proves power-of-2 identities (`a +% a == a *% 2 == a << 1`,
///    `a *% 4 == a << 2`, unsigned `a % 16 == a & 15`).
proven mod compiler.tests.t_w127_reaudit_100pct_polish

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.post_ra_ct
use compiler.verify.spec_verify

private fun verifySrc(_ src: Span<u8>, strict: bool, rep: inout Span<u32>) -> u32 {
    for i in 0..rep.count { rep[i] = 0 }
    if strict && rep.count >= 11 { rep[10] |= SpecVerifier.strictFlagBit() }
    var toks = Span<u64>.allocate(count: 2048)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>.allocate(count: 8192)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 2048)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    var syms = Span<u64>.allocate(count: 4096)
    defer { syms.deallocate() }
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
}

test "W127 Fix 1 & 2: unbounded Span index alias rejected even with xs.count==1, and trusted while invariant proves under --strict-specs" {
    var rep = Span<u32>(stack: 12)

    // Fix 1: `requires xs.count == 1; let j = i; xs[j]` -> MUST REJECT (unbounded above)!
    let badAlias: Span<u8> = b"proven mod m\npub fun bad(_ xs: Span<u64>, _ i: usize) -> u64 spec { requires xs.count == 1 } {\n    let j: usize = i\n    xs[j]\n}\n"
    expect(verifySrc(badAlias, strict: false, &rep) > 0)
    // Valid controls: constant `xs[0]` with `xs.count == 1`, and `requires i < xs.count; let j = i; xs[j]`
    expect(verifySrc(b"proven mod m\npub fun ok0(_ xs: Span<u64>) -> u64 spec { requires xs.count == 1 } { xs[0] }\n", strict: false, &rep) == 0)
    expect(verifySrc(b"proven mod m\npub fun okAlias(_ xs: Span<u64>, _ i: usize) -> u64 spec { requires i < xs.count } {\n    let j: usize = i\n    xs[j]\n}\n", strict: false, &rep) == 0)

    // Fix 2: trusted `while x < 10 limit 20 invariant x >= 0 && x <= 11` -> PROVED under --strict-specs!
    let okWhile: Span<u8> = b"proven mod m\npub fun wOk() -> u64 spec { ensures result >= 0 && result <= 11 } {\n    var x: u64 = 0\n    while x < 10 limit 20 invariant x >= 0 && x <= 11 {\n        x = x +% 1\n    }\n    x\n}\n"
    expect(verifySrc(okWhile, strict: true, &rep) == 0 && rep[3] >= 2)

    // Unpreserved fake invariant `while x < 100 invariant x <= 10` -> MUST STILL REJECT!
    let badWhile: Span<u8> = b"proven mod m\npub fun wBad() -> u64 spec { ensures result <= 10 } {\n    var x: u64 = 0\n    while x < 100 limit 200 invariant x <= 10 {\n        x = x +% 1\n    }\n    x\n}\n"
    expect(verifySrc(badWhile, strict: false, &rep) > 0)
}

test "W127 Fix 3: PostRaCtCert rejects ARM64 external BL #0 and out-of-section BL while allowing intra-section CT helpers" {
    var stats = Span<u32>(stack: 6)

    // 1. Unresolved external relocation `bl #0` (`0x9400_0000`) -> REJECTED with maskUncertifiedCall!
    var extBl = Span<u32>(stack: 5)
    extBl[0] = 0xD503_415F // msr dit, #1
    extBl[1] = 0x9400_0000 // bl #0 (external relocation!)
    extBl[2] = 0xD503_30FF // sb
    extBl[3] = 0xD503_405F // msr dit, #0
    extBl[4] = 0xD65F_03C0 // ret
    expect((PostRaCtCert.certifyArm64Words(extBl, wordCount: 5, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskUncertifiedCall()) != 0)

    // 2. Out-of-section `bl +64` (target word 65 >= wordCount 5) -> REJECTED with maskUncertifiedCall!
    extBl[1] = 0x9400_0040
    expect((PostRaCtCert.certifyArm64Words(extBl, wordCount: 5, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskUncertifiedCall()) != 0)

    // 3. Valid intra-section `bl +4` targeting audited CT helper at word 5 inside `[0, 9)` -> CERTIFIED (0)!
    var intra = Span<u32>(stack: 9)
    intra[0] = 0xD503_415F // fn0: msr dit, #1
    intra[1] = 0x9400_0004 // bl +4 -> word 5 (fn1)
    intra[2] = 0xD503_30FF // sb
    intra[3] = 0xD503_405F // msr dit, #0
    intra[4] = 0xD65F_03C0 // ret
    intra[5] = 0xD503_415F // fn1: msr dit, #1
    intra[6] = 0xCA01_0000 // eor x0, x0, x1
    intra[7] = 0xD503_30FF // sb
    intra[8] = 0xD65F_03C0 // ret
    expect(PostRaCtCert.certifyArm64Words(intra, wordCount: 9, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)
}

test "W127 Fix 4: SimdEquiv lowers <<, >>, % and proves pow2 algebraic identities while rejecting lies & signed %==&" {
    var rep = Span<u32>(stack: 12)

    // 1. Mismatched shifts (`a << 1` vs `a >> 1`) under @target(scalar/neon) -> REJECTED!
    let badSh: Span<u8> = b"proven mod eq1\n@target(scalar)\npub fun sh(_ a: u32) -> u32 { a << 1 }\n@target(neon)\npub fun sh(_ a: u32) -> u32 { a >> 1 }\n"
    expect(verifySrc(badSh, strict: false, &rep) > 0)

    // 2. Signed `i32` `a % 16` vs `a & 15` -> REJECTED (sound: (-1) % 16 == -1 != 15)!
    let badSignedMod: Span<u8> = b"proven mod eq2\n@target(scalar)\npub fun sm(_ a: i32) -> i32 { a % 16 }\n@target(neon)\npub fun sm(_ a: i32) -> i32 { a & 15 }\n"
    expect(verifySrc(badSignedMod, strict: false, &rep) > 0)

    // 3. All 4 valid pow2 identities PROVED (`rep[3] >= 4`):
    //    `a +% a == a *% 2`, `a << 1 == a +% a`, `a *% 4 == a << 2`, unsigned `a % 16 == a & 15`!
    let okPow2: Span<u8> = b"proven mod eq3\n@target(scalar)\npub fun id1(_ a: u32) -> u32 { a +% a }\n@target(neon)\npub fun id1(_ a: u32) -> u32 { a *% 2 }\n@target(scalar)\npub fun id2(_ a: u32) -> u32 { a << 1 }\n@target(neon)\npub fun id2(_ a: u32) -> u32 { a +% a }\n@target(scalar)\npub fun id3(_ a: u32) -> u32 { a *% 4 }\n@target(neon)\npub fun id3(_ a: u32) -> u32 { a << 2 }\n@target(scalar)\npub fun id4(_ a: u32) -> u32 { a % 16 }\n@target(neon)\npub fun id4(_ a: u32) -> u32 { a & 15 }\n"
    expect(verifySrc(okPow2, strict: false, &rep) == 0 && rep[3] >= 4)
}
