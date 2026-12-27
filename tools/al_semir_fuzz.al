/// Cranelift `fuzzgen`-style `SemIR v2` Mid-End Differential Fuzzer (`proven mod`, `t942`).
///
/// Deterministically generates valid, `SemIrVerifier`-certified `SemIR v2` block-parameter CFGs exercising:
/// 1. Multi-block diamonds (`opCondBr` + merge `opBlockParam`),
/// 2. Counted loops with 3 block-parameter accumulators (`(a, b, i)`),
/// 3. Direct parallel-copy swap cycles `(a, b) = (b, a)` (detecting lost-copy miscompilations!),
/// 4. Explicit stack slots (`opSlotAlloc`/`opSlotStore`/`opSlotLoad`),
/// 5. Wrapping arithmetic (`+%`/`-%`/`*%`), bitwise ops (`&`/`|`/`^`), masked shifts (`<<`/`>>`), signed & unsigned `opIcmp`.
///
/// For every seed, verifies structural/dominance/typing soundness via `SemIrVerifier`, computes the ground-truth
/// 64-bit output via `SemIrEval`, emits strict ISO C11 (`-std=c11 -O2 -Wpedantic -Wall -Wextra -Werror`) via
/// `SemC11Emit`, compiles & executes natively, and asserts bit-exact 64-bit parity (`SemIrEval == SemC11Emit`)!
proven mod tools.al_semir_fuzz

use al.std.core.byte_writer
use al.std.io.mmap
use al.std.io.stdio
use al.std.math.random
use al.std.process.command
use al.std.process.types
use compiler.semir.emit_c11
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir

/// Seeded `SemIR v2` CFG generator & `SemIrEval` vs `SemC11Emit` differential runner.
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
    spec { effects no_alloc, no_recursion } {
        ((r % 6) +% 1) as u16
    }

    private static fun emitLoopBlocks(
        _ rng: inout SplitMix64, ty: u32, _ ids: Span<u32>,
        w: inout Span<u64>, wc: inout Span<u32>, b: inout Span<u64>,
        ea: inout Span<u32>, ec: inout Span<u32>, ov: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires ids.count >= 3 && w.count >= 256 && b.count >= 16 && ea.count >= 64 && wc.count >= 1 && ec.count >= 1 && ov.count >= 1 } {
        let c1: u32 = ids[0]
        let cTrips: u32 = ids[1]
        let slot: u32 = ids[2]
        // B3 (loop header): block params (va, vb, vi); if vi < cTrips goto B4 else B5
        let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
        let va: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 3)
        let vb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 3)
        let vi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 2, arg1: 3)
        let lCmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: vi, arg1: cTrips)
        let _br3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lCmp, arg1: SemInstBuf.packCondTargets(thenBlk: 4, elseBlk: 5))
        let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)

        // B4 (loop body): random ops + swap-cycle `(va, vb) = (vb, va)` on 50% of seeds, else `(vb, mixed)`!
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

        // B5 (exit): fold va, vb, and final slot value into single return value
        let _b5: bool = SemInstBuf.beginBlock(&b, blockID: 5, wc)
        let endSl: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: ty, arg0: slot, arg1: 0)
        let f1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: ty, arg0: va, arg1: vb)
        let f2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: ty, arg0: f1, arg1: endSl)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: ty, arg0: f2, arg1: 0)
        let _e5: bool = SemInstBuf.endBlock(&b, blockID: 5, wc)
    }

    /// Generates one random verified `SemIR v2` CFG for `seed` into `(w, b, ea, countsOut)` (param types: `[ty, ty]`, ret: `ty`).
    /// Returns the chosen scalar type (`SemType.typeI64` or `SemType.typeU64`).
    pub static fun generateFn(
        seed: u64, w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, countsOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires w.count >= 256 && b.count >= 16 && ea.count >= 64 && countsOut.count >= 3
    } {
        var rng = SplitMix64(seed: seed ^ 0x6A09_E667_F3BC_C908)
        let ty: u32 = (rng.next() & 1) == 0 ? SemType.typeI64 : SemType.typeU64
        var wc = Span<u32>(stack: 1)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        wc[0] = 0
        ec[0] = 0
        ov[0] = 0

        // B0: params p0, p1 + constants + stack slot + initial op + branch to diamond cond
        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 0)
        let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 0)
        let c0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: 0, arg1: 0)
        let c1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: 1, arg1: 0)
        let cTrips: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: ((rng.next() % 7) +% 2) as u32, arg1: 0)
        let cSalt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: ty, arg0: ((rng.next() & 0xFFFF) | 1) as u32, arg1: 0)
        let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 8, arg1: 3)
        let seedMix: u32 = SemInstBuf.append(&w, &wc, op: SemIrFuzz.pickIntOp(rng.next()), qualifiers: 0, flags: 0, typeID: ty, arg0: p0, arg1: cSalt)
        let _st0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: seedMix)
        let dCmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemIrFuzz.pickCmpPred(rng.next()), typeID: SemType.typeBool, arg0: p0, arg1: p1)
        let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: dCmp, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        // B1 (then arm) & B2 (else arm) -> B3(a, b, 0)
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

    /// Generates, verifies (`SemIrVerifier`), evaluates (`SemIrEval`), and emits `seedCount` functions + a strict
    /// ISO C11 differential `main()` harness into `cOut`, returning the number of verified seeds (`seedCount` on success).
    pub static fun buildDiffProgram(
        startSeed: u64, seedCount: usize, cOut: inout Span<u8>, curOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seedCount >= 1 && seedCount <= 512 && cOut.count <= 2_000_000 && curOut.count >= 1
    } {
        curOut[0] = 0
        SemC11Emit.emitPrelude(&cOut, &curOut)
        var w = Span<u64>(stack: 256)
        var b = Span<u64>(stack: 16)
        var ea = Span<u32>(stack: 64)
        var counts = Span<u32>(stack: 3)
        var diag = Span<u32>(stack: 2)
        var emptyProv = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)
        var expVals = Span<u64>(stack: 512)
        var in0 = Span<u64>(stack: 512)
        var in1 = Span<u64>(stack: 512)
        var tys = Span<u32>(stack: 512)
        var nameBuf = Span<u8>(stack: 32)
        var okCount: usize = 0

        for idx in 0..seedCount {
            let sd: u64 = startSeed +% (idx as u64)
            let ty: u32 = SemIrFuzz.generateFn(seed: sd, &w, &b, &ea, &counts)
            if SemIrVerifier.verifyFunction(w, nInst: counts[0] as usize, b, blockCount: counts[1] as usize, ea, emptyProv[0..0], &diag) != SemIrVerifier.diagOk {
                return okCount
            }
            var inRng = SplitMix64(seed: sd ^ 0xBB67_AE85_84CA_A73B)
            let p0: u64 = inRng.next()
            let p1: u64 = inRng.next()
            let params: Span<u64> = [p0, p1]
            let want: u64 = SemIrEval.evalFn(w, b, ea, counts, params, maxSteps: 2000, &st)
            if st[0] != SemIrEval.statusOk { return okCount }
            in0[idx] = p0
            in1[idx] = p1
            expVals[idx] = want
            tys[idx] = ty

            var nw = CheckedByteWriter()
            let _n0: bool = nw.putSlice(&nameBuf, b"fuzz_")
            let _n1: bool = nw.putU64(&nameBuf, sd)
            let pTypes: Span<u32> = [ty, ty]
            SemC11Emit.emitFnHeader(nameBuf[0..nw.len], retTypeID: ty, pTypes, paramCount: 2, &cOut, &curOut)
            let _ck: usize = SemC11Emit.emitCfgBody(w, b, ea, counts, &cOut, &curOut)
            okCount +%= 1
        }

        SemC11Emit.putStr(&cOut, &curOut, b"int main(void) {\n")
        for idx in 0..okCount {
            let sd: u64 = startSeed +% (idx as u64)
            let isSig: bool = tys[idx] == SemType.typeI64
            SemC11Emit.putStr(&cOut, &curOut, b"  if ((uint64_t)fuzz_")
            SemC11Emit.putU32(&cOut, &curOut, sd as u32)
            SemC11Emit.putStr(&cOut, &curOut, isSig ? b"((int64_t)" : b"(")
            SemIrFuzz.putHexU64(&cOut, &curOut, in0[idx])
            SemC11Emit.putStr(&cOut, &curOut, isSig ? b", (int64_t)" : b", ")
            SemIrFuzz.putHexU64(&cOut, &curOut, in1[idx])
            SemC11Emit.putStr(&cOut, &curOut, b") != ")
            SemIrFuzz.putHexU64(&cOut, &curOut, expVals[idx])
            SemC11Emit.putStr(&cOut, &curOut, b") return ")
            SemC11Emit.putU32(&cOut, &curOut, ((idx % 120) +% 1) as u32)
            SemC11Emit.putStr(&cOut, &curOut, b";\n")
        }
        SemC11Emit.putStr(&cOut, &curOut, b"  return 0;\n}\n")
        okCount
    }

    /// Compiles and executes `seedCount` verified differential `SemIR v2` functions via `cc -std=c11 -O2 -Wpedantic -Wall -Wextra -Werror`.
    pub static fun runDifferential(startSeed: u64, seedCount: usize, cPath: Str, binPath: Str) throws -> bool
    spec { effects io.fs, io.process } {
        var cOut = Span<u8>.allocate(count: 1_500_000)
        defer { cOut.deallocate() }
        var cur = Span<u32>(stack: 1)
        let built: usize = SemIrFuzz.buildDiffProgram(startSeed: startSeed, seedCount: seedCount, &cOut, &cur)
        if built != seedCount || cur[0] == 0 { return false }
        let _rm0: bool = MappedWeightFile.removeFile(cPath)
        let _rm1: bool = MappedWeightFile.removeFile(binPath)
        if !MappedWeightFile.writeRawFile(cPath, cOut[0..(cur[0] as usize)]) { return false }

        var cc = Command("cc")
        cc.arg("-std=c11")
        cc.arg("-O2")
        cc.arg("-Wpedantic")
        cc.arg("-Wall")
        cc.arg("-Wextra")
        cc.arg("-Werror")
        cc.arg(cPath)
        cc.arg("-o")
        cc.arg(binPath)
        let ccOut: ProcessOutput = try cc.run()
        let ccOk: bool = ccOut.succeeded
        ccOut.release()
        cc.release()
        if !ccOk { return false }

        var runBin = Command(binPath)
        let runOut: ProcessOutput = try runBin.run()
        let ok: bool = runOut.succeeded && runOut.exitCode == 0
        runOut.release()
        runBin.release()
        let _rm2: bool = MappedWeightFile.removeFile(cPath)
        let _rm3: bool = MappedWeightFile.removeFile(binPath)
        ok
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

    /// Standalone CLI entrypoint: `al_semir_fuzz [seedCount]` (default `250`).
    pub static fun runCli(argc: i32, _ argv: Str) -> i32
    spec { effects io.fs, io.process, io.stdio, unsafe } {
        var seeds: usize = 250
        if argc >= 2 {
            let parsed: u64 = SemIrFuzz.parseU64(unsafe { UnsafeRawBuffer.argvAt(argv, 1) })
            if parsed >= 1 && parsed <= 512 { seeds = parsed as usize }
        }
        var passed = false
        do {
            passed = try SemIrFuzz.runDifferential(startSeed: 0, seedCount: seeds, cPath: "/tmp/al_semir_fuzz_cli.c", binPath: "/tmp/al_semir_fuzz_cli_bin")
        } catch _ {
            passed = false
        }
        if !passed {
            let _w: bool = FDStream.writeAll(fd: StandardFD.stderr, b"al-semir-fuzz: DIVERGENCE or C11 compile failure!\n")
            return 1
        }
        var msg = Span<u8>(stack: 128)
        var mw = CheckedByteWriter()
        let _m0: bool = mw.putSlice(&msg, b"al-semir-fuzz: ")
        let _m1: bool = mw.putU64(&msg, seeds as u64)
        let _m2: bool = mw.putSlice(&msg, b"/")
        let _m3: bool = mw.putU64(&msg, seeds as u64)
        let _m4: bool = mw.putSlice(&msg, b" SemIrVerifier + SemIrEval == SemC11Emit (-std=c11 -O2 -Wpedantic -Werror) PASS!\n")
        let _w2: bool = FDStream.writeAll(fd: StandardFD.stdout, msg[0..mw.len])
        0
    }
}

/// Standalone CLI entrypoint for `tools/al_semir_fuzz.al`.
pub fun main(_ argc: i32, _ argv: Str) -> i32
spec { effects io.fs, io.process, io.stdio, unsafe } {
    SemIrFuzz.runCli(argc: argc, argv)
}

test "SemIrFuzz generates SemIrVerifier-certified CFGs and evaluates them cleanly on SemIrEval" {
    var cOut = Span<u8>.allocate(count: 65_536)
    defer { cOut.deallocate() }
    var cur = Span<u32>(stack: 1)
    let built: usize = SemIrFuzz.buildDiffProgram(startSeed: 0, seedCount: 8, &cOut, &cur)
    expect(built == 8 && cur[0] > 1000)
}
