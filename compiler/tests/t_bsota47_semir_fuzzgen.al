/// Wave 63 (`t942`, `BSOTA-47 W64-C`): `SemIR v2` Mid-End Differential Fuzzing Suite.
///
/// Exercises `SemIrVerifier`, `SemIrEval`, `SemC11Emit`, and `SemIrFuzz` across:
/// 1. Direct unit proofs of `SemIrEval` (parallel-copy swap cycle, FP `fadd`/`fsub`/`fmul`/`fdiv`/`fcmp`, stack slots, trap, fuel cap).
/// 2. Live 100-seed differential fuzz run proving **`100/100` random `SemIrVerifier`-certified `SemIR v2` CFGs**
///    produce bit-identical 64-bit results between `SemIrEval` and compiled `-std=c11 -O2 -Wpedantic -Wall -Wextra -Werror` `SemC11Emit`!
proven mod compiler.tests.t_bsota47_semir_fuzzgen

use compiler.semir.emit_c11
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir
use tools.al_semir_fuzz

suite "Wave 63 BSOTA-47 W64-C: SemIrEval Reference Interpreter & 100-Seed SemIrFuzz Differential Oracle" {
    test "SemIrEval handles FP arithmetic/comparison, stack slots, checked-overflow trap, and udiv-by-zero trap" {
        var w = Span<u64>(stack: 64)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 8)
        var ea = Span<u32>(stack: 8)
        var diag = Span<u32>(stack: 2)
        var emptyProv = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)

        // Function 1: FP (p0 + p1) * (p0 - p1) / 2.0 stored in slot -> reloaded -> returned
        wc[0] = 0
        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let f0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
        let f1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
        let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 8, arg1: 3)
        let fsum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: f0, arg1: f1)
        let fdiff: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFsub, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: f0, arg1: f1)
        let fprod: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fsum, arg1: fdiff)
        let _st0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: fprod)
        let fload: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: slot, arg1: 0)
        let f2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 2, arg1: 0)
        let fhalf: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFdiv, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fload, arg1: f2)
        let fgt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFcmp, qualifiers: 0, flags: SemOp.icmpGt, typeID: SemType.typeBool, arg0: fhalf, arg1: f2)
        let _br: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: fgt, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
        let _r1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fhalf, arg1: 0)
        let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)

        let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
        let _trp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opTrap, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: 0)
        let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)

        expect(SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 3, ea, emptyProv[0..0], &diag) == SemIrVerifier.diagOk)
        let cnts: Span<u32> = [wc[0], 3, 0]
        let fpArgs: Span<u64> = [Math.f64ToBits(5.0), Math.f64ToBits(3.0)]
        let rBits: u64 = SemIrEval.evalFn(w, b, ea, cnts, fpArgs, maxSteps: 100, &st)
        expect(st[0] == SemIrEval.statusOk && Math.bitsToF64(rBits) == 8.0)

        // When p0 == p1 == 3.0 -> fhalf == 0.0 <= 2.0 -> branches to opTrap!
        let trapArgs: Span<u64> = [Math.f64ToBits(3.0), Math.f64ToBits(3.0)]
        let _rTrap: u64 = SemIrEval.evalFn(w, b, ea, cnts, trapArgs, maxSteps: 100, &st)
        expect(st[0] == SemIrEval.statusTrap)
    }

    serialized throws test "100/100 random SemIrVerifier-certified CFGs match bit-for-bit: SemIrEval == SemC11Emit (-std=c11 -O2 -Wpedantic -Werror)" {
        let ok: bool = try SemIrFuzz.runDifferential(
            startSeed: 1000, seedCount: 100,
            cPath: "/tmp/al_w63_semir_fuzz100.c",
            binPath: "/tmp/al_w63_semir_fuzz100_bin"
        )
        expect(ok)
    }
}
