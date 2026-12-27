/// Canonical `HirToSemIr` Lowerer: Typed `HirArena` -> Block-Parameter SSA `SemIR v2` (`proven`, `no_alloc`).
///
/// Lowers typed `HirKind.fnDecl` functions directly into 16-byte `SemInstBuf` basic blocks + flat `edgeArgs[]`
/// guaranteed to pass O(N + B + E) `SemIrVerifier.verifyFunction` / `verifyWithScratch`:
///   - Full 64-bit decimal/hex (`0x`)/binary (`0b`)/`_`-separated integer literals (`arg0` lo32 + `arg1` hi32)
///   - Distinct unary lowering (`-x`, `!x`, `~x`) + integer/FP/SIMD binary ops + full multi-arg calls (`edgeArgs[]`)
///   - `if`/`else` diamonds with type-reconciled `opBlockParam` merges & counted/while loops with induction backedges
proven mod compiler.hir.hir_to_semir

use compiler.hir.hir_arena
use compiler.hir.hir_types
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir

/// Canonical typed `HirArena` -> `SemIR v2` lowerer (`proven`, zero heap allocations).
/// `sctx[0..9]` = `[instCnt, blkCnt, curBlk, edgeCnt, ov, curTerm, loopHdr, loopExit, envCnt]`.
pub struct HirToSemIr {
    private static fun parseDigit(_ c: u8, radix: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if c >= 48 && c <= 57 { return ((c - 48) as u64) < radix ? ((c - 48) as u64) : 99 }
        (radix == 16 && c >= 97 && c <= 102) ? ((c - 87) as u64) : ((radix == 16 && c >= 65 && c <= 70) ? ((c - 55) as u64) : 99)
    }
    private static fun detectRadix(_ src: Span<u8>, off: usize, len: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if len < 2 || off +% 1 >= src.count || src[off] != 48 { return 10 }
        (src[off +% 1] == 120 || src[off +% 1] == 88) ? 16 : ((src[off +% 1] == 98 || src[off +% 1] == 66) ? 2 : 10)
    }
    /// Parses decimal, hex (`0x`/`0X`), binary (`0b`/`0B`), and `_`-separated unsigned 64-bit integer literals.
    pub static fun parseIntU64(_ src: Span<u8>, off: usize, len: usize) -> u64
    spec { effects no_alloc } {
        if len == 0 || off > src.count || len > src.count - off { return 0 }
        let radix: u64 = HirToSemIr.detectRadix(src, off: off, len: len)
        var acc: u64 = 0
        for i in (radix != 10 ? 2 : 0)..(len <= 72 ? len : 72) {
            let c: u8 = src[off +% i]
            if c == 95 { continue }
            let d: u64 = HirToSemIr.parseDigit(c, radix: radix)
            if d == 99 { break }
            acc = (acc *% radix) +% d
        }
        acc
    }
    private static fun emit(words: inout Span<u64>, sctx: inout Span<u32>, op: u8, flags: u16, typeID: u32, arg0: u32, arg1: u32) -> u32
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        var cnt = Span<u32>(stack: 1)
        cnt[0] = sctx[0]
        let id: u32 = SemInstBuf.append(&words, &cnt, op: op, qualifiers: 0, flags: flags, typeID: typeID, arg0: arg0, arg1: arg1)
        if id == 0xFFFF_FFFF { sctx[4] = 1
            return 0 }
        sctx[0] = cnt[0]
        id
    }
    private static fun emitConstU64(words: inout Span<u64>, sctx: inout Span<u32>, typeID: u32, val: u64) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: typeID, arg0: (val & 0xFFFF_FFFF) as u32, arg1: ((val >> 32) & 0xFFFF_FFFF) as u32)
    }
    private static fun pushEdgeList(edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ vals: Span<u32>, count: usize) -> u32
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 && count < 4_096 && vals.count <= 2_000_000 } {
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        ec[0] = sctx[3]
        ov[0] = sctx[4]
        let sl: u32 = SemInstBuf.appendEdgeArgs(&edgeArgs, &ec, vals, count: count, &ov)
        sctx[3] = ec[0]
        sctx[4] = ov[0]
        sl
    }
    private static fun allocBlk(_ blocks: Span<u64>, sctx: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 } {
        let id: u32 = sctx[1]
        if (id as usize) >= blocks.count { sctx[4] = 1
            return 0 }
        sctx[1] = id +% 1
        id
    }
    private static fun switchBlk(blocks: inout Span<u64>, sctx: inout Span<u32>, nextBlk: u32)
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 } {
        var cnt = Span<u32>(stack: 1)
        cnt[0] = sctx[0]
        if (sctx[2] as usize) < blocks.count { let _e: bool = SemInstBuf.endBlock(&blocks, blockID: sctx[2] as usize, cnt) }
        sctx[2] = nextBlk
        sctx[5] = 0
        if (nextBlk as usize) < blocks.count { let _b: bool = SemInstBuf.beginBlock(&blocks, blockID: nextBlk as usize, cnt) }
    }
    private static fun bindEnv(env: inout Span<u32>, sctx: inout Span<u32>, defID: u32, ssaVal: u32, isSlot: u32)
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 } {
        if defID == 0 { return }
        let n: usize = (sctx[8] as usize) <= 64 ? (sctx[8] as usize) : 64
        for i in 0..n {
            let off: usize = i *% 3
            if off +% 2 < env.count && env[off] == defID { env[off +% 1] = ssaVal
                env[off +% 2] = isSlot
                return }
        }
        if n < 64 && (n *% 3) +% 2 < env.count { env[n *% 3] = defID
            env[(n *% 3) +% 1] = ssaVal
            env[(n *% 3) +% 2] = isSlot
            sctx[8] = (n +% 1) as u32 }
    }
    private static fun lookupEnv(_ env: Span<u32>, _ sctx: Span<u32>, defID: u32, outSlot: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires sctx.count >= 9 && outSlot.count >= 1 } {
        outSlot[0] = 0
        if defID == 0 { return 0xFFFF_FFFF }
        let n: usize = (sctx[8] as usize) <= 64 ? (sctx[8] as usize) : 64
        for i in 0..n {
            let off: usize = i *% 3
            if off +% 2 < env.count && env[off] == defID { outSlot[0] = env[off +% 2]
                return env[off +% 1] }
        }
        0xFFFF_FFFF
    }
    private static fun mapIcmpPred(_ tokOp: u32) -> u16
    spec { effects no_alloc, no_recursion } {
        tokOp == 48 ? SemOp.icmpEq : (tokOp == 49 ? SemOp.icmpNe : (tokOp == 45 ? SemOp.icmpLt : (tokOp == 50 ? SemOp.icmpLe : (tokOp == 46 ? SemOp.icmpGt : (tokOp == 51 ? SemOp.icmpGe : 0)))))
    }
    private static fun mapIntBinOp(_ tokOp: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        switch tokOp {
            case 52 { SemOp.opAddChecked } case 57 { SemOp.opAddWrap } case 53 { SemOp.opSubChecked }
            case 58 { SemOp.opSubWrap } case 54 { SemOp.opMulChecked } case 59 { SemOp.opMulWrap }
            case 55 { SemOp.opUdiv } case 65, 66 { SemOp.opBitAnd } case 67, 68 { SemOp.opOr }
            case 69 { SemOp.opBitXor } case 74 { SemOp.opShl } case 75 { SemOp.opLshr }
            default { SemOp.opAddWrap }
        }
    }
    private static fun emitBinaryOp(words: inout Span<u64>, sctx: inout Span<u32>, tokOp: u32, resTy: u32, lhsV: u32, rhsV: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let lTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: lhsV))
        let isFp: bool = lTy == HirTypePool.tyF32 || lTy == HirTypePool.tyF64
        let pred: u16 = HirToSemIr.mapIcmpPred(tokOp)
        if pred != 0 { return HirToSemIr.emit(&words, &sctx, op: isFp ? SemOp.opFcmp : SemOp.opIcmp, flags: pred, typeID: SemType.typeBool, arg0: lhsV, arg1: rhsV) }
        if lTy == HirTypePool.tySimd4F32 || lTy == HirTypePool.tySimd2F64 { return HirToSemIr.emit(&words, &sctx, op: lTy == HirTypePool.tySimd4F32 ? SemOp.opSimdF32x4 : SemOp.opSimdF64x2, flags: 1, typeID: lTy, arg0: lhsV, arg1: rhsV) }
        let fpOp: u8 = tokOp == 52 ? SemOp.opFadd : (tokOp == 53 ? SemOp.opFsub : (tokOp == 54 ? SemOp.opFmul : SemOp.opFdiv))
        HirToSemIr.emit(&words, &sctx, op: isFp ? fpOp : HirToSemIr.mapIntBinOp(tokOp), flags: 0, typeID: resTy != 0 ? resTy : lTy, arg0: lhsV, arg1: rhsV)
    }
    private static fun emitUnaryOp(words: inout Span<u64>, sctx: inout Span<u32>, tokOp: u32, effTy: u32, sub: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        if tokOp == 71 {
            let sTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: sub))
            return HirToSemIr.emit(&words, &sctx, op: SemOp.opIcmp, flags: SemOp.icmpEq, typeID: SemType.typeBool, arg0: sub, arg1: HirToSemIr.emitConstU64(&words, &sctx, typeID: sTy != 0 ? sTy : SemType.typeBool, val: 0))
        }
        if tokOp == 70 { return HirToSemIr.emit(&words, &sctx, op: SemOp.opBitXor, flags: 0, typeID: effTy, arg0: sub, arg1: HirToSemIr.emitConstU64(&words, &sctx, typeID: effTy, val: 0xFFFF_FFFF_FFFF_FFFF)) }
        tokOp == 53 ? HirToSemIr.emit(&words, &sctx, op: SemOp.opSubWrap, flags: 0, typeID: effTy, arg0: HirToSemIr.emitConstU64(&words, &sctx, typeID: effTy, val: 0), arg1: sub) : sub
    }
    private static fun lowerSimpleExpr(_ src: Span<u8>, _ hirNodes: Span<u32>, id: u32, words: inout Span<u64>, sctx: inout Span<u32>, _ env: Span<u32>) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let k: u32 = HirArena.kind(hirNodes, id)
        let effTy: u32 = HirArena.typeID(hirNodes, id) != 0 ? HirArena.typeID(hirNodes, id) : SemType.typeU64
        if k == HirKind.intLit { return HirToSemIr.emitConstU64(&words, &sctx, typeID: effTy, val: HirToSemIr.parseIntU64(src, off: HirArena.spanOff(hirNodes, id) as usize, len: HirArena.spanLen(hirNodes, id) as usize)) }
        if k == HirKind.boolLit { return HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: SemType.typeBool, arg0: HirArena.lhs(hirNodes, id) != 0 ? 1 : 0, arg1: 0) }
        if k == HirKind.nilLit || k == HirKind.strLit { return HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: effTy, arg0: 0, arg1: 0) }
        var slotBox = Span<u32>(stack: 1)
        let found: u32 = HirToSemIr.lookupEnv(env, sctx, defID: HirArena.defID(hirNodes, id), &slotBox)
        if found != 0xFFFF_FFFF { return slotBox[0] != 0 ? HirToSemIr.emit(&words, &sctx, op: SemOp.opSlotLoad, flags: 0, typeID: effTy, arg0: found, arg1: 0) : found }
        HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: effTy, arg0: 0, arg1: 0)
    }
    private static fun lowerCallExpr(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, effTy: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ env: Span<u32>, depth: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let calH: u32 = HirArena.lhs(hirNodes, id)
        let aOff = HirArena.rhs(hirNodes, id) as usize
        var loweredArgs = Span<u32>(stack: 32)
        var nArgs: usize = 0
        for i in 0..(HirArena.aux(hirNodes, id) as usize) {
            if aOff +% i >= hirExtra.count || nArgs >= 32 { break }
            loweredArgs[nArgs] = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: hirExtra[aOff +% i], &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            nArgs +%= 1
        }
        let calV: u32 = calH != 0 ? HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: calH, &words, &edgeArgs, &sctx, env, depth: depth +% 1) : (nArgs > 0 ? loweredArgs[0] : 0)
        let isInd: bool = calH != 0 && HirArena.kind(hirNodes, calH) == HirKind.closureExpr
        HirToSemIr.emit(&words, &sctx, op: isInd ? SemOp.opCallIndirect : SemOp.opCall, flags: 0, typeID: effTy, arg0: calV, arg1: nArgs > 0 ? HirToSemIr.pushEdgeList(&edgeArgs, &sctx, loweredArgs, count: nArgs) : 0)
    }
    private static fun lowerCallOrIndexExpr(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ env: Span<u32>, depth: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let k: u32 = HirArena.kind(hirNodes, id)
        let effTy: u32 = HirArena.typeID(hirNodes, id) != 0 ? HirArena.typeID(hirNodes, id) : SemType.typeU64
        if k == HirKind.callExpr { return HirToSemIr.lowerCallExpr(src, hirNodes, hirExtra, id: id, effTy: effTy, &words, &edgeArgs, &sctx, env, depth: depth) }
        if k == HirKind.indexExpr {
            let bV: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            return HirToSemIr.emit(&words, &sctx, op: SemOp.opLoadSpan, flags: 0, typeID: effTy, arg0: bV, arg1: HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.rhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1))
        }
        let inner: u32 = HirArena.lhs(hirNodes, id)
        inner != 0 ? HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: inner, &words, &edgeArgs, &sctx, env, depth: depth +% 1) : HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: effTy, arg0: 0, arg1: 0)
    }
    private static fun lowerExpr(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ env: Span<u32>, depth: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        if id == 0 || depth > 24 { return HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0) }
        let k: u32 = HirArena.kind(hirNodes, id)
        let ty: u32 = HirArena.typeID(hirNodes, id)
        if k >= HirKind.intLit && k <= HirKind.localRef { return HirToSemIr.lowerSimpleExpr(src, hirNodes, id: id, &words, &sctx, env) }
        if k == HirKind.binaryOp {
            let lv: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            let rv: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.rhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            return HirToSemIr.emitBinaryOp(&words, &sctx, tokOp: HirArena.aux(hirNodes, id), resTy: ty, lhsV: lv, rhsV: rv)
        }
        if k == HirKind.unaryOp || k == HirKind.castExpr {
            let sub: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            let effTy: u32 = ty != 0 ? ty : SemType.typeU64
            if k == HirKind.castExpr { return HirToSemIr.emit(&words, &sctx, op: SemOp.opZext, flags: 0, typeID: effTy, arg0: sub, arg1: 0) }
            return HirToSemIr.emitUnaryOp(&words, &sctx, tokOp: HirArena.aux(hirNodes, id), effTy: effTy, sub: sub)
        }
        HirToSemIr.lowerCallOrIndexExpr(src, hirNodes, hirExtra, id: id, &words, &edgeArgs, &sctx, env, depth: depth)
    }
    private static fun snapshotEnv(_ env: Span<u32>, nTrack: usize, outVals: inout Span<u32>, dstOff: usize)
    spec { effects no_alloc } {
        for i in 0..nTrack { if dstOff +% i < outVals.count && (i *% 3) +% 1 < env.count { outVals[dstOff +% i] = env[(i *% 3) +% 1] } }
    }
    private static fun restoreEnv(env: inout Span<u32>, nTrack: usize, _ vals: Span<u32>, srcOff: usize)
    spec { effects no_alloc } {
        for i in 0..nTrack { if srcOff +% i < vals.count && (i *% 3) +% 1 < env.count { env[(i *% 3) +% 1] = vals[srcOff +% i] } }
    }
    private static fun coerceArmVal(valId: u32, targetTy: u32, words: inout Span<u64>, sctx: inout Span<u32>) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let curTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: valId))
        (curTy == targetTy || targetTy == 0) ? valId : HirToSemIr.emit(&words, &sctx, op: SemOp.opZext, flags: 0, typeID: targetTy, arg0: valId, arg1: 0)
    }
    private static fun alignArmEnvTypes(_ preVals: Span<u32>, nTrack: usize, words: inout Span<u64>, sctx: inout Span<u32>, env: inout Span<u32>)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 && nTrack <= 32 } {
        for i in 0..nTrack {
            if (i *% 3) +% 2 >= env.count || env[(i *% 3) +% 2] != 0 { continue }
            let wantTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: preVals[i]))
            let curV: u32 = env[(i *% 3) +% 1]
            if curV != preVals[i] { env[(i *% 3) +% 1] = HirToSemIr.coerceArmVal(valId: curV, targetTy: wantTy, &words, &sctx) }
        }
    }
    private static fun mergeIfBlockParams(_ snap: Span<u32>, nTrack: usize, mergeBlk: u32, thenBrID: u32, elseBrID: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>)
    spec { effects no_alloc; requires snap.count >= 96 && sctx.count >= 9 && words.count <= 2_000_000 && nTrack <= 32 } {
        var tArgs = Span<u32>(stack: 32)
        var eArgs = Span<u32>(stack: 32)
        var pCnt: usize = 0
        for i in 0..nTrack {
            if (i *% 3) +% 2 < env.count && env[(i *% 3) +% 2] != 0 { continue }
            let tv: u32 = snap[32 +% i]
            let ev: u32 = snap[64 +% i]
            if tv != ev {
                let bp: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBlockParam, flags: 0, typeID: SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: tv)), arg0: pCnt as u32, arg1: mergeBlk)
                tArgs[pCnt] = tv
                eArgs[pCnt] = ev
                pCnt +%= 1
                env[(i *% 3) +% 1] = bp
            }
        }
        if pCnt > 0 {
            let _pt: bool = SemInstBuf.patchArgs(&words, id: thenBrID, arg0: mergeBlk, arg1: HirToSemIr.pushEdgeList(&edgeArgs, &sctx, tArgs, count: pCnt))
            let _pe: bool = SemInstBuf.patchArgs(&words, id: elseBrID, arg0: mergeBlk, arg1: HirToSemIr.pushEdgeList(&edgeArgs, &sctx, eArgs, count: pCnt))
        }
    }
    private static fun finishIfMerge(thFalls: bool, elFalls: bool, _ snap: Span<u32>, nTrack: usize, mergeBlk: u32, thenBrID: u32, elseBrID: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>)
    spec { effects no_alloc; requires snap.count >= 96 && sctx.count >= 9 && words.count <= 2_000_000 && nTrack <= 32 } {
        if thFalls && elFalls { HirToSemIr.mergeIfBlockParams(snap, nTrack: nTrack, mergeBlk: mergeBlk, thenBrID: thenBrID, elseBrID: elseBrID, &words, &edgeArgs, &sctx, &env) }
        else if thFalls { HirToSemIr.restoreEnv(&env, nTrack: nTrack, snap, srcOff: 32) }
        else if elFalls { HirToSemIr.restoreEnv(&env, nTrack: nTrack, snap, srcOff: 64) }
        else { let _tr: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opTrap, flags: 0, typeID: SemType.typeVoid, arg0: 0, arg1: 0)
            sctx[5] = 1 }
    }
    private static fun lowerIfHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let nTrack: usize = (sctx[8] as usize) <= 32 ? (sctx[8] as usize) : 32
        var snap = Span<u32>(stack: 96)
        HirToSemIr.snapshotEnv(env, nTrack: nTrack, &snap, dstOff: 0)
        let condV: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
        let pOff = HirArena.rhs(hirNodes, id) as usize
        let thenBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let elseBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let mergeBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let _cb: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opCondBr, flags: 0, typeID: SemType.typeVoid, arg0: condV, arg1: (thenBlk < 65_536 && elseBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: thenBlk, elseBlk: elseBlk) : 0)
        sctx[5] = 1
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: thenBlk)
        if pOff < hirExtra.count && hirExtra[pOff] != 0 { HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: hirExtra[pOff], &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1) }
        let thFalls: bool = sctx[5] == 0
        if thFalls { HirToSemIr.alignArmEnvTypes(snap, nTrack: nTrack, &words, &sctx, &env) }
        HirToSemIr.snapshotEnv(env, nTrack: nTrack, &snap, dstOff: 32)
        let thenBrID: u32 = thFalls ? HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: mergeBlk, arg1: 0) : 0
        HirToSemIr.restoreEnv(&env, nTrack: nTrack, snap, srcOff: 0)
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: elseBlk)
        if pOff +% 1 < hirExtra.count && hirExtra[pOff +% 1] != 0 { HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: hirExtra[pOff +% 1], &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1) }
        let elFalls: bool = sctx[5] == 0
        if elFalls { HirToSemIr.alignArmEnvTypes(snap, nTrack: nTrack, &words, &sctx, &env) }
        HirToSemIr.snapshotEnv(env, nTrack: nTrack, &snap, dstOff: 64)
        let elseBrID: u32 = elFalls ? HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: mergeBlk, arg1: 0) : 0
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: mergeBlk)
        HirToSemIr.finishIfMerge(thFalls: thFalls, elFalls: elFalls, snap, nTrack: nTrack, mergeBlk: mergeBlk, thenBrID: thenBrID, elseBrID: elseBrID, &words, &edgeArgs, &sctx, &env)
    }
    private static fun enterLoopHeader(isRange: bool, initV: u32, hdrBlk: u32, _ preVals: Span<u32>, nTrack: usize, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, hdrBps: inout Span<u32>) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 && nTrack <= 16 && hdrBps.count >= 16 } {
        var args = Span<u32>(stack: 17)
        var nArgs: usize = isRange ? 1 : 0
        if isRange { args[0] = initV }
        for i in 0..nTrack { if (i *% 3) +% 2 < env.count && env[(i *% 3) +% 2] == 0 { args[nArgs] = preVals[i]
            nArgs +%= 1 } }
        let _j0: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: nArgs > 0 ? HirToSemIr.pushEdgeList(&edgeArgs, &sctx, args, count: nArgs) : 0)
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: hdrBlk)
        let bpI: u32 = isRange ? HirToSemIr.emit(&words, &sctx, op: SemOp.opBlockParam, flags: 0, typeID: SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: initV)), arg0: 0, arg1: hdrBlk) : 0
        var pIdx: u32 = isRange ? 1 : 0
        for i in 0..nTrack {
            if (i *% 3) +% 2 < env.count && env[(i *% 3) +% 2] == 0 {
                let bp: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBlockParam, flags: 0, typeID: SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: preVals[i])), arg0: pIdx, arg1: hdrBlk)
                hdrBps[i] = bp
                env[(i *% 3) +% 1] = bp
                pIdx +%= 1
            } else { hdrBps[i] = preVals[i] }
        }
        bpI
    }
    private static fun emitLoopBackedge(isRange: bool, bpI: u32, initV: u32, hdrBlk: u32, _ preVals: Span<u32>, nTrack: usize, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 && nTrack <= 16 } {
        if sctx[5] != 0 { return }
        HirToSemIr.alignArmEnvTypes(preVals, nTrack: nTrack, &words, &sctx, &env)
        var bArgs = Span<u32>(stack: 17)
        var nArgs: usize = 0
        if isRange {
            let iTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: initV))
            bArgs[0] = HirToSemIr.emit(&words, &sctx, op: SemOp.opAddChecked, flags: 0, typeID: iTy, arg0: bpI, arg1: HirToSemIr.emit(&words, &sctx, op: SemOp.opConst, flags: 0, typeID: iTy, arg0: 1, arg1: 0))
            nArgs = 1
        }
        for i in 0..nTrack { if (i *% 3) +% 2 < env.count && env[(i *% 3) +% 2] == 0 { bArgs[nArgs] = env[(i *% 3) +% 1]
            nArgs +%= 1 } }
        let _bk: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: nArgs > 0 ? HirToSemIr.pushEdgeList(&edgeArgs, &sctx, bArgs, count: nArgs) : 0)
    }
    private static fun lowerLoopHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let mode: u32 = HirArena.aux(hirNodes, id)
        let hdrNode: u32 = HirArena.lhs(hirNodes, id)
        let isRange: bool = (mode == HirKind.loopRangeExcl || mode == HirKind.loopRangeIncl) && HirArena.kind(hirNodes, hdrNode) == HirKind.rangePat
        let nTrack: usize = (sctx[8] as usize) <= 16 ? (sctx[8] as usize) : 16
        var preVals = Span<u32>(stack: 16)
        var hdrBps = Span<u32>(stack: 16)
        HirToSemIr.snapshotEnv(env, nTrack: nTrack, &preVals, dstOff: 0)
        let hdrBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let bodyBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let exitBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        let initV: u32 = isRange ? HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, hdrNode), &words, &edgeArgs, &sctx, env, depth: depth +% 1) : 0
        let endV: u32 = isRange ? HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.rhs(hirNodes, hdrNode), &words, &edgeArgs, &sctx, env, depth: depth +% 1) : 0
        let bpI: u32 = HirToSemIr.enterLoopHeader(isRange: isRange, initV: initV, hdrBlk: hdrBlk, preVals, nTrack: nTrack, &words, &blocks, &edgeArgs, &sctx, &env, &hdrBps)
        if isRange { HirToSemIr.bindEnv(&env, &sctx, defID: HirArena.defID(hirNodes, id), ssaVal: bpI, isSlot: 0) }
        let condV: u32 = isRange ? HirToSemIr.emit(&words, &sctx, op: SemOp.opIcmp, flags: mode == HirKind.loopRangeIncl ? SemOp.icmpLe : SemOp.icmpLt, typeID: SemType.typeBool, arg0: bpI, arg1: endV) : HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: hdrNode, &words, &edgeArgs, &sctx, env, depth: depth +% 1)
        let _cb: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opCondBr, flags: 0, typeID: SemType.typeVoid, arg0: condV, arg1: (bodyBlk < 65_536 && exitBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: bodyBlk, elseBlk: exitBlk) : 0)
        let svH: u32 = sctx[6]
        let svE: u32 = sctx[7]
        sctx[6] = hdrBlk
        sctx[7] = exitBlk
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: bodyBlk)
        HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: HirArena.rhs(hirNodes, id), &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1)
        HirToSemIr.emitLoopBackedge(isRange: isRange, bpI: bpI, initV: initV, hdrBlk: hdrBlk, preVals, nTrack: nTrack, &words, &edgeArgs, &sctx, &env)
        sctx[6] = svH
        sctx[7] = svE
        HirToSemIr.restoreEnv(&env, nTrack: nTrack, hdrBps, srcOff: 0)
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: exitBlk)
    }
    private static fun emitSwitchPatCond(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, scrutV: u32, patH: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ env: Span<u32>, depth: u32) -> u32
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        if HirArena.kind(hirNodes, patH) == HirKind.rangePat {
            let loV: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, patH), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            let hiV: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.rhs(hirNodes, patH), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
            let cGe: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opIcmp, flags: SemOp.icmpGe, typeID: SemType.typeBool, arg0: scrutV, arg1: loV)
            let cHi: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opIcmp, flags: HirArena.aux(hirNodes, patH) != 0 ? SemOp.icmpLe : SemOp.icmpLt, typeID: SemType.typeBool, arg0: scrutV, arg1: hiV)
            return HirToSemIr.emit(&words, &sctx, op: SemOp.opBitAnd, flags: 0, typeID: SemType.typeBool, arg0: cGe, arg1: cHi)
        }
        HirToSemIr.emit(&words, &sctx, op: SemOp.opIcmp, flags: SemOp.icmpEq, typeID: SemType.typeBool, arg0: scrutV, arg1: HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: patH, &words, &edgeArgs, &sctx, env, depth: depth +% 1))
    }
    private static fun lowerSwitchHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let scrutV: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.lhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
        let aOff = HirArena.rhs(hirNodes, id) as usize
        let exitBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
        for i in 0..(HirArena.aux(hirNodes, id) as usize) {
            if aOff +% i >= hirExtra.count || sctx[5] != 0 { break }
            let armH: u32 = hirExtra[aOff +% i]
            let patH: u32 = HirArena.lhs(hirNodes, armH)
            if patH == 0 {
                HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: HirArena.rhs(hirNodes, armH), &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1)
                if sctx[5] == 0 { let _jd: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: exitBlk, arg1: 0)
                    sctx[5] = 1 }
                break
            }
            let armBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
            let nextBlk: u32 = HirToSemIr.allocBlk(blocks, &sctx)
            let condV: u32 = HirToSemIr.emitSwitchPatCond(src, hirNodes, hirExtra, scrutV: scrutV, patH: patH, &words, &edgeArgs, &sctx, env, depth: depth)
            let _cb: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opCondBr, flags: 0, typeID: SemType.typeVoid, arg0: condV, arg1: (armBlk < 65_536 && nextBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: armBlk, elseBlk: nextBlk) : 0)
            HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: armBlk)
            HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: HirArena.rhs(hirNodes, armH), &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1)
            if sctx[5] == 0 { let _je: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: exitBlk, arg1: 0) }
            HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: nextBlk)
        }
        if sctx[5] == 0 { let _jf: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: exitBlk, arg1: 0) }
        HirToSemIr.switchBlk(&blocks, &sctx, nextBlk: exitBlk)
    }
    private static fun lowerBindOrAssignHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let k: u32 = HirArena.kind(hirNodes, id)
        let rv: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: HirArena.rhs(hirNodes, id), &words, &edgeArgs, &sctx, env, depth: depth +% 1)
        if k == HirKind.assign {
            let dID: u32 = HirArena.defID(hirNodes, HirArena.lhs(hirNodes, id))
            var slotBox = Span<u32>(stack: 1)
            let curV: u32 = HirToSemIr.lookupEnv(env, sctx, defID: dID, &slotBox)
            if curV != 0xFFFF_FFFF && slotBox[0] != 0 { let _st: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opSlotStore, flags: 0, typeID: SemType.typeVoid, arg0: curV, arg1: rv) }
            else { HirToSemIr.bindEnv(&env, &sctx, defID: dID, ssaVal: rv, isSlot: 0) }
            return
        }
        let coercedRv: u32 = HirToSemIr.coerceArmVal(valId: rv, targetTy: HirArena.typeID(hirNodes, id), &words, &sctx)
        if k == HirKind.varBinding && (HirArena.flags(hirNodes, id) & 1) != 0 {
            let slot: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opSlotAlloc, flags: 0, typeID: SemType.typeU64, arg0: 8, arg1: 3)
            let _st: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opSlotStore, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: coercedRv)
            HirToSemIr.bindEnv(&env, &sctx, defID: HirArena.defID(hirNodes, id), ssaVal: slot, isSlot: 1)
        } else { HirToSemIr.bindEnv(&env, &sctx, defID: HirArena.defID(hirNodes, id), ssaVal: coercedRv, isSlot: 0) }
    }
    private static fun lowerExitOrJumpHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, _ env: Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        let k: u32 = HirArena.kind(hirNodes, id)
        if k == HirKind.returnStmt || k == HirKind.throwStmt {
            let exprH: u32 = HirArena.lhs(hirNodes, id)
            let rv: u32 = exprH != 0 ? HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: exprH, &words, &edgeArgs, &sctx, env, depth: depth +% 1) : 0xFFFF_FFFF
            let _ex: u32 = HirToSemIr.emit(&words, &sctx, op: k == HirKind.throwStmt ? SemOp.opThrow : SemOp.opRet, flags: 0, typeID: exprH != 0 ? SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: rv)) : SemType.typeVoid, arg0: rv, arg1: 0)
            sctx[5] = 1
            return
        }
        if k == HirKind.breakStmt || k == HirKind.continueStmt {
            let tgt: u32 = k == HirKind.breakStmt ? sctx[7] : sctx[6]
            if tgt != 0xFFFF_FFFF { let _jb: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opBranch, flags: 0, typeID: SemType.typeVoid, arg0: tgt, arg1: 0)
                sctx[5] = 1 }
            return
        }
        let _ignored: u32 = HirToSemIr.lowerExpr(src, hirNodes, hirExtra, id: id, &words, &edgeArgs, &sctx, env, depth: depth +% 1)
    }
    private static fun lowerStmtHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, id: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        if sctx[5] != 0 || depth > 24 { return }
        let k: u32 = HirArena.kind(hirNodes, id)
        if k == HirKind.letBinding || k == HirKind.varBinding || k == HirKind.assign { HirToSemIr.lowerBindOrAssignHir(src, hirNodes, hirExtra, id: id, &words, &edgeArgs, &sctx, &env, depth: depth) }
        else if k == HirKind.ifBranch { HirToSemIr.lowerIfHir(src, hirNodes, hirExtra, id: id, &words, &blocks, &edgeArgs, &sctx, &env, depth: depth) }
        else if k == HirKind.loopStmt { HirToSemIr.lowerLoopHir(src, hirNodes, hirExtra, id: id, &words, &blocks, &edgeArgs, &sctx, &env, depth: depth) }
        else if k == HirKind.switchStmt { HirToSemIr.lowerSwitchHir(src, hirNodes, hirExtra, id: id, &words, &blocks, &edgeArgs, &sctx, &env, depth: depth) }
        else { HirToSemIr.lowerExitOrJumpHir(src, hirNodes, hirExtra, id: id, &words, &edgeArgs, &sctx, env, depth: depth) }
    }
    private static fun lowerBlockHir(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, blkID: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, sctx: inout Span<u32>, env: inout Span<u32>, depth: u32)
    spec { effects no_alloc; requires sctx.count >= 9 && words.count <= 2_000_000 } {
        if blkID == 0 || depth > 24 { return }
        let off = HirArena.lhs(hirNodes, blkID) as usize
        for i in 0..(HirArena.rhs(hirNodes, blkID) as usize) {
            if off +% i >= hirExtra.count || sctx[4] != 0 || sctx[5] != 0 { break }
            HirToSemIr.lowerStmtHir(src, hirNodes, hirExtra, id: hirExtra[off +% i], &words, &blocks, &edgeArgs, &sctx, &env, depth: depth +% 1)
        }
    }
    /// Lowers a typed `HirKind.fnDecl` into verifier-certified `SemIR v2` (`words`, `blocks`, `edgeArgs`).
    /// Writes `[instCount, blockCount, edgeCount, overflow]` into `outCounts[0..4]`. Returns `instCount`.
    pub static fun lowerFunction(_ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, _ defs: Span<u32>, fnHir: u32, words: inout Span<u64>, blocks: inout Span<u64>, edgeArgs: inout Span<u32>, outCounts: inout Span<u32>) -> u32
    spec { effects no_alloc; requires outCounts.count >= 4 && words.count <= 2_000_000 && blocks.count >= 1 } {
        var sctx = Span<u32>(stack: 9)
        for i in 0..9 { sctx[i] = 0 }
        sctx[1] = 1
        sctx[6] = 0xFFFF_FFFF
        sctx[7] = 0xFFFF_FFFF
        var cnt0 = Span<u32>(stack: 1)
        cnt0[0] = 0
        let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt0)
        var env = Span<u32>(stack: 192)
        let fnDef: u32 = HirArena.defID(hirNodes, fnHir)
        for i in 0..(HirArena.lhs(hirNodes, fnHir) as usize) {
            let pDef: u32 = fnDef +% 1 +% (i as u32)
            let pTy: u32 = HirDefTable.defTypeID(defs, pDef)
            HirToSemIr.bindEnv(&env, &sctx, defID: pDef, ssaVal: HirToSemIr.emit(&words, &sctx, op: SemOp.opParam, flags: 0, typeID: pTy != 0 ? pTy : SemType.typeU64, arg0: i as u32, arg1: 0), isSlot: 0)
        }
        HirToSemIr.lowerBlockHir(src, hirNodes, hirExtra, blkID: HirArena.rhs(hirNodes, fnHir), &words, &blocks, &edgeArgs, &sctx, &env, depth: 0)
        if sctx[5] == 0 { let _fr: u32 = HirToSemIr.emit(&words, &sctx, op: SemOp.opRet, flags: 0, typeID: SemType.typeVoid, arg0: 0xFFFF_FFFF, arg1: 0) }
        cnt0[0] = sctx[0]
        if (sctx[2] as usize) < blocks.count { let _el: bool = SemInstBuf.endBlock(&blocks, blockID: sctx[2] as usize, cnt0) }
        outCounts[0] = sctx[0]
        outCounts[1] = sctx[1]
        outCounts[2] = sctx[3]
        outCounts[3] = sctx[4]
        sctx[0]
    }
}

test "HirToSemIr parses 64-bit hex/bin/underscore literals and lowers FP HIR to verified SemIR v2" {
    expect(HirToSemIr.parseIntU64(b"0x1_0000_0001", off: 0, len: 13) == 0x1_0000_0001 && HirToSemIr.parseIntU64(b"0b1010_0101", off: 0, len: 11) == 0xA5 && HirToSemIr.parseIntU64(b"42_000", off: 0, len: 6) == 42_000)
    var hn = Span<u32>(stack: 96)
    var he = Span<u32>(stack: 16)
    var hst = Span<u32>(stack: 4)
    HirArena.initState(&hst)
    var defs = Span<u32>(stack: 32)
    var dCnt = Span<u32>(stack: 1)
    HirDefTable.initDefs(&dCnt)
    let fD: u32 = HirDefTable.addDef(&defs, &dCnt, kind: HirDefTable.defFn, flags: 0, nameHash: 1, typeID: HirTypePool.tyF64, spanOff: 0)
    let p0: u32 = HirDefTable.addDef(&defs, &dCnt, kind: HirDefTable.defParam, flags: 0, nameHash: 2, typeID: HirTypePool.tyF64, spanOff: 0)
    let r0: u32 = HirArena.alloc(&hn, &hst, kind: HirKind.localRef, flags: 0, typeID: HirTypePool.tyF64, spanOff: 0, spanLen: 1, lhs: 0, rhs: 0, aux: 2, defID: p0)
    let addH: u32 = HirArena.alloc(&hn, &hst, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyF64, spanOff: 0, spanLen: 1, lhs: r0, rhs: r0, aux: 52, defID: 0)
    let _pe: bool = HirArena.pushExtra(&he, &hst, HirArena.alloc(&hn, &hst, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: 0, spanLen: 1, lhs: addH, rhs: 0, aux: 0, defID: 0))
    let blkH: u32 = HirArena.alloc(&hn, &hst, kind: HirKind.block, flags: 0, typeID: HirTypePool.tyVoid, spanOff: 0, spanLen: 1, lhs: 0, rhs: 1, aux: 0, defID: 0)
    let fnH: u32 = HirArena.alloc(&hn, &hst, kind: HirKind.fnDecl, flags: 0, typeID: HirTypePool.tyF64, spanOff: 0, spanLen: 1, lhs: 1, rhs: blkH, aux: 0, defID: fD)
    var words = Span<u64>(stack: 32)
    var blks = Span<u64>(stack: 8)
    var edges = Span<u32>(stack: 8)
    var outC = Span<u32>(stack: 4)
    var epb = Span<u32>(stack: 1)
    var diag = Span<u32>(stack: 2)
    expect(HirToSemIr.lowerFunction(b"x", hn, he, defs, fnHir: fnH, &words, &blks, &edges, &outC) == 3 && SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: 1)) == SemOp.opFadd)
    expect(SemIrVerifier.verifyFunction(words, nInst: 3, blks, blockCount: 1, edges, epb[0..0], &diag) == SemIrVerifier.diagOk)
}
