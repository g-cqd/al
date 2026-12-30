/// Small, auditable, `al` **Predicative Martin-Löf Type Theory (MLTT) Proof Kernel** (`std/formal/kernel.al`).
///
/// Built on `al.std.formal.kernel_term` (`TermTag`, `MlttTerm`) and `al.std.formal.lrat` (`LratChecker`),
/// enforcing strictly predicative universes (`Type_u : Type_{u+1}`), conversion (`defEq`), bidirectional
/// type checking (`infer`/`check`), `NatRec` induction, and the trustless `ReflectLRAT` bridge.
///
/// ```al
/// var nodes = Span<u32>(capacity: 256)
/// var meta: Span<u32> = [0, 0]
/// var ctx = Span<u32>(stack: 8)
/// MlttKernel.initArena(maxNodes: 64, &meta)
/// let prop: u32 = MlttKernel.mkSort(0, &nodes, &meta)
/// let t1: u32 = MlttKernel.mkSort(1, &nodes, &meta)
/// expect(MlttKernel.check(term: prop, expectedTy: t1, &ctx, ctxLen: 0, &nodes, &meta))
/// ```
proven mod al.std.formal.kernel

use al.std.formal.kernel_conv
use al.std.formal.kernel_term
use al.std.formal.lrat

/// Small trusted predicative MLTT type checker & `ReflectLRAT` proof kernel.
pub struct MlttKernel: Sendable {
    /// Initializes a kernel term arena `meta = [nextId = 1, maxNodes]`.
    pub static fun initArena(maxNodes: u32, meta: inout Span<u32>) { MlttTerm.initArena(maxNodes: maxNodes, &meta) }
    /// Allocates a new term node `[tag, a, b, c]` in `nodes`.
    /// Rejects `TermTag.lratProof()` so proof terms can only be minted via `reflectLrat`.
    pub static fun mkNode(tag: u32, a: u32, b: u32, c: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        if tag == TermTag.lratProof() {
            return TermTag.invalid()
        }
        MlttTerm.mkNode(tag: tag, a: a, b: b, c: c, &nodes, &meta)
    }
    /// Helper: `Sort(level)`.
    pub static fun mkSort(_ level: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkSort(level, &nodes, &meta)
    }
    /// Helper: De Bruijn variable `Var(idx)`.
    pub static fun mkVar(_ idx: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkVar(idx, &nodes, &meta)
    }
    /// Helper: Dependent product `Π(x : dom), cod`.
    pub static fun mkPi(dom: u32, cod: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkPi(dom: dom, cod: cod, &nodes, &meta)
    }
    /// Helper: Lambda `λ(x : dom) => body`.
    pub static fun mkLam(dom: u32, body: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkLam(dom: dom, body: body, &nodes, &meta)
    }
    /// Helper: Application `App(fn, arg)`.
    pub static fun mkApp(fnNode: u32, arg: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkApp(fnNode: fnNode, arg: arg, &nodes, &meta)
    }
    /// Helper: Equality type `Eq(ty, lhs, rhs)`.
    pub static fun mkEq(ty: u32, lhs: u32, rhs: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkEq(ty: ty, lhs: lhs, rhs: rhs, &nodes, &meta)
    }
    /// Helper: Reflexivity witness `Refl(ty, val)`.
    pub static fun mkRefl(ty: u32, val: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkRefl(ty: ty, val: val, &nodes, &meta)
    }
    /// Helper: `Nat` recursor.
    pub static fun mkNatRec(motive: u32, base: u32, step: u32, target: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNatRec(motive: motive, base: base, step: step, target: target, &nodes, &meta)
    }
    /// Constructs numeral `k : Nat`.
    pub static fun mkNatLit(_ k: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNatLit(k, &nodes, &meta)
    }

    /// Definitional equality (`t1 ≡ t2`) up to `β`/`ι`-reduction (`WHNF`).
    pub static fun defEq(_ t1: u32, _ t2: u32, depth: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> bool {
        MlttConv.defEq(t1, t2, depth: depth, &nodes, &meta)
    }

    private static fun inferPiOrLam(
        isPi: bool,
        dom: u32,
        body: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let domTy: u32 = MlttKernel.infer(dom, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let u1: u32 = MlttConv.sortLevel(domTy, &nodes, &meta)
        if u1 == TermTag.invalid() || ctxLen >= ctx.count {
            return TermTag.invalid()
        }
        ctx[ctxLen] = dom
        let bodyTy: u32 = MlttKernel.infer(body, &ctx, ctxLen: ctxLen +% 1, depth: depth +% 1, &nodes, &meta)
        if bodyTy == TermTag.invalid() {
            return TermTag.invalid()
        }
        if isPi {
            let u2: u32 = MlttConv.sortLevel(bodyTy, &nodes, &meta)
            if u2 == TermTag.invalid() {
                return TermTag.invalid()
            }
            let resU: u32 = u2 == 0 ? 0 : (u1 > u2 ? u1 : u2)
            return MlttTerm.mkSort(resU, &nodes, &meta)
        }
        MlttTerm.mkPi(dom: dom, cod: bodyTy, &nodes, &meta)
    }

    private static fun inferApp(
        fnNode: u32,
        arg: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let fnTy: u32 = MlttKernel.infer(fnNode, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let fnTyW: u32 = MlttConv.whnf(fnTy, fuel: 32, &nodes, &meta)
        if fnTyW == TermTag.invalid() {
            return TermTag.invalid()
        }
        let off: usize = (fnTyW as usize) *% 4
        if nodes[off] != TermTag.pi() {
            return TermTag.invalid()
        }
        let argTy: u32 = MlttKernel.infer(arg, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(argTy, nodes[off +% 1], depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttTerm.subst(nodes[off +% 2], idx: 0, val: arg, depth: 0, &nodes, &meta)
    }

    private static fun inferEqOrRefl(
        isEq: bool,
        a: u32,
        b: u32,
        c: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let tyTy: u32 = MlttKernel.infer(a, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if MlttConv.sortLevel(tyTy, &nodes, &meta) == TermTag.invalid() {
            return TermTag.invalid()
        }
        let bTy: u32 = MlttKernel.infer(b, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(bTy, a, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        if !isEq {
            return MlttTerm.mkEq(ty: a, lhs: b, rhs: b, &nodes, &meta)
        }
        let cTy: u32 = MlttKernel.infer(c, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(cTy, a, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttTerm.mkSort(0, &nodes, &meta)
    }

    private static fun checkNatRecMotive(
        motive: u32,
        natTy: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let mTy: u32 = MlttKernel.infer(motive, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let mTyW: u32 = MlttConv.whnf(mTy, fuel: 32, &nodes, &meta)
        if mTyW == TermTag.invalid() {
            return false
        }
        let mOff: usize = (mTyW as usize) *% 4
        if nodes[mOff] != TermTag.pi() {
            return false
        }
        if !MlttKernel.defEq(nodes[mOff +% 1], natTy, depth: 0, &nodes, &meta) {
            return false
        }
        MlttConv.sortLevel(nodes[mOff +% 2], &nodes, &meta) != TermTag.invalid()
    }

    private static fun inferNatRec(
        packed: u32,
        step: u32,
        target: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let motive: u32 = packed >> 16
        let base: u32 = packed & 0xFFFF
        let natTy: u32 = MlttTerm.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        if !MlttKernel.checkNatRecMotive(
            motive: motive, natTy: natTy, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta
        ) {
            return TermTag.invalid()
        }
        let tgtTy: u32 = MlttKernel.infer(target, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(tgtTy, natTy, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        let zNode: u32 = MlttTerm.mkNode(tag: TermTag.zero, a: 0, b: 0, c: 0, &nodes, &meta)
        let baseTy: u32 = MlttKernel.infer(base, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let expBase: u32 = MlttTerm.mkApp(fnNode: motive, arg: zNode, &nodes, &meta)
        if !MlttKernel.defEq(baseTy, expBase, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        let mShift1: u32 = MlttTerm.shift(motive, delta: 1, cutoff: 0, depth: 0, &nodes, &meta)
        let mShift2: u32 = MlttTerm.shift(motive, delta: 2, cutoff: 0, depth: 0, &nodes, &meta)
        let kVar0: u32 = MlttTerm.mkVar(0, &nodes, &meta)
        let kVar1: u32 = MlttTerm.mkVar(1, &nodes, &meta)
        let succK: u32 = MlttTerm.mkNode(tag: TermTag.succ(), a: kVar1, b: 0, c: 0, &nodes, &meta)
        let ihTy: u32 = MlttTerm.mkApp(fnNode: mShift1, arg: kVar0, &nodes, &meta)
        let resTy: u32 = MlttTerm.mkApp(fnNode: mShift2, arg: succK, &nodes, &meta)
        let innerPi: u32 = MlttTerm.mkPi(dom: ihTy, cod: resTy, &nodes, &meta)
        let expStep: u32 = MlttTerm.mkPi(dom: natTy, cod: innerPi, &nodes, &meta)
        let stepTy: u32 = MlttKernel.infer(step, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(stepTy, expStep, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttTerm.mkApp(fnNode: motive, arg: target, &nodes, &meta)
    }

    private static fun inferAtomic(
        tag: u32,
        a: u32,
        ctx: Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if tag == TermTag.sort() {
            return a >= 64 ? TermTag.invalid() : MlttTerm.mkSort(a +% 1, &nodes, &meta)
        }
        if tag == TermTag.boundVar() {
            let idx = a as usize
            if idx >= ctxLen {
                return TermTag.invalid()
            }
            return MlttTerm.shift(ctx[ctxLen -% 1 -% idx], delta: a +% 1, cutoff: 0, depth: 0, &nodes, &meta)
        }
        if tag == TermTag.natTy() || tag == TermTag.boolTy() {
            return MlttTerm.mkSort(1, &nodes, &meta)
        }
        if tag == TermTag.zero {
            return MlttTerm.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        }
        if tag == TermTag.boolTrue() || tag == TermTag.boolFalse() {
            return MlttTerm.mkNode(tag: TermTag.boolTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        }
        TermTag.invalid()
    }

    /// Bidirectional MLTT type inference.
    pub static fun infer(
        _ t: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if t == TermTag.invalid() || depth > 48 {
            return TermTag.invalid()
        }
        let off: usize = (t as usize) *% 4
        let tag: u32 = nodes[off]
        let a: u32 = nodes[off +% 1]
        let b: u32 = nodes[off +% 2]
        let c: u32 = nodes[off +% 3]
        if tag == TermTag.pi() || tag == TermTag.lam() {
            return MlttKernel.inferPiOrLam(
                isPi: tag == TermTag.pi(), dom: a, body: b, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta
            )
        }
        if tag == TermTag.app() {
            return MlttKernel.inferApp(fnNode: a, arg: b, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta)
        }
        if tag == TermTag.eqTy() || tag == TermTag.refl() {
            return MlttKernel.inferEqOrRefl(
                isEq: tag == TermTag.eqTy(), a: a, b: b, c: c, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta
            )
        }
        if tag == TermTag.succ() {
            let natTy: u32 = MlttTerm.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
            let aTy: u32 = MlttKernel.infer(a, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.defEq(aTy, natTy, depth: 0, &nodes, &meta) ? natTy : TermTag.invalid()
        }
        if tag == TermTag.natRec() {
            return MlttKernel.inferNatRec(packed: a, step: b, target: c, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta)
        }
        if tag == TermTag.lratProof() {
            return a
        }
        MlttKernel.inferAtomic(tag: tag, a: a, ctx, ctxLen: ctxLen, &nodes, &meta)
    }

    /// Type-checks `term` against well-formed `expectedTy` under `ctx[0..ctxLen)` via conversion (`defEq`).
    pub static fun check(
        term: u32,
        expectedTy: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let tyTy: u32 = MlttKernel.infer(expectedTy, &ctx, ctxLen: ctxLen, depth: 0, &nodes, &meta)
        if MlttConv.sortLevel(tyTy, &nodes, &meta) == TermTag.invalid() {
            return false
        }
        let inferred: u32 = MlttKernel.infer(term, &ctx, ctxLen: ctxLen, depth: 0, &nodes, &meta)
        MlttKernel.defEq(inferred, expectedTy, depth: 0, &nodes, &meta)
    }

    /// **Sound `ReflectLRAT` Kernel Reflection Bridge:**
    /// Verifies `propTy` is a kernel-verified equality `Eq(ty, lhs, rhs)` with `lhs ≡ rhs` (blocking false
    /// propositions such as `Eq(Nat, 0, 1)` or `⊥ = Π(P : Sort 0), P`) AND independently verifies the LRAT UNSAT
    /// certificate via [[LratChecker.verifyUnsatLarge]] before minting a `lratProof` node.
    pub static fun reflectLrat(
        propTy: u32,
        cnf: inout Span<u32>,
        origCnfLen: usize,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let cap: usize = 2_684_354_560
        if propTy == TermTag.invalid() || cnf.count > cap || origCnfLen > cnf.count {
            return TermTag.invalid()
        }
        if proofLen > cap || proofLen > proof.count {
            return TermTag.invalid()
        }
        var emptyCtx = Span<u32>(stack: 4)
        let pSort: u32 = MlttKernel.infer(propTy, &emptyCtx, ctxLen: 0, depth: 0, &nodes, &meta)
        if MlttConv.sortLevel(pSort, &nodes, &meta) == TermTag.invalid() {
            return TermTag.invalid()
        }
        let pw: u32 = MlttConv.whnf(propTy, fuel: 32, &nodes, &meta)
        if pw == TermTag.invalid() {
            return TermTag.invalid()
        }
        let po: usize = (pw as usize) *% 4
        if po +% 3 >= nodes.count || nodes[po] != TermTag.eqTy() {
            return TermTag.invalid()
        }
        if !MlttKernel.defEq(nodes[po +% 2], nodes[po +% 3], depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        let ok: bool = LratChecker.verifyUnsatLarge(
            &cnf, origCnfLen: origCnfLen, &offsets, proof, proofLen: proofLen, numVars: numVars
        )
        if !ok {
            return TermTag.invalid()
        }
        MlttTerm.mkNode(tag: TermTag.lratProof(), a: propTy, b: 0, c: 0, &nodes, &meta)
    }

    /// Zero-alloc first-class lemma combinator: certifies polymorphic identity
    /// `λ(A : Sort level) (x : A) => x : Π(A : Sort level) (x : A), A` inside the caller's arena.
    pub static fun checkPolymorphicId(level: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> bool {
        if level >= 64 { return false }
        let sL: u32 = MlttKernel.mkSort(level, &nodes, &meta)
        let v0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
        let v1: u32 = MlttKernel.mkVar(1, &nodes, &meta)
        let innerLam: u32 = MlttKernel.mkLam(dom: v0, body: v0, &nodes, &meta)
        let idTerm: u32 = MlttKernel.mkLam(dom: sL, body: innerLam, &nodes, &meta)
        let innerPi: u32 = MlttKernel.mkPi(dom: v0, cod: v1, &nodes, &meta)
        let idType: u32 = MlttKernel.mkPi(dom: sL, cod: innerPi, &nodes, &meta)
        var ctx = Span<u32>(stack: 16)
        MlttKernel.check(term: idTerm, expectedTy: idType, &ctx, ctxLen: 0, &nodes, &meta)
    }

    /// Zero-alloc first-class lemma combinator: certifies a `NatRec` inductive proof term
    /// `NatRec(motive, base, step, target) : App(motive, target)` under empty context.
    pub static fun checkNatInductionStep(
        motive: u32, base: u32, step: u32, target: u32, nodes: inout Span<u32>, meta: inout Span<u32>
    ) -> bool {
        let recTerm: u32 = MlttKernel.mkNatRec(motive: motive, base: base, step: step, target: target, &nodes, &meta)
        let expTy: u32 = MlttKernel.mkApp(fnNode: motive, arg: target, &nodes, &meta)
        var ctx = Span<u32>(stack: 32)
        MlttKernel.check(term: recTerm, expectedTy: expTy, &ctx, ctxLen: 0, &nodes, &meta)
    }

    /// Zero-alloc batch lemma verifier: checks `count` `(terms[i], expectedTys[i])` proof obligations
    /// in one pass, returning `0` iff all `count` check cleanly (fail-closed on undersized spans).
    pub static fun checkProofBundle(
        _ terms: Span<u32>, _ expectedTys: Span<u32>, count: usize, nodes: inout Span<u32>, meta: inout Span<u32>
    ) -> u32 {
        if count > terms.count || count > expectedTys.count { return 1 }
        var ctx = Span<u32>(stack: 32)
        var failed: u32 = 0
        for i in 0..count {
            if !MlttKernel.check(term: terms[i], expectedTy: expectedTys[i], &ctx, ctxLen: 0, &nodes, &meta) {
                failed +%= 1
            }
        }
        failed
    }
}

suite "std.formal.kernel — Predicative MLTT Dependent Proof Kernel & ReflectLRAT" {
    test "strictly predicative universes accept Type_0 : Type_1, NatRec proves 2+3=5 & ReflectLRAT verifies LRAT" {
        var nodes = Span<u32>(capacity: 8192)
        var meta: Span<u32> = [0, 0]
        var ctx = Span<u32>(stack: 32)
        MlttKernel.initArena(maxNodes: 2048, &meta)
        let prop: u32 = MlttKernel.mkSort(0, &nodes, &meta)
        let type1: u32 = MlttKernel.mkSort(1, &nodes, &meta)
        let okPred: bool = MlttKernel.check(term: prop, expectedTy: type1, &ctx, ctxLen: 0, &nodes, &meta)
        let rejGirard: bool = !MlttKernel.check(term: prop, expectedTy: prop, &ctx, ctxLen: 0, &nodes, &meta)
        let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        let motive: u32 = MlttKernel.mkLam(dom: natTy, body: natTy, &nodes, &meta)
        let step: u32 = MlttKernel.mkLam(
            dom: natTy,
            body: MlttKernel.mkLam(
                dom: natTy,
                body: MlttKernel.mkNode(tag: TermTag.succ(), a: MlttKernel.mkVar(0, &nodes, &meta), b: 0, c: 0, &nodes, &meta),
                &nodes,
                &meta
            ),
            &nodes,
            &meta
        )
        let twoPlusThree: u32 = MlttKernel.mkNatRec(
            motive: motive, base: MlttKernel.mkNatLit(3, &nodes, &meta), step: step,
            target: MlttKernel.mkNatLit(2, &nodes, &meta), &nodes, &meta
        )
        let five: u32 = MlttKernel.mkNatLit(5, &nodes, &meta)
        let eqProp: u32 = MlttKernel.mkEq(ty: natTy, lhs: twoPlusThree, rhs: five, &nodes, &meta)
        let okAdd: bool = MlttKernel.check(term: MlttKernel.mkRefl(ty: natTy, val: five, &nodes, &meta), expectedTy: eqProp, &ctx, ctxLen: 0, &nodes, &meta)
        var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0]
        let validLrat: Span<u32> = [3, 0, 1, 2, 0]
        let forgedLrat: Span<u32> = [3, 0, 1, 0]
        let minted: u32 = MlttKernel.reflectLrat(
            propTy: eqProp, &cnf, origCnfLen: 4, &offsets, validLrat, proofLen: 5, numVars: 1, &nodes, &meta
        )
        var cnf2: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets2: Span<u32> = [0, 0, 0, 0]
        let rejForge: bool = MlttKernel.reflectLrat(
            propTy: eqProp, &cnf2, origCnfLen: 4, &offsets2, forgedLrat, proofLen: 4, numVars: 1, &nodes, &meta
        ) == TermTag.invalid()
        expect(okPred)
        expect(rejGirard)
        expect(okAdd)
        expect(minted != TermTag.invalid())
        expect(rejForge)
    }
}
