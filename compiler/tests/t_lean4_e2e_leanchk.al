/// E2E Offline Test Suite for `al-leanchk` / `al.std.formal.lean4` (Slice L10, `t1297`).
/// Exercises streaming NDJSON verification (17B chunk splits across lines!), `--compare` challenge/solution
/// transitive cone defense, Lean 4 #2298 `ProjFromProp` exploit rejection, `Nat`/`Eq.refl`/BigNat `2^64+1`
/// kernel ops, active `sorryAx` exit-2 DECLINE, and a depth-60 shared DAG bomb (`2^60` tree size, O(N) time).
mod t_lean4_e2e_leanchk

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

private fun pushChunk(_ dst: inout String, _ s: Span<u8>) {
    dst.appendBytes(s)
}

private fun verifyChunked(_ data: Span<u8>, chunkSize: usize) -> VerifyReport {
    var names = NameTable.create()
    var levels = LevelArena(capacity: 256)
    var exprs = ExprArena.create()
    var decls = DeclTable.create()
    var wire = NdjsonWire.create()
    defer {
        wire.deallocate()
        decls.deallocate()
        exprs.deallocate()
        levels.deallocate()
        names.deallocate()
    }
    var pos: usize = 0
    while pos < data.count limit 65536 {
        let hi: usize = (pos +% chunkSize) < data.count ? (pos +% chunkSize) : data.count
        if !NdjsonStream.feedChunk(&wire, &names, &levels, &exprs, &decls, data[pos..hi]) {
            return VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: wire.lineCount as u32)
        }
        pos = hi
    }
    if !NdjsonStream.finish(&wire, &names, &levels, &exprs, &decls) {
        return VerifyReport.fail(CheckCode.errParse, checked: 0, allowed: 0, sorry: 0, forb: 0, atIdx: wire.lineCount as u32)
    }
    TypeChecker.verifyDeclTable(names, wire, &exprs, &levels, decls)
}

suite "Lean 4.34 E2E Streaming Verifier, Exploit Defense & DAG Sharing (Slice L10)" {
    test "1. Chunked streaming (17-byte splits across JSON lines) verifies Nat + Eq.refl + BigNat 2^64+1" {
        var doc = String(capacity: 2048)
        defer { doc.release() }
        pushChunk(&doc, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        pushChunk(&doc, b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Nat\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"zero\"}}\n{\"in\":3,\"str\":{\"pre\":1,\"str\":\"succ\"}}\n")
        pushChunk(&doc, b"{\"in\":4,\"str\":{\"pre\":1,\"str\":\"add\"}}\n{\"in\":5,\"str\":{\"pre\":0,\"str\":\"Eq\"}}\n{\"in\":6,\"str\":{\"pre\":5,\"str\":\"refl\"}}\n")
        pushChunk(&doc, b"{\"in\":7,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":8,\"str\":{\"pre\":0,\"str\":\"thm_big\"}}\n")
        pushChunk(&doc, b"{\"il\":1,\"succ\":0}\n{\"il\":2,\"param\":7}\n")
        pushChunk(&doc, b"{\"ie\":0,\"sort\":1}\n{\"ie\":1,\"const\":{\"name\":1,\"us\":[]}}\n{\"ie\":2,\"forallE\":{\"type\":1,\"body\":1}}\n")
        pushChunk(&doc, b"{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":4,\"sort\":2}\n{\"ie\":5,\"bvar\":0}\n{\"ie\":6,\"bvar\":1}\n")
        pushChunk(&doc, b"{\"ie\":7,\"sort\":0}\n{\"ie\":8,\"forallE\":{\"type\":6,\"body\":7}}\n{\"ie\":9,\"forallE\":{\"type\":5,\"body\":8}}\n{\"ie\":10,\"forallE\":{\"type\":4,\"body\":9}}\n")
        pushChunk(&doc, b"{\"ie\":11,\"const\":{\"name\":5,\"us\":[2]}}\n{\"ie\":12,\"app\":{\"fn\":11,\"arg\":6}}\n{\"ie\":13,\"app\":{\"fn\":12,\"arg\":5}}\n{\"ie\":14,\"app\":{\"fn\":13,\"arg\":5}}\n")
        pushChunk(&doc, b"{\"ie\":15,\"forallE\":{\"type\":5,\"body\":14}}\n{\"ie\":16,\"forallE\":{\"type\":4,\"body\":15}}\n")
        // BigNat literals: 18446744073709551615 + 2 = 18446744073709551617 (> u64::MAX!)
        pushChunk(&doc, b"{\"ie\":17,\"natVal\":\"18446744073709551615\"}\n{\"ie\":18,\"natVal\":\"2\"}\n{\"ie\":19,\"natVal\":\"18446744073709551617\"}\n")
        pushChunk(&doc, b"{\"ie\":20,\"const\":{\"name\":4,\"us\":[]}}\n{\"ie\":21,\"app\":{\"fn\":20,\"arg\":17}}\n{\"ie\":22,\"app\":{\"fn\":21,\"arg\":18}}\n")
        pushChunk(&doc, b"{\"ie\":23,\"const\":{\"name\":5,\"us\":[1]}}\n{\"ie\":24,\"app\":{\"fn\":23,\"arg\":1}}\n{\"ie\":25,\"app\":{\"fn\":24,\"arg\":22}}\n{\"ie\":26,\"app\":{\"fn\":25,\"arg\":19}}\n")
        pushChunk(&doc, b"{\"ie\":27,\"const\":{\"name\":6,\"us\":[1]}}\n{\"ie\":28,\"app\":{\"fn\":27,\"arg\":1}}\n{\"ie\":29,\"app\":{\"fn\":28,\"arg\":19}}\n")
        pushChunk(&doc, b"{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0,\"isRec\":true}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":1,\"induct\":1,\"cidx\":0,\"numParams\":0,\"numFields\":0},{\"name\":3,\"levelParams\":[],\"type\":2,\"induct\":1,\"cidx\":1,\"numParams\":0,\"numFields\":1}]}}\n")
        pushChunk(&doc, b"{\"def\":{\"name\":4,\"levelParams\":[],\"type\":3,\"value\":20,\"hints\":\"opaque\",\"safety\":\"safe\"}}\n")
        // Use Eq + thm_big: Eq.refl Nat 18446744073709551617 : Eq Nat (Nat.add 18446744073709551615 2) 18446744073709551617
        var doc2 = String(capacity: 2048)
        defer { doc2.release() }
        pushChunk(&doc2, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        pushChunk(&doc2, b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"Nat\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"zero\"}}\n{\"in\":3,\"str\":{\"pre\":1,\"str\":\"succ\"}}\n")
        pushChunk(&doc2, b"{\"in\":4,\"str\":{\"pre\":1,\"str\":\"add\"}}\n{\"in\":5,\"str\":{\"pre\":0,\"str\":\"Eq\"}}\n{\"in\":6,\"str\":{\"pre\":5,\"str\":\"refl\"}}\n")
        pushChunk(&doc2, b"{\"in\":7,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":8,\"str\":{\"pre\":0,\"str\":\"thm_big\"}}\n")
        pushChunk(&doc2, b"{\"il\":1,\"succ\":0}\n{\"il\":2,\"param\":7}\n")
        pushChunk(&doc2, b"{\"ie\":0,\"sort\":1}\n{\"ie\":1,\"const\":{\"name\":1,\"us\":[]}}\n{\"ie\":2,\"forallE\":{\"type\":1,\"body\":1}}\n")
        pushChunk(&doc2, b"{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":4,\"sort\":2}\n{\"ie\":5,\"bvar\":0}\n{\"ie\":6,\"bvar\":1}\n")
        pushChunk(&doc2, b"{\"ie\":7,\"sort\":0}\n{\"ie\":8,\"forallE\":{\"type\":6,\"body\":7}}\n{\"ie\":9,\"forallE\":{\"type\":5,\"body\":8}}\n{\"ie\":10,\"forallE\":{\"type\":4,\"body\":9}}\n")
        pushChunk(&doc2, b"{\"ie\":11,\"const\":{\"name\":5,\"us\":[2]}}\n{\"ie\":12,\"app\":{\"fn\":11,\"arg\":6}}\n{\"ie\":13,\"app\":{\"fn\":12,\"arg\":5}}\n{\"ie\":14,\"app\":{\"fn\":13,\"arg\":5}}\n")
        pushChunk(&doc2, b"{\"ie\":15,\"forallE\":{\"type\":5,\"body\":14}}\n{\"ie\":16,\"forallE\":{\"type\":4,\"body\":15}}\n")
        pushChunk(&doc2, b"{\"ie\":17,\"natVal\":\"18446744073709551615\"}\n{\"ie\":18,\"natVal\":\"2\"}\n{\"ie\":19,\"natVal\":\"18446744073709551617\"}\n")
        pushChunk(&doc2, b"{\"ie\":20,\"const\":{\"name\":4,\"us\":[]}}\n{\"ie\":21,\"app\":{\"fn\":20,\"arg\":17}}\n{\"ie\":22,\"app\":{\"fn\":21,\"arg\":18}}\n")
        pushChunk(&doc2, b"{\"ie\":23,\"const\":{\"name\":5,\"us\":[1]}}\n{\"ie\":24,\"app\":{\"fn\":23,\"arg\":1}}\n{\"ie\":25,\"app\":{\"fn\":24,\"arg\":22}}\n{\"ie\":26,\"app\":{\"fn\":25,\"arg\":19}}\n")
        pushChunk(&doc2, b"{\"ie\":27,\"const\":{\"name\":6,\"us\":[1]}}\n{\"ie\":28,\"app\":{\"fn\":27,\"arg\":1}}\n{\"ie\":29,\"app\":{\"fn\":28,\"arg\":19}}\n")
        pushChunk(&doc2, b"{\"ie\":30,\"lam\":{\"type\":1,\"body\":5}}\n{\"ie\":31,\"lam\":{\"type\":1,\"body\":30}}\n")
        pushChunk(&doc2, b"{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0,\"isRec\":true}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":1,\"induct\":1,\"cidx\":0,\"numParams\":0,\"numFields\":0},{\"name\":3,\"levelParams\":[],\"type\":2,\"induct\":1,\"cidx\":1,\"numParams\":0,\"numFields\":1}]}}\n")
        pushChunk(&doc2, b"{\"opaque\":{\"name\":4,\"levelParams\":[],\"type\":3,\"value\":31}}\n")
        pushChunk(&doc2, b"{\"inductive\":{\"types\":[{\"name\":5,\"levelParams\":[7],\"type\":10,\"numParams\":2,\"numIndices\":1}],\"ctors\":[{\"name\":6,\"levelParams\":[7],\"type\":16,\"induct\":5,\"cidx\":0,\"numParams\":2,\"numFields\":0}]}}\n")
        pushChunk(&doc2, b"{\"thm\":{\"name\":8,\"levelParams\":[],\"type\":26,\"value\":29}}\n")
        let r: VerifyReport = verifyChunked(doc2.asSpan(), chunkSize: 17)
        expect(r.code == CheckCode.ok && r.checkedDecls == 7 && r.sorryCount == 0)
    }

    test "2. Lean 4 #2298 ProjFromProp exploit (Real nanoda_lib pattern) REJECTED" {
        var doc = String(capacity: 1024)
        defer { doc.release() }
        pushChunk(&doc, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        pushChunk(&doc, b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"S\"}}\n{\"in\":2,\"str\":{\"pre\":1,\"str\":\"mk\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"exploit\"}}\n")
        pushChunk(&doc, b"{\"il\":1,\"succ\":0}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"const\":{\"name\":1,\"us\":[]}}\n")
        pushChunk(&doc, b"{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":4,\"forallE\":{\"type\":2,\"body\":1}}\n")
        pushChunk(&doc, b"{\"ie\":5,\"bvar\":0}\n{\"ie\":6,\"proj\":{\"typeName\":1,\"idx\":0,\"struct\":5}}\n{\"ie\":7,\"lam\":{\"type\":2,\"body\":6}}\n")
        pushChunk(&doc, b"{\"inductive\":{\"types\":[{\"name\":1,\"levelParams\":[],\"type\":0,\"numParams\":0,\"numIndices\":0}],\"ctors\":[{\"name\":2,\"levelParams\":[],\"type\":3,\"induct\":1,\"cidx\":0,\"numParams\":0,\"numFields\":1}]}}\n")
        pushChunk(&doc, b"{\"def\":{\"name\":3,\"levelParams\":[],\"type\":4,\"value\":7,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n")
        let r: VerifyReport = Lean4Kernel.verifyNdjson(doc.asSpan())
        expect(r.code == CheckCode.errTypeCheck)
    }

    test "3. Active sorryAx -> sorryDeclined (code=2, CLI exit 2)" {
        var doc = String(capacity: 768)
        defer { doc.release() }
        pushChunk(&doc, b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n")
        pushChunk(&doc, b"{\"in\":1,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"P\"}}\n{\"in\":4,\"str\":{\"pre\":0,\"str\":\"cheat\"}}\n")
        pushChunk(&doc, b"{\"il\":1,\"param\":2}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"bvar\":0}\n{\"ie\":3,\"forallE\":{\"type\":1,\"body\":2}}\n")
        pushChunk(&doc, b"{\"ie\":4,\"const\":{\"name\":3,\"us\":[]}}\n{\"ie\":5,\"const\":{\"name\":1,\"us\":[0]}}\n{\"ie\":6,\"app\":{\"fn\":5,\"arg\":4}}\n")
        pushChunk(&doc, b"{\"ie\":7,\"forallE\":{\"type\":0,\"body\":2}}\n{\"ie\":8,\"app\":{\"fn\":5,\"arg\":7}}\n")
        pushChunk(&doc, b"{\"axiom\":{\"name\":1,\"levelParams\":[2],\"type\":3}}\n{\"def\":{\"name\":3,\"levelParams\":[],\"type\":0,\"value\":7,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n{\"thm\":{\"name\":4,\"levelParams\":[],\"type\":4,\"value\":6}}\n")
        let r: VerifyReport = Lean4Kernel.verifyNdjson(doc.asSpan())
        expect(r.code == CheckCode.sorryDeclined && r.sorryCount == 1)
    }

    test "4. Depth-60 Shared DAG Bomb (2^60 tree expansion): O(N) hash-consed verification" {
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
        let pTy: u64 = arena.mkConst(nameId: 10, levels: [], tier: 0)
        _ = env.addConst(nameId: 10, kind: Lean4Const.kindAxiom, typeH: s1, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        let innerTy: u64 = arena.mkForallE(tyH: pTy, bodyH: pTy, tier: 0)
        let binTy: u64 = arena.mkForallE(tyH: pTy, bodyH: innerTy, tier: 0)
        let fConst: u64 = arena.mkConst(nameId: 11, levels: [], tier: 0)
        _ = env.addConst(nameId: 11, kind: Lean4Const.kindAxiom, typeH: binTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        let x0: u64 = arena.mkConst(nameId: 12, levels: [], tier: 0)
        _ = env.addConst(nameId: 12, kind: Lean4Const.kindAxiom, typeH: pTy, valH: ExprHandle.invalid, lvlParamsIn: [], hintKind: 0, hintHeight: 0, flags: 0, metaAIn: 0, metaBIn: 0)
        var dag: u64 = x0
        for _ in 0..60 {
            let f1: u64 = arena.mkApp(fConst, dag, tier: 0)
            dag = arena.mkApp(f1, dag, tier: 0)
        }
        let tyA: u64 = TypeChecker.infer(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dag)
        expect(tyA == pTy)
        expect(WhnfEngine.isDefEq(env, &arena, &lvls, &lctx, &cache, &nL, &nT, &nM, dag, dag))
    }

    test "5. --compare Challenge vs Solution: rejects forged helper def & accepts genuine proof" {
        var chal = String(capacity: 1024)
        var goodSol = String(capacity: 1024)
        var badSol = String(capacity: 1024)
        defer {
            badSol.release()
            goodSol.release()
            chal.release()
        }
        let hdr = b"{\"meta\":{\"format\":{\"version\":\"3.1.0\"}}}\n{\"in\":1,\"str\":{\"pre\":0,\"str\":\"H\"}}\n{\"in\":2,\"str\":{\"pre\":0,\"str\":\"Goal\"}}\n{\"in\":3,\"str\":{\"pre\":0,\"str\":\"sorryAx\"}}\n{\"in\":4,\"str\":{\"pre\":0,\"str\":\"u\"}}\n{\"il\":1,\"param\":4}\n{\"ie\":0,\"sort\":0}\n{\"ie\":1,\"sort\":1}\n{\"ie\":2,\"bvar\":0}\n{\"ie\":3,\"bvar\":1}\n{\"ie\":4,\"forallE\":{\"type\":1,\"body\":2}}\n{\"ie\":5,\"forallE\":{\"type\":2,\"body\":3}}\n{\"ie\":6,\"forallE\":{\"type\":0,\"body\":5}}\n{\"ie\":7,\"lam\":{\"type\":2,\"body\":2}}\n{\"ie\":8,\"lam\":{\"type\":0,\"body\":7}}\n{\"ie\":9,\"const\":{\"name\":1,\"us\":[]}}\n{\"ie\":10,\"const\":{\"name\":3,\"us\":[0]}}\n{\"ie\":11,\"app\":{\"fn\":10,\"arg\":9}}\n{\"axiom\":{\"name\":3,\"levelParams\":[4],\"type\":4}}\n"
        // Challenge: H := ∀ (p : Prop), p -> p (ie 6), Goal : H := sorryAx H (ie 11)
        pushChunk(&chal, hdr)
        pushChunk(&chal, b"{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":6,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n{\"thm\":{\"name\":2,\"levelParams\":[],\"type\":9,\"value\":11}}\n")
        // Good Solution: same H, genuine proof Goal : H := fun (p : Prop) (h : p) => h (ie 8)
        pushChunk(&goodSol, hdr)
        pushChunk(&goodSol, b"{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":6,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n{\"thm\":{\"name\":2,\"levelParams\":[],\"type\":9,\"value\":8}}\n")
        // Bad Solution: tampers H's body to `∀ p : Prop, ∀ q : Prop, q -> q` (ie 12) and proves THAT!
        pushChunk(&badSol, hdr)
        pushChunk(&badSol, b"{\"ie\":12,\"forallE\":{\"type\":0,\"body\":6}}\n{\"ie\":13,\"lam\":{\"type\":0,\"body\":8}}\n{\"def\":{\"name\":1,\"levelParams\":[],\"type\":0,\"value\":12,\"hints\":\"abbrev\",\"safety\":\"safe\"}}\n{\"thm\":{\"name\":2,\"levelParams\":[],\"type\":9,\"value\":13}}\n")
        let rGood: VerifyReport = Lean4Kernel.compareNdjson(challenge: chal.asSpan(), solution: goodSol.asSpan())
        let rBad: VerifyReport = Lean4Kernel.compareNdjson(challenge: chal.asSpan(), solution: badSol.asSpan())
        expect(rGood.code == CheckCode.ok && rBad.code == CheckCode.errConeDiverged)
    }
}
