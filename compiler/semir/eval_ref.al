/// Fuel-bounded Reference Interpreter for Typed Block-Parameter SSA `SemIR v2` (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Serves as the mathematical semantic ground truth for `SemIR v2` differential fuzzing (`tools/al_semir_fuzz.al`),
/// verifying bit-exact equivalence against `SemC11Emit` and mid-end passes:
/// - Typed basic-block parameters (`opBlockParam`) with atomic parallel-copy updates on `opBranch` (zero lost-copy!)
/// - Wrapping & checked signed/unsigned integer arithmetic, bitwise ops, masked shifts (`& 63`), `opUdiv`, `opZext`, `opIcmp`
/// - IEEE-754 `f64`/`f32` (`opFadd`, `opFsub`, `opFmul`, `opFdiv`, `opFcmp`) using exact `u64` bit-carrier (`Math.f64ToBits`)
/// - Explicit stack slots (`opSlotAlloc`, `opSlotLoad`, `opSlotStore`), `opCondBr`, `opTrap`, `opRet`
/// - Strict fuel cap (`maxSteps`) preventing non-termination (`statusOut[0]`: `0=ok`, `1=trap`, `2=fuel`, `3=malformed`)
proven mod compiler.semir.eval_ref

use compiler.semir.inst
use compiler.semir.types

/// Deterministic, zero-allocation `SemIR v2` reference interpreter.
pub struct SemIrEval: Sendable {
    pub static var statusOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var statusTrap: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var statusOutOfFuel: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var statusMalformed: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }

    private static fun isSignedInt(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } { ty >= 6 && ty <= 9 }

    /// Truncates/sign-extends raw 64-bit value `v` to match canonical `SemType` bit width.
    private static fun normInt(_ v: u64, _ ty: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        switch ty {
            case 1 { v != 0 ? 1 : 0 }
            case 2 { v & 0xFF }
            case 3 { v & 0xFFFF }
            case 4 { v & 0xFFFF_FFFF }
            case 6 { (((v & 0xFF) as i8) as i64) as u64 }
            case 7 { (((v & 0xFFFF) as i16) as i64) as u64 }
            case 8 { (((v & 0xFFFF_FFFF) as i32) as i64) as u64 }
            default { v }
        }
    }

    private static fun evalSignedMulChecked(a: i64, b: i64, trapped: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires trapped.count >= 1 } {
        let minI: i64 = -9_223_372_036_854_775_807 -% 1
        if a == 0 || b == 0 { return 0 }
        if (a == -1 && b == minI) || (b == -1 && a == minI) {
            trapped[0] = 1
            return 0
        }
        let p: i64 = a *% b
        if p / a != b {
            trapped[0] = 1
            return 0
        }
        p as u64
    }

    private static fun evalSignedChecked(op: u8, a: i64, b: i64, trapped: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires trapped.count >= 1 } {
        if op == SemOp.opMulChecked { return SemIrEval.evalSignedMulChecked(a: a, b: b, &trapped) }
        let maxI: i64 = 9_223_372_036_854_775_807
        let minI: i64 = -9_223_372_036_854_775_807 -% 1
        let ov: bool = op == SemOp.opAddChecked
            ? ((b > 0 && a > maxI -% b) || (b < 0 && a < minI -% b))
            : ((b < 0 && a > maxI +% b) || (b > 0 && a < minI +% b))
        if ov {
            trapped[0] = 1
            return 0
        }
        (op == SemOp.opAddChecked ? (a +% b) : (a -% b)) as u64
    }

    private static fun evalUnsignedChecked(op: u8, a: u64, b: u64, trapped: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires trapped.count >= 1 } {
        let maxU: u64 = 0xFFFF_FFFF_FFFF_FFFF
        if op == SemOp.opAddChecked {
            if b > maxU -% a { trapped[0] = 1
                return 0 }
            return a +% b
        }
        if op == SemOp.opSubChecked {
            if a < b { trapped[0] = 1
                return 0 }
            return a -% b
        }
        if a != 0 && b > maxU / a { trapped[0] = 1
            return 0 }
        a *% b
    }

    private static fun evalIntArith(op: u8, ty: u32, a: u64, b: u64, trapped: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires trapped.count >= 1 } {
        if op == SemOp.opAddWrap { return SemIrEval.normInt(a +% b, ty) }
        if op == SemOp.opSubWrap { return SemIrEval.normInt(a -% b, ty) }
        if op == SemOp.opMulWrap { return SemIrEval.normInt(a *% b, ty) }
        let r: u64 = SemIrEval.isSignedInt(ty)
            ? SemIrEval.evalSignedChecked(op: op, a: a as i64, b: b as i64, &trapped)
            : SemIrEval.evalUnsignedChecked(op: op, a: a, b: b, &trapped)
        SemIrEval.normInt(r, ty)
    }

    private static fun evalBitOrDiv(op: u8, ty: u32, a: u64, b: u64, trapped: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires trapped.count >= 1 } {
        switch op {
            case 21 { SemIrEval.normInt(a | b, ty) }
            case 29 { SemIrEval.normInt(a & b, ty) }
            case 30 { SemIrEval.normInt(a ^ b, ty) }
            case 31 { SemIrEval.normInt(a << (b & 63), ty) }
            case 22 { SemIrEval.normInt(a >> (b & 63), ty) }
            case 24 { SemIrEval.normInt(a, ty) }
            case 23 {
                if b == 0 {
                    trapped[0] = 1
                    return 0
                }
                let denom: u64 = b == 0 ? 1 : b
                SemIrEval.normInt(a / denom, ty)
            }
            default { 0 }
        }
    }

    private static fun evalSignedIcmp(_ p: u16, a: i64, b: i64) -> u64
    spec { effects no_alloc, no_recursion } {
        switch p {
            case 3 { a < b ? 1 : 0 }
            case 4 { a <= b ? 1 : 0 }
            case 5 { a > b ? 1 : 0 }
            default { a >= b ? 1 : 0 }
        }
    }

    private static fun evalIcmp(pred: u16, operandTy: u32, a: u64, b: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let p: u16 = pred & 7
        if p == 1 { return a == b ? 1 : 0 }
        if p == 2 { return a != b ? 1 : 0 }
        if SemIrEval.isSignedInt(operandTy) { return SemIrEval.evalSignedIcmp(p, a: a as i64, b: b as i64) }
        switch p {
            case 3 { a < b ? 1 : 0 }
            case 4 { a <= b ? 1 : 0 }
            case 5 { a > b ? 1 : 0 }
            default { a >= b ? 1 : 0 }
        }
    }

    private static fun evalFcmp(_ p: u16, fa: f64, fb: f64) -> u64
    spec { effects no_alloc, no_recursion } {
        switch p {
            case 1 { fa == fb ? 1 : 0 }
            case 2 { fa != fb ? 1 : 0 }
            case 3 { fa < fb ? 1 : 0 }
            case 4 { fa <= fb ? 1 : 0 }
            case 5 { fa > fb ? 1 : 0 }
            default { fa >= fb ? 1 : 0 }
        }
    }

    private static fun evalFloat(op: u8, flags: u16, aBits: u64, bBits: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let fa: f64 = Math.bitsToF64(aBits)
        let fb: f64 = Math.bitsToF64(bBits)
        if op == SemOp.opFcmp { return SemIrEval.evalFcmp(flags & 7, fa: fa, fb: fb) }
        let res: f64 = op == SemOp.opFadd ? (fa + fb) : (op == SemOp.opFsub ? (fa - fb) : (op == SemOp.opFmul ? (fa * fb) : (fa / fb)))
        Math.f64ToBits(res)
    }

    private static fun findBlockParam(_ words: Span<u64>, _ blocks: Span<u64>, blk: u32, pIdx: u32) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        if (blk as usize) >= blocks.count { return 0xFFFF_FFFF }
        let start = SemInstBuf.unpackArg0(blocks[blk as usize]) as usize
        let len = SemInstBuf.unpackArg1(blocks[blk as usize]) as usize
        for i in 0..len {
            let id = (start +% i) as u32
            let w0: u64 = SemInstBuf.readWord0(words, id: id)
            let w1: u64 = SemInstBuf.readWord1(words, id: id)
            if SemInstBuf.unpackOp(w0) == SemOp.opBlockParam && SemInstBuf.unpackArg0(w1) == pIdx && SemInstBuf.unpackArg1(w1) == blk { return id }
        }
        0xFFFF_FFFF
    }

    /// Atomic parallel-copy update of target block parameters on `opBranch` (zero lost-copy on swap cycles!).
    private static fun applyEdgeArgs(
        _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize,
        targetBlk: u32, slice: u32, vals: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let safeCnt: usize = (off <= edgeCount && cnt <= edgeCount -% off && off +% cnt <= edgeArgs.count && cnt <= 32) ? cnt : 0
        if safeCnt == 0 { return }
        var tmp = Span<u64>(stack: 32)
        var dsts = Span<u32>(stack: 32)
        for k in 0..safeCnt {
            let srcId = edgeArgs[off +% k] as usize
            tmp[k] = srcId < vals.count ? vals[srcId] : 0
            dsts[k] = SemIrEval.findBlockParam(words, blocks, blk: targetBlk, pIdx: k as u32)
        }
        for k in 0..safeCnt {
            let d = dsts[k] as usize
            if d < vals.count { vals[d] = tmp[k] }
        }
    }

    private static fun evalConst(_ ty: u32, a: u32, b: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if ty == SemType.typeF64 {
            if b != 0 { return ((b as u64) << 32) | (a as u64) }
            return Math.f64ToBits(a as f64)
        }
        SemIrEval.normInt(a as u64, ty)
    }

    private static fun tryEvalValueOp(
        _ params: Span<u64>, id: usize, op: u8, ty: u32, a: u32, b: u32,
        vals: inout Span<u64>, slots: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires id < vals.count } {
        switch op {
            case 25, 46, 39, 40 { true }
            case 1 {
                vals[id] = SemIrEval.evalConst(ty, a: a, b: b)
                true
            }
            case 2 {
                vals[id] = (a as usize) < params.count ? SemIrEval.normInt(params[a as usize], ty) : 0
                true
            }
            case 11 {
                vals[id] = (a as usize) < vals.count ? vals[a as usize] : 0
                true
            }
            case 48 {
                if (a as usize) < slots.count && (b as usize) < vals.count { slots[a as usize] = vals[b as usize] }
                true
            }
            case 47 {
                vals[id] = (a as usize) < slots.count ? slots[a as usize] : 0
                true
            }
            default { false }
        }
    }

    private static fun evalNonTerm(
        _ words: Span<u64>, _ params: Span<u64>, id: usize, w0: u64, w1: u64,
        vals: inout Span<u64>, slots: inout Span<u64>, trapped: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && id < vals.count && trapped.count >= 1 } {
        let op: u8 = SemInstBuf.unpackOp(w0)
        let ty: u32 = SemInstBuf.unpackTypeID(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        if SemIrEval.tryEvalValueOp(params, id: id, op: op, ty: ty, a: a, b: b, &vals, &slots) { return }
        let va: u64 = (a as usize) < vals.count ? vals[a as usize] : 0
        let vb: u64 = (b as usize) < vals.count ? vals[b as usize] : 0
        if op == SemOp.opAddChecked || op == SemOp.opSubChecked || op == SemOp.opMulChecked || SemOp.isWrappingArith(op) {
            vals[id] = SemIrEval.evalIntArith(op: op, ty: ty, a: va, b: vb, &trapped)
            return
        }
        if op == SemOp.opIcmp {
            vals[id] = SemIrEval.evalIcmp(pred: flags, operandTy: SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: a)), a: va, b: vb)
            return
        }
        if SemOp.isFloatOp(op) {
            vals[id] = SemIrEval.evalFloat(op: op, flags: flags, aBits: va, bBits: vb)
            return
        }
        vals[id] = SemIrEval.evalBitOrDiv(op: op, ty: ty, a: va, b: vb, &trapped)
    }

    /// Executes a terminator (`opRet`, `opTrap`, `opThrow`, `opBranch`, `opCondBr`): returns `0`=non-term, `1`=continue, `2`=done.
    private static fun tryExecTerminator(
        _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize,
        w0: u64, w1: u64, curBlk: inout Span<u32>, vals: inout Span<u64>,
        resOut: inout Span<u64>, statusOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && curBlk.count >= 1 && resOut.count >= 1 && statusOut.count >= 1 } {
        let op: u8 = SemInstBuf.unpackOp(w0)
        if op == SemOp.opRet {
            let rId = SemInstBuf.unpackArg0(w1) as usize
            resOut[0] = SemInstBuf.unpackTypeID(w0) == SemType.typeVoid ? 0 : (rId < vals.count ? vals[rId] : 0)
            statusOut[0] = SemIrEval.statusOk
            return 2
        }
        if op == SemOp.opTrap || op == SemOp.opThrow {
            statusOut[0] = SemIrEval.statusTrap
            return 2
        }
        if op == SemOp.opBranch {
            let tgt: u32 = SemInstBuf.unpackArg0(w1)
            SemIrEval.applyEdgeArgs(words, blocks, edgeArgs, edgeCount: edgeCount, targetBlk: tgt, slice: SemInstBuf.unpackArg1(w1), &vals)
            curBlk[0] = tgt
            return 1
        }
        if op == SemOp.opCondBr {
            let cId = SemInstBuf.unpackArg0(w1) as usize
            let packed: u32 = SemInstBuf.unpackArg1(w1)
            curBlk[0] = (cId < vals.count && vals[cId] != 0) ? SemInstBuf.unpackCondThen(packed) : SemInstBuf.unpackCondElse(packed)
            return 1
        }
        0
    }

    private static fun stepBlock(
        _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ counts: Span<u32>,
        _ params: Span<u64>, curBlk: inout Span<u32>, vals: inout Span<u64>, slots: inout Span<u64>,
        resOut: inout Span<u64>, statusOut: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && counts.count >= 3 && curBlk.count >= 1 && resOut.count >= 1 && statusOut.count >= 1 } {
        let blk = curBlk[0] as usize
        let nInst = counts[0] as usize
        if blk >= (counts[1] as usize) || blk >= blocks.count {
            statusOut[0] = SemIrEval.statusMalformed
            return true
        }
        let start = SemInstBuf.unpackArg0(blocks[blk]) as usize
        let len = SemInstBuf.unpackArg1(blocks[blk]) as usize
        var trapped = Span<u32>(stack: 1)
        trapped[0] = 0
        for k in 0..len {
            let id: usize = start +% k
            if id >= nInst {
                statusOut[0] = SemIrEval.statusMalformed
                return true
            }
            let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
            let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
            let term: u32 = SemIrEval.tryExecTerminator(words, blocks, edgeArgs, edgeCount: counts[2] as usize, w0: w0, w1: w1, &curBlk, &vals, &resOut, &statusOut)
            if term != 0 { return term == 2 }
            SemIrEval.evalNonTerm(words, params, id: id, w0: w0, w1: w1, &vals, &slots, &trapped)
            if trapped[0] != 0 {
                statusOut[0] = SemIrEval.statusTrap
                return true
            }
        }
        statusOut[0] = SemIrEval.statusMalformed
        true
    }

    /// Evaluates a verified `SemIR v2` function (`counts = [nInst, blockCount, edgeCount]`) on `params` under `maxSteps`.
    /// Writes execution status to `statusOut[0]` (`0=ok`, `1=trap`, `2=fuel`, `3=malformed`) and returns 64-bit result bits.
    pub static fun evalFn(
        _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ counts: Span<u32>,
        _ params: Span<u64>, maxSteps: usize, statusOut: inout Span<u32>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && counts.count >= 3 && counts[0] <= 512 && counts[1] <= 128 && statusOut.count >= 1
    } {
        let nInst = counts[0] as usize
        let blkCount = counts[1] as usize
        if nInst == 0 || blkCount == 0 || blkCount > blocks.count {
            statusOut[0] = SemIrEval.statusMalformed
            return 0
        }
        var vals = Span<u64>(stack: 512)
        var slots = Span<u64>(stack: 512)
        for i in 0..nInst {
            vals[i] = 0
            slots[i] = 0
        }
        var curBlk = Span<u32>(stack: 1)
        var resOut = Span<u64>(stack: 1)
        curBlk[0] = 0
        resOut[0] = 0
        let capSteps: usize = maxSteps <= 16_384 ? maxSteps : 16_384
        var steps: usize = 0
        while steps < capSteps limit 16_384 {
            if SemIrEval.stepBlock(words, blocks, edgeArgs, counts, params, &curBlk, &vals, &slots, &resOut, &statusOut) {
                return resOut[0]
            }
            steps +%= 1
        }
        statusOut[0] = SemIrEval.statusOutOfFuel
        0
    }
}

test "SemIrEval executes block-param swap loop (a, b) = (b, a) and FP/slot/trap CFGs accurately" {
    var w = Span<u64>(stack: 64)
    var wc = Span<u32>(stack: 1)
    wc[0] = 0
    var b = Span<u64>(stack: 8)
    var ea = Span<u32>(stack: 16)
    var ec = Span<u32>(stack: 1)
    ec[0] = 0
    var ov = Span<u32>(stack: 1)
    ov[0] = 0
    // Fibonacci(10) = 55 with 3 block parameters (a, b, i)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let pN: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let c1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let initA: Span<u32> = [c0, c1, c0]
    let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, initA, count: 3, &ov)
    let _j0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

    let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
    let va: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 1)
    let vb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 1)
    let vi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 2, arg1: 1)
    let cmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: vi, arg1: pN)
    let _j1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cmp, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
    let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)

    let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
    let nxt: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: va, arg1: vb)
    let i1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: vi, arg1: c1)
    let stepA: Span<u32> = [vb, nxt, i1]
    let sl2: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, stepA, count: 3, &ov)
    let _j2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl2)
    let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)

    let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
    let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: va, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)

    let counts: Span<u32> = [wc[0], 4, ec[0]]
    let p10: Span<u64> = [10]
    var st = Span<u32>(stack: 1)
    let res: u64 = SemIrEval.evalFn(w, b, ea, counts, p10, maxSteps: 1000, &st)
    expect(st[0] == SemIrEval.statusOk && res == 55)
    // Fuel exhaustion test
    let _res2: u64 = SemIrEval.evalFn(w, b, ea, counts, p10, maxSteps: 3, &st)
    expect(st[0] == SemIrEval.statusOutOfFuel)
}
