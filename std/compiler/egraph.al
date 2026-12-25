/// `al` equality saturation e-graph (`std/compiler/egraph.al`) for AlIR algebraic optimization.
///
/// Represents canonical e-nodes in flat caller-owned arenas (`nodes: Span<u64>`, `uf: Span<u32>`)
/// with path-compressing union-find, algebraic rewrite rules (`x+0=x`, `x*1=x`, `x*0=0`, `x-x=0`,
/// `x^x=0`, `x*2=x<<1`, constant folding), and cost-based extraction.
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

/// E-node opcode constants for `al` equality saturation.
pub struct EOp: Sendable {
    /// Constant integer leaf e-node (`0`).
    pub static fun constVal() -> u32 { 0 }
    /// Symbolic variable leaf e-node (`1`).
    pub static fun symVar() -> u32 { 1 }
    /// Wrapping addition e-node (`2`).
    pub static fun add() -> u32 { 2 }
    /// Wrapping subtraction e-node (`3`).
    pub static fun sub() -> u32 { 3 }
    /// Wrapping multiplication e-node (`4`).
    pub static fun mul() -> u32 { 4 }
    /// Logical shift-left e-node (`5`).
    pub static fun shl() -> u32 { 5 }
    /// Bitwise XOR e-node (`6`).
    pub static fun bitXor() -> u32 { 6 }
}

/// `al` equality saturation engine (`EGraph`).
///
/// Layout per node `i` (4 `u64` words at `nodes[i*4 .. i*4+4]`):
/// - word 0: `op` (`EOp.*`)
/// - word 1: `lhs` e-class id (or symbol id / constant value for leaf nodes)
/// - word 2: `rhs` e-class id (`0` for leaves)
/// - word 3: `eclass` owning class id
/// `uf[c]` holds union-find parent for class `c`; `meta[0]` = node count, `meta[1]` = class count.
pub struct EGraph: Sendable {
    /// Finds the canonical representative e-class of `c` with path halving.
    pub static fun find(_ c: u32, uf: inout Span<u32>) -> u32 {
        var cur: u32 = c
        for _step in 0..64 {
            let idx = cur as usize
            if idx >= uf.count {
                return cur
            }
            let par: u32 = uf[idx]
            if par == cur {
                return cur
            }
            let pIdx = par as usize
            if pIdx < uf.count {
                uf[idx] = uf[pIdx]
            }
            cur = par
        }
        cur
    }

    /// Merges two e-classes `a` and `b`, returning the canonical root.
    pub static fun merge(_ a: u32, _ b: u32, uf: inout Span<u32>) -> u32 {
        let ra: u32 = EGraph.find(a, &uf)
        let rb: u32 = EGraph.find(b, &uf)
        if ra == rb {
            return ra
        }
        let lo: u32 = ra < rb ? ra : rb
        let hi: u32 = ra < rb ? rb : ra
        if (hi as usize) < uf.count {
            uf[hi as usize] = lo
        }
        lo
    }

    /// Adds (or hash-conses) an e-node `(op, lhs, rhs)` and returns its e-class id (`0xFFFF_FFFF` if full).
    pub static fun addNode(
        op: u32,
        lhs: u64,
        rhs: u64,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let isLeaf: bool = op == EOp.constVal() || op == EOp.symVar()
        let cL: u64 = isLeaf ? lhs : (EGraph.find(lhs as u32, &uf) as u64)
        let cR: u64 = isLeaf ? rhs : (EGraph.find(rhs as u32, &uf) as u64)
        let nCnt = meta[0] as usize
        for i in 0..nCnt {
            let o: usize = i *% 4
            if nodes[o] == (op as u64) && nodes[o +% 1] == cL && nodes[o +% 2] == cR {
                return EGraph.find(nodes[o +% 3] as u32, &uf)
            }
        }
        let cId: u32 = meta[1]
        if nCnt *% 4 +% 4 > nodes.count || (cId as usize) >= uf.count {
            return 0xFFFF_FFFF
        }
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

    private static fun constOfClass(_ c: u32, _ nodes: Span<u64>, nCnt: usize, uf: inout Span<u32>, found: inout Span<u8>) -> u64 {
        let rc: u32 = EGraph.find(c, &uf)
        for i in 0..nCnt {
            let o: usize = i *% 4
            if nodes[o] == (EOp.constVal() as u64) && EGraph.find(nodes[o +% 3] as u32, &uf) == rc {
                found[0] = 1
                return nodes[o +% 1]
            }
        }
        found[0] = 0
        0
    }

    private static fun foldConstBinary(op: u32, a: u64, b: u64) -> u64 {
        if op == EOp.add() {
            return a +% b
        }
        if op == EOp.sub() {
            return a -% b
        }
        if op == EOp.mul() {
            return a *% b
        }
        if op == EOp.shl() {
            return a << (b & 63)
        }
        a ^ b
    }

    private static fun tryMergeZero(
        cls: u32,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let zc: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 0, rhs: 0, &nodes, &uf, &meta)
        if zc != 0xFFFF_FFFF && EGraph.find(zc, &uf) != cls {
            let _m: u32 = EGraph.merge(cls, zc, &uf)
            return true
        }
        false
    }

    private static fun applyMulRules(
        cls: u32,
        l: u32,
        cb: u64,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        if cb == 1 && cls != l {
            let _m: u32 = EGraph.merge(cls, l, &uf)
            return true
        }
        if cb == 0 {
            return EGraph.tryMergeZero(cls: cls, &nodes, &uf, &meta)
        }
        if cb == 2 {
            let one: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 1, rhs: 0, &nodes, &uf, &meta)
            if one != 0xFFFF_FFFF {
                let sh: u32 = EGraph.addNode(op: EOp.shl(), lhs: l as u64, rhs: one as u64, &nodes, &uf, &meta)
                if sh != 0xFFFF_FFFF && EGraph.find(sh, &uf) != cls {
                    let _m: u32 = EGraph.merge(cls, sh, &uf)
                    return true
                }
            }
        }
        false
    }

    private static fun tryFoldConst(
        op: u32,
        cls: u32,
        ca: u64,
        cb: u64,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let fc: u32 = EGraph.addNode(
            op: EOp.constVal(), lhs: EGraph.foldConstBinary(op: op, a: ca, b: cb), rhs: 0, &nodes, &uf, &meta
        )
        if fc != 0xFFFF_FFFF && EGraph.find(fc, &uf) != cls {
            let _m: u32 = EGraph.merge(cls, fc, &uf)
            return true
        }
        false
    }

    private static fun applyAddZero(cls: u32, keep: u32, isZero: bool, uf: inout Span<u32>) -> bool {
        if isZero && cls != keep {
            let _m: u32 = EGraph.merge(cls, keep, &uf)
            return true
        }
        false
    }

    private static fun applyAlgebraic(
        op: u32,
        cls: u32,
        l: u32,
        r: u32,
        hasCa: bool,
        ca: u64,
        hasCb: bool,
        cb: u64,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        if op == EOp.add() {
            return EGraph.applyAddZero(cls: cls, keep: l, isZero: hasCb && cb == 0, &uf)
                || EGraph.applyAddZero(cls: cls, keep: r, isZero: hasCa && ca == 0, &uf)
        }
        if op == EOp.mul() {
            if hasCb && EGraph.applyMulRules(cls: cls, l: l, cb: cb, &nodes, &uf, &meta) {
                return true
            }
            return hasCa && EGraph.applyMulRules(cls: cls, l: r, cb: ca, &nodes, &uf, &meta)
        }
        if (op == EOp.sub() || op == EOp.bitXor()) && l == r {
            return EGraph.tryMergeZero(cls: cls, &nodes, &uf, &meta)
        }
        false
    }

    /// Rebuilds congruence closure across all binary e-nodes: if `find(l1) == find(l2)` and
    /// `find(r1) == find(r2)` for the same `op`, merges their enclosing e-classes.
    private static fun rebuildCongruence(
        _ nodes: Span<u64>,
        nCnt: usize,
        uf: inout Span<u32>
    ) -> bool {
        var changed = false
        for i in 0..nCnt {
            let oi: usize = i *% 4
            let opI = nodes[oi] as u32
            if opI == EOp.constVal() || opI == EOp.symVar() {
                continue
            }
            let lI: u32 = EGraph.find(nodes[oi +% 1] as u32, &uf)
            let rI: u32 = EGraph.find(nodes[oi +% 2] as u32, &uf)
            let cI: u32 = EGraph.find(nodes[oi +% 3] as u32, &uf)
            for j in (i +% 1)..nCnt {
                let oj: usize = j *% 4
                if (nodes[oj] as u32) != opI {
                    continue
                }
                let lJ: u32 = EGraph.find(nodes[oj +% 1] as u32, &uf)
                let rJ: u32 = EGraph.find(nodes[oj +% 2] as u32, &uf)
                let cJ: u32 = EGraph.find(nodes[oj +% 3] as u32, &uf)
                if lI == lJ && rI == rJ && cI != cJ {
                    let _m: u32 = EGraph.merge(cI, cJ, &uf)
                    changed = true
                }
            }
        }
        changed
    }

    private static fun applyNodeRules(
        idx: usize,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>,
        flagA: inout Span<u8>,
        flagB: inout Span<u8>
    ) -> bool {
        let o: usize = idx *% 4
        let op = nodes[o] as u32
        if op == EOp.constVal() || op == EOp.symVar() {
            return false
        }
        let l: u32 = EGraph.find(nodes[o +% 1] as u32, &uf)
        let r: u32 = EGraph.find(nodes[o +% 2] as u32, &uf)
        let cls: u32 = EGraph.find(nodes[o +% 3] as u32, &uf)
        let nCnt = meta[0] as usize
        let ca: u64 = EGraph.constOfClass(l, nodes, nCnt: nCnt, &uf, &flagA)
        let cb: u64 = EGraph.constOfClass(r, nodes, nCnt: nCnt, &uf, &flagB)
        if flagA[0] != 0 && flagB[0] != 0 && EGraph.tryFoldConst(op: op, cls: cls, ca: ca, cb: cb, &nodes, &uf, &meta) {
            return true
        }
        EGraph.applyAlgebraic(
            op: op, cls: cls, l: l, r: r, hasCa: flagA[0] != 0, ca: ca, hasCb: flagB[0] != 0, cb: cb,
            &nodes, &uf, &meta
        )
    }

    /// Runs equality saturation with congruence-closure rebuilding up to `maxIters` iterations.
    pub static fun saturate(
        maxIters: usize,
        nodes: inout Span<u64>,
        uf: inout Span<u32>,
        meta: inout Span<u32>
    ) -> usize {
        var flagA: Span<u8> = [0]
        var flagB: Span<u8> = [0]
        var iters: usize = 0
        for _it in 0..maxIters {
            let nCnt = meta[0] as usize
            var changed: bool = EGraph.rebuildCongruence(nodes, nCnt: nCnt, &uf)
            for i in 0..nCnt {
                if EGraph.applyNodeRules(idx: i, &nodes, &uf, &meta, &flagA, &flagB) {
                    changed = true
                }
            }
            if EGraph.rebuildCongruence(nodes, nCnt: meta[0] as usize, &uf) {
                changed = true
            }
            iters = iters +% 1
            if !changed {
                break
            }
        }
        iters
    }

    /// Returns the minimum single-node instruction cost in e-class `c` (const=1, var=1, add/sub/shl/xor=2, mul=6).
    pub static fun bestNodeCost(_ c: u32, _ nodes: Span<u64>, nCnt: usize, uf: inout Span<u32>) -> u32 {
        let rc: u32 = EGraph.find(c, &uf)
        var best: u32 = 0xFFFF_FFFF
        for i in 0..nCnt {
            let o: usize = i *% 4
            if EGraph.find(nodes[o +% 3] as u32, &uf) == rc {
                let op = nodes[o] as u32
                let cost: u32 = (op == EOp.constVal() || op == EOp.symVar()) ? 1 : (op == EOp.mul() ? 6 : 2)
                if cost < best {
                    best = cost
                }
            }
        }
        best
    }
}

suite "std.compiler.egraph — al Equality Saturation Optimizer" {
    test "rewrites (x * 2) + (y ^ y) to lower-cost shl and folds constants via equality saturation" {
        var nodes = Span<u64>(stack: 256)
        var uf = Span<u32>(stack: 64)
        var meta: Span<u32> = [0, 0]
        let x: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 0, rhs: 0, &nodes, &uf, &meta)
        let y: u32 = EGraph.addNode(op: EOp.symVar(), lhs: 1, rhs: 0, &nodes, &uf, &meta)
        let c2: u32 = EGraph.addNode(op: EOp.constVal(), lhs: 2, rhs: 0, &nodes, &uf, &meta)
        let xMul2: u32 = EGraph.addNode(op: EOp.mul(), lhs: x as u64, rhs: c2 as u64, &nodes, &uf, &meta)
        let yXorY: u32 = EGraph.addNode(op: EOp.bitXor(), lhs: y as u64, rhs: y as u64, &nodes, &uf, &meta)
        let root: u32 = EGraph.addNode(op: EOp.add(), lhs: xMul2 as u64, rhs: yXorY as u64, &nodes, &uf, &meta)
        let _iters: usize = EGraph.saturate(maxIters: 8, &nodes, &uf, &meta)
        let nCnt = meta[0] as usize
        let rootCost: u32 = EGraph.bestNodeCost(root, nodes, nCnt: nCnt, &uf)
        let mulCost: u32 = EGraph.bestNodeCost(xMul2, nodes, nCnt: nCnt, &uf)
        let xorCost: u32 = EGraph.bestNodeCost(yXorY, nodes, nCnt: nCnt, &uf)
        // x*2 merges with x<<1 (cost 2), y^y merges with 0 (cost 1), root merges with x*2 == x<<1 (cost 2).
        expect(rootCost == 2)
        expect(mulCost == 2)
        expect(xorCost == 1)
        expect(EGraph.find(root, &uf) == EGraph.find(xMul2, &uf))
    }
}
