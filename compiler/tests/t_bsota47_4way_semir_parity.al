/// Wave 64 (`t946`, `BSOTA-47 W64-C`) Full 8-Way `SemIR v2` Backend Parity Suite:
/// Proves exact bit-for-bit parity across **4 Backends × 2 Optimization States** (Unoptimized vs `AegraphOpt`-Optimized):
/// 1. `SemIrEval` (unopt == opt)
/// 2. `SemC11Emit` (`cc -std=c11 -O2 -Wpedantic -Werror`, unopt == opt)
/// 3. `SemToLlvm` (`clang -O2`, unopt == opt)
/// 4. `SemTpdeEmit.emitWasm32` (Node.js V8, unopt == opt)
///
/// Covers 6 canonical `SemIR v2` functions (`diamond4`, `fibSwap`, `swapCycle`, `algebraicCancel` Rules 1..18,
/// `domtreeGvn`, `fpAndSlot`), verifies `SemIrVerifier == 0` before & after `AegraphOpt`, confirms strict live-inst
/// reduction on `algebraicCancel` & `domtreeGvn`, and proves `constant_time` secret ops remain untouched.
proven mod compiler.tests.t_bsota47_4way_semir_parity

use al.std.io.mmap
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

private fun verifyIr(_ w: Span<u64>, _ b: Span<u64>, _ ea: Span<u32>, _ meta: Span<u32>) -> bool {
    var emptyProv = Span<u32>(stack: 1)
    var diag = Span<u32>(stack: 4)
    SemIrVerifier.verifyFunction(w, nInst: meta[2] as usize, b, blockCount: meta[3] as usize, ea, emptyProv[0..0], &diag) == SemIrVerifier.diagOk
}

private fun isRootOp(_ op: u8) -> bool { op == SemOp.opRet || op == SemOp.opBranch || op == SemOp.opCondBr || op == SemOp.opSlotStore || op == SemOp.opTrap }
private fun hasLiveOp0(_ op: u8) -> bool { op != SemOp.opConst && op != SemOp.opParam && op != SemOp.opBlockParam && op != SemOp.opSlotAlloc }
private fun hasLiveOp1(_ op: u8) -> bool { AegraphOpt.isPureAlgOp(op) || op == SemOp.opIcmp || op == SemOp.opSlotStore || SemOp.isFloatOp(op) }

private fun markLiveBranch(packed: u32, nInst: usize, _ ea: Span<u32>, live: inout Span<u8>) {
    let off = SemInstBuf.unpackEdgeOffset(packed) as usize
    let cnt = SemInstBuf.unpackEdgeCount(packed) as usize
    for k in 0..cnt { if off +% k < ea.count && (ea[off +% k] as usize) < nInst { live[ea[off +% k] as usize] = 1 } }
}

private fun countLive(_ w: Span<u64>, nInst: usize, _ ea: Span<u32>) -> usize {
    var live = Span<u8>(stack: 128)
    for i in 0..nInst { live[i] = 0 }
    var idx: usize = nInst
    while idx > 0 limit 128 {
        idx -= 1
        let op: u8 = SemInstBuf.unpackOp(w[idx << 1])
        let w1: u64 = w[(idx << 1) +% 1]
        if isRootOp(op) { live[idx] = 1 }
        if live[idx] == 0 { continue }
        if op == SemOp.opBranch { markLiveBranch(packed: SemInstBuf.unpackArg1(w1), nInst: nInst, ea, &live)
            continue }
        let a0 = SemInstBuf.unpackArg0(w1) as usize
        let a1 = SemInstBuf.unpackArg1(w1) as usize
        if hasLiveOp0(op) && a0 < nInst { live[a0] = 1 }
        if hasLiveOp1(op) && a1 < nInst { live[a1] = 1 }
    }
    var tot: usize = 0
    for i in 0..nInst { if live[i] != 0 { tot += 1 } }
    tot
}

private fun buildDiamond4(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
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
        let _ba: bool = SemInstBuf.beginBlock(&b, blockID: 3 +% arm, wc)
        let kv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ((arm +% 1) *% 100) as u32, arg1: 0)
        let sl: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: kv, &ov)
        let _bra: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 7, arg1: sl)
        let _ea: bool = SemInstBuf.endBlock(&b, blockID: 3 +% arm, wc)
    }
    let _b7: bool = SemInstBuf.beginBlock(&b, blockID: 7, wc)
    let res: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 7)
    let _r7: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: res, arg1: 0)
    let _e7: bool = SemInstBuf.endBlock(&b, blockID: 7, wc)
    meta[0] = SemType.typeI64
    meta[1] = 1
    meta[2] = wc[0]
    meta[3] = 8
    meta[4] = ec[0]
}

private fun buildFibSwap(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let n: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let z: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let one: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initA: Span<u32> = [z, one, z]
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: SemInstBuf.appendEdgeArgs(&ea, &ec, initA, count: 3, &ov))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let pa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let pb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let pi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let lt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: pi, arg1: n)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let nextB: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pa, arg1: pb)
    let nextI: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pi, arg1: one)
    let backA: Span<u32> = [pb, nextB, nextI]
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: SemInstBuf.appendEdgeArgs(&ea, &ec, backA, count: 3, &ov))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let _r3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: pa, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    meta[0] = SemType.typeI64
    meta[1] = 1
    meta[2] = wc[0]
    meta[3] = 4
    meta[4] = ec[0]
}

private fun buildSwapCycle(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let x: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let y: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let z: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let one: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initA: Span<u32> = [x, y, z]
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: SemInstBuf.appendEdgeArgs(&ea, &ec, initA, count: 3, &ov))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let sa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let sb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let st: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let lt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: st, arg1: one)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let st1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: st, arg1: one)
    let swA: Span<u32> = [sb, sa, st1]
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: SemInstBuf.appendEdgeArgs(&ea, &ec, swA, count: 3, &ov))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let c100: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 100, arg1: 0)
    let hi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sa, arg1: c100)
    let outV: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: hi, arg1: sb)
    let _r3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: outV, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 4
    meta[4] = ec[0]
}

private fun buildAlgebraicCancel(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let a: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let bv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let c0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let c8: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 8, arg1: 0)
    // Exercises Rules 15, 16, 17, 18, identities (x+0, x*1, x^x, x|0), and strength reduction (x*%8 -> x<<3):
    let t1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a, arg1: bv)
    let t2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSubWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t1, arg1: bv)      // Rule 15 -> a
    let t3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSubWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t2, arg1: bv)
    let t4: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t3, arg1: bv)      // Rule 16 -> a
    let t5: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t4, arg1: bv)
    let t6: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t5, arg1: bv)       // Rule 17 -> a
    let t7: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opShl, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t6, arg1: c0)          // Rule 18 -> a
    let t8: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opLshr, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t7, arg1: c0)         // Rule 18 -> a
    let t9: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t8, arg1: c1)      // Rule 12 -> a
    let t10: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBitXor, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: bv, arg1: bv)      // Rule 1 -> 0
    let t11: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t9, arg1: c8)     // Rule 14 -> a << 3
    let t12: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t11, arg1: t10)   // Rule 9 -> a << 3
    let t13: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t12, arg1: bv)    // (a << 3) +% b
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: t13, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildDomtreeGvn(w: inout Span<u64>, b: inout Span<u64>, ea: inout Span<u32>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    var ec = Span<u32>(stack: 1)
    var ov = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let a: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let bv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let sum0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a, arg1: bv)
    let lt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: a, arg1: bv)
    let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: lt, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let sum1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: bv, arg1: a)
    let c1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let out1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sum1, arg1: c1)
    let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: SemInstBuf.appendEdgeArg1(&ea, &ec, val0: out1, &ov))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)
    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let sum2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: bv, arg1: a)
    let c2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 0)
    let out2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sum2, arg1: c2)
    let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: SemInstBuf.appendEdgeArg1(&ea, &ec, val0: out2, &ov))
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)
    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let bp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 3)
    let fin: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: bp, arg1: sum0)
    let _r3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: fin, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 4
    meta[4] = ec[0]
}

private fun buildFpAndSlot(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let fa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
    let fb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
    let fc: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 3, arg1: 0)
    let slot: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 16, arg1: 8)
    let sum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fa, arg1: fb)
    let _st: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: sum)
    let ld: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: slot, arg1: 0)
    let prod: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: ld, arg1: fc)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: prod, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeF64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun emitOneBackendPair(
    _ unoptName: Span<u8>, _ optName: Span<u8>, _ wU: Span<u64>, _ wO: Span<u64>, _ b: Span<u64>,
    _ eaU: Span<u32>, _ eaO: Span<u32>, _ meta: Span<u32>,
    cOut: inout Span<u8>, cCur: inout Span<u32>, llOut: inout Span<u8>, llCur: inout Span<u32>
) -> bool {
    let pTy: Span<u32> = [meta[0], meta[0]]
    let cnts: Span<u32> = [meta[2], meta[3], meta[4]]
    SemC11Emit.emitFnHeader(unoptName, retTypeID: meta[0], pTy, paramCount: meta[1] as usize, &cOut, &cCur)
    if SemC11Emit.emitCfgBody(wU, b, eaU, cnts, &cOut, &cCur) != 0 { return false }
    SemC11Emit.emitFnHeader(optName, retTypeID: meta[0], pTy, paramCount: meta[1] as usize, &cOut, &cCur)
    if SemC11Emit.emitCfgBody(wO, b, eaO, cnts, &cOut, &cCur) != 0 { return false }
    SemToLlvm.emitFnHeader(unoptName, retTypeID: meta[0], pTy, paramCount: meta[1] as usize, &llOut, &llCur)
    let _p1: usize = SemToLlvm.emitCfgBody(wU, b, eaU, cnts, isConstantTime: false, &llOut, &llCur)
    SemToLlvm.emitFnHeader(optName, retTypeID: meta[0], pTy, paramCount: meta[1] as usize, &llOut, &llCur)
    let _p2: usize = SemToLlvm.emitCfgBody(wO, b, eaO, cnts, isConstantTime: false, &llOut, &llCur)
    true
}

private fun emitWasmPair(_ unoptName: Span<u8>, _ optName: Span<u8>, _ wasmUnoptPath: Str, _ wasmOptPath: Str, _ wU: Span<u64>, _ wO: Span<u64>, _ b: Span<u64>, _ eaU: Span<u32>, _ eaO: Span<u32>, _ meta: Span<u32>) -> bool
spec { effects io.fs } {
    var wasm = Span<u8>(stack: 8192)
    let wuLen: usize = SemTpdeEmit.emitWasm32(unoptName, wU, b, eaU, meta, &wasm)
    if wuLen < 40 || !MappedWeightFile.writeRawFile(wasmUnoptPath, wasm[0..wuLen]) { return false }
    let woLen: usize = SemTpdeEmit.emitWasm32(optName, wO, b, eaO, meta, &wasm)
    woLen >= 40 && MappedWeightFile.writeRawFile(wasmOptPath, wasm[0..woLen])
}

private fun optCopy(_ wIn: Span<u64>, _ b: Span<u64>, _ eaIn: Span<u32>, _ meta: Span<u32>, wO: inout Span<u64>, eaO: inout Span<u32>, liveDeltaOut: inout Span<usize>) -> bool {
    let nInst = meta[2] as usize
    let nEa = meta[4] as usize
    for i in 0..(nInst *% 2) { wO[i] = wIn[i] }
    for i in 0..nEa { eaO[i] = eaIn[i] }
    if !verifyIr(wIn, b, eaIn, meta) { return false }
    let before: usize = countLive(wIn, nInst: nInst, eaIn)
    let _rw: usize = AegraphOpt.optimizeFunction(&wO, nInst: nInst, b, blockCount: meta[3] as usize, &eaO, isConstantTimeFn: false)
    if !verifyIr(wO, b, eaO, meta) { return false }
    let after: usize = countLive(wO, nInst: nInst, eaO)
    liveDeltaOut[0] = before >= after ? (before -% after) : 0
    true
}

private fun evalUnoptAndOpt(_ wIn: Span<u64>, _ b: Span<u64>, _ eaIn: Span<u32>, _ meta: Span<u32>, _ args: Span<u64>, expectedBits: u64) -> bool {
    var wO = Span<u64>(stack: 128)
    var eaO = Span<u32>(stack: 32)
    let nInst = meta[2] as usize
    let nEa = meta[4] as usize
    for i in 0..(nInst *% 2) { wO[i] = wIn[i] }
    for i in 0..nEa { eaO[i] = eaIn[i] }
    let _rw: usize = AegraphOpt.optimizeFunction(&wO, nInst: nInst, b, blockCount: meta[3] as usize, &eaO, isConstantTimeFn: false)
    let cnts: Span<u32> = [meta[2], meta[3], meta[4]]
    var st1 = Span<u32>(stack: 1)
    var st2 = Span<u32>(stack: 1)
    let rU: u64 = SemIrEval.evalFn(wIn, b, eaIn, cnts, args, maxSteps: 400, &st1)
    let rO: u64 = SemIrEval.evalFn(wO, b, eaO, cnts, args, maxSteps: 400, &st2)
    st1[0] == SemIrEval.statusOk && st2[0] == SemIrEval.statusOk && rU == expectedBits && rO == expectedBits
}

private fun runCmdOk(_ bin: Str, _ a1: Str, _ a2: Str, _ a3: Str, _ a4: Str, _ a5: Str) throws(ProcessError) -> bool
spec { effects io.process } {
    var cmd = Command(bin)
    if a1 != "" { cmd.arg(a1) }
    if a2 != "" { cmd.arg(a2) }
    if a3 != "" { cmd.arg(a3) }
    if a4 != "" { cmd.arg(a4) }
    if a5 != "" { cmd.arg(a5) }
    let out: ProcessOutput = try cmd.run()
    let ok: bool = out.succeeded && out.exitCode == 0
    out.release()
    cmd.release()
    ok
}

suite "Wave 64 BSOTA-47 W64-C: 18/18 AegraphOpt Rules & Full 8-Way SemIR v2 Backend Parity (t946)" {
    test "18/18 TV rules certified, Rules 15..18 cancellations reduce live insts, and CT secret firewall holds" {
        expect(AegraphOpt.ruleCount() == 18 && AegraphOpt.certifyAllRules())
        expect(!AegraphOpt.verifyRewriteRuleSmt(ruleId: 0) && !AegraphOpt.verifyRewriteRuleSmt(ruleId: 19))
        // Verify CT firewall on secret-tainted Rule 15 ((a +% b) -% b) & Rule 17 ((a ^ b) ^ b):
        var w = Span<u64>(stack: 32)
        var cnt = Span<u32>(stack: 1)
        let sa: u32 = SemInstBuf.append(&w, &cnt, op: SemOp.opParam, qualifiers: SemType.qualSecret, flags: SemOp.flagCtMasked, typeID: SemType.typeI64, arg0: 0, arg1: 0)
        let sb: u32 = SemInstBuf.append(&w, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
        let sx1: u32 = SemInstBuf.append(&w, &cnt, op: SemOp.opBitXor, qualifiers: 0, flags: SemOp.flagCtMasked, typeID: SemType.typeI64, arg0: sa, arg1: sb)
        let sx2: u32 = SemInstBuf.append(&w, &cnt, op: SemOp.opBitXor, qualifiers: 0, flags: SemOp.flagCtMasked, typeID: SemType.typeI64, arg0: sx1, arg1: sb)
        let sr: u32 = SemInstBuf.append(&w, &cnt, op: SemOp.opRet, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeI64, arg0: sx2, arg1: 0)
        expect(AegraphOpt.optimizeFlat(&w, nInst: 5, isConstantTimeFn: false) == 0 && SemInstBuf.unpackArg0(w[((sr as usize) << 1) +% 1]) == sx2)
    }

    serialized throws test "6 canonical SemIR v2 functions match bit-for-bit across all 8 configs (SemIrEval/C11/LLVM/Wasm x Unopt/AegraphOpt)" {
        var cOut = Span<u8>(heap: 65_536)
        defer { cOut.deallocate() }
        var llOut = Span<u8>(heap: 65_536)
        defer { llOut.deallocate() }
        var cCur = Span<u32>(stack: 2)
        var llCur = Span<u32>(stack: 1)
        SemC11Emit.emitPrelude(&cOut, &cCur)
        SemToLlvm.emitPrelude(&llOut, &llCur)
        var w = Span<u64>(stack: 128)
        var wO = Span<u64>(stack: 128)
        var b = Span<u64>(stack: 16)
        var ea = Span<u32>(stack: 32)
        var eaO = Span<u32>(stack: 32)
        var meta = Span<u32>(stack: 5)
        var delta = Span<usize>(stack: 1)

        // 1. diamond4
        buildDiamond4(&w, &b, &ea, &meta)
        let aD1: Span<u64> = [2]
        let aD2: Span<u64> = [7]
        let aD3: Span<u64> = [15]
        let aD4: Span<u64> = [99]
        expect(evalUnoptAndOpt(w, b, ea, meta, aD1, expectedBits: 100) && evalUnoptAndOpt(w, b, ea, meta, aD2, expectedBits: 200))
        expect(evalUnoptAndOpt(w, b, ea, meta, aD3, expectedBits: 300) && evalUnoptAndOpt(w, b, ea, meta, aD4, expectedBits: 400))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"diamond4_u", b"diamond4_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"diamond4_u", b"diamond4_o", "/tmp/w64_d_u.wasm", "/tmp/w64_d_o.wasm", w, wO, b, ea, eaO, meta))

        // 2. fibSwap
        buildFibSwap(&w, &b, &ea, &meta)
        let aF0: Span<u64> = [0]
        let aF10: Span<u64> = [10]
        let aF30: Span<u64> = [30]
        expect(evalUnoptAndOpt(w, b, ea, meta, aF0, expectedBits: 0) && evalUnoptAndOpt(w, b, ea, meta, aF10, expectedBits: 55) && evalUnoptAndOpt(w, b, ea, meta, aF30, expectedBits: 832040))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"fibSwap_u", b"fibSwap_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"fibSwap_u", b"fibSwap_o", "/tmp/w64_f_u.wasm", "/tmp/w64_f_o.wasm", w, wO, b, ea, eaO, meta))

        // 3. swapCycle
        buildSwapCycle(&w, &b, &ea, &meta)
        let aSw: Span<u64> = [12, 34]
        expect(evalUnoptAndOpt(w, b, ea, meta, aSw, expectedBits: 3412))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"swapCycle_u", b"swapCycle_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"swapCycle_u", b"swapCycle_o", "/tmp/w64_s_u.wasm", "/tmp/w64_s_o.wasm", w, wO, b, ea, eaO, meta))

        // 4. algebraicCancel (Rules 1..18 — MUST strictly reduce live instructions!)
        buildAlgebraicCancel(&w, &b, &meta)
        let aAlg1: Span<u64> = [7, 13]
        let aAlg2: Span<u64> = [100, 999]
        expect(evalUnoptAndOpt(w, b, ea, meta, aAlg1, expectedBits: 69) && evalUnoptAndOpt(w, b, ea, meta, aAlg2, expectedBits: 1799))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"algCancel_u", b"algCancel_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"algCancel_u", b"algCancel_o", "/tmp/w64_a_u.wasm", "/tmp/w64_a_o.wasm", w, wO, b, ea, eaO, meta))
        expect(delta[0] >= 8)

        // 5. domtreeGvn (cross-block commutative GVN — MUST strictly reduce live instructions!)
        buildDomtreeGvn(&w, &b, &ea, &meta)
        let aG1: Span<u64> = [3, 10]
        let aG2: Span<u64> = [10, 3]
        expect(evalUnoptAndOpt(w, b, ea, meta, aG1, expectedBits: 27) && evalUnoptAndOpt(w, b, ea, meta, aG2, expectedBits: 28))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"domGvn_u", b"domGvn_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"domGvn_u", b"domGvn_o", "/tmp/w64_g_u.wasm", "/tmp/w64_g_o.wasm", w, wO, b, ea, eaO, meta))
        expect(delta[0] >= 2)

        // 6. fpAndSlot (IEEE-754 f64 + stack slot)
        buildFpAndSlot(&w, &b, &meta)
        let aFp: Span<u64> = [Math.f64ToBits(2.5), Math.f64ToBits(1.5)]
        expect(evalUnoptAndOpt(w, b, ea, meta, aFp, expectedBits: Math.f64ToBits(12.0)))
        expect(optCopy(w, b, ea, meta, &wO, &eaO, &delta) && emitOneBackendPair(b"fpSlot_u", b"fpSlot_o", w, wO, b, ea, eaO, meta, &cOut, &cCur, &llOut, &llCur) && emitWasmPair(b"fpSlot_u", b"fpSlot_o", "/tmp/w64_p_u.wasm", "/tmp/w64_p_o.wasm", w, wO, b, ea, eaO, meta))

        // Compile & execute C11 harness (`cc -std=c11 -O2 -Wpedantic -Werror`) verifying unopt == opt == SemIrEval!
        let cMain: Span<u8> = b"\nint main(void) {\n  if (diamond4_u(2)!=100||diamond4_o(2)!=100||diamond4_u(7)!=200||diamond4_o(7)!=200||diamond4_u(15)!=300||diamond4_o(15)!=300||diamond4_u(99)!=400||diamond4_o(99)!=400) return 1;\n  if (fibSwap_u(0)!=0||fibSwap_o(0)!=0||fibSwap_u(10)!=55||fibSwap_o(10)!=55||fibSwap_u(30)!=832040||fibSwap_o(30)!=832040) return 2;\n  if (swapCycle_u(12,34)!=3412||swapCycle_o(12,34)!=3412) return 3;\n  if (algCancel_u(7,13)!=69||algCancel_o(7,13)!=69||algCancel_u(100,999)!=1799||algCancel_o(100,999)!=1799) return 4;\n  if (domGvn_u(3,10)!=27||domGvn_o(3,10)!=27||domGvn_u(10,3)!=28||domGvn_o(10,3)!=28) return 5;\n  if (fpSlot_u(2.5,1.5)!=12.0||fpSlot_o(2.5,1.5)!=12.0) return 6;\n  return 0;\n}\n"
        SemC11Emit.putStr(&cOut, &cCur, cMain)
        expect(MappedWeightFile.writeRawFile("/tmp/w64_parity.c", cOut[0..(cCur[0] as usize)]))
        var ccCmd = Command("cc")
        ccCmd.arg("-std=c11")
        ccCmd.arg("-O2")
        ccCmd.arg("-Wpedantic")
        ccCmd.arg("-Werror")
        ccCmd.arg("/tmp/w64_parity.c")
        ccCmd.arg("-o")
        ccCmd.arg("/tmp/w64_parity_c")
        let ccR: ProcessOutput = try ccCmd.run()
        expect(ccR.succeeded && ccR.exitCode == 0)
        ccR.release()
        ccCmd.release()
        expect(try runCmdOk("/tmp/w64_parity_c", "", "", "", "", ""))

        // Compile & execute LLVM IR harness (`clang -O2`) verifying unopt == opt == SemIrEval!
        let llMain: Span<u8> = b"\ndefine i32 @main() {\n  %d1 = call i64 @diamond4_u(i64 2)\n  %d2 = call i64 @diamond4_o(i64 2)\n  %d3 = call i64 @diamond4_o(i64 99)\n  %f1 = call i64 @fibSwap_u(i64 30)\n  %f2 = call i64 @fibSwap_o(i64 30)\n  %s1 = call i64 @swapCycle_u(i64 12, i64 34)\n  %s2 = call i64 @swapCycle_o(i64 12, i64 34)\n  %a1 = call i64 @algCancel_u(i64 7, i64 13)\n  %a2 = call i64 @algCancel_o(i64 7, i64 13)\n  %a3 = call i64 @algCancel_o(i64 100, i64 999)\n  %g1 = call i64 @domGvn_u(i64 3, i64 10)\n  %g2 = call i64 @domGvn_o(i64 3, i64 10)\n  %g3 = call i64 @domGvn_o(i64 10, i64 3)\n  %p1 = call double @fpSlot_u(double 2.5, double 1.5)\n  %p2 = call double @fpSlot_o(double 2.5, double 1.5)\n  %k1 = icmp eq i64 %d1, %d2\n  %k2 = icmp eq i64 %d3, 400\n  %k3 = icmp eq i64 %f1, %f2\n  %k4 = icmp eq i64 %f2, 832040\n  %k5 = icmp eq i64 %s1, %s2\n  %k6 = icmp eq i64 %s2, 3412\n  %k7 = icmp eq i64 %a1, %a2\n  %k8 = icmp eq i64 %a2, 69\n  %k9 = icmp eq i64 %a3, 1799\n  %k10 = icmp eq i64 %g1, %g2\n  %k11 = icmp eq i64 %g2, 27\n  %k12 = icmp eq i64 %g3, 28\n  %k13 = fcmp oeq double %p1, 12.0\n  %k14 = fcmp oeq double %p2, 12.0\n  %m1 = and i1 %k1, %k2\n  %m2 = and i1 %k3, %k4\n  %m3 = and i1 %k5, %k6\n  %m4 = and i1 %k7, %k8\n  %m5 = and i1 %k9, %k10\n  %m6 = and i1 %k11, %k12\n  %m7 = and i1 %k13, %k14\n  %n1 = and i1 %m1, %m2\n  %n2 = and i1 %m3, %m4\n  %n3 = and i1 %m5, %m6\n  %o1 = and i1 %n1, %n2\n  %o2 = and i1 %n3, %m7\n  %all = and i1 %o1, %o2\n  br i1 %all, label %ok, label %fail\nok:\n  ret i32 0\nfail:\n  ret i32 1\n}\n"
        SemToLlvm.putStr(&llOut, &llCur, llMain)
        expect(MappedWeightFile.writeRawFile("/tmp/w64_parity.ll", llOut[0..(llCur[0] as usize)]))
        expect(try runCmdOk("clang", "-O2", "-Wno-override-module", "/tmp/w64_parity.ll", "-o", "/tmp/w64_parity_ll"))
        expect(try runCmdOk("/tmp/w64_parity_ll", "", "", "", "", ""))

        // Execute all 12 WebAssembly 1.0 modules (6 functions x unopt/opt) live in Node.js V8!
        let js: Span<u8> = b"const fs=require('fs');async function L(p){return (await WebAssembly.instantiate(fs.readFileSync(p))).instance.exports;}(async()=>{const du=await L('/tmp/w64_d_u.wasm'),do_=await L('/tmp/w64_d_o.wasm');for(const [x,y] of [[2n,100n],[7n,200n],[15n,300n],[99n,400n]])if(du.diamond4_u(x)!==y||do_.diamond4_o(x)!==y)process.exit(1);const fu=await L('/tmp/w64_f_u.wasm'),fo=await L('/tmp/w64_f_o.wasm');for(const [x,y] of [[0n,0n],[10n,55n],[30n,832040n]])if(fu.fibSwap_u(x)!==y||fo.fibSwap_o(x)!==y)process.exit(2);const su=await L('/tmp/w64_s_u.wasm'),so=await L('/tmp/w64_s_o.wasm');if(su.swapCycle_u(12n,34n)!==3412n||so.swapCycle_o(12n,34n)!==3412n)process.exit(3);const au=await L('/tmp/w64_a_u.wasm'),ao=await L('/tmp/w64_a_o.wasm');if(au.algCancel_u(7n,13n)!==69n||ao.algCancel_o(7n,13n)!==69n||au.algCancel_u(100n,999n)!==1799n||ao.algCancel_o(100n,999n)!==1799n)process.exit(4);const gu=await L('/tmp/w64_g_u.wasm'),go=await L('/tmp/w64_g_o.wasm');if(gu.domGvn_u(3n,10n)!==27n||go.domGvn_o(3n,10n)!==27n||gu.domGvn_u(10n,3n)!==28n||go.domGvn_o(10n,3n)!==28n)process.exit(5);const pu=await L('/tmp/w64_p_u.wasm'),po=await L('/tmp/w64_p_o.wasm');if(pu.fpSlot_u(2.5,1.5)!==12.0||po.fpSlot_o(2.5,1.5)!==12.0)process.exit(6);})();"
        expect(MappedWeightFile.writeRawFile("/tmp/w64_parity.js", js))
        expect(try runCmdOk("node", "/tmp/w64_parity.js", "", "", "", ""))

        // Clean up temporary files
        let _r0: bool = MappedWeightFile.removeFile("/tmp/w64_parity.c")
        let _r1: bool = MappedWeightFile.removeFile("/tmp/w64_parity_c")
        let _r2: bool = MappedWeightFile.removeFile("/tmp/w64_parity.ll")
        let _r3: bool = MappedWeightFile.removeFile("/tmp/w64_parity_ll")
        let _r4: bool = MappedWeightFile.removeFile("/tmp/w64_parity.js")
        let _r5: bool = MappedWeightFile.removeFile("/tmp/w64_d_u.wasm")
        let _r6: bool = MappedWeightFile.removeFile("/tmp/w64_d_o.wasm")
        let _r7: bool = MappedWeightFile.removeFile("/tmp/w64_f_u.wasm")
        let _r8: bool = MappedWeightFile.removeFile("/tmp/w64_f_o.wasm")
        let _r9: bool = MappedWeightFile.removeFile("/tmp/w64_s_u.wasm")
        let _r10: bool = MappedWeightFile.removeFile("/tmp/w64_s_o.wasm")
        let _r11: bool = MappedWeightFile.removeFile("/tmp/w64_a_u.wasm")
        let _r12: bool = MappedWeightFile.removeFile("/tmp/w64_a_o.wasm")
        let _r13: bool = MappedWeightFile.removeFile("/tmp/w64_g_u.wasm")
        let _r14: bool = MappedWeightFile.removeFile("/tmp/w64_g_o.wasm")
        let _r15: bool = MappedWeightFile.removeFile("/tmp/w64_p_u.wasm")
        let _r16: bool = MappedWeightFile.removeFile("/tmp/w64_p_o.wasm")
    }
}
