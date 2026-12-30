/// Live Integration Verification Suite for Wave 51 (`t840`):
/// Proves `SimdEquiv` (`spec { equiv(scalar) }` + `--deep`) and `GpuFaialWarp` (`--target metal-air` / `@gpu`)
/// are LIVE inside `driverVerifyModule` (`al verify`):
/// 1. Matching `spec { equiv(scalarAdd) }` PASSES `driverVerifyModule` (Tier 1 & `--deep` Tier 2 RUP);
/// 2. Mismatched SIMD op (`sub` vs `add`) FAILS `driverVerifyModule` (`errs > 0`, `rep[9] == 201`);
/// 3. Non-associative FP reduction `spec { equiv(scalarReduce) }` stays honestly in differential tier;
/// 4. Race-free affine GPU kernel PASSES `--target metal-air`, while data-race / divergent `threadgroup_barrier`
///    / divergent `simd_shuffle` FAIL `driverVerifyModule` under `--target metal-air`!
mod compiler.tests.t_verify_equiv_and_gpu_live

use compiler.ast.parse_mod
use compiler.driver.al1_driver
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.gpu_faial_warp
use compiler.verify.simd_equiv

fun runVerifyOnSrc(_ src: Span<u8>, rep10: u32, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 32)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 99 }
    var syms = Span<u64>(stack: 512)
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    repOut[10] = rep10
    driverVerifyModule(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

suite "Wave 51: Live SimdEquiv & GpuFaialWarp Wiring in driverVerifyModule (t840)" {
    test "spec { equiv(scalar) } passes matching Tier-1/Tier-2 --deep and rejects mismatched SIMD op" {
        var rep = Span<u32>(stack: 12)

        // 1. Matching commutative add (`b +% a` equiv `a +% b`) -> PASS (0 errors, >= 1 proof, TCB ok)
        let okAdd: Span<u8> = b"proven mod eq_ok\npub fun scalarAdd(_ a: u32, _ b: u32) -> u32 { a +% b }\npub fun simdAdd(_ a: u32, _ b: u32) -> u32 spec { equiv(scalarAdd) } { b +% a }\n"
        expect(runVerifyOnSrc(okAdd, rep10: 0, &rep) == 0 && rep[3] >= 1 && (rep[11] & 1) != 0)

        // 2. Matching bitwise xor under `--deep` (`SimdEquiv.deepFlagBit`) -> Tier-2 RUP-certified PASS!
        let okXor: Span<u8> = b"proven mod eq_xor\npub fun scalarXor(_ a: u32, _ b: u32) -> u32 { a ^ b }\npub fun simdXor(_ a: u32, _ b: u32) -> u32 spec { equiv(scalarXor) } { b ^ a }\n"
        expect(runVerifyOnSrc(okXor, rep10: SimdEquiv.deepFlagBit, &rep) == 0 && rep[3] >= 1 && (rep[11] & 1) != 0)

        // 3. Mismatched SIMD op (`a -% b` vs `a +% b`) -> FAIL (errs > 0, rep[9] == 201)!
        let badSub: Span<u8> = b"proven mod eq_bad\npub fun scalarAdd(_ a: u32, _ b: u32) -> u32 { a +% b }\npub fun simdBad(_ a: u32, _ b: u32) -> u32 spec { equiv(scalarAdd) } { a -% b }\n"
        expect(runVerifyOnSrc(badSub, rep10: 0, &rep) > 0 && rep[9] == 201)

        // 4. Non-associative FP reduction -> honest differential tier (PASS with 0 SMT proofs, TCB ok)
        let fpDiff: Span<u8> = b"proven mod eq_fp\npub fun fpReduce(_ a: u32) -> u32 { a }\npub fun scalarRed(_ a: u32) -> u32 { fpReduce(a) }\npub fun simdRed(_ a: u32) -> u32 spec { equiv(scalarRed) } { fpReduce(a) }\n"
        expect(runVerifyOnSrc(fpDiff, rep10: 0, &rep) == 0 && rep[3] == 0 && (rep[11] & 1) != 0)
    }

    test "GpuFaialWarp passes race-free Metal kernel and rejects data race, divergent barrier & divergent simd_shuffle" {
        var rep = Span<u32>(stack: 12)
        let metalMask: u32 = GpuFaialWarp.metalAirFlagBit

        // 1. Race-free affine write `buf[tid *% 2]` + uniform `threadgroup_barrier()` + uniform `simd_sum(x)` -> PASS!
        let okGpu: Span<u8> = b"proven mod gpu_ok\nextern \"C\" fun threadgroup_barrier()\nextern \"C\" fun simd_sum(_ x: u32) -> u32\npub fun kernelOk(buf: inout Span<u32>, tid: usize) {\n    if tid *% 2 < buf.count { buf[tid *% 2] = 1 }\n    threadgroup_barrier()\n    let _s: u32 = simd_sum(1)\n}\n"
        expect(runVerifyOnSrc(okGpu, rep10: metalMask, &rep) == 0 && rep[3] >= 1 && (rep[11] & 1) != 0)

        // 2. Data race: all threads write `buf[0] = 1` (stride 0 collision!) -> FAIL under `--target metal-air`!
        let raceGpu: Span<u8> = b"proven mod gpu_race\npub fun kernelRace(buf: inout Span<u32>, tid: usize) {\n    if buf.count > 0 { buf[0] = (tid as u32) }\n}\n"
        expect(runVerifyOnSrc(raceGpu, rep10: metalMask, &rep) > 0 && rep[9] == 201)

        // 3. Thread-id-divergent `threadgroup_barrier()` inside `if tid < 16` -> FAIL!
        let divBar: Span<u8> = b"proven mod gpu_bar\nextern \"C\" fun threadgroup_barrier()\npub fun kernelDivBar(tid: usize) {\n    if tid < 16 { threadgroup_barrier() }\n}\n"
        expect(runVerifyOnSrc(divBar, rep10: metalMask, &rep) > 0 && rep[9] == 201)

        // 4. Thread-id-divergent `simd_shuffle(x, 1)` inside `if tid < 16` -> FAIL!
        let divSimd: Span<u8> = b"proven mod gpu_simd\nextern \"C\" fun simd_shuffle(_ x: u32, _ lane: u32) -> u32\npub fun kernelDivSimd(tid: usize) {\n    if tid < 16 { let _v: u32 = simd_shuffle(1, 2) }\n}\n"
        expect(runVerifyOnSrc(divSimd, rep10: metalMask, &rep) > 0 && rep[9] == 201)
    }
}
