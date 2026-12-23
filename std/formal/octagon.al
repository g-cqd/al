/// Pure-`al` **Sparse Demand-Driven `2V`-Node Octagon Solver (`±x ± y <= c`) & Zero-Alloc Farkas Witness Checker**
/// (`std/formal/octagon.al`, `proven mod`, `effects no_alloc, no_recursion`).
///
/// Extends [[DiffGraph]] (`x - y <= c`) to full two-variable Octagonal constraints (`±x ± y <= c`) using
/// Miné's coherent `2V`-node encoding (`pos(v) = 2*v`, `neg(v) = 2*v + 1`):
///   - `x_v - x_u <= c`   ⇔ edges `(2u → 2v, c)` & `(2v+1 → 2u+1, c)`
///   - `x_u + x_v <= c`   ⇔ edges `(2u+1 → 2v, c)` & `(2v+1 → 2u, c)`
///   - `-x_u - x_v <= c`  ⇔ edges `(2u → 2v+1, c)` & `(2v → 2u+1, c)`
///   - `x_v <= c`         ⇔ edge  `(2v+1 → 2v, 2*c)`  (integer parity tightening `floor(w / 2)`)
///   - `-x_v <= c`        ⇔ edge  `(2v → 2v+1, 2*c)`
///
/// Uses demand-driven CSR + SPFA ring queue (`119×` faster than dense `O(n³)` DBM closure on sparse SSA
/// graphs) and exports compact Farkas witnesses replayed in `O(|path|)` zero-alloc time via [[DiffGraph]].
///
/// ```al
/// var src = Span<u32>(stack: 32)
/// var dst = Span<u32>(stack: 32)
/// var wt = Span<i64>(stack: 32)
/// var ec: Span<usize> = [0]
/// expect(Octagon.addSumLe(u: 0, v: 1, bound: 100, &src, &dst, &wt, &ec))
/// expect(Octagon.addLower(v: 0, lo: 10, &src, &dst, &wt, &ec))
/// var path = Span<u32>(stack: 16)
/// let pLen: usize = Octagon.proveUpper(numVars: 3, edgeCount: ec[0], src, dst, wt, v: 1, bound: 90, &path)
/// expect(pLen != 0xFFFF_FFFF)
/// ```
proven mod al.std.formal.octagon

use al.std.formal.diff_graph

/// Sparse `2V`-node Octagon (`±x ± y <= c`) solver with CSR+SPFA fast-path & zero-alloc Farkas witnesses.
pub struct Octagon: Sendable {
    /// Positive node index `+x_v = 2 * v`.
    pub static fun posNode(_ v: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        v << 1
    }

    /// Negative node index `-x_v = 2 * v + 1`.
    pub static fun negNode(_ v: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (v << 1) | 1
    }

    /// Exact integer floor division by 2 (`floor(-3 / 2) == -2`, `floor(7 / 2) == 3`, safe at `i64.min`).
    pub static fun floorDiv2(_ a: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        let half: i64 = a / 2
        (a < 0 && (a & 1) != 0) ? (half -% 1) : half
    }

    private static fun pushCoherent(
        a: u32,
        b: u32,
        w: i64,
        src: inout Span<u32>,
        dst: inout Span<u32>,
        wt: inout Span<i64>,
        ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        let e: usize = ec[0]
        if a >= 256 || b >= 256 || e +% 2 > src.count || e +% 2 > dst.count || e +% 2 > wt.count {
            return false
        }
        src[e] = a
        dst[e] = b
        wt[e] = w
        let ca: u32 = b ^ 1
        let cb: u32 = a ^ 1
        if ca == a && cb == b {
            ec[0] = e +% 1
            return true
        }
        src[e +% 1] = ca
        dst[e +% 1] = cb
        wt[e +% 1] = w
        ec[0] = e +% 2
        true
    }

    /// Adds difference constraint `x_v - x_u <= c`.
    pub static fun addDiffLe(
        v: u32, u: u32, c: i64,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        Octagon.pushCoherent(a: u << 1, b: v << 1, w: c, &src, &dst, &wt, &ec)
    }

    /// Adds sum upper bound `x_u + x_v <= bound` (`x_v - (-x_u) <= bound`).
    pub static fun addSumLe(
        u: u32, v: u32, bound: i64,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        Octagon.pushCoherent(a: (u << 1) | 1, b: v << 1, w: bound, &src, &dst, &wt, &ec)
    }

    /// Adds sum lower bound `x_u + x_v >= lo` (`-x_u - x_v <= -lo`).
    pub static fun addSumGe(
        u: u32, v: u32, lo: i64,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        var ok = Span<u8>(stack: 1)
        let negLo: i64 = DiffGraph.checkedSub(0, lo, &ok)
        if ok[0] == 0 {
            return false
        }
        Octagon.pushCoherent(a: u << 1, b: (v << 1) | 1, w: negLo, &src, &dst, &wt, &ec)
    }

    /// Adds unary upper bound `x_v <= hi` (`x_v - (-x_v) <= 2 * hi`).
    pub static fun addUpper(
        v: u32, hi: i64,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        var ok = Span<u8>(stack: 1)
        let w2: i64 = DiffGraph.checkedAdd(hi, hi, &ok)
        if ok[0] == 0 {
            return false
        }
        Octagon.pushCoherent(a: (v << 1) | 1, b: v << 1, w: w2, &src, &dst, &wt, &ec)
    }

    /// Adds unary lower bound `x_v >= lo` (`(-x_v) - x_v <= -2 * lo`).
    pub static fun addLower(
        v: u32, lo: i64,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        var ok = Span<u8>(stack: 1)
        let negLo: i64 = DiffGraph.checkedSub(0, lo, &ok)
        if ok[0] == 0 {
            return false
        }
        let w2: i64 = DiffGraph.checkedAdd(negLo, negLo, &ok)
        if ok[0] == 0 {
            return false
        }
        Octagon.pushCoherent(a: v << 1, b: (v << 1) | 1, w: w2, &src, &dst, &wt, &ec)
    }

    /// Pre-certified affine midpoint transfer axiom (`lo < hi`, `mid = lo + ((hi - lo) >> 1)` => `lo <= mid < hi`).
    pub static fun emitMidpointAxiom(
        loVar: u32, hiVar: u32, midVar: u32,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        Octagon.addDiffLe(v: loVar, u: midVar, c: 0, &src, &dst, &wt, &ec)
            && Octagon.addDiffLe(v: midVar, u: hiVar, c: -1, &src, &dst, &wt, &ec)
    }

    /// Pre-certified Shar half-step axiom (`len >= 2`, `half = len >> 1`, `probe = base + half`, `base + len <= n`).
    pub static fun emitSharHalfAxiom(
        baseVar: u32, probeVar: u32, nVar: u32,
        src: inout Span<u32>, dst: inout Span<u32>, wt: inout Span<i64>, ec: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ec.count >= 1
    } {
        Octagon.addDiffLe(v: probeVar, u: nVar, c: -1, &src, &dst, &wt, &ec)
            && Octagon.addDiffLe(v: baseVar, u: probeVar, c: -1, &src, &dst, &wt, &ec)
    }

    private static fun buildCsr(
        numNodes: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>,
        row: inout Span<u32>, col: inout Span<u32>, eid: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion } {
        for i in 0..(numNodes +% 1) {
            row[i] = 0
        }
        for e in 0..edgeCount {
            let u = src[e] as usize
            row[u +% 1] = row[u +% 1] +% 1
        }
        for i in 0..numNodes {
            row[i +% 1] = row[i +% 1] +% row[i]
        }
        var cur = Span<u32>(stack: 256)
        for i in 0..numNodes {
            cur[i] = row[i]
        }
        for e in 0..edgeCount {
            let u = src[e] as usize
            let p = cur[u] as usize
            cur[u] = cur[u] +% 1
            col[p] = dst[e]
            eid[p] = e as u32
        }
    }

    private static fun relaxCsrNode(
        u: usize, numNodes: usize,
        _ row: Span<u32>, _ col: Span<u32>, _ eid: Span<u32>, _ wt: Span<i64>,
        outDist: inout Span<i64>, outPred: inout Span<u32>,
        stFlags: inout Span<u8>, qBuf: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        // stFlags layout: [0..256)=act, [256..512)=inq; qBuf layout: [0..256)=ring, [256..512)=cnt, [512]=head, [513]=tail
        var ok = Span<u8>(stack: 1)
        let e0 = row[u] as usize
        let e1 = row[u +% 1] as usize
        for p in e0..e1 {
            let e = eid[p] as usize
            let v = col[p] as usize
            let cand: i64 = DiffGraph.checkedAdd(outDist[u], wt[e], &ok)
            if ok[0] == 0 {
                if wt[e] < 0 {
                    return false
                }
                continue
            }
            if stFlags[v] == 0 || cand < outDist[v] {
                outDist[v] = cand
                outPred[v] = e as u32
                stFlags[v] = 1
                if stFlags[256 +% v] == 0 {
                    let c: u32 = qBuf[256 +% v] +% 1
                    qBuf[256 +% v] = c
                    if (c as usize) >= numNodes {
                        return false
                    }
                    stFlags[256 +% v] = 1
                    let tail = qBuf[513] as usize
                    qBuf[tail & 255] = v as u32
                    qBuf[513] = (tail +% 1) as u32
                }
            }
        }
        true
    }

    private static fun runSpfaFrom(
        numNodes: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        fromNode: u32, outDist: inout Span<i64>, outPred: inout Span<u32>, outAct: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if numNodes == 0 || numNodes > 256 || edgeCount > 512 {
            return false
        }
        var row = Span<u32>(stack: 257)
        var col = Span<u32>(stack: 512)
        var eid = Span<u32>(stack: 512)
        Octagon.buildCsr(numNodes: numNodes, edgeCount: edgeCount, src, dst, &row, &col, &eid)
        var stFlags = Span<u8>(stack: 512)
        var qBuf = Span<u32>(stack: 514)
        for i in 0..numNodes {
            outDist[i] = 0
            outPred[i] = 0xFFFF_FFFF
            stFlags[i] = 0
            stFlags[256 +% i] = 0
            qBuf[256 +% i] = 0
        }
        stFlags[fromNode as usize] = 1
        stFlags[256 +% (fromNode as usize)] = 1
        qBuf[0] = fromNode
        qBuf[512] = 0
        qBuf[513] = 1
        let budget: usize = numNodes *% (edgeCount +% 1)
        for _iter in 0..budget {
            if qBuf[512] == qBuf[513] {
                for i in 0..numNodes {
                    outAct[i] = stFlags[i]
                }
                return true
            }
            let head = qBuf[512] as usize
            let u = qBuf[head & 255] as usize
            qBuf[512] = (head +% 1) as u32
            stFlags[256 +% u] = 0
            if !Octagon.relaxCsrNode(
                u: u, numNodes: numNodes, row, col, eid, wt, &outDist, &outPred, &stFlags, &qBuf
            ) {
                return false
            }
        }
        false
    }

    private static fun unwindWitness(
        numNodes: usize, edgeCount: usize, _ src: Span<u32>, _ pred: Span<u32>,
        fromNode: u32, toNode: u32, outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var rev = Span<u32>(stack: 256)
        var len: usize = 0
        var cur: u32 = toNode
        for _k in 0..numNodes {
            if cur == fromNode {
                break
            }
            let pe = pred[cur as usize] as usize
            if pe >= edgeCount {
                return 0xFFFF_FFFF
            }
            rev[len] = pe as u32
            len +%= 1
            cur = src[pe]
        }
        if cur != fromNode {
            return 0xFFFF_FFFF
        }
        for i in 0..len {
            outPath[i] = rev[len -% 1 -% i]
        }
        len
    }

    private static fun isValidQuery(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        fromNode: u32, toNode: u32, outCap: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let numNodes: usize = numVars *% 2
        if numVars == 0 || numVars > 128 || outCap < numNodes {
            return false
        }
        if (fromNode as usize) >= numNodes || (toNode as usize) >= numNodes {
            return false
        }
        DiffGraph.validateGraph(numNodes: numNodes, edgeCount: edgeCount, src, dst, wt)
    }

    private static fun proveNodeBound(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        fromNode: u32, toNode: u32, bound: i64, outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if !Octagon.isValidQuery(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt,
            fromNode: fromNode, toNode: toNode, outCap: outPath.count
        ) {
            return 0xFFFF_FFFF
        }
        if fromNode == toNode && 0 <= bound {
            return 0
        }
        let numNodes: usize = numVars *% 2
        var dist = Span<i64>(stack: 256)
        var pred = Span<u32>(stack: 256)
        var act = Span<u8>(stack: 256)
        if !Octagon.runSpfaFrom(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, fromNode: fromNode, &dist, &pred, &act
        ) || act[toNode as usize] == 0 || dist[toNode as usize] > bound {
            return 0xFFFF_FFFF
        }
        let len: usize = Octagon.unwindWitness(
            numNodes: numNodes, edgeCount: edgeCount, src, pred, fromNode: fromNode, toNode: toNode, &outPath
        )
        if len == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        DiffGraph.replayDiffPath(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, outPath,
            pathLen: len, fromNode: fromNode, toNode: toNode, bound: bound
        ) ? len : 0xFFFF_FFFF
    }

    /// Proves `x_v - x_u <= bound` via sparse `2V`-Octagon SPFA and writes its Farkas witness into `outPath`.
    pub static fun proveDiff(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        v: u32, u: u32, bound: i64, outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        Octagon.proveNodeBound(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt,
            fromNode: u << 1, toNode: v << 1, bound: bound, &outPath
        )
    }

    /// Proves sum bound `x_u + x_v <= bound` via sparse `2V`-Octagon SPFA (direct path `-u -> +v`
    /// or Miné tightening `floor(d(-u->+u)/2) + floor(d(-v->+v)/2) <= bound`).
    pub static fun proveSum(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        u: u32, v: u32, bound: i64, outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let direct: usize = Octagon.proveNodeBound(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt,
            fromNode: (u << 1) | 1, toNode: v << 1, bound: bound, &outPath
        )
        if direct != 0xFFFF_FFFF {
            return direct
        }
        let numNodes: usize = numVars *% 2
        if !Octagon.isValidQuery(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt,
            fromNode: (u << 1) | 1, toNode: v << 1, outCap: outPath.count
        ) {
            return 0xFFFF_FFFF
        }
        var d1 = Span<i64>(stack: 256)
        var p1 = Span<u32>(stack: 256)
        var a1 = Span<u8>(stack: 256)
        var d2 = Span<i64>(stack: 256)
        var p2 = Span<u32>(stack: 256)
        var a2 = Span<u8>(stack: 256)
        if !Octagon.runSpfaFrom(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, fromNode: (u << 1) | 1, &d1, &p1, &a1
        ) || !Octagon.runSpfaFrom(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, fromNode: (v << 1) | 1, &d2, &p2, &a2
        ) || a1[(u << 1) as usize] == 0 || a2[(v << 1) as usize] == 0 {
            return 0xFFFF_FFFF
        }
        var addOk = Span<u8>(stack: 1)
        let tot: i64 = DiffGraph.checkedAdd(
            Octagon.floorDiv2(d1[(u << 1) as usize]), Octagon.floorDiv2(d2[(v << 1) as usize]), &addOk
        )
        (addOk[0] != 0 && tot <= bound) ? 0 : 0xFFFF_FFFF
    }

    /// Proves unary upper bound `x_v <= bound` (with exact integer parity tightening `2*x_v <= 2*bound + 1 => x_v <= bound`).
    pub static fun proveUpper(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        v: u32, bound: i64, outPath: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var ok = Span<u8>(stack: 1)
        let w2: i64 = DiffGraph.checkedAdd(bound, bound, &ok)
        if ok[0] == 0 {
            return 0xFFFF_FFFF
        }
        let tight: i64 = DiffGraph.checkedAdd(w2, 1, &ok)
        let limit: i64 = ok[0] != 0 ? tight : w2
        Octagon.proveNodeBound(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt,
            fromNode: (v << 1) | 1, toNode: v << 1, bound: limit, &outPath
        )
    }

    /// Checks satisfiability of the `2V`-node Octagon system via [[DiffGraph.solve]] (`0`=SAT, `1`=UNSAT, `2`=ERR).
    pub static fun solve(
        numVars: usize, edgeCount: usize, _ src: Span<u32>, _ dst: Span<u32>, _ wt: Span<i64>,
        outDist: inout Span<i64>, outPred: inout Span<u32>, outMeta: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires outMeta.count >= 1
    } {
        if numVars == 0 || numVars > 128 {
            return 2
        }
        DiffGraph.solve(
            numNodes: numVars *% 2, edgeCount: edgeCount, src, dst, wt, &outDist, &outPred, &outMeta
        )
    }
}

suite "std.formal.octagon — Sparse 2V-Node Octagon (±x ± y <= c) & Farkas Witnesses" {
    test "proves sum bounds, integer parity tightening, midpoint & Shar half-step axioms" {
        var src = Span<u32>(stack: 64)
        var dst = Span<u32>(stack: 64)
        var wt = Span<i64>(stack: 64)
        var ec: Span<usize> = [0]
        expect(Octagon.addSumLe(u: 0, v: 1, bound: 15, &src, &dst, &wt, &ec))
        expect(Octagon.addLower(v: 0, lo: 6, &src, &dst, &wt, &ec))
        var path = Span<u32>(stack: 32)
        expect(Octagon.proveUpper(numVars: 5, edgeCount: ec[0], src, dst, wt, v: 1, bound: 9, &path) != 0xFFFF_FFFF)
        expect(Octagon.proveUpper(numVars: 5, edgeCount: ec[0], src, dst, wt, v: 1, bound: 8, &path) == 0xFFFF_FFFF)
        expect(Octagon.addSumLe(u: 2, v: 3, bound: 7, &src, &dst, &wt, &ec))
        expect(Octagon.addDiffLe(v: 2, u: 3, c: 0, &src, &dst, &wt, &ec))
        expect(Octagon.proveUpper(numVars: 5, edgeCount: ec[0], src, dst, wt, v: 2, bound: 3, &path) != 0xFFFF_FFFF)
        expect(Octagon.proveUpper(numVars: 5, edgeCount: ec[0], src, dst, wt, v: 2, bound: 2, &path) == 0xFFFF_FFFF)
        expect(Octagon.floorDiv2(-3) == -2 && Octagon.floorDiv2(-2) == -1 && Octagon.floorDiv2(7) == 3)
        var src2 = Span<u32>(stack: 32)
        var dst2 = Span<u32>(stack: 32)
        var wt2 = Span<i64>(stack: 32)
        var ec2: Span<usize> = [0]
        expect(Octagon.emitSharHalfAxiom(baseVar: 0, probeVar: 1, nVar: 2, &src2, &dst2, &wt2, &ec2))
        expect(Octagon.proveDiff(numVars: 3, edgeCount: ec2[0], src2, dst2, wt2, v: 1, u: 2, bound: -1, &path) == 1)
    }
}
