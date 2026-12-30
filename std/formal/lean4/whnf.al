/// `al.std.formal.lean4.whnf` — Iterative (`no_recursion`) Lean 4.34 CIC Weak-Head Normal Form Engine.
///
/// Implements `β`, `ζ`, `Proj`, `Quot.lift`, `RecRule` (`ι`), lazy structure-eta recursor reduction,
/// `isK` / `Unit` singleton recursor reduction (including under `Proj`), and 15-op kernel `Nat.*` reduction.
///
/// ```al
/// var env = KernelEnv.create()
/// var arena = ExprArena.create()
/// var lvls = LevelArena(capacity: 32)
/// var lctx = LocalCtx.create()
/// var nL = Span<u32>(stack: 16)
/// var nT = Span<u32>(stack: 8)
/// var nM: Span<u32> = [0, 0]
/// let s0 = arena.mkSort(0, tier: 0)
/// expect(WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, s0) == s0)
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.whnf

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.env
use al.std.formal.lean4.levels
use al.std.formal.lean4.reduce_lit

/// Pure iterative (`no_recursion`) Lean 4.34 weak-head normal form & structural DefEq building blocks.
pub struct WhnfCore: Sendable {
    private static fun applyRecRule(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, rCi: u32, recH: u64, _ args: Span<u64>, argc: usize, majW: u64) -> u64 spec { effects no_recursion } {
        let nP: usize = env.numParamsOf(rCi)
        let nMotMin: usize = env.numMotivesOf(rCi) +% env.numMinorsOf(rCi)
        let majIdx: usize = nP +% nMotMin +% env.numIndicesOf(rCi)
        if argc <= majIdx { return ExprHandle.invalid }
        var cArgs = Span<u64>(stack: 64)
        var cArgc: usize = 0
        let cHd: u64 = Lean4EnvOps.collectSpine(arena, majW, &cArgs, &cArgc)
        if ExprHandle.tag(cHd) != ExprHandle.tagConst { return ExprHandle.invalid }
        let cName = arena.payloadA(cHd) as u32
        let cCi: u32 = env.lookup(cName)
        let cNP: usize = cCi != 0xFFFF_FFFF ? env.numParamsOf(cCi) : nP
        for k in 0..env.ruleCount(rCi) {
            let rf: usize = env.ruleFields(rCi, k)
            if env.ruleCtor(rCi, k) == cName && cArgc == cNP +% rf {
                let rhs: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: rCi, cH: recH, body: env.ruleRhsAt(rCi, k))
                let r0: u64 = Lean4EnvOps.mkApps(&arena, head: rhs, args, from: 0, to: nP +% nMotMin)
                let r1: u64 = Lean4EnvOps.mkApps(&arena, head: r0, cArgs, from: cNP, to: cArgc)
                return Lean4EnvOps.mkApps(&arena, head: r1, args, from: majIdx +% 1, to: argc)
            }
        }
        ExprHandle.invalid
    }
    private static fun tryEtaStructRec(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, rCi: u32, recH: u64, _ args: Span<u64>, argc: usize, majW: u64) -> u64 spec { effects no_recursion } {
        let indN: u32 = env.extraNameOf(rCi)
        let iCi: u32 = env.lookup(indN)
        if iCi == 0xFFFF_FFFF || (env.flagsOf(iCi) & Lean4Const.flagIsStruct) == 0 || (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0 { return ExprHandle.invalid }
        let cName: u32 = env.extraNameOf(iCi)
        if env.lookup(cName) == 0xFFFF_FFFF || env.ruleCount(rCi) != 1 || env.ruleCtor(rCi, 0) != cName { return ExprHandle.invalid }
        let nP: usize = env.numParamsOf(rCi)
        let nMotMin: usize = env.numMotivesOf(rCi) +% env.numMinorsOf(rCi)
        let majIdx: usize = nP +% nMotMin +% env.numIndicesOf(rCi)
        let nF: usize = env.ruleFields(rCi, 0)
        if env.numIndicesOf(rCi) != 0 || argc <= majIdx || nF > 64 { return ExprHandle.invalid }
        var projs = Span<u64>(stack: 64)
        for f in 0..nF { projs[f] = arena.mkProj(typeNameId: indN, fieldIdx: f as u32, structH: majW, tier: 1) }
        let rhs: u64 = Lean4EnvOps.instConstBody(env, &arena, &lvls, ci: rCi, cH: recH, body: env.ruleRhsAt(rCi, 0))
        let r0: u64 = Lean4EnvOps.mkApps(&arena, head: rhs, args, from: 0, to: nP +% nMotMin)
        let r1: u64 = Lean4EnvOps.mkApps(&arena, head: r0, projs, from: 0, to: nF)
        Lean4EnvOps.mkApps(&arena, head: r1, args, from: majIdx +% 1, to: argc)
    }
    private static fun finishProjOrQuot(_ env: KernelEnv, _ arena: inout ExprArena, fKind: u64, fExpr: u64, subRes: u64) -> u64 spec { effects no_recursion } {
        var cSp = Span<u64>(stack: 64)
        var cSc: usize = 0
        let cHd: u64 = Lean4EnvOps.collectSpine(arena, subRes, &cSp, &cSc)
        if fKind == 2 {
            let sName = (arena.payloadA(fExpr) & 0xFFFF_FFFF) as u32
            let fIdx = (arena.payloadA(fExpr) >> 32) as usize
            let iCi: u32 = env.lookup(sName)
            let okC: bool = iCi != 0xFFFF_FFFF && ExprHandle.tag(cHd) == ExprHandle.tagConst && (arena.payloadA(cHd) as u32) == env.extraNameOf(iCi)
            let pos: usize = (iCi != 0xFFFF_FFFF ? env.numParamsOf(iCi) : 0) +% fIdx
            return (okC && pos < cSc) ? cSp[pos] : fExpr
        }
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        _ = Lean4EnvOps.collectSpine(arena, fExpr, &sp, &sc)
        let qMk: u32 = env.builtin(Lean4Const.biQuotMk)
        if qMk != 0xFFFF_FFFF && ExprHandle.tag(cHd) == ExprHandle.tagConst && (arena.payloadA(cHd) as u32) == qMk && cSc == 3 && sc >= 6 {
            let r0: u64 = arena.mkApp(sp[3], cSp[2], tier: 1)
            return Lean4EnvOps.mkApps(&arena, head: r0, sp, from: 6, to: sc)
        }
        fExpr
    }
    private static fun finishNatArgFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, recH: u64, sp: inout Span<u64>, _ info: Span<u64>, subRes: u64) -> u64 spec { effects no_recursion } {
        let sc = info[0] as usize
        let aIdx = info[1] as usize
        let fExpr: u64 = info[2]
        let doDelta: bool = info[3] != 0
        var normSub: u64 = subRes
        if ExprHandle.tag(normSub) == ExprHandle.tagConst && (arena.payloadA(normSub) as u32) == env.builtin(Lean4Const.biNatZero) {
            normSub = arena.mkNatLit(0x8000_0000_0000_0000, tier: 1)
        }
        if aIdx < sc && normSub != sp[aIdx] {
            sp[aIdx] = normSub
            return Lean4EnvOps.mkApps(&arena, head: recH, sp, from: 0, to: sc)
        }
        if doDelta && ExprHandle.tag(recH) == ExprHandle.tagConst {
            let unf: u64 = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, recH)
            if unf != ExprHandle.invalid { return Lean4EnvOps.mkApps(&arena, head: unf, sp, from: 0, to: sc) }
        }
        fExpr
    }
    private static fun finishFrame(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ fInfo: Span<u64>, subRes: u64) -> u64 spec { effects no_recursion } {
        let fKind: u64 = fInfo[0]
        let fArg: u64 = fInfo[1]
        let fExpr: u64 = fInfo[2]
        let doDelta: bool = fInfo[3] != 0
        if fKind == 2 || fKind == 3 { return WhnfCore.finishProjOrQuot(env, &arena, fKind: fKind, fExpr: fExpr, subRes: subRes) }
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let recH: u64 = Lean4EnvOps.collectSpine(arena, fExpr, &sp, &sc)
        if fKind == 1 { return subRes == recH ? fExpr : Lean4EnvOps.mkApps(&arena, head: subRes, sp, from: 0, to: sc) }
        if fKind == 5 { return WhnfCore.finishNatArgFrame(env, &arena, &lvls, recH: recH, &sp, [sc as u64, fArg, fExpr, fInfo[3]], subRes: subRes) }
        let majW: u64 = ExprHandle.tag(subRes) == ExprHandle.tagNatLit ? Lean4LitOps.expandNatLit(env, &arena, &nL, &nT, &nM, subRes) : subRes
        let rCi: u32 = env.lookup(arena.payloadA(recH) as u32)
        let app: u64 = WhnfCore.applyRecRule(env, &arena, &lvls, rCi: rCi, recH: recH, sp, argc: sc, majW: majW)
        if app != ExprHandle.invalid { return app }
        let etaApp: u64 = WhnfCore.tryEtaStructRec(env, &arena, &lvls, rCi: rCi, recH: recH, sp, argc: sc, majW: subRes)
        etaApp != ExprHandle.invalid ? etaApp : fExpr
    }
    private static fun stepRecConst(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, ci: u32, cur: u64, hd: u64, _ sp: Span<u64>, sc: usize, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        let mIdx: usize = env.numParamsOf(ci) +% env.numMotivesOf(ci) +% env.numMinorsOf(ci) +% env.numIndicesOf(ci)
        if sc <= mIdx { return ExprHandle.invalid }
        let directApp: u64 = WhnfCore.applyRecRule(env, &arena, &lvls, rCi: ci, recH: hd, sp, argc: sc, majW: sp[mIdx])
        if directApp != ExprHandle.invalid { return directApp }
        let lazyEta: u64 = WhnfCore.tryEtaStructRec(env, &arena, &lvls, rCi: ci, recH: hd, sp, argc: sc, majW: sp[mIdx])
        if lazyEta != ExprHandle.invalid { return lazyEta }
        Lean4EnvOps.push3(&frames, cur, 0, 4)
        sp[mIdx]
    }
    private static fun stepAppConst(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>, _ sp: Span<u64>, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        let cur: u64 = info[0]
        let hd: u64 = info[1]
        let sc = info[2] as usize
        let doDelta: bool = info[3] != 0
        let nId = arena.payloadA(hd) as u32
        if nId == env.builtin(Lean4Const.biQuotLift) && sc >= 6 {
            Lean4EnvOps.push3(&frames, cur, 0, 3)
            return sp[5]
        }
        let nr: u64 = Lean4LitOps.tryReduceNat(env, &arena, &nL, &nT, &nM, [nId as u64, cur, sc as u64, info[3]], sp, &frames)
        if nr != ExprHandle.invalid { return nr }
        let ci: u32 = env.lookup(nId)
        if ci != 0xFFFF_FFFF && env.kindOf(ci) == Lean4Const.kindRec && (env.flagsOf(ci) & Lean4Const.flagIsK) == 0 {
            let rr: u64 = WhnfCore.stepRecConst(env, &arena, &lvls, ci: ci, cur: cur, hd: hd, sp, sc: sc, &frames)
            if rr != ExprHandle.invalid { return rr }
        }
        let unf: u64 = doDelta ? Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, hd) : ExprHandle.invalid
        unf == ExprHandle.invalid ? ExprHandle.invalid : Lean4EnvOps.mkApps(&arena, head: unf, sp, from: 0, to: sc)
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
            return WhnfCore.stepAppConst(env, &arena, &lvls, &nL, &nT, &nM, [cur, hd, sc as u64, doDelta ? 1 : 0], sp, &frames)
        }
        if htg == ExprHandle.tagFVar || htg == ExprHandle.tagLetE || htg == ExprHandle.tagProj {
            Lean4EnvOps.push3(&frames, cur, 0, 1)
            return hd
        }
        ExprHandle.invalid
    }
    private static fun stepOneWhnf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, cur: u64, doDelta: bool, frames: inout Array<u64>) -> u64 spec { effects no_recursion } {
        let tg: u32 = ExprHandle.tag(cur)
        if tg == ExprHandle.tagFVar { return lctx.lookupLetVal(arena.payloadA(cur) as u32) }
        if tg == ExprHandle.tagLetE {
            let lb: u64 = arena.payloadB(cur)
            let lv: u64 = arena.letValue(cur)
            return ExprOps.instantiate1(&arena, body: lb, arg: lv, tier: 1)
        }
        if tg == ExprHandle.tagProj && env.lookup((arena.payloadA(cur) & 0xFFFF_FFFF) as u32) != 0xFFFF_FFFF {
            Lean4EnvOps.push3(&frames, cur, 0, 2)
            return arena.payloadB(cur)
        }
        if tg == ExprHandle.tagApp { return WhnfCore.stepAppWhnf(env, &arena, &lvls, &nL, &nT, &nM, cur: cur, doDelta: doDelta, &frames) }
        (tg == ExprHandle.tagConst && doDelta) ? Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, cur) : ExprHandle.invalid
    }
    /// Iterative non-recursive WHNF core loop (without outer `isK` loop).
    pub static fun whnfFlat(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e0: u64, doDelta: bool, fuel: u32) -> u64 spec { effects no_recursion } {
        var frames = Array<u64>(capacity: 64)
        defer { frames.release() }
        var cur: u64 = e0
        var rem: u32 = fuel *% 128
        while rem > 0 limit 8_388_608 {
            rem -%= 1
            if cur == ExprHandle.invalid { return ExprHandle.invalid }
            let stepped: u64 = WhnfCore.stepOneWhnf(env, &arena, &lvls, lctx, &nL, &nT, &nM, cur: cur, doDelta: doDelta, &frames)
            if stepped != ExprHandle.invalid {
                cur = stepped
                continue
            }
            var resumed = false
            while frames.count >= 3 limit 512 {
                let fk: u64 = frames.popOr(0)
                let fa: u64 = frames.popOr(0)
                let fe: u64 = frames.popOr(cur)
                let next: u64 = WhnfCore.finishFrame(env, &arena, &lvls, &nL, &nT, &nM, [fk, fa, fe, doDelta ? 1 : 0], subRes: cur)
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
    /// Structural DefEq step for `App`, `Lam`, `ForallE`, `Proj` (shared by `checkTypesDefEq` and `WhnfEngine.isDefEq`).
    pub static fun stepBinderOrProj(_ arena: inout ExprArena, _ lctx: inout LocalCtx, ta: u32, _ pair: Span<u64>, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let a: u64 = pair[0]
        let b: u64 = pair[1]
        let a0: u64 = pair[2]
        let b0: u64 = pair[3]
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
            let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: aDom), tier: 1)
            let ia: u64 = ExprOps.instantiate1(&arena, body: aBody, arg: fv, tier: 1)
            let ib: u64 = ExprOps.instantiate1(&arena, body: bBody, arg: fv, tier: 1)
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, 0, 0, 1)
            Lean4EnvOps.push3(&stk, ia, ib, 0)
            Lean4EnvOps.push3(&stk, aDom, bDom, 0)
            return 2
        }
        if ta == ExprHandle.tagProj && arena.payloadA(a) == arena.payloadA(b) {
            Lean4EnvOps.push3(&stk, a0, b0, 2)
            Lean4EnvOps.push3(&stk, arena.payloadB(a), arena.payloadB(b), 0)
            return 2
        }
        0
    }
    private static fun eqStrLit(_ arena: ExprArena, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let la: usize = arena.strLen(a)
        if la != arena.strLen(b) { return false }
        for k in 0..la { if arena.strByteAt(a, k) != arena.strByteAt(b, k) { return false } }
        true
    }
    private static fun eqConst(_ arena: ExprArena, _ lvls: inout LevelArena, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let na: usize = arena.constLevelCount(a)
        if arena.payloadA(a) != arena.payloadA(b) || na != arena.constLevelCount(b) { return false }
        for k in 0..na { if !lvls.isEquiv(arena.constLevelAt(a, k), arena.constLevelAt(b, k)) { return false } }
        true
    }
    /// Full structural DefEq dispatch for equal-tag terms (`Sort`, `NatLit`, `StrLit`, `Const`, `App`, `Lam`, `ForallE`, `Proj`).
    pub static fun stepStructural(_ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: Span<u32>, nT: Span<u32>, nM: Span<u32>, _ pair: Span<u64>, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let a: u64 = pair[0]
        let b: u64 = pair[1]
        let ta: u32 = ExprHandle.tag(a)
        if ta != ExprHandle.tag(b) { return 0 }
        if ta == ExprHandle.tagSort { return lvls.isEquiv(arena.payloadA(a) as u32, arena.payloadA(b) as u32) ? 1 : 0 }
        if ta == ExprHandle.tagNatLit { return Lean4LitOps.natLitEq(arena.payloadA(a), arena.payloadA(b), nL, nT, nM) ? 1 : 0 }
        if ta == ExprHandle.tagStrLit { return WhnfCore.eqStrLit(arena, a, b) ? 1 : 0 }
        if ta == ExprHandle.tagConst { return WhnfCore.eqConst(arena, &lvls, a, b) ? 1 : 0 }
        WhnfCore.stepBinderOrProj(&arena, &lctx, ta: ta, pair, &stk)
    }
    /// Returns `true` iff `tyH` reduces to `Sort 0` (`Prop`).
    pub static fun isPropTy(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, tyH: u64, fuel: u32) -> bool spec { effects no_recursion } {
        if tyH == ExprHandle.invalid { return false }
        let rawS: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, tyH)
        let sH: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawS, doDelta: true, fuel: fuel)
        sH != ExprHandle.invalid && ExprHandle.tag(sH) == ExprHandle.tagSort && lvls.isZero(arena.payloadA(sH) as u32)
    }
    private static fun pushPropPairIfProp(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ req: Span<u64>, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let a: u64 = req[0]
        let b: u64 = req[1]
        if ExprHandle.tag(a) == ExprHandle.tagForallE || ExprHandle.tag(a) == ExprHandle.tagSort || ExprHandle.tag(b) == ExprHandle.tagForallE || ExprHandle.tag(b) == ExprHandle.tagSort { return 0 }
        let aTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, a)
        if !WhnfCore.isPropTy(env, &arena, &lvls, lctx, &nL, &nT, &nM, tyH: aTy, fuel: req[2] as u32) { return 0 }
        let bTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, b)
        if bTy == ExprHandle.invalid { return 2 }
        Lean4EnvOps.push3(&stk, aTy, bTy, 0)
        1
    }
    private static fun checkTypesDefEq(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, lhs: u64, rhs: u64, fuel: u32) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 48)
        defer {
            while lctx.count() > baseCtx limit 256 { _ = lctx.pop() }
            stk.release()
        }
        Lean4EnvOps.push3(&stk, lhs, rhs, 0)
        while stk.count >= 3 limit 1024 {
            let k: u64 = stk.popOr(0)
            let b0: u64 = stk.popOr(ExprHandle.invalid)
            let a0: u64 = stk.popOr(ExprHandle.invalid)
            if k == 1 { _ = lctx.pop()
                continue }
            if k == 2 { continue }
            let a: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, a0, doDelta: true, fuel: fuel)
            let b: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, b0, doDelta: true, fuel: fuel)
            if a == ExprHandle.invalid || b == ExprHandle.invalid { return false }
            if a == b { continue }
            let pr: u8 = WhnfCore.pushPropPairIfProp(env, &arena, &lvls, lctx, &nL, &nT, &nM, [a, b, fuel as u64], &stk)
            if pr == 2 { return false }
            if pr == 1 { continue }
            if WhnfCore.stepStructural(&arena, &lvls, &lctx, nL, nT, nM, [a, b, a0, b0], &stk) == 0 { return false }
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
    private static fun resolveIsKCtor(_ env: KernelEnv, rCi: u32, nMin: usize) -> u32 spec { effects no_alloc, no_recursion } {
        let indCi: u32 = env.lookup(env.extraNameOf(rCi))
        let ctorCi: u32 = indCi != 0xFFFF_FFFF ? env.lookup(env.extraNameOf(indCi)) : 0xFFFF_FFFF
        if ctorCi == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let isK: bool = (env.flagsOf(rCi) & Lean4Const.flagIsK) != 0
        let isUnitRec: bool = (env.flagsOf(indCi) & Lean4Const.flagIsStruct) != 0 && env.numFieldsOf(ctorCi) == 0 && nMin == 1
        (isK || isUnitRec) ? ctorCi : 0xFFFF_FFFF
    }
    private static fun tryReduceIsK(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32) -> u64 spec { effects no_recursion } {
        if ExprHandle.tag(e) != ExprHandle.tagApp { return ExprHandle.invalid }
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, e, &sp, &sc)
        let rCi: u32 = ExprHandle.tag(hd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(hd) as u32) : 0xFFFF_FFFF
        if rCi == 0xFFFF_FFFF || env.kindOf(rCi) != Lean4Const.kindRec { return ExprHandle.invalid }
        let nP: usize = env.numParamsOf(rCi)
        let nMot: usize = env.numMotivesOf(rCi)
        let nMin: usize = env.numMinorsOf(rCi)
        let majIdx: usize = nP +% nMot +% nMin +% env.numIndicesOf(rCi)
        let ctorCi: u32 = sc > majIdx ? WhnfCore.resolveIsKCtor(env, rCi: rCi, nMin: nMin) : 0xFFFF_FFFF
        if ctorCi == 0xFFFF_FFFF { return ExprHandle.invalid }
        let cTy: u64 = WhnfCore.instIsKCtorTy(env, &arena, &lvls, ctorCi: ctorCi, hd: hd, sp, nP: nP)
        let majTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, sp[majIdx])
        if cTy == ExprHandle.invalid || !WhnfCore.checkTypesDefEq(env, &arena, &lvls, &lctx, &nL, &nT, &nM, lhs: majTy, rhs: cTy, fuel: fuel) { return ExprHandle.invalid }
        Lean4EnvOps.mkApps(&arena, head: sp[nP +% nMot], sp, from: majIdx +% 1, to: sc)
    }
    private static fun tryReduceProjIsK(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, cur: u64, doDelta: bool, fuel: u32) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = ExprHandle.tag(cur) == ExprHandle.tagApp ? Lean4EnvOps.collectSpine(arena, cur, &sp, &sc) : cur
        if ExprHandle.tag(hd) != ExprHandle.tagProj { return ExprHandle.invalid }
        let sb: u64 = arena.payloadB(hd)
        let s0: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, sb, doDelta: doDelta, fuel: fuel)
        let ks: u64 = WhnfCore.tryReduceIsK(env, &arena, &lvls, &lctx, &nL, &nT, &nM, s0, fuel: fuel)
        if ks == ExprHandle.invalid { return ExprHandle.invalid }
        let pa: u64 = arena.payloadA(hd)
        let np: u64 = arena.mkProj(typeNameId: (pa & 0xFFFF_FFFF) as u32, fieldIdx: (pa >> 32) as u32, structH: ks, tier: 1)
        sc == 0 ? np : Lean4EnvOps.mkApps(&arena, head: np, sp, from: 0, to: sc)
    }
    private static fun whnfDriver(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, doDelta: bool, fuel: u32) -> u64 spec { effects no_recursion } {
        var cur: u64 = e
        for _ in 0..32 {
            cur = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, cur, doDelta: doDelta, fuel: fuel)
            let kr: u64 = WhnfCore.tryReduceIsK(env, &arena, &lvls, &lctx, &nL, &nT, &nM, cur, fuel: fuel)
            if kr != ExprHandle.invalid {
                cur = kr
                continue
            }
            let pr: u64 = WhnfCore.tryReduceProjIsK(env, &arena, &lvls, &lctx, &nL, &nT, &nM, cur: cur, doDelta: doDelta, fuel: fuel)
            if pr != ExprHandle.invalid {
                cur = pr
                continue
            }
            return cur
        }
        cur
    }
    /// Weak-head normal form without `δ`-unfolding (`β`/`ζ`/`Proj`/`Quot`/`ι`/`isK`/`Nat`, `no_recursion`).
    pub static fun whnfCore(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 16_384) -> u64 spec { effects no_recursion } {
        WhnfCore.whnfDriver(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, doDelta: false, fuel: fuel)
    }
    /// Full weak-head normal form including lazy `δ` unfolding (`Def` & `Thm`, never `Opaque`/`Axiom`, `no_recursion`).
    pub static fun whnf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 16_384) -> u64 spec { effects no_recursion } {
        WhnfCore.whnfDriver(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, doDelta: true, fuel: fuel)
    }
}
