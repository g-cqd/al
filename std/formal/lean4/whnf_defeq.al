/// `al.std.formal.lean4.whnf_defeq` — Iterative Lean 4.34 WHNF (`β`/`ζ`/`δ`/`ι`/`Proj`/`Quot`/`Nat` 15-Op)
/// & Proof-Irrelevant DefEq Engine (`proven`, `no_recursion`, zero leaks).
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 64)
/// var lctx = LocalCtx.create()
/// var cache = DefEqCache.create()
/// var nL = Span<u32>(stack: 128)
/// var nT = Span<u32>(stack: 64)
/// var nM: Span<u32> = [0, 0]
/// let s0 = arena.mkSort(0, tier: 0)
/// let bv0 = arena.mkBVar(0, tier: 0)
/// let id = arena.mkLam(tyH: s0, bodyH: bv0, tier: 0)
/// let app = arena.mkApp(id, s0, tier: 1)
/// expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, app, s0, fuel: 64))
/// cache.deallocate()
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.whnf_defeq

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.levels

/// Pure iterative (`no_recursion`) Lean 4.34 WHNF & proof-irrelevant DefEq engine.
pub struct WhnfEngine: Sendable {
    private static fun applyRecRule(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, rCi: u32, recH: u64, _ args: Span<u64>, argc: usize, majW: u64) -> u64 spec { effects no_recursion } {
        let nP: usize = env.numParamsOf(rCi)
        let nMot: usize = env.numMotivesOf(rCi)
        let nMin: usize = env.numMinorsOf(rCi)
        let nInd: usize = env.numIndicesOf(rCi)
        let nMotMin: usize = nMot +% nMin
        let majIdx: usize = nP +% nMotMin +% nInd
        var cArgs = Span<u64>(stack: 64)
        var cArgc: usize = 0
        let cHd: u64 = Lean4EnvOps.collectSpine(arena, majW, &cArgs, &cArgc)
        if ExprHandle.tag(cHd) != ExprHandle.tagConst { return ExprHandle.invalid }
        let cName = arena.payloadA(cHd) as u32
        for k in 0..env.ruleCount(rCi) {
            let rf: usize = env.ruleFields(rCi, k)
            if env.ruleCtor(rCi, k) == cName && cArgc == nP +% rf {
                let rhs: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: rCi, cH: recH, body: env.ruleRhsAt(rCi, k))
                let r0: u64 = Lean4EnvOps.mkApps(&arena, head: rhs, args, from: 0, to: nP +% nMotMin)
                let r1: u64 = Lean4EnvOps.mkApps(&arena, head: r0, cArgs, from: nP, to: cArgc)
                return Lean4EnvOps.mkApps(&arena, head: r1, args, from: majIdx +% 1, to: argc)
            }
        }
        ExprHandle.invalid
    }
    private static fun finishProjOrQuot(_ env: KernelEnv, _ arena: inout ExprArena, fKind: u64, fExpr: u64, subRes: u64) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        if fKind == 2 {
            let pa: u64 = arena.payloadA(fExpr)
            let iCi: u32 = env.lookup((pa & 0xFFFF_FFFF) as u32)
            let hd: u64 = Lean4EnvOps.collectSpine(arena, subRes, &sp, &sc)
            if iCi == 0xFFFF_FFFF || ExprHandle.tag(hd) != ExprHandle.tagConst || (arena.payloadA(hd) as u32) != env.extraNameOf(iCi) { return fExpr }
            let fOff: usize = (pa >> 32) & 0xFFFF_FFFF
            let nP: usize = env.numParamsOf(iCi)
            let idx: usize = nP +% fOff
            return idx < sc ? sp[idx] : fExpr
        }
        _ = Lean4EnvOps.collectSpine(arena, fExpr, &sp, &sc)
        var qSp = Span<u64>(stack: 8)
        var qCnt: usize = 0
        let qHd: u64 = Lean4EnvOps.collectSpine(arena, subRes, &qSp, &qCnt)
        if ExprHandle.tag(qHd) != ExprHandle.tagConst || (arena.payloadA(qHd) as u32) != env.builtin(Lean4Const.biQuotMk) || qCnt != 3 { return fExpr }
        let appF: u64 = arena.mkApp(sp[3], qSp[2], tier: 1)
        Lean4EnvOps.mkApps(&arena, head: appF, sp, from: 6, to: sc)
    }
    private static fun finishNatArgFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, recH: u64, sp: inout Span<u64>, sc: usize, aIdx: usize, fExpr: u64, subRes: u64, doDelta: bool) -> u64 spec { effects no_recursion } {
        if aIdx < sc && subRes != sp[aIdx] {
            sp[aIdx] = subRes
            return Lean4EnvOps.mkApps(&arena, head: recH, sp, from: 0, to: sc)
        }
        if doDelta && ExprHandle.tag(recH) == ExprHandle.tagConst {
            let unf: u64 = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, recH)
            if unf != ExprHandle.invalid { return Lean4EnvOps.mkApps(&arena, head: unf, sp, from: 0, to: sc) }
        }
        fExpr
    }
    private static fun finishFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, fKind: u64, fArg: u64, fExpr: u64, subRes: u64, doDelta: bool) -> u64 spec { effects no_recursion } {
        if fKind == 2 || fKind == 3 { return WhnfEngine.finishProjOrQuot(env, &arena, fKind: fKind, fExpr: fExpr, subRes: subRes) }
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let recH: u64 = Lean4EnvOps.collectSpine(arena, fExpr, &sp, &sc)
        if fKind == 1 { return subRes == recH ? fExpr : Lean4EnvOps.mkApps(&arena, head: subRes, sp, from: 0, to: sc) }
        if fKind == 5 { return WhnfEngine.finishNatArgFrame(env, &arena, &lvls, recH: recH, &sp, sc: sc, aIdx: fArg, fExpr: fExpr, subRes: subRes, doDelta: doDelta) }
        let majW: u64 = ExprHandle.tag(subRes) == ExprHandle.tagNatLit ? Lean4EnvOps.expandNatLit(env, &arena, &nL, &nT, &nM, subRes) : subRes
        let rCi: u32 = env.lookup(arena.payloadA(recH) as u32)
        let app: u64 = WhnfEngine.applyRecRule(env, &arena, &lvls, rCi: rCi, recH: recH, sp, argc: sc, majW: majW)
        app != ExprHandle.invalid ? app : fExpr
    }
    private static fun stepAppConst(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, cur: u64, hd: u64, _ sp: Span<u64>, sc: usize, doDelta: bool, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        let nId = arena.payloadA(hd) as u32
        if nId == env.builtin(Lean4Const.biQuotLift) && sc >= 6 {
            Lean4EnvOps.push3(&frames, cur, 0, 3)
            return sp[5]
        }
        let nr: u64 = Lean4EnvOps.tryReduceNat(env, &arena, &nL, &nT, &nM, nId: nId, cur: cur, sp, argc: sc, &frames)
        if nr != ExprHandle.invalid { return nr }
        let ci: u32 = env.lookup(nId)
        if ci != 0xFFFF_FFFF && env.kindOf(ci) == Lean4Const.kindRec && (env.flagsOf(ci) & Lean4Const.flagIsK) == 0 {
            let nP: usize = env.numParamsOf(ci)
            let nM0: usize = env.numMotivesOf(ci)
            let nMi: usize = env.numMinorsOf(ci)
            let nIn: usize = env.numIndicesOf(ci)
            let mIdx: usize = nP +% nM0 +% nMi +% nIn
            if sc > mIdx {
                Lean4EnvOps.push3(&frames, cur, 0, 4)
                return sp[mIdx]
            }
        }
        let unf: u64 = doDelta ? Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, hd) : ExprHandle.invalid
        unf != ExprHandle.invalid ? Lean4EnvOps.mkApps(&arena, head: unf, sp, from: 0, to: sc) : ExprHandle.invalid
    }
    private static fun stepAppWhnf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, cur: u64, doDelta: bool, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, cur, &sp, &sc)
        let htg: u32 = ExprHandle.tag(hd)
        if htg == ExprHandle.tagLam {
            var lamC: u64 = hd
            var k: usize = 0
            while k < sc && ExprHandle.tag(lamC) == ExprHandle.tagLam limit 64 {
                lamC = arena.payloadB(lamC)
                k +%= 1
            }
            let instH: u64 = ExprOps.instantiateRev(&arena, body: lamC, args: sp[0..k], tier: 1)
            return Lean4EnvOps.mkApps(&arena, head: instH, sp, from: k, to: sc)
        }
        if htg == ExprHandle.tagConst {
            return WhnfEngine.stepAppConst(env, &arena, &lvls, &nL, &nT, &nM, cur: cur, hd: hd, sp, sc: sc, doDelta: doDelta, &frames)
        }
        if htg == ExprHandle.tagFVar || htg == ExprHandle.tagLetE || htg == ExprHandle.tagProj {
            Lean4EnvOps.push3(&frames, cur, 0, 1)
            return hd
        }
        ExprHandle.invalid
    }
    private static fun whnfFlat(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e0: u64, doDelta: bool, fuel: u32) -> u64 spec { effects no_recursion } {
        var frames = Array<u64>(capacity: 48)
        defer { frames.release() }
        var cur: u64 = e0
        var rem: u32 = fuel
        while rem > 0 limit 8192 {
            rem -%= 1
            if cur == ExprHandle.invalid { return ExprHandle.invalid }
            let tg: u32 = ExprHandle.tag(cur)
            var stepped: u64 = ExprHandle.invalid
            if tg == ExprHandle.tagFVar {
                stepped = lctx.lookupLetVal(arena.payloadA(cur) as u32)
            } else if tg == ExprHandle.tagLetE {
                let lb: u64 = arena.payloadB(cur)
                let lv: u64 = arena.letValue(cur)
                stepped = ExprOps.instantiate1(&arena, body: lb, arg: lv, tier: 1)
            } else if tg == ExprHandle.tagProj && env.lookup((arena.payloadA(cur) & 0xFFFF_FFFF) as u32) != 0xFFFF_FFFF {
                Lean4EnvOps.push3(&frames, cur, 0, 2)
                stepped = arena.payloadB(cur)
            } else if tg == ExprHandle.tagApp {
                stepped = WhnfEngine.stepAppWhnf(env, &arena, &lvls, &nL, &nT, &nM, cur: cur, doDelta: doDelta, &frames)
            } else if tg == ExprHandle.tagConst && doDelta {
                stepped = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, cur)
            }
            if stepped != ExprHandle.invalid {
                cur = stepped
                continue
            }
            var resumed = false
            while frames.count >= 3 limit 256 {
                let fk: u64 = frames.popOr(0)
                let fa: u64 = frames.popOr(0)
                let fe: u64 = frames.popOr(cur)
                let next: u64 = WhnfEngine.finishFrame(env, &arena, &lvls, &nL, &nT, &nM, fKind: fk, fArg: fa, fExpr: fe, subRes: cur, doDelta: doDelta)
                cur = next
                if next != fe {
                    resumed = true
                    break
                }
            }
            if !resumed { return cur }
        }
        ExprHandle.invalid
    }
    private static fun stepBinderOrProj(_ arena: inout ExprArena, _ lctx: inout LocalCtx, ta: u32, a: u64, b: u64, a0: u64, b0: u64, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        if ta == ExprHandle.tagApp {
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, arena.payloadB(a), arena.payloadB(b), 0)
            Lean4EnvOps.push3(&stk, arena.payloadA(a), arena.payloadA(b), 0)
            return 2
        }
        if ta == ExprHandle.tagLam || ta == ExprHandle.tagForallE {
            let aDom: u64 = arena.payloadA(a)
            let bDom: u64 = arena.payloadA(b)
            let aBody: u64 = arena.payloadB(a)
            let bBody: u64 = arena.payloadB(b)
            let fvId: u32 = lctx.pushLocal(typeHandle: aDom)
            let fv: u64 = arena.mkFVar(fvId, tier: 1)
            let ia: u64 = ExprOps.instantiate1(&arena, body: aBody, arg: fv, tier: 1)
            let ib: u64 = ExprOps.instantiate1(&arena, body: bBody, arg: fv, tier: 1)
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, 0, 0, 1)
            Lean4EnvOps.push3(&stk, ia, ib, 0)
            Lean4EnvOps.push3(&stk, aDom, bDom, 0)
            return 2
        }
        if ta == ExprHandle.tagProj {
            if arena.payloadA(a) != arena.payloadA(b) { return 0 }
            Lean4EnvOps.push3(&stk, arena.payloadB(a), arena.payloadB(b), 0)
            return 2
        }
        arena.payloadA(a) == arena.payloadA(b) ? 1 : 0
    }
    private static fun stepStructural(_ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ nL: Span<u32>, _ nT: Span<u32>, _ nM: Span<u32>, a: u64, b: u64, a0: u64, b0: u64, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let ta: u32 = ExprHandle.tag(a)
        if ta != ExprHandle.tag(b) { return 0 }
        if ta == ExprHandle.tagSort { return lvls.isEquiv(arena.payloadA(a) as u32, arena.payloadA(b) as u32) ? 1 : 0 }
        if ta == ExprHandle.tagNatLit { return BigNatPool.beq(arena.payloadA(a) as u32, arena.payloadA(b) as u32, nL, nT, nM) ? 1 : 0 }
        if ta == ExprHandle.tagConst {
            if arena.payloadA(a) != arena.payloadA(b) || arena.constLevelCount(a) != arena.constLevelCount(b) { return 0 }
            for k in 0..arena.constLevelCount(a) { if !lvls.isEquiv(arena.constLevelAt(a, k), arena.constLevelAt(b, k)) { return 0 } }
            return 1
        }
        WhnfEngine.stepBinderOrProj(&arena, &lctx, ta: ta, a: a, b: b, a0: a0, b0: b0, &stk)
    }
    private static fun checkTypesDefEq(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, lhs: u64, rhs: u64, fuel: u32) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 48)
        defer {
            while lctx.count() > baseCtx limit 256 { _ = lctx.pop() }
            stk.release()
        }
        Lean4EnvOps.push3(&stk, lhs, rhs, 0)
        while stk.count >= 3 limit 512 {
            let k: u64 = stk.popOr(0)
            let b0: u64 = stk.popOr(ExprHandle.invalid)
            let a0: u64 = stk.popOr(ExprHandle.invalid)
            if k == 1 {
                _ = lctx.pop()
                continue
            }
            if k == 2 { continue }
            let a: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, a0, doDelta: true, fuel: fuel)
            let b: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, b0, doDelta: true, fuel: fuel)
            if a == ExprHandle.invalid || b == ExprHandle.invalid { return false }
            if a != b && WhnfEngine.stepStructural(&arena, &lvls, &lctx, nL, nT, nM, a, b, a0, b0, &stk) == 0 { return false }
        }
        true
    }
    private static fun instIsKCtorTy(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, ctorCi: u32, hd: u64, _ sp: Span<u64>, nP: usize) -> u64 spec { effects no_recursion } {
        var cTy: u64 = env.typeOf(ctorCi)
        let nCLp: usize = env.lvlParamCount(ctorCi)
        let nRLp: usize = arena.constLevelCount(hd)
        if nCLp > 0 && nRLp >= nCLp {
            var pN = Span<u32>(stack: 16)
            var act = Span<u32>(stack: 16)
            let off: usize = nRLp -% nCLp
            for k in 0..nCLp { pN[k] = env.lvlParamAt(ctorCi, k) }
            for k in 0..nCLp { act[k] = arena.constLevelAt(hd, off +% k) }
            cTy = Lean4EnvOps.instExprLevels(&arena, &lvls, cTy, pN[0..nCLp], act[0..nCLp])
        }
        for p in 0..nP {
            if ExprHandle.tag(cTy) != ExprHandle.tagForallE { return ExprHandle.invalid }
            let cb: u64 = arena.payloadB(cTy)
            cTy = ExprOps.instantiate1(&arena, body: cb, arg: sp[p], tier: 1)
        }
        cTy
    }
    private static fun tryReduceIsK(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32) -> u64 spec { effects no_recursion } {
        if ExprHandle.tag(e) != ExprHandle.tagApp { return ExprHandle.invalid }
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, e, &sp, &sc)
        let rCi: u32 = ExprHandle.tag(hd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(hd) as u32) : 0xFFFF_FFFF
        if rCi == 0xFFFF_FFFF || env.kindOf(rCi) != Lean4Const.kindRec || (env.flagsOf(rCi) & Lean4Const.flagIsK) == 0 { return ExprHandle.invalid }
        let nP: usize = env.numParamsOf(rCi)
        let nMot: usize = env.numMotivesOf(rCi)
        let nMin: usize = env.numMinorsOf(rCi)
        let nInd: usize = env.numIndicesOf(rCi)
        let majIdx: usize = nP +% nMot +% nMin +% nInd
        let indCi: u32 = env.lookup(env.extraNameOf(rCi))
        let ctorCi: u32 = indCi != 0xFFFF_FFFF ? env.lookup(env.extraNameOf(indCi)) : 0xFFFF_FFFF
        if sc <= majIdx || ctorCi == 0xFFFF_FFFF { return ExprHandle.invalid }
        let cTy: u64 = WhnfEngine.instIsKCtorTy(env, &arena, &lvls, ctorCi: ctorCi, hd: hd, sp, nP: nP)
        let majTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, sp[majIdx])
        if cTy == ExprHandle.invalid || !WhnfEngine.checkTypesDefEq(env, &arena, &lvls, &lctx, &nL, &nT, &nM, lhs: majTy, rhs: cTy, fuel: fuel) { return ExprHandle.invalid }
        Lean4EnvOps.mkApps(&arena, head: sp[nP +% nMot], sp, from: majIdx +% 1, to: sc)
    }
    private static fun whnfDriver(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, doDelta: bool, fuel: u32) -> u64 spec { effects no_recursion } {
        var cur: u64 = e
        for _ in 0..16 {
            cur = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, cur, doDelta: doDelta, fuel: fuel)
            let kr: u64 = WhnfEngine.tryReduceIsK(env, &arena, &lvls, &lctx, &nL, &nT, &nM, cur, fuel: fuel)
            if kr == ExprHandle.invalid { return cur }
            cur = kr
        }
        cur
    }
    /// Weak-head normal form without `δ`-unfolding (`β`/`ζ`/`Proj`/`Quot`/`ι`/`isK`/`Nat`, `no_recursion`).
    pub static fun whnfCore(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 128) -> u64 spec { effects no_recursion } {
        WhnfEngine.whnfDriver(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, doDelta: false, fuel: fuel)
    }
    /// Full weak-head normal form including lazy `δ` unfolding (never unfolds `Thm` or `Opaque`, `no_recursion`).
    pub static fun whnf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 128) -> u64 spec { effects no_recursion } {
        WhnfEngine.whnfDriver(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, doDelta: true, fuel: fuel)
    }
    private static fun deltaPrio(_ env: KernelEnv, _ arena: ExprArena, _ e: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var cur: u64 = e
        while ExprHandle.tag(cur) == ExprHandle.tagApp limit 64 { cur = arena.payloadA(cur) }
        let ci: u32 = ExprHandle.tag(cur) == ExprHandle.tagConst ? env.lookup(arena.payloadA(cur) as u32) : 0xFFFF_FFFF
        if ci == 0xFFFF_FFFF || env.kindOf(ci) != Lean4Const.kindDef { return 0 }
        let hk: u8 = env.hintKindOf(ci)
        if hk == Lean4Const.hintAbbrev { return 0x0000_0003_0000_0000 }
        let h64: u64 = env.hintHeightOf(ci)
        hk == Lean4Const.hintRegular ? (0x0000_0002_0000_0000 | h64) : 0x0000_0001_0000_0000
    }
    private static fun unfoldOnce(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ e: u64) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, e, &sp, &sc)
        let unf: u64 = ExprHandle.tag(hd) == ExprHandle.tagConst ? Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, hd) : ExprHandle.invalid
        unf == ExprHandle.invalid ? ExprHandle.invalid : Lean4EnvOps.mkApps(&arena, head: unf, sp, from: 0, to: sc)
    }
    private static fun isPropTy(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, tyH: u64, fuel: u32) -> bool spec { effects no_recursion } {
        if tyH == ExprHandle.invalid { return false }
        let rawS: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, tyH)
        let sH: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawS, doDelta: true, fuel: fuel)
        sH != ExprHandle.invalid && ExprHandle.tag(sH) == ExprHandle.tagSort && lvls.isZero(arena.payloadA(sH) as u32)
    }
    private static fun tryEtaStruct(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, ctorE: u64, otherE: u64, fuel: u32, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, ctorE, &sp, &sc)
        let cCi: u32 = ExprHandle.tag(hd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(hd) as u32) : 0xFFFF_FFFF
        if cCi == 0xFFFF_FFFF || env.kindOf(cCi) != Lean4Const.kindCtor { return false }
        let indN: u32 = env.extraNameOf(cCi)
        let iCi: u32 = env.lookup(indN)
        if iCi == 0xFFFF_FFFF || (env.flagsOf(iCi) & Lean4Const.flagIsStruct) == 0 || (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0 { return false }
        let nP: usize = env.numParamsOf(iCi)
        let nF: usize = env.numFieldsOf(cCi)
        if sc != nP +% nF { return false }
        let rawTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, otherE)
        let oTy: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawTy, doDelta: true, fuel: fuel)
        var osp = Span<u64>(stack: 32)
        var osc: usize = 0
        let ohd: u64 = Lean4EnvOps.collectSpine(arena, oTy, &osp, &osc)
        if ExprHandle.tag(ohd) != ExprHandle.tagConst || (arena.payloadA(ohd) as u32) != indN { return false }
        for f in 0..nF {
            let prj: u64 = arena.mkProj(typeNameId: indN, fieldIdx: f as u32, structH: otherE, tier: 1)
            Lean4EnvOps.push3(&stk, sp[nP +% f], prj, 0)
        }
        true
    }
    private static fun tryEtaFn(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, lamE: u64, othE: u64, swap: bool, fuel: u32, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let rawOt: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, othE)
        let ot: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawOt, doDelta: true, fuel: fuel)
        if ExprHandle.tag(ot) != ExprHandle.tagForallE { return false }
        let domH: u64 = arena.payloadA(lamE)
        let bodyH: u64 = arena.payloadB(lamE)
        let fvId: u32 = lctx.pushLocal(typeHandle: domH)
        let fv: u64 = arena.mkFVar(fvId, tier: 1)
        let l: u64 = ExprOps.instantiate1(&arena, body: bodyH, arg: fv, tier: 1)
        let r: u64 = arena.mkApp(othE, fv, tier: 1)
        Lean4EnvOps.push3(&stk, 0, 0, 1)
        Lean4EnvOps.push3(&stk, swap ? r : l, swap ? l : r, 0)
        true
    }
    private static fun tryEtaUnitPair(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a: u64, b: u64, fuel: u32, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let ra: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, a)
        let ta: u64 = WhnfEngine.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, ra, doDelta: true, fuel: fuel)
        var sp = Span<u64>(stack: 32)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, ta, &sp, &sc)
        let iCi: u32 = ExprHandle.tag(hd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(hd) as u32) : 0xFFFF_FFFF
        if iCi == 0xFFFF_FFFF || (env.flagsOf(iCi) & Lean4Const.flagIsStruct) == 0 || (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0 { return false }
        let cCi: u32 = env.lookup(env.extraNameOf(iCi))
        if cCi == 0xFFFF_FFFF || env.numFieldsOf(cCi) != 0 { return false }
        let rb: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, b)
        if rb == ExprHandle.invalid { return false }
        Lean4EnvOps.push3(&stk, ta, rb, 0)
        true
    }
    private static fun isNatSuccApp(_ env: KernelEnv, _ arena: ExprArena, _ e: u64) -> bool spec { effects no_alloc, no_recursion } {
        let sn: u32 = env.builtin(Lean4Const.biNatSucc)
        sn != 0xFFFF_FFFF && ExprHandle.tag(e) == ExprHandle.tagApp && ExprHandle.tag(arena.payloadA(e)) == ExprHandle.tagConst && (arena.payloadA(arena.payloadA(e)) as u32) == sn
    }
    private static fun tryExpandNatPair(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a: u64, b: u64, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let aLit: bool = ExprHandle.tag(a) == ExprHandle.tagNatLit
        if aLit == (ExprHandle.tag(b) == ExprHandle.tagNatLit) { return false }
        let litH: u64 = aLit ? a : b
        let othH: u64 = aLit ? b : a
        let id = arena.payloadA(litH) as u32
        if BigNatPool.limbCount(id, nL, nT, nM) == 0 {
            let zn: u32 = env.builtin(Lean4Const.biNatZero)
            if zn == 0xFFFF_FFFF { return false }
            let zH: u64 = arena.mkConst(nameId: zn, levels: [], tier: 1)
            Lean4EnvOps.push3(&stk, aLit ? zH : othH, aLit ? othH : zH, 0)
            return true
        }
        if !WhnfEngine.isNatSuccApp(env, arena, othH) { return false }
        let one: u32 = BigNatPool.fromU64(1, &nL, &nT, &nM)
        let pred: u32 = BigNatPool.sub(id, one, &nL, &nT, &nM)
        if pred == BigNatPool.invalidId { return false }
        let pH: u64 = arena.mkNatLit(pred as u64, tier: 1)
        Lean4EnvOps.push3(&stk, aLit ? pH : arena.payloadB(othH), aLit ? arena.payloadB(othH) : pH, 0)
        true
    }
    private static fun tryEtaOrNat(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a: u64, b: u64, fuel: u32, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        if WhnfEngine.tryExpandNatPair(env, &arena, &nL, &nT, &nM, a, b, &stk) { return true }
        let aLam: bool = ExprHandle.tag(a) == ExprHandle.tagLam
        let bLam: bool = ExprHandle.tag(b) == ExprHandle.tagLam
        if aLam && !bLam && WhnfEngine.tryEtaFn(env, &arena, &lvls, &lctx, &nL, &nT, &nM, lamE: a, othE: b, swap: false, fuel: fuel, &stk) { return true }
        if bLam && !aLam && WhnfEngine.tryEtaFn(env, &arena, &lvls, &lctx, &nL, &nT, &nM, lamE: b, othE: a, swap: true, fuel: fuel, &stk) { return true }
        WhnfEngine.tryEtaStruct(env, &arena, &lvls, lctx, &nL, &nT, &nM, ctorE: a, otherE: b, fuel: fuel, &stk)
            || WhnfEngine.tryEtaStruct(env, &arena, &lvls, lctx, &nL, &nT, &nM, ctorE: b, otherE: a, fuel: fuel, &stk)
            || WhnfEngine.tryEtaUnitPair(env, &arena, &lvls, lctx, &nL, &nT, &nM, a, b, fuel: fuel, &stk)
    }
    private static fun tryLazyDelta(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, a: u64, b: u64, a0: u64, b0: u64, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let pa: u64 = WhnfEngine.deltaPrio(env, arena, a)
        let pb: u64 = WhnfEngine.deltaPrio(env, arena, b)
        if pa == 0 && pb == 0 { return false }
        let na: u64 = pa >= pb ? WhnfEngine.unfoldOnce(env, &arena, &lvls, a) : a
        let nb: u64 = pb >= pa ? WhnfEngine.unfoldOnce(env, &arena, &lvls, b) : b
        if na == ExprHandle.invalid || nb == ExprHandle.invalid || (na == a && nb == b) { return false }
        Lean4EnvOps.push3(&stk, a0, b0, 2)
        Lean4EnvOps.push3(&stk, na, nb, 0)
        true
    }
    /// Returns `0` = unequal, `1` = equal (cache `(a0, b0)`), `2` = sub-goals pushed onto `stk`.
    private static fun stepDefEqPair(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a0: u64, b0: u64, fuel: u32, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let a: u64 = WhnfEngine.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a0, fuel: fuel)
        let b: u64 = WhnfEngine.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, b0, fuel: fuel)
        if a == ExprHandle.invalid || b == ExprHandle.invalid { return 0 }
        if a == b { return 1 }
        let aTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, a)
        if WhnfEngine.isPropTy(env, &arena, &lvls, lctx, &nL, &nT, &nM, tyH: aTy, fuel: fuel) {
            let bTy: u64 = Lean4EnvOps.inferLite(env, &arena, &lvls, lctx, b)
            if bTy == ExprHandle.invalid { return 0 }
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, aTy, bTy, 0)
            return 2
        }
        if WhnfEngine.tryLazyDelta(env, &arena, &lvls, a, b, a0, b0, &stk) || WhnfEngine.tryEtaOrNat(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a, b, fuel: fuel, &stk) { return 2 }
        // Lean 4 is_def_eq fallback: if neither head was a delta Const, reduce stuck Proj/Rec/Quot with full whnf (doDelta=true)!
        let wa: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a, fuel: fuel)
        let wb: u64 = WhnfEngine.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, b, fuel: fuel)
        if wa == ExprHandle.invalid || wb == ExprHandle.invalid { return 0 }
        if wa != a || wb != b {
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, wa, wb, 0)
            return 2
        }
        WhnfEngine.stepStructural(&arena, &lvls, &lctx, nL, nT, nM, a, b, a0, b0, &stk)
    }
    /// Iterative (`no_recursion`) Lean 4.34 definitional equality with `letVersion`-keyed cache,
    /// lazy `δ`-unfolding, `Prop` proof irrelevance (`isDefEq(tTy, sTy)`), and function + structure `η`.
    pub static fun isDefEq(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ t0: u64, _ s0: u64, fuel: u32 = 256) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 96)
        defer {
            while lctx.count() > baseCtx limit 256 { _ = lctx.pop() }
            stk.release()
        }
        Lean4EnvOps.push3(&stk, t0, s0, 0)
        var steps: u32 = 0
        while stk.count >= 3 limit 65_536 {
            let kind: u64 = stk.popOr(0)
            let b0: u64 = stk.popOr(ExprHandle.invalid)
            let a0: u64 = stk.popOr(ExprHandle.invalid)
            if kind == 1 {
                _ = lctx.pop()
                continue
            }
            if kind == 2 {
                cache.insert(a0, b0, letVer: lctx.letVersion)
                continue
            }
            steps +%= 1
            if steps > fuel *% 8 || a0 == ExprHandle.invalid || b0 == ExprHandle.invalid { return false }
            if a0 == b0 || cache.contains(a0, b0, letVer: lctx.letVersion) { continue }
            let st: u8 = WhnfEngine.stepDefEqPair(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a0: a0, b0: b0, fuel: fuel, &stk)
            if st == 0 { return false }
            if st == 1 { cache.insert(a0, b0, letVer: lctx.letVersion) }
        }
        true
    }
}
