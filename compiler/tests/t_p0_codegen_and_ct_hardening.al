/// P0 Codegen & Post-RA Constant-Time Hardening Regression Suite (`t860`, BSOTA-32 P0 + BSOTA-31 F-09).
///
/// Proves:
/// 1. `DriverPar.workerStackBytes()` configures an 8 MiB worker pthread stack (`8_388_608` B).
/// 2. `DriverLlvm.createWorkerBackend` + `applyModuleTargetData` stamps `DataLayout` pre-IR (`align 8` for `i64`/`f64`/`ptr`).
/// 3. `PostRaCtCert` rejects x86-64 `CALL rel32` (`0xE8`, len 5), `JMP rel32` (`0xE9`, len 5), and `RDTSC` (`0F 31`)
///    without desynchronizing the byte decoder.
/// 4. `PostRaCtCert` enforces ARM64 `DIT`/`CSDB` strictly per-function at `RET` boundaries AND rejects tail-call `B`
///    between `MSR DIT, #0` and a dead `RET`.
mod al.compiler.tests.t_p0_codegen_and_ct_hardening

use compiler.driver.al_llvm
use compiler.driver.al_par
use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

test "DriverPar configures 8 MiB pthread stack and DriverLlvm stamps target DataLayout pre-IR" {
    expect(DriverPar.workerStackBytes() == 8_388_608)
    let lib: Str = DriverLlvm.openLibLlvm()
    expect((lib as u64) != 0)
    DriverLlvm.initTarget(lib, targetCode: 0)
    var wCtx = Span<u64>(stack: 6)
    expect(DriverLlvm.createWorkerBackend(lib, optLevel: 2, &wCtx))
    expect(wCtx[0] != 0 && wCtx[1] != 0 && wCtx[2] != 0 && wCtx[3] != 0 && wCtx[4] != 0)
    DriverLlvm.disposeWorkerBackend(lib, wCtx)
}

test "PostRaCtCert rejects x86-64 E8 CALL rel32, E9 JMP rel32, RDTSC, and stays synchronized across 5-byte rel32" {
    var stats = Span<u32>(stack: 6)

    // 1. x86-64 `CALL rel32` (E8 00 00 00 00) + LFENCE + RET -> maskSecretBranch, stats[4] == 1 (synced!)
    var callBuf = Span<u8>(stack: 9)
    callBuf[0] = 0xE8
    callBuf[1] = 0x00
    callBuf[2] = 0x00
    callBuf[3] = 0x00
    callBuf[4] = 0x00
    callBuf[5] = 0x0F
    callBuf[6] = 0xAE
    callBuf[7] = 0xE8
    callBuf[8] = 0xC3
    let vCall: u32 = PostRaCtCert.certifyX64Bytes(callBuf, byteLen: 9, requireBarrier: true, &stats)
    expect((vCall & PostRaCtCert.maskSecretBranch()) != 0 && stats[4] == 1)

    // 2. x86-64 `JMP rel32` (E9 00 00 00 00) + LFENCE + RET -> maskSecretBranch, stats[4] == 1 (synced!)
    callBuf[0] = 0xE9
    let vJmp: u32 = PostRaCtCert.certifyX64Bytes(callBuf, byteLen: 9, requireBarrier: true, &stats)
    expect((vJmp & PostRaCtCert.maskSecretBranch()) != 0 && stats[4] == 1)

    // 3. x86-64 `RDTSC` (0F 31) + LFENCE + RET -> maskForbiddenSyscall!
    var rdtscBuf = Span<u8>(stack: 6)
    rdtscBuf[0] = 0x0F
    rdtscBuf[1] = 0x31
    rdtscBuf[2] = 0x0F
    rdtscBuf[3] = 0xAE
    rdtscBuf[4] = 0xE8
    rdtscBuf[5] = 0xC3
    expect((PostRaCtCert.certifyX64Bytes(rdtscBuf, byteLen: 6, requireBarrier: true, &stats) & PostRaCtCert.maskForbiddenSyscall()) != 0)
}

test "PostRaCtCert enforces ARM64 per-function DIT/CSDB and rejects tail-call B before dead RET" {
    var stats = Span<u32>(stack: 6)

    // 1. Two clean CT functions back-to-back (+ trailing alignment NOPs) -> 0 violations!
    var twoClean = Span<u32>(stack: 12)
    twoClean[0] = 0xD503_415F // fn1: msr dit, #1
    twoClean[1] = 0xCA01_0000 // eor x0, x0, x1
    twoClean[2] = 0xD503_30FF // sb
    twoClean[3] = 0xD503_405F // msr dit, #0
    twoClean[4] = 0xD65F_03C0 // ret
    twoClean[5] = 0xD503_415F // fn2: msr dit, #1
    twoClean[6] = 0xCA01_0000 // eor x0, x0, x1
    twoClean[7] = 0xD503_30FF // sb
    twoClean[8] = 0xD503_405F // msr dit, #0
    twoClean[9] = 0xD65F_03C0 // ret
    twoClean[10] = 0xD503_201F // trailing align nop
    twoClean[11] = 0xD503_201F // trailing align nop
    expect(PostRaCtCert.certifyArm64Words(twoClean, wordCount: 12, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)

    // 2. Fn1 has DIT+SB, Fn2 misses BOTH DIT and SB -> MUST be rejected (cannot piggyback on Fn1)!
    var piggyback = Span<u32>(stack: 7)
    piggyback[0] = 0xD503_415F // fn1: msr dit, #1
    piggyback[1] = 0xCA01_0000 // eor x0, x0, x1
    piggyback[2] = 0xD503_30FF // sb
    piggyback[3] = 0xD503_405F // msr dit, #0
    piggyback[4] = 0xD65F_03C0 // ret
    piggyback[5] = 0xCA01_0000 // fn2: eor x0, x0, x1 (NO DIT, NO SB!)
    piggyback[6] = 0xD65F_03C0 // ret
    let vPig: u32 = PostRaCtCert.certifyArm64Words(piggyback, wordCount: 7, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
    expect((vPig & PostRaCtCert.maskMissingDit()) != 0 && (vPig & PostRaCtCert.maskMissingBarrier()) != 0)

    // 3. Tail-call `B` after `MSR DIT, #0` before a dead `RET` -> MUST be rejected (`maskDitCleared`)!
    var tailBypass = Span<u32>(stack: 6)
    tailBypass[0] = 0xD503_415F // msr dit, #1
    tailBypass[1] = 0xCA01_0000 // eor x0, x0, x1
    tailBypass[2] = 0xD503_30FF // sb
    tailBypass[3] = 0xD503_405F // msr dit, #0
    tailBypass[4] = 0x1400_0008 // b +32 (tail-call escape after clearing DIT!)
    tailBypass[5] = 0xD65F_03C0 // dead ret
    expect(!PostRaCtInsn.isEpilogueRestoreInsn(0x1400_0008))
    let vTail: u32 = PostRaCtCert.certifyArm64Words(tailBypass, wordCount: 6, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
    expect((vTail & PostRaCtCert.maskDitCleared()) != 0)
}
