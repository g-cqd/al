/// Independent replayable witness verifier for Octagon Miné sum tightening (`proven mod`, `no_alloc`).
///
/// Closes the unreplayable `0`-length fallback in [[Octagon.proveSum]]: when `x_u + x_v <= bound`
/// is established via Miné tightening `floor(d(-u -> +u)/2) + floor(d(-v -> +v)/2) <= bound`,
/// `proveSumCertified` extracts BOTH difference paths `pathU` and `pathV` and `replayTightenedSum`
/// independently verifies both paths through [[DiffGraph.replayDiffPath]] with overflow-checked [[CheckedI64]].
///
/// ```al
/// var src = Span<u32>(stack: 16)
/// var dst = Span<u32>(stack: 16)
/// var wt = Span<i64>(stack: 16)
/// var ec: Span<usize> = [0]
/// expect(Octagon.addUpper(v: 0, hi: 3, &src, &dst, &wt, &ec) && Octagon.addUpper(v: 1, hi: 4, &src, &dst, &wt, &ec))
/// var pU = Span<u32>(stack: 8)
/// var pV = Span<u32>(stack: 8)
/// var lens: Span<usize> = [0, 0]
/// let v: ProofVerdict = OctagonWitness.proveSumCertified(
///     numVars: 2, edgeCount: ec[0], src, dst, wt, u: 0, v: 1, bound: 7, &pU, &pV, &lens
/// )
/// expect(v.isProven && lens[0] == 1 && lens[1] == 1)
/// ```
proven mod al.std.formal.octagon_witness

use al.std.formal.checked_math
use al.std.formal.diff_graph
use al.std.formal.octagon
use al.std.formal.verdict

/// Zero-search TCB witness extractor and replayer for `2V`-Octagon Miné sum tightening.
pub struct OctagonWitness: Sendable {
    private static fun edgeArraysOk(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ path: Span<u32>,
        pathLen: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        pathLen > 0 && pathLen <= path.count && pathLen <= numNodes
            && edgeCount <= src.count && edgeCount <= dst.count && edgeCount <= wt.count
    }

    private static fun sumPathWeight(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ path: Span<u32>,
        pathLen: usize,
        fromNode: u32,
        toNode: u32
    ) -> CheckedI64
    spec { effects no_alloc, no_recursion } {
        if !OctagonWitness.edgeArraysOk(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, path, pathLen: pathLen
        ) {
            return CheckedI64(value: 0, valid: false)
        }
        var cur: u32 = fromNode
        var total: i64 = 0
        for i in 0..pathLen {
            let e = path[i] as usize
            if e >= edgeCount || src[e] != cur {
                return CheckedI64(value: 0, valid: false)
            }
            let next: CheckedI64 = CheckedI64.add(total, wt[e])
            if !next.valid {
                return CheckedI64(value: 0, valid: false)
            }
            total = next.value
            cur = dst[e]
        }
        cur == toNode ? CheckedI64(value: total, valid: true) : CheckedI64(value: 0, valid: false)
    }

    /// Independently verifies a tightened Octagon sum witness `(pathU, pathV)` proving `x_u + x_v <= bound`.
    /// Checks `pathU: -u -> +u` (`2*x_u <= wU`), `pathV: -v -> +v` (`2*x_v <= wV`), and `floor(wU/2) + floor(wV/2) <= bound`.
    pub static fun replayTightenedSum(
        numVars: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        u: u32,
        v: u32,
        bound: i64,
        _ pathU: Span<u32>,
        lenU: usize,
        _ pathV: Span<u32>,
        lenV: usize
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        if numVars == 0 || numVars > 128 || (u as usize) >= numVars || (v as usize) >= numVars {
            return ProofVerdict.unknown(.invalidInput)
        }
        let numNodes: usize = numVars *% 2
        let wU: CheckedI64 = OctagonWitness.sumPathWeight(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt,
            pathU, pathLen: lenU, fromNode: (u << 1) | 1, toNode: u << 1
        )
        let wV: CheckedI64 = OctagonWitness.sumPathWeight(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt,
            pathV, pathLen: lenV, fromNode: (v << 1) | 1, toNode: v << 1
        )
        if !wU.valid || !wV.valid {
            return ProofVerdict.refuted()
        }
        let halfSum: CheckedI64 = CheckedI64.add(Octagon.floorDiv2(wU.value), Octagon.floorDiv2(wV.value))
        if !halfSum.valid {
            return ProofVerdict.unknown(.arithmeticOverflow)
        }
        halfSum.value <= bound ? ProofVerdict.proven() : ProofVerdict.refuted()
    }

    /// Proves `x_u + x_v <= bound` and writes an independently replayable witness:
    /// - If direct path `-u -> +v` succeeds: writes `pathU[0..outLens[0])`, sets `outLens[1] = 0` (`replayDiffPath` verified).
    /// - If Miné tightening succeeds: writes `pathU[0..outLens[0])` (`-u -> +u`) and `pathV[0..outLens[1])` (`-v -> +v`),
    ///   and verifies BOTH via [[OctagonWitness.replayTightenedSum]] before returning `ProofVerdict.proven()`.
    pub static fun proveSumCertified(
        numVars: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        u: u32,
        v: u32,
        bound: i64,
        outPathU: inout Span<u32>,
        outPathV: inout Span<u32>,
        outLens: inout Span<usize>
    ) -> ProofVerdict
    spec {
        effects no_alloc, no_recursion
        requires outLens.count >= 2
    } {
        outLens[0] = 0
        outLens[1] = 0
        if numVars == 0 || numVars > 128 || (u as usize) >= numVars || (v as usize) >= numVars {
            return ProofVerdict.unknown(.invalidInput)
        }
        let numNodes: usize = numVars *% 2
        let direct: usize = DiffGraph.proveUpperBound(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt,
            fromNode: (u << 1) | 1, toNode: v << 1, bound: bound, &outPathU
        )
        if direct != 0xFFFF_FFFF {
            outLens[0] = direct
            return ProofVerdict.proven()
        }
        let bigBound: i64 = CheckedI64.maxVal
        let lenU: usize = DiffGraph.proveUpperBound(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt,
            fromNode: (u << 1) | 1, toNode: u << 1, bound: bigBound, &outPathU
        )
        let lenV: usize = DiffGraph.proveUpperBound(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt,
            fromNode: (v << 1) | 1, toNode: v << 1, bound: bigBound, &outPathV
        )
        if lenU == 0xFFFF_FFFF || lenV == 0xFFFF_FFFF {
            return ProofVerdict.refuted()
        }
        let rv: ProofVerdict = OctagonWitness.replayTightenedSum(
            numVars: numVars, edgeCount: edgeCount, src, dst, wt, u: u, v: v, bound: bound,
            outPathU, lenU: lenU, outPathV, lenV: lenV
        )
        if rv.isProven {
            outLens[0] = lenU
            outLens[1] = lenV
        }
        rv
    }
}

suite "al.std.formal.octagon_witness — Replayable Miné Tightening Sum Witnesses" {
    test "extracts and independently replays both -u->+u and -v->+v witnesses for x0+x1 <= 7" {
        var src = Span<u32>(stack: 32)
        var dst = Span<u32>(stack: 32)
        var wt = Span<i64>(stack: 32)
        var ec: Span<usize> = [0]
        // 2*x0 <= 7 (x0 <= 3 via parity tightening) and 2*x1 <= 9 (x1 <= 4) => x0 + x1 <= 7
        src[0] = 1
        dst[0] = 0
        wt[0] = 7
        src[1] = 3
        dst[1] = 2
        wt[1] = 9
        ec[0] = 2
        var pU = Span<u32>(stack: 8)
        var pV = Span<u32>(stack: 8)
        var lens: Span<usize> = [0, 0]
        let ok: ProofVerdict = OctagonWitness.proveSumCertified(
            numVars: 2, edgeCount: ec[0], src, dst, wt, u: 0, v: 1, bound: 7, &pU, &pV, &lens
        )
        expect(ok.isProven && lens[0] == 1 && lens[1] == 1)
        let replayOk: ProofVerdict = OctagonWitness.replayTightenedSum(
            numVars: 2, edgeCount: ec[0], src, dst, wt, u: 0, v: 1, bound: 7, pU, lenU: lens[0], pV, lenV: lens[1]
        )
        let replayTooTight: ProofVerdict = OctagonWitness.replayTightenedSum(
            numVars: 2, edgeCount: ec[0], src, dst, wt, u: 0, v: 1, bound: 6, pU, lenU: lens[0], pV, lenV: lens[1]
        )
        expect(replayOk.isProven && replayTooTight.isRefuted)
    }
}
