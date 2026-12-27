/// Wave 62 (`t934`, `BSOTA-47 W62-F`) End-to-End `SemIR v2` -> Strict ISO C11 Emitter Verification:
/// Emits a real C11 translation unit from `SemIR v2` covering:
/// 1. 4-way block-parameter SSA diamond (`opBlockParam` + `edgeArgs[]`)
/// 2. Fibonacci swap loop `(a, b, i) = (b, a +% b, i +% 1)` + direct 2-cycle swap `(a, b) = (b, a)` (parallel-copy proof!)
/// 3. Wave-63 FP (`opFadd`, `opFsub`, `opFmul`, `opFdiv`, `opFcmp`) + explicit stack slots (`opSlotAlloc`/`Store`/`Load`)
/// 4. Wave-63 indirect call (`opCallIndirect` via ISO C11 `memcpy` — ZERO `-Wpedantic` warnings!)
/// 5. Wave-63 `opTrap` (`__builtin_trap()`) + provenance-gated `opAddChecked` (`flagOverflowProven | flagProofProvenance`)
/// Compiles LIVE with `cc -std=c11 -O2 -Wpedantic -Wall -Wextra -Werror` and executes the native binary!
proven mod compiler.tests.t_bsota47_semir_c11_full

use al.std.io.file
use al.std.io.mmap
use al.std.process.command
use al.std.process.types
use compiler.semir.emit_c11
use compiler.semir.inst
use compiler.semir.types

private fun emitDiamond4(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 16)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let pt: Span<u32> = [SemType.typeI64]
    SemC11Emit.emitFnHeader(b"diamond4", retTypeID: SemType.typeI64, pt, paramCount: 1, &out, &cur)
    // B0: p0 < 10 ? B1 : B2
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 10, arg1: 0)
    let lt10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c10)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt10, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    // B1: p0 < 5 ? B3 : B4
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let c5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 5, arg1: 0)
    let lt5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c5)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt5, arg1: SemInstBuf.packCondTargets(thenBlk: 3, elseBlk: 4))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    // B2: p0 < 20 ? B5 : B6
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let c20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 20, arg1: 0)
    let lt20: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: c20)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt20, arg1: SemInstBuf.packCondTargets(thenBlk: 5, elseBlk: 6))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    // B3..B6 -> B7(100|200|300|400)
    for arm in 0..4 {
        let blk: usize = 3 +% arm
        let _ba: bool = SemInstBuf.beginBlock(&b, blockID: blk, wc)
        let kv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ((arm +% 1) *% 100) as u32, arg1: 0)
        let sl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: kv, &ov)
        let _bra: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 7, arg1: sl)
        let _ea: bool = SemInstBuf.endBlock(&b, blockID: blk, wc)
    }
    // B7: merge block parameter -> ret
    let _b7: bool = SemInstBuf.beginBlock(&b, blockID: 7, wc)
    let res: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 7)
    let _r7: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: res, arg1: 0)
    let _e7: bool = SemInstBuf.endBlock(&b, blockID: 7, wc)
    let counts: Span<u32> = [wc[0], 8, ec[0]]
    SemC11Emit.emitCfgBody(w, b, ea, counts, &out, &cur)
}

private fun emitFibAndSwap(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let pt1: Span<u32> = [SemType.typeI64]
    SemC11Emit.emitFnHeader(b"fibSwap", retTypeID: SemType.typeI64, pt1, paramCount: 1, &out, &cur)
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
    let ck1: usize = SemC11Emit.emitCfgBody(w, b, ea, c1, &out, &cur)

    // Direct 2-cycle parallel-copy swap `(a, b) = (b, a)` — would corrupt if sequential!
    wc[0] = 0
    ec[0] = 0
    let pt2: Span<u32> = [SemType.typeI64, SemType.typeI64]
    SemC11Emit.emitFnHeader(b"swapCycle", retTypeID: SemType.typeI64, pt2, paramCount: 2, &out, &cur)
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
    ck1 +% SemC11Emit.emitCfgBody(w, b, ea, c2, &out, &cur)
}

private fun emitFpSlotCallTrap(out: inout Span<u8>, cur: inout Span<u32>) -> usize {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    // 1. fpAndSlot(double p0, double p1) -> double
    let ptF: Span<u32> = [SemType.typeF64, SemType.typeF64]
    SemC11Emit.emitFnHeader(b"fpAndSlot", retTypeID: SemType.typeF64, ptF, paramCount: 2, &out, &cur)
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
    let ckF: usize = SemC11Emit.emitCfgBody(w, b, ea, cf, &out, &cur)

    // 2. callIndTest(uint64_t fnAddr, int64_t x) -> int64_t
    wc[0] = 0
    ec[0] = 0
    let ptC: Span<u32> = [SemType.typeU64, SemType.typeI64]
    SemC11Emit.emitFnHeader(b"callIndTest", retTypeID: SemType.typeI64, ptC, paramCount: 2, &out, &cur)
    let _cb0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let fpV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let argV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let csl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: argV, &ov)
    let cres: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCallIndirect, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: fpV, arg1: csl)
    let _cret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: cres, arg1: 0)
    let _ce0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let cc: Span<u32> = [wc[0], 1, ec[0]]
    let ckC: usize = SemC11Emit.emitCfgBody(w, b, ea, cc, &out, &cur)

    // 3. trapGuard(int64_t x) -> int64_t (`opTrap` + provenance-gated `opAddChecked`)
    wc[0] = 0
    ec[0] = 0
    let ptT: Span<u32> = [SemType.typeI64]
    SemC11Emit.emitFnHeader(b"trapGuard", retTypeID: SemType.typeI64, ptT, paramCount: 1, &out, &cur)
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
    // Proven add (0 checks) + unproven add (1 check)
    let a1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, typeID: SemType.typeI64, arg0: tx, arg1: t1)
    let a2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven, typeID: SemType.typeI64, arg0: a1, arg1: t2)
    let _tret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a2, arg1: 0)
    let _te2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let ct: Span<u32> = [wc[0], 3, ec[0]]
    ckF +% ckC +% SemC11Emit.emitCfgBody(w, b, ea, ct, &out, &cur)
}

suite "Wave 62 BSOTA-47 W62-F: SemC11Emit Full SemIR v2 -> Live ISO C11 Native Execution" {
    serialized throws test "emits strict -std=c11 -Wpedantic -Wall -Wextra -Werror C11 & executes natively" {
        var out = Span<u8>(heap: 32_768)
        defer { out.deallocate() }
        var cur = Span<u32>(stack: 1)
        SemC11Emit.emitPrelude(&out, &cur)
        let ckD: usize = emitDiamond4(&out, &cur)
        let ckF: usize = emitFibAndSwap(&out, &cur)
        let ckT: usize = emitFpSlotCallTrap(&out, &cur)
        // Only the forged-provenance add in trapGuard emits a runtime check!
        expect(ckD == 0 && ckF == 0 && ckT == 1)

        // Append C11 main() test harness exercising all 6 emitted functions
        let harness: Span<u8> = b"\nstatic int64_t cb_triple(int64_t x) { return x * 3; }\nint main(void) {\n  if (diamond4(2) != 100 || diamond4(7) != 200 || diamond4(15) != 300 || diamond4(25) != 400) return 1;\n  if (fibSwap(0) != 0 || fibSwap(1) != 1 || fibSwap(10) != 55 || fibSwap(30) != 832040) return 2;\n  if (swapCycle(12, 34) != 3412) return 3;\n  if (fpAndSlot(5.0, 3.0) != 8.0) return 4;\n  int64_t (*cb)(int64_t) = cb_triple; uint64_t addr = 0; memcpy(&addr, &cb, sizeof(cb));\n  if (callIndTest(addr, 14) != 42) return 5;\n  if (trapGuard(10) != 13) return 6;\n  return 0;\n}\n"
        SemC11Emit.putStr(&out, &cur, harness)

        let cPath: Str = "/tmp/al_w62_semir_c11.c"
        let binPath: Str = "/tmp/al_w62_semir_c11_bin"
        let _rm0: bool = MappedWeightFile.removeFile(cPath)
        let _rm1: bool = MappedWeightFile.removeFile(binPath)
        expect(MappedWeightFile.writeRawFile(cPath, out[0..(cur[0] as usize)]))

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
        expect(ccOut.succeeded)
        ccOut.release()
        cc.release()

        var runBin = Command(binPath)
        let runOut: ProcessOutput = try runBin.run()
        expect(runOut.succeeded && runOut.exitCode == 0)
        runOut.release()
        runBin.release()

        let _rm2: bool = MappedWeightFile.removeFile(cPath)
        let _rm3: bool = MappedWeightFile.removeFile(binPath)
    }
}
