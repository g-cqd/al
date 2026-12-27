/// Wave 63 (`t942`) + Wave 64 (`t947`, `BSOTA-47 W64-D`): 4-Way `SemIR v2` Mid-End Differential Fuzzing Suite.
///
/// Exercises `SemIrVerifier`, `AegraphOpt`, `SemIrEval`, `SemC11Emit`, `SemToLlvm`, `SemTpdeEmit` (Wasm32), and `SemIrFuzz`:
/// 1. Direct unit proofs of `SemIrEval` (FP `fadd`/`fsub`/`fmul`/`fdiv`/`fcmp`, stack slots, trap).
/// 2. Live 100-seed 4-way + `AegraphOpt` differential run proving **`100/100` random `SemIrVerifier`-certified `SemIR v2` CFGs**
///    produce bit-identical 64-bit results across `SemIrEval(unopt) == SemIrEval(AegraphOpt) == SemC11Emit == SemToLlvm == SemTpdeEmit(Wasm32)`!
proven mod compiler.tests.t_bsota47_semir_fuzzgen

use compiler.semir.aegraph_opt
use compiler.semir.emit_c11
use compiler.semir.emit_llvm
use compiler.semir.emit_tpde
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir
use tools.al_semir_fuzz

suite "Wave 64 BSOTA-47 W64-D: SemIrEval + AegraphOpt + 4-Way (C11/LLVM/Wasm32) SemIrFuzz Oracle" {
    test "SemIrEval handles FP arithmetic/comparison, stack slots, and opTrap accurately" {
        var w = Span<u64>(stack: 64)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 8)
        var ea = Span<u32>(stack: 8)
        var diag = Span<u32>(stack: 2)
        var emptyProv = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)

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

        let trapArgs: Span<u64> = [Math.f64ToBits(3.0), Math.f64ToBits(3.0)]
        let _rTrap: u64 = SemIrEval.evalFn(w, b, ea, cnts, trapArgs, maxSteps: 100, &st)
        expect(st[0] == SemIrEval.statusTrap)
    }

    serialized throws test "100/100 random SemIrVerifier CFGs: SemIrEval(unopt) == SemIrEval(AegraphOpt) == SemC11Emit == SemToLlvm == SemTpdeEmit(Wasm32)" {
        let ok: bool = try SemIrFuzz.runFourWay(startSeed: 1000, seedCount: 100, prefix: "/tmp/al_w64_semir_4w")
        expect(ok)
    }
}
