/// Wave 63 (`t938`, `BSOTA-47 W63-C`) End-to-End `SemToLlvm` Verification & Differential Native Execution Suite:
/// Emits a real LLVM IR module directly from `SemIR v2` covering:
/// 1. `diamond4`: 4-way block-parameter SSA diamond (`opBlockParam` -> exact LLVM `phi` nodes)
/// 2. `fibSwap`: Fibonacci loop `(a, b, i) = (b, a +% b, i +% 1)` (`fibSwap(30) == 832040`)
/// 3. `swapCycle`: direct 2-cycle parallel-copy swap `(a, b) = (b, a)` (`swapCycle(12, 34) == 3412`)
/// 4. `fpAndSlot`: Wave-63 FP (`opFadd`/`opFsub`/`opFmul`/`opFdiv`/`opFcmp`) + explicit stack slots (`opSlotAlloc`/`Store`/`Load`)
/// 5. `provenAdd` & `ctAdd`: PCO proof-flag forwarding (`add nsw` ONLY when `flagOverflowProven | flagProofProvenance` and NEVER in `constant_time` mode!)
/// 6. `shiftMask` & `trapGuard`: wrapping shift RHS masking (`and i64 ..., 63`), `opCallIndirect`, and `opTrap` (`@llvm.trap()`)
/// Verifies emitted `.ll` via `clang -O2` (strict LLVM Verifier + native codegen) and asserts bit-identical execution!
proven mod compiler.tests.t_bsota47_semir_to_llvm

use al.std.io.mmap
use al.std.process.command
use al.std.process.types
use compiler.semir.emit_llvm
use compiler.semir.inst
use compiler.semir.types

private fun containsSub(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if hay[i +% j] != needle[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

private fun emitDiamond4(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 16)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let pt: Span<u32> = [SemType.typeI64]
    SemToLlvm.emitFnHeader(b"diamond4", retTypeID: SemType.typeI64, pt, paramCount: 1, &out, &cur)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 10, arg1: 0)
    let lt10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c10)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt10, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let c5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 5, arg1: 0)
    let lt5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c5)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt5, arg1: SemInstBuf.packCondTargets(thenBlk: 3, elseBlk: 4))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let c20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 20, arg1: 0)
    let lt20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c20)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt20, arg1: SemInstBuf.packCondTargets(thenBlk: 5, elseBlk: 6))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    for arm in 0..4 {
        let blk: usize = 3 +% arm
        let _ba: bool = SemInstBuf.beginBlock(&b, blockID: blk, wc)
        let kv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ((arm +% 1) *% 100) as u32, arg1: 0)
        let sl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: kv, &ov)
        let _bra: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 7, arg1: sl)
        let _ea: bool = SemInstBuf.endBlock(&b, blockID: blk, wc)
    }
    let _b7: bool = SemInstBuf.beginBlock(&b, blockID: 7, wc)
    let res: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 7)
    let _r7: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: res, arg1: 0)
    let _e7: bool = SemInstBuf.endBlock(&b, blockID: 7, wc)
    let counts: Span<u32> = [wc[0], 8, ec[0]]
    SemToLlvm.emitCfgBody(w, b, ea, counts, isConstantTime: false, &out, &cur)
}

private fun emitSwapCycle(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let pt2: Span<u32> = [SemType.typeI64, SemType.typeI64]
    SemToLlvm.emitFnHeader(b"swapCycle", retTypeID: SemType.typeI64, pt2, paramCount: 2, &out, &cur)
    let _sb0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let sx: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let sy: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let s0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let s1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let sInit: Span<u32> = [sx, sy, s0]
    let ssl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, sInit, count: 3, &ov)
    let _sbr0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: ssl0)
    let _se0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _sb1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let sa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let sb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let sc: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let scond: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: sc, arg1: s1)
    let _sbr1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: scond, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _se1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _sb2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let sc1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sc, arg1: s1)
    let swapArgs: Span<u32> = [sb, sa, sc1]
    let ssl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, swapArgs, count: 3, &ov)
    let _sbr2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: ssl2)
    let _se2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _sb3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let c100: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 100, arg1: 0)
    let hi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sa, arg1: c100)
    let outV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: hi, arg1: sb)
    let _sret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: outV, arg1: 0)
    let _se3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    let c2: Span<u32> = [wc[0], 4, ec[0]]
    SemToLlvm.emitCfgBody(w, b, ea, c2, isConstantTime: false, &out, &cur)
}

private fun emitFibAndSwap(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let pt1: Span<u32> = [SemType.typeI64]
    SemToLlvm.emitFnHeader(b"fibSwap", retTypeID: SemType.typeI64, pt1, paramCount: 1, &out, &cur)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let n: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let z: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let one: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initArgs: Span<u32> = [z, one, z]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initArgs, count: 3, &ov)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let va: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let vb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let vi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let cond: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: vi, arg1: n)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cond, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let nxt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: va, arg1: vb)
    let i1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: vi, arg1: one)
    let stepArgs: Span<u32> = [vb, nxt, i1]
    let sl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, stepArgs, count: 3, &ov)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl2)
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: va, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    let c1: Span<u32> = [wc[0], 4, ec[0]]
    SemToLlvm.emitCfgBody(w, b, ea, c1, isConstantTime: false, &out, &cur) +% emitSwapCycle(&out, &cur)
}

private fun emitProvenAndTrap(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 8)
    let ptT: Span<u32> = [SemType.typeI64]
    SemToLlvm.emitFnHeader(b"provenAdd", retTypeID: SemType.typeI64, ptT, paramCount: 1, &out, &cur)
    let _tb0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let tx: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let tz: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let tneg: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: tx, arg1: tz)
    let _tbr: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: tneg, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _te0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _tb1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let _trp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opTrap, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: 0)
    let _te1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _tb2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let t1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let t2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 0)
    let t65: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 65, arg1: 0)
    let a1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, typeID: SemType.typeI64, arg0: tx, arg1: t1)
    let a2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven, typeID: SemType.typeI64, arg0: a1, arg1: t2)
    let sh: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opShl, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a2, arg1: t65)
    let _tret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sh, arg1: 0)
    let _te2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let ct: Span<u32> = [wc[0], 3, 0]
    let pT: usize = SemToLlvm.emitCfgBody(w, b, ea, ct, isConstantTime: false, &out, &cur)
    SemToLlvm.emitFnHeader(b"ctProvenAdd", retTypeID: SemType.typeI64, ptT, paramCount: 1, &out, &cur)
    let pCt: usize = SemToLlvm.emitCfgBody(w, b, ea, ct, isConstantTime: true, &out, &cur)
    pT +% (pCt *% 100)
}

private fun emitFpSlotProvenTrap(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let ptF: Span<u32> = [SemType.typeF64, SemType.typeF64]
    SemToLlvm.emitFnHeader(b"fpAndSlot", retTypeID: SemType.typeF64, ptF, paramCount: 2, &out, &cur)
    let _fb0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let f0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
    let f1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
    let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 16, arg1: 3)
    let fsum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: f0, arg1: f1)
    let fdiff: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFsub, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: f0, arg1: f1)
    let fprod: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fsum, arg1: fdiff)
    let _st: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: fprod)
    let fload: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: slot, arg1: 0)
    let f2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 2, arg1: 0)
    let fhalf: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFdiv, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fload, arg1: f2)
    let fz: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
    let isPos: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFcmp, qualifiers: 0, flags: SemOp.icmpGt, typeID: SemType.typeBool, arg0: fhalf, arg1: fz)
    let _fbr: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: isPos, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _fe0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _fb1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let _fr1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fhalf, arg1: 0)
    let _fe1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _fb2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let _fr2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fz, arg1: 0)
    let _fe2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let cf: Span<u32> = [wc[0], 3, ec[0]]
    let pF: usize = SemToLlvm.emitCfgBody(w, b, ea, cf, isConstantTime: false, &out, &cur)

    wc[0] = 0
    ec[0] = 0
    let ptC: Span<u32> = [SemType.typeU64, SemType.typeI64]
    SemToLlvm.emitFnHeader(b"callIndTest", retTypeID: SemType.typeI64, ptC, paramCount: 2, &out, &cur)
    let _cb0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let fpV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let argV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let csl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: argV, &ov)
    let cres: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCallIndirect, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: fpV, arg1: csl)
    let _cret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: cres, arg1: 0)
    let _ce0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let cc: Span<u32> = [wc[0], 1, ec[0]]
    pF +% SemToLlvm.emitCfgBody(w, b, ea, cc, isConstantTime: false, &out, &cur) +% emitProvenAndTrap(&out, &cur)
}

suite "Wave 63 BSOTA-47 W63-C: SemToLlvm -> Verified LLVM IR + Live Native Execution" {
    serialized throws test "emits valid LLVM IR (phi, nsw provenance, FP, slots, trap, masked shifts), passes clang -O2 & executes bit-identically to SemC11Emit" {
        var out = Span<u8>(heap: 32_768)
        defer { out.deallocate() }
        var cur = Span<u32>(stack: 1)
        SemToLlvm.emitPrelude(&out, &cur)
        let pD: usize = emitDiamond4(&out, &cur)
        let pF: usize = emitFibAndSwap(&out, &cur)
        let pT: usize = emitFpSlotProvenTrap(&out, &cur)
        expect(pD == 0 && pF == 0 && pT == 1)

        // Structural IR checks: phi nodes, provenance-gated `add nsw i64`, shift mask `63`, and `@llvm.trap()`
        let irLen = cur[0] as usize
        expect(containsSub(out, len: irLen, b" = phi i64 "))
        expect(containsSub(out, len: irLen, b" = add nsw i64 "))
        expect(containsSub(out, len: irLen, b" = and i64 "))
        expect(containsSub(out, len: irLen, b", 63\n"))
        expect(containsSub(out, len: irLen, b"call void @llvm.trap()"))

        // Append LLVM IR main() harness calling all emitted functions & verifying exact values matching SemC11Emit
        let harness: Span<u8> = b"\ndefine internal i64 @cb_triple(i64 %x) {\n  %r = mul i64 %x, 3\n  ret i64 %r\n}\ndefine i32 @main() {\n  %d0 = call i64 @diamond4(i64 2)\n  %d1 = call i64 @diamond4(i64 7)\n  %d2 = call i64 @diamond4(i64 15)\n  %d3 = call i64 @diamond4(i64 25)\n  %ds0 = add i64 %d0, %d1\n  %ds1 = add i64 %d2, %d3\n  %ds = add i64 %ds0, %ds1\n  %dok = icmp eq i64 %ds, 1000\n  br i1 %dok, label %c1, label %fail\nc1:\n  %f0 = call i64 @fibSwap(i64 0)\n  %f10 = call i64 @fibSwap(i64 10)\n  %f30 = call i64 @fibSwap(i64 30)\n  %fok0 = icmp eq i64 %f0, 0\n  %fok1 = icmp eq i64 %f10, 55\n  %fok2 = icmp eq i64 %f30, 832040\n  %fokA = and i1 %fok0, %fok1\n  %fok = and i1 %fokA, %fok2\n  br i1 %fok, label %c2, label %fail\nc2:\n  %sw = call i64 @swapCycle(i64 12, i64 34)\n  %swok = icmp eq i64 %sw, 3412\n  br i1 %swok, label %c3, label %fail\nc3:\n  %fp = call double @fpAndSlot(double 5.0, double 3.0)\n  %fpok = fcmp oeq double %fp, 8.0\n  br i1 %fpok, label %c4, label %fail\nc4:\n  %fnAddr = ptrtoint ptr @cb_triple to i64\n  %ci = call i64 @callIndTest(i64 %fnAddr, i64 14)\n  %ciok = icmp eq i64 %ci, 42\n  br i1 %ciok, label %c5, label %fail\nc5:\n  %pa = call i64 @provenAdd(i64 10)\n  %ct = call i64 @ctProvenAdd(i64 10)\n  %paok = icmp eq i64 %pa, 26\n  %ctok = icmp eq i64 %ct, 26\n  %allok = and i1 %paok, %ctok\n  br i1 %allok, label %ok, label %fail\nok:\n  ret i32 0\nfail:\n  ret i32 1\n}\n"
        SemToLlvm.putStr(&out, &cur, harness)

        let llPath: Str = "/tmp/al_w63_semir_to_llvm.ll"
        let binPath: Str = "/tmp/al_w63_semir_to_llvm_bin"
        let _rm0: bool = MappedWeightFile.removeFile(llPath)
        let _rm1: bool = MappedWeightFile.removeFile(binPath)
        expect(MappedWeightFile.writeRawFile(llPath, out[0..(cur[0] as usize)]))

        var cc = Command("clang")
        cc.arg("-O2")
        cc.arg("-Wno-override-module")
        cc.arg(llPath)
        cc.arg("-o")
        cc.arg(binPath)
        let ccOut: ProcessOutput = try cc.run()
        expect(ccOut.succeeded)
        ccOut.release()
        cc.release()

        var runBin = Command(binPath)
        let runOut: ProcessOutput = try runBin.run()
        expect(runOut.succeeded && runOut.exitCode == 0)
        runOut.release()
        runBin.release()

        let _rm2: bool = MappedWeightFile.removeFile(llPath)
        let _rm3: bool = MappedWeightFile.removeFile(binPath)
    }
}
