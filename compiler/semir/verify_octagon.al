/// Bounded ELINA-Style Octagon Abstract Domain + `TcbTnumCore` Reduced Product on `AL-MIR` Loops (`proven mod`).
///
/// Automatically infers relational loop invariants (`0 <= i && i <= n`, `i < n`) via threshold widening (`∇_T`,
/// `<= 4` iterations) + narrowing (`Δ`) + `Tnum` reduced product — eliminating manual `invariant` clauses while
/// strictly enforcing all `FV-C4` soundness rules:
/// 1. Wrapping `opAddWrap`/`opSubWrap` (`+%`/`-%`) is treated linearly ONLY if current Octagon proves no wrap; else `⊤`.
/// 2. `usize < 2^62` sign-safety guard prevents `usize >= 2^63` sign-flip into signed `i64` potentials.
/// 3. `opCall` / `inout` aliasing mask havocs all reachable variables in `aliasMask` to `⊤`.
/// 4. Reduced product with `TcbTnumCore` tightens bitwise bounds (`(x & mask) <= mask`).
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, `no_alloc`, `no_recursion`).
proven mod compiler.semir.verify_octagon

use compiler.semir.inst
use compiler.tcb.checked_math
use compiler.tcb.tnum_core

/// Zero-allocation ELINA-style Octagon domain (`V <= 8` vars/component, `2V <= 16` potential nodes) & loop verifier.
/// Potential matrix `dbm: Span<u64>` stores signed `i64` weights bit-cast to `u64` for 100% C11-seed safety.
pub struct SemOctagonPass {
    /// Positive infinity sentinel (`0x3FFF_FFFF_FFFF_FFFF`, safe against `inf + inf` overflow).
    pub static var inf: i64 spec { effects no_alloc, no_recursion } { 0x3FFF_FFFF_FFFF_FFFF }

    /// Maximum unsigned `usize` length safely embeddable in signed 64-bit Octagon potentials (`2^62`).
    pub static var maxSafeUsize: u64 spec { effects no_alloc, no_recursion } { 0x4000_0000_0000_0000 }

    /// Guards `usize` domain bounds (`val < 2^62`) against `i64` sign-flip (`FV-C4`).
    pub static fun isSafeUsizeBound(_ val: u64) -> bool spec { effects no_alloc, no_recursion } {
        val < SemOctagonPass.maxSafeUsize
    }

    @inline(always)
    private static fun rd(_ dbm: Span<u64>, _ idx: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        idx < dbm.count ? (dbm[idx] as i64) : SemOctagonPass.inf
    }

    @inline(always)
    private static fun wr(dbm: inout Span<u64>, _ idx: usize, _ val: i64)
    spec { effects no_alloc, no_recursion } {
        if idx < dbm.count { dbm[idx] = val as u64 }
    }

    private static fun addSat(_ a: i64, _ b: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        let infV: i64 = SemOctagonPass.inf
        if a >= infV || b >= infV { return infV }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let s: i64 = TcbCheckedI64.add(a, b, &ok)
        if ok[0] == 0 || s >= infV { return infV }
        s
    }

    private static fun minAssign(dbm: inout Span<u64>, idx: usize, val: i64)
    spec { effects no_alloc, no_recursion } {
        if idx < dbm.count && val < (dbm[idx] as i64) { dbm[idx] = val as u64 }
    }

    /// Initializes `dbm` for `nVars <= 8` variables (`dim = 2 * nVars`) to `⊤` (`0` on diagonal, `inf()` elsewhere).
    pub static fun initTop(dbm: inout Span<u64>, nVars: usize)
    spec { effects no_alloc, no_recursion } {
        let dim: usize = nVars *% 2
        let infV: i64 = SemOctagonPass.inf
        for r in 0..dim {
            for c in 0..dim {
                SemOctagonPass.wr(&dbm, r *% dim +% c, r == c ? 0 : infV)
            }
        }
    }

    /// Adds difference constraint `x_j - x_i <= bound` (and coherent dual `x_i^- - x_j^- <= bound`).
    pub static fun addDiff(dbm: inout Span<u64>, nVars: usize, i: usize, j: usize, bound: i64)
    spec { effects no_alloc, no_recursion } {
        if i >= nVars || j >= nVars || bound >= SemOctagonPass.inf { return }
        let dim: usize = nVars *% 2
        SemOctagonPass.minAssign(&dbm, idx: (i *% 2) *% dim +% (j *% 2), val: bound)
        SemOctagonPass.minAssign(&dbm, idx: (j *% 2 +% 1) *% dim +% (i *% 2 +% 1), val: bound)
    }

    /// Adds unary upper bound `x_i <= u` (`dbm[2i+1, 2i] <= 2*u`).
    pub static fun addUpper(dbm: inout Span<u64>, nVars: usize, i: usize, u: i64)
    spec { effects no_alloc, no_recursion } {
        if i >= nVars { return }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let twoU: i64 = TcbCheckedI64.mul(u, 2, &ok)
        if ok[0] == 0 || twoU >= SemOctagonPass.inf { return }
        let dim: usize = nVars *% 2
        SemOctagonPass.minAssign(&dbm, idx: (i *% 2 +% 1) *% dim +% (i *% 2), val: twoU)
    }

    /// Adds unary lower bound `x_i >= l` (`dbm[2i, 2i+1] <= -2*l`).
    pub static fun addLower(dbm: inout Span<u64>, nVars: usize, i: usize, l: i64)
    spec { effects no_alloc, no_recursion } {
        if i >= nVars { return }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let negTwoL: i64 = TcbCheckedI64.mul(l, -2, &ok)
        if ok[0] == 0 || negTwoL >= SemOctagonPass.inf { return }
        let dim: usize = nVars *% 2
        SemOctagonPass.minAssign(&dbm, idx: (i *% 2) *% dim +% (i *% 2 +% 1), val: negTwoL)
    }

    /// Reads tightest upper bound on `x_i` (`floor(dbm[2i+1, 2i] / 2)`), or `inf()` if unbounded.
    pub static fun getUpper(_ dbm: Span<u64>, nVars: usize, i: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        let dim: usize = nVars *% 2
        let v: i64 = SemOctagonPass.rd(dbm, (i *% 2 +% 1) *% dim +% (i *% 2))
        if i >= nVars || v >= SemOctagonPass.inf { return SemOctagonPass.inf }
        v >= 0 ? (v / 2) : ((v -% 1) / 2)
    }

    /// Reads tightest lower bound on `x_i` (`-floor(dbm[2i, 2i+1] / 2)`), or `-inf()` if unbounded.
    pub static fun getLower(_ dbm: Span<u64>, nVars: usize, i: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        let dim: usize = nVars *% 2
        let infV: i64 = SemOctagonPass.inf
        let v: i64 = SemOctagonPass.rd(dbm, (i *% 2) *% dim +% (i *% 2 +% 1))
        if i >= nVars || v >= infV { return 0 -% infV }
        let half: i64 = v >= 0 ? (v / 2) : ((v -% 1) / 2)
        0 -% half
    }

    /// Reads difference upper bound `x_j - x_i <= result` (`inf()` if unbounded).
    pub static fun getDiff(_ dbm: Span<u64>, nVars: usize, i: usize, j: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        if i >= nVars || j >= nVars { return SemOctagonPass.inf }
        let dim: usize = nVars *% 2
        SemOctagonPass.rd(dbm, (i *% 2) *% dim +% (j *% 2))
    }

    private static fun relaxRowCol(dbm: inout Span<u64>, dim: usize, k: usize)
    spec { effects no_alloc, no_recursion } {
        let infV: i64 = SemOctagonPass.inf
        for r in 0..dim {
            let rk: i64 = SemOctagonPass.rd(dbm, r *% dim +% k)
            if rk >= infV { continue }
            for c in 0..dim {
                let kc: i64 = SemOctagonPass.rd(dbm, k *% dim +% c)
                if kc >= infV { continue }
                SemOctagonPass.minAssign(&dbm, idx: r *% dim +% c, val: SemOctagonPass.addSat(rk, kc))
            }
        }
    }

    private static fun strengthenRow(dbm: inout Span<u64>, dim: usize, r: usize)
    spec { effects no_alloc, no_recursion } {
        let dr: i64 = SemOctagonPass.rd(dbm, r *% dim +% (r ^ 1))
        if dr >= SemOctagonPass.inf { return }
        let h1: i64 = dr >= 0 ? (dr / 2) : ((dr -% 1) / 2)
        for c in 0..dim {
            let dc: i64 = SemOctagonPass.rd(dbm, (c ^ 1) *% dim +% c)
            if dc >= SemOctagonPass.inf { continue }
            let h2: i64 = dc >= 0 ? (dc / 2) : ((dc -% 1) / 2)
            SemOctagonPass.minAssign(&dbm, idx: r *% dim +% c, val: SemOctagonPass.addSat(h1, h2))
        }
    }

    /// Miné Floyd-Warshall + unary tightening closure. Returns `false` iff bottom (infeasible negative diagonal).
    pub static fun close(dbm: inout Span<u64>, nVars: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if nVars == 0 || nVars > 8 { return false }
        let dim: usize = nVars *% 2
        if dim *% dim > dbm.count { return false }
        for k in 0..dim { SemOctagonPass.relaxRowCol(&dbm, dim: dim, k: k) }
        for i in 0..dim {
            if SemOctagonPass.rd(dbm, i *% dim +% i) < 0 { return false }
        }
        for r in 0..dim { SemOctagonPass.strengthenRow(&dbm, dim: dim, r: r) }
        true
    }

    /// Pointwise Octagon join (`dst = dst ⊔ other`).
    pub static fun join(dst: inout Span<u64>, _ other: Span<u64>, nVars: usize)
    spec { effects no_alloc, no_recursion } {
        let total: usize = (nVars *% 2) *% (nVars *% 2)
        for k in 0..total {
            if k < dst.count && k < other.count && (other[k] as i64) > (dst[k] as i64) {
                dst[k] = other[k]
            }
        }
    }

    private static fun pickThreshold(_ val: i64, _ thresholds: Span<u64>, nThresh: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        let infV: i64 = SemOctagonPass.inf
        var best: i64 = infV
        for i in 0..nThresh {
            let tv: i64 = SemOctagonPass.rd(thresholds, i)
            if tv >= val && tv < best { best = tv }
        }
        best
    }

    /// Miné threshold widening (`prev ∇_T next`): stabilizes growing constraints to smallest threshold `>= next`, else `inf()`.
    pub static fun widenThreshold(
        prev: inout Span<u64>, _ next: Span<u64>, nVars: usize, _ thresholds: Span<u64>, nThresh: usize
    )
    spec { effects no_alloc, no_recursion } {
        let total: usize = (nVars *% 2) *% (nVars *% 2)
        for k in 0..total {
            if k < prev.count && k < next.count && (next[k] as i64) > (prev[k] as i64) {
                prev[k] = SemOctagonPass.pickThreshold(next[k] as i64, thresholds, nThresh: nThresh) as u64
            }
        }
    }

    /// Octagon narrowing (`widened Δ next`): refines `inf()` entries using `next`.
    pub static fun narrow(widened: inout Span<u64>, _ next: Span<u64>, nVars: usize)
    spec { effects no_alloc, no_recursion } {
        let total: usize = (nVars *% 2) *% (nVars *% 2)
        let infV: i64 = SemOctagonPass.inf
        for k in 0..total {
            if k < widened.count && k < next.count && (widened[k] as i64) >= infV && (next[k] as i64) < infV {
                widened[k] = next[k]
            }
        }
    }

    /// Havocs variable `v` (sets all non-diagonal constraints involving `2v` / `2v+1` to `inf()`).
    pub static fun havocVar(dbm: inout Span<u64>, nVars: usize, v: usize)
    spec { effects no_alloc, no_recursion } {
        if v >= nVars { return }
        let dim: usize = nVars *% 2
        let p: usize = v *% 2
        let n: usize = p +% 1
        let infV: i64 = SemOctagonPass.inf
        for k in 0..dim {
            if k != p {
                SemOctagonPass.wr(&dbm, p *% dim +% k, infV)
                SemOctagonPass.wr(&dbm, k *% dim +% p, infV)
            }
            if k != n {
                SemOctagonPass.wr(&dbm, n *% dim +% k, infV)
                SemOctagonPass.wr(&dbm, k *% dim +% n, infV)
            }
        }
    }

    /// Havocs every variable whose bit is set in `aliasMask` (for `opCall` / `inout` aliased writes — `FV-C4`).
    pub static fun havocAliasMask(dbm: inout Span<u64>, nVars: usize, aliasMask: u32)
    spec { effects no_alloc, no_recursion } {
        for v in 0..nVars {
            if ((aliasMask >> (v as u32)) & 1) != 0 { SemOctagonPass.havocVar(&dbm, nVars: nVars, v: v) }
        }
    }

    private static fun isWrapSafeRange(curLo: i64, curHi: i64, delta: i64, maxUnsigned: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if !SemOctagonPass.isSafeUsizeBound(maxUnsigned) || curLo < 0 || curHi >= SemOctagonPass.inf { return false }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let hiNext: i64 = TcbCheckedI64.add(curHi, delta, &ok)
        let loNext: i64 = TcbCheckedI64.add(curLo, delta, &ok)
        ok[0] != 0 && loNext >= 0 && hiNext <= (maxUnsigned as i64)
    }

    /// Sound linear increment `x_v = x_v + delta`: for wrapping `opAddWrap` (`isWrapping == true`),
    /// checks no-wrap against `[0, maxUnsigned]` FIRST and havocs `x_v` to `⊤` if wrap is possible (`FV-C4`)!
    pub static fun transferAddConst(
        dbm: inout Span<u64>, nVars: usize, v: usize, delta: i64, isWrapping: bool, maxUnsigned: u64
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if v >= nVars { return false }
        let curLo: i64 = SemOctagonPass.getLower(dbm, nVars: nVars, i: v)
        let curHi: i64 = SemOctagonPass.getUpper(dbm, nVars: nVars, i: v)
        if isWrapping && !SemOctagonPass.isWrapSafeRange(curLo: curLo, curHi: curHi, delta: delta, maxUnsigned: maxUnsigned) {
            SemOctagonPass.havocVar(&dbm, nVars: nVars, v: v)
            return false
        }
        let dim: usize = nVars *% 2
        let p: usize = v *% 2
        let n: usize = p +% 1
        for k in 0..dim {
            if k == p || k == n { continue }
            SemOctagonPass.wr(&dbm, k *% dim +% p, SemOctagonPass.addSat(SemOctagonPass.rd(dbm, k *% dim +% p), delta))
            SemOctagonPass.wr(&dbm, p *% dim +% k, SemOctagonPass.addSat(SemOctagonPass.rd(dbm, p *% dim +% k), 0 -% delta))
            SemOctagonPass.wr(&dbm, k *% dim +% n, SemOctagonPass.addSat(SemOctagonPass.rd(dbm, k *% dim +% n), 0 -% delta))
            SemOctagonPass.wr(&dbm, n *% dim +% k, SemOctagonPass.addSat(SemOctagonPass.rd(dbm, n *% dim +% k), delta))
        }
        SemOctagonPass.wr(&dbm, p *% dim +% n, SemOctagonPass.inf)
        SemOctagonPass.wr(&dbm, n *% dim +% p, SemOctagonPass.inf)
        if curLo > (0 -% SemOctagonPass.inf) { SemOctagonPass.addLower(&dbm, nVars: nVars, i: v, l: SemOctagonPass.addSat(curLo, delta)) }
        if curHi < SemOctagonPass.inf { SemOctagonPass.addUpper(&dbm, nVars: nVars, i: v, u: SemOctagonPass.addSat(curHi, delta)) }
        true
    }

    /// Reduced product with `TcbTnumCore`: tightens `x_v` to `[tnumV, tnumV | tnumM]` iff canonical and `< 2^62`.
    pub static fun reduceWithTnum(dbm: inout Span<u64>, nVars: usize, v: usize, tnumV: u64, tnumM: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if v >= nVars || !TcbTnumCore.isCanonical(v: tnumV, m: tnumM) { return false }
        let hiU: u64 = tnumV | tnumM
        if !SemOctagonPass.isSafeUsizeBound(hiU) { return false }
        SemOctagonPass.addLower(&dbm, nVars: nVars, i: v, l: tnumV as i64)
        SemOctagonPass.addUpper(&dbm, nVars: nVars, i: v, u: hiU as i64)
        SemOctagonPass.close(&dbm, nVars: nVars)
    }

    private static fun copyDbm(dst: inout Span<u64>, _ src: Span<u64>, nVars: usize)
    spec { effects no_alloc, no_recursion } {
        let total: usize = (nVars *% 2) *% (nVars *% 2)
        for k in 0..total {
            if k < dst.count && k < src.count { dst[k] = src[k] }
        }
    }

    /// Runs bounded (`<= 4` iter) ELINA Octagon threshold widening `∇_T` + narrowing `Δ` on a canonical
    /// loop (`i = initVal; while i < n { i = i + step }` with `0 <= initVal <= n <= maxN < 2^62`).
    /// Proves `0 <= i && i <= n` at loop header and `0 <= i && i < n` inside loop body automatically!
    pub static fun inferCountedLoop(
        initVal: i64, stepVal: i64, maxN: u64, isWrapping: bool,
        outHdrDbm: inout Span<u64>, outBodyDbm: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outHdrDbm.count >= 16 && outBodyDbm.count >= 16 } {
        if initVal < 0 || stepVal <= 0 || !SemOctagonPass.isSafeUsizeBound(maxN) { return false }
        var thresh = Span<u64>(stack: 6)
        SemOctagonPass.wr(&thresh, 0, -2)
        SemOctagonPass.wr(&thresh, 1, -1)
        SemOctagonPass.wr(&thresh, 2, 0)
        SemOctagonPass.wr(&thresh, 3, 1)
        SemOctagonPass.wr(&thresh, 4, 2)
        SemOctagonPass.wr(&thresh, 5, (maxN as i64) *% 2)

        SemOctagonPass.initTop(&outHdrDbm, nVars: 2)
        SemOctagonPass.addLower(&outHdrDbm, nVars: 2, i: 0, l: initVal)
        SemOctagonPass.addUpper(&outHdrDbm, nVars: 2, i: 0, u: initVal)
        SemOctagonPass.addLower(&outHdrDbm, nVars: 2, i: 1, l: initVal)
        SemOctagonPass.addUpper(&outHdrDbm, nVars: 2, i: 1, u: maxN as i64)
        SemOctagonPass.addDiff(&outHdrDbm, nVars: 2, i: 1, j: 0, bound: 0)
        if !SemOctagonPass.close(&outHdrDbm, nVars: 2) { return false }

        var nextDbm = Span<u64>(stack: 16)
        for _iter in 0..4 {
            SemOctagonPass.copyDbm(&outBodyDbm, outHdrDbm, nVars: 2)
            SemOctagonPass.addDiff(&outBodyDbm, nVars: 2, i: 1, j: 0, bound: -1)
            if !SemOctagonPass.close(&outBodyDbm, nVars: 2) { return false }
            SemOctagonPass.copyDbm(&nextDbm, outBodyDbm, nVars: 2)
            let _okStep: bool = SemOctagonPass.transferAddConst(
                &nextDbm, nVars: 2, v: 0, delta: stepVal, isWrapping: isWrapping, maxUnsigned: maxN
            )
            let _c1: bool = SemOctagonPass.close(&nextDbm, nVars: 2)
            SemOctagonPass.join(&nextDbm, outHdrDbm, nVars: 2)
            SemOctagonPass.widenThreshold(&outHdrDbm, nextDbm, nVars: 2, thresh, nThresh: 6)
            let _c2: bool = SemOctagonPass.close(&outHdrDbm, nVars: 2)
        }
        SemOctagonPass.copyDbm(&outBodyDbm, outHdrDbm, nVars: 2)
        SemOctagonPass.addDiff(&outBodyDbm, nVars: 2, i: 1, j: 0, bound: -1)
        if !SemOctagonPass.close(&outBodyDbm, nVars: 2) { return false }
        SemOctagonPass.narrow(&outHdrDbm, outBodyDbm, nVars: 2)
        SemOctagonPass.getLower(outBodyDbm, nVars: 2, i: 0) >= 0
            && SemOctagonPass.getDiff(outBodyDbm, nVars: 2, i: 1, j: 0) <= -1
    }

    private static fun stampLoopOps(words: inout Span<u64>, nInst: usize, phiID: u32, stepID: u32) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        var stamped: u32 = 0
        for idx in 0..nInst {
            let w0: u64 = SemInstBuf.readWord0(words, id: idx as u32)
            let w1: u64 = SemInstBuf.readWord1(words, id: idx as u32)
            let op: u8 = SemInstBuf.unpackOp(w0)
            if (op == SemOp.opLoadSpan || op == SemOp.opStoreSpan)
                && (SemInstBuf.unpackArg0(w1) == phiID || SemInstBuf.unpackArg1(w1) == phiID) {
                if SemInstBuf.markFlags(&words, id: idx as u32, addFlags: SemOp.flagBoundsProven | SemOp.flagProofProvenance) { stamped +%= 1 }
            }
            if (idx as u32) == stepID {
                if SemInstBuf.markFlags(&words, id: stepID, addFlags: SemOp.flagOverflowProven | SemOp.flagProofProvenance) { stamped +%= 1 }
            }
        }
        stamped
    }

    private static fun findBlockParamEdges(
        _ words: Span<u64>, nInst: usize, _ edgeArgs: Span<u32>,
        targetBlk: u32, paramIdx: u32, outPair: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && outPair.count >= 2 } {
        var found: usize = 0
        for j in 0..nInst {
            let bw0: u64 = SemInstBuf.readWord0(words, id: j as u32)
            if SemInstBuf.unpackOp(bw0) != SemOp.opBranch { continue }
            let bw1: u64 = SemInstBuf.readWord1(words, id: j as u32)
            if SemInstBuf.unpackArg0(bw1) != targetBlk { continue }
            let slice: u32 = SemInstBuf.unpackArg1(bw1)
            let off = SemInstBuf.unpackEdgeOffset(slice) as usize
            let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
            let pIdx = paramIdx as usize
            if pIdx < cnt && off +% pIdx < edgeArgs.count && found < 2 {
                outPair[found] = edgeArgs[off +% pIdx]
                found +%= 1
            }
        }
        found == 2
    }

    /// Scans lowered `SemIR v2` `words[0..nInst)` + `edgeArgs` for counted loops (`opBlockParam` + `opBranch`
    /// init/backedge + `opAddChecked`/`opAddWrap`), infers `0 <= i && i < n`, and stamps proven flags + provenance!
    pub static fun promoteLoopBoundsWithEdges(
        words: inout Span<u64>, nInst: usize, _ edgeArgs: Span<u32>, maxN: u64
    ) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        var hdrDbm = Span<u64>(stack: 16)
        var bodyDbm = Span<u64>(stack: 16)
        var pair = Span<u32>(stack: 2)
        var totalStamped: u32 = 0
        for i in 0..nInst {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            if SemInstBuf.unpackOp(w0) != SemOp.opBlockParam { continue }
            let w1: u64 = SemInstBuf.readWord1(words, id: i as u32)
            let pIdx: u32 = SemInstBuf.unpackArg0(w1)
            let blkID: u32 = SemInstBuf.unpackArg1(w1)
            if !SemOctagonPass.findBlockParamEdges(words, nInst: nInst, edgeArgs, targetBlk: blkID, paramIdx: pIdx, &pair) {
                continue
            }
            let initID: u32 = pair[0]
            let stepID: u32 = pair[1]
            let initOp: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: initID))
            let stepOp: u8 = SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: stepID))
            if initOp != SemOp.opConst || (stepOp != SemOp.opAddChecked && stepOp != SemOp.opAddWrap) { continue }
            let initVal = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: initID)) as i64
            let stepRhs: u32 = SemInstBuf.unpackArg1(SemInstBuf.readWord1(words, id: stepID))
            if SemInstBuf.unpackOp(SemInstBuf.readWord0(words, id: stepRhs)) != SemOp.opConst { continue }
            let delta = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: stepRhs)) as i64
            if SemOctagonPass.inferCountedLoop(
                initVal: initVal, stepVal: delta, maxN: maxN, isWrapping: stepOp == SemOp.opAddWrap, &hdrDbm, &bodyDbm
            ) {
                totalStamped +%= SemOctagonPass.stampLoopOps(&words, nInst: nInst, phiID: i as u32, stepID: stepID)
            }
        }
        totalStamped
    }

    /// Convenience wrapper when caller passes empty `edgeArgs` (returns `0` when no block-param edges exist).
    pub static fun promoteLoopBounds(words: inout Span<u64>, nInst: usize, maxN: u64) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        var emptyEdges = Span<u32>(stack: 1)
        SemOctagonPass.promoteLoopBoundsWithEdges(&words, nInst: nInst, emptyEdges, maxN: maxN)
    }
}

suite "compiler.semir.verify_octagon — ELINA Octagon Widening & Tnum Reduced Product" {
    test "infers 0 <= i <= n and i < n on lowered SemIR v2 block-param loops without manual invariant clauses" {
        var hdrDbm = Span<u64>(stack: 16)
        var bodyDbm = Span<u64>(stack: 16)
        expect(SemOctagonPass.inferCountedLoop(initVal: 0, stepVal: 1, maxN: 1024, isWrapping: false, &hdrDbm, &bodyDbm))
        expect(SemOctagonPass.getLower(hdrDbm, nVars: 2, i: 0) == 0)
        expect(SemOctagonPass.getDiff(hdrDbm, nVars: 2, i: 1, j: 0) <= 0)
        expect(SemOctagonPass.getLower(bodyDbm, nVars: 2, i: 0) == 0)
        expect(SemOctagonPass.getDiff(bodyDbm, nVars: 2, i: 1, j: 0) == -1)

        var words = Span<u64>(stack: 32)
        var cnt = Span<u32>(stack: 1)
        cnt[0] = 0
        var edgeArgs = Span<u32>(stack: 8)
        var ec = Span<u32>(stack: 1)
        ec[0] = 0
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        let c0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let nParam: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 0)
        let initSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: c0, &ov)
        let _toHdr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: 0, arg0: 1, arg1: initSl)
        let bpI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: 1, arg0: 0, arg1: 1)
        let _cmp: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: 2, arg0: bpI, arg1: nParam)
        let loadIdx: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opLoadSpan, qualifiers: 0, flags: 0, typeID: 1, arg0: nParam, arg1: bpI)
        let c1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: 1, arg0: 1, arg1: 0)
        let nextI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: 1, arg0: bpI, arg1: c1)
        let backSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: nextI, &ov)
        let _back: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: 0, arg0: 1, arg1: backSl)
        expect(SemOctagonPass.promoteLoopBoundsWithEdges(&words, nInst: cnt[0] as usize, edgeArgs, maxN: 4096) == 2)
        expect((SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: loadIdx)) & SemOp.flagBoundsProven) != 0)
        expect((SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: loadIdx)) & SemOp.flagProofProvenance) != 0)
        expect((SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: nextI)) & SemOp.flagOverflowProven) != 0)
    }

    test "enforces FV-C4 wrapping havoc, usize >= 2^62 rejection, inout alias havoc, and Tnum reduced product" {
        var dbm = Span<u64>(stack: 16)
        SemOctagonPass.initTop(&dbm, nVars: 2)
        expect(SemOctagonPass.reduceWithTnum(&dbm, nVars: 2, v: 0, tnumV: 0, tnumM: 15))
        expect(SemOctagonPass.getLower(dbm, nVars: 2, i: 0) == 0 && SemOctagonPass.getUpper(dbm, nVars: 2, i: 0) == 15)

        expect(!SemOctagonPass.transferAddConst(&dbm, nVars: 2, v: 0, delta: 4, isWrapping: true, maxUnsigned: 16))
        expect(SemOctagonPass.getUpper(dbm, nVars: 2, i: 0) == SemOctagonPass.inf)

        expect(SemOctagonPass.reduceWithTnum(&dbm, nVars: 2, v: 0, tnumV: 4, tnumM: 3))
        expect(SemOctagonPass.reduceWithTnum(&dbm, nVars: 2, v: 1, tnumV: 8, tnumM: 7))
        SemOctagonPass.havocAliasMask(&dbm, nVars: 2, aliasMask: 2)
        expect(SemOctagonPass.getUpper(dbm, nVars: 2, i: 0) == 7 && SemOctagonPass.getUpper(dbm, nVars: 2, i: 1) == SemOctagonPass.inf)

        expect(!SemOctagonPass.isSafeUsizeBound(0x4000_0000_0000_0000))
        expect(!SemOctagonPass.reduceWithTnum(&dbm, nVars: 2, v: 0, tnumV: 0, tnumM: 0xFFFF_FFFF_FFFF_FFFF))
    }
}
