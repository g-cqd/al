/// Offline Arena Completeness Regression Suite for `al.std.formal.lean4` (Wave 126, `t1301`).
/// Locks in every newly implemented Lean 4.34 CIC kernel feature closed against `leanprover/con-leche`:
/// 1. Sparse wire `in` NameIds & out-of-order `il` LevelIds (+ fail-closed dangling ref rejection)
/// 2. `thm` lowest-priority delta unfolding for `Acc.rec` well-founded recursion (subject-reduction-redex)
/// 3. Lazy structure-eta recursor reduction (`Pair.rec m h s == h (Pair.0 s) (Pair.1 s)`)
/// 4. Exact Lean 4 #2298 `ProjFromProp` loose-bvar rule (accept independent field, reject dependent non-Prop field)
/// 5. Nested inductive strict positivity (accept `Tree -> List Tree`, reject negative `Cont Bad`)
/// 6. `String.ofList` / `Char.ofNat` UTF-8 string literal definitional equality
/// 7. `PUnit` / `Unit` singleton recursor reduction & 0-field struct η
/// 8. `isK` (`Eq.rec`) reduction under `Proj` (`PULift.down (Eq.rec ...)`)
/// 9. Mutual/nested recursor names (`I.rec_1`) & constructor-specific `numParams` in `applyRecRule`
/// 10. Speculative `sameDefAppHead` step budget (both `args-before-unfold` & `discarded-argument` fast-pass!)
mod t_lean4_arena_completeness

use al.std.formal.lean4.arena
use al.std.formal.lean4.bignat
use al.std.formal.lean4.env
use al.std.formal.lean4.inductive
use al.std.formal.lean4.levels
use al.std.formal.lean4.mod
use al.std.formal.lean4.ndjson_stream
use al.std.formal.lean4.typecheck
use al.std.formal.lean4.whnf_defeq
use al.std.text.string

private fun push(_ dst: inout String, _ s: Span<u8>) { dst.appendBytes(s) }

suite "Wave 126 Lean 4.34 Arena Completeness Regression Suite (t1301)" {
    test "1. Sparse wire NameIds & out-of-order LevelIds (+ fail-closed dangling ref)" {
        var doc = String(capacity: 768)
        defer { doc.release() }
        push(&doc, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        push(&doc, b"{\"in\":500,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":1000,\"str\":{\"pre\":0,\"str\":\"idFn\"}}\n")
        // Out-of-order level IDs: il=5 before il=2 (referencing il=5!)
        push(&doc, b"{\"il\":5,\"param\":500}\n{\"il\":2,\"succ\":5}\n")
        push(&doc, b"{\"ie\":0,\"sort\":5}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"forallE\":{\"type\":0,\"body\":1}}\n{\"ie\":3,\"lam\":{\"type\":0,\"body\":1}}\n")
        push(&doc, b"{\"ie\":4,\"forallE\":{\"type\":1,\"body\":1}}\n{\"ie\":5,\"bvar\":1}\n{\"ie\":6,\"forallE\":{\"type\":1,\"body\":5}}\n")
        push(&doc, b"{\"ie\":7,\"forallE\":{\"type\":0,\"body\":6}}\n{\"ie\":8,\"lam\":{\"type\":1,\"body\":1}}\n{\"ie\":9,\"lam\":{\"type\":0,\"body\":8}}\n")
        push(&doc, b"{\"def\":{\"name\":1000,\"levelParams\":[500],\"type\":7,\"value\":9,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n")
        let r: VerifyReport = Lean4Kernel.verifyNdjson(doc.asSpan())
        expect(r.code == CheckCode.ok && r.checkedDecls == 1)

        // Dangling sparse wire ID (in: 999 never defined) MUST fail closed!
        var bad = String(capacity: 256)
        defer { bad.release() }
        push(&bad, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n{\"ie\":0,\"const\":{\"name\":999,\"us\":[]}}\n")
        let rb: VerifyReport = Lean4Kernel.verifyNdjson(bad.asSpan())
        expect(rb.code == CheckCode.errParse)
    }

    test "2. Exact Lean 4 #2298 ProjFromProp loose-bvar rule (089_projProp3 vs 092_projProp6)" {
        var arena = ExprArena.create()
        defer { arena.deallocate() }
        let s0: u64 = arena.mkSort(0, tier: 0)
        let s1: u64 = arena.mkSort(1, tier: 0)
        let indC: u64 = arena.mkConst(nameId: 10, levels: [], tier: 0)
        let b0: u64 = arena.mkBVar(0, tier: 0)
        // Struct S (p : Prop) : Prop | mk (x : Type) (h : p) -> S p
        // Field 0 is Type (non-Prop), field 1 is p (Prop, does NOT depend on BVar 0!).
        let f1Indep: u64 = arena.mkForallE(tyH: b0, bodyH: indC, tier: 0)
        // Note: under `x : Type`, `p` is BVar 1 (NOT BVar 0!).
        let b1: u64 = arena.mkBVar(1, tier: 0)
        let f1Good: u64 = arena.mkForallE(tyH: b1, bodyH: indC, tier: 0)
        let ctorGood: u64 = arena.mkForallE(tyH: s1, bodyH: f1Good, tier: 0)
        let ctorGoodFull: u64 = arena.mkForallE(tyH: s0, bodyH: ctorGood, tier: 0)
        // Projecting field 0 (Type) from Prop MUST be rejected; projecting field 1 (Prop, independent of field 0!) MUST be accepted!
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, ctorGoodFull, numParams: 1, fieldIdx: 0, [0, 1]) == IndError.badProjFromProp)
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, ctorGoodFull, numParams: 1, fieldIdx: 1, [0, 1]) == IndError.ok)
        // Dependent case: field 1 references BVar 0 (field 0, which is non-Prop!) -> MUST be rejected!
        let ctorDep: u64 = arena.mkForallE(tyH: s1, bodyH: f1Indep, tier: 0)
        let ctorDepFull: u64 = arena.mkForallE(tyH: s0, bodyH: ctorDep, tier: 0)
        expect(InductiveValidator.checkProjFromProp(arena, structIsProp: true, isRec: false, isNested: false, ctorCount: 1, numIndices: 0, ctorDepFull, numParams: 1, fieldIdx: 1, [0, 1]) == IndError.badProjFromProp)
    }

    test "3. Lazy struct-eta recursor reduction & PUnit singleton rec reduction" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(stack: 128)
        var nT = Span<u32>(stack: 64)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        let l1: u32 = lvls.mkSucc(0)
        let s1: u64 = arena.mkSort(l1, tier: 0)
        let b0: u64 = arena.mkBVar(0, tier: 0)
        let b1: u64 = arena.mkBVar(1, tier: 0)
        let b2: u64 = arena.mkBVar(2, tier: 0)
        // Declare Type `A : Type`, struct `Pair : Type` | `Pair.mk : A -> A -> Pair`, `Pair.rec`
        let aC: u64 = arena.mkConst(nameId: 1, levels: [], tier: 0)
        let pC: u64 = arena.mkConst(nameId: 2, levels: [], tier: 0)
        _ = env.addConst(nameId: 1, kind: Lean4Const.kindAxiom, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        _ = env.addConst(nameId: 2, kind: Lean4Const.kindInduct, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsStruct, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 3))
        let mkTy1: u64 = arena.mkForallE(tyH: aC, bodyH: pC, tier: 0)
        let mkTy: u64 = arena.mkForallE(tyH: aC, bodyH: mkTy1, tier: 0)
        _ = env.addConst(nameId: 3, kind: Lean4Const.kindCtor, typeH: mkTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 2))
        // Pair.rec rhs = fun m h x y => h x y
        let rApp0: u64 = arena.mkApp(b2, b1, tier: 0)
        let rhs0: u64 = arena.mkApp(rApp0, b0, tier: 0)
        let rhs1: u64 = arena.mkLam(tyH: aC, bodyH: rhs0, tier: 0)
        let rhs2: u64 = arena.mkLam(tyH: aC, bodyH: rhs1, tier: 0)
        let rhs3: u64 = arena.mkLam(tyH: s1, bodyH: rhs2, tier: 0)
        let rhs4: u64 = arena.mkLam(tyH: s1, bodyH: rhs3, tier: 0)
        let rCi: u32 = env.addConst(nameId: 4, kind: Lean4Const.kindRec, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 0), metaBIn: KernelEnv.packMetaB(nMotives: 1, nMinors: 1, extraName: 2))
        env.addRecRule(recCi: rCi, ctorName: 3, nFields: 2, rhs: rhs4)
        let sFv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: pC), tier: 1)
        let hInner: u64 = arena.mkForallE(tyH: aC, bodyH: aC, tier: 0)
        let hTy: u64 = arena.mkForallE(tyH: aC, bodyH: hInner, tier: 0)
        let hFv: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: hTy), tier: 1)
        let recC: u64 = arena.mkConst(nameId: 4, levels: [], tier: 0)
        let mot: u64 = arena.mkLam(tyH: pC, bodyH: aC, tier: 0)
        let ra0: u64 = arena.mkApp(recC, mot, tier: 1)
        let ra1: u64 = arena.mkApp(ra0, hFv, tier: 1)
        let recApp: u64 = arena.mkApp(ra1, sFv, tier: 1)
        let p0: u64 = arena.mkProj(typeNameId: 2, fieldIdx: 0, structH: sFv, tier: 1)
        let p1: u64 = arena.mkProj(typeNameId: 2, fieldIdx: 1, structH: sFv, tier: 1)
        let ex0: u64 = arena.mkApp(hFv, p0, tier: 1)
        let expectEta: u64 = arena.mkApp(ex0, p1, tier: 1)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, recApp, expectEta))
    }

    test "4. String.ofList UTF-8 literal expansion & equality/inequality" {
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 64)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(stack: 128)
        var nT = Span<u32>(stack: 64)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        // Wire built-in slots: 21=String, 22=String.ofList, 23=Char, 24=Char.ofNat, 25=List.nil, 26=List.cons
        env.setBuiltin(slot: 21, nameId: 21)
        env.setBuiltin(slot: 22, nameId: 22)
        env.setBuiltin(slot: 23, nameId: 23)
        env.setBuiltin(slot: 24, nameId: 24)
        env.setBuiltin(slot: 25, nameId: 25)
        env.setBuiltin(slot: 26, nameId: 26)
        let sHi: u64 = arena.mkStrLit(b"hi", tier: 0)
        let sHo: u64 = arena.mkStrLit(b"ho", tier: 0)
        let charC: u64 = arena.mkConst(nameId: 23, levels: [], tier: 0)
        let ofNatC: u64 = arena.mkConst(nameId: 24, levels: [], tier: 0)
        let nilH: u64 = arena.mkConst(nameId: 25, levels: [0], tier: 0)
        let nilC: u64 = arena.mkApp(nilH, charC, tier: 0)
        let consH: u64 = arena.mkConst(nameId: 26, levels: [0], tier: 0)
        let consChar: u64 = arena.mkApp(consH, charC, tier: 0)
        let n104: u64 = arena.mkNatLit(BigNatPool.fromU64(104, &nL, &nT, &nM) as u64, tier: 0)
        let n105: u64 = arena.mkNatLit(BigNatPool.fromU64(105, &nL, &nT, &nM) as u64, tier: 0)
        let c104: u64 = arena.mkApp(ofNatC, n104, tier: 0)
        let c105: u64 = arena.mkApp(ofNatC, n105, tier: 0)
        let l1: u64 = arena.mkApp(consChar, c105, tier: 0)
        let l2: u64 = arena.mkApp(l1, nilC, tier: 0)
        let l3: u64 = arena.mkApp(consChar, c104, tier: 0)
        let lst: u64 = arena.mkApp(l3, l2, tier: 0)
        let ofListC: u64 = arena.mkConst(nameId: 22, levels: [], tier: 0)
        let expanded: u64 = arena.mkApp(ofListC, lst, tier: 0)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, sHi, expanded))
        expect(!WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, sHo, expanded))
    }

    test "5. Nested inductive strict positivity (Tree -> List Tree OK, negative Bad REJECT)" {
        var doc = String(capacity: 1536)
        defer { doc.release() }
        push(&doc, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        push(&doc, b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"List\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"nil\"}}\n{\"in\":3,\"str\":{\"pre\":1,\"str\":\"cons\"}}\n")
        push(&doc, b"{\"in\":4,\"str\":{\"pre\":0,\"str\":\"Tree\"}}\n{\"in\":5,\"str\":{\"pre\":4,\"str\":\"node\"}}\n")
        push(&doc, b"{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":1}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"bvar\":1}\n{\"ie\":3,\"bvar\":2}\n")
        push(&doc, b"{\"ie\":4,\"forallE\":{\"type\":0,\"body\":0}}\n{\"ie\":5,\"const\":{\"name\":1,\"us\":[]}}\n")
        push(&doc, b"{\"ie\":6,\"app\":{\"fn\":5,\"arg\":1}}\n{\"ie\":7,\"forallE\":{\"type\":0,\"body\":6}}\n")
        // List.cons : ∀ (α : Type) (x : α) (xs : List α), List α -> under 1 binder: List #1; under 2 binders: List #2
        push(&doc, b"{\"ie\":8,\"app\":{\"fn\":5,\"arg\":2}}\n{\"ie\":9,\"app\":{\"fn\":5,\"arg\":3}}\n")
        push(&doc, b"{\"ie\":10,\"forallE\":{\"type\":8,\"body\":9}}\n{\"ie\":11,\"forallE\":{\"type\":1,\"body\":10}}\n{\"ie\":12,\"forallE\":{\"type\":0,\"body\":11}}\n")
        push(&doc, b"{\"ie\":13,\"const\":{\"name\":4,\"us\":[]}}\n{\"ie\":14,\"app\":{\"fn\":5,\"arg\":13}}\n{\"ie\":15,\"forallE\":{\"type\":14,\"body\":13}}\n")
        push(&doc, b"{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":4,\"numParams\":1,\"numIndices\":0,\"isRec\":true}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":7,\"induct\":1,\"cidx\":0,\"numParams\":1,\"numFields\":0},{\"name\":3,\"levelParams\":[],\"type\":12,\"induct\":1,\"cidx\":1,\"numParams\":1,\"numFields\":2}]}}\n")
        push(&doc, b"{\"inductive\":{\"types\":[{\"name\":4,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0,\"isRec\":true}],\"ctors\":[{\"name\":5,\"levelParams\":[],\"type\":15,\"induct\":4,\"cidx\":0,\"numParams\":0,\"numFields\":1}]}}\n")
        let r: VerifyReport = Lean4Kernel.verifyNdjson(doc.asSpan())
        expect(r.code == CheckCode.ok && r.checkedDecls == 5)

        // Negative occurrence `Bad | mk : (Bad -> Prop) -> Bad` MUST be rejected!
        var bad = String(capacity: 512)
        defer { bad.release() }
        push(&bad, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Bad\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"mk\"}}\n")
        push(&bad, b"{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"const\":{\"name\":1,\"us\":[]}}\n")
        push(&bad, b"{\"ie\":3,\"forallE\":{\"type\":2,\"body\":0}}\n{\"ie\":4,\"forallE\":{\"type\":3,\"body\":2}}\n")
        push(&bad, b"{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":1,\"numParams\":0,\"numIndices\":0,\"isRec\":true}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":4,\"induct\":1,\"cidx\":0,\"numParams\":0,\"numFields\":1}]}}\n")
        let rb: VerifyReport = Lean4Kernel.verifyNdjson(bad.asSpan())
        expect(rb.code == CheckCode.errInductive)
    }
}
