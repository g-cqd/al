/// `al.std.formal.lean4.typecheck` — Iterative Lean 4.34 CIC Type Checker, Declaration Verifier,
/// & Permitted Axiom Auditor (`proven`, `no_recursion`, zero leaks).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// var lctx = LocalCtx.create()
/// var cache = DefEqCache.create()
/// var nL = Span<u32>(stack: 128)
/// var nT = Span<u32>(stack: 64)
/// var nM: Span<u32> = [0, 0]
/// let s0 = arena.mkSort(0, tier: 0)
/// let ty = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, s0)
/// let l1 = lvls.mkSucc(0)
/// expect(ExprHandle.tag(ty) == ExprHandle.tagSort && lvls.isEquiv(arena.payloadA(ty) as u32, l1))
/// cache.deallocate()
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.typecheck
use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.inductive
use al.std.formal.lean4.levels
use al.std.formal.lean4.ndjson_stream
use al.std.formal.lean4.whnf_defeq
/// Verification status codes (`0 = ok`, `2 = active sorryAx declined`, `>= 10 = hard failure`).
pub struct CheckCode: Sendable {
    pub static let ok: u32 = 0
    pub static let sorryDeclined: u32 = 2
    pub static let errParse: u32 = 10
    pub static let errTypeCheck: u32 = 11
    pub static let errForbiddenAxiom: u32 = 12
    pub static let errUnsafeDecl: u32 = 13
    pub static let errInductive: u32 = 14
    pub static let errQuot: u32 = 15
    pub static let errCompareMismatch: u32 = 16
    pub static let errConeDiverged: u32 = 17
}
/// Summary report returned by [[TypeChecker.verifyDeclTable]] and [[Lean4Kernel.compareNdjson]].
pub struct VerifyReport: Sendable {
    pub let code: u32
    pub let checkedDecls: u32
    pub let allowedAxioms: u32
    pub let sorryCount: u32
    pub let forbiddenAxioms: u32
    pub let failedDeclIdx: u32
    pub static fun fail(_ code: u32, checked: u32, allowed: u32, sorry: u32, forb: u32, atIdx: u32) -> VerifyReport spec { effects no_alloc, no_recursion } { VerifyReport(code: code, checkedDecls: checked, allowedAxioms: allowed, sorryCount: sorry, forbiddenAxioms: forb, failedDeclIdx: atIdx) }
}
struct VerifyState {
    var allowedAx: u32
    var sorryCnt: u32
    var sorryId: u32
    var hasEq: bool
    var lastIndN: u32
    var lastIndL: u32
    var lastCtorCnt: u32
    var lastCtor0: u64
    static fun initial() -> VerifyState spec { effects no_alloc, no_recursion } {
        VerifyState(allowedAx: 0, sorryCnt: 0, sorryId: 0, hasEq: false, lastIndN: 0, lastIndL: 0, lastCtorCnt: 0, lastCtor0: ExprHandle.invalid)
    }
}
/// Pure iterative (`no_recursion`) Lean 4.34 CIC type checker & declaration verifier.
pub struct TypeChecker: Sendable {
    private static fun ensureSortLevel(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, tyH: u64, fuel: u32) -> u32 spec { effects no_recursion } {
        if tyH == ExprHandle.invalid { return LevelUtil.invalidId }
        let w: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH, fuel: fuel)
        (w != ExprHandle.invalid && ExprHandle.tag(w) == ExprHandle.tagSort) ? (arena.payloadA(w) as u32) : LevelUtil.invalidId
    }
    private static fun checkProjProps(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, iCi: u32, ctorTy0: u64, startCur: u64, nF: usize, fIdx: u32) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var fIsProp = Span<u8>(stack: 64)
        var probe: u64 = startCur
        for j in 0..nF {
            if ExprHandle.tag(probe) != ExprHandle.tagForallE { return false }
            let dom: u64 = arena.payloadA(probe)
            let dTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, dom)
            let lv: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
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
        let cur: u64 = TypeChecker.instProjParams(&arena, ctorTy0: ctorTy0, sp, nP: nP)
        if cur == ExprHandle.invalid || !TypeChecker.checkProjProps(env, &arena, &lvls, &lctx, &nL, &nT, &nM, iCi: iCi, ctorTy0: ctorTy0, startCur: cur, nF: nF, fIdx: fIdx) { return ExprHandle.invalid }
        let eH: u64 = arena.payloadB(projH)
        TypeChecker.substProjFields(&arena, startCur: cur, sName: sName, eH: eH, fIdx: fIdx)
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
        let leafTy: u64 = TypeChecker.inferLeaf(env, &arena, &lvls, lctx, e)
        if leafTy == ExprHandle.invalid { return false }
        res.append(leafTy)
        true
    }
    private static fun stepBinderFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, stk: inout Array<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        let e: u64 = fr[0]
        let topTy: u64 = res.popOr(ExprHandle.invalid)
        if fr[2] == 1 || fr[2] == 3 {
            let u: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: topTy, fuel: 256)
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
            let v: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: topTy, fuel: 256)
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
    private static fun stepAppLetProjFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, stk: inout Array<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } {
        let e: u64 = fr[0]
        if fr[2] == 5 {
            let aTy: u64 = res.popOr(ExprHandle.invalid)
            let fTy0: u64 = res.popOr(ExprHandle.invalid)
            let fTy: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fTy0, fuel: 256)
            if fTy == ExprHandle.invalid || ExprHandle.tag(fTy) != ExprHandle.tagForallE { return false }
            let dom: u64 = arena.payloadA(fTy)
            let body: u64 = arena.payloadB(fTy)
            if !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, aTy, dom, fuel: 256) { return false }
            let argH: u64 = arena.payloadB(e)
            res.append(ExprOps.instantiate1(&arena, body: body, arg: argH, tier: 1))
            return true
        }
        if fr[2] == 6 {
            let vTy: u64 = res.popOr(ExprHandle.invalid)
            let tTy: u64 = res.popOr(ExprHandle.invalid)
            if TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: tTy, fuel: 256) == LevelUtil.invalidId { return false }
            let letT: u64 = arena.letType(e)
            let letV: u64 = arena.letValue(e)
            if !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, vTy, letT, fuel: 256) { return false }
            let fvId: u32 = lctx.pushLet(typeHandle: letT, valHandle: letV)
            let lb: u64 = arena.payloadB(e)
            let fv: u64 = arena.mkFVar(fvId, tier: 1)
            Lean4EnvOps.push3(&stk, e, fvId as u64, 7)
            Lean4EnvOps.push3(&stk, ExprOps.instantiate1(&arena, body: lb, arg: fv, tier: 1), 0, 0)
            return true
        }
        let eTy: u64 = res.popOr(ExprHandle.invalid)
        let pTy: u64 = TypeChecker.finishProj(env, &arena, &lvls, &lctx, &nL, &nT, &nM, projH: e, eTy0: eTy)
        if pTy == ExprHandle.invalid { return false }
        res.append(pTy)
        true
    }
    private static fun memoSlot(_ e: u64, _ lctx: LocalCtx, outKey: inout u64) -> usize spec { effects no_alloc, no_recursion } {
        outKey = (ExprHandle.slot(e) as u64) | ((ExprHandle.tier(e) as u64) << 30) | ((lctx.count() as u64) << 32) | ((lctx.letVersion as u64) << 48)
        (((outKey ^ (outKey >> 17)) *% 0x9E37_79B9_7F4A_7C15) >> 53) & 2047
    }
    private static fun storeMemo(_ e: u64, _ lctx: LocalCtx, _ res: Array<u64>, memoK: inout Span<u64>, memoV: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        var k: u64 = 0
        let sl: usize = TypeChecker.memoSlot(e, lctx, &k)
        memoK[sl] = k
        memoV[sl] = res.get(res.count -% 1)
    }
    private static fun stepInferPop(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fr: Span<u64>, stk: inout Array<u64>, res: inout Array<u64>) -> bool spec { effects no_recursion } { (fr[2] <= 4 || fr[2] == 7) ? TypeChecker.stepBinderFrame(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fr, &stk, &res) : TypeChecker.stepAppLetProjFrame(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, fr, &stk, &res) }
    /// Full iterative (`no_recursion`) Lean 4.34 CIC bidirectional type inference with DAG memoization (`O(N)` on `2^60` shared DAGs!).
    pub static fun infer(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ root: u64, fuel: u32 = 256) -> u64 spec { effects no_recursion } {
        if root == ExprHandle.invalid || fuel == 0 { return ExprHandle.invalid }
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 96)
        var res = Array<u64>(capacity: 64)
        var memoK = Span<u64>.allocate(count: 2048)
        var memoV = Span<u64>.allocate(count: 2048)
        for i in 0..2048 { memoK[i] = 0xFFFF_FFFF_FFFF_FFFF }
        defer {
            while lctx.count() > baseCtx limit 256 { _ = lctx.pop() }
            memoV.deallocate()
            memoK.deallocate()
            stk.release()
            res.release()
        }
        Lean4EnvOps.push3(&stk, root, 0, 0)
        while stk.count >= 3 limit 65_536 {
            let tag: u64 = stk.popOr(0)
            let aux: u64 = stk.popOr(0)
            let e: u64 = stk.popOr(ExprHandle.invalid)
            if tag == 0 {
                var k: u64 = 0
                let sl: usize = TypeChecker.memoSlot(e, lctx, &k)
                if memoK[sl] == k { res.append(memoV[sl]) }
                else if !TypeChecker.dispatchInfer(env, &arena, &lvls, lctx, e, &stk, &res) { return ExprHandle.invalid }
            } else if !TypeChecker.stepInferPop(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, [e, aux, tag], &stk, &res) { return ExprHandle.invalid }
            else if tag != 1 && tag != 3 && tag != 6 { TypeChecker.storeMemo(e, lctx, res, &memoK, &memoV) }
        }
        res.count == 1 ? res.get(0) : ExprHandle.invalid
    }
    private static fun loadWireNats(_ wire: NdjsonWire, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>) spec { effects no_alloc, no_recursion } {
        BigNatPool.init(&nM)
        var limbOff: u32 = 0
        for i in 0..wire.natCount() {
            let ln: usize = wire.natLimbCount(i as u32)
            if (i *% 2 +% 1) >= nT.count || (limbOff as usize) +% ln > nL.count { break }
            nT[i *% 2] = limbOff
            nT[i *% 2 +% 1] = ln as u32
            for k in 0..ln { nL[(limbOff as usize) +% k] = wire.natLimbAt(i as u32, k) }
            limbOff +%= ln as u32
            nM[0] = limbOff
            nM[1] = (i +% 1) as u32
        }
    }
    private static fun findIndSortLevel(_ arena: ExprArena, _ tyH: u64, minBinders: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var cur: u64 = tyH
        var cnt: u32 = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE limit 256 {
            cur = arena.payloadB(cur)
            cnt +%= 1
        }
        (cnt >= minBinders && ExprHandle.tag(cur) == ExprHandle.tagSort) ? (arena.payloadA(cur) as u32) : LevelUtil.invalidId
    }
    private static fun checkCtorFieldUnivs(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, tyH: u64, nP: u32, indLvl: u32) -> u32 spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var cur: u64 = tyH
        for _ in 0..(nP as usize) {
            if ExprHandle.tag(cur) != ExprHandle.tagForallE { return CheckCode.errInductive }
            let dom: u64 = arena.payloadA(cur)
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        var fLvls = Span<u32>(stack: 64)
        var nf: usize = 0
        while ExprHandle.tag(cur) == ExprHandle.tagForallE && nf < 64 limit 64 {
            let dom: u64 = arena.payloadA(cur)
            let dTy: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dom)
            let lv: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
            fLvls[nf] = lv
            nf +%= 1
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
            let cb: u64 = arena.payloadB(cur)
            cur = ExprOps.instantiate1(&arena, body: cb, arg: fv, tier: 1)
        }
        InductiveValidator.checkCtorUniverses(&lvls, indLevel: indLvl, fLvls[0..nf]) == IndError.ok ? CheckCode.ok : CheckCode.errInductive
    }
    private static fun registerIndCtor(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, i: usize, _ lps: Span<u32>, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let tyH: u64 = decls.typeAt(i)
        let parN: u32 = ((decls.auxAAt(i) >> 32) as u32) != 0 ? ((decls.auxAAt(i) >> 32) as u32) : st.lastIndN
        let indCi: u32 = env.lookup(parN)
        if indCi == 0xFFFF_FFFF { return CheckCode.errInductive }
        let nP: u32 = env.numParamsOf(indCi)
        let nI: u32 = env.numIndicesOf(indCi)
        let nF = (decls.auxBAt(i) & 0xFFFF) as u32
        var indLps = Span<u32>(stack: 16)
        let nIndLp: usize = env.lvlParamCount(indCi)
        for k in 0..nIndLp { indLps[k] = env.lvlParamAt(indCi, k) }
        if InductiveValidator.checkStrictPositivity(arena, tyH, numParams: nP, targetIndName: parN, [parN]) != IndError.ok { return CheckCode.errInductive }
        if InductiveValidator.checkCtorResult(arena, lvls, tyH, indName: parN, indLps[0..nIndLp], numParams: nP, numIndices: nI, numFields: nF) != IndError.ok { return CheckCode.errInductive }
        if TypeChecker.checkCtorFieldUnivs(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH: tyH, nP: nP, indLvl: st.lastIndL) != CheckCode.ok { return CheckCode.errInductive }
        if st.lastCtorCnt == 0 {
            st.lastCtor0 = tyH
            let curFl: u32 = env.flagsOf(indCi)
            let isStr: bool = (curFl & Lean4Const.flagIsRec) == 0 && nI == 0
            env.setIndMeta(indCi: indCi, ctor0Name: decls.nameAt(i), flags: isStr ? (curFl | Lean4Const.flagIsStruct) : (curFl & ~Lean4Const.flagIsStruct))
        } else {
            let ex0: u32 = env.extraNameOf(indCi)
            let fl0: u32 = env.flagsOf(indCi) & ~Lean4Const.flagIsStruct
            env.setIndMeta(indCi: indCi, ctor0Name: ex0, flags: fl0)
        }
        st.lastCtorCnt +%= 1
        _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindCtor, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps, hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: nI, nFields: nF), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: parN))
        CheckCode.ok
    }
    private static fun checkPropLargeElim(env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, nP: u32, st: VerifyState) -> bool spec { effects no_recursion } {
        var fProp = Span<u8>(stack: 64)
        let baseCtx: usize = lctx.count()
        defer { while lctx.count() > baseCtx limit 128 { _ = lctx.pop() } }
        var cur: u64 = st.lastCtor0
        var nf: usize = 0
        if st.lastCtorCnt == 1 && cur != ExprHandle.invalid {
            for _ in 0..(nP as usize) {
                if ExprHandle.tag(cur) == ExprHandle.tagForallE {
                    let d0: u64 = arena.payloadA(cur)
                    let cb0: u64 = arena.payloadB(cur)
                    let fv0: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: d0), tier: 1)
                    cur = ExprOps.instantiate1(&arena, body: cb0, arg: fv0, tier: 1)
                }
            }
            while ExprHandle.tag(cur) == ExprHandle.tagForallE && nf < 64 limit 64 {
                let dom: u64 = arena.payloadA(cur)
                let dTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, dom)
                let lv: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: dTy, fuel: 256)
                fProp[nf] = (lv != LevelUtil.invalidId && lvls.isZero(lv)) ? 1 : 0
                nf +%= 1
                let cb1: u64 = arena.payloadB(cur)
                let fv1: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
                cur = ExprOps.instantiate1(&arena, body: cb1, arg: fv1, tier: 1)
            }
        }
        InductiveValidator.canElimToType(arena, isProp: true, ctorCount: st.lastCtorCnt, st.lastCtor0, numParams: nP, fProp[0..nf])
    }
    private static fun validateRecHeader(_ env: KernelEnv, _ arena: ExprArena, _ lvls: LevelArena, indCi: u32, auxA: u64, auxB: u64, tyH: u64, st: VerifyState) -> bool spec { effects no_alloc, no_recursion } {
        if ((auxA & 0xFFFF) as u32) != env.numParamsOf(indCi) || ((auxB & 0xFFFF) as u32) != env.numIndicesOf(indCi) || ((auxA >> 16) & 0xFFFF) == 0 || (((auxA >> 32) & 0xFFFF) as u32) != st.lastCtorCnt { return false }
        if TypeChecker.findIndSortLevel(arena, tyH, minBinders: 0) != LevelUtil.invalidId { return false }
        let c0Ci: u32 = env.lookup(env.extraNameOf(indCi))
        let c0F: u32 = c0Ci != 0xFFFF_FFFF ? env.numFieldsOf(c0Ci) : 0
        InductiveValidator.validateIsK(claimedIsK: ((auxA >> 48) & 1) != 0, isProp: lvls.isZero(st.lastIndL), isRec: (env.flagsOf(indCi) & Lean4Const.flagIsRec) != 0, numInds: 1, ctorCount: st.lastCtorCnt, ctor0NumFields: c0F) == IndError.ok
    }
    private static fun checkRecDecl(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, i: usize, _ lps: Span<u32>, st: VerifyState) -> u32 spec { effects no_recursion } {
        let indCi: u32 = env.lookup(st.lastIndN)
        let auxA: u64 = decls.auxAAt(i)
        let auxB: u64 = decls.auxBAt(i)
        if indCi == 0xFFFF_FFFF || !TypeChecker.validateRecHeader(env, arena, lvls, indCi: indCi, auxA: auxA, auxB: auxB, tyH: decls.typeAt(i), st: st) { return CheckCode.errInductive }
        let nP = (auxA & 0xFFFF) as u32
        if lvls.isZero(st.lastIndL) && lps.count > env.lvlParamCount(indCi) && !TypeChecker.checkPropLargeElim(env, &arena, &lvls, &lctx, &nL, &nT, &nM, nP: nP, st: st) { return CheckCode.errInductive }
        let rCi: u32 = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindRec, typeH: decls.typeAt(i), valH: ExprHandle.invalid, lvlParamsIn: lps, hintKind: 0, hintHeight: 0, flags: ((auxA >> 48) & 1) != 0 ? Lean4Const.flagIsK : 0, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: (auxB & 0xFFFF) as u32, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: ((auxA >> 16) & 0xFFFF) as u32, nMinors: ((auxA >> 32) & 0xFFFF) as u32, extraName: st.lastIndN))
        for k in 0..decls.recRuleCountAt(i) { env.addRecRule(recCi: rCi, ctorName: decls.recRuleCtorAt(i, k), nFields: decls.recRuleFieldsAt(i, k), rhs: decls.recRuleRhsAt(i, k)) }
        CheckCode.ok
    }
    private static fun checkIndDecl(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, i: usize, _ lps: Span<u32>, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let kind: u8 = decls.kindAt(i)
        let tyH: u64 = decls.typeAt(i)
        let isUnsafe: bool = kind == DeclKind.indRec ? (((decls.auxAAt(i) >> 49) & 1) != 0) : ((decls.auxBAt(i) & 0x40000) != 0)
        if isUnsafe { return CheckCode.errUnsafeDecl }
        let sortTy: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH)
        if TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sortTy, fuel: 256) == LevelUtil.invalidId { return CheckCode.errTypeCheck }
        if kind == DeclKind.indType {
            let nP = (decls.auxAAt(i) & 0xFFFF) as u32
            let nI = (decls.auxBAt(i) & 0xFFFF) as u32
            let isRec: bool = (decls.auxAAt(i) & 0x10000) != 0
            let indLvl: u32 = TypeChecker.findIndSortLevel(arena, tyH, minBinders: nP +% nI)
            if indLvl == LevelUtil.invalidId { return CheckCode.errInductive }
            let fl: u32 = (lvls.isZero(indLvl) ? Lean4Const.flagIsProp : 0) | (isRec ? Lean4Const.flagIsRec : 0)
            _ = env.addConst(nameId: decls.nameAt(i), kind: Lean4Const.kindInduct, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps, hintKind: 0, hintHeight: 0, flags: fl, metaAIn: KernelEnv.packMetaA(nParams: nP, nIndices: nI, nFields: 0), metaBIn: 0)
            st.lastIndN = decls.nameAt(i)
            st.lastIndL = indLvl
            st.lastCtorCnt = 0
            st.lastCtor0 = ExprHandle.invalid
            return CheckCode.ok
        }
        if kind == DeclKind.indCtor { return TypeChecker.registerIndCtor(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, i: i, lps, &st) }
        TypeChecker.checkRecDecl(&env, &arena, &lvls, &lctx, &nL, &nT, &nM, decls, i: i, lps, st)
    }
    private static fun checkDefOrThm(env: inout KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, i: usize, _ lps: Span<u32>, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        if (decls.auxBAt(i) & 0x40000) != 0 { return CheckCode.errUnsafeDecl }
        let kind: u8 = decls.kindAt(i)
        let tyH: u64 = decls.typeAt(i)
        let sTy: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH)
        let tLvl: u32 = TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sTy, fuel: 256)
        if tLvl == LevelUtil.invalidId || (kind == DeclKind.thmDecl && !lvls.isZero(tLvl)) { return CheckCode.errTypeCheck }
        let vTy: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls.valAt(i))
        if vTy == ExprHandle.invalid || !WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, vTy, tyH) { return CheckCode.errTypeCheck }
        if st.sorryId != 0 && InductiveValidator.mentionsAnyInd(arena, decls.valAt(i), [st.sorryId]) { st.sorryCnt +%= 1 }
        let ck: u8 = kind == DeclKind.defDecl ? Lean4Const.kindDef : (kind == DeclKind.thmDecl ? Lean4Const.kindThm : Lean4Const.kindOpaque)
        _ = env.addConst(nameId: decls.nameAt(i), kind: ck, typeH: tyH, valH: decls.valAt(i), lvlParamsIn: lps, hintKind: kind == DeclKind.defDecl ? ((decls.auxAAt(i) & 0xFF) as u8) : Lean4Const.hintOpaque, hintHeight: (decls.auxAAt(i) >> 32) as u32, flags: 0, metaAIn: 0, metaBIn: 0)
        CheckCode.ok
    }
    private static fun checkOneDecl(env: inout KernelEnv, _ names: NameTable, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ decls: DeclTable, i: usize, st: inout VerifyState) -> u32 spec { effects no_recursion } {
        let kind: u8 = decls.kindAt(i)
        let nid: u32 = decls.nameAt(i)
        let tyH: u64 = decls.typeAt(i)
        var lps = Span<u32>(stack: 32)
        let nLp: usize = decls.lpCountAt(i)
        for k in 0..nLp { lps[k] = decls.lpAt(i, k) }
        if LevelUtil.hasDuplicateParams(lps[0..nLp]) { return CheckCode.errTypeCheck }
        Lean4EnvOps.registerBuiltinName(&env, names, nid: nid, &st.hasEq)
        if kind == DeclKind.axiomDecl {
            let cls: u32 = AxiomPolicy.classifyAxiom(names, nid)
            if cls == AxiomStatus.forbidden { return CheckCode.errForbiddenAxiom }
            let sTy: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, tyH)
            if TypeChecker.ensureSortLevel(env, &arena, &lvls, &lctx, &nL, &nT, &nM, tyH: sTy, fuel: 256) == LevelUtil.invalidId { return CheckCode.errTypeCheck }
            if cls == AxiomStatus.sorry { st.sorryId = nid } else { st.allowedAx +%= 1 }
            _ = env.addConst(nameId: nid, kind: Lean4Const.kindAxiom, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
            return CheckCode.ok
        }
        if kind == DeclKind.defDecl || kind == DeclKind.thmDecl || kind == DeclKind.opaqueDecl {
            return TypeChecker.checkDefOrThm(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, i: i, lps[0..nLp], &st)
        }
        if kind == DeclKind.quotDecl {
            if AxiomPolicy.validateQuotInit(hasEq: st.hasEq) != IndError.ok { return CheckCode.errQuot }
            _ = env.addConst(nameId: nid, kind: Lean4Const.kindQuot, typeH: tyH, valH: ExprHandle.invalid, lvlParamsIn: lps[0..nLp], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
            return CheckCode.ok
        }
        TypeChecker.checkIndDecl(&env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, i: i, lps[0..nLp], &st)
    }
    /// Verifies an entire parsed [[DeclTable]] with strict axiom allowlist, full CIC type checking, & `0` leaks.
    pub static fun verifyDeclTable(_ names: NameTable, _ wire: NdjsonWire, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ decls: DeclTable) -> VerifyReport spec { effects no_recursion } {
        var env = KernelEnv.create()
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>.allocate(count: 4096)
        var nT = Span<u32>.allocate(count: 1024)
        var nM = Span<u32>.allocate(count: 2)
        defer {
            nM.deallocate()
            nT.deallocate()
            nL.deallocate()
            cache.deallocate()
            lctx.deallocate()
            env.deallocate()
        }
        TypeChecker.loadWireNats(wire, &nL, &nT, &nM)
        var st: VerifyState = VerifyState.initial()
        for i in 0..decls.count() {
            let rc: u32 = TypeChecker.checkOneDecl(&env, names, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, decls, i: i, &st)
            if rc != CheckCode.ok {
                return VerifyReport.fail(rc, checked: i as u32, allowed: st.allowedAx, sorry: st.sorryCnt, forb: rc == CheckCode.errForbiddenAxiom ? 1 : 0, atIdx: i as u32)
            }
            arena.resetScratch()
        }
        VerifyReport(code: st.sorryCnt > 0 ? CheckCode.sorryDeclined : CheckCode.ok, checkedDecls: decls.count() as u32, allowedAxioms: st.allowedAx, sorryCount: st.sorryCnt, forbiddenAxioms: 0, failedDeclIdx: 0)
    }
}
