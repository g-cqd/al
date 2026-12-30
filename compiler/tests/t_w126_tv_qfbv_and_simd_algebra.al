/// Wave 126 (`t1303` — `W126-C`) Verification Suite: Closing ALL 36 Corpus-3 Translation Validation
/// (`CertArm64`, `CertTv`, `CertQfbv`) & `SimdEquiv` Algebraic Completeness Gaps (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w126_tv_qfbv_and_simd_algebra

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.cert_arm64
use compiler.verify.cert_qfbv
use compiler.verify.cert_tv
use compiler.verify.simd_equiv

private fun runSimdEquiv(_ src: Span<u8>, deep: bool, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 1024)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 2048)
    var extra = Span<u32>.allocate(count: 2048)
    var st = Span<u32>(stack: 16)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    for i in 0..12 { repOut[i] = 0 }
    repOut[5] = 2
    SimdEquiv.verifyModuleEquiv(src, toks[0..tn], ast, extra, moduleRoot: root, deepMode: deep, &repOut)
}

test "W126-C: CertArm64 logical immediates, ASR (SBFM), and honest UNKNOWN for undecoded opcodes" {
    var pts = Span<u32>(stack: 1)

    // 1. ARM64 `and x0, x0, #15; ret` (0x92400C00) vs `urem i64 %p0, 16` -> CERTIFIED (0)
    let urem16: Span<u8> = b"  %0 = urem i64 %p0, 16\n  ret i64 %0\n"
    let armAnd15: Span<u32> = [0x9240_0C00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAnd15, cnt: 2, urem16, specLen: urem16.count, bits: 64, domMax: 255, &pts) == 0)

    // 2. Direct evalArm64Seq on `and/orr/eor` logical immediates (`0x92400C00`, `0xB2400C00`, `0xD2400C00`)
    var out = Span<u64>(stack: 2)
    CertArm64.evalArm64Seq(armAnd15, cnt: 2, bits: 64, p0: 0x1234_5678_9ABC_DE2A, p1: 0, &out)
    expect(out[0] == 1 && out[1] == 0x0A)
    let armOrr15: Span<u32> = [0xB240_0C00, 0xD65F_03C0]
    CertArm64.evalArm64Seq(armOrr15, cnt: 2, bits: 64, p0: 0x100, p1: 0, &out)
    expect(out[0] == 1 && out[1] == 0x10F)
    let armEor15: Span<u32> = [0xD240_0C00, 0xD65F_03C0]
    CertArm64.evalArm64Seq(armEor15, cnt: 2, bits: 64, p0: 0x15, p1: 0, &out)
    expect(out[0] == 1 && out[1] == 0x1A)

    // 3. ARM64 `asr x0, x0, #3; ret` (0x9343FC00) vs `ashr i64 %p0, 3` -> CERTIFIED (0), while vs `lshr i64 %p0, 3` -> REFUTED (1)!
    let ashr3: Span<u8> = b"  %0 = ashr i64 %p0, 3\n  ret i64 %0\n"
    let lshr3: Span<u8> = b"  %0 = lshr i64 %p0, 3\n  ret i64 %0\n"
    let armAsr3: Span<u32> = [0x9343_FC00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAsr3, cnt: 2, ashr3, specLen: ashr3.count, bits: 64, domMax: 255, &pts) == 0)
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAsr3, cnt: 2, lshr3, specLen: lshr3.count, bits: 64, domMax: 255, &pts) == 1)

    // 4. Undecoded ARM64 opcode (e.g. NEON `add.16b v0, v0, v1` = 0x4E218400) -> honest `2 = UNKNOWN` (NEVER `1 = REFUTED`!)
    let unkAsm: Span<u32> = [0x4E21_8400, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(unkAsm, cnt: 2, urem16, specLen: urem16.count, bits: 64, domMax: 255, &pts) == 2)

    // 5. Soundness guard preserved: 32-bit `add w0, w0, w1` (0x0B010000) vs 64-bit `add i64` MUST NOT certify!
    let add64Spec: Span<u8> = b"  %0 = add i64 %p0, %p1\n  ret i64 %0\n"
    let armAddW: Span<u32> = [0x0B01_0000, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAddW, cnt: 2, add64Spec, specLen: add64Spec.count, bits: 64, domMax: 255, &pts) == 2)
}

test "W126-C: CertTv & CertQfbv ashr/sdiv folds, 64-bit algebraic identities & associative add (zero soundness loss)" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)
    var rupCnt = Span<u32>(stack: 1)

    // 1. `ashr i64 (ashr %p0, 2), 3` == `ashr i64 %p0, 5` -> CERTIFIED (64-bit QF_BV RUP)
    let ashrPre: Span<u8> = b"  %0 = ashr i64 %p0, 2\n  %1 = ashr i64 %0, 3\n  ret i64 %1\n"
    let ashrPost: Span<u8> = b"  %0 = ashr i64 %p0, 5\n  ret i64 %0\n"
    expect(CertTv.validateBodies(ashrPre, preLen: ashrPre.count, ashrPost, postLen: ashrPost.count, bits: 64, domMax: 255, &model, &stats) == 0 && stats[1] == 3)

    // 2. `sdiv i8 %p0, 1` == `%p0` -> CERTIFIED (exhaustive i8); `sdiv i8 %p0, 2` vs `lshr i8 %p0, 1` -> REFUTED on negative i8!
    let sdiv1: Span<u8> = b"  %0 = sdiv i8 %p0, 1\n  ret i8 %0\n"
    let id8: Span<u8> = b"  ret i8 %p0\n"
    let sdiv2: Span<u8> = b"  %0 = sdiv i8 %p0, 2\n  ret i8 %0\n"
    let lshr1: Span<u8> = b"  %0 = lshr i8 %p0, 1\n  ret i8 %0\n"
    expect(CertTv.validateBodies(sdiv1, preLen: sdiv1.count, id8, postLen: id8.count, bits: 8, domMax: 255, &model, &stats) == 0)
    expect(CertTv.validateBodies(sdiv2, preLen: sdiv2.count, lshr1, postLen: lshr1.count, bits: 8, domMax: 255, &model, &stats) == 1)

    // 3. Full 64-bit algebraic identities & cancellation: `x + 0 == x`, `(x + y) - y == x`, `x ^ x == 0`, `(a + b) + 3 == a + (b + 3)`
    let addZero: Span<u8> = b"  %0 = add i64 %p0, 0\n  ret i64 %0\n"
    let id64: Span<u8> = b"  ret i64 %p0\n"
    let addSubCancel: Span<u8> = b"  %0 = add i64 %p0, %p1\n  %1 = sub i64 %0, %p1\n  ret i64 %1\n"
    let xorSelf: Span<u8> = b"  %0 = xor i64 %p0, %p0\n  ret i64 %0\n"
    let zero64: Span<u8> = b"  ret i64 0\n"
    let assocL: Span<u8> = b"  %0 = add i64 %p0, %p1\n  %1 = add i64 %0, 3\n  ret i64 %1\n"
    let assocR: Span<u8> = b"  %0 = add i64 %p1, 3\n  %1 = add i64 %p0, %0\n  ret i64 %1\n"
    expect(CertTv.validateBodies(addZero, preLen: addZero.count, id64, postLen: id64.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(CertTv.validateBodies(addSubCancel, preLen: addSubCancel.count, id64, postLen: id64.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(CertTv.validateBodies(xorSelf, preLen: xorSelf.count, zero64, postLen: zero64.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(CertTv.validateBodies(assocL, preLen: assocL.count, assocR, postLen: assocR.count, bits: 64, domMax: 255, &model, &stats) == 0)

    // 4. Negative soundness guard: `16 * %p0` vs `0` STILL UNKNOWN in CertQfbv & REFUTED in CertTv!
    let mul16: Span<u8> = b"  %0 = add i64 %p0, %p0\n  %1 = add i64 %0, %0\n  %2 = add i64 %1, %1\n  %3 = add i64 %2, %2\n  ret i64 %3\n"
    expect(CertQfbv.proveLlvmEquiv(mul16, preLen: mul16.count, zero64, postLen: zero64.count, bits: 64, &rupCnt) == 3)
    expect(CertTv.validateBodies(mul16, preLen: mul16.count, zero64, postLen: zero64.count, bits: 64, domMax: 255, &model, &stats) == 1)
}

test "W126-C: SimdEquiv algebraic identities & associativity proven with zero false positives" {
    var rep = Span<u32>(stack: 12)

    // Associative + commutative chains (`+%`, `*%`, `^`, `&`, `|`)
    let okAssoc: Span<u8> = b"proven mod se_assoc\npub fun scAdd(_ a: u64, _ b: u64, _ c: u64) -> u64 { (a +% b) +% c }\npub fun smAdd(_ a: u64, _ b: u64, _ c: u64) -> u64 spec { equiv(scAdd) } { a +% (b +% c) }\npub fun scMul(_ a: u64, _ b: u64, _ c: u64) -> u64 { (a *% b) *% c }\npub fun smMul(_ a: u64, _ b: u64, _ c: u64) -> u64 spec { equiv(scMul) } { c *% (a *% b) }\npub fun scXor(_ a: u64, _ b: u64, _ c: u64) -> u64 { (a ^ b) ^ c }\npub fun smXor(_ a: u64, _ b: u64, _ c: u64) -> u64 spec { equiv(scXor) } { a ^ (c ^ b) }\n"
    expect(runSimdEquiv(okAssoc, deep: false, &rep) == 0 && rep[3] == 3)

    // Algebraic identities & cancellations (`a+%0==a`, `a-%0==a`, `a^0==a`, `a|0==a`, `a^a==0`, `a-%a==0`, `a&a==a`, `a|a==a`, `(a+%b)-%b==a`, `(a^b)^b==a`)
    let okIdent: Span<u8> = b"proven mod se_ident\npub fun id(_ a: u64, _ b: u64) -> u64 { a }\npub fun z(_ a: u64) -> u64 { 0 }\npub fun f1(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a +% 0 }\npub fun f2(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a -% 0 }\npub fun f3(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a ^ 0 }\npub fun f4(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a | 0 }\npub fun f5(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a & a }\npub fun f6(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { a | a }\npub fun f7(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { (a +% b) -% b }\npub fun f8(_ a: u64, _ b: u64) -> u64 spec { equiv(id) } { (a ^ b) ^ b }\npub fun f9(_ a: u64) -> u64 spec { equiv(z) } { a ^ a }\npub fun f10(_ a: u64) -> u64 spec { equiv(z) } { a -% a }\n"
    expect(runSimdEquiv(okIdent, deep: false, &rep) == 0 && rep[3] == 10)

    // Negative soundness guards MUST remain REJECTED!
    let badConst64: Span<u8> = b"proven mod se_c64\npub fun sc(_ x: u64) -> u64 { x +% 65537 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 4294967297 }\n"
    let badSubAssoc: Span<u8> = b"proven mod se_sub\npub fun sc(_ a: u64, _ b: u64, _ c: u64) -> u64 { (a -% b) -% c }\npub fun sm(_ a: u64, _ b: u64, _ c: u64) -> u64 spec { equiv(sc) } { a -% (b -% c) }\n"
    let badAddIdem: Span<u8> = b"proven mod se_add2\npub fun sc(_ a: u64) -> u64 { a }\npub fun sm(_ a: u64) -> u64 spec { equiv(sc) } { a +% a }\n"
    expect(runSimdEquiv(badConst64, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runSimdEquiv(badSubAssoc, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runSimdEquiv(badAddIdem, deep: false, &rep) > 0 && rep[9] == 201)
}
