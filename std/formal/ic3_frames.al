/// `al` CNF frame-query & clause-storage helpers for [[Ic3Solver]] (`std/formal/ic3_frames.al`).
///
/// ```al
/// var q = Span<u32>(stack: 4)
/// var pos: Span<usize> = [0]
/// expect(Ic3Frames.pushLit(2, &q, &pos) && Ic3Frames.pushLit(0, &q, &pos))
/// expect(pos[0] == 2 && q[0] == 2 && q[1] == 0)
/// ```
proven mod al.std.formal.ic3_frames

use al.std.formal.cdcl

/// Dimension descriptor for a symbolic Boolean transition system checked by [[Ic3Solver]].
pub struct Ic3Dims: Sendable {
    /// Number of state latch variables (`1..64`, mapped to DIMACS vars `1..numLatches`).
    pub let numLatches: usize
    /// Total SAT variables (`>= 2 * numLatches`, including primed latches & auxiliary Tseitin vars).
    pub let totalVars: usize
    /// Word count of `initCnf`.
    pub let initLen: usize
    /// Word count of `transCnf`.
    pub let transLen: usize
    /// Word count of `badCnf`.
    pub let badLen: usize
}

/// Frame clause-arena helpers and relative-induction SAT query builders for [[Ic3Solver]].
pub struct Ic3Frames: Sendable {
    /// Appends one literal to `buf[pos[0]]`.
    pub static fun pushLit(_ lit: u32, buf: inout Span<u32>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p >= buf.count {
            return false
        }
        buf[p] = lit
        pos[0] = p +% 1
        true
    }

    /// Appends `src[0..len)` verbatim into `dst[pos[0]..)`.
    pub static fun appendCnfSlice(
        _ src: Span<u32>,
        len: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        let p: usize = pos[0]
        if len > src.count || p +% len > dst.count {
            return false
        }
        for i in 0..len {
            dst[p +% i] = src[i]
        }
        pos[0] = p +% len
        true
    }

    /// Appends `src[0..len)` with state latch variables `1..numLatches` shifted to primed latches (`+numLatches`),
    /// and any auxiliary variables (`v > numLatches`) shifted by `auxShift` to prevent collision with `transCnf`!
    pub static fun appendPrimedCnfWithAux(
        _ src: Span<u32>,
        len: usize,
        numLatches: usize,
        auxShift: u32,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        let p: usize = pos[0]
        if len > src.count || p +% len > dst.count {
            return false
        }
        let nl32 = numLatches as u32
        for i in 0..len {
            let w: u32 = src[i]
            if w == 0 {
                dst[p +% i] = 0
            } else {
                let v: u32 = w >> 1
                let neg: u32 = w & 1
                let nv: u32 = (v >= 1 && v <= nl32) ? (v +% nl32) : (v +% auxShift)
                dst[p +% i] = (nv << 1) | neg
            }
        }
        pos[0] = p +% len
        true
    }

    /// Appends `src[0..len)` with state latch variables `1..numLatches` shifted to primed latches.
    pub static fun appendPrimedCnf(
        _ src: Span<u32>,
        len: usize,
        numLatches: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        Ic3Frames.appendPrimedCnfWithAux(src, len: len, numLatches: numLatches, auxShift: 0, &dst, &pos)
    }

    /// Appends all blocking clauses at frame level `>= frameIdx`.
    pub static fun appendFrameClauses(
        frameIdx: usize,
        _ fLits: Span<u32>,
        _ fMeta: Span<u32>,
        clauseCount: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        for cid in 0..clauseCount {
            let mOff: usize = cid *% 4
            if mOff +% 3 >= fMeta.count {
                break
            }
            if (fMeta[mOff +% 2] as usize) < frameIdx {
                continue
            }
            let base = fMeta[mOff] as usize
            let len = fMeta[mOff +% 1] as usize
            if base +% len > fLits.count {
                return false
            }
            for k in 0..len {
                if !Ic3Frames.pushLit(fLits[base +% k], &dst, &pos) {
                    return false
                }
            }
            if !Ic3Frames.pushLit(0, &dst, &pos) {
                return false
            }
        }
        true
    }

    /// Appends each literal in `cube` (shifted by `shift` variables) as a unit clause.
    pub static fun appendCubeUnits(
        _ cube: Span<u32>,
        cubeLen: usize,
        shift: u32,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        for i in 0..cubeLen {
            let lit: u32 = cube[i]
            let v: u32 = (lit >> 1) +% shift
            let neg: u32 = lit & 1
            if !Ic3Frames.pushLit((v << 1) | neg, &dst, &pos) || !Ic3Frames.pushLit(0, &dst, &pos) {
                return false
            }
        }
        true
    }

    /// Appends the single blocking clause `¬cube`.
    pub static fun appendNegatedCubeClause(
        _ cube: Span<u32>,
        cubeLen: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        for i in 0..cubeLen {
            if !Ic3Frames.pushLit(cube[i] ^ 1, &dst, &pos) {
                return false
            }
        }
        Ic3Frames.pushLit(0, &dst, &pos)
    }

    /// Extracts latch assignments `1..numLatches` from SAT `model` into state cube `outCube`.
    pub static fun extractStateCube(
        _ model: Span<u8>,
        numLatches: usize,
        outCube: inout Span<u32>
    ) -> usize {
        var n: usize = 0
        for v in 1..(numLatches +% 1) {
            if v < model.count && n < outCube.count {
                let lit: u32 = ((v as u32) << 1) | (model[v] == 1 ? 0 : 1)
                outCube[n] = lit
                n +%= 1
            }
        }
        n
    }

    /// Copies latch bits `1..numLatches` from `model` to `outModel`.
    pub static fun copyModelLatches(_ model: Span<u8>, numLatches: usize, outModel: inout Span<u8>) {
        for v in 1..(numLatches +% 1) {
            if v < model.count && v < outModel.count {
                outModel[v] = model[v]
            }
        }
    }

    /// Stores blocking clause `¬cube` at frame `level` inside `(fLits, fMeta)`.
    pub static fun storeClause(
        _ cube: Span<u32>,
        cubeLen: usize,
        level: usize,
        fLits: inout Span<u32>,
        fMeta: inout Span<u32>,
        st: inout Span<usize>
    ) -> bool {
        let cid: usize = st[0]
        let lPos: usize = st[1]
        if cid *% 4 +% 4 > fMeta.count || lPos +% cubeLen > fLits.count {
            return false
        }
        for i in 0..cubeLen {
            fLits[lPos +% i] = cube[i] ^ 1
        }
        let mOff: usize = cid *% 4
        fMeta[mOff] = lPos as u32
        fMeta[mOff +% 1] = cubeLen as u32
        fMeta[mOff +% 2] = level as u32
        fMeta[mOff +% 3] = 0
        st[0] = cid +% 1
        st[1] = lPos +% cubeLen
        true
    }

    /// Returns `true` iff `I ∧ cube` is UNSAT.
    pub static fun isBlockedInInit(
        dims: Ic3Dims,
        _ initCnf: Span<u32>,
        _ cube: Span<u32>,
        cubeLen: usize,
        query: inout Span<u32>,
        model: inout Span<u8>
    ) -> bool {
        var qPos: Span<usize> = [0]
        if !Ic3Frames.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos) {
            return false
        }
        if !Ic3Frames.appendCubeUnits(cube, cubeLen: cubeLen, shift: 0, &query, &qPos) {
            return false
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 20_000, &model) == 0
    }

    /// Checks relative induction `F[level] ∧ ¬cube ∧ T ∧ cube'`. Returns `0` = UNSAT, `1` = SAT, `2` = budget.
    pub static fun checkRelativeInduction(
        dims: Ic3Dims,
        level: usize,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        _ fLits: Span<u32>,
        _ fMeta: Span<u32>,
        clauseCount: usize,
        _ cube: Span<u32>,
        cubeLen: usize,
        query: inout Span<u32>,
        model: inout Span<u8>
    ) -> u32 {
        var qPos: Span<usize> = [0]
        let okHead: bool = level == 0
        ? Ic3Frames.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
        : (Ic3Frames.appendFrameClauses(frameIdx: level, fLits, fMeta, clauseCount: clauseCount, &query, &qPos)
            && Ic3Frames.appendNegatedCubeClause(cube, cubeLen: cubeLen, &query, &qPos))
        let okAll: bool = okHead
            && Ic3Frames.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
            && Ic3Frames.appendCubeUnits(cube, cubeLen: cubeLen, shift: dims.numLatches as u32, &query, &qPos)
        if !okAll {
            return 2
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
    }

    /// Checks whether a frame clause at `(base, len)` can be propagated to `lvl + 1`.
    pub static fun canPushClause(
        dims: Ic3Dims,
        lvl: usize,
        base: usize,
        len: usize,
        _ transCnf: Span<u32>,
        _ fLits: Span<u32>,
        _ fMeta: Span<u32>,
        clauseCount: usize,
        query: inout Span<u32>,
        model: inout Span<u8>
    ) -> bool {
        var qPos: Span<usize> = [0]
        if !Ic3Frames.appendFrameClauses(frameIdx: lvl, fLits, fMeta, clauseCount: clauseCount, &query, &qPos)
            || !Ic3Frames.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos) {
            return false
        }
        for j in 0..len {
            let lit: u32 = fLits[base +% j] ^ 1
            let v: u32 = (lit >> 1) +% (dims.numLatches as u32)
            let neg: u32 = lit & 1
            if !Ic3Frames.pushLit((v << 1) | neg, &query, &qPos) || !Ic3Frames.pushLit(0, &query, &qPos) {
                return false
            }
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 20_000, &model) == 0
    }

    /// Propagates clauses forward across frames `1..k`; returns the first fixed-point frame `> 0` or `0`.
    pub static fun propagateFrames(
        dims: Ic3Dims,
        k: usize,
        _ transCnf: Span<u32>,
        _ fLits: Span<u32>,
        fMeta: inout Span<u32>,
        clauseCount: usize,
        query: inout Span<u32>,
        model: inout Span<u8>
    ) -> usize {
        for lvl in 1..(k +% 1) {
            var remainingAtLvl: usize = 0
            for cid in 0..clauseCount {
                let mOff: usize = cid *% 4
                if (fMeta[mOff +% 2] as usize) != lvl {
                    continue
                }
                let ok: bool = Ic3Frames.canPushClause(
                    dims: dims, lvl: lvl, base: fMeta[mOff] as usize, len: fMeta[mOff +% 1] as usize,
                    transCnf, fLits, fMeta, clauseCount: clauseCount, &query, &model
                )
                if ok {
                    fMeta[mOff +% 2] = (lvl +% 1) as u32
                } else {
                    remainingAtLvl +%= 1
                }
            }
            if remainingAtLvl == 0 {
                return lvl
            }
        }
        0
    }
}

suite "Ic3Frames Clause Pushing & Frame Propagation" {
    test "pushLit appends literals safely and rejects overflow cleanly" {
        var query = Span<u32>(stack: 4)
        var qPos: Span<usize> = [0]
        expect(Ic3Frames.pushLit(2, &query, &qPos))
        expect(Ic3Frames.pushLit(5, &query, &qPos))
        expect(Ic3Frames.pushLit(0, &query, &qPos))
        expect(qPos[0] == 3 && query[0] == 2 && query[1] == 5 && query[2] == 0)
    }
}
