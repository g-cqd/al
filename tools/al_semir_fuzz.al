/// Cranelift `fuzzgen`-style 4-Way `SemIR v2` Mid-End Differential Fuzzer (`proven mod`, `t942`/`t947`).
///
/// For every deterministic `SemIrVerifier`-certified `SemIR v2` CFG (diamonds, counted loops with 3 block-param
/// accumulators, pure parallel-copy swap cycles `(a, b) = (b, a)`, stack slots, wrapping/bitwise/shift/icmp ops):
///   1. Evaluates unoptimized IR on `SemIrEval` (`wantUnopt`),
///   2. Optimizes via `AegraphOpt.optimizeFunction` + re-verifies via `SemIrVerifier` + evaluates on `SemIrEval`
///      (**asserting `SemIrEval(unopt) == SemIrEval(opt)`!**),
///   3. Emits strict ISO C11 via `SemC11Emit` -> `cc -std=c11 -O2 -Wpedantic -Wall -Wextra -Werror` -> executes natively,
///   4. Emits textual LLVM IR via `SemToLlvm` -> `clang -O2` -> executes natively,
///   5. Emits executable WebAssembly 1.0 `.wasm` via `SemTpdeEmit.emitWasm32` -> executes in Node.js V8!
///
/// Asserts **ALL 4 BACKENDS + `AegraphOpt` MATCH BIT-FOR-BIT** on every seed!
proven mod tools.al_semir_fuzz

use al.std.core.byte_writer
use al.std.io.mmap
use al.std.io.stdio
use al.std.math.random
use al.std.process.command
use al.std.process.types
use compiler.semir.aegraph_opt
use compiler.semir.emit_c11
use compiler.semir.emit_llvm
use compiler.semir.emit_tpde
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir

/// Seeded `SemIR v2` CFG generator & 4-way (`SemIrEval` / `SemC11Emit` / `SemToLlvm` / `SemTpdeEmit` + `AegraphOpt`) oracle.
pub struct SemIrFuzz: Sendable {
    private static fun pickIntOp(_ r: u64) -> u8
    spec { effects no_alloc, no_recursion } {
        switch r % 8 {
            case 0 { SemOp.opAddWrap }
            case 1 { SemOp.opSubWrap }
            case 2 { SemOp.opMulWrap }
            case 3 { SemOp.opBitAnd }
            case 4 { SemOp.opOr }
            case 5 { SemOp.opBitXor }
            case 6 { SemOp.opShl }
            default { SemOp.opLshr }
        }
    }

    private static fun pickCmpPred(_ r: u64) -> u16
    spec { effects no_alloc, no_recursion } { ((r % 6) +% 1) as u16 }

    private static fun emitLoopBlocks(
        _ rng: inout SplitMix64, ty: u32, _ ids: Span<u32>,
        w: inout Span<u64>, wc: inout Span<u32>, b: inout Span<u64>,
        ea: inout Span<u32>, ec: inout Span<u32>, ov: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires ids.count >= 3 && w.count >= 256 && b.count >= 16 && ea.count >= 64 && wc.count >= 1 && ec.count >= 1 && ov.count >= 1 } {
        let c1: u32 = ids[0]
        let cTrips: u32 = ids[1]
        let slot: u32 = ids[2]
        let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
        let va: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 3)
        let vb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 3)
        let vi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 2, arg1: 3)
        let lCmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: vi, arg1: cTrips)
        let _br3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lCmp, arg1: SemInstBuf.packCondTargets(thenBlk: 4, elseBlk: 5))
        let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)

        let _b4: bool = SemInstBuf.beginBlock(&b, blockID: 4, wc)
        let doPureSwap: bool = (rng.next() & 1) == 0
        let slVal: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: ty, arg0: slot, arg1: 0)
        let m1: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: va, arg1: vb)
        let m2: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: m1, arg1: slVal)
        let _st4: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: m2)
        let iNext: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: ty, arg0: vi, arg1: c1)
        var backA = Span<u32>(stack: 3)
        backA[0] = vb
        backA[1] = doPureSwap ? va : m2
        backA[2] = iNext
        let sl4: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, backA, count: 3, &ov)
        let _br4: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: sl4)
        let _e4: bool = SemInstBuf.endBlock(&b, blockID: 4, wc)

        let _b5: bool = SemInstBuf.beginBlock(&b, blockID: 5, wc)
        let endSl: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: ty, arg0: slot, arg1: 0)
        let f1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: ty, arg0: va, arg1: vb)
        let f2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: ty, arg0: f1, arg1: endSl)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: ty, arg0: f2, arg1: 0)
        let _e5: bool = SemInstBuf.endBlock(&b, blockID: 5, wc)
    }

    /// Generates one random verified `SemIR v2` CFG (`SemType.typeI64`, uniform across C11/LLVM/Wasm32 signed icmp).
    /// Also injects algebraic identities (`x ^ x`, `x *% 8`, `x +% 0`) so `AegraphOpt` actively rewrites every seed!
    pub static fun generateFn(
        seed: u64, w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, countsOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires w.count >= 256 && b.count >= 16 && ea.count >= 64 && countsOut.count >= 3 } {
        var rng = SplitMix64(seed: seed ^ 0x6A09_E667_F3BC_C908)
        let ty: u32 = SemType.typeI64
        var wc = Span<u32>(stack: 1)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        wc[0] = 0
        ec[0] = 0
        ov[0] = 0

        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 0)
        let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 0)
        let c0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 0)
        let c1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 0)
        let c8: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: 8, arg1: 0)
        let cTrips: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: ((rng.next() % 7) +% 2) as u32, arg1: 0)
        let cSalt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: ((rng.next() & 0xFFFF) | 1) as u32, arg1: 0)
        let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 8, arg1: 3)
        // Algebraic patterns actively rewritten by AegraphOpt (pow2 mul->shl, x+%0, x^x, GVN)
        let scaled: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: ty, arg0: p0, arg1: c8)
        let addZ: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: ty, arg0: scaled, arg1: c0)
        let seedMix: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: addZ, arg1: cSalt)
        let _st0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: seedMix)
        let dCmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemIrFuzz.pickCmpPred(rng.next()), typeID: SemType.typeBool, arg0: p0, arg1: p1)
        let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: dCmp, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
        let t1: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: p0, arg1: p1)
        let t2: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: t1, arg1: cSalt)
        let _st1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: t2)
        let args1: Span<u32> = [t1, t2, c0]
        let sl1: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, args1, count: 3, &ov)
        let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: sl1)
        let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)

        let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
        let e1: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: p1, arg1: cSalt)
        let e2: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: e1, arg1: p0)
        let args2: Span<u32> = [e2, e1, c0]
        let sl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, args2, count: 3, &ov)
        let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: sl2)
        let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)

        let loopIds: Span<u32> = [c1, cTrips, slot]
        SemIrFuzz.emitLoopBlocks(&rng, ty: ty, loopIds, &w, &wc, &b, &ea, &ec, &ov)
        countsOut[0] = wc[0]
        countsOut[1] = 6
        countsOut[2] = ec[0]
        ty
    }

    private static fun putHexU64(out: inout Span<u8>, cur: inout Span<u32>, _ val: u64)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        let hex: Span<u8> = b"0123456789ABCDEF"
        SemC11Emit.putStr(&out, &cur, b"0x")
        var shift: u64 = 60
        for _ in 0..16 {
            let nib = ((val >> shift) & 15) as usize
            SemC11Emit.putWord(&out, &cur, hex[nib] as u64, len: 1)
            shift = shift -% 4
        }
        SemC11Emit.putStr(&out, &cur, b"ULL")
    }

    private static fun appendC11Harness(
        startSeed: u64, okCount: usize, _ in0: Span<u64>, _ in1: Span<u64>, _ expVals: Span<u64>,
        cOut: inout Span<u8>, cCur: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires okCount <= in0.count && okCount <= in1.count && okCount <= expVals.count && cOut.count <= 2_000_000 && cCur.count >= 1 } {
        SemC11Emit.putStr(&cOut, &cCur, b"int main(void) {\n")
        for idx in 0..okCount {
            let sd: u64 = startSeed +% (idx as u64)
            SemC11Emit.putStr(&cOut, &cCur, b"  if ((uint64_t)fuzz_")
            SemC11Emit.putU32(&cOut, &cCur, sd as u32)
            SemC11Emit.putStr(&cOut, &cCur, b"((int64_t)")
            SemIrFuzz.putHexU64(&cOut, &cCur, in0[idx])
            SemC11Emit.putStr(&cOut, &cCur, b", (int64_t)")
            SemIrFuzz.putHexU64(&cOut, &cCur, in1[idx])
            SemC11Emit.putStr(&cOut, &cCur, b") != ")
            SemIrFuzz.putHexU64(&cOut, &cCur, expVals[idx])
            SemC11Emit.putStr(&cOut, &cCur, b") return ")
            SemC11Emit.putU32(&cOut, &cCur, ((idx % 120) +% 1) as u32)
            SemC11Emit.putStr(&cOut, &cCur, b";\n")
        }
        SemC11Emit.putStr(&cOut, &cCur, b"  return 0;\n}\n")
    }

    private static fun appendLlvmHarness(
        startSeed: u64, okCount: usize, _ in0: Span<u64>, _ in1: Span<u64>, _ expVals: Span<u64>,
        llOut: inout Span<u8>, llCur: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires okCount <= in0.count && okCount <= in1.count && okCount <= expVals.count && llOut.count <= 2_000_000 && llCur.count >= 1 } {
        SemToLlvm.putStr(&llOut, &llCur, b"define i32 @main() {\nentry:\n")
        for idx in 0..okCount {
            let sd: u64 = startSeed +% (idx as u64)
            SemToLlvm.putStr(&llOut, &llCur, b"  %r")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b" = call i64 @fuzz_")
            SemToLlvm.putU32(&llOut, &llCur, sd as u32)
            SemToLlvm.putStr(&llOut, &llCur, b"(i64 ")
            var ib = Span<u8>(stack: 32)
            var iw = CheckedByteWriter()
            let _i0: bool = iw.putI64(&ib, in0[idx] as i64)
            SemToLlvm.putStr(&llOut, &llCur, ib[0..iw.len])
            SemToLlvm.putStr(&llOut, &llCur, b", i64 ")
            iw = CheckedByteWriter()
            let _i1: bool = iw.putI64(&ib, in1[idx] as i64)
            SemToLlvm.putStr(&llOut, &llCur, ib[0..iw.len])
            SemToLlvm.putStr(&llOut, &llCur, b")\n  %ok")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b" = icmp eq i64 %r")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b", ")
            iw = CheckedByteWriter()
            let _ie: bool = iw.putI64(&ib, expVals[idx] as i64)
            SemToLlvm.putStr(&llOut, &llCur, ib[0..iw.len])
            SemToLlvm.putStr(&llOut, &llCur, b"\n  br i1 %ok")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b", label %N")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b", label %F")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b"\nF")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b":\n  ret i32 ")
            SemToLlvm.putU32(&llOut, &llCur, ((idx % 120) +% 1) as u32)
            SemToLlvm.putStr(&llOut, &llCur, b"\nN")
            SemToLlvm.putU32(&llOut, &llCur, idx as u32)
            SemToLlvm.putStr(&llOut, &llCur, b":\n")
        }
        SemToLlvm.putStr(&llOut, &llCur, b"  ret i32 0\n}\n")
    }

    private static fun appendWasmSeedEntry(
        sd: u64, p0: u64, p1: u64, want: u64,
        _ wasmBytes: Span<u8>, wasmLen: usize,
        jsOut: inout Span<u8>, jsCur: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires wasmLen <= wasmBytes.count && jsOut.count <= 2_000_000 && jsCur.count >= 1 } {
        let hex: Span<u8> = b"0123456789abcdef"
        SemC11Emit.putStr(&jsOut, &jsCur, b"  await check(")
        SemC11Emit.putU32(&jsOut, &jsCur, sd as u32)
        SemC11Emit.putStr(&jsOut, &jsCur, b", \"")
        for i in 0..wasmLen {
            let b: u8 = wasmBytes[i]
            SemC11Emit.putWord(&jsOut, &jsCur, hex[(b >> 4) as usize] as u64, len: 1)
            SemC11Emit.putWord(&jsOut, &jsCur, hex[(b & 15) as usize] as u64, len: 1)
        }
        SemC11Emit.putStr(&jsOut, &jsCur, b"\", ")
        var nb = Span<u8>(stack: 32)
        var nw = CheckedByteWriter()
        let _n0: bool = nw.putI64(&nb, p0 as i64)
        SemC11Emit.putStr(&jsOut, &jsCur, nb[0..nw.len])
        SemC11Emit.putStr(&jsOut, &jsCur, b"n, ")
        nw = CheckedByteWriter()
        let _n1: bool = nw.putI64(&nb, p1 as i64)
        SemC11Emit.putStr(&jsOut, &jsCur, nb[0..nw.len])
        SemC11Emit.putStr(&jsOut, &jsCur, b"n, ")
        nw = CheckedByteWriter()
        let _nw: bool = nw.putI64(&nb, want as i64)
        SemC11Emit.putStr(&jsOut, &jsCur, nb[0..nw.len])
        SemC11Emit.putStr(&jsOut, &jsCur, b"n);\n")
    }

    /// Generates, verifies, `AegraphOpt`-optimizes + re-verifies, checks `SemIrEval(unopt) == SemIrEval(opt)`,
    /// and emits batched C11 (`SemC11Emit`), LLVM IR (`SemToLlvm`), and Node.js Wasm32 (`SemTpdeEmit.emitWasm32`) harnesses!
    /// Returns number of verified seeds (`seedCount` on full success, `< seedCount` on first failing seed).
    pub static fun buildFourWayPrograms(
        startSeed: u64, seedCount: usize,
        cOut: inout Span<u8>, cCur: inout Span<u32>,
        llOut: inout Span<u8>, llCur: inout Span<u32>,
        jsOut: inout Span<u8>, jsCur: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires seedCount >= 1 && seedCount <= 256 && cOut.count <= 2_000_000 && llOut.count <= 2_000_000 && jsOut.count <= 2_000_000 && cCur.count >= 1 && llCur.count >= 1 && jsCur.count >= 1 } {
        cCur[0] = 0
        llCur[0] = 0
        jsCur[0] = 0
        SemC11Emit.emitPrelude(&cOut, &cCur)
        SemToLlvm.emitPrelude(&llOut, &llCur)
        SemC11Emit.putStr(&jsOut, &jsCur, b"async function check(seed, hex, p0, p1, want) {\n  const {instance} = await WebAssembly.instantiate(Buffer.from(hex, 'hex'), {});\n  const got = instance.exports.f(p0, p1);\n  if (got !== want) { console.error('WASM DIVERGENCE seed=' + seed + ' got=' + got + ' want=' + want); process.exit(1); }\n}\n(async () => {\n")

        var w = Span<u64>(stack: 256)
        var b = Span<u64>(stack: 16)
        var ea = Span<u32>(stack: 64)
        var counts = Span<u32>(stack: 3)
        var diag = Span<u32>(stack: 2)
        var emptyProv = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)
        var wasmBuf = Span<u8>(stack: 4096)
        var expVals = Span<u64>(stack: 256)
        var in0 = Span<u64>(stack: 256)
        var in1 = Span<u64>(stack: 256)
        var nameBuf = Span<u8>(stack: 32)
        var okCount: usize = 0

        for idx in 0..seedCount {
            let sd: u64 = startSeed +% (idx as u64)
            let ty: u32 = SemIrFuzz.generateFn(seed: sd, &w, &b, &ea, &counts)
            if SemIrVerifier.verifyFunction(w, nInst: counts[0] as usize, b, blockCount: counts[1] as usize, ea, emptyProv[0..0], &diag) != SemIrVerifier.diagOk { return okCount }
            var inRng = SplitMix64(seed: sd ^ 0xBB67_AE85_84CA_A73B)
            let p0: u64 = inRng.next()
            let p1: u64 = inRng.next()
            let params: Span<u64> = [p0, p1]
            let wantUnopt: u64 = SemIrEval.evalFn(w, b, ea, counts, params, maxSteps: 2000, &st)
            if st[0] != SemIrEval.statusOk { return okCount }

            // Optimize with AegraphOpt, re-verify with SemIrVerifier, and assert SemIrEval(unopt) == SemIrEval(opt)!
            let _rw: usize = AegraphOpt.optimizeFunction(&w, nInst: counts[0] as usize, b, blockCount: counts[1] as usize, &ea, isConstantTimeFn: false)
            if SemIrVerifier.verifyFunction(w, nInst: counts[0] as usize, b, blockCount: counts[1] as usize, ea, emptyProv[0..0], &diag) != SemIrVerifier.diagOk { return okCount }
            let wantOpt: u64 = SemIrEval.evalFn(w, b, ea, counts, params, maxSteps: 2000, &st)
            if st[0] != SemIrEval.statusOk || wantOpt != wantUnopt { return okCount }

            in0[idx] = p0
            in1[idx] = p1
            expVals[idx] = wantOpt

            var nw = CheckedByteWriter()
            let _n0: bool = nw.putSlice(&nameBuf, b"fuzz_")
            let _n1: bool = nw.putU64(&nameBuf, sd)
            let pTypes: Span<u32> = [ty, ty]
            SemC11Emit.emitFnHeader(nameBuf[0..nw.len], retTypeID: ty, pTypes, paramCount: 2, &cOut, &cCur)
            let _ck: usize = SemC11Emit.emitCfgBody(w, b, ea, counts, &cOut, &cCur)

            SemToLlvm.emitFnHeader(nameBuf[0..nw.len], retTypeID: ty, pTypes, paramCount: 2, &llOut, &llCur)
            let _lp: usize = SemToLlvm.emitCfgBody(w, b, ea, counts, isConstantTime: false, &llOut, &llCur)

            let meta: Span<u32> = [ty, 2, counts[0], counts[1], counts[2]]
            let wLen: usize = SemTpdeEmit.emitWasm32(b"f", w, b, ea, meta, &wasmBuf)
            if wLen == 0 { return okCount }
            SemIrFuzz.appendWasmSeedEntry(sd: sd, p0: p0, p1: p1, want: wantOpt, wasmBuf, wasmLen: wLen, &jsOut, &jsCur)
            okCount +%= 1
        }

        SemIrFuzz.appendC11Harness(startSeed: startSeed, okCount: okCount, in0, in1, expVals, &cOut, &cCur)
        SemIrFuzz.appendLlvmHarness(startSeed: startSeed, okCount: okCount, in0, in1, expVals, &llOut, &llCur)
        SemC11Emit.putStr(&jsOut, &jsCur, b"})().catch(e => { console.error(e); process.exit(1); });\n")
        okCount
    }

    private static fun runBin(_ exe: Str) throws -> bool
    spec { effects io.process } {
        var cmd = Command(exe)
        let res: ProcessOutput = try cmd.run()
        let ok: bool = res.succeeded && res.exitCode == 0
        res.release()
        cmd.release()
        ok
    }

    private static fun compileAndRunC11(_ cPath: Str, _ cBin: Str) throws -> bool
    spec { effects io.process } {
        var cc = Command("cc")
        cc.arg("-std=c11")
        cc.arg("-O2")
        cc.arg("-Wpedantic")
        cc.arg("-Wall")
        cc.arg("-Wextra")
        cc.arg("-Werror")
        cc.arg(cPath)
        cc.arg("-o")
        cc.arg(cBin)
        let res: ProcessOutput = try cc.run()
        let ok: bool = res.succeeded && res.exitCode == 0
        res.release()
        cc.release()
        ok && (try SemIrFuzz.runBin(cBin))
    }

    private static fun compileAndRunLlvm(_ llPath: Str, _ llBin: Str) throws -> bool
    spec { effects io.process } {
        var cl = Command("clang")
        cl.arg("-O2")
        cl.arg("-Wno-override-module")
        cl.arg(llPath)
        cl.arg("-o")
        cl.arg(llBin)
        let res: ProcessOutput = try cl.run()
        let ok: bool = res.succeeded && res.exitCode == 0
        res.release()
        cl.release()
        ok && (try SemIrFuzz.runBin(llBin))
    }

    private static fun runNodeJs(_ jsPath: Str) throws -> bool
    spec { effects io.process } {
        var nd = Command("node")
        nd.arg(jsPath)
        let res: ProcessOutput = try nd.run()
        let ok: bool = res.succeeded && res.exitCode == 0
        res.release()
        nd.release()
        ok
    }

    /// Executes full 4-way (`SemIrEval` == `AegraphOpt` == `SemC11Emit` == `SemToLlvm` == `SemTpdeEmit` Wasm32) differential check!
    pub static fun runFourWay(startSeed: u64, seedCount: usize, prefix: Str) throws -> bool
    spec { effects io.fs, io.process } {
        var cOut = Span<u8>.allocate(count: 1_500_000)
        var llOut = Span<u8>.allocate(count: 1_500_000)
        var jsOut = Span<u8>.allocate(count: 1_500_000)
        defer { cOut.deallocate() }
        defer { llOut.deallocate() }
        defer { jsOut.deallocate() }
        var cCur = Span<u32>(stack: 1)
        var llCur = Span<u32>(stack: 1)
        var jsCur = Span<u32>(stack: 1)
        let built: usize = SemIrFuzz.buildFourWayPrograms(startSeed: startSeed, seedCount: seedCount, &cOut, &cCur, &llOut, &llCur, &jsOut, &jsCur)
        if built != seedCount || cCur[0] == 0 || llCur[0] == 0 || jsCur[0] == 0 { return false }

        let _p: Str = prefix
        let cPath: Str = "/tmp/al_semir_4w.c"
        let cBin: Str = "/tmp/al_semir_4w_cbin"
        let llPath: Str = "/tmp/al_semir_4w.ll"
        let llBin: Str = "/tmp/al_semir_4w_llbin"
        let jsPath: Str = "/tmp/al_semir_4w.js"
        let _r0: bool = MappedWeightFile.removeFile(cPath)
        let _r1: bool = MappedWeightFile.removeFile(cBin)
        let _r2: bool = MappedWeightFile.removeFile(llPath)
        let _r3: bool = MappedWeightFile.removeFile(llBin)
        let _r4: bool = MappedWeightFile.removeFile(jsPath)
        if !MappedWeightFile.writeRawFile(cPath, cOut[0..(cCur[0] as usize)]) { return false }
        if !MappedWeightFile.writeRawFile(llPath, llOut[0..(llCur[0] as usize)]) { return false }
        if !MappedWeightFile.writeRawFile(jsPath, jsOut[0..(jsCur[0] as usize)]) { return false }

        let okC: bool = try SemIrFuzz.compileAndRunC11(cPath, cBin)
        let okLl: bool = okC && (try SemIrFuzz.compileAndRunLlvm(llPath, llBin))
        let okW: bool = okLl && (try SemIrFuzz.runNodeJs(jsPath))

        let _d0: bool = MappedWeightFile.removeFile(cPath)
        let _d1: bool = MappedWeightFile.removeFile(cBin)
        let _d2: bool = MappedWeightFile.removeFile(llPath)
        let _d3: bool = MappedWeightFile.removeFile(llBin)
        let _d4: bool = MappedWeightFile.removeFile(jsPath)
        okW
    }

    private static fun parseU64(_ s: Str) -> u64
    spec { effects unsafe, no_alloc, no_recursion } {
        var v: u64 = 0
        var i: usize = 0
        while i < 20 limit 20 {
            let b: u8 = unsafe { *((s as *u8) + i) }
            if b < '0' || b > '9' { break }
            v = v *% 10 +% ((b -% '0') as u64)
            i += 1
        }
        v
    }

    /// Standalone CLI entrypoint: `al_semir_fuzz [totalSeeds] [startSeed]` (chunks in batches of `<= 100` seeds).
    pub static fun runCli(argc: i32, _ argv: Str) -> i32
    spec { effects io.fs, io.process, io.stdio, unsafe } {
        var totalSeeds: usize = 100
        var startSeed: u64 = 0
        if argc >= 2 {
            let parsed: u64 = SemIrFuzz.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, 1) })
            if parsed >= 1 && parsed <= 10_000 { totalSeeds = parsed as usize }
        }
        if argc >= 3 { startSeed = SemIrFuzz.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }) }
        var done: usize = 0
        while done < totalSeeds limit 200 {
            let rem: usize = totalSeeds -% done
            let take: usize = rem > 100 ? 100 : rem
            var ok = false
            do {
                ok = try SemIrFuzz.runFourWay(startSeed: startSeed +% (done as u64), seedCount: take, prefix: "/tmp/al_semir_4w")
            } catch _ { ok = false }
            if !ok {
                let _e: bool = FDStream.writeAll(fd: StandardFD.stderr, b"al-semir-fuzz: 4-way DIVERGENCE detected!\n")
                return 1
            }
            done +%= take
        }
        var msg = Span<u8>(stack: 160)
        var mw = CheckedByteWriter()
        let _m0: bool = mw.putSlice(&msg, b"al-semir-fuzz 4-way + AegraphOpt: ")
        let _m1: bool = mw.putU64(&msg, totalSeeds as u64)
        let _m2: bool = mw.putSlice(&msg, b"/")
        let _m3: bool = mw.putU64(&msg, totalSeeds as u64)
        let _m4: bool = mw.putSlice(&msg, b" seeds PASS (SemIrEval == AegraphOpt == SemC11Emit == SemToLlvm == SemTpdeEmit/Wasm32)!\n")
        let _w2: bool = FDStream.writeAll(fd: StandardFD.stdout, msg[0..mw.len])
        0
    }
}

/// Standalone CLI entrypoint for `tools/al_semir_fuzz.al`.
pub fun main(_ argc: i32, _ argv: Str) -> i32
spec { effects io.fs, io.process, io.stdio, unsafe } {
    SemIrFuzz.runCli(argc: argc, argv)
}

test "SemIrFuzz generates verified CFGs and proves AegraphOpt preserves SemIrEval across 8 seeds" {
    var cOut = Span<u8>.allocate(count: 65_536)
    var llOut = Span<u8>.allocate(count: 65_536)
    var jsOut = Span<u8>.allocate(count: 65_536)
    defer { cOut.deallocate() }
    defer { llOut.deallocate() }
    defer { jsOut.deallocate() }
    var cCur = Span<u32>(stack: 1)
    var llCur = Span<u32>(stack: 1)
    var jsCur = Span<u32>(stack: 1)
    let built: usize = SemIrFuzz.buildFourWayPrograms(startSeed: 0, seedCount: 8, &cOut, &cCur, &llOut, &llCur, &jsOut, &jsCur)
    expect(built == 8 && cCur[0] > 1000 && llCur[0] > 1000 && jsCur[0] > 500)
}
