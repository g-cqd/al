/// Wave 124 (`t1267` — `CRT-P2-3`) Verification Suite: Full x86_64 16-GPR + 16-XMM + RFLAGS +
/// Stack Taint Propagator in `PostRaCtCert` / `PostRaCtInsn` (`proven mod`, `0` leaks).
///
/// Proves:
/// 1. Public-counter CT loop (`xor ecx, ecx; add ecx, 1; cmp ecx, 16; jne ...; lfence; ret`) -> `CERTIFIED` (`0`);
/// 2. Secret-dependent branch (`test rdi, rdi; jz ...`) & propagated `mov r10, rdi; test r10, r10; jne ...` -> `maskSecretBranch`;
/// 3. Secret base-pointer load (`mov rax, [rdi]`) & secret SIB index (`mov rax, [rsp+rdi*8]`) -> `maskSecretMemIndex`;
/// 4. Untainted stack-frame reload (`mov rax, [rsp+8]`) -> `CERTIFIED` (`0`), while tainted stack spill+reload propagates taint into `test`+`jz`;
/// 5. Self-zeroing untaint (`xor edi, edi; test rdi, rdi; jz ...` and `pxor xmm0, xmm0; ucomisd xmm0, xmm0; jz ...`) -> `CERTIFIED` (`0`);
/// 6. Preserves all Wave 118/123 x86_64 checks (`DIV`/`DIVSD`/`RDTSCP`/`AES-NI` + `SSE shifts`).
proven mod compiler.tests.t_w124_x64_ct_taint_propagator

use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

test "W124 CRT-P2-3: Public-counter CT loops and self-zeroing untaint certify cleanly on x86_64" {
    var stats = Span<u32>(stack: 6)

    // 1. Public-counter CT loop:
    //    31 c9 (xor ecx, ecx); 83 c1 01 (add ecx, 1); 83 f9 10 (cmp ecx, 16); 75 f8 (jne -8); 0f ae e8 (lfence); c3 (ret)
    let pubLoop: Span<u8> = [0x31, 0xC9, 0x83, 0xC1, 0x01, 0x83, 0xF9, 0x10, 0x75, 0xF8, 0x0F, 0xAE, 0xE8, 0xC3]
    expect(PostRaCtCert.certifyX64Bytes(pubLoop, byteLen: 14, requireBarrier: true, &stats) == 0 && stats[4] == 1)

    // 2. Public immediate loop counter with long JNE (`0F 85`):
    //    b9 10 00 00 00 (mov ecx, 16); 83 e9 01 (sub ecx, 1); 0f 85 f7 ff ff ff (jne); 0f ae e8 (lfence); c3 (ret)
    let pubLoopLong: Span<u8> = [0xB9, 0x10, 0x00, 0x00, 0x00, 0x83, 0xE9, 0x01, 0x0F, 0x85, 0xF7, 0xFF, 0xFF, 0xFF, 0x0F, 0xAE, 0xE8, 0xC3]
    expect(PostRaCtCert.certifyX64Bytes(pubLoopLong, byteLen: 18, requireBarrier: true, &stats) == 0)

    // 3. Untainted stack-frame reload: 48 8b 44 24 08 (mov rax, [rsp+8]); 0f ae e8 (lfence); c3 (ret)
    let stkReload: Span<u8> = [0x48, 0x8B, 0x44, 0x24, 0x08, 0x0F, 0xAE, 0xE8, 0xC3]
    expect(PostRaCtCert.certifyX64Bytes(stkReload, byteLen: 9, requireBarrier: true, &stats) == 0)

    // 4. Self-zeroing GPR untaint: 31 ff (xor edi, edi); 48 85 ff (test rdi, rdi); 74 03 (jz +3); 0f ae e8 (lfence); c3 (ret)
    let selfZero: Span<u8> = [0x31, 0xFF, 0x48, 0x85, 0xFF, 0x74, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect(PostRaCtCert.certifyX64Bytes(selfZero, byteLen: 11, requireBarrier: true, &stats) == 0)

    // 5. Self-zeroing XMM untaint: 66 0f ef c0 (pxor xmm0, xmm0); 66 0f 2e c0 (ucomisd xmm0, xmm0); 74 03 (jz); lfence; ret
    let xmmSelfZero: Span<u8> = [0x66, 0x0F, 0xEF, 0xC0, 0x66, 0x0F, 0x2E, 0xC0, 0x74, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect(PostRaCtCert.certifyX64Bytes(xmmSelfZero, byteLen: 14, requireBarrier: true, &stats) == 0)
}

test "W124 CRT-P2-3: Secret branches, secret base/SIB loads, REX.R/B & stack-slot taint are rejected fail-closed" {
    var stats = Span<u32>(stack: 6)

    // 1. Secret branch on rdi: 48 85 ff (test rdi, rdi); 74 03 (jz +3); 0f ae e8 (lfence); c3 (ret) -> maskSecretBranch
    let secBr: Span<u8> = [0x48, 0x85, 0xFF, 0x74, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(secBr, byteLen: 9, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 2. Propagated secret across REX.B into r10: 49 89 fa (mov r10, rdi); 4d 85 d2 (test r10, r10); 75 03 (jne); lfence; ret
    let secR10: Span<u8> = [0x49, 0x89, 0xFA, 0x4D, 0x85, 0xD2, 0x75, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(secR10, byteLen: 12, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 3. Secret base-pointer load (Corpus 4 FP): 48 8b 07 (mov rax, [rdi]); 0f ae e8 (lfence); c3 (ret) -> maskSecretMemIndex
    let secBase: Span<u8> = [0x48, 0x8B, 0x07, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(secBase, byteLen: 7, requireBarrier: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)

    // 4. Secret SIB index load: 48 8b 04 fc (mov rax, [rsp+rdi*8]); lfence; ret -> maskSecretMemIndex
    let secSib: Span<u8> = [0x48, 0x8B, 0x04, 0xFC, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(secSib, byteLen: 8, requireBarrier: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)

    // 5. Stack spill of secret rdi -> reload into rax -> branch:
    //    48 89 7c 24 08 (mov [rsp+8], rdi); 48 8b 44 24 08 (mov rax, [rsp+8]); 48 85 c0 (test rax, rax); 74 03 (jz); lfence; ret
    let stkSpillBr: Span<u8> = [0x48, 0x89, 0x7C, 0x24, 0x08, 0x48, 0x8B, 0x44, 0x24, 0x08, 0x48, 0x85, 0xC0, 0x74, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(stkSpillBr, byteLen: 19, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 6. Tainted XMM comparison -> branch: 66 0f 2e c1 (ucomisd xmm0, xmm1); 74 03 (jz); lfence; ret -> maskSecretBranch
    let xmmBr: Span<u8> = [0x66, 0x0F, 0x2E, 0xC1, 0x74, 0x03, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(xmmBr, byteLen: 10, requireBarrier: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)
}
