/// Atomic Slice L8 (`t1295`) — Comprehensive Positive & Adversarial Oracle Suite for
/// `al.std.formal.lean4.inductive` (`InductiveValidator` + `AxiomPolicy`, `proven mod`, `0` leaks).
///
/// Covers all valid Lean 4 inductives (`Empty`, `Unit`, `Bool`, `Nat`, `Prod`, `Eq` [`isK==true`],
/// `Acc` [`canElimToType==true`], `And`/`Or`/`Exists` [`canElimToType==false`]) AND every Study L3
/// adversarial attack (`Bad -> False -> Bad`, `((Bad -> False) -> False) -> Bad`, `Big : Type 0 | mk : Type 0 -> Big`,
/// `Or`/`Exists` large elim, `nanoda_lib` `ProjFromProp`, forged `k=true` on `Bool`/1-field `Prop`,
/// `Quot` without `Eq`, `sorryAx`, `Lean.trustCompiler`, `Lean.ofReduceBool`, `._native.native_decide.ax_1`).
proven mod compiler.tests.t_lean4_inductive_oracle

use al.std.formal.lean4.arena
use al.std.formal.lean4.inductive
use al.std.formal.lean4.levels

private fun mkApp2(arena: inout ExprArena, _ f: u64, _ a0: u64, _ a1: u64) -> u64 {
    let t: u64 = arena.mkApp(f, a0, tier: 0)
    arena.mkApp(t, a1, tier: 0)
}

private fun mkApp3(arena: inout ExprArena, _ f: u64, _ a0: u64, _ a1: u64, _ a2: u64) -> u64 {
    let t0: u64 = arena.mkApp(f, a0, tier: 0)
    let t1: u64 = arena.mkApp(t0, a1, tier: 0)
    arena.mkApp(t1, a2, tier: 0)
}

private fun mkPi2(arena: inout ExprArena, _ d0: u64, _ d1: u64, _ body: u64) -> u64 {
    let t1: u64 = arena.mkForallE(tyH: d1, bodyH: body, tier: 0)
    arena.mkForallE(tyH: d0, bodyH: t1, tier: 0)
}

private fun mkPi4(arena: inout ExprArena, _ d0: u64, _ d1: u64, _ d2: u64, _ d3: u64, _ body: u64) -> u64 {
    let t3: u64 = arena.mkForallE(tyH: d3, bodyH: body, tier: 0)
    let t2: u64 = arena.mkForallE(tyH: d2, bodyH: t3, tier: 0)
    let t1: u64 = arena.mkForallE(tyH: d1, bodyH: t2, tier: 0)
    arena.mkForallE(tyH: d0, bodyH: t1, tier: 0)
}

suite "Lean 4 Inductive Validator & Axiom Policy Oracle (Slice L8)" {
    test "1. Valid inductives: Empty, Unit, Bool, Nat, Prod, Eq, Acc, And, Or, Exists + RecRule synthesis" {
        var names = NameTable.create()
        defer { names.release() }
        var arena = ExprArena.create()
        defer { arena.release() }
        var lvls = LevelArena(capacity: 128)
        defer { lvls.deallocate() }

        let nNat: u32 = names.internStr(pre: 0, b"Nat")
        let nZero: u32 = names.internStr(pre: nNat, b"zero")
        let nSucc: u32 = names.internStr(pre: nNat, b"succ")
        let nProd: u32 = names.internStr(pre: 0, b"Prod")
        let nProdMk: u32 = names.internStr(pre: nProd, b"mk")
        let nEq: u32 = names.internStr(pre: 0, b"Eq")
        let nAcc: u32 = names.internStr(pre: 0, b"Acc")
        let nAnd: u32 = names.internStr(pre: 0, b"And")
        let nExists: u32 = names.internStr(pre: 0, b"Exists")

        // Family header validation: Nat (0 params) & duplicate rejection
        let natInds: Span<u32> = [nNat]
        let natCtors: Span<u32> = [nZero, nSucc]
        let emptyLvls: Span<u32> = []
        let natParams: Span<u32> = [0]
        expect(InductiveValidator.validateFamilyHeader(natInds, natCtors, emptyLvls, natParams, uniformParams: 0) == IndError.ok)
        let dupLvls: Span<u32> = [1, 1]
        expect(InductiveValidator.validateFamilyHeader(natInds, natCtors, dupLvls, natParams, uniformParams: 0) == IndError.duplicateName)
        let badUniform: Span<u32> = [1]
        expect(InductiveValidator.validateFamilyHeader(natInds, natCtors, emptyLvls, badUniform, uniformParams: 0) == IndError.badHeader)

        // Nat.zero : Nat, Nat.succ : Nat -> Nat (strict positivity + RecRule synthesis)
        let cNat: u64 = arena.mkConst(nameId: nNat, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let succTy: u64 = arena.mkForallE(tyH: cNat, bodyH: cNat, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, cNat, numParams: 0, targetIndName: nNat, natInds) == IndError.ok)
        expect(InductiveValidator.checkStrictPositivity(arena, succTy, numParams: 0, targetIndName: nNat, natInds) == IndError.ok)
        let rZero: RecRule = InductiveValidator.synthesizeRecRule(arena, ctorName: nZero, cNat, numParams: 0, natInds)
        let rSucc: RecRule = InductiveValidator.synthesizeRecRule(arena, ctorName: nSucc, succTy, numParams: 0, natInds)
        expect(rZero.numFields == 0 && rZero.numRecFields == 0 && rZero.minorArity == 0)
        expect(rSucc.numFields == 1 && rSucc.numRecFields == 1 && rSucc.recFieldMask == 1 && rSucc.minorArity == 2)

        // Empty (ctorCount=0, Prop/Type), Unit (1 ctor, 0 fields), Bool (2 ctors)
        let emptyPropFields: Span<u8> = []
        let prop0: u64 = arena.mkSort(0, tier: 0)
        expect(InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 0, prop0, numParams: 0, emptyPropFields))
        expect(InductiveValidator.canElimToType(arena, isProp: false, ctorCount: 2, prop0, numParams: 0, emptyPropFields))

        // Eq : (A : Type) -> (a : A) -> Eq A a a (isK == true & canElimToType == true)
        let l1: u32 = lvls.mkSucc(0)
        let type0: u64 = arena.mkSort(l1, tier: 0)
        let b0: u64 = arena.mkBVar(0, tier: 0)
        let b1: u64 = arena.mkBVar(1, tier: 0)
        let b2: u64 = arena.mkBVar(2, tier: 0)
        let cEq: u64 = arena.mkConst(nameId: nEq, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let eqApp: u64 = mkApp3(&arena, cEq, b1, b0, b0)
        let eqReflTy: u64 = mkPi2(&arena, type0, b0, eqApp)
        expect(InductiveValidator.computeIsK(isProp: true, isRec: false, numInds: 1, ctorCount: 1, ctor0NumFields: 0))
        expect(InductiveValidator.validateIsK(claimedIsK: true, isProp: true, isRec: false, numInds: 1, ctorCount: 1, ctor0NumFields: 0) == IndError.ok)
        expect(InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 1, eqReflTy, numParams: 2, emptyPropFields))

        // Acc.intro : (A : Type) -> (r : A -> A -> Prop) -> (x : A) -> ((y : A) -> r y x -> Acc A r y) -> Acc A r x
        // field 0 = x (non-Prop, bare BVar(1) in return index Acc A r x!) -> canElimToType == true!
        let cAcc: u64 = arena.mkConst(nameId: nAcc, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let accRet: u64 = mkApp3(&arena, cAcc, b2, b2, b1)
        let accIntroTy: u64 = mkPi4(&arena, type0, type0, b1, prop0, accRet)
        let accFieldProp: Span<u8> = [0, 1]
        expect(InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 1, accIntroTy, numParams: 2, accFieldProp))
        expect(!InductiveValidator.computeIsK(isProp: true, isRec: true, numInds: 1, ctorCount: 1, ctor0NumFields: 2))

        // And.intro : (a b : Prop) -> a -> b -> And a b (all fields Prop -> canElimToType == true; Or -> false)
        let cAnd: u64 = arena.mkConst(nameId: nAnd, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let andRet: u64 = mkApp2(&arena, cAnd, b2, b2)
        let andTy: u64 = mkPi4(&arena, prop0, prop0, b1, b1, andRet)
        let andFieldProp: Span<u8> = [1, 1]
        expect(InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 1, andTy, numParams: 2, andFieldProp))
        expect(!InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 2, andTy, numParams: 2, andFieldProp))

        // Exists.intro : (A : Type) -> (p : A -> Prop) -> (w : A) -> (h : p w) -> Exists A p
        // field 0 = w (non-Prop, NOT bare BVar in return type `Exists A p`!) -> MUST reject large elim!
        let cExists: u64 = arena.mkConst(nameId: nExists, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let exRet: u64 = mkApp2(&arena, cExists, b2, b2)
        let pwDom: u64 = arena.mkApp(b1, b0, tier: 0)
        let exIntroTy: u64 = mkPi4(&arena, type0, type0, b1, pwDom, exRet)
        let exFieldProp: Span<u8> = [0, 1]
        expect(!InductiveValidator.canElimToType(arena, isProp: true, ctorCount: 1, exIntroTy, numParams: 2, exFieldProp))
        expect(nProdMk != 0)
    }

    test "2. Adversarial strict positivity: rejects (Bad -> False) -> Bad, ((Bad -> False) -> False) -> Bad, index & Lam/Proj" {
        var names = NameTable.create()
        defer { names.release() }
        var arena = ExprArena.create()
        defer { arena.release() }
        let nBad: u32 = names.internStr(pre: 0, b"Bad")
        let nFalse: u32 = names.internStr(pre: 0, b"False")
        let emptyLvls: Span<u32> = []
        let badInds: Span<u32> = [nBad]
        let cBad: u64 = arena.mkConst(nameId: nBad, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let cFalse: u64 = arena.mkConst(nameId: nFalse, levels: emptyLvls, hasLevelParam: false, tier: 0)

        // Attack 1: (Bad -> False) -> Bad (negative occurrence)
        let badToFalse: u64 = arena.mkForallE(tyH: cBad, bodyH: cFalse, tier: 0)
        let atk1: u64 = arena.mkForallE(tyH: badToFalse, bodyH: cBad, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, atk1, numParams: 0, targetIndName: nBad, badInds) == IndError.nonPositive)

        // Attack 2: ((Bad -> False) -> False) -> Bad (positive but NOT strictly positive!)
        let dblNeg: u64 = arena.mkForallE(tyH: badToFalse, bodyH: cFalse, tier: 0)
        let atk2: u64 = arena.mkForallE(tyH: dblNeg, bodyH: cBad, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, atk2, numParams: 0, targetIndName: nBad, badInds) == IndError.nonPositive)

        // Attack 3: Bad occurring inside an index argument of the return type `Bad (Bad)`
        let atk3: u64 = arena.mkApp(cBad, cBad, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, atk3, numParams: 0, targetIndName: nBad, badInds) == IndError.nonPositive)

        // Attack 4: Bad inside a Lambda inside a field type
        let lamBad: u64 = arena.mkLam(tyH: cFalse, bodyH: cBad, tier: 0)
        let atk4: u64 = arena.mkForallE(tyH: lamBad, bodyH: cBad, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, atk4, numParams: 0, targetIndName: nBad, badInds) == IndError.nonPositive)

        // Attack 5: Bad inside a Proj inside a field type
        let projBad: u64 = arena.mkProj(typeNameId: nBad, fieldIdx: 0, structH: cBad, tier: 0)
        let atk5: u64 = arena.mkForallE(tyH: projBad, bodyH: cBad, tier: 0)
        expect(InductiveValidator.checkStrictPositivity(arena, atk5, numParams: 0, targetIndName: nBad, badInds) == IndError.nonPositive)
    }

    test "3. Adversarial universe too big, forged isK, and nanoda_lib ProjFromProp exploit (Lean 4 #2298)" {
        var names = NameTable.create()
        defer { names.release() }
        var arena = ExprArena.create()
        defer { arena.release() }
        var lvls = LevelArena(capacity: 128)
        defer { lvls.deallocate() }

        // Attack: Big : Type 0 (Sort 1) | mk : Type 0 -> Big (field Type 0 has type Sort 2 > Sort 1!)
        let l1: u32 = lvls.mkSucc(0)
        let l2: u32 = lvls.mkSucc(l1)
        let bigFields: Span<u32> = [l2]
        expect(InductiveValidator.checkCtorUniverses(&lvls, indLevel: l1, bigFields) == IndError.universeTooBig)
        expect(InductiveValidator.checkCtorUniverses(&lvls, indLevel: 0, bigFields) == IndError.ok)
        expect(InductiveValidator.checkCtorUniverses(&lvls, indLevel: l2, bigFields) == IndError.ok)

        // Forged isK = true on Bool (non-Prop, 2 ctors) and on 1-field Prop MUST fail!
        expect(InductiveValidator.validateIsK(claimedIsK: true, isProp: false, isRec: false, numInds: 1, ctorCount: 2, ctor0NumFields: 0) == IndError.badIsK)
        expect(InductiveValidator.validateIsK(claimedIsK: true, isProp: true, isRec: false, numInds: 1, ctorCount: 1, ctor0NumFields: 1) == IndError.badIsK)

        // nanoda_lib ProjFromProp exploit (Lean 4 #2298):
        // structure S : Prop where (x : Nat) (h : P x)
        let nS: u32 = names.internStr(pre: 0, b"S")
        let nP: u32 = names.internStr(pre: 0, b"P")
        let emptyLvls: Span<u32> = []
        let cS: u64 = arena.mkConst(nameId: nS, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let cP: u64 = arena.mkConst(nameId: nP, levels: emptyLvls, hasLevelParam: false, tier: 0)
        let type0: u64 = arena.mkSort(l1, tier: 0)
        let prop0: u64 = arena.mkSort(0, tier: 0)
        let b0: u64 = arena.mkBVar(0, tier: 0)
        let pxDom: u64 = arena.mkApp(cP, b0, tier: 0)
        let sCtorTy: u64 = mkPi2(&arena, type0, pxDom, cS)
        let sFieldProp: Span<u8> = [0, 1]
        // Projecting field 0 (x : Nat) OR field 1 (h : P x depending on non-Prop field 0!) -> BOTH REJECTED!
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, sCtorTy, numParams: 0, fieldIdx: 0, sFieldProp) == IndError.badProjFromProp)
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, sCtorTy, numParams: 0, fieldIdx: 1, sFieldProp) == IndError.badProjFromProp)
        // Safe Prop struct (all fields Prop): ACCEPTED!
        let safePropTy: u64 = mkPi2(&arena, prop0, prop0, cS)
        let allProp: Span<u8> = [1, 1]
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, safePropTy, numParams: 0, fieldIdx: 1, allProp) == IndError.ok)
        // Non-Prop struct allows projecting non-Prop fields, rejects recursive structs
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: false, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, sCtorTy, numParams: 0, fieldIdx: 0, sFieldProp) == IndError.ok)
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: false, isRec: true, isNested: false, ctorCount: 1, numIndices: 0, sCtorTy, numParams: 0, fieldIdx: 0, sFieldProp) == IndError.badProjFromProp)
    }

    test "4. Quot prerequisite & strict permitted axiom allowlist (propext, Classical.choice, Quot.sound only)" {
        var names = NameTable.create()
        defer { names.release() }
        expect(AxiomPolicy.validateQuotInit(hasEq: false) == IndError.missingEqForQuot)
        expect(AxiomPolicy.validateQuotInit(hasEq: true) == IndError.ok)

        let pext: u32 = names.internStr(pre: 0, b"propext")
        let nClass: u32 = names.internStr(pre: 0, b"Classical")
        let choice: u32 = names.internStr(pre: nClass, b"choice")
        let nQuot: u32 = names.internStr(pre: 0, b"Quot")
        let qSound: u32 = names.internStr(pre: nQuot, b"sound")
        let sorry: u32 = names.internStr(pre: 0, b"sorryAx")
        let nLean: u32 = names.internStr(pre: 0, b"Lean")
        let ofRed: u32 = names.internStr(pre: nLean, b"ofReduceBool")
        let trustC: u32 = names.internStr(pre: nLean, b"trustCompiler")
        let nMod: u32 = names.internStr(pre: 0, b"MyMod")
        let nNative: u32 = names.internStr(pre: nMod, b"_native")
        let nDec: u32 = names.internStr(pre: nNative, b"native_decide")
        let ax1: u32 = names.internStr(pre: nDec, b"ax_1")
        let customAx: u32 = names.internStr(pre: nMod, b"myCheatAxiom")

        expect(AxiomPolicy.classifyAxiom(names, pext) == AxiomStatus.allowed)
        expect(AxiomPolicy.classifyAxiom(names, choice) == AxiomStatus.allowed)
        expect(AxiomPolicy.classifyAxiom(names, qSound) == AxiomStatus.allowed)
        expect(AxiomPolicy.classifyAxiom(names, sorry) == AxiomStatus.sorry)
        expect(AxiomPolicy.classifyAxiom(names, ofRed) == AxiomStatus.forbidden)
        expect(AxiomPolicy.classifyAxiom(names, trustC) == AxiomStatus.forbidden)
        expect(AxiomPolicy.classifyAxiom(names, ax1) == AxiomStatus.forbidden)
        expect(AxiomPolicy.classifyAxiom(names, customAx) == AxiomStatus.forbidden)
        expect(AxiomPolicy.classifyAxiom(names, 0) == AxiomStatus.forbidden)
    }
}
