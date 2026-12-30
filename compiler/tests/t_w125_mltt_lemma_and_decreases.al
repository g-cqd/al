/// Wave 125 (`t1271` — `VRF-T11`) Verification Suite:
///   1. Cross-module `LemmaDag.checkMultiModuleAcyclic`: rejects 2-file & 3-file cross-module lemma cycles
///      while certifying acyclic multi-module lemma DAGs (`0` leaks).
///   2. Well-founded recursive `decreases <var>` termination (`LemmaDag.checkDecreasesTermination`):
///      accepts guarded `fact(n - 1)` / `log2(n >> 1)` / `halve(n / 2)` and rejects non-decreasing
///      `bad(n)`, `bad(n + 1)`, and unguarded `bad(n - 1)` fail-closed.
///   3. First-class `MlttKernel` lemma combinators (`checkPolymorphicId`, `checkNatInductionStep`,
///      `checkProofBundle`): certifies valid dependent `Π`/`λ`/`NatRec` proofs & rejects Girard/ill-typed terms.
proven mod compiler.tests.t_w125_mltt_lemma_and_decreases

use al.std.formal.kernel
use al.std.formal.kernel_term
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.lemma_dag

private fun copyInto(dst: inout Span<u8>, at off: usize, _ src: Span<u8>) -> usize {
    for i in 0..src.count { dst[off +% i] = src[i] }
    off +% src.count
}

private fun checkDecreasesSrc(_ src: Span<u8>) -> u32 {
    var toks = Span<u64>.allocate(count: 2048)
    var ast = Span<u32>.allocate(count: 8192)
    var extra = Span<u32>.allocate(count: 4096)
    defer {
        toks.deallocate()
        ast.deallocate()
        extra.deallocate()
    }
    var sc = Span<u8>(stack: 16)
    var st = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &sc)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 99 }
    LemmaDag.checkDecreasesTermination(src, toks[0..tn], ast, extra, moduleRoot: root)
}

test "1. Cross-module LemmaDag certifies acyclic 3-module DAG & rejects 2-file and 3-file lemma cycles" {
    var buf = Span<u8>.allocate(count: 4096)
    defer { buf.deallocate() }
    var offs = Span<usize>(stack: 3)
    var lens = Span<usize>(stack: 3)

    // Case A: Acyclic 3-module lemma DAG: modC.lemmaTop -> modB.lemmaMid -> modA.lemmaBase
    let aOk: Span<u8> = b"proven mod modA\npub fun lemmaBase(_ x: i64) -> i64 { x }\n"
    let bOk: Span<u8> = b"proven mod modB\npub fun lemmaMid(_ x: i64) -> i64 { modA.lemmaBase(x) }\n"
    let cOk: Span<u8> = b"proven mod modC\npub fun lemmaTop(_ x: i64) -> i64 { modB.lemmaMid(x) }\n"
    var cur: usize = 0
    offs[0] = cur
    lens[0] = aOk.count
    cur = copyInto(&buf, at: cur, aOk)
    offs[1] = cur
    lens[1] = bOk.count
    cur = copyInto(&buf, at: cur, bOk)
    offs[2] = cur
    lens[2] = cOk.count
    cur = copyInto(&buf, at: cur, cOk)
    expect(LemmaDag.checkMultiModuleAcyclic(buf[0..cur], offs, lens, moduleCount: 3) == 0)

    // Case B: 2-file mutual cross-module lemma cycle: modA.lemma1 -> modB.lemma2 -> modA.lemma1
    let aCyc2: Span<u8> = b"proven mod modA\npub fun lemma1(_ x: i64) -> i64 { modB.lemma2(x) }\n"
    let bCyc2: Span<u8> = b"proven mod modB\npub fun lemma2(_ x: i64) -> i64 { modA.lemma1(x) }\n"
    cur = 0
    offs[0] = cur
    lens[0] = aCyc2.count
    cur = copyInto(&buf, at: cur, aCyc2)
    offs[1] = cur
    lens[1] = bCyc2.count
    cur = copyInto(&buf, at: cur, bCyc2)
    expect(LemmaDag.checkMultiModuleAcyclic(buf[0..cur], offs, lens, moduleCount: 2) == 2)

    // Case C: 3-file cross-module lemma cycle: modA.lemmaA -> modB.lemmaB -> modC.lemmaC -> modA.lemmaA
    let mA: Span<u8> = b"proven mod modA\npub fun lemmaA(_ x: i64) -> i64 { modB.lemmaB(x) }\n"
    let mB: Span<u8> = b"proven mod modB\npub fun lemmaB(_ x: i64) -> i64 { modC.lemmaC(x) }\n"
    let mC: Span<u8> = b"proven mod modC\npub fun lemmaC(_ x: i64) -> i64 { modA.lemmaA(x) }\n"
    cur = 0
    offs[0] = cur
    lens[0] = mA.count
    cur = copyInto(&buf, at: cur, mA)
    offs[1] = cur
    lens[1] = mB.count
    cur = copyInto(&buf, at: cur, mB)
    offs[2] = cur
    lens[2] = mC.count
    cur = copyInto(&buf, at: cur, mC)
    expect(LemmaDag.checkMultiModuleAcyclic(buf[0..cur], offs, lens, moduleCount: 3) == 3)
}

test "2. decreases termination accepts guarded n-1 / n>>1 / n/2 & rejects bad(n), bad(n+1), unguarded bad(n-1)" {
    let okFact: Span<u8> = b"proven mod m\npub fun fact(_ n: i64) -> i64 spec { requires n >= 0; decreases n } {\n    if n <= 0 { return 1 }\n    n *% fact(n - 1)\n}\n"
    let okLog2: Span<u8> = b"proven mod m\npub fun log2(_ n: i64) -> i64 spec { requires n >= 0; decreases n } {\n    if n > 0 { return 1 +% log2(n >> 1) }\n    0\n}\n"
    let okHalve: Span<u8> = b"proven mod m\npub fun halve(_ n: i64) -> i64 spec { requires n >= 0; decreases n } {\n    (n <= 0) ? 0 : (1 +% halve(n / 2))\n}\n"
    let badSame: Span<u8> = b"proven mod m\npub fun bad(_ n: i64) -> i64 spec { requires n >= 0; decreases n } {\n    if n <= 0 { return 1 }\n    bad(n)\n}\n"
    let badGrow: Span<u8> = b"proven mod m\npub fun bad(_ n: i64) -> i64 spec { requires n >= 0; decreases n } {\n    if n <= 0 { return 1 }\n    bad(n + 1)\n}\n"
    let badUnguarded: Span<u8> = b"proven mod m\npub fun bad(_ n: i64) -> i64 spec { decreases n } {\n    bad(n - 1)\n}\n"

    expect(checkDecreasesSrc(okFact) == 0)
    expect(checkDecreasesSrc(okLog2) == 0)
    expect(checkDecreasesSrc(okHalve) == 0)
    expect(checkDecreasesSrc(badSame) > 0)
    expect(checkDecreasesSrc(badGrow) > 0)
    expect(checkDecreasesSrc(badUnguarded) > 0)
}

test "3. First-class MlttKernel lemma combinators certify Pi/Lam/NatRec proofs & reject ill-typed/Girard terms" {
    var nodes = Span<u32>.allocate(count: 8192)
    defer { nodes.deallocate() }
    var meta: Span<u32> = [0, 0]
    MlttKernel.initArena(maxNodes: 2048, &meta)

    // 3a. Polymorphic identity at Sort 0 and Sort 1; out-of-range level rejected fail-closed
    expect(MlttKernel.checkPolymorphicId(level: 0, &nodes, &meta))
    expect(MlttKernel.checkPolymorphicId(level: 1, &nodes, &meta))
    expect(!MlttKernel.checkPolymorphicId(level: 64, &nodes, &meta))

    // 3b. NatRec inductive proof step (valid vs ill-typed base case)
    let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let boolTy: u32 = MlttKernel.mkNode(tag: TermTag.boolTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let motive: u32 = MlttKernel.mkLam(dom: natTy, body: natTy, &nodes, &meta)
    let v0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
    let succV0: u32 = MlttKernel.mkNode(tag: TermTag.succ(), a: v0, b: 0, c: 0, &nodes, &meta)
    let innerStep: u32 = MlttKernel.mkLam(dom: natTy, body: succV0, &nodes, &meta)
    let step: u32 = MlttKernel.mkLam(dom: natTy, body: innerStep, &nodes, &meta)
    let three: u32 = MlttKernel.mkNatLit(3, &nodes, &meta)
    let two: u32 = MlttKernel.mkNatLit(2, &nodes, &meta)
    let bTrue: u32 = MlttKernel.mkNode(tag: TermTag.boolTrue(), a: 0, b: 0, c: 0, &nodes, &meta)
    expect(MlttKernel.checkNatInductionStep(motive: motive, base: three, step: step, target: two, &nodes, &meta))
    expect(!MlttKernel.checkNatInductionStep(motive: motive, base: bTrue, step: step, target: two, &nodes, &meta))

    // 3c. Batch proof bundle: 2 valid proofs pass (0 failures); adding Girard Sort 0 : Sort 0 + Bool:Nat fails (2 failures)
    let s0: u32 = MlttKernel.mkSort(0, &nodes, &meta)
    let s1: u32 = MlttKernel.mkSort(1, &nodes, &meta)
    let refl2: u32 = MlttKernel.mkRefl(ty: natTy, val: two, &nodes, &meta)
    let eq22: u32 = MlttKernel.mkEq(ty: natTy, lhs: two, rhs: two, &nodes, &meta)
    var okTerms: Span<u32> = [s0, refl2]
    var okTys: Span<u32> = [s1, eq22]
    expect(MlttKernel.checkProofBundle(okTerms, okTys, count: 2, &nodes, &meta) == 0)

    var badTerms: Span<u32> = [s0, bTrue, refl2]
    var badTys: Span<u32> = [s0, natTy, eq22]
    expect(MlttKernel.checkProofBundle(badTerms, badTys, count: 3, &nodes, &meta) == 2)
    expect(MlttKernel.checkProofBundle(okTerms, okTys, count: 5, &nodes, &meta) == 1)
    let _bt: u32 = boolTy
}
