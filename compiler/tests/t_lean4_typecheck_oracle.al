/// Comprehensive End-to-End NDJSON Type-Checking, Axiom Audit, `--compare` Cone-Equality,
/// & Adversarial Soundness Oracle for `std/formal/lean4/{typecheck,mod}.al` (`L9`, `t1296`, `0` leaks).
proven mod compiler.tests.t_lean4_typecheck_oracle

use al.std.formal.lean4
use al.std.text.string

private fun appendLines(_ s: inout String, _ a: Span<u8>, _ b: Span<u8>) {
    s.appendBytes(a)
    s.appendBytes(b)
}

suite "Lean 4.34 TypeChecker & Lean4Kernel End-to-End Soundness Oracle (L9 t1296)" {
    test "1. Valid NDJSON: polymorphic id, Prop impredicativity, LetE zeta, Eq+Quot, allowed axioms, & unused sorryAx" {
        var doc = String(capacity: 2048)
        appendLines(&doc,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n",
            b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"id\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"propId\"}}\n"
        )
        appendLines(&doc,
            b"{\"in\":4,\"str\":{\"pre\":0,\"str\":\"letId\"}}\n{\"in\":5,\"str\":{\"pre\":0,\"str\":\"propext\"}}\n{\"in\":6,\"str\":{\"pre\":0,\"str\":\"Classical\"}}\n{\"in\":7,\"str\":{\"pre\":6,\"str\":\"choice\"}}\n",
            b"{\"in\":8,\"str\":{\"pre\":0,\"str\":\"Quot\"}}\n{\"in\":9,\"str\":{\"pre\":8,\"str\":\"sound\"}}\n{\"in\":10,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":11,\"str\":{\"pre\":0,\"str\":\"Eq\"}}\n"
        )
        appendLines(&doc,
            b"{\"il\":1,\"param\":1}\n{\"il\":2,\"succ\":0}\n",
            b"{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"bvar\":0}\n{\"ie\":3,\"bvar\":1}\n"
        )
        // id.{u} : ∀ (α : Sort u), α -> α := λ α x => x
        appendLines(&doc,
            b"{\"ie\":4,\"forallE\":{\"type\":2,\"body\":3}}\n{\"ie\":5,\"forallE\":{\"type\":1,\"body\":4}}\n{\"ie\":6,\"lam\":{\"type\":2,\"body\":2}}\n{\"ie\":7,\"lam\":{\"type\":1,\"body\":6}}\n",
            b"{\"def\":{\"name\":2,\"levelParams\":[1],\"type\":5,\"value\":7,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n"
        )
        // propId : (∀ P : Prop, P -> P) : Prop (impredicative!) := λ P h => h
        appendLines(&doc,
            b"{\"ie\":8,\"forallE\":{\"type\":0,\"body\":4}}\n{\"ie\":9,\"lam\":{\"type\":0,\"body\":6}}\n",
            b"{\"thm\":{\"name\":3,\"levelParams\":[],\"type\":8,\"value\":9}}\n"
        )
        // letId : Prop -> Prop := λ P => let Q : Prop := P in Q
        appendLines(&doc,
            b"{\"ie\":10,\"forallE\":{\"type\":0,\"body\":0}}\n{\"ie\":11,\"letE\":{\"type\":0,\"value\":2,\"body\":2}}\n{\"ie\":12,\"lam\":{\"type\":0,\"body\":11}}\n",
            b"{\"def\":{\"name\":4,\"levelParams\":[],\"type\":10,\"value\":12,\"hints\":{\"regular\":1},\"safety\":\"safe\"}}\n"
        )
        // Allowed axioms {propext, Classical.choice, Quot.sound} + UNUSED sorryAx + Eq + Quot!
        appendLines(&doc,
            b"{\"axiom\":{\"name\":5,\"levelParams\":[],\"type\":0}}\n{\"axiom\":{\"name\":7,\"levelParams\":[],\"type\":0}}\n{\"axiom\":{\"name\":9,\"levelParams\":[],\"type\":0}}\n{\"axiom\":{\"name\":10,\"levelParams\":[],\"type\":0}}\n",
            b"{\"inductive\":{\"types\":[{\"name\":11,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0}]}}\n{\"quot\":{\"name\":8,\"levelParams\":[],\"type\":0,\"kind\":\"type\"}}\n"
        )
        let rep: VerifyReport = Lean4Kernel.verifyNdjson(doc.asSpan())
        expect(rep.code == CheckCode.ok && rep.checkedDecls == 9 && rep.allowedAxioms == 3 && rep.sorryCount == 0 && rep.forbiddenAxioms == 0)
    }

    test "2. Forged CIC terms REJECTED: Girard Sort u : Sort u, yolo_arg_escape, open BVar, and ProjFromProp (Lean 4 #2298)" {
        // 2A. Girard's paradox: def bad : Sort 0 := Sort 0 (Sort 0 has type Sort 1 != Sort 0!)
        let girard: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"bad\"}}\n{\"ie\":0,\"sort\":0}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":0,\"safety\":\"safe\"}}\n"
        expect(Lean4Kernel.verifyNdjson(girard).code == CheckCode.errTypeCheck)

        // 2B. yolo_arg_escape: applying f : Prop -> Prop to (Sort 1) where Sort 1 : Sort 2 != Prop!
        var yolo = String(capacity: 512)
        appendLines(&yolo,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"badApp\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"bvar\":0}\n",
            b"{\"ie\":3,\"lam\":{\"type\":0,\"body\":2}}\n{\"ie\":4,\"app\":{\"fn\":3,\"arg\":1}}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":4,\"safety\":\"safe\"}}\n"
        )
        expect(Lean4Kernel.verifyNdjson(yolo.asSpan()).code == CheckCode.errTypeCheck)

        // 2C. Open de Bruijn BVar(0) in top-level declaration
        let openBv: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"open\"}}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"bvar\":0}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":1,\"safety\":\"safe\"}}\n"
        expect(Lean4Kernel.verifyNdjson(openBv).code == CheckCode.errTypeCheck)

        // 2D. ProjFromProp exploit (Lean 4 #2298): Exists (x : Type) (h : P x) : Prop -> Proj(Exists, 0, e) MUST FAIL!
        var env = KernelEnv.create()
        var arena = ExprArena.create()
        var lvls = LevelArena(capacity: 32)
        var lctx = LocalCtx.create()
        var cache = DefEqCache.create()
        var nL = Span<u32>(stack: 64)
        var nT = Span<u32>(stack: 32)
        var nM: Span<u32> = [0, 0]
        defer {
            cache.deallocate()
            lctx.deallocate()
            lvls.deallocate()
            arena.deallocate()
            env.deallocate()
        }
        let s0: u64 = arena.mkSort(0, tier: 0)
        let l1: u32 = lvls.mkSucc(0)
        let s1: u64 = arena.mkSort(l1, tier: 0)
        let qC: u64 = arena.mkConst(nameId: 19, levels: [], tier: 0)
        _ = env.addConst(nameId: 19, kind: Lean4Const.kindAxiom, typeH: s0, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        let exC: u64 = arena.mkConst(nameId: 20, levels: [], tier: 0)
        // Struct in Prop: ctor : ∀ (x : Type 0) (h : Q), S  (field 0 is Type 0 -> NOT Prop; field 1 is Q : Prop independent of x -> Lean 4 C++ infer_proj rejects .0 and ACCEPTS .1!)
        let f1: u64 = arena.mkForallE(tyH: qC, bodyH: exC, tier: 0)
        let ctorTy: u64 = arena.mkForallE(tyH: s1, bodyH: f1, tier: 0)
        _ = env.addConst(nameId: 20, kind: Lean4Const.kindInduct, typeH: s0, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsProp | Lean4Const.flagIsStruct, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 21))
        _ = env.addConst(nameId: 21, kind: Lean4Const.kindCtor, typeH: ctorTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 20))
        let fvId: u32 = lctx.pushLocal(typeHandle: exC)
        let fv: u64 = arena.mkFVar(fvId, tier: 1)
        let badProj0: u64 = arena.mkProj(typeNameId: 20, fieldIdx: 0, structH: fv, tier: 1)
        let okIndepProj1: u64 = arena.mkProj(typeNameId: 20, fieldIdx: 1, structH: fv, tier: 1)
        expect(TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, badProj0) == ExprHandle.invalid)
        expect(TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, okIndepProj1) == qC)
        // Pure-Prop struct AndP (ctor : ∀ (h0 : Q) (h1 : Q), AndP): both .0 and .1 are allowed!
        let andC: u64 = arena.mkConst(nameId: 22, levels: [], tier: 0)
        let af1: u64 = arena.mkForallE(tyH: qC, bodyH: andC, tier: 0)
        let aCtorTy: u64 = arena.mkForallE(tyH: qC, bodyH: af1, tier: 0)
        _ = env.addConst(nameId: 22, kind: Lean4Const.kindInduct, typeH: s0, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: Lean4Const.flagIsProp | Lean4Const.flagIsStruct, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 23))
        _ = env.addConst(nameId: 23, kind: Lean4Const.kindCtor, typeH: aCtorTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: KernelEnv.packMetaA(nParams: 0, nIndices: 0, nFields: 2), metaBIn: KernelEnv.packMetaB(nMotives: 0, nMinors: 0, extraName: 22))
        let fvAnd: u64 = arena.mkFVar(lctx.pushLocal(typeHandle: andC), tier: 1)
        let okProj1: u64 = arena.mkProj(typeNameId: 22, fieldIdx: 1, structH: fvAnd, tier: 1)
        expect(TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, okProj1) == qC)
    }

    test "3. Forged inductives, Quot-before-Eq, active sorryAx (exit 2), forbidden axioms, & unsafe def REJECTED" {
        // 3A. Non-positive inductive: Bad : Sort 1, Bad.mk : (Bad -> Bad) -> Bad -> errInductive!
        var nonPos = String(capacity: 512)
        appendLines(&nonPos,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Bad\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"mk\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":1}\n",
            b"{\"ie\":1,\"const\":{\"name\":1,\"us\":[]}}\n{\"ie\":2,\"forallE\":{\"type\":1,\"body\":1}}\n{\"ie\":3,\"forallE\":{\"type\":2,\"body\":1}}\n{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":3,\"cidx\":0,\"numFields\":1}]}}\n"
        )
        expect(Lean4Kernel.verifyNdjson(nonPos.asSpan()).code == CheckCode.errInductive)

        // 3B. Or.rec Prop -> Type large elimination (2-ctor Prop inductive eliminating into param u) -> errInductive!
        var badOr = String(capacity: 640)
        appendLines(&badOr,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Or2\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"inl\"}}\n{\"in\":3,\"str\":{\"pre\":1,\"str\":\"inr\"}}\n{\"in\":4,\"str\":{\"pre\":1,\"str\":\"rec\"}}\n{\"in\":5,\"str\":{\"pre\":0,\"str\":\"u\"}}\n",
            b"{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"const\":{\"name\":1,\"us\":[]}}\n{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":1,\"cidx\":0,\"numFields\":0},{\"name\":3,\"levelParams\":[],\"type\":1,\"cidx\":1,\"numFields\":0}],\"recs\":[{\"name\":4,\"levelParams\":[5],\"type\":0}]}}\n"
        )
        expect(Lean4Kernel.verifyNdjson(badOr.asSpan()).code == CheckCode.errInductive)

        // 3C. Quot initialized before Eq -> errQuot!
        let badQuot: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Quot\"}}\n{\"ie\":0,\"sort\":0}\n{\"quot\":{\"name\":1,\"levelParams\":[],\"type\":0,\"kind\":\"type\"}}\n"
        expect(Lean4Kernel.verifyNdjson(badQuot).code == CheckCode.errQuot)

        // 3D. Active sorryAx proving False -> CheckCode.sorryDeclined (code == 2, sorryCount == 1)!
        var actSorry = String(capacity: 512)
        appendLines(&actSorry,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"fake\"}}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"forallE\":{\"type\":0,\"body\":1}}\n",
            b"{\"ie\":3,\"const\":{\"name\":1,\"us\":[]}}\n{\"axiom\":{\"name\":1,\"levelParams\":[],\"type\":2}}\n{\"thm\":{\"name\":2,\"levelParams\":[],\"type\":2,\"value\":3}}\n"
        )
        let sRep: VerifyReport = Lean4Kernel.verifyNdjson(actSorry.asSpan())
        expect(sRep.code == CheckCode.sorryDeclined && sRep.sorryCount == 1)

        // 3E. Forbidden custom axiom, Lean.trustCompiler, ._native.native_decide.ax_1, & unsafe def!
        let customAx: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"myEvilAxiom\"}}\n{\"ie\":0,\"sort\":0}\n{\"axiom\":{\"name\":1,\"levelParams\":[],\"type\":0}}\n"
        let nativeAx: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Foo\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"_native\"}}\n{\"in\":3,\"str\":{\"pre\":2,\"str\":\"ax_1\"}}\n{\"ie\":0,\"sort\":0}\n{\"axiom\":{\"name\":3,\"levelParams\":[],\"type\":0}}\n"
        let unsafeDef: Span<u8> = b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"uDef\"}}\n{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":1,\"value\":0,\"safety\":\"unsafe\"}}\n"
        expect(Lean4Kernel.verifyNdjson(customAx).code == CheckCode.errForbiddenAxiom)
        expect(Lean4Kernel.verifyNdjson(nativeAx).code == CheckCode.errForbiddenAxiom)
        expect(Lean4Kernel.verifyNdjson(unsafeDef).code == CheckCode.errUnsafeDecl)
    }

    test "4. --compare Challenge vs Solution: accepts alpha-renamed levelParams & REJECTS Pred helper redefinition attack" {
        // Challenge: Pred.{u} := ∀ P : Prop, P -> P; goal.{u} : Pred.{u} := sorryAx
        var chal = String(capacity: 1024)
        appendLines(&chal,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"Pred\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":4,\"str\":{\"pre\":0,\"str\":\"goal\"}}\n{\"il\":1,\"param\":1}\n",
            b"{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"bvar\":1}\n{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":4,\"forallE\":{\"type\":0,\"body\":3}}\n{\"ie\":5,\"const\":{\"name\":2,\"us\":[1]}}\n{\"ie\":6,\"const\":{\"name\":3,\"us\":[1]}}\n"
        )
        appendLines(&chal,
            b"{\"def\":{\"name\":2,\"levelParams\":[1],\"type\":0,\"value\":4,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n",
            b"{\"axiom\":{\"name\":3,\"levelParams\":[1],\"type\":5}}\n{\"thm\":{\"name\":4,\"levelParams\":[1],\"type\":5,\"value\":6}}\n"
        )

        // Valid Solution (with renamed universe param `v` instead of `u`!): proves goal.{v} cleanly!
        var solOk = String(capacity: 1024)
        appendLines(&solOk,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"v\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"Pred\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"goal\"}}\n{\"il\":1,\"param\":1}\n",
            b"{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"bvar\":1}\n{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":4,\"forallE\":{\"type\":0,\"body\":3}}\n{\"ie\":5,\"const\":{\"name\":2,\"us\":[1]}}\n{\"ie\":6,\"lam\":{\"type\":1,\"body\":1}}\n{\"ie\":7,\"lam\":{\"type\":0,\"body\":6}}\n"
        )
        appendLines(&solOk,
            b"{\"def\":{\"name\":2,\"levelParams\":[1],\"type\":0,\"value\":4,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n",
            b"{\"thm\":{\"name\":3,\"levelParams\":[1],\"type\":5,\"value\":7}}\n"
        )
        let okRep: VerifyReport = Lean4Kernel.compareNdjson(challenge: chal.asSpan(), solution: solOk.asSpan())
        expect(okRep.code == CheckCode.ok && okRep.checkedDecls == 1)

        // Attack: Challenge has Pred := False (∀ P : Prop, P); Solution cheats by redefining Pred := True (∀ P : Prop, P -> P)!
        var chalFalse = String(capacity: 1024)
        appendLines(&chalFalse,
            b"{\"meta\":{\"formatVersion\":\"1.0\"}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"Pred\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":4,\"str\":{\"pre\":0,\"str\":\"goal\"}}\n{\"il\":1,\"param\":1}\n",
            b"{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"bvar\":0}\n{\"ie\":2,\"forallE\":{\"type\":0,\"body\":1}}\n{\"ie\":3,\"const\":{\"name\":2,\"us\":[1]}}\n{\"ie\":4,\"const\":{\"name\":3,\"us\":[1]}}\n"
        )
        appendLines(&chalFalse,
            b"{\"def\":{\"name\":2,\"levelParams\":[1],\"type\":0,\"value\":2,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n",
            b"{\"axiom\":{\"name\":3,\"levelParams\":[1],\"type\":3}}\n{\"thm\":{\"name\":4,\"levelParams\":[1],\"type\":3,\"value\":4}}\n"
        )
        // Solution alone verifies cleanly, BUT compareNdjson MUST reject helper redefinition with errConeDiverged!
        expect(Lean4Kernel.verifyNdjson(solOk.asSpan()).code == CheckCode.ok)
        expect(Lean4Kernel.compareNdjson(challenge: chalFalse.asSpan(), solution: solOk.asSpan()).code == CheckCode.errConeDiverged)
    }
}
