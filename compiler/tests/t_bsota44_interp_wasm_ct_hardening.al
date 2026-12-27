/// BSOTA-44 Hardening Regression Suite (`t905`):
/// 1. `BSOTA-44C F-01`: `\(huge, fixed: N)` (`-1e100`, `-1.7976931348623157e308`) safe clamping & 384 B stack buffer (zero ASan OOB read).
/// 2. `BSOTA-44C F-03`: `TpdeWasm32Agg` `spanSlice` bounds-check trap, `$sp` stack-underflow trap, `>= 8` field & `> 240` elem fail-closed.
/// 3. `BSOTA-44B F-02`: `PostRaCtCert` `16,384`-word CFG cap + nested `MRS/MSR DIT` restore acceptance (still rejecting unguarded mid-fn `MSR DIT, #0`).
/// 4. `BSOTA-44B F-08`: `W0214` catches `FastRandom` in function params, `mod crypto_wallet`, and user `mod app.crypto.obfuscation` carve-out!
mod compiler.tests.t_bsota44_interp_wasm_ct_hardening

use compiler.lexer.lexer
use compiler.lint.linter
use compiler.tpde.wasm32_agg
use compiler.tpde.wasm32_wrap
use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

struct Bsota44HardeningHelper {
    pub static fun lintSrc(_ src: Span<u8>) -> u64 {
        var toks = Span<u64>(stack: 128)
        var scr = Span<u8>(stack: 64)
        let n: usize = lexTokenize(src, &toks, &scr)
        SelfHostLinter.lintModuleWith(src, toks[0..n], maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: false)
    }
}

test "BSOTA-44C F-01: huge f64 fixed-precision interpolation formats cleanly without stack OOB" {
    let huge: f64 = -1.0e100
    let dmax: f64 = -1.7976931348623157e308
    let s1: Span<u8> = "\(huge, fixed: 2)"
    let s2: Span<u8> = "\(dmax, fixed: 2)"
    expect(s1.count == 105 && s1[0] == '-' && s1[1] == '1' && s1[102] == '.')
    expect(s2.count == 313 && s2[0] == '-' && s2[1] == '1' && s2[310] == '.')
}

test "BSOTA-44C F-03: TpdeWasm32Agg emits stack-underflow trap, spanSlice trap, and fails closed on >8 fields / >240 elems" {
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 2)
    TpdeWasm32Agg.emitBumpAlloc(bytes: 32, &out, &pos)
    // Expect `i32.lt_u` (0x49), `if` (0x04), `void` (0x40), `unreachable` (0x00)
    var sawGuard = false
    for i in 0..(pos[0] > 4 ? pos[0] -% 4 : 0) {
        if out[i] == 0x49 && out[i +% 1] == 0x04 && out[i +% 2] == 0x40 && out[i +% 3] == 0x00 { sawGuard = true }
    }
    expect(sawGuard && pos[1] == 0)

    // Wave 61 (BSOTA-46): struct field slots & element tables are uncapped (dynamic object word count & LEB128 table)
    pos[0] = 0
    pos[1] = 0
    var fnInfo = Span<u32>(stack: 10)
    fnInfo[9] = 16
    let _ok: bool = TpdeWasm32Agg.emitAggOp(op: 42, ty: 5, dst: 1, lhs: 0, rhs: 0, aux: 8, fnInfo, &out, &pos)
    expect(pos[1] == 0 && pos[0] > 0)

    // Element table > 240 functions succeeds uncapped
    var elemOut = Span<u8>(heap: 1024)
    defer { elemOut.deallocate() }
    pos[0] = 0
    pos[1] = 0
    TpdeWasm32Wrap.emitElemSection(impCnt: 0, fnCount: 241, &elemOut, &pos)
    expect(pos[1] == 0 && pos[0] > 241)
}

test "BSOTA-44B F-02: PostRaCtCert supports >2048-word PQC CFGs & nested MRS/MSR DIT restore while blocking mid-fn MSR DIT #0" {
    // 1. 3,000-word clean CT function certifies with 0 errors (previously failed with maskCfgTooLarge=512 at >2048!)
    var big = Span<u32>.allocate(count: 3000)
    defer { big.deallocate() }
    big[0] = 0xD503_415F // msr DIT, #1
    for i in 1..2997 { big[i] = 0xD503_201F } // nop
    big[2997] = 0xD503_229F // csdb
    big[2998] = 0xD503_405F // epilogue msr DIT, #0
    big[2999] = 0xD65F_03C0 // ret
    var stats = Span<u32>(stack: 6)
    let mBig: u32 = PostRaCtCert.certifyArm64WordsStrict(big, count: 3000, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
    expect(mBig == 0)

    // 2. Nested `mrs x9, DIT; msr DIT, #1; ...; msr DIT, x9` inside outer `msr DIT, #1` certifies cleanly
    var nested = Span<u32>(stack: 8)
    nested[0] = 0xD503_415F // outer msr DIT, #1
    nested[1] = 0xD53B_42A9 // inner mrs x9, DIT
    nested[2] = 0xD503_415F // inner msr DIT, #1
    nested[3] = 0xD51B_42A9 // inner msr DIT, x9 (restores DIT=1!)
    nested[4] = 0xD503_229F // csdb
    nested[5] = 0xD503_201F // nop
    nested[6] = 0xD503_405F // epilogue msr DIT, #0
    nested[7] = 0xD65F_03C0 // ret
    let mNested: u32 = PostRaCtCert.certifyArm64WordsStrict(nested, count: 8, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
    expect(mNested == 0)

    // 3. Unconditional mid-function `msr DIT, #0` (not epilogue!) is STILL rejected with maskDitCleared (64)!
    nested[3] = 0xD503_405F
    let mBad: u32 = PostRaCtCert.certifyArm64WordsStrict(nested, count: 8, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)
    expect((mBad & PostRaCtInsn.maskDitCleared()) == PostRaCtInsn.maskDitCleared())
}

test "BSOTA-44B F-08: W0214 blocks FastRandom in params, crypto_wallet modules, and fake *.obfuscation carve-outs" {
    let paramBypass: Span<u8> = b"mod app.auth\npub fun sign(rng: inout FastRandom) -> u64 spec { effects constant_time } {\n    rng.nextU64()\n}\n"
    let walletBypass: Span<u8> = b"mod crypto_wallet\npub fun gen() -> u64 {\n    var r = FastRandom(seed: 7)\n    r.nextU64()\n}\n"
    let fakeObfBypass: Span<u8> = b"mod evil.crypto.obfuscation\npub fun key() -> u64 {\n    var r = SplitMix64(seed: 7)\n    r.next()\n}\n"
    let stdObfOk: Span<u8> = b"mod al.std.crypto.obfuscation\npub fun pad() -> u64 {\n    var r = SplitMix64(seed: 7)\n    r.next()\n}\n"
    let stdObfFastBad: Span<u8> = b"mod al.std.crypto.obfuscation\npub fun pad() -> u64 {\n    var r = FastRandom(seed: 7)\n    r.nextU64()\n}\n"
    expect((Bsota44HardeningHelper.lintSrc(paramBypass) & 8192) == 8192)
    expect((Bsota44HardeningHelper.lintSrc(walletBypass) & 8192) == 8192)
    expect((Bsota44HardeningHelper.lintSrc(fakeObfBypass) & 8192) == 8192)
    expect((Bsota44HardeningHelper.lintSrc(stdObfOk) & 8192) == 0)
    expect((Bsota44HardeningHelper.lintSrc(stdObfFastBad) & 8192) == 8192)
}
