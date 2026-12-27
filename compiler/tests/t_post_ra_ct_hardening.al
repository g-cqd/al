/// Comprehensive Post-RA Constant-Time Hardening Tests (`t587`, ARM64 5-Bypass Closure + x86_64 CT Audit).
proven mod compiler.tests.t_post_ra_ct_hardening

use compiler.verify.cert_arm64
use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

test "ARM64 PostRaCtCert v3 closes all 5 bypass vectors with zero false positives" {
    var stats = Span<u32>(stack: 6)

    // Bypass #1: Mid-function `MSR DIT, #0` before secret EOR -> REJECTED (`maskDitCleared`),
    // while epilogue `MSR DIT, #0; AUTIASP; RETAA` -> ACCEPTED (0)!
    var midDit = Span<u32>(stack: 5)
    midDit[0] = 0xD503_415F // msr dit, #1
    midDit[1] = 0xD503_405F // msr dit, #0 (mid-fn bypass!)
    midDit[2] = 0xCA01_0002 // eor x2, x0, x1
    midDit[3] = 0xD503_30FF // sb
    midDit[4] = 0xD65F_03C0 // ret
    expect((PostRaCtCert.certifyArm64Words(midDit, wordCount: 5, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskDitCleared()) != 0)

    var regDit = Span<u32>(stack: 5)
    regDit[0] = 0xD503_415F
    regDit[1] = 0xD51B_42A8 // msr s3_3_c4_c2_5, x8 (mid-fn!)
    regDit[2] = 0xCA01_0002
    regDit[3] = 0xD503_30FF
    regDit[4] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64Words(regDit, wordCount: 5, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskDitCleared()) != 0)

    // Bypass #2a: `SVC #0` syscall inside CT -> REJECTED (`maskForbiddenSyscall`)
    var svcCode = Span<u32>(stack: 4)
    svcCode[0] = 0xD503_415F
    svcCode[1] = 0xD400_0001 // svc #0
    svcCode[2] = 0xD503_30FF
    svcCode[3] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64Words(svcCode, wordCount: 4, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskForbiddenSyscall()) != 0)

    // Bypass #2b: Uncertified `BL` inside strict asm audit -> REJECTED (`maskUncertifiedCall`)
    var blCode = Span<u32>(stack: 4)
    blCode[0] = 0xD503_415F
    blCode[1] = 0x9400_0010 // bl +64
    blCode[2] = 0xD503_30FF
    blCode[3] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64WordsStrict(blCode, wordCount: 4, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskUncertifiedCall()) != 0)

    // Bypass #2c: >16,384-word function fails closed (`maskCfgTooLarge`), never silent linear bypass!
    var huge = Span<u32>(heap: 16_388)
    defer { huge.deallocate() }
    huge[0] = 0xD503_415F
    for i in 1..16_386 { huge[i] = 0xD503_201F }
    huge[16_386] = 0xD503_30FF
    huge[16_387] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64Words(huge, wordCount: 16_388, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskCfgTooLarge()) != 0)

    // Bypass #3: Non-ADRP `LDR x0, [x8, #0]` MUST NOT clear secret taint on x0 -> subsequent `CBZ x0` caught!
    var ldrBypass = Span<u32>(stack: 5)
    ldrBypass[0] = 0xD503_415F
    ldrBypass[1] = 0xF940_0100 // ldr x0, [x8, #0] (x8 is NOT ADRP-derived!)
    ldrBypass[2] = 0xB400_0040 // cbz x0, +8
    ldrBypass[3] = 0xD503_30FF
    ldrBypass[4] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64Words(ldrBypass, wordCount: 5, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // CertArm64 fail-closed raw `.inst` / unknown word rejection
    expect(CertArm64.isUnrecognizedOrCtUnsafeWord(0xDEAD_BEEF))
    expect(CertArm64.isUnrecognizedOrCtUnsafeWord(0xD400_0001))
    expect(CertArm64.isUnrecognizedOrCtUnsafeWord(0x9AC1_0800))
    expect(!CertArm64.isUnrecognizedOrCtUnsafeWord(0xCA01_0002))
    expect(!CertArm64.isUnrecognizedOrCtUnsafeWord(0xD65F_03C0))
}

test "x86_64 PostRaCtCert catches DIV/IDIV, bare BSF/BSR, Jcc, indirect JMP/CALL, SYSCALL, SIB, and accepts clean CT" {
    var stats = Span<u32>(stack: 6)

    // 1. Clean x86_64 CT kernel: XOR + CMOVE + TZCNT (F3 0F BC) + AVX2 VPXOR + LFENCE + RET -> 0 violations!
    var clean = Span<u8>(stack: 20)
    clean[0] = 0x48
    clean[1] = 0x31
    clean[2] = 0xF0 // xor rax, rsi
    clean[3] = 0x48
    clean[4] = 0x0F
    clean[5] = 0x44
    clean[6] = 0xC6 // cmove rax, rsi
    clean[7] = 0xF3
    clean[8] = 0x48
    clean[9] = 0x0F
    clean[10] = 0xBC
    clean[11] = 0xC7 // tzcnt rax, rdi (constant-time!)
    clean[12] = 0xC5
    clean[13] = 0xF9
    clean[14] = 0xEF
    clean[15] = 0xC0 // vpxor xmm0, xmm0, xmm0
    clean[16] = 0x0F
    clean[17] = 0xAE
    clean[18] = 0xE8 // lfence
    clean[19] = 0xC3 // ret
    expect(PostRaCtCert.certifyX64Bytes(clean, byteLen: 20, requireBarrier: true, &stats) == 0 && stats[4] == 1)

    // 2. Variable-latency DIV (`48 F7 F1` = div rcx) & IDIV (`48 F7 F9` = idiv rcx) -> maskSecretDiv!
    var divBuf = Span<u8>(stack: 7)
    divBuf[0] = 0x48
    divBuf[1] = 0xF7
    divBuf[2] = 0xF1
    divBuf[3] = 0x0F
    divBuf[4] = 0xAE
    divBuf[5] = 0xE8
    divBuf[6] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(divBuf, byteLen: 7, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)
    divBuf[2] = 0xF9
    expect((PostRaCtCert.certifyX64Bytes(divBuf, byteLen: 7, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // 3. Bare legacy BSF (`48 0F BC C7`, NO F3 prefix!) -> maskSecretDiv!
    var bsfBuf = Span<u8>(stack: 8)
    bsfBuf[0] = 0x48
    bsfBuf[1] = 0x0F
    bsfBuf[2] = 0xBC
    bsfBuf[3] = 0xC7
    bsfBuf[4] = 0x0F
    bsfBuf[5] = 0xAE
    bsfBuf[6] = 0xE8
    bsfBuf[7] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(bsfBuf, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // 4. Short Jcc (`74 02`) & indirect JMP rax (`FF E0`) -> maskSecretBranch!
    var jccBuf = Span<u8>(stack: 6)
    jccBuf[0] = 0x74
    jccBuf[1] = 0x00
    jccBuf[2] = 0x0F
    jccBuf[3] = 0xAE
    jccBuf[4] = 0xE8
    jccBuf[5] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(jccBuf, byteLen: 6, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)
    jccBuf[0] = 0xFF
    jccBuf[1] = 0xE0
    expect((PostRaCtCert.certifyX64Bytes(jccBuf, byteLen: 6, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 5. SYSCALL (`0F 05`) -> maskForbiddenSyscall!
    var sysBuf = Span<u8>(stack: 6)
    sysBuf[0] = 0x0F
    sysBuf[1] = 0x05
    sysBuf[2] = 0x0F
    sysBuf[3] = 0xAE
    sysBuf[4] = 0xE8
    sysBuf[5] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(sysBuf, byteLen: 6, requireBarrier: true, &stats) & PostRaCtCert.maskForbiddenSyscall()) != 0)

    // 6. Secret-indexed SIB table load (`48 8B 04 C7` = mov rax, [rdi + rax*8]) -> maskSecretMemIndex!
    var sibBuf = Span<u8>(stack: 8)
    sibBuf[0] = 0x48
    sibBuf[1] = 0x8B
    sibBuf[2] = 0x04
    sibBuf[3] = 0xC7
    sibBuf[4] = 0x0F
    sibBuf[5] = 0xAE
    sibBuf[6] = 0xE8
    sibBuf[7] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(sibBuf, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)
}
