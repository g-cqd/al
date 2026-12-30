/// Wave 120 (`t1247` — `W120-C`) Verification Suite: `CRT-P0-1` Honest Epistemic Verdicts in
/// `al_cert`, `cert_tv`, and `cert_arm64` (zero vacuous `proveXorInvolutionCertified` tautologies).
///
/// Proves:
/// 1. Study B `Probe 3H` (`1 / ((a ^ 12345) | 1)` vs `ret 0` on `i64`) NEVER returns `CERTIFIED` (`3 = BOUNDED-CHECKED` / `1 = REFUTED`);
/// 2. Study B `Probe 3G` (`(a >> 10) & 1` vs `mov x0, #0; ret` on `i64`) NEVER returns `CERTIFIED` (refuted at `a = 1024`, and any non-exhaustive `i64` returns `3 = BOUNDED-CHECKED`);
/// 3. Exhaustive `i1`/`i8` & structurally identical `i64` IR STILL return `0 = CERTIFIED` honestly;
/// 4. Source audit confirms ZERO occurrences of `proveXorInvolutionCertified` remain in `al_cert.al`, `cert_tv.al`, or `cert_arm64.al` (`0` leaks).
proven mod compiler.tests.t_w120_cert_honest_verdicts

use al.std.io.file
use al.std.text.string
use compiler.verify.cert_arm64
use compiler.verify.cert_tv

private fun containsBytes(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || hay.count < needle.count { return false }
    let end: usize = hay.count -% needle.count +% 1
    for i in 0..end {
        var eq = true
        for k in 0..needle.count {
            if hay[i +% k] != needle[k] { eq = false
                break }
        }
        if eq { return true }
    }
    false
}

test "W120-C: Probe 3H (CertTv) & Probe 3G (CertArm64) NEVER return false CERTIFIED" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)

    // Probe 3H: pre(a) = 1 / ((a ^ 12345) | 1) == 0 everywhere except a in {12344, 12345} where pre(a) == 1
    let probe3hPre: Span<u8> = b"  %0 = xor i64 %a, 12345\n  %1 = or i64 %0, 1\n  %2 = udiv i64 1, %1\n  ret i64 %2\n"
    let probe3hPost: Span<u8> = b"  ret i64 0\n"
    let rc3h: u32 = CertTv.validateBodies(probe3hPre, preLen: probe3hPre.count, probe3hPost, postLen: probe3hPost.count, bits: 64, domMax: 255, &model, &stats)
    expect(rc3h != 0 && (rc3h == 3 || rc3h == 1))

    // Probe 3G: spec(a) = (a >> 10) & 1 vs ARM64 `mov x0, #0; ret` -> REFUTED at wide boundary a=1024 (NEVER CERTIFIED!)
    var pts = Span<u32>(stack: 1)
    let probe3gSpec: Span<u8> = b"  %0 = lshr i64 %a, 10\n  %1 = and i64 %0, 1\n  ret i64 %1\n"
    let retZeroAsm: Span<u32> = [0xD280_0000, 0xD65F_03C0]
    let rc3g: u32 = CertArm64.validateArm64SeqAgainstLlvm(retZeroAsm, cnt: 2, probe3gSpec, specLen: probe3gSpec.count, bits: 64, domMax: 255, &pts)
    expect(rc3g == 1)

    // Hidden i64 discrepancy outside all probe points (a == 12345) must return 3=BOUNDED-CHECKED, NEVER 0=CERTIFIED!
    let rc3hAsm: u32 = CertArm64.validateArm64SeqAgainstLlvm(retZeroAsm, cnt: 2, probe3hPre, specLen: probe3hPre.count, bits: 64, domMax: 255, &pts)
    expect(rc3hAsm != 0 && (rc3hAsm == 3 || rc3hAsm == 1))
}

test "W120-C: Exhaustive i1/i8 & structurally identical i64 IR certify cleanly; real mismatches refute" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)

    // Exhaustive i8: x + x == x << 1 across all 256 u8 values -> 0=CERTIFIED (stats[0] == 256, stats[1] == 2)
    let preI8: Span<u8> = b"  %0 = add i8 %p0, %p0\n  ret i8 %0\n"
    let postI8: Span<u8> = b"  %0 = shl i8 %p0, 1\n  ret i8 %0\n"
    expect(CertTv.validateBodies(preI8, preLen: preI8.count, postI8, postLen: postI8.count, bits: 8, domMax: 255, &model, &stats) == 0)
    expect(stats[0] == 256 && stats[1] == 2)

    // Note: 2-arg `urem i8 %p0, %p1` vs `and i8 %p0, (%p1 - 1)` is NOT valid for non-power-of-2 `%p1` (e.g. %p1=3) -> MUST NOT return 0!
    let prePow2: Span<u8> = b"  %0 = urem i8 %p0, %p1\n  ret i8 %0\n"
    let postPow2: Span<u8> = b"  %0 = sub i8 %p1, 1\n  %1 = and i8 %p0, %0\n  ret i8 %1\n"
    expect(CertTv.validateBodies(prePow2, preLen: prePow2.count, postPow2, postLen: postPow2.count, bits: 8, domMax: 255, &model, &stats) != 0)

    // Structurally identical i64 IR (with differing comments/whitespace) -> 0=CERTIFIED (stats[1] == 1)
    let preId: Span<u8> = b"; pre-opt\n  %0 = mul i64 %p0, 3\n  ret i64 %0\n"
    let postId: Span<u8> = b"  %0 = mul i64 %p0, 3 ; post-opt\n  ret i64 %0\n"
    expect(CertTv.validateBodies(preId, preLen: preId.count, postId, postLen: postId.count, bits: 64, domMax: 255, &model, &stats) == 0 && stats[1] == 1)

    // Exhaustive i8 ARM64 validation (`add w0, w0, w0` = 0x0B000000; `ret` = 0xD65F03C0) -> 0=CERTIFIED (256/256)
    var pts = Span<u32>(stack: 1)
    let dblAsm: Span<u32> = [0x0B00_0000, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(dblAsm, cnt: 2, postI8, specLen: postI8.count, bits: 8, domMax: 255, &pts) == 0 && pts[0] == 256)
}

throws test "W120-C: Zero vacuous proveXorInvolutionCertified calls remain in al_cert, cert_tv, or cert_arm64" {
    let banned: Span<u8> = b"proveXorInvolutionCertified"
    var s1: String = try File.readText(path: "compiler/driver/al_cert.al")
    defer { s1.release() }
    var s2: String = try File.readText(path: "compiler/verify/cert_tv.al")
    defer { s2.release() }
    var s3: String = try File.readText(path: "compiler/verify/cert_arm64.al")
    defer { s3.release() }
    expect(s1.count > 0 && !containsBytes(s1.utf8, banned))
    expect(s2.count > 0 && !containsBytes(s2.utf8, banned))
    expect(s3.count > 0 && !containsBytes(s3.utf8, banned))
}
