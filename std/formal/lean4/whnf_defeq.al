/// `al.std.formal.lean4.whnf_defeq` — Iterative (`no_recursion`) Lean 4.34 CIC Definitional Equality Engine.
///
/// Implements lazy `δ`-unfolding with speculative same-head backtracking, `Prop` proof irrelevance,
/// function + structure + `Unit` `η`, `NatLit`/`StrLit` expansion, and `letVersion`-keyed caching.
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
/// let b0 = arena.mkBVar(0, tier: 0)
/// let lam = arena.mkLam(tyH: s0, bodyH: b0, tier: 0)
/// let app = arena.mkApp(lam, s0, tier: 0)
/// expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, app, s0))
/// cache.deallocate()
/// lctx.deallocate()
/// lvls.deallocate()
/// arena.deallocate()
/// env.deallocate()
/// ```
proven mod al.std.formal.lean4.whnf_defeq

use al.std.collections.array
use al.std.formal.lean4.arena
use al.std.formal.lean4.env
use al.std.formal.lean4.levels
use al.std.formal.lean4.reduce_lit
use al.std.formal.lean4.whnf

/// Pure iterative (`no_recursion`) Lean 4.34 WHNF facade and definitional equality engine.
pub struct WhnfEngine: Sendable {
    /// Weak-head normal form without `δ`-unfolding (`β`/`ζ`/`Proj`/`Quot`/`ι`/`isK`/`Nat`, `no_recursion`).
    pub static fun whnfCore(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 16_384) -> u64 spec { effects no_recursion } {
        WhnfCore.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, fuel: fuel)
    }
    /// Full weak-head normal form including lazy `δ` unfolding (`Def` & `Thm`, never `Opaque`/`Axiom`, `no_recursion`).
    pub static fun whnf(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32 = 16_384) -> u64 spec { effects no_recursion } {
        WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, e, fuel: fuel)
    }
    private static fun deltaPrio(_ env: KernelEnv, _ arena: ExprArena, _ e: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var cur: u64 = e
        while ExprHandle.tag(cur) == ExprHandle.tagApp limit 64 { cur = arena.payloadA(cur) }
        let ci: u32 = ExprHandle.tag(cur) == ExprHandle.tagConst ? env.lookup(arena.payloadA(cur) as u32) : 0xFFFF_FFFF
        if ci == 0xFFFF_FFFF { return 0 }
        let k: u8 = env.kindOf(ci)
        if k == Lean4Const.kindThm { return 1 }
        if k != Lean4Const.kindDef { return 0 }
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
    private static fun tryElimProjAbbrev(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ e: u64, fuel: u32) -> u64 spec { effects no_recursion } {
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, e, &sp, &sc)
        if ExprHandle.tag(hd) != ExprHandle.tagProj { return e }
        let s0: u64 = arena.payloadB(hd)
        var ssp = Span<u64>(stack: 64)
        var ssc: usize = 0
        let shd: u64 = Lean4EnvOps.collectSpine(arena, s0, &ssp, &ssc)
        let sci: u32 = ExprHandle.tag(shd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(shd) as u32) : 0xFFFF_FFFF
        if sci == 0xFFFF_FFFF || env.kindOf(sci) != Lean4Const.kindDef || env.hintKindOf(sci) != Lean4Const.hintAbbrev { return e }
        let sunf: u64 = Lean4EnvOps.unfoldConstVal(env, &arena, &lvls, shd)
        if sunf == ExprHandle.invalid { return e }
        let ns: u64 = Lean4EnvOps.mkApps(&arena, head: sunf, ssp, from: 0, to: ssc)
        let pa: u64 = arena.payloadA(hd)
        let np: u64 = arena.mkProj(typeNameId: (pa & 0xFFFF_FFFF) as u32, fieldIdx: (pa >> 32) as u32, structH: ns, tier: 1)
        let cand: u64 = Lean4EnvOps.mkApps(&arena, head: np, sp, from: 0, to: sc)
        let w: u64 = WhnfCore.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, cand, fuel: fuel)
        if w == ExprHandle.invalid { return e }
        var wsp = Span<u64>(stack: 64)
        var wsc: usize = 0
        let whd: u64 = Lean4EnvOps.collectSpine(arena, w, &wsp, &wsc)
        ExprHandle.tag(whd) == ExprHandle.tagProj ? e : w
    }
    private static fun tryEtaStruct(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let ctorE: u64 = info[0]
        let otherE: u64 = info[1]
        let fuel = info[2] as u32
        var sp = Span<u64>(stack: 64)
        var sc: usize = 0
        let hd: u64 = Lean4EnvOps.collectSpine(arena, ctorE, &sp, &sc)
        let cCi: u32 = ExprHandle.tag(hd) == ExprHandle.tagConst ? env.lookup(arena.payloadA(hd) as u32) : 0xFFFF_FFFF
        if cCi == 0xFFFF_FFFF || env.kindOf(cCi) != Lean4Const.kindCtor { return false }
        let sName: u32 = env.extraNameOf(cCi)
        let iCi: u32 = env.lookup(sName)
        if iCi == 0xFFFF_FFFF || (env.flagsOf(iCi) & Lean4Const.flagIsStruct) == 0 || (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0 { return false }
        let nP: usize = env.numParamsOf(cCi)
        let nF: usize = env.numFieldsOf(cCi)
        if sc != nP +% nF { return false }
        let rawOt: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, otherE)
        let ot: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawOt, doDelta: true, fuel: fuel)
        var tSp = Span<u64>(stack: 64)
        var tSc: usize = 0
        let tHd: u64 = Lean4EnvOps.collectSpine(arena, ot, &tSp, &tSc)
        if ExprHandle.tag(tHd) != ExprHandle.tagConst || (arena.payloadA(tHd) as u32) != sName || tSc != nP { return false }
        for f in 0..nF {
            let pr: u64 = arena.mkProj(typeNameId: sName, fieldIdx: f as u32, structH: otherE, tier: 1)
            Lean4EnvOps.push3(&stk, sp[nP +% f], pr, 0)
        }
        true
    }
    private static fun tryEtaFn(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let lamE: u64 = info[0]
        let othE: u64 = info[1]
        let swap: bool = info[2] != 0
        let fuel = info[3] as u32
        let rawOt: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, othE)
        let ot: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawOt, doDelta: true, fuel: fuel)
        if ExprHandle.tag(ot) != ExprHandle.tagForallE { return false }
        let dom: u64 = arena.payloadA(lamE)
        let body: u64 = arena.payloadB(lamE)
        let fv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: dom), tier: 1)
        let lb: u64 = ExprOps.instantiate1(&arena, body: body, arg: fv, tier: 1)
        let app: u64 = arena.mkApp(othE, fv, tier: 1)
        Lean4EnvOps.push3(&stk, 0, 0, 1)
        Lean4EnvOps.push3(&stk, swap ? app : lb, swap ? lb : app, 0)
        true
    }
    private static fun tryEtaUnitPair(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let a: u64 = info[0]
        let b: u64 = info[1]
        let fuel = info[2] as u32
        let rawTa: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, a)
        let ta: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawTa, doDelta: true, fuel: fuel)
        var tSp = Span<u64>(stack: 64)
        var tSc: usize = 0
        let tHd: u64 = ta != ExprHandle.invalid ? Lean4EnvOps.collectSpine(arena, ta, &tSp, &tSc) : ExprHandle.invalid
        let iCi: u32 = (tHd != ExprHandle.invalid && ExprHandle.tag(tHd) == ExprHandle.tagConst) ? env.lookup(arena.payloadA(tHd) as u32) : 0xFFFF_FFFF
        if iCi == 0xFFFF_FFFF || (env.flagsOf(iCi) & Lean4Const.flagIsStruct) == 0 || (env.flagsOf(iCi) & Lean4Const.flagIsProp) != 0 { return false }
        let cCi: u32 = env.lookup(env.extraNameOf(iCi))
        if cCi == 0xFFFF_FFFF || env.numFieldsOf(cCi) != 0 || tSc != env.numParamsOf(iCi) { return false }
        let rawTb: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, b)
        let tb: u64 = WhnfCore.whnfFlat(env, &arena, &lvls, lctx, &nL, &nT, &nM, rawTb, doDelta: true, fuel: fuel)
        if tb == ExprHandle.invalid { return false }
        Lean4EnvOps.push3(&stk, ta, tb, 0)
        true
    }
    private static fun isNatSuccApp(_ env: KernelEnv, _ arena: ExprArena, _ e: u64) -> bool spec { effects no_alloc, no_recursion } {
        let sn: u32 = env.builtin(Lean4Const.biNatSucc)
        sn != 0xFFFF_FFFF && ExprHandle.tag(e) == ExprHandle.tagApp && ExprHandle.tag(arena.payloadA(e)) == ExprHandle.tagConst && (arena.payloadA(arena.payloadA(e)) as u32) == sn
    }
    private static fun tryExpandStrPair(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a: u64, b: u64, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let aStr: bool = ExprHandle.tag(a) == ExprHandle.tagStrLit
        if aStr == (ExprHandle.tag(b) == ExprHandle.tagStrLit) { return false }
        let ex: u64 = Lean4LitOps.expandStrLit(env, &arena, &nL, &nT, &nM, aStr ? a : b)
        if ex == ExprHandle.invalid { return false }
        Lean4EnvOps.push3(&stk, aStr ? ex : a, aStr ? b : ex, 0)
        true
    }
    private static fun tryExpandNatPair(_ env: KernelEnv, _ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, a: u64, b: u64, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let aLit: bool = ExprHandle.tag(a) == ExprHandle.tagNatLit
        if aLit == (ExprHandle.tag(b) == ExprHandle.tagNatLit) { return false }
        let raw: u64 = arena.payloadA(aLit ? a : b)
        let othH: u64 = aLit ? b : a
        if Lean4LitOps.natLitIsZero(raw, nL, nT, nM) {
            let zn: u32 = env.builtin(Lean4Const.biNatZero)
            if zn == 0xFFFF_FFFF { return false }
            let zH: u64 = arena.mkConst(nameId: zn, levels: [], tier: 1)
            Lean4EnvOps.push3(&stk, aLit ? zH : othH, aLit ? othH : zH, 0)
            return true
        }
        if !WhnfEngine.isNatSuccApp(env, arena, othH) { return false }
        let predRaw: u64 = Lean4LitOps.natLitPred(raw, &nL, &nT, &nM)
        if predRaw == 0xFFFF_FFFF { return false }
        let pH: u64 = arena.mkNatLit(predRaw, tier: 1)
        Lean4EnvOps.push3(&stk, aLit ? pH : arena.payloadB(othH), aLit ? arena.payloadB(othH) : pH, 0)
        true
    }
    private static fun tryEtaOrNat(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ info: Span<u64>, stk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let a: u64 = info[0]
        let b: u64 = info[1]
        let f64: u64 = info[2]
        if WhnfEngine.tryExpandStrPair(env, &arena, &nL, &nT, &nM, a, b, &stk) || WhnfEngine.tryExpandNatPair(env, &arena, &nL, &nT, &nM, a, b, &stk) { return true }
        let aLam: bool = ExprHandle.tag(a) == ExprHandle.tagLam
        let bLam: bool = ExprHandle.tag(b) == ExprHandle.tagLam
        if aLam && !bLam && WhnfEngine.tryEtaFn(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [a, b, 0, f64], &stk) { return true }
        if bLam && !aLam && WhnfEngine.tryEtaFn(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [b, a, 1, f64], &stk) { return true }
        WhnfEngine.tryEtaStruct(env, &arena, &lvls, lctx, &nL, &nT, &nM, [a, b, f64], &stk)
            || WhnfEngine.tryEtaStruct(env, &arena, &lvls, lctx, &nL, &nT, &nM, [b, a, f64], &stk)
            || WhnfEngine.tryEtaUnitPair(env, &arena, &lvls, lctx, &nL, &nT, &nM, [a, b, f64], &stk)
    }
    private static fun sameAppHead(_ arena: ExprArena, _ lvls: inout LevelArena, a: u64, b: u64, spA: inout Span<u64>, spB: inout Span<u64>, scOut: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        if ExprHandle.tag(a) != ExprHandle.tagApp || ExprHandle.tag(b) != ExprHandle.tagApp { return false }
        var scA: usize = 0
        var scB: usize = 0
        let hdA: u64 = Lean4EnvOps.collectSpine(arena, a, &spA, &scA)
        let hdB: u64 = Lean4EnvOps.collectSpine(arena, b, &spB, &scB)
        if scA != scB || ExprHandle.tag(hdA) != ExprHandle.tagConst || ExprHandle.tag(hdB) != ExprHandle.tagConst { return false }
        if (arena.payloadA(hdA) as u32) != (arena.payloadA(hdB) as u32) || arena.constLevelCount(hdA) != arena.constLevelCount(hdB) { return false }
        for k in 0..arena.constLevelCount(hdA) { if !lvls.isEquiv(arena.constLevelAt(hdA, k), arena.constLevelAt(hdB, k)) { return false } }
        scOut = scA
        true
    }
    private static fun sameDefAppHead(_ env: KernelEnv, _ arena: ExprArena, _ lvls: inout LevelArena, a: u64, b: u64, spA: inout Span<u64>, spB: inout Span<u64>, scOut: inout usize) -> bool spec { effects no_alloc, no_recursion } {
        if !WhnfEngine.sameAppHead(arena, &lvls, a, b, &spA, &spB, &scOut) { return false }
        var sc0: usize = 0
        let hdA: u64 = Lean4EnvOps.collectSpine(arena, a, &spA, &sc0)
        let ci: u32 = env.lookup(arena.payloadA(hdA) as u32)
        if ci == 0xFFFF_FFFF || env.kindOf(ci) != Lean4Const.kindDef { return false }
        let vH: u64 = env.valOf(ci)
        !(vH != ExprHandle.invalid && ExprHandle.tag(vH) == ExprHandle.tagLam && ExprHandle.looseBVarRange(arena.payloadB(vH)) == 0)
    }
    private static fun trySpecSameDef(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ pair: Span<u64>, stk: inout Array<u64>, btStk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let a: u64 = pair[0]
        let b: u64 = pair[1]
        var spA = Span<u64>(stack: 64)
        var spB = Span<u64>(stack: 64)
        var sc: usize = 0
        if !WhnfEngine.sameDefAppHead(env, arena, &lvls, a, b, &spA, &spB, &sc) { return false }
        let ua: u64 = WhnfEngine.unfoldOnce(env, &arena, &lvls, a)
        let ub: u64 = WhnfEngine.unfoldOnce(env, &arena, &lvls, b)
        if ua == ExprHandle.invalid || ub == ExprHandle.invalid || (ua == a && ub == b) { return false }
        let savedStkLen: u64 = stk.count
        let isNat: bool = Lean4LitOps.isBuiltinNatOpApp(env, arena, a)
        Lean4EnvOps.push3(&btStk, isNat ? a : ua, isNat ? b : ub, isNat ? (savedStkLen | (1 << 62)) : savedStkLen)
        Lean4EnvOps.push3(&stk, pair[2], pair[3], 3)
        for idx in 0..sc { Lean4EnvOps.push3(&stk, spA[sc -% 1 -% idx], spB[sc -% 1 -% idx], 0) }
        true
    }
    private static fun shouldDeferNatDelta(_ env: KernelEnv, _ arena: ExprArena, a: u64, b: u64, pa: u64, pb: u64) -> bool spec { effects no_alloc, no_recursion } {
        (pa > 0 && pa >= pb && Lean4LitOps.isBuiltinNatOpApp(env, arena, a)) || (pb > 0 && pb >= pa && Lean4LitOps.isBuiltinNatOpApp(env, arena, b))
    }
    private static fun tryLazyDelta(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ pair: Span<u64>, stk: inout Array<u64>, btStk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let a: u64 = pair[0]
        let b: u64 = pair[1]
        let pa: u64 = WhnfEngine.deltaPrio(env, arena, a)
        let pb: u64 = WhnfEngine.deltaPrio(env, arena, b)
        if pa == 0 && pb == 0 { return false }
        if pa == pb && WhnfEngine.trySpecSameDef(env, &arena, &lvls, pair, &stk, &btStk) { return true }
        if WhnfEngine.shouldDeferNatDelta(env, arena, a: a, b: b, pa: pa, pb: pb) { return false }
        let na: u64 = pa >= pb ? WhnfEngine.unfoldOnce(env, &arena, &lvls, a) : a
        let nb: u64 = pb >= pa ? WhnfEngine.unfoldOnce(env, &arena, &lvls, b) : b
        if na == ExprHandle.invalid || nb == ExprHandle.invalid || (na == a && nb == b) { return false }
        Lean4EnvOps.push3(&stk, pair[2], pair[3], 2)
        Lean4EnvOps.push3(&stk, na, nb, 0)
        true
    }
    private static fun tryQuickSameProj(_ arena: ExprArena, _ pair: Span<u64>, stk: inout Array<u64>, btStk: inout Array<u64>) -> bool spec { effects no_recursion } {
        let a: u64 = pair[0]
        let b: u64 = pair[1]
        if ExprHandle.tag(a) == ExprHandle.tagProj && ExprHandle.tag(b) == ExprHandle.tagProj && arena.payloadA(a) == arena.payloadA(b) {
            Lean4EnvOps.push3(&btStk, a, b, (stk.count as u64) | (1 << 62))
            Lean4EnvOps.push3(&stk, pair[2], pair[3], 3)
            Lean4EnvOps.push3(&stk, arena.payloadB(a), arena.payloadB(b), 0)
            return true
        }
        if ExprHandle.tag(a) != ExprHandle.tagApp || ExprHandle.tag(b) != ExprHandle.tagApp { return false }
        var spA = Span<u64>(stack: 64)
        var spB = Span<u64>(stack: 64)
        var scA: usize = 0
        var scB: usize = 0
        let hdA: u64 = Lean4EnvOps.collectSpine(arena, a, &spA, &scA)
        let hdB: u64 = Lean4EnvOps.collectSpine(arena, b, &spB, &scB)
        if scA != scB || ExprHandle.tag(hdA) != ExprHandle.tagProj || ExprHandle.tag(hdB) != ExprHandle.tagProj || arena.payloadA(hdA) != arena.payloadA(hdB) { return false }
        Lean4EnvOps.push3(&btStk, a, b, (stk.count as u64) | (1 << 62))
        Lean4EnvOps.push3(&stk, pair[2], pair[3], 3)
        for idx in 0..scA { Lean4EnvOps.push3(&stk, spA[scA -% 1 -% idx], spB[scA -% 1 -% idx], 0) }
        Lean4EnvOps.push3(&stk, arena.payloadB(hdA), arena.payloadB(hdB), 0)
        true
    }
    private static fun tryQuickSameHead(_ env: KernelEnv, _ arena: ExprArena, _ lvls: inout LevelArena, _ pair: Span<u64>, stk: inout Array<u64>, btStk: inout Array<u64>) -> bool spec { effects no_recursion } {
        if WhnfEngine.tryQuickSameProj(arena, pair, &stk, &btStk) { return true }
        var spA = Span<u64>(stack: 64)
        var spB = Span<u64>(stack: 64)
        var sc: usize = 0
        if !WhnfEngine.sameAppHead(arena, &lvls, pair[0], pair[1], &spA, &spB, &sc) { return false }
        let hdA: u64 = Lean4EnvOps.collectSpine(arena, pair[0], &spA, &sc)
        let ci: u32 = env.lookup(arena.payloadA(hdA) as u32)
        if ci == 0xFFFF_FFFF || env.kindOf(ci) != Lean4Const.kindRec { return false }
        Lean4EnvOps.push3(&btStk, pair[0], pair[1], (stk.count as u64) | (1 << 62))
        Lean4EnvOps.push3(&stk, pair[2], pair[3], 3)
        for idx in 0..sc { Lean4EnvOps.push3(&stk, spA[sc -% 1 -% idx], spB[sc -% 1 -% idx], 0) }
        true
    }
    private static fun mayBePropExpr(_ env: KernelEnv, _ arena: ExprArena, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let ta: u32 = ExprHandle.tag(a)
        let tb: u32 = ExprHandle.tag(b)
        if ta == ExprHandle.tagForallE || ta == ExprHandle.tagSort || ta == ExprHandle.tagNatLit || ta == ExprHandle.tagStrLit { return false }
        if tb == ExprHandle.tagForallE || tb == ExprHandle.tagSort || tb == ExprHandle.tagNatLit || tb == ExprHandle.tagStrLit { return false }
        !(ta == ExprHandle.tagConst && ((arena.payloadA(a) as u32) == env.builtin(Lean4Const.biBoolTrue) || (arena.payloadA(a) as u32) == env.builtin(Lean4Const.biBoolFalse)))
    }
    private static fun tryProofIrrel(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ pair: Span<u64>, stk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        if !WhnfEngine.mayBePropExpr(env, arena, pair[0], pair[1]) { return 3 }
        let aTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, pair[0])
        if !WhnfCore.isPropTy(env, &arena, &lvls, lctx, &nL, &nT, &nM, tyH: aTy, fuel: pair[4] as u32) { return 3 }
        let bTy: u64 = Lean4LitOps.inferLite(env, &arena, &lvls, lctx, pair[1])
        if bTy == ExprHandle.invalid { return 0 }
        Lean4EnvOps.push3(&stk, pair[2], pair[3], 2)
        Lean4EnvOps.push3(&stk, aTy, bTy, 0)
        2
    }
    private static fun stepDefEqPair(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ req: Span<u64>, stk: inout Array<u64>, btStk: inout Array<u64>) -> u8 spec { effects no_recursion } {
        let fuel = req[2] as u32
        let a1: u64 = WhnfCore.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, req[0], fuel: fuel)
        let b1: u64 = WhnfCore.whnfCore(env, &arena, &lvls, &lctx, &nL, &nT, &nM, req[1], fuel: fuel)
        if a1 == ExprHandle.invalid || b1 == ExprHandle.invalid { return 0 }
        let a: u64 = WhnfEngine.tryElimProjAbbrev(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a1, fuel: fuel)
        let b: u64 = WhnfEngine.tryElimProjAbbrev(env, &arena, &lvls, &lctx, &nL, &nT, &nM, b1, fuel: fuel)
        if a == b { return 1 }
        let pair: Span<u64> = [a, b, req[0], req[1], req[2]]
        if WhnfEngine.tryQuickSameHead(env, arena, &lvls, pair, &stk, &btStk) { return 2 }
        let pi: u8 = WhnfEngine.tryProofIrrel(env, &arena, &lvls, lctx, &nL, &nT, &nM, pair, &stk)
        if pi != 3 { return pi }
        if WhnfEngine.tryLazyDelta(env, &arena, &lvls, pair, &stk, &btStk) || WhnfEngine.tryEtaOrNat(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [a, b, req[2]], &stk) { return 2 }
        let wa: u64 = WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, a, fuel: fuel)
        let wb: u64 = WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, b, fuel: fuel)
        if wa == ExprHandle.invalid || wb == ExprHandle.invalid { return 0 }
        if wa != a || wb != b {
            Lean4EnvOps.push3(&stk, req[0], req[1], 2)
            Lean4EnvOps.push3(&stk, wa, wb, 0)
            return 2
        }
        WhnfCore.stepStructural(&arena, &lvls, &lctx, nL, nT, nM, pair, &stk)
    }
    private static fun backtrackDefEq(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, fuel: u32, stk: inout Array<u64>, btStk: inout Array<u64>) -> bool spec { effects no_recursion } {
        if btStk.count < 3 { return false }
        let metaBt: u64 = btStk.popOr(0)
        let savedLen = (metaBt & 0x3FFF_FFFF_FFFF_FFFF) as usize
        let isRecBt: bool = (metaBt >> 62) != 0
        let ub: u64 = btStk.popOr(ExprHandle.invalid)
        let ua: u64 = btStk.popOr(ExprHandle.invalid)
        while stk.count > savedLen limit 65_536 {
            let fk: u64 = stk.popOr(0)
            _ = stk.popOr(0)
            _ = stk.popOr(0)
            if fk == 1 { _ = lctx.pop() }
        }
        if !isRecBt {
            Lean4EnvOps.push3(&stk, ua, ub, 0)
            return true
        }
        let rwa: u64 = WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, ua, fuel: fuel)
        let rwb: u64 = WhnfCore.whnf(env, &arena, &lvls, &lctx, &nL, &nT, &nM, ub, fuel: fuel)
        let stuck: bool = rwa == ExprHandle.invalid || rwb == ExprHandle.invalid || (rwa == ua && rwb == ub)
        if stuck && btStk.count < 3 { return false }
        Lean4EnvOps.push3(&stk, stuck ? ExprHandle.invalid : rwa, stuck ? ExprHandle.invalid : rwb, 0)
        true
    }
    private static fun finishDefEqMarker(_ lctx: inout LocalCtx, _ cache: inout DefEqCache, kind: u64, a0: u64, b0: u64, btStk: inout Array<u64>, btLimit: inout Array<u32>) spec { effects no_recursion } {
        if kind == 1 {
            _ = lctx.pop()
            return
        }
        if kind == 3 && btStk.count >= 3 {
            _ = btStk.popOr(0)
            _ = btStk.popOr(0)
            _ = btStk.popOr(0)
            _ = btLimit.popOr(0)
        }
        cache.insert(a0, b0, letVer: lctx.letVersion)
    }
    private static fun isInvalidOrOverSpec(_ a0: u64, _ b0: u64, steps: u32, _ btLimit: Array<u32>) -> bool spec { effects no_alloc, no_recursion } {
        a0 == ExprHandle.invalid || b0 == ExprHandle.invalid || (btLimit.count > 0 && steps > btLimit.get(btLimit.count -% 1))
    }
    /// Iterative (`no_recursion`) Lean 4.34 definitional equality with `letVersion`-keyed cache,
    /// lazy `δ`-unfolding, `Prop` proof irrelevance, and fn + struct + `Unit` `η`.
    pub static fun isDefEq(_ env: KernelEnv, _ arena: inout ExprArena, _ lvls: inout LevelArena, _ lctx: inout LocalCtx, _ cache: inout DefEqCache, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, _ t0: u64, _ s0: u64, fuel: u32 = 16_384) -> bool spec { effects no_recursion } {
        let baseCtx: usize = lctx.count()
        var stk = Array<u64>(capacity: 96)
        var btStk = Array<u64>(capacity: 48)
        var btLimit = Array<u32>(capacity: 16)
        defer {
            while lctx.count() > baseCtx limit 8192 { _ = lctx.pop() }
            btLimit.release()
            btStk.release()
            stk.release()
        }
        Lean4EnvOps.push3(&stk, t0, s0, 0)
        var steps: u32 = 0
        while stk.count >= 3 limit 1_048_576 {
            let kind: u64 = stk.popOr(0)
            let b0: u64 = stk.popOr(ExprHandle.invalid)
            let a0: u64 = stk.popOr(ExprHandle.invalid)
            if kind != 0 {
                WhnfEngine.finishDefEqMarker(&lctx, &cache, kind: kind, a0: a0, b0: b0, &btStk, &btLimit)
                continue
            }
            steps +%= 1
            if steps > fuel *% 16 { return false }
            if WhnfEngine.isInvalidOrOverSpec(a0, b0, steps: steps, btLimit) {
                _ = btLimit.popOr(0)
                if !WhnfEngine.backtrackDefEq(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fuel: fuel, &stk, &btStk) { return false }
                continue
            }
            if a0 == b0 || cache.contains(a0, b0, letVer: lctx.letVersion) { continue }
            let prevBt: usize = btStk.count
            let st: u8 = WhnfEngine.stepDefEqPair(env, &arena, &lvls, &lctx, &nL, &nT, &nM, [a0, b0, fuel as u64], &stk, &btStk)
            if btStk.count > prevBt { btLimit.append(steps +% 65_536) }
            if st == 0 {
                _ = btLimit.popOr(0)
                if !WhnfEngine.backtrackDefEq(env, &arena, &lvls, &lctx, &nL, &nT, &nM, fuel: fuel, &stk, &btStk) { return false }
            } else if st == 1 { cache.insert(a0, b0, letVer: lctx.letVersion) }
        }
        true
    }
}
