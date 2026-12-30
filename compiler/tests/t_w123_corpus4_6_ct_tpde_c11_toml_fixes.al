/// Wave 123 (`t1286` + `t1285` — `W123-D`) Verification Suite: Corpus 4 & 6 P0 Fixes across
/// Post-RA CT Certifier (ARM64 + x86_64), TPDE ARM64 `srem`/`urem`, `i64::MIN` constant folding,
/// C11 `FP_CONTRACT OFF` prelude, and TOML 1.0 key/table validation (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w123_corpus4_6_ct_tpde_c11_toml_fixes

use al.std.encoding.toml
use compiler.emit.c11_buf
use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

private fun containsBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion; requires hayLen <= hay.count } {
    if needle.count == 0 || hayLen < needle.count { return false }
    let end: usize = hayLen -% needle.count +% 1
    for i in 0..end {
        var eq = true
        for k in 0..needle.count { if hay[i +% k] != needle[k] { eq = false
            break } }
        if eq { return true }
    }
    false
}

/// Exported arithmetic parity kernel (`7 % -2 == 1` & `i64::MIN` wrap) tested across `-O2`, `--fast` (TPDE), `--emit=c`, & `--target wasm32`.
pub fun kernelArithParity(_ b: i64) -> i64
spec { effects no_alloc, no_recursion } {
    let r: i64 = 7 % (b == 0 ? -2 : b)
    let minI64: i64 = -9223372036854775807 -% 1
    let wrap: i64 = minI64 -% 1
    (r == 1 && wrap == 9223372036854775807) ? 42 : -1
}

test "W123-D: ARM64 Post-RA CT rejects FCMP+B.LT, LD1 secret addr & INS+UMOV taint laundering" {
    var stats = Span<u32>(stack: 6)

    // 1. ARM64 scalar FCMP d0, d1 (0x1E612000) + B.LT +8 (0x5400004B) with secretVecMask=0xFF -> maskSecretBranch
    let fcmpBr: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0x1E61_2000, // fcmp d0, d1
        0x5400_004B, // b.lt +8
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(fcmpBr, wordCount: 6, secretGprMask: 0xFF, secretVecMask: 0xFF, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 2. ARM64 NEON LD1 {v0.16b}, [x0] (0x4C407000) with tainted base x0 -> maskSecretMemIndex
    let ld1Bad: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0x4C40_7000, // ld1.16b {v0}, [x0]
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(ld1Bad, wordCount: 5, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)

    // 3. ARM64 INS v0.d[0], x0 (0x4E081C00) -> UMOV x9, v0.d[0] (0x4E083C09) -> CBZ x9 (0xB4000049) -> maskSecretBranch
    let insUmov: Span<u32> = [
        0xD503_415F, // msr DIT, #1
        0x4E08_1C00, // ins v0.d[0], x0
        0x4E08_3C09, // umov x9, v0.d[0]
        0xB400_0049, // cbz x9, +8
        0xD503_30FF, // sb
        0xD503_405F, // msr DIT, #0
        0xD65F_03C0  // ret
    ]
    expect((PostRaCtCert.certifyArm64Words(insUmov, wordCount: 7, secretGprMask: 0xFF, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)
}

test "W123-D: x86_64 Post-RA CT rejects RDTSCP and certifies AES-NI + SSE shifts + LFENCE cleanly" {
    var stats = Span<u32>(stack: 6)

    // 1. x86_64 RDTSCP (0F 01 F9) + LFENCE + RET -> REJECT maskForbiddenSyscall
    let rdtscp: Span<u8> = [0x0F, 0x01, 0xF9, 0x0F, 0xAE, 0xE8, 0xC3]
    expect((PostRaCtCert.certifyX64Bytes(rdtscp, byteLen: 7, requireBarrier: true, &stats) & PostRaCtInsn.maskForbiddenSyscall()) != 0)

    // 2. x86_64 AES-NI `aesenc xmm0, xmm1` (66 0F 38 DC C1) + `aeskeygenassist $1` (66 0F 3A DF C1 01)
    //    + SSE shift `pslld $7, xmm0` (66 0F 72 F0 07) + `lfence` (0F AE E8) + `ret` (C3) -> CERTIFIED (0)!
    let aesSse: Span<u8> = [
        0x66, 0x0F, 0x38, 0xDC, 0xC1,
        0x66, 0x0F, 0x3A, 0xDF, 0xC1, 0x01,
        0x66, 0x0F, 0x72, 0xF0, 0x07,
        0x0F, 0xAE, 0xE8,
        0xC3
    ]
    expect(PostRaCtCert.certifyX64Bytes(aesSse, byteLen: 20, requireBarrier: true, &stats) == 0 && stats[4] == 1)
}

test "W123-D: Arith parity (7 % -2, i64::MIN wrap), C11 FP_CONTRACT OFF & 6/6 TOML key/table rejections" {
    expect(kernelArithParity(-2) == 42)
    let negTwo: i64 = -2
    expect((7 % negTwo) == 1)
    let min64: i64 = -9223372036854775807 -% 1
    expect(min64 < 0 && (min64 -% 1) == 9223372036854775807)

    // C11 prelude must emit `#pragma STDC FP_CONTRACT OFF` for exact IEEE-754 non-contracted parity
    var hdr = Span<u8>(stack: 512)
    var cur = Span<u32>(stack: 4)
    C11Buf.putPrelude(&hdr, &cur)
    expect(containsBytes(hdr, hayLen: cur[0] as usize, b"#pragma STDC FP_CONTRACT OFF\n"))

    // All 6 Corpus-6 invalid TOML table headers & keys MUST be rejected fail-closed!
    expect(!TOML.scanSummary(b"[a..b]\nx = 1\n").valid)
    expect(!TOML.scanSummary(b"[.a]\nx = 1\n").valid)
    expect(!TOML.scanSummary(b"[a.]\nx = 1\n").valid)
    expect(!TOML.scanSummary(b"[bad table name]\nx = 1\n").valid)
    expect(!TOML.scanSummary(b"key with space = 1\n").valid)
    expect(!TOML.scanSummary(b"a == 1\n").valid)

    // Valid dotted & quoted TOML table headers and keys remain accepted!
    let goodToml: Span<u8> = b"[a.b.\"c d\"]\n\"key with space\" = 1\na.b_c-1 = \"ok\"\n"
    let sum: TOMLParseSummary = TOML.scanSummary(goodToml)
    expect(sum.valid && sum.tables == 1 && sum.entries == 2)
}
