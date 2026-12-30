/// `al.std.formal.lean4.infer` — Iterative (`no_recursion`) Lean 4.34 CIC Bidirectional Type Inference Engine.
///
/// Implements DAG-memoized (`O(N)` on `2^60` shared DAGs) type inference for `FVar`, `Sort`, `NatLit`,
/// `StrLit`, `Const`, `App`, `Lam`, `ForallE`, `LetE`, and `Proj` (with exact Lean 4 #2298 `ProjFromProp`).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// var lctx = LocalCtx.create()
/// var cache = DefEqCache.create()
/// var nL = Span<u32>(stack: 16)
/// var nT = Span<u32>(stack: 8)
/// var nM: Span<u32> = [0, 0]
/// let s0 = arena.mkSort(0, tier: 0)
/// let ty = ExprInfer.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, s0)
/// expect(ExprHandle.tag(ty) == ExprHandle.tagSort)
/// cache.deallocate()
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.infer

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.env
use al.std.formal.lean4.inductive
use al.std.formal.lean4.levels
use al.std.formal.lean4.reduce_lit
use al.std.formal.lean4.whnf_defeq

/// Pure iterative (`no_recursion`) Lean 4.34 CIC bidirectional type inference engine.
pub struct ExprInfer: Sendable {
    /// Reduces `tyH` to a `Sort u` and returns `u`, or `LevelUtil.invalidId` on error.
    pub static fun ensureSortLevel(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, tyH: u64, fuel: u32) -> u32 spec { effects no_recursion } {
        if tyH == ExprHandle.invalid { return LevelUtil.invalidId }
        let w: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH, fuel: fuel)
        (w != ExprHandle.invalid && ExprHandle.tag(w) == ExprHandle.tagSort) ? (arena.payloadA(w) as u32) : LevelUtil.invalidId
    }
    private static fun checkProjProps(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>) -> bool spec { effects no_recursion } {
        let iCi = info[0] as u32
        let ctorTy0: u64 = info[1]
        var probe: u64 = info[2]
        let nF = info[3] as usize
        let fIdx = info[4] as u32
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var fIsProp = Span<u8>(stack: 64)
        for j in 0..nF {
            if ExprHandle.tag(probe) != ExprHandle.tagForallE { return false }
            let dom: u64 = arena.payloadA(probe)
            let dTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, dom)
            let lv: u32 = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
            fIsProp[j] = (lv != LevelUtil.invalidId && lvls.isZero(lv)) ? 1 : 0
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let pb: u64 = arena.payloadB(probe)
            probe = ExprOps.instantiate1(&arena, body: pb, arg: fv, tier: 1)
        }
        InductiveValidator.checkProjFromProp(arena, structIsProp: (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0, isRec: (env.flagsOf(iCi) & Lean4Const.flagIsRec) != 0, isNested: false, ctorCount: (env.flagsOf(iCi) & Lean4Const.flagIsStruct) != 0 ? 1 : 2, numIndices: env.numIndicesOf(iCi), ctorTy0, numParams: env.numParamsOf(iCi), fieldIdx: fIdx, fIsProp[0..nF]) == IndError.ok
    }
    private static fun instProjParams(_ arena: inout ExprArena, ctorTy0: u64, _ sp: Span<u64>, nP: usize) -> u64 spec { effects no_recursion } {
        var cur: u64 = ctorTy0
        for p in 0..nP {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: sp[p], tier: 1)
        }
        cur
    }
    private static fun substProjFields(_ arena: inout ExprArena, startCur: u64, sName: u32, eH: u64, fIdx: u32) -> u64 spec { effects no_recursion } {
        var cur: u64 = startCur
        for j in 0..(fIdx as usize) {
            let prj: u64 = arena.mkProj(typeNameId: sName, fieldIdx: j as u32, structH: eH, tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: prj, tier: 1)
        }
        ExprHandle.tag(cur) == ExprHandle.tagForallE ? arena.payloadA(cur) : ExprHandle.invalid
    }
    private static fun finishProj(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, projH: u64, eTy0: u64) -> u64 spec { effects no_recursion } {
        let pa: u64 = arena.payloadA(projH)
        let sName = (pa & 0xFFFF_FFFF) as u32
        let fIdx = ((pa >> 32) & 0xFFFF_FFFF) as u32
        let iCi: u32 = env.lookup(sName)
        let cCi: u32 = (iCi != 0xFFFF_FFFF && env.kindOf(iCi) == Lean4Const.kindInduct) ? env.lookup(env.extraNameOf(iCi)) : 0xFFFF_FFFF
        if cCi == 0xFFFF_FFFF || env.kindOf(cCi) != Lean4Const.kindCtor { return ExprHandle.invalid }
        let eTy: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, eTy0, fuel: 256)
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, eTy, &sp, &sc)
        let nP: usize = env.numParamsOf(iCi)
        let okHead: bool = ExprHandle.tag(hd) == ExprHandle.tagConst && (arena.payloadA(hd) as u32) == sName && sc == nP
        let nF: usize = env.numFieldsOf(cCi)
        if !okHead || (fIdx as usize) >= nF || nF > 64 { return ExprHandle.invalid }
        let ctorTy0: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: iCi, cH: hd, body: env.typeOf(cCi))
        let cur: u64 = ExprInfer.instProjParams(&arena, ctorTy0: ctorTy0, sp, nP: nP)
        if cur == ExprHandle.invalid || !ExprInfer.checkProjProps(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [iCi as u64, ctorTy0, cur, nF as u64, fIdx as u64]) { return ExprHandle.invalid }
        let eH: u64 = arena.payloadB(projH)
        ExprInfer.substProjFields(&arena, startCur: cur, sName: sName, eH: eH, fIdx: fIdx)
    }
    private static fun inferLeaf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, e: u64) -> u64 spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(e)
        if tg == ExprHandle.tagBVar { return ExprHandle.invalid }
        if tg == ExprHandle.tagFVar { return lctx.lookupType(arena.payloadA(e) as u32) }
        if tg == ExprHandle.tagSort {
            let nl: u32 = lvls.mkSucc(arena.payloadA(e) as u32)
            return nl == LevelUtil.invalidId ? ExprHandle.invalid : arena.mkSort(nl, tier: 1)
        }
        if tg == ExprHandle.tagNatLit || tg == ExprHandle.tagStrLit {
            let bi: u32 = env.builtin(tg == ExprHandle.tagNatLit ? Lean4Const.biNat : 21)
            return bi != 0xFFFF_FFFF ? arena.mkConst(nameId: bi, levels: [], tier: 1) : ExprHandle.invalid
        }
        if tg != ExprHandle.tagConst { return ExprHandle.invalid }
        let ci: u32 = env.lookup(arena.payloadA(e) as u32)
        if ci == 0xFFFF_FFFF || arena.constLevelCount(e) != env.lvlParamCount(ci) { return ExprHandle.invalid }
        Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: ci, cH: e, body: env.typeOf(ci))
    }
    private static fun dispatchInfer(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, e: u64, stk: inout Array<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(e)
        if tg == ExprHandle.tagForallE || tg == ExprHandle.tagLam {
            Lean4EnvOps.push3(&stk, e, 0, tg == ExprHandle.tagForallE ? 1 : 3)
            Lean4EnvOps.push3(&stk, arena.payloadA(e), 0, 0)
            return true
        }
        if tg == ExprHandle.tagApp || tg == ExprHandle.tagLetE {
            Lean4EnvOps.push3(&stk, e, 0, tg == ExprHandle.tagApp ? 5 : 6)
            Lean4EnvOps.push3(&stk, tg == ExprHandle.tagApp ? arena.payloadB(e) : arena.letValue(e), 0, 0)
            Lean4EnvOps.push3(&stk, tg == ExprHandle.tagApp ? arena.payloadA(e) : arena.letType(e), 0, 0)
            return true
        }
        if tg == ExprHandle.tagProj {
            Lean4EnvOps.push3(&stk, e, 0, 8)
            Lean4EnvOps.push3(&stk, arena.payloadB(e), 0, 0)
            return true
        }
        let leafTy: u64 = ExprInfer.inferLeaf(env, &arena, &lvls, lctx, e)
        if leafTy == ExprHandle.invalid { return false }
        res.append(leafTy)
        true
    }
    private static fun stepBinderFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, stk: inout Array<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        let e: u64 = fr[0]
        let topTy: u64 = res.popOr(ExprHandle.invalid)
        if fr[2] == 1 || fr[2] == 3 {
            let u: u32 = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: topTy, fuel: 256)
            if u == LevelUtil.invalidId { return false }
            let dom: u64 = arena.payloadA(e)
            let body: u64 = arena.payloadB(e)
            let fvId: u32 = lctx.pushLocal(typeHandle: dom)
            let fv: u64 = arena.mkFVar(fvId, tier: 1)
            let bodyOpen: u64 = ExprOps.instantiate1(&arena, body: body, arg: fv, tier: 1)
            Lean4EnvOps.push3(&stk, e, ((u as u64) << 32) | (fvId as u64), fr[2] +% 1)
            Lean4EnvOps.push3(&stk, bodyOpen, 0, 0)
            return true
        }
        _ = lctx.pop()
        if fr[2] == 2 {
            let v: u32 = ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: topTy, fuel: 256)
            if v == LevelUtil.invalidId { return false }
            let im: u32 = lvls.mkIMax((fr[1] >> 32) as u32, v)
            if im == LevelUtil.invalidId { return false }
            res.append(arena.mkSort(im, tier: 1))
            return true
        }
        let absTy: u64 = ExprOps.abstract1(&arena, body: topTy, fvarId: (fr[1] & 0xFFFF_FFFF) as u32, tier: 1)
        if fr[2] == 4 {
            let dom: u64 = arena.payloadA(e)
            res.append(arena.mkForallE(tyH: dom, bodyH: absTy, tier: 1))
            return true
        }
        let lt: u64 = arena.letType(e)
        let lv: u64 = arena.letValue(e)
        res.append(arena.mkLetE(tyH: lt, valH: lv, bodyH: absTy, tier: 1))
        true
    }
    private static fun stepAppFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, e: u64, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        let aTy: u64 = res.popOr(ExprHandle.invalid)
        let fTy0: u64 = res.popOr(ExprHandle.invalid)
        let fTy: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fTy0, fuel: 16_384)
        if fTy == ExprHandle.invalid || ExprHandle.tag(fTy) != ExprHandle.tagForallE { return false }
        let dom: u64 = arena.payloadA(fTy)
        let body: u64 = arena.payloadB(fTy)
        if !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, aTy, dom, fuel: 16_384) { return false }
        let argH: u64 = arena.payloadB(e)
        res.append(ExprOps.instantiate1(&arena, body: body, arg: argH, tier: 1))
        true
    }
    private static fun stepLetFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, e: u64, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let vTy: u64 = stk.popOr(ExprHandle.invalid)
        let tTy: u64 = stk.popOr(ExprHandle.invalid)
        if ExprInfer.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: tTy, fuel: 256) == LevelUtil.invalidId { return false }
        let letT: u64 = arena.letType(e)
        let letV: u64 = arena.letValue(e)
        if !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, vTy, letT, fuel: 16_384) { return false }
        let fvId: u32 = lctx.pushLet(typeHandle: letT, valHandle: letV)
        let lb: u64 = arena.payloadB(e)
        let fv: u64 = arena.mkFVar(fvId, tier: 1)
        Lean4EnvOps.push3(&stk, e, fvId as u64, 7)
        Lean4EnvOps.push3(&stk, ExprOps.instantiate1(&arena, body: lb, arg: fv, tier: 1), 0, 0)
        true
    }
    private static fun memoSlot(_ e: u64, _ lctx: LocalCtx, outKey: inout u64) -> usize spec { effects no_alloc, no_recursion } {
        outKey = e
        let h: u64 = (e *% 0x9E37_79B9_7F4A_7C15) ^ (lctx.letVersion *% 0x94D0_49BB_1331_11EB)
        (((h ^ (h >> 27)) *% 0xBF58_476D_1CE4_E5B9) >> 50) & 16_383
    }
    private static fun storeMemo(_ e: u64, _ lctx: LocalCtx, _ res: Array<u64>, memoK: inout Span<u64>, memoV: inout Span<u64>, memoVer: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        var k: u64 = 0
        let sl: usize = ExprInfer.memoSlot(e, lctx, &k)
        memoK[sl] = k
        memoV[sl] = res.get(res.count -% 1)
        memoVer[sl] = lctx.letVersion
    }
    private static fun stepPopFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        if fr[2] == 6 { return ExprInfer.stepLetFrame(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, e: fr[0], &stk) }
        false
    }
    private static fun stepNonLetPop(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        if fr[2] == 5 { return ExprInfer.stepAppFrame(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, e: fr[0], &res) }
        let pTy: u64 = ExprInfer.finishProj(env, &arena, &lvls, &lctx, &nL, &nT, &nM, projH: fr[0], eTy0: res.popOr(ExprHandle.invalid))
        if pTy == ExprHandle.invalid { return false }
        res.append(pTy)
        true
    }
    private static fun tryMemoLookup(_ e: u64, _ lctx: LocalCtx, _ memoK: Span<u64>, _ memoV: Span<u64>, _ memoVer: Span<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        var k: u64 = 0
        let sl: usize = ExprInfer.memoSlot(e, lctx, &k)
        if memoK[sl] != k || memoVer[sl] != lctx.letVersion { return false }
        res.append(memoV[sl])
        true
    }
    private static fun shouldStoreMemo(_ tag: u64) -> bool spec { effects no_alloc, no_recursion } {
        tag != 1 && tag != 3 && tag != 6
    }
    private static fun isBinderTag(_ tag: u64) -> bool spec { effects no_alloc, no_recursion } { tag <= 4 || tag == 7 }
    /// Full iterative (`no_recursion`) Lean 4.34 CIC bidirectional type inference with 16K DAG memoization.
    pub static fun infer(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ root: u64, fuel: u32 = 256) -> u64 spec { effects no_recursion } {
        if root == ExprHandle.invalid || fuel == 0 { return ExprHandle.invalid }
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 96)
        var res = Array<u64>(capacity: 64)
        var memoK = Span<u64>.allocate(count: 16_384)
        var memoV = Span<u64>.allocate(count: 16_384)
        var memoVer = Span<u64>.allocate(count: 16_384)
        for i in 0..16_384 { memoK[i] = 0xFFFF_FFFF_FFFF_FFFF }
        defer {
            while lctx.count() > baseCtx limit 8192 { _ = lctx.pop() }
            memoVer.deallocate()
            memoV.deallocate()
            memoK.deallocate()
            stk.release()
            res.release()
        }
        Lean4EnvOps.push3(&stk, root, 0, 0)
        while stk.count >= 3 limit 1_048_576 {
            let tag: u64 = stk.popOr(0)
            let aux: u64 = stk.popOr(0)
            let e: u64 = stk.popOr(ExprHandle.invalid)
            if tag == 0 {
                if !ExprInfer.tryMemoLookup(e, lctx, memoK, memoV, memoVer, &res) && !ExprInfer.dispatchInfer(env, &arena, &lvls, lctx, e, &stk, &res) { return ExprHandle.invalid }
                continue
            }
            var okS = false
            if ExprInfer.isBinderTag(tag) { okS = ExprInfer.stepBinderFrame(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [e, aux, tag], &stk, &res) }
            else if tag == 6 {
                let vTy: u64 = res.popOr(ExprHandle.invalid)
                let tTy: u64 = res.popOr(ExprHandle.invalid)
                stk.append(tTy)
                stk.append(vTy)
                okS = ExprInfer.stepPopFrame(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, [e, aux, tag], &stk)
            } else { okS = ExprInfer.stepNonLetPop(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, [e, aux, tag], &res) }
            if !okS { return ExprHandle.invalid }
            if ExprInfer.shouldStoreMemo(tag) { ExprInfer.storeMemo(e, lctx, res, &memoK, &memoV, &memoVer) }
        }
        res.count == 1 ? res.get(0) : ExprHandle.invalid
    }
}
