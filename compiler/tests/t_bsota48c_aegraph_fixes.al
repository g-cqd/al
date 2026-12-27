/// Wave 66 (`t970`): Regression & Soundness Proof Suite Closing ALL `BSOTA-48C` `AegraphOpt` & `SemOwnCheck` Findings
/// (`F-01`, `F-02`, `F-03`, `F-13`, `F-14`).
proven mod compiler.tests.t_bsota48c_aegraph_fixes

use compiler.semir.aegraph_opt
use compiler.semir.check_ownership
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir

suite "Wave 66 BSOTA-48C Fixes: AegraphOpt 64-bit Folding, edgeArgs Uses, >64-Block Domtree, TV & SemOwnCheck >63 Roots" {
    test "F-01 (POC-1 & POC-3): 64-bit opConst folding preserves carry (0xFFFF_FFFF +% 1 == 0x1_0000_0000) & upper 32 bits (x *% 2^32 != 0)" {
        var w = Span<u64>(stack: 32)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 4)
        var ea = Span<u32>(stack: 8)
        var st = Span<u32>(stack: 1)
        var diag = Span<u32>(stack: 2)
        var emptyP = Span<u32>(stack: 1)

        // POC-1: 0xFFFF_FFFFu64 +% 1u64 MUST fold to exact 0x1_0000_0000 (arg0=0, arg1=1), NOT 0!
        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let cMax32: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0xFFFF_FFFF, arg1: 0)
        let cOne: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
        let sum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: cMax32, arg1: cOne)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: sum, arg1: 0)
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        let cnts: Span<u32> = [wc[0], 1, 0]
        let noArgs: Span<u64> = []
        let before: u64 = SemIrEval.evalFn(w, b, ea, cnts, noArgs, maxSteps: 100, &st)
        expect(st[0] == SemIrEval.statusOk && before == 0x1_0000_0000)
        let rw: usize = AegraphOpt.optimizeFunction(&w, nInst: wc[0] as usize, b, blockCount: 1, &ea, isConstantTimeFn: false)
        expect(rw >= 1 && SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 1, ea, emptyP[0..0], &diag) == SemIrVerifier.diagOk)
        expect(SemInstBuf.unpackOp(w[(sum as usize) << 1]) == SemOp.opConst)
        expect(SemInstBuf.unpackArg0(w[((sum as usize) << 1) +% 1]) == 0 && SemInstBuf.unpackArg1(w[((sum as usize) << 1) +% 1]) == 1)

        // POC-3: p0 *% (2^32 = opConst(arg0=0, arg1=1)) MUST NOT fold to 0! (Must strength-reduce to p0 << 32 or keep exact)
        wc[0] = 0
        let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let cHi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 1)
        let mulHi: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: cHi)
        let _r1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: mulHi, arg1: 0)
        let _e1: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
        let _rw2: usize = AegraphOpt.optimizeFunction(&w, nInst: wc[0] as usize, b, blockCount: 1, &ea, isConstantTimeFn: false)
        expect(SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 1, ea, emptyP[0..0], &diag) == SemIrVerifier.diagOk)
        expect(SemInstBuf.unpackOp(w[(mulHi as usize) << 1]) == SemOp.opShl && SemInstBuf.unpackArg0(w[((cHi as usize) << 1) +% 1]) == 32 && SemInstBuf.unpackArg1(w[((cHi as usize) << 1) +% 1]) == 0)
        let p7: Span<u64> = [7]
        let cnts2: Span<u32> = [wc[0], 1, 0]
        expect(SemIrEval.evalFn(w, b, ea, cnts2, p7, maxSteps: 100, &st) == ((7 as u64) << 32))
    }

    test "F-02 (POC-2): tryStrengthReduce counts edgeArgs[] uses -> never mutates shared c8 (f(5) == 48, NOT 43!)" {
        var w = Span<u64>(stack: 64)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 4)
        var ea = Span<u32>(stack: 8)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)
        var diag = Span<u32>(stack: 2)
        var emptyP = Span<u32>(stack: 1)

        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let c8: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 8, arg1: 0)
        let m: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opMulWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: c8)
        let e0A: Span<u32> = [m, c8]
        let sl0: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, e0A, count: 2, &ov)
        let _br: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: sl0)
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
        let va: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 1)
        let vb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 1)
        let res: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: va, arg1: vb)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: res, arg1: 0)
        let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)

        let cnts: Span<u32> = [wc[0], 2, ec[0]]
        let p5: Span<u64> = [5]
        let before: u64 = SemIrEval.evalFn(w, b, ea, cnts, p5, maxSteps: 100, &st)
        expect(before == 48)
        let _rw: usize = AegraphOpt.optimizeFunction(&w, nInst: wc[0] as usize, b, blockCount: 2, &ea, isConstantTimeFn: false)
        expect(SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 2, ea, emptyP[0..0], &diag) == SemIrVerifier.diagOk)
        let after: u64 = SemIrEval.evalFn(w, b, ea, cnts, p5, maxSteps: 100, &st)
        expect(st[0] == SemIrEval.statusOk && after == 48)
    }

    test "F-03 (POC-7): >64-block diamond (66 blocks) computes exact Cooper–Harvey–Kennedy idom (passes SemIrVerifier, 0 leaks)" {
        var w = Span<u64>(stack: 512)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 80)
        var ea = Span<u32>(stack: 16)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        var diag = Span<u32>(stack: 2)
        var emptyP = Span<u32>(stack: 1)
        var st = Span<u32>(stack: 1)

        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
        let cmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpEq, typeID: SemType.typeBool, arg0: p0, arg1: p1)
        let _br0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cmp, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        let _b1: bool = SemInstBuf.beginBlock(&b, blockID: 1, wc)
        let tSum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1)
        let sl1: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: tSum, &ov)
        let _br1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: sl1)
        let _e1: bool = SemInstBuf.endBlock(&b, blockID: 1, wc)

        let _b2: bool = SemInstBuf.beginBlock(&b, blockID: 2, wc)
        let eSum: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddWrap, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1)
        let sl2: u32 = SemInstBuf.appendEdgeArg1(&ea, &ec, val0: eSum, &ov)
        let _br2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: sl2)
        let _e2: bool = SemInstBuf.endBlock(&b, blockID: 2, wc)

        let _b3: bool = SemInstBuf.beginBlock(&b, blockID: 3, wc)
        let merged: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 3)
        let _br3: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 4, arg1: 0)
        let _e3: bool = SemInstBuf.endBlock(&b, blockID: 3, wc)

        for bi in 4..65 {
            let _bi: bool = SemInstBuf.beginBlock(&b, blockID: bi, wc)
            let _brx: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: (bi +% 1) as u32, arg1: 0)
            let _ex: bool = SemInstBuf.endBlock(&b, blockID: bi, wc)
        }
        let _b65: bool = SemInstBuf.beginBlock(&b, blockID: 65, wc)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: merged, arg1: 0)
        let _e65: bool = SemInstBuf.endBlock(&b, blockID: 65, wc)

        expect(SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 66, ea, emptyP[0..0], &diag) == SemIrVerifier.diagOk)
        let _rw: usize = AegraphOpt.optimizeFunction(&w, nInst: wc[0] as usize, b, blockCount: 66, &ea, isConstantTimeFn: false)
        // B2 MUST NOT alias B1's non-dominating tSum!
        expect(ea[1] == eSum)
        expect(SemIrVerifier.verifyFunction(w, nInst: wc[0] as usize, b, blockCount: 66, ea, emptyP[0..0], &diag) == SemIrVerifier.diagOk)
        let cnts: Span<u32> = [wc[0], 66, ec[0]]
        let args: Span<u64> = [11, 29]
        expect(SemIrEval.evalFn(w, b, ea, cnts, args, maxSteps: 200, &st) == 40)
    }

    test "F-13 & F-14: AegraphOpt 64-bit TV certifies all 18 rules & SemOwnCheck distinguishes >64 disjoint roots without false overlap" {
        expect(AegraphOpt.certifyAllRules())
        var f64Out = Span<u64>(stack: 1)
        expect(AegraphOpt.foldPureBinary64(op: SemOp.opSubWrap, typeID: SemType.typeU64, c0: 0, c1: 1, &f64Out) && f64Out[0] == 0xFFFF_FFFF_FFFF_FFFF)
        expect(AegraphOpt.pow2Shift64(0x1_0000_0000) == 32 && AegraphOpt.pow2Shift64(0x1_0000_0008) == 0)

        // F-14: Allocate 70 distinct opSlotAlloc roots (>64!), pass disjoint roots 65 & 66 as `inout` -> MUST PASS (0)!
        var w = Span<u64>(stack: 256)
        var wc = Span<u32>(stack: 1)
        var b = Span<u64>(stack: 4)
        var ea = Span<u32>(stack: 8)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
        var r65: u32 = 0
        var r66: u32 = 0
        for idx in 0..70 {
            let id: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 8, arg1: 3)
            if idx == 65 { r65 = id }
            if idx == 66 { r66 = id }
        }
        // Call with TWO DISJOINT overflow roots (&r65, &r66) -> MUST NOT trigger false-positive diagExclusiveOverlap!
        let disjArgs: Span<u32> = [r65 | SemOwnCheck.argInoutBit, r66 | SemOwnCheck.argInoutBit]
        let slDisj: u32 = SemInstBuf.appendEdgeArgs(&ea, &ec, disjArgs, count: 2, &ov)
        let _callOk: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opCall, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0, arg1: slDisj)
        let _ret: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 0, arg1: 0)
        let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)

        var origins = Span<u64>(stack: 128)
        var diag = Span<u32>(stack: 2)
        expect(SemOwnCheck.checkFunctionCfg(w, instCount: wc[0] as usize, b, blockCount: 1, ea, &origins, &diag) == SemOwnCheck.diagOk)

        // Now pass the SAME overflow root twice (&r65, &r65) -> MUST STILL catch true diagExclusiveOverlap (6)!
        ea[1] = r65 | SemOwnCheck.argInoutBit
        expect(SemOwnCheck.checkFunctionCfg(w, instCount: wc[0] as usize, b, blockCount: 1, ea, &origins, &diag) == SemOwnCheck.diagExclusiveOverlap)
    }
}
