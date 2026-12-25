/// `al` proof-producing equality saturation e-graph (`std/compiler/egraph.al`) for AlIR algebraic optimization.
///
/// Represents canonical e-nodes in flat caller-owned arenas (`nodes: Span<u64>`, `uf: Span<u32>`)
/// with path-compressing union-find, algebraic rewrite rules (`x+0=x`, `x*1=x`, `x*0=0`, `x-x=0`,
/// `x^x=0`, `x*2=x<<1`, constant folding), cost-based extraction, and Flatt et al. (FMCAD 2022)
/// proof-producing congruence-closure explanations (`saturateWithProof` + `explain`) emitting
/// `AlCertKernel` Rule 5 (`ruleEufAxiom`) binary certificates.
///
/// ```al
/// var nodes = Span<u64>(stack: 128)
/// var uf = Span<u32>(stack: 32)
/// var meta: Span<u32> = [0, 0]
/// let x: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 0, rhs: 0, &nodes, &uf, &meta)
/// let c2: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 2, rhs: 0, &nodes, &uf, &meta)
/// let m: u32 = EGraph.addNode(op: EOp.mul(), lhs: x as u64, rhs: c2 as u64, &nodes, &uf, &meta)
/// let _n: usize = EGraph.saturate(maxIters: 4, &nodes, &uf, &meta)
/// EGraph.bestNodeCost(m, nodes, nCnt: meta[0] as usize, &uf) == 2
/// ```
proven mod al.std.compiler.egraph

use al.std.compiler.egraph_explain

/// E-node opcode constants for `al` equality saturation.
pub struct EOp: Sendable {
    pub static fun constVal() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun symVar() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun add() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun sub() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun mul() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun shl() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun bitXor() -> u32 spec { effects no_alloc, no_recursion } { 6 }
}

/// `al` proof-producing equality saturation engine (`EGraph`).
///
/// Layout per node `i` (4 `u64` words at `nodes[i*4 .. i*4+4]`):
/// - word 0: `op` (`EOp.*`), word 1: `lhs`, word 2: `rhs`, word 3: owning `eclass` id.
/// `uf[c]` holds union-find parent; `meta[0]` = node count, `meta[1]` = class count.
pub struct EGraph: Sendable {
    /// Finds the canonical representative e-class of `c` with path halving.
    pub static fun find(_ c: u32, uf: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = c
        for _step in 0..64 {
            let idx = cur as usize
            if idx >= uf.count { return cur }
            let par: u32 = uf[idx]
            if par == cur { return cur }
            let pIdx = par as usize
            if pIdx < uf.count { uf[idx] = uf[pIdx] }
            cur = par
        }
        cur
    }

    /// Merges two e-classes `a` and `b`, returning the canonical root.
    pub static fun merge(_ a: u32, _ b: u32, uf: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        let ra: u32 = EGraph.find(a, &uf)
        let rb: u32 = EGraph.find(b, &uf)
        if ra == rb { return ra }
        let lo: u32 = ra < rb ? ra : rb
        let hi: u32 = ra < rb ? rb : ra
        if (hi as usize) < uf.count { uf[hi as usize] = lo }
        lo
    }

    private static fun mergeLogged(
        _ a: u32, _ b: u32, edgeKind: u32, ruleId: u32, auxA: u32, auxB: u32,
        uf: inout Span<u32>, forest: inout Span<u32>, maxClasses: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let ra: u32 = EGraph.find(a, &uf)
        let rb: u32 = EGraph.find(b, &uf)
        if ra == rb { return false }
        let _m: u32 = EGraph.merge(ra, rb, &uf)
        if forest.count >= 4 {
            let _ok: bool = EufExplainKernel.recordMerge(
                &forest, maxClasses: maxClasses, src: a, dst: b, edgeKind: edgeKind, ruleOrOp: ruleId, auxA: auxA, auxB: auxB
            )
        }
        true
    }

    /// Adds (or hash-conses) an e-node `(op, lhs, rhs)` and returns its e-class id (`0xFFFF_FFFF` if full).
    pub static fun addNode(
        op: u32, lhs: u64, rhs: u64,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        let isLeaf: bool = op == EOp.constVal() || op == EOp.symVar()
        let cL: u64 = isLeaf ? lhs : (EGraph.find(lhs as u32, &uf) as u64)
        let cR: u64 = isLeaf ? rhs : (EGraph.find(rhs as u32, &uf) as u64)
        let nCnt = meta[0] as usize
        for i in 0..nCnt {
            let o: usize = i *% 4
            if o +% 3 < nodes.count && nodes[o] == (op as u64) && nodes[o +% 1] == cL && nodes[o +% 2] == cR {
                return EGraph.find(nodes[o +% 3] as u32, &uf)
            }
        }
        let cId: u32 = meta[1]
        if nCnt *% 4 +% 4 > nodes.count || (cId as usize) >= uf.count { return 0xFFFF_FFFF }
        let o: usize = nCnt *% 4
        nodes[o] = op as u64
        nodes[o +% 1] = cL
        nodes[o +% 2] = cR
        nodes[o +% 3] = cId as u64
        uf[cId as usize] = cId
        meta[0] = (nCnt +% 1) as u32
        meta[1] = cId +% 1
        cId
    }

    /// Adds an e-node and initializes its spanning proof-forest root in `forest`.
    pub static fun addNodeTracked(
        op: u32, lhs: u64, rhs: u64,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        let prevClasses: u32 = meta[1]
        let id: u32 = EGraph.addNode(op: op, lhs: lhs, rhs: rhs, &nodes, &uf, &meta)
        if id != 0xFFFF_FFFF && meta[1] > prevClasses {
            EufExplainKernel.initClass(&forest, id)
        }
        id
    }

    private static fun constOfClass(_ c: u32, _ nodes: Span<u64>, nCnt: usize, uf: inout Span<u32>, found: inout Span<u8>) -> u64
    spec { effects no_alloc, no_recursion; requires found.count >= 1 } {
        let rc: u32 = EGraph.find(c, &uf)
        for i in 0..nCnt {
            let o: usize = i *% 4
            if o +% 3 < nodes.count && nodes[o] == (EOp.constVal() as u64) && EGraph.find(nodes[o +% 3] as u32, &uf) == rc {
                found[0] = 1
                return nodes[o +% 1]
            }
        }
        found[0] = 0
        0
    }

    private static fun foldConstBinary(op: u32, a: u64, b: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        if op == EOp.add() { return a +% b }
        if op == EOp.sub() { return a -% b }
        if op == EOp.mul() { return a *% b }
        if op == EOp.shl() { return a << (b & 63) }
        a ^ b
    }

    private static fun tryMergeZero(
        cls: u32, ruleId: u32,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        let zc: u32 = EGraph.addNodeTracked(op: EOp.constVal(), lhs: 0, rhs: 0, &nodes, &uf, &meta, &forest)
        if zc == 0xFFFF_FFFF { return false }
        EGraph.mergeLogged(cls, zc, edgeKind: EufRule.edgeAxiom(), ruleId: ruleId, auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
    }

    private static fun applyMulRules(
        cls: u32, l: u32, cb: u64, isRightConst: bool,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        if cb == 1 {
            let rid: u32 = isRightConst ? EufRule.axMulOneR() : EufRule.axMulOneL()
            return EGraph.mergeLogged(cls, l, edgeKind: EufRule.edgeAxiom(), ruleId: rid, auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
        }
        if cb == 0 {
            let rid: u32 = isRightConst ? EufRule.axMulZeroR() : EufRule.axMulZeroL()
            return EGraph.tryMergeZero(cls: cls, ruleId: rid, &nodes, &uf, &meta, &forest)
        }
        if cb == 2 {
            let one: u32 = EGraph.addNodeTracked(op: EOp.constVal(), lhs: 1, rhs: 0, &nodes, &uf, &meta, &forest)
            if one == 0xFFFF_FFFF { return false }
            let sh: u32 = EGraph.addNodeTracked(op: EOp.shl(), lhs: l as u64, rhs: one as u64, &nodes, &uf, &meta, &forest)
            if sh == 0xFFFF_FFFF { return false }
            return EGraph.mergeLogged(cls, sh, edgeKind: EufRule.edgeAxiom(), ruleId: EufRule.axMulTwoShl(), auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
        }
        false
    }

    private static fun tryFoldConst(
        op: u32, cls: u32, ca: u64, cb: u64,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        let fc: u32 = EGraph.addNodeTracked(
            op: EOp.constVal(), lhs: EGraph.foldConstBinary(op: op, a: ca, b: cb), rhs: 0, &nodes, &uf, &meta, &forest
        )
        if fc == 0xFFFF_FFFF { return false }
        EGraph.mergeLogged(cls, fc, edgeKind: EufRule.edgeAxiom(), ruleId: EufRule.axConstFold(), auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
    }

    private static fun applyAddZeroRules(
        cls: u32, l: u32, r: u32, hasCa: bool, ca: u64, hasCb: bool, cb: u64,
        uf: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if hasCb && cb == 0 {
            return EGraph.mergeLogged(cls, l, edgeKind: EufRule.edgeAxiom(), ruleId: EufRule.axAddZeroR(), auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
        }
        if hasCa && ca == 0 {
            return EGraph.mergeLogged(cls, r, edgeKind: EufRule.edgeAxiom(), ruleId: EufRule.axAddZeroL(), auxA: 0, auxB: 0, &uf, &forest, maxClasses: uf.count)
        }
        false
    }

    private static fun applyAlgebraic(
        op: u32, cls: u32, l: u32, r: u32, hasCa: bool, ca: u64, hasCb: bool, cb: u64,
        nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        if op == EOp.add() {
            return EGraph.applyAddZeroRules(cls: cls, l: l, r: r, hasCa: hasCa, ca: ca, hasCb: hasCb, cb: cb, &uf, &forest)
        }
        if op == EOp.mul() {
            if hasCb && EGraph.applyMulRules(cls: cls, l: l, cb: cb, isRightConst: true, &nodes, &uf, &meta, &forest) { return true }
            return hasCa && EGraph.applyMulRules(cls: cls, l: r, cb: ca, isRightConst: false, &nodes, &uf, &meta, &forest)
        }
        if (op == EOp.sub() || op == EOp.bitXor()) && l == r {
            let rid: u32 = op == EOp.sub() ? EufRule.axSubSelfZero() : EufRule.axXorSelfZero()
            return EGraph.tryMergeZero(cls: cls, ruleId: rid, &nodes, &uf, &meta, &forest)
        }
        false
    }

    private static fun rebuildCongPair(
        _ nodes: Span<u64>, oi: usize, oj: usize, opI: u32, lI: u32, rI: u32, cI: u32,
        uf: inout Span<u32>, forest: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if oj +% 3 >= nodes.count || (nodes[oj] as u32) != opI { return false }
        let lJ: u32 = EGraph.find(nodes[oj +% 1] as u32, &uf)
        let rJ: u32 = EGraph.find(nodes[oj +% 2] as u32, &uf)
        let cJ: u32 = EGraph.find(nodes[oj +% 3] as u32, &uf)
        if lI != lJ || rI != rJ || cI == cJ { return false }
        EGraph.mergeLogged(
            nodes[oi +% 3] as u32, nodes[oj +% 3] as u32,
            edgeKind: EufRule.edgeBinaryCong(), ruleId: EufRule.axBinaryCong(),
            auxA: nodes[oi +% 1] as u32, auxB: nodes[oj +% 1] as u32, &uf, &forest, maxClasses: uf.count
        )
    }

    private static fun rebuildCongruence(_ nodes: Span<u64>, nCnt: usize, uf: inout Span<u32>, forest: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        var changed = false
        for i in 0..nCnt {
            let oi: usize = i *% 4
            if oi +% 3 >= nodes.count { break }
            let opI = nodes[oi] as u32
            if opI == EOp.constVal() || opI == EOp.symVar() { continue }
            let lI: u32 = EGraph.find(nodes[oi +% 1] as u32, &uf)
            let rI: u32 = EGraph.find(nodes[oi +% 2] as u32, &uf)
            let cI: u32 = EGraph.find(nodes[oi +% 3] as u32, &uf)
            for j in (i +% 1)..nCnt {
                if EGraph.rebuildCongPair(nodes, oi: oi, oj: j *% 4, opI: opI, lI: lI, rI: rI, cI: cI, &uf, &forest) {
                    changed = true
                }
            }
        }
        changed
    }

    private static fun applyNodeRules(
        idx: usize, nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>,
        forest: inout Span<u32>, flagA: inout Span<u8>, flagB: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 && flagA.count >= 1 && flagB.count >= 1 } {
        let o: usize = idx *% 4
        if o +% 3 >= nodes.count { return false }
        let op = nodes[o] as u32
        if op == EOp.constVal() || op == EOp.symVar() { return false }
        let origCls = nodes[o +% 3] as u32
        let l: u32 = EGraph.find(nodes[o +% 1] as u32, &uf)
        let r: u32 = EGraph.find(nodes[o +% 2] as u32, &uf)
        let nCnt = meta[0] as usize
        let ca: u64 = EGraph.constOfClass(l, nodes, nCnt: nCnt, &uf, &flagA)
        let cb: u64 = EGraph.constOfClass(r, nodes, nCnt: nCnt, &uf, &flagB)
        if flagA[0] != 0 && flagB[0] != 0
            && EGraph.tryFoldConst(op: op, cls: origCls, ca: ca, cb: cb, &nodes, &uf, &meta, &forest) {
            return true
        }
        EGraph.applyAlgebraic(
            op: op, cls: origCls, l: l, r: r, hasCa: flagA[0] != 0, ca: ca, hasCb: flagB[0] != 0, cb: cb,
            &nodes, &uf, &meta, &forest
        )
    }

    /// Runs equality saturation recording every rewrite & congruence merge in `forest` for `explain(...)`.
    pub static fun saturateWithProof(
        maxIters: usize, nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>, forest: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        var flagA = Span<u8>(stack: 1)
        var flagB = Span<u8>(stack: 1)
        flagA[0] = 0
        flagB[0] = 0
        var iters: usize = 0
        for _it in 0..maxIters {
            let nCnt = meta[0] as usize
            var changed: bool = EGraph.rebuildCongruence(nodes, nCnt: nCnt, &uf, &forest)
            for i in 0..nCnt {
                if EGraph.applyNodeRules(idx: i, &nodes, &uf, &meta, &forest, &flagA, &flagB) { changed = true }
            }
            if EGraph.rebuildCongruence(nodes, nCnt: meta[0] as usize, &uf, &forest) { changed = true }
            iters +%= 1
            if !changed { break }
        }
        iters
    }

    /// Runs equality saturation with congruence-closure rebuilding up to `maxIters` iterations.
    pub static fun saturate(
        maxIters: usize, nodes: inout Span<u64>, uf: inout Span<u32>, meta: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        var noForest = Span<u32>(stack: 1)
        noForest[0] = 0
        EGraph.saturateWithProof(maxIters: maxIters, &nodes, &uf, &meta, &noForest)
    }

    /// Extracts an `AlCertKernel` Rule 5 (`ruleEufAxiom = 5`) binary proof certificate showing `a == b`.
    pub static fun explain(
        _ a: u32, _ b: u32, _ forest: Span<u32>, maxClasses: usize, outCert: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        EufExplainKernel.explainToCert(forest, maxClasses: maxClasses, a: a, b: b, &outCert)
    }

    /// Returns the minimum single-node instruction cost in e-class `c` (const=1, var=1, add/sub/shl/xor=2, mul=6).
    pub static fun bestNodeCost(_ c: u32, _ nodes: Span<u64>, nCnt: usize, uf: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        let rc: u32 = EGraph.find(c, &uf)
        var best: u32 = 0xFFFF_FFFF
        for i in 0..nCnt {
            let o: usize = i *% 4
            if o +% 3 < nodes.count && EGraph.find(nodes[o +% 3] as u32, &uf) == rc {
                let op = nodes[o] as u32
                let cost: u32 = (op == EOp.constVal() || op == EOp.symVar()) ? 1 : (op == EOp.mul() ? 6 : 2)
                if cost < best { best = cost }
            }
        }
        best
    }
}

suite "std.compiler.egraph — al Proof-Producing Equality Saturation Optimizer" {
    test "rewrites (x * 2) + (y ^ y) to lower-cost shl and emits verified Rule-5 AlCert explanation" {
        var nodes = Span<u64>(stack: 256)
        var uf = Span<u32>(stack: 64)
        var forest = Span<u32>(stack: 256)
        var meta = Span<u32>(stack: 2)
        meta[0] = 0
        meta[1] = 0
        EufExplainKernel.initForest(&forest, nClasses: 64)

        let x: u32 = EGraph.addNodeTracked(op: EOp.symVar(), lhs: 0, rhs: 0, &nodes, &uf, &meta, &forest)
        let y: u32 = EGraph.addNodeTracked(op: EOp.symVar(), lhs: 1, rhs: 0, &nodes, &uf, &meta, &forest)
        let c2: u32 = EGraph.addNodeTracked(op: EOp.constVal(), lhs: 2, rhs: 0, &nodes, &uf, &meta, &forest)
        let xMul2: u32 = EGraph.addNodeTracked(op: EOp.mul(), lhs: x as u64, rhs: c2 as u64, &nodes, &uf, &meta, &forest)
        let yXorY: u32 = EGraph.addNodeTracked(op: EOp.bitXor(), lhs: y as u64, rhs: y as u64, &nodes, &uf, &meta, &forest)
        let root: u32 = EGraph.addNodeTracked(op: EOp.add(), lhs: xMul2 as u64, rhs: yXorY as u64, &nodes, &uf, &meta, &forest)
        let _iters: usize = EGraph.saturateWithProof(maxIters: 8, &nodes, &uf, &meta, &forest)
        let nCnt = meta[0] as usize
        expect(EGraph.bestNodeCost(root, nodes, nCnt: nCnt, &uf) == 2)
        expect(EGraph.bestNodeCost(xMul2, nodes, nCnt: nCnt, &uf) == 2)
        expect(EGraph.bestNodeCost(yXorY, nodes, nCnt: nCnt, &uf) == 1)
        expect(EGraph.find(root, &uf) == EGraph.find(xMul2, &uf))

        // Extract and independently verify AlCertKernel Rule 5 explanation proving root == xMul2!
        var cert = Span<u32>(stack: 128)
        let cLen: usize = EGraph.explain(root, xMul2, forest, maxClasses: 64, &cert)
        expect(cLen >= 8 && (cert[0] >> 28) == EufRule.certRuleEuf())
        expect(cert[2] == EufRule.termOfClass(root) && cert[3] == EufRule.termOfClass(xMul2))
        expect(EufExplainKernel.verifyCert(cert, certLen: cLen))

        // Disconnected explanation (root == y) MUST fail closed (0 words)!
        expect(EGraph.explain(root, y, forest, maxClasses: 64, &cert) == 0)
    }

    test "proves congruence closure (f(a) == f(b) when a == b via x+0) with verified Rule-5 certificate" {
        var nodes = Span<u64>(stack: 256)
        var uf = Span<u32>(stack: 64)
        var forest = Span<u32>(stack: 256)
        var meta = Span<u32>(stack: 2)
        meta[0] = 0
        meta[1] = 0
        EufExplainKernel.initForest(&forest, nClasses: 64)

        let x: u32 = EGraph.addNodeTracked(op: EOp.symVar(), lhs: 0, rhs: 0, &nodes, &uf, &meta, &forest)
        let c0: u32 = EGraph.addNodeTracked(op: EOp.constVal(), lhs: 0, rhs: 0, &nodes, &uf, &meta, &forest)
        let c5: u32 = EGraph.addNodeTracked(op: EOp.constVal(), lhs: 5, rhs: 0, &nodes, &uf, &meta, &forest)
        let xPlus0: u32 = EGraph.addNodeTracked(op: EOp.add(), lhs: x as u64, rhs: c0 as u64, &nodes, &uf, &meta, &forest)
        let lhsMul: u32 = EGraph.addNodeTracked(op: EOp.mul(), lhs: xPlus0 as u64, rhs: c5 as u64, &nodes, &uf, &meta, &forest)
        let rhsMul: u32 = EGraph.addNodeTracked(op: EOp.mul(), lhs: x as u64, rhs: c5 as u64, &nodes, &uf, &meta, &forest)
        let _iters: usize = EGraph.saturateWithProof(maxIters: 8, &nodes, &uf, &meta, &forest)
        expect(EGraph.find(lhsMul, &uf) == EGraph.find(rhsMul, &uf))

        var cert = Span<u32>(stack: 128)
        let cLen: usize = EGraph.explain(lhsMul, rhsMul, forest, maxClasses: 64, &cert)
        expect(cLen >= 8 && EufExplainKernel.verifyCert(cert, certLen: cLen))
    }
}
