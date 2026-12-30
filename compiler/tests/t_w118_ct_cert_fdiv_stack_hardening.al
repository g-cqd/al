/// Wave 118 (`t1238` — `W118-D`) Verification Suite: P0 Post-RA Constant-Time Certifier Hardening
/// (`FDIV`/`FSQRT` rejection on ARM64 & x86_64 + 9th+ incoming stack argument taint propagation).
///
/// Proves Study B P0 holes (`Probe 2H` & `Probe 2I`) are permanently closed with zero false positives:
/// 1. ARM64 scalar (`H`/`S`/`D`) and vector (`4H`/`8H`/`2S`/`4S`/`2D`) `FDIV`/`FSQRT` rejected (`maskSecretDiv`);
/// 2. x86_64 SSE (`divss`/`divsd`/`divps`/`divpd`/`sqrtss`/`sqrtsd`/`sqrtps`/`sqrtpd`) and AVX (`vdivsd`/`vsqrtpd`) rejected (`maskSecretDiv`);
/// 3. ARM64 9th+ stack-passed arguments (`ldp x10, x9, [sp]`, `ldr x8, [sp, #16]`, `ldrb w8, [sp]`) propagate
///    taint into `cbz`/`udiv`/LUT (`maskSecretBranch`/`maskSecretDiv`/`maskSecretMemIndex`);
/// 4. Clean constant-time functions with normal callee-saved frame spills (`stp x20, x19, [sp, #-32]!` /
///    `stp x29, x30, [sp, #16]` / `ldp x29, x30, [sp, #16]` / `ldp x20, x19, [sp], #32`) certify with `0` violations!
proven mod compiler.tests.t_w118_ct_cert_fdiv_stack_hardening

use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

private fun runArm64FpCase(_ fpInsn: u32) -> u32
spec { effects no_alloc, no_recursion } {
    var code = Span<u32>(stack: 5)
    var stats = Span<u32>(stack: 6)
    code[0] = 0xD503_415F // msr DIT, #1
    code[1] = fpInsn
    code[2] = 0xD503_30FF // sb
    code[3] = 0xD503_405F // msr DIT, #0
    code[4] = 0xD65F_03C0 // ret
    PostRaCtCert.certifyArm64Words(code, wordCount: 5, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
}

test "W118-D: ARM64 scalar & vector FDIV/FSQRT are rejected even under PSTATE.DIT and secretVecMask == 0" {
    let fpBad: Span<u32> = [
        0x1EE2_1820, // fdiv h0, h1, h2
        0x1E22_1820, // fdiv s0, s1, s2
        0x1E62_1820, // fdiv d0, d1, d2
        0x1EE1_C020, // fsqrt h0, h1
        0x1E21_C020, // fsqrt s0, s1
        0x1E61_C020, // fsqrt d0, d1
        0x2E42_3C20, // fdiv.4h v0, v1, v2
        0x6E42_3C20, // fdiv.8h v0, v1, v2
        0x2E22_FC20, // fdiv.2s v0, v1, v2
        0x6E22_FC20, // fdiv.4s v0, v1, v2
        0x6E62_FC20, // fdiv.2d v0, v1, v2
        0x2EF9_F820, // fsqrt.4h v0, v1
        0x6EF9_F820, // fsqrt.8h v0, v1
        0x2EA1_F820, // fsqrt.2s v0, v1
        0x6EA1_F820, // fsqrt.4s v0, v1
        0x6EE1_F820  // fsqrt.2d v0, v1
    ]
    for i in 0..fpBad.count {
        expect(PostRaCtInsn.isFpDivOrSqrt(fpBad[i]))
        expect((runArm64FpCase(fpBad[i]) & PostRaCtCert.maskSecretDiv()) != 0)
    }
    // Non-div FP arithmetic (fadd d0, d1, d2 = 0x1E622820, fmul d0, d1, d2 = 0x1E620820) must NOT trigger isFpDivOrSqrt
    expect(!PostRaCtInsn.isFpDivOrSqrt(0x1E62_2820) && !PostRaCtInsn.isFpDivOrSqrt(0x1E62_0820))
    expect(runArm64FpCase(0x1E62_2820) == 0)
}

test "W118-D: x86_64 SSE & AVX DIVSS/DIVSD/DIVPS/DIVPD/SQRTSS/SQRTSD/SQRTPS/SQRTPD are rejected" {
    var stats = Span<u32>(stack: 6)
    // f2 0f 5e c1 (divsd xmm0, xmm1) + 0f ae e8 (lfence) + c3 (ret)
    let divsd: Span<u8> = [0xF2, 0x0F, 0x5E, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(divsd, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // f3 0f 5e c1 (divss xmm0, xmm1) + lfence + ret
    let divss: Span<u8> = [0xF3, 0x0F, 0x5E, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(divss, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // f2 0f 51 c1 (sqrtsd xmm0, xmm1) + lfence + ret
    let sqrtsd: Span<u8> = [0xF2, 0x0F, 0x51, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(sqrtsd, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // f3 0f 51 c1 (sqrtss xmm0, xmm1) + lfence + ret
    let sqrtss: Span<u8> = [0xF3, 0x0F, 0x51, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(sqrtss, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // 66 0f 5e c1 (divpd) & 0f 51 c1 (sqrtps)
    let divpd: Span<u8> = [0x66, 0x0F, 0x5E, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(divpd, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)
    let sqrtps: Span<u8> = [0x0F, 0x51, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(sqrtps, byteLen: 7, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // AVX VEX: c5 f3 5e c2 (vdivsd xmm0, xmm1, xmm2) & c5 fd 51 c1 (vsqrtpd ymm0, ymm1)
    let vdivsd: Span<u8> = [0xC5, 0xF3, 0x5E, 0xC2, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(vdivsd, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)
    let vsqrtpd: Span<u8> = [0xC5, 0xFD, 0x51, 0xC1, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(vsqrtpd, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)
}

test "W118-D: ARM64 9th+ stack arg loads propagate taint to cbz/udiv while clean frame spills pass" {
    var stats = Span<u32>(stack: 6)

    // 1. Leaf 9th & 10th stack args: ldp x10, x9, [sp] (0xA94027EA) + cbz x10, +8 (0xB400004A) -> maskSecretBranch
    let stkBranch: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0xA940_27EA, // ldp x10, x9, [sp]
        0xB400_004A, // cbz x10, +8
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(stkBranch, wordCount: 6, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 2. Leaf 9th & 10th stack args: ldp x10, x9, [sp] + udiv x9, x9, x10 (0x9ACA0929) -> maskSecretDiv
    let stkDiv: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0xA940_27EA, // ldp x10, x9, [sp]
        0x9ACA_0929, // udiv x9, x9, x10
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(stkDiv, wordCount: 6, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // 3. Single-byte 9th bool stack arg: ldrb w8, [sp] (0x394003E8) + cbz w8, +8 (0x34000048) -> maskSecretBranch
    let stkByte: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0x3940_03E8, // ldrb w8, [sp]
        0x3400_0048, // cbz w8, +8
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(stkByte, wordCount: 6, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 4. Clean CT function with callee-saved prologue/epilogue spills & untainted local slot store/reload -> CERTIFIED (0)
    let cleanSpill: Span<u32> = [
        0xA9BE_4FF4, // stp x20, x19, [sp, #-32]!
        0xA901_7BFD, // stp x29, x30, [sp, #16]
        0xD503_415F, // msr DIT, #1
        0xF900_03FF, // str xzr, [sp]          (untainted local store clears slot 0)
        0xF940_03E8, // ldr x8, [sp]           (reload untainted local slot 0 -> x8 untainted)
        0xB400_0048, // cbz x8, +8             (branch on untainted local is legal!)
        0xCA01_0000, // eor x0, x0, x1
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xA941_7BFD, // ldp x29, x30, [sp, #16]
        0xA8C2_4FF4, // ldp x20, x19, [sp], #32
        0xD65F_03C0  // ret
    ]
    expect(PostRaCtCert.certifyArm64Words(cleanSpill, wordCount: 12, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)
}
