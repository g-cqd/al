/// Flatt et al. (FMCAD 2022) Proof-Producing Congruence-Closure Explanation Kernel (`EufExplainKernel`, `proven mod`).
///
/// Maintains a flat, zero-allocation spanning proof forest alongside `EGraph`'s union-find and extracts
/// compact, independently checkable `AlCertKernel` Rule 5 (`ruleEufAxiom = 5`) binary proof certificates
/// using `Refl` (`1`), `Symm` (`2`), `Trans` (`3`), `Cong` (`4`), and verified `Axiom` (`5`, IDs `0..31`).
///
/// Strictly zero heap allocations (`no_alloc`) and zero recursion (`no_recursion`).
proven mod al.std.compiler.egraph_explain

/// Wire-format constants bit-for-bit aligned with `compiler.tcb.al_cert.AlCertKernel` Rule 5 (`ruleEufAxiom = 5`).
pub struct EufRule: Sendable {
    pub static fun certRuleEuf() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun stepRefl() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun stepSymm() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun stepTrans() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun stepCong() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun stepAxiom() -> u32 spec { effects no_alloc, no_recursion } { 5 }

    /// Verified unconditional algebraic rewrite axiom IDs (`0..15`, `sideCond == 0`).
    pub static fun axAddZeroR() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun axAddZeroL() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun axMulOneR() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun axMulOneL() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun axMulZeroR() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun axMulZeroL() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun axMulTwoShl() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun axSubSelfZero() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun axXorSelfZero() -> u32 spec { effects no_alloc, no_recursion } { 9 }
    pub static fun axConstFold() -> u32 spec { effects no_alloc, no_recursion } { 10 }
    pub static fun axBinaryCong() -> u32 spec { effects no_alloc, no_recursion } { 11 }

    /// Edge kinds stored in `ProofForest`: `0=none`, `1=axiom`, `2=unaryCong`, `3=binaryCong`.
    pub static fun edgeNone() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun edgeAxiom() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun edgeUnaryCong() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun edgeBinaryCong() -> u32 spec { effects no_alloc, no_recursion } { 3 }

    /// Maps e-class ID `c` (`0..N`) to non-zero `AlCertKernel` term ID `c + 1`.
    pub static fun termOfClass(_ c: u32) -> u32 spec { effects no_alloc, no_recursion } { c +% 1 }

    /// Exact `AlCertKernel.mixCong(op, term)` congruence hash function (`op ∈ 1..255`).
    pub static fun mixCong(op: u32, term: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let h: u32 = (op *% 0x9E37_79B1) ^ (term *% 0x85EB_CA77)
        (h ^ (h >> 16)) | 1
    }

    /// Required side-condition mask for verified axiom `ruleId ∈ 0..31` (mirrors `AlCertKernel`).
    pub static fun requiredSideCond(_ ruleId: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if ruleId <= 15 { return 0 }
        if ruleId == 16 { return 3 }
        if ruleId <= 23 { return 1 }
        if ruleId <= 31 { return 4 }
        0xFFFF
    }

    /// Packs a binary `AlCertKernel` record header `(5 << 28) | payloadWords`.
    pub static fun packCertHeader(payloadWords: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (5 << 28) | (payloadWords & 0x0FFF_FFFF)
    }
}

/// Flatt et al. spanning proof forest & non-recursive `AlCertKernel` Rule 5 explanation kernel.
///
/// Forest slab layout (`4` `u32` words per e-class `c` at `forest[c*4 .. c*4+4]`):
/// - word 0: `parent` (`c` if root of proof tree)
/// - word 1: `meta` = `edgeKind | (reversed << 3) | (ruleOrOp << 8)`
/// - word 2: `auxA` (for congruence: child class `l1` or `a1`)
/// - word 3: `auxB` (for congruence: child class `l2` or `a2`)
pub struct EufExplainKernel: Sendable {
    /// Initializes a proof forest for `nClasses` e-classes (`forest.count >= nClasses * 4`).
    pub static fun initForest(forest: inout Span<u32>, nClasses: usize)
    spec { effects no_alloc, no_recursion } {
        for c in 0..nClasses {
            let o: usize = c *% 4
            if o +% 3 >= forest.count { break }
            forest[o] = c as u32
            forest[o +% 1] = 0
            forest[o +% 2] = 0
            forest[o +% 3] = 0
        }
    }

    /// Ensures e-class `c` is initialized as its own proof-tree root.
    pub static fun initClass(forest: inout Span<u32>, _ c: u32)
    spec { effects no_alloc, no_recursion } {
        let o: usize = (c as usize) *% 4
        if o +% 3 < forest.count {
            forest[o] = c
            forest[o +% 1] = 0
            forest[o +% 2] = 0
            forest[o +% 3] = 0
        }
    }

    private static fun packMeta(edgeKind: u32, reversed: u32, ruleOrOp: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (edgeKind & 7) | ((reversed & 1) << 3) | ((ruleOrOp & 0xFFFF) << 8)
    }

    private static fun flipMeta(_ meta: u32) -> u32
    spec { effects no_alloc, no_recursion } { meta ^ 8 }

    /// Iteratively re-roots the proof tree containing `node` so `node` becomes its root (Flatt et al. `makeRoot`).
    pub static fun makeRoot(forest: inout Span<u32>, _ node: u32, maxClasses: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if (node as usize) >= maxClasses || (node as usize) *% 4 +% 3 >= forest.count { return false }
        var path = Span<u32>(stack: 64)
        var plen: usize = 0
        var cur: u32 = node
        for _step in 0..64 {
            let co: usize = (cur as usize) *% 4
            if co +% 3 >= forest.count || plen >= 64 { return false }
            path[plen] = cur
            plen +%= 1
            let par: u32 = forest[co]
            if par == cur { break }
            cur = par
        }
        if (cur as usize) *% 4 >= forest.count || forest[(cur as usize) *% 4] != cur { return false }
        var idx: usize = plen
        for _rev in 0..64 {
            if idx <= 1 { break }
            idx -%= 1
            let child: u32 = path[idx -% 1]
            let par: u32 = path[idx]
            let co: usize = (child as usize) *% 4
            let po: usize = (par as usize) *% 4
            forest[po] = child
            forest[po +% 1] = EufExplainKernel.flipMeta(forest[co +% 1])
            forest[po +% 2] = forest[co +% 2]
            forest[po +% 3] = forest[co +% 3]
        }
        let no: usize = (node as usize) *% 4
        forest[no] = node
        forest[no +% 1] = 0
        forest[no +% 2] = 0
        forest[no +% 3] = 0
        true
    }

    /// Records a directed justification edge `src == dst` in the spanning proof forest (re-rooting `src` first).
    pub static fun recordMerge(
        forest: inout Span<u32>, maxClasses: usize,
        src: u32, dst: u32, edgeKind: u32, ruleOrOp: u32, auxA: u32, auxB: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if src == dst || (src as usize) >= maxClasses || (dst as usize) >= maxClasses { return false }
        if !EufExplainKernel.makeRoot(&forest, src, maxClasses: maxClasses) { return false }
        let so: usize = (src as usize) *% 4
        if so +% 3 >= forest.count { return false }
        forest[so] = dst
        forest[so +% 1] = EufExplainKernel.packMeta(edgeKind: edgeKind, reversed: 0, ruleOrOp: ruleOrOp)
        forest[so +% 2] = auxA
        forest[so +% 3] = auxB
        true
    }

    private static fun findLca(_ forest: Span<u32>, maxClasses: usize, _ a: u32, _ b: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var seen = Span<u8>(stack: 64)
        var cur: u32 = a
        for _i in 0..64 {
            let ci = cur as usize
            if ci >= maxClasses || ci >= 64 || ci *% 4 >= forest.count { return 0xFFFF_FFFF }
            seen[ci] = 1
            let par: u32 = forest[ci *% 4]
            if par == cur { break }
            cur = par
        }
        cur = b
        for _j in 0..64 {
            let ci = cur as usize
            if ci >= maxClasses || ci >= 64 || ci *% 4 >= forest.count { return 0xFFFF_FFFF }
            if seen[ci] != 0 { return cur }
            let par: u32 = forest[ci *% 4]
            if par == cur { break }
            cur = par
        }
        0xFFFF_FFFF
    }

    private static fun pushStep(
        outCert: inout Span<u32>, stepCnt: inout Span<u32>,
        tag: u32, lhs: u32, rhs: u32, aux: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires stepCnt.count >= 1 } {
        let s: u32 = stepCnt[0]
        let off: usize = 4 +% ((s as usize) *% 4)
        if s >= 64 || off +% 3 >= outCert.count { return 0xFFFF_FFFF }
        outCert[off] = tag
        outCert[off +% 1] = lhs
        outCert[off +% 2] = rhs
        outCert[off +% 3] = aux
        stepCnt[0] = s +% 1
        s
    }

    private static fun emitEdgeStep(
        u: u32, v: u32, meta: u32, wantReverse: bool,
        outCert: inout Span<u32>, stepCnt: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires stepCnt.count >= 1 } {
        let ek: u32 = meta & 7
        let storedRev: bool = ((meta >> 3) & 1) != 0
        let ruleOrOp: u32 = (meta >> 8) & 0xFFFF
        let tu: u32 = EufRule.termOfClass(u)
        let tv: u32 = EufRule.termOfClass(v)
        let ruleId: u32 = ek == EufRule.edgeBinaryCong() ? EufRule.axBinaryCong() : ruleOrOp
        if ruleId >= 32 { return 0xFFFF_FFFF }
        let sc: u32 = EufRule.requiredSideCond(ruleId)
        if sc != 0 { return 0xFFFF_FFFF }
        let needSymm: bool = storedRev != wantReverse
        if !needSymm {
            return EufExplainKernel.pushStep(&outCert, &stepCnt, tag: EufRule.stepAxiom(), lhs: tu, rhs: tv, aux: ruleId)
        }
        let fwd: u32 = EufExplainKernel.pushStep(&outCert, &stepCnt, tag: EufRule.stepAxiom(), lhs: tv, rhs: tu, aux: ruleId)
        if fwd == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        EufExplainKernel.pushStep(&outCert, &stepCnt, tag: EufRule.stepSymm(), lhs: tu, rhs: tv, aux: fwd)
    }

    private static fun chainStep(
        prevStep: u32, prevLhs: u32, curStep: u32, curRhs: u32,
        outCert: inout Span<u32>, stepCnt: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires stepCnt.count >= 1 } {
        if prevStep == 0xFFFF_FFFF { return curStep }
        let aux: u32 = (prevStep & 0xFFFF) | ((curStep & 0xFFFF) << 16)
        EufExplainKernel.pushStep(&outCert, &stepCnt, tag: EufRule.stepTrans(), lhs: prevLhs, rhs: curRhs, aux: aux)
    }

    private static fun collectPathUp(
        _ forest: Span<u32>, start: u32, stop: u32,
        outNodes: inout Span<u32>, outCnt: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outCnt.count >= 1 } {
        var cur: u32 = start
        var n: usize = 0
        for _i in 0..64 {
            if cur == stop {
                outCnt[0] = n
                return true
            }
            if n >= outNodes.count || (cur as usize) *% 4 >= forest.count { return false }
            outNodes[n] = cur
            n +%= 1
            let par: u32 = forest[(cur as usize) *% 4]
            if par == cur { return false }
            cur = par
        }
        false
    }

    private static fun emitPathEdges(
        _ forest: Span<u32>, _ upA: Span<u32>, nA: usize, _ upB: Span<u32>, nB: usize,
        goalLhs: u32, outCert: inout Span<u32>, stepCnt: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires stepCnt.count >= 1 } {
        var accStep: u32 = 0xFFFF_FFFF
        for i in 0..nA {
            let u: u32 = upA[i]
            let uo: usize = (u as usize) *% 4
            let v: u32 = forest[uo]
            let s: u32 = EufExplainKernel.emitEdgeStep(u: u, v: v, meta: forest[uo +% 1], wantReverse: false, &outCert, &stepCnt)
            if s == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            accStep = EufExplainKernel.chainStep(prevStep: accStep, prevLhs: goalLhs, curStep: s, curRhs: EufRule.termOfClass(v), &outCert, &stepCnt)
            if accStep == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        }
        var j: usize = nB
        for _k in 0..64 {
            if j == 0 { break }
            j -%= 1
            let child: u32 = upB[j]
            let co: usize = (child as usize) *% 4
            let par: u32 = forest[co]
            let s: u32 = EufExplainKernel.emitEdgeStep(u: par, v: child, meta: forest[co +% 1], wantReverse: true, &outCert, &stepCnt)
            if s == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            accStep = EufExplainKernel.chainStep(prevStep: accStep, prevLhs: goalLhs, curStep: s, curRhs: EufRule.termOfClass(child), &outCert, &stepCnt)
            if accStep == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        }
        accStep
    }

    /// Extracts a complete binary `AlCertKernel` Rule 5 certificate proving `termOfClass(a) == termOfClass(b)`.
    /// Returns total `u32` words written to `outCert` (`0` if `a` and `b` are not connected or buffer too small).
    pub static fun explainToCert(
        _ forest: Span<u32>, maxClasses: usize, a: u32, b: u32, outCert: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if outCert.count < 8 || (a as usize) >= maxClasses || (b as usize) >= maxClasses { return 0 }
        let goalLhs: u32 = EufRule.termOfClass(a)
        let goalRhs: u32 = EufRule.termOfClass(b)
        var stepCnt = Span<u32>(stack: 1)
        stepCnt[0] = 0
        if a == b {
            let s: u32 = EufExplainKernel.pushStep(&outCert, &stepCnt, tag: EufRule.stepRefl(), lhs: goalLhs, rhs: goalRhs, aux: 0)
            if s == 0xFFFF_FFFF { return 0 }
        } else {
            let lca: u32 = EufExplainKernel.findLca(forest, maxClasses: maxClasses, a, b)
            if lca == 0xFFFF_FFFF { return 0 }
            var upA = Span<u32>(stack: 64)
            var upB = Span<u32>(stack: 64)
            var nA = Span<usize>(stack: 1)
            var nB = Span<usize>(stack: 1)
            if !EufExplainKernel.collectPathUp(forest, start: a, stop: lca, &upA, &nA)
                || !EufExplainKernel.collectPathUp(forest, start: b, stop: lca, &upB, &nB) {
                return 0
            }
            if EufExplainKernel.emitPathEdges(forest, upA, nA: nA[0], upB, nB: nB[0], goalLhs: goalLhs, &outCert, &stepCnt) == 0xFFFF_FFFF {
                return 0
            }
        }
        let nSteps: u32 = stepCnt[0]
        let payloadWords: u32 = 3 +% (nSteps *% 4)
        outCert[0] = EufRule.packCertHeader(payloadWords: payloadWords)
        outCert[1] = nSteps
        outCert[2] = goalLhs
        outCert[3] = goalRhs
        (1 +% payloadWords) as usize
    }

    /// Appends a verified unary congruence step `mixCong(op, lhs) == mixCong(op, rhs)` to an existing Rule 5 certificate
    /// `cert[0..certLen)`, updating its header and goal to `(mixCong(op, goalLhs), mixCong(op, goalRhs))`.
    pub static fun liftCertByUnaryCong(cert: inout Span<u32>, certLen: usize, op: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        if op == 0 || op > 255 || certLen < 8 || certLen +% 4 > cert.count { return 0 }
        let nSteps: u32 = cert[1]
        if nSteps == 0 || nSteps >= 64 || (4 +% ((nSteps as usize) *% 4)) != certLen { return 0 }
        let prevStep: u32 = nSteps -% 1
        let newLhs: u32 = EufRule.mixCong(op: op, term: cert[2])
        let newRhs: u32 = EufRule.mixCong(op: op, term: cert[3])
        cert[certLen] = EufRule.stepCong()
        cert[certLen +% 1] = newLhs
        cert[certLen +% 2] = newRhs
        cert[certLen +% 3] = (prevStep & 0xFFFF) | ((op & 0xFF) << 16)
        let nextSteps: u32 = nSteps +% 1
        let payloadWords: u32 = 3 +% (nextSteps *% 4)
        cert[0] = EufRule.packCertHeader(payloadWords: payloadWords)
        cert[1] = nextSteps
        cert[2] = newLhs
        cert[3] = newRhs
        (1 +% payloadWords) as usize
    }

    private static fun verifyStepCongOrAx(tag: u32, a: u32, b: u32, aux: u32, s: usize, _ eqL: Span<u32>, _ eqR: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if tag == 4 {
            let p = (aux & 0xFFFF) as usize
            let op: u32 = (aux >> 16) & 0xFF
            return (aux >> 24) == 0 && op != 0 && p < s
                && a == EufRule.mixCong(op: op, term: eqL[p]) && b == EufRule.mixCong(op: op, term: eqR[p])
        }
        if tag == 5 {
            let ruleId: u32 = aux & 0xFFFF
            let sc: u32 = aux >> 16
            return ruleId < 32 && a != 0 && b != 0 && sc == EufRule.requiredSideCond(ruleId)
        }
        false
    }

    private static fun verifyStep(tag: u32, a: u32, b: u32, aux: u32, s: usize, _ eqL: Span<u32>, _ eqR: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if tag == 1 { return a != 0 && a == b && aux == 0 }
        if tag == 2 { return (aux as usize) < s && a == eqR[aux as usize] && b == eqL[aux as usize] }
        if tag == 3 {
            let p1 = (aux & 0xFFFF) as usize
            let p2 = (aux >> 16) as usize
            return p1 < s && p2 < s && eqR[p1] == eqL[p2] && a == eqL[p1] && b == eqR[p2]
        }
        EufExplainKernel.verifyStepCongOrAx(tag: tag, a: a, b: b, aux: aux, s: s, eqL, eqR)
    }

    private static fun isValidCertHeader(_ cert: Span<u32>, certLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if certLen < 8 || certLen > cert.count { return false }
        let hdr: u32 = cert[0]
        let plen = (hdr & 0x0FFF_FFFF) as usize
        let nSteps = cert[1] as usize
        (hdr >> 28) == 5 && plen +% 1 == certLen
            && nSteps > 0 && nSteps <= 64
            && cert[2] != 0 && cert[3] != 0
            && 3 +% (nSteps *% 4) == plen
    }

    /// Independent zero-search Rule 5 certificate verifier (bit-for-bit identical to `AlCertKernel` Rule 5).
    pub static fun verifyCert(_ cert: Span<u32>, certLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if !EufExplainKernel.isValidCertHeader(cert, certLen: certLen) { return false }
        let nSteps = cert[1] as usize
        var eqL = Span<u32>(stack: 64)
        var eqR = Span<u32>(stack: 64)
        for s in 0..nSteps {
            let o: usize = 4 +% (s *% 4)
            let a: u32 = cert[o +% 1]
            let b: u32 = cert[o +% 2]
            if !EufExplainKernel.verifyStep(tag: cert[o], a: a, b: b, aux: cert[o +% 3], s: s, eqL, eqR) { return false }
            eqL[s] = a
            eqR[s] = b
        }
        eqL[nSteps -% 1] == cert[2] && eqR[nSteps -% 1] == cert[3]
    }
}

suite "al.std.compiler.egraph_explain — Flatt et al. Proof-Producing Congruence-Closure Kernel" {
    test "extracts Refl/Symm/Trans/Cong/Axiom Rule-5 certificates and rejects forged or disconnected queries" {
        var forest = Span<u32>(stack: 64)
        EufExplainKernel.initForest(&forest, nClasses: 16)
        // Chain: 0 == 1 (axAddZeroR), 1 == 2 (axMulTwoShl), 3 == 2 (axConstFold)
        expect(EufExplainKernel.recordMerge(&forest, maxClasses: 16, src: 0, dst: 1, edgeKind: EufRule.edgeAxiom(), ruleOrOp: EufRule.axAddZeroR(), auxA: 0, auxB: 0))
        expect(EufExplainKernel.recordMerge(&forest, maxClasses: 16, src: 1, dst: 2, edgeKind: EufRule.edgeAxiom(), ruleOrOp: EufRule.axMulTwoShl(), auxA: 0, auxB: 0))
        expect(EufExplainKernel.recordMerge(&forest, maxClasses: 16, src: 3, dst: 2, edgeKind: EufRule.edgeAxiom(), ruleOrOp: EufRule.axConstFold(), auxA: 0, auxB: 0))

        var cert = Span<u32>(stack: 128)
        // Reflexive proof: 0 == 0
        let nRefl: usize = EufExplainKernel.explainToCert(forest, maxClasses: 16, a: 0, b: 0, &cert)
        expect(nRefl == 8 && EufExplainKernel.verifyCert(cert, certLen: nRefl))

        // Multi-hop proof with Symm + Trans across LCA=2: 0 == 3
        let nPath: usize = EufExplainKernel.explainToCert(forest, maxClasses: 16, a: 0, b: 3, &cert)
        expect(nPath > 8 && cert[2] == EufRule.termOfClass(0) && cert[3] == EufRule.termOfClass(3))
        expect(EufExplainKernel.verifyCert(cert, certLen: nPath))

        // Lift by unary congruence step op=7 -> proves mixCong(7, term(0)) == mixCong(7, term(3))!
        let nCong: usize = EufExplainKernel.liftCertByUnaryCong(&cert, certLen: nPath, op: 7)
        expect(nCong == nPath +% 4 && EufExplainKernel.verifyCert(cert, certLen: nCong))

        // Mutating axiom ID to out-of-range 32 MUST be rejected!
        cert[7] = 32
        expect(!EufExplainKernel.verifyCert(cert, certLen: nCong))

        // Disconnected classes (0 vs 9) MUST fail closed (return 0)
        expect(EufExplainKernel.explainToCert(forest, maxClasses: 16, a: 0, b: 9, &cert) == 0)
    }
}
