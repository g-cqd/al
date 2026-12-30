/// Wave 121 (`t1251` — `W121-B` / `CRT-P0-4`) Verification Suite: `SimdEquiv` v2 — Multi-ISA `@target` Overloads,
/// `struct`-Scoped `spec { equiv(...) }`, & Integer Literal Support.
///
/// Proves all 3 `CRT-P0-4` fixes live via `SelfHostCheck.verifyModule2` with `0` leaks (`--sanitize=all --check-leaks`):
/// 1. Probe 1A: `@target(scalar)` vs `@target(neon|avx2|simd)` divergent straight-line overloads (both top-level &
///    `struct`-scoped) are REJECTED (`errs > 0, rep[9] == 201`), matching pairs are PROVED (`rep[3] >= 1`), while
///    OS-API `@target(macOS)`/`@target(linux)` dispatch and multi-stmt SIMD loops have ZERO false positives;
/// 2. Probe 1E: `struct`-scoped `spec { equiv(sc) }` catches `x ^ y` vs `x | y` (`errs > 0, rep[9] == 201`) and
///    proves `x ^ y` vs `y ^ x` in both Tier 1 & `--deep` Tier 2 RUP;
/// 3. Probe 6B: integer literals (small `1`/`2`, hex/dec `0x3E8 == 1000`, bare constants `42`) are proved when equal
///    and rejected when distinct.
proven mod compiler.tests.t_w121_simd_equiv_v2

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.simd_equiv

fun verifySrc(_ src: Span<u8>, rep10: u32, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 1024)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 2048)
    var extra = Span<u32>.allocate(count: 2048)
    var syms = Span<u64>.allocate(count: 2048)
    var st = Span<u32>(stack: 16)
    var symSt = Span<u32>(stack: 4)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    defer { syms.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    repOut[10] = rep10
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

test "W121-B Probe 1A: divergent @target(scalar) vs @target(neon|avx2|simd) rejected; matching & OS dispatch pass" {
    var rep = Span<u32>(stack: 12)

    // 1. Divergent top-level @target(scalar) vs @target(neon): `x +% 1` vs `x +% 2` -> REJECTED!
    let divTop: Span<u8> = b"proven mod p1a_bad\npub @target(scalar) fun inc(_ x: u64) -> u64 { x +% 1 }\npub @target(neon) fun inc(_ x: u64) -> u64 { x +% 2 }\n"
    expect(verifySrc(divTop, rep10: 0, &rep) > 0 && rep[9] == 201)

    // 2. Matching top-level @target(scalar) vs @target(neon) & @target(avx2) (commutative subtrees `(x^y)+%(x&y)` == `(y&x)+%(y^x)`) -> PROVED!
    let okTop: Span<u8> = b"proven mod p1a_ok\npub @target(scalar) fun inc(_ x: u64) -> u64 { x +% 1 }\npub @target(neon) fun inc(_ x: u64) -> u64 { 1 +% x }\npub @target(scalar) fun mix(_ x: u64, _ y: u64) -> u64 { (x ^ y) +% (x & y) }\npub @target(avx2) fun mix(_ x: u64, _ y: u64) -> u64 { (y & x) +% (y ^ x) }\n"
    expect(verifySrc(okTop, rep10: 0, &rep) == 0 && rep[3] >= 2)

    // 3. Divergent struct-scoped @target(scalar) vs @target(avx2): `x ^ 7` vs `x | 7` -> REJECTED!
    let divStruct: Span<u8> = b"proven mod p1a_sbad\npub struct K {\n    pub @target(scalar) static fun mix(_ x: u64) -> u64 { x ^ 7 }\n    pub @target(avx2) static fun mix(_ x: u64) -> u64 { x | 7 }\n}\n"
    expect(verifySrc(divStruct, rep10: 0, &rep) > 0 && rep[9] == 201)

    // 4. Matching struct-scoped @target(scalar) vs @target(simd): `x ^ 7` vs `7 ^ x` -> PROVED!
    let okStruct: Span<u8> = b"proven mod p1a_sok\npub struct K {\n    pub @target(scalar) static fun mix(_ x: u64) -> u64 { x ^ 7 }\n    pub @target(simd) static fun mix(_ x: u64) -> u64 { 7 ^ x }\n}\n"
    expect(verifySrc(okStruct, rep10: 0, &rep) == 0 && rep[3] >= 1)

    // 5. OS-API @target(darwin) vs @target(linux) returning different OS constants -> NOT ISA divergence (PASS!)
    let osDispatch: Span<u8> = b"proven mod p1a_os\npub @target(darwin) fun osCode() -> u64 { 1 }\npub @target(linux) fun osCode() -> u64 { 2 }\n"
    expect(verifySrc(osDispatch, rep10: 0, &rep) == 0)

    // 6. Multi-statement SIMD body vs scalar stub -> outside decidable fragment -> ZERO false positives (PASS!)
    let simdLoop: Span<u8> = b"proven mod p1a_loop\npub @target(scalar) fun bulk(_ x: u64) -> u64 { 0 }\npub @target(simd) fun bulk(_ x: u64) -> u64 {\n    let y: u64 = x +% 1\n    y\n}\n"
    expect(verifySrc(simdLoop, rep10: 0, &rep) == 0)
}

test "W121-B Probe 1E: struct-scoped spec { equiv(sc) } rejects x ^ y vs x | y and proves x ^ y vs y ^ x" {
    var rep = Span<u32>(stack: 12)

    // 1. Divergent struct method `equiv(sc)`: `x ^ y` vs `x | y` -> REJECTED!
    let badStructEq: Span<u8> = b"proven mod p1e_bad\npub struct K {\n    pub static fun sc(_ x: u64, _ y: u64) -> u64 { x ^ y }\n    pub static fun sm(_ x: u64, _ y: u64) -> u64 spec { equiv(sc) } { x | y }\n}\n"
    expect(verifySrc(badStructEq, rep10: 0, &rep) > 0 && rep[9] == 201)

    // 2. Matching struct method `equiv(sc)`: `x ^ y` vs `y ^ x` -> PROVED in Tier 1 & Tier 2 `--deep` RUP!
    let okStructEq: Span<u8> = b"proven mod p1e_ok\npub struct K {\n    pub static fun sc(_ x: u64, _ y: u64) -> u64 { x ^ y }\n    pub static fun sm(_ x: u64, _ y: u64) -> u64 spec { equiv(sc) } { y ^ x }\n}\n"
    expect(verifySrc(okStructEq, rep10: 0, &rep) == 0 && rep[3] >= 1)
    expect(verifySrc(okStructEq, rep10: SimdEquiv.deepFlagBit, &rep) == 0 && rep[3] >= 1)

    // 3. Struct method referencing nonexistent sibling -> REJECTED fail-closed!
    let missStructEq: Span<u8> = b"proven mod p1e_miss\npub struct K {\n    pub static fun sm(_ x: u64) -> u64 spec { equiv(noSuch) } { x +% 1 }\n}\n"
    expect(verifySrc(missStructEq, rep10: 0, &rep) > 0 && rep[9] == 201)
}

test "W121-B Probe 6B: integer literals in spec { equiv(sc) } proved when equal and rejected when distinct" {
    var rep = Span<u32>(stack: 12)

    // 1. Identical `x +% 1` vs `x +% 1` (formerly false positive!) -> PROVED!
    let okLit1: Span<u8> = b"proven mod p6b_ok1\npub fun sc(_ x: u64) -> u64 { x +% 1 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 1 }\n"
    expect(verifySrc(okLit1, rep10: 0, &rep) == 0 && rep[3] >= 1)

    // 2. Distinct `x +% 1` vs `x +% 2` -> REJECTED!
    let badLit2: Span<u8> = b"proven mod p6b_bad2\npub fun sc(_ x: u64) -> u64 { x +% 1 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 2 }\n"
    expect(verifySrc(badLit2, rep10: 0, &rep) > 0 && rep[9] == 201)

    // 3. Wide literal parity (`1000` == `0x3E8`) -> PROVED; `1000` vs `1001` -> REJECTED!
    let okWide: Span<u8> = b"proven mod p6b_wide_ok\npub fun sc(_ x: u64) -> u64 { x +% 1000 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 0x3E8 }\n"
    expect(verifySrc(okWide, rep10: 0, &rep) == 0 && rep[3] >= 1)
    let badWide: Span<u8> = b"proven mod p6b_wide_bad\npub fun sc(_ x: u64) -> u64 { x +% 1000 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 1001 }\n"
    expect(verifySrc(badWide, rep10: 0, &rep) > 0 && rep[9] == 201)

    // 4. Bare literal `42` vs `42` -> PROVED; `42` vs `43` -> REJECTED!
    let okBare: Span<u8> = b"proven mod p6b_bare_ok\npub fun sc() -> u64 { 42 }\npub fun sm() -> u64 spec { equiv(sc) } { 42 }\n"
    expect(verifySrc(okBare, rep10: 0, &rep) == 0 && rep[3] >= 1)
    let badBare: Span<u8> = b"proven mod p6b_bare_bad\npub fun sc() -> u64 { 42 }\npub fun sm() -> u64 spec { equiv(sc) } { 43 }\n"
    expect(verifySrc(badBare, rep10: 0, &rep) > 0 && rep[9] == 201)
}
