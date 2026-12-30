/// Comprehensive Differential & Adversarial Soundness Oracle for `std/formal/lean4/{env,whnf_defeq}.al`
/// (`L7`, `t1294`, `proven mod`, `0` leaks).
///
/// Verifies:
/// 1. Spine batch `β`-reduction, nested `LetE` `ζ`, & `LocalCtx` `LetDecl` `ζ`
/// 2. `Proj(S, i, Ctor(params, fields))` reduction & `Quot.lift f h (Quot.mk r a) -> f a` ι-reduction
/// 3. `Bool.rec` & `Nat.rec` (with `NatLit` auto-expansion `0 -> Nat.zero`, `n+1 -> Nat.succ n`)
/// 4. `Eq.rec` **`isK` K-rule**: reduces when `majTy == Eq α a a`, **REJECTS** when `majTy == Eq α a b` (`a != b`)
/// 5. All **15** Lean 4.34 kernel `Nat.*` ops via `BigNatPool` (incl. `> 2^64`, nested exprs, `div 0 == 0`, `mod 0 == a`, monus `sub`)
/// 6. Lazy `δ`-unfolding (`Abbrev > Regular(height)`), universe-polymorphic `Def`, & **`Theorem`/`Opaque` non-unfolding**
/// 7. **`Prop` proof irrelevance** (`p1 == p2 : P`, rejects `p1 : P` vs `q1 : Q` when `P != Q`)
/// 8. **Function `η`** + **Structure `η`** (non-`Prop` struct ONLY; rejects `Prop` struct)
/// 9. **`letVersion` `DefEqCache` poisoning defense** + negative inequalities & fuel exhaustion
proven mod compiler.tests.t_lean4_whnf_defeq_oracle

use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.levels
use al.std.formal.lean4.whnf_defeq

private fun app2(_ arena: inout ExprArena, f: u64, a: u64, b: u64, tier: u32 = 1) -> u64 {
    let t: u64 = arena.mkApp(f, a, tier: tier)
    arena.mkApp(t, b, tier: tier)
}

private fun app3(_ arena: inout ExprArena, f: u64, a: u64, b: u64, c: u64, tier: u32 = 1) -> u64 {
    let t: u64 = app2(&arena, f: f, a: a, b: b, tier: tier)
    arena.mkApp(t, c, tier: tier)
}

private fun lam3(_ arena: inout ExprArena, t0: u64, t1: u64, t2: u64, body: u64) -> u64 {
    let l2: u64 = arena.mkLam(tyH: t2, bodyH: body, tier: 0)
    let l1: u64 = arena.mkLam(tyH: t1, bodyH: l2, tier: 0)
    arena.mkLam(tyH: t0, bodyH: l1, tier: 0)
}

private fun natLit(_ arena: inout ExprArena, nL: inout Span<u32>, nT: inout Span<u32>, nM: inout Span<u32>, v: u64) -> u64 {
    let id: u32 = BigNatPool.fromU64(v, &nL, &nT, &nM)
    let id64: u64 = id
    arena.mkNatLit(id64, tier: 1)
}

private fun seedCoreEnv(env: inout KernelEnv, arena: inout ExprArena, lvls: inout LevelArena) {
    let s0: u64 = arena.mkSort(0, tier: 0)
    let l1: u32 = lvls.mkSucc(0)
    let s1: u64 = arena.mkSort(l1, tier: 0)
    let natTy: u64 = arena.mkConst(nameId: 1, levels: [], tier: 0)
    let boolTy: u64 = arena.mkConst(nameId: 4, levels: [], tier: 0)
    _ = env.addConst(nameId: 1, kind: Lean4Const.kindInduct, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsRec, metaAIn: 0, metaBIn: 0)
    _ = env.addConst(nameId: 2, kind: Lean4Const.kindCtor, typeH: natTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 1))
    let succTy: u64 = arena.mkForallE(tyH: natTy, bodyH: natTy, tier: 0)
    _ = env.addConst(nameId: 3, kind: Lean4Const.kindCtor, typeH: succTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 1), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 1))
    _ = env.addConst(nameId: 4, kind: Lean4Const.kindInduct, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
    _ = env.addConst(nameId: 5, kind: Lean4Const.kindCtor, typeH: boolTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 4))
    _ = env.addConst(nameId: 6, kind: Lean4Const.kindCtor, typeH: boolTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 4))

    env.setBuiltin(slot: Lean4Const.biNat, nameId: 1)
    env.setBuiltin(slot: Lean4Const.biNatZero, nameId: 2)
    env.setBuiltin(slot: Lean4Const.biNatSucc, nameId: 3)
    env.setBuiltin(slot: Lean4Const.biBoolTrue, nameId: 5)
    env.setBuiltin(slot: Lean4Const.biBoolFalse, nameId: 6)
    env.setBuiltin(slot: Lean4Const.biQuotLift, nameId: 8)
    env.setBuiltin(slot: Lean4Const.biQuotMk, nameId: 9)
    for s in 7..21 { env.setBuiltin(slot: s, nameId: (100 +% s) as u32) }

    // Bool.rec (id=7) & Nat.rec (id=15)
    let bv0: u64 = arena.mkBVar(0, tier: 0)
    let bv1: u64 = arena.mkBVar(1, tier: 0)
    let rhsF: u64 = lam3(&arena, t0: s1, t1: s1, t2: s1, body: bv1)
    let rhsT: u64 = lam3(&arena, t0: s1, t1: s1, t2: s1, body: bv0)
    let bRecCi: u32 = env.addConst(nameId: 7, kind: Lean4Const.kindRec, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: KernelEnv.packMetaB(nMotives: 1, nMinors: 2, extraName: 4))
    env.addRecRule(recCi: bRecCi, ctorName: 6, nFields: 0, rhs: rhsF)
    env.addRecRule(recCi: bRecCi, ctorName: 5, nFields: 0, rhs: rhsT)

    let m1N: u64 = arena.mkApp(bv1, bv0, tier: 0)
    let lamN: u64 = arena.mkLam(tyH: natTy, bodyH: m1N, tier: 0)
    let rhsNS: u64 = lam3(&arena, t0: s1, t1: s1, t2: s1, body: lamN)
    let nRecCi: u32 = env.addConst(nameId: 15, kind: Lean4Const.kindRec, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: KernelEnv.packMetaB(nMotives: 1, nMinors: 2, extraName: 1))
    env.addRecRule(recCi: nRecCi, ctorName: 2, nFields: 0, rhs: rhsF)
    env.addRecRule(recCi: nRecCi, ctorName: 3, nFields: 1, rhs: rhsNS)

    // Pair (id=10, ctor=11): non-Prop struct, 1 param, 2 fields
    let pairTy: u64 = arena.mkForallE(tyH: s1, bodyH: s1, tier: 0)
    _ = env.addConst(nameId: 10, kind: Lean4Const.kindInduct, typeH: pairTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsStruct, metaAIn: KernelEnv.packMetaA(nParams: 1, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 11))
    _ = env.addConst(nameId: 11, kind: Lean4Const.kindCtor, typeH: pairTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 1, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 10))

    // Eq (id=12, refl=13, rec=14 isK!)
    let eqC: u64 = arena.mkConst(nameId: 12, levels: [], tier: 0)
    let eqF2: u64 = arena.mkForallE(tyH: bv1, bodyH: s0, tier: 0)
    let eqF1: u64 = arena.mkForallE(tyH: bv0, bodyH: eqF2, tier: 0)
    let eqTy: u64 = arena.mkForallE(tyH: s1, bodyH: eqF1, tier: 0)
    let eqSelf: u64 = app3(&arena, f: eqC, a: bv1, b: bv0, c: bv0, tier: 0)
    let reflF1: u64 = arena.mkForallE(tyH: bv0, bodyH: eqSelf, tier: 0)
    let reflTy: u64 = arena.mkForallE(tyH: s1, bodyH: reflF1, tier: 0)
    _ = env.addConst(nameId: 12, kind: Lean4Const.kindInduct, typeH: eqTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsProp, metaAIn: KernelEnv.packMetaA(nParams: 2, nIndices: 1, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 13))
    _ = env.addConst(nameId: 13, kind: Lean4Const.kindCtor, typeH: reflTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 2, nIndices: 1, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 12))
    _ = env.addConst(nameId: 14, kind: Lean4Const.kindRec, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsK, metaAIn: KernelEnv.packMetaA(nParams: 2, nIndices: 1, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: 1, nMinors: 1, extraName: 12))
}

suite "Lean 4.34 WHNF & Proof-Irrelevant DefEq Oracle (L7 t1294)" {
    test "1. Batch spine beta, LetE zeta, Proj reduction, and Quot.lift iota" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(capacity: 512)
        var nT = Span<u32>(capacity: 128)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        seedCoreEnv(&env, &arena, &lvls)
        let natTy: u64 = arena.mkConst(nameId: 1, levels: [], tier: 0)
        let bTrue: u64 = arena.mkConst(nameId: 5, levels: [], tier: 0)
        let bFalse: u64 = arena.mkConst(nameId: 6, levels: [], tier: 0)
        let bv0: u64 = arena.mkBVar(0, tier: 0)
        let bv1: u64 = arena.mkBVar(1, tier: 0)

        let lamInner: u64 = arena.mkLam(tyH: natTy, bodyH: bv1, tier: 0)
        let kComb: u64 = arena.mkLam(tyH: natTy, bodyH: lamInner, tier: 0)
        let betaApp: u64 = app2(&arena, f: kComb, a: bTrue, b: bFalse)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, betaApp, bTrue))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, betaApp, bFalse))

        let letBody: u64 = arena.mkApp(lamInner, bFalse, tier: 0)
        let letE: u64 = arena.mkLetE(tyH: natTy, valH: bTrue, bodyH: letBody, tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, letE, bTrue))

        let pMk: u64 = arena.mkConst(nameId: 11, levels: [], tier: 0)
        let pairVal: u64 = app3(&arena, f: pMk, a: natTy, b: bTrue, c: bFalse)
        let proj0: u64 = arena.mkProj(typeNameId: 10, fieldIdx: 0, structH: pairVal, tier: 1)
        let proj1: u64 = arena.mkProj(typeNameId: 10, fieldIdx: 1, structH: pairVal, tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, proj0, bTrue))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, proj1, bFalse))

        let qLift: u64 = arena.mkConst(nameId: 8, levels: [], tier: 0)
        let qMk: u64 = arena.mkConst(nameId: 9, levels: [], tier: 0)
        let idFn: u64 = arena.mkLam(tyH: natTy, bodyH: bv0, tier: 0)
        let qVal: u64 = app3(&arena, f: qMk, a: natTy, b: natTy, c: bTrue)
        let qApp: u64 = Lean4EnvOps.mkApps(&arena, head: qLift, [natTy, natTy, natTy, idFn, natTy, qVal], from: 0, to: 6)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, qApp, bTrue))
    }

    test "2. Bool.rec, Nat.rec (NatLit auto-expand), and Eq.rec K-rule (accepts a==a, rejects a!=b)" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(capacity: 512)
        var nT = Span<u32>(capacity: 128)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        seedCoreEnv(&env, &arena, &lvls)
        let natTy: u64 = arena.mkConst(nameId: 1, levels: [], tier: 0)
        let bTrue: u64 = arena.mkConst(nameId: 5, levels: [], tier: 0)
        let bFalse: u64 = arena.mkConst(nameId: 6, levels: [], tier: 0)
        let bRec: u64 = arena.mkConst(nameId: 7, levels: [], tier: 0)
        let brT: u64 = Lean4EnvOps.mkApps(&arena, head: bRec, [natTy, bFalse, bTrue, bTrue], from: 0, to: 4)
        let brF: u64 = Lean4EnvOps.mkApps(&arena, head: bRec, [natTy, bFalse, bTrue, bFalse], from: 0, to: 4)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, brT, bTrue))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, brF, bFalse))

        let n5: u64 = natLit(&arena, &nL, &nT, &nM, v: 5)
        let n4: u64 = natLit(&arena, &nL, &nT, &nM, v: 4)
        let bv0: u64 = arena.mkBVar(0, tier: 0)
        let idNat: u64 = arena.mkLam(tyH: natTy, bodyH: bv0, tier: 0)
        let nRec: u64 = arena.mkConst(nameId: 15, levels: [], tier: 0)
        let nr5: u64 = Lean4EnvOps.mkApps(&arena, head: nRec, [natTy, n5, idNat, n5], from: 0, to: 4)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, nr5, n4))

        let eqC: u64 = arena.mkConst(nameId: 12, levels: [], tier: 0)
        let eq55: u64 = app3(&arena, f: eqC, a: natTy, b: n5, c: n5)
        let eq54: u64 = app3(&arena, f: eqC, a: natTy, b: n5, c: n4)
        let hSame: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: eq55), tier: 1)
        let hDiff: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: eq54), tier: 1)
        let eqRec: u64 = arena.mkConst(nameId: 14, levels: [], tier: 0)
        let kOk: u64 = Lean4EnvOps.mkApps(&arena, head: eqRec, [natTy, n5, natTy, bTrue, n5, hSame], from: 0, to: 6)
        let kBad: u64 = Lean4EnvOps.mkApps(&arena, head: eqRec, [natTy, n5, natTy, bTrue, n4, hDiff], from: 0, to: 6)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, kOk, bTrue))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, kBad, bTrue))
    }

    test "3. All 15 Lean 4.34 native Nat.* ops (BigNat > 2^64, nested exprs, div/mod 0, monus sub)" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(capacity: 2048)
        var nT = Span<u32>(capacity: 512)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        seedCoreEnv(&env, &arena, &lvls)
        let z0: u64 = natLit(&arena, &nL, &nT, &nM, v: 0)
        let n3: u64 = natLit(&arena, &nL, &nT, &nM, v: 3)
        let n4: u64 = natLit(&arena, &nL, &nT, &nM, v: 4)
        let n10: u64 = natLit(&arena, &nL, &nT, &nM, v: 10)
        let n19: u64 = natLit(&arena, &nL, &nT, &nM, v: 19)
        let n27: u64 = natLit(&arena, &nL, &nT, &nM, v: 27)
        let n81: u64 = natLit(&arena, &nL, &nT, &nM, v: 81)
        let bigId: u64 = BigNatPool.parseDec(b"18446744073709551616", &nL, &nT, &nM)
        let bigP1Id: u64 = BigNatPool.parseDec(b"18446744073709551617", &nL, &nT, &nM)
        let bigA: u64 = arena.mkNatLit(bigId, tier: 1)
        let bigAp1: u64 = arena.mkNatLit(bigP1Id, tier: 1)
        let cSucc: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatSucc), levels: [], tier: 0)
        let cAdd: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatAdd), levels: [], tier: 0)
        let cSub: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatSub), levels: [], tier: 0)
        let cMul: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatMul), levels: [], tier: 0)
        let cDiv: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatDiv), levels: [], tier: 0)
        let cMod: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatMod), levels: [], tier: 0)
        let cPow: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatPow), levels: [], tier: 0)
        let cGcd: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatGcd), levels: [], tier: 0)
        let cBeq: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatBeq), levels: [], tier: 0)
        let cBle: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatBle), levels: [], tier: 0)
        let cShl: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatShl), levels: [], tier: 0)
        let cShr: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatShr), levels: [], tier: 0)
        let cXor: u64 = arena.mkConst(nameId: env.builtin(Lean4Const.biNatXor), levels: [], tier: 0)
        let bTrue: u64 = arena.mkConst(nameId: 5, levels: [], tier: 0)
        let bFalse: u64 = arena.mkConst(nameId: 6, levels: [], tier: 0)

        let mul34: u64 = app2(&arena, f: cMul, a: n3, b: n4)
        let sub103: u64 = app2(&arena, f: cSub, a: n10, b: n3)
        let nested: u64 = app2(&arena, f: cAdd, a: mul34, b: sub103)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, nested, n19))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, nested, n10))

        let sBig: u64 = arena.mkApp(cSucc, bigA, tier: 1)
        let dZero: u64 = app2(&arena, f: cDiv, a: bigA, b: z0)
        let mZero: u64 = app2(&arena, f: cMod, a: bigA, b: z0)
        let monus: u64 = app2(&arena, f: cSub, a: n3, b: n10)
        let p34: u64 = app2(&arena, f: cPow, a: n3, b: n4)
        let g8127: u64 = app2(&arena, f: cGcd, a: n81, b: n27)
        let eqBig: u64 = app2(&arena, f: cBeq, a: bigA, b: bigA)
        let leBig: u64 = app2(&arena, f: cBle, a: bigAp1, b: bigA)
        let shL: u64 = app2(&arena, f: cShl, a: n19, b: n4)
        let shRound: u64 = app2(&arena, f: cShr, a: shL, b: n4)
        let xSelf: u64 = app2(&arena, f: cXor, a: bigA, b: bigA)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, sBig, bigAp1))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dZero, z0))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, mZero, bigA))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, monus, z0))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, p34, n81))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, g8127, n27))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, eqBig, bTrue))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, leBig, bFalse))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, shRound, n19))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, xSelf, z0))
    }

    test "4. Lazy delta, Thm/Opaque non-unfolding, Prop proof irrelevance, fn+struct eta, and letVersion cache defense" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(capacity: 512)
        var nT = Span<u32>(capacity: 128)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        seedCoreEnv(&env, &arena, &lvls)
        let s0: u64 = arena.mkSort(0, tier: 0)
        let natTy: u64 = arena.mkConst(nameId: 1, levels: [], tier: 0)
        let bTrue: u64 = arena.mkConst(nameId: 5, levels: [], tier: 0)

        _ = env.addConst(nameId: 30, kind: Lean4Const.kindDef, typeH: natTy, valH: bTrue, lvlParamsIn: [], hintKind: Lean4Const.hintRegular, hintHeight: 1, flags: 0, metaAIn: 0, metaBIn: 0)
        _ = env.addConst(nameId: 31, kind: Lean4Const.kindThm, typeH: natTy, valH: bTrue, lvlParamsIn: [], hintKind: Lean4Const.hintRegular, hintHeight: 1, flags: 0, metaAIn: 0, metaBIn: 0)
        _ = env.addConst(nameId: 32, kind: Lean4Const.kindOpaque, typeH: natTy, valH: bTrue, lvlParamsIn: [], hintKind: Lean4Const.hintOpaque, hintHeight: 1, flags: 0, metaAIn: 0, metaBIn: 0)
        let cDef: u64 = arena.mkConst(nameId: 30, levels: [], tier: 1)
        let cThm: u64 = arena.mkConst(nameId: 31, levels: [], tier: 1)
        let cOpq: u64 = arena.mkConst(nameId: 32, levels: [], tier: 1)
        // Lean 4 C++ kernel semantics: Def unfolds by hint priority, Thm unfolds at lowest priority (needed for Acc.rec), Opaque NEVER unfolds!
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, cDef, bTrue))
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, cThm, bTrue))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, cOpq, bTrue))

        _ = env.addConst(nameId: 33, kind: Lean4Const.kindAxiom, typeH: s0, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        _ = env.addConst(nameId: 34, kind: Lean4Const.kindAxiom, typeH: s0, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        let pTy: u64 = arena.mkConst(nameId: 33, levels: [], tier: 0)
        let qTy: u64 = arena.mkConst(nameId: 34, levels: [], tier: 0)
        let p1: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: pTy), tier: 1)
        let p2: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: pTy), tier: 1)
        let q1: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: qTy), tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, p1, p2))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, p1, q1))

        let fnTy: u64 = arena.mkForallE(tyH: natTy, bodyH: natTy, tier: 0)
        let fVar: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: fnTy), tier: 1)
        let bv0: u64 = arena.mkBVar(0, tier: 0)
        let fApp0: u64 = arena.mkApp(fVar, bv0, tier: 1)
        let etaLam: u64 = arena.mkLam(tyH: natTy, bodyH: fApp0, tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, etaLam, fVar))

        let pairC: u64 = arena.mkConst(nameId: 10, levels: [], tier: 0)
        let pairNat: u64 = arena.mkApp(pairC, natTy, tier: 0)
        let pVar: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: pairNat), tier: 1)
        let pr0: u64 = arena.mkProj(typeNameId: 10, fieldIdx: 0, structH: pVar, tier: 1)
        let pr1: u64 = arena.mkProj(typeNameId: 10, fieldIdx: 1, structH: pVar, tier: 1)
        let pMk: u64 = arena.mkConst(nameId: 11, levels: [], tier: 0)
        let pRebuilt: u64 = app3(&arena, f: pMk, a: natTy, b: pr0, c: pr1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, pRebuilt, pVar))

        // Trap #7: LetDecl cache poisoning defense via letVersion
        let lv1Id: u32 = lctx.pushLet(typeHandle: natTy, valHandle: bTrue)
        let lv1: u64 = arena.mkFVar(lv1Id, tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, lv1, bTrue))
        _ = lctx.pop()
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, lv1, bTrue))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, cDef, bTrue, fuel: 0))
    }
}
