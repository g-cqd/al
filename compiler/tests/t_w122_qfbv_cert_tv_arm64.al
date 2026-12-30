/// Wave 122 (`t1255` — `W122-A`) Verification Suite: Real 64-Bit QF_BV Bit-Blast + RUP in
/// `CertQfbv`, `CertTv`, and `CertArm64` (`CRT-P0-2`, zero vacuous tautologies, zero leaks).
///
/// Proves:
/// 1. `urem i64 %p0, 16` vs `and i64 %p0, 15` -> `0 = CERTIFIED` (`stats[1] == 3`, 64 real RUP proofs);
/// 2. `udiv i64 %p0, 8` vs `lshr i64 %p0, 3` -> `0 = CERTIFIED` (`stats[1] == 3`, 64 real RUP proofs);
/// 3. `add i64 %p0, %p1` vs `add i64 %p1, %p0` (commuted) -> `0 = CERTIFIED` (`stats[1] == 3`, carry-chain RUP);
/// 4. `xor (xor a b) b` vs `a` on full 64-bit `i64` -> `0 = CERTIFIED` (`stats[1] == 3`, 64 real RUP proofs);
/// 5. Buggy `and i64 %p0, 14` vs `urem i64 %p0, 16` -> `1 = REFUTED` with exact counterexample (`p0 = 1`);
/// 6. Study B `Probe 3H` (`1 / ((a ^ 12345) | 1)` vs `ret 0`) -> NEVER `CERTIFIED` (`3 = BOUNDED-CHECKED` / `1 = REFUTED`);
/// 7. ARM64 `and x0, x0, #15; ret` vs `urem i64 %p0, 16` & `add x0, x0, x1; ret` vs `add i64 %p1, %p0` -> `0 = CERTIFIED`!
proven mod compiler.tests.t_w122_qfbv_cert_tv_arm64

use compiler.verify.cert_arm64
use compiler.verify.cert_qfbv
use compiler.verify.cert_tv

test "W122-A: 64-bit QF_BV RUP certification in CertTv (urem/udiv/mul pow2, add commute, xor involution)" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)

    // 1. urem i64 %p0, 16 == and i64 %p0, 15 -> CERTIFIED via 64-bit QF_BV RUP
    let urem16: Span<u8> = b"  %0 = urem i64 %p0, 16\n  ret i64 %0\n"
    let and15: Span<u8> = b"  %0 = and i64 %p0, 15\n  ret i64 %0\n"
    expect(CertTv.validateBodies(urem16, preLen: urem16.count, and15, postLen: and15.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(stats[1] == 3 && stats[0] == 64)

    // 2. udiv i64 %p0, 8 == lshr i64 %p0, 3 -> CERTIFIED via 64-bit QF_BV RUP
    let udiv8: Span<u8> = b"  %0 = udiv i64 %p0, 8\n  ret i64 %0\n"
    let lshr3: Span<u8> = b"  %0 = lshr i64 %p0, 3\n  ret i64 %0\n"
    expect(CertTv.validateBodies(udiv8, preLen: udiv8.count, lshr3, postLen: lshr3.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(stats[1] == 3 && stats[0] == 64)

    // 3. mul i64 %p0, 8 == shl i64 %p0, 3 -> CERTIFIED via 64-bit QF_BV RUP
    let mul8: Span<u8> = b"  %0 = mul i64 %p0, 8\n  ret i64 %0\n"
    let shl3: Span<u8> = b"  %0 = shl i64 %p0, 3\n  ret i64 %0\n"
    expect(CertTv.validateBodies(mul8, preLen: mul8.count, shl3, postLen: shl3.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(stats[1] == 3 && stats[0] == 64)

    // 4. add i64 %p0, %p1 == add i64 %p1, %p0 (commuted 64-bit adder) -> CERTIFIED via carry-chain RUP
    let addAB: Span<u8> = b"  %0 = add i64 %p0, %p1\n  ret i64 %0\n"
    let addBA: Span<u8> = b"  %0 = add i64 %p1, %p0\n  ret i64 %0\n"
    expect(CertTv.validateBodies(addAB, preLen: addAB.count, addBA, postLen: addBA.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(stats[1] == 3 && stats[0] >= 1)

    // 5. xor (xor a b) b == a on full 64-bit i64 -> CERTIFIED via 64-bit QF_BV RUP
    let xorInvPre: Span<u8> = b"  %0 = xor i64 %a, %b\n  %1 = xor i64 %0, %b\n  ret i64 %1\n"
    let xorInvPost: Span<u8> = b"  ret i64 %a\n"
    expect(CertTv.validateBodies(xorInvPre, preLen: xorInvPre.count, xorInvPost, postLen: xorInvPost.count, bits: 64, domMax: 255, &model, &stats) == 0)
    expect(stats[1] == 3 && stats[0] == 64)
}

test "W122-A: Refutes buggy transforms, rejects post-poison, and keeps Probe 3H non-CERTIFIED" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)

    // Buggy: and i64 %p0, 14 vs urem i64 %p0, 16 -> REFUTED with counterexample (p0=1, src=1, tgt=0)
    let urem16: Span<u8> = b"  %0 = urem i64 %p0, 16\n  ret i64 %0\n"
    let and14: Span<u8> = b"  %0 = and i64 %p0, 14\n  ret i64 %0\n"
    expect(CertTv.validateBodies(urem16, preLen: urem16.count, and14, postLen: and14.count, bits: 64, domMax: 255, &model, &stats) == 1)
    expect(model[0] == 1 && model[1] == 1 && model[2] == 0)

    // Adding `nuw` to post-opt `add` is NOT a valid refinement -> CertQfbv returns 3=UNKNOWN (and CertTv refutes on overflow)
    let addRaw: Span<u8> = b"  %0 = add i64 %p0, %p1\n  ret i64 %0\n"
    let addNuw: Span<u8> = b"  %0 = add nuw i64 %p1, %p0\n  ret i64 %0\n"
    var rupCnt = Span<u32>(stack: 1)
    expect(CertQfbv.proveLlvmEquiv(addRaw, preLen: addRaw.count, addNuw, postLen: addNuw.count, bits: 64, &rupCnt) == 3)
    expect(CertTv.validateBodies(addRaw, preLen: addRaw.count, addNuw, postLen: addNuw.count, bits: 64, domMax: 255, &model, &stats) == 1)

    // Study B Probe 3H (nonlinear udiv by non-constant) MUST NEVER return 0=CERTIFIED!
    let probe3hPre: Span<u8> = b"  %0 = xor i64 %a, 12345\n  %1 = or i64 %0, 1\n  %2 = udiv i64 1, %1\n  ret i64 %2\n"
    let probe3hPost: Span<u8> = b"  ret i64 0\n"
    let rc3h: u32 = CertTv.validateBodies(probe3hPre, preLen: probe3hPre.count, probe3hPost, postLen: probe3hPost.count, bits: 64, domMax: 255, &model, &stats)
    expect(rc3h != 0 && (rc3h == 3 || rc3h == 1))
}

test "W122-A: 64-bit QF_BV RUP certification in CertArm64 (and #15, lsr #3, add commute) & bug refutation" {
    var pts = Span<u32>(stack: 1)

    // ARM64 `and x0, x0, #0xf; ret` (0x92400C00, 0xD65F03C0) vs `urem i64 %p0, 16` -> CERTIFIED (64 RUP proofs)
    let urem16: Span<u8> = b"  %0 = urem i64 %p0, 16\n  ret i64 %0\n"
    let armAnd15: Span<u32> = [0x9240_0C00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAnd15, cnt: 2, urem16, specLen: urem16.count, bits: 64, domMax: 255, &pts) == 0 && pts[0] == 64)

    // ARM64 `lsr x0, x0, #3; ret` (0xD343FC00, 0xD65F03C0) vs `udiv i64 %p0, 8` -> CERTIFIED (64 RUP proofs)
    let udiv8: Span<u8> = b"  %0 = udiv i64 %p0, 8\n  ret i64 %0\n"
    let armLsr3: Span<u32> = [0xD343_FC00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armLsr3, cnt: 2, udiv8, specLen: udiv8.count, bits: 64, domMax: 255, &pts) == 0 && pts[0] == 64)

    // ARM64 `add x0, x0, x1; ret` (0x8B010000, 0xD65F03C0) vs commuted `add i64 %p1, %p0` -> CERTIFIED
    let addBA: Span<u8> = b"  %0 = add i64 %p1, %p0\n  ret i64 %0\n"
    let armAdd: Span<u32> = [0x8B01_0000, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAdd, cnt: 2, addBA, specLen: addBA.count, bits: 64, domMax: 255, &pts) == 0 && pts[0] >= 1)

    // Buggy ARM64 `and x0, x0, #0xff; ret` (0x92401C00) vs `urem i64 %p0, 16` -> REFUTED
    let armAnd255: Span<u32> = [0x9240_1C00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAnd255, cnt: 2, urem16, specLen: urem16.count, bits: 64, domMax: 255, &pts) == 1)
}

test "W122-A: Corpus 3 fuzzer P0 soundness regressions (5/5 exact reproducers closed fail-closed)" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)
    var rupCnt = Span<u32>(stack: 1)
    var pts = Span<u32>(stack: 1)

    // 1. P0-FP-4: 16 * %p0 (4 chained `add i64 %t, %t`) vs `ret i64 0` MUST NOT certify (refuted in CertTv, UNKNOWN in CertQfbv)!
    let mul16Add: Span<u8> = b"  %0 = add i64 %p0, %p0\n  %1 = add i64 %0, %0\n  %2 = add i64 %1, %1\n  %3 = add i64 %2, %2\n  ret i64 %3\n"
    let retZero64: Span<u8> = b"  ret i64 0\n"
    expect(CertQfbv.proveLlvmEquiv(mul16Add, preLen: mul16Add.count, retZero64, postLen: retZero64.count, bits: 64, &rupCnt) == 3)
    expect(CertTv.validateBodies(mul16Add, preLen: mul16Add.count, retZero64, postLen: retZero64.count, bits: 64, domMax: 255, &model, &stats) == 1)

    // 2. P0-FP-5: 32-bit `add w0, w0, w1` (0x0B010000, sf==0) vs 64-bit `add i64 %p0, %p1` MUST NOT certify!
    let add64Spec: Span<u8> = b"  %0 = add i64 %p0, %p1\n  ret i64 %0\n"
    let armAddW: Span<u32> = [0x0B01_0000, 0xD65F_03C0]
    expect(CertQfbv.proveArm64AgainstLlvm(armAddW, cnt: 2, add64Spec, specLen: add64Spec.count, bits: 64, &rupCnt) == 3)
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAddW, cnt: 2, add64Spec, specLen: add64Spec.count, bits: 64, domMax: 255, &pts) != 0)

    // 3. P0-CRASH: `mul nsw i64 %p0, 2` and `mul nsw i8 %p0, 2` (127*2 overflows signed i8) must NEVER trap!
    let mulNsw64: Span<u8> = b"  %0 = mul nsw i64 %p0, 2\n  ret i64 %0\n"
    let shlOne64: Span<u8> = b"  %0 = shl i64 %p0, 1\n  ret i64 %0\n"
    expect(CertTv.validateBodies(mulNsw64, preLen: mulNsw64.count, shlOne64, postLen: shlOne64.count, bits: 64, domMax: 255, &model, &stats) == 0)
    // Reverse direction (introducing `mul nsw` on i64 or i8) MUST be refuted on signed overflow without trapping!
    expect(CertTv.validateBodies(shlOne64, preLen: shlOne64.count, mulNsw64, postLen: mulNsw64.count, bits: 64, domMax: 255, &model, &stats) == 1)
    let shlOne8: Span<u8> = b"  %0 = shl i8 %p0, 1\n  ret i8 %0\n"
    let mulNsw8: Span<u8> = b"  %0 = mul nsw i8 %p0, 2\n  ret i8 %0\n"
    expect(CertTv.validateBodies(shlOne8, preLen: shlOne8.count, mulNsw8, postLen: mulNsw8.count, bits: 8, domMax: 255, &model, &stats) == 1)

    // 4. P0-FP-1 & P0-FP-3: 2-arg alias `%b` in `add i8 %a, %b` vs `add i8 %a, 1` MUST be refuted (never CERTIFIED)!
    let addAB8: Span<u8> = b"  %0 = add i8 %a, %b\n  ret i8 %0\n"
    let addOne8: Span<u8> = b"  %0 = add i8 %a, 1\n  ret i8 %0\n"
    expect(CertTv.usesSecondArg(addAB8, len: addAB8.count))
    expect(CertTv.validateBodies(addAB8, preLen: addAB8.count, addOne8, postLen: addOne8.count, bits: 8, domMax: 255, &model, &stats) == 1)
    let armAdd1: Span<u32> = [0x1100_0400, 0xD65F_03C0] // add w0, w0, #1; ret
    expect(CertArm64.validateArm64SeqAgainstLlvm(armAdd1, cnt: 2, addAB8, specLen: addAB8.count, bits: 8, domMax: 255, &pts) == 1)

    // 5. P0-FP-2: shift by >= bitwidth (`shl i8 %p0, 8`) is poison -> post-poison (`ret 0` -> `shl i8 %p0, 8`) REFUTED,
    //    while Alive2 pre-poison (`shl i8 %p0, 8` -> `ret 0`) refines cleanly!
    let shl8Poison: Span<u8> = b"  %0 = shl i8 %p0, 8\n  ret i8 %0\n"
    let retZero8: Span<u8> = b"  ret i8 0\n"
    expect(CertTv.validateBodies(retZero8, preLen: retZero8.count, shl8Poison, postLen: shl8Poison.count, bits: 8, domMax: 255, &model, &stats) == 1)
    expect(CertTv.validateBodies(shl8Poison, preLen: shl8Poison.count, retZero8, postLen: retZero8.count, bits: 8, domMax: 255, &model, &stats) == 0)
}
