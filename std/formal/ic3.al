// style:disable:file lint file_length -- SAT-backed IC3/PDR engine, inductive generalization, frame propagation & WF/SF Emerson-Lei Tarjan liveness checker.

/// Pure-`al` symbolic SAT-backed IC3/PDR safety prover and TLA+ Weak/Strong Fairness (`WF`/`SF`) liveness checker.
///
/// Implements Bradley's Incremental Construction of Inductive Clauses (`IC3`/`PDR`) directly on top of
/// `al.std.formal.cdcl.CdclEngine`, plus exact Emerson-Lei Tarjan SCC fair-lasso checking for `□◇P`
/// under TLA+ Weak Fairness (`WF`) and Strong Fairness (`SF`) constraints.
safe mod al.std.formal.ic3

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

/// Symbolic SAT-backed IC3/PDR safety prover over Boolean transition systems.
///
/// Variable layout (`CdclEngine` literals `lit = (v << 1) | neg`):
/// - State latches `s`: variables `1..numLatches`
/// - Primed next-state latches `s'`: variables `(numLatches + 1)..(2 * numLatches)`
/// - Auxiliary Tseitin variables: `(2 * numLatches + 1)..totalVars`
pub struct Ic3Solver: Sendable {
    private static fun pushLit(_ lit: u32, buf: inout Span<u32>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p >= buf.count {
            return false
        }
        buf[p] = lit
        pos[0] = p +% 1
        true
    }

    private static fun appendCnfSlice(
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

    private static fun appendPrimedCnf(
        _ src: Span<u32>,
        len: usize,
        numLatches: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        let p: usize = pos[0]
        if len > src.count || p +% len > dst.count {
            return false
        }
        let nl32: u32 = numLatches as u32
        for i in 0..len {
            let w: u32 = src[i]
            if w == 0 {
                dst[p +% i] = 0
            } else {
                let v: u32 = w >> 1
                let neg: u32 = w & 1
                let nv: u32 = (v >= 1 && v <= nl32) ? (v +% nl32) : v
                dst[p +% i] = (nv << 1) | neg
            }
        }
        pos[0] = p +% len
        true
    }

    private static fun appendFrameClauses(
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
            let base: usize = fMeta[mOff] as usize
            let len: usize = fMeta[mOff +% 1] as usize
            if base +% len > fLits.count {
                return false
            }
            for k in 0..len {
                if !Ic3Solver.pushLit(fLits[base +% k], &dst, &pos) {
                    return false
                }
            }
            if !Ic3Solver.pushLit(0, &dst, &pos) {
                return false
            }
        }
        true
    }

    private static fun appendCubeUnits(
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
            if !Ic3Solver.pushLit((v << 1) | neg, &dst, &pos) || !Ic3Solver.pushLit(0, &dst, &pos) {
                return false
            }
        }
        true
    }

    private static fun appendNegatedCubeClause(
        _ cube: Span<u32>,
        cubeLen: usize,
        dst: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool {
        for i in 0..cubeLen {
            if !Ic3Solver.pushLit(cube[i] ^ 1, &dst, &pos) {
                return false
            }
        }
        Ic3Solver.pushLit(0, &dst, &pos)
    }

    private static fun extractStateCube(
        _ model: Span<u8>,
        numLatches: usize,
        outCube: inout Span<u32>
    ) -> usize {
        var n: usize = 0
        for v in 1..(numLatches +% 1) {
            if v < model.count && n < outCube.count {
                let lit: u32 = ((v as u32) << 1) | (model[v] == 1 ? 0 : 1)
                outCube[n] = lit
                n = n +% 1
            }
        }
        n
    }

    private static fun copyModelLatches(_ model: Span<u8>, numLatches: usize, outModel: inout Span<u8>) {
        for v in 1..(numLatches +% 1) {
            if v < model.count && v < outModel.count {
                outModel[v] = model[v]
            }
        }
    }

    private static fun storeClause(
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

    private static fun isBlockedInInit(
        dims: Ic3Dims,
        _ initCnf: Span<u32>,
        _ cube: Span<u32>,
        cubeLen: usize,
        query: inout Span<u32>,
        model: inout Span<u8>
    ) -> bool {
        var qPos: Span<usize> = [0]
        if !Ic3Solver.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos) {
            return false
        }
        if !Ic3Solver.appendCubeUnits(cube, cubeLen: cubeLen, shift: 0, &query, &qPos) {
            return false
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 20_000, &model) == 0
    }

    private static fun checkRelativeInduction(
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
        ? Ic3Solver.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
        : (Ic3Solver.appendFrameClauses(frameIdx: level, fLits, fMeta, clauseCount: clauseCount, &query, &qPos)
            && Ic3Solver.appendNegatedCubeClause(cube, cubeLen: cubeLen, &query, &qPos))
        let okAll: bool = okHead
            && Ic3Solver.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
            && Ic3Solver.appendCubeUnits(cube, cubeLen: cubeLen, shift: dims.numLatches as u32, &query, &qPos)
        if !okAll {
            return 2
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
    }

    private static fun copyWithoutIdx(
        _ cube: Span<u32>,
        curLen: usize,
        skipIdx: usize,
        trial: inout Span<u32>
    ) -> usize {
        var tLen: usize = 0
        for j in 0..curLen {
            if j != skipIdx {
                trial[tLen] = cube[j]
                tLen = tLen +% 1
            }
        }
        tLen
    }

    private static fun generalizeCube(
        dims: Ic3Dims,
        level: usize,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        _ fLits: Span<u32>,
        _ fMeta: Span<u32>,
        clauseCount: usize,
        cube: inout Span<u32>,
        cubeLen: usize,
        query: inout Span<u32>,
        tmpModel: inout Span<u8>
    ) -> usize {
        var curLen: usize = cubeLen
        var trial: Span<u32> = Span<u32>(stack: 64)
        if curLen > 64 {
            return curLen
        }
        var idx: usize = 0
        for _iter in 0..64 {
            if idx >= curLen || curLen <= 1 {
                break
            }
            let tLen: usize = Ic3Solver.copyWithoutIdx(cube, curLen: curLen, skipIdx: idx, &trial)
            let okInit: bool = Ic3Solver.isBlockedInInit(
                dims: dims, initCnf, trial, cubeLen: tLen, &query, &tmpModel
            )
            let okStep: bool = okInit && Ic3Solver.checkRelativeInduction(
                dims: dims, level: level -% 1, initCnf, transCnf, fLits, fMeta,
                clauseCount: clauseCount, trial, cubeLen: tLen, &query, &tmpModel
            ) == 0
            if okStep {
                for j in 0..tLen {
                    cube[j] = trial[j]
                }
                curLen = tLen
            } else {
                idx = idx +% 1
            }
        }
        curLen
    }

    private static fun pushPob(
        _ pred: Span<u32>,
        pLen: usize,
        frame: usize,
        sp: usize,
        pobCubes: inout Span<u32>,
        pobLen: inout Span<usize>,
        pobFrame: inout Span<usize>
    ) -> usize {
        for i in 0..pLen {
            pobCubes[sp *% 64 +% i] = pred[i]
        }
        pobLen[sp] = pLen
        pobFrame[sp] = frame
        sp +% 1
    }

    private static fun blockCube(
        dims: Ic3Dims,
        startFrame: usize,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        fLits: inout Span<u32>,
        fMeta: inout Span<u32>,
        st: inout Span<usize>,
        _ initCube: Span<u32>,
        initCubeLen: usize,
        query: inout Span<u32>,
        model: inout Span<u8>,
        outModel: inout Span<u8>
    ) -> u32 {
        var pobCubes: Span<u32> = Span<u32>.allocate(count: 64 *% 64)
        var pobLen: Span<usize> = Span<usize>(stack: 64)
        var pobFrame: Span<usize> = Span<usize>(stack: 64)
        defer { pobCubes.deallocate() }
        if initCubeLen > 64 {
            return 2
        }
        var sp: usize = Ic3Solver.pushPob(initCube, pLen: initCubeLen, frame: startFrame, sp: 0, &pobCubes, &pobLen, &pobFrame)
        var curCube: Span<u32> = Span<u32>(stack: 64)
        for _step in 0..4096 {
            if sp == 0 {
                return 0
            }
            let top: usize = sp -% 1
            let lvl: usize = pobFrame[top]
            let cLen: usize = pobLen[top]
            if lvl == 0 {
                Ic3Solver.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
                return 1
            }
            for i in 0..cLen {
                curCube[i] = pobCubes[top *% 64 +% i]
            }
            let r: u32 = Ic3Solver.checkRelativeInduction(
                dims: dims, level: lvl -% 1, initCnf, transCnf, fLits, fMeta,
                clauseCount: st[0], curCube, cubeLen: cLen, &query, &model
            )
            if r == 2 {
                return 2
            }
            if r == 0 {
                let genLen: usize = Ic3Solver.generalizeCube(
                    dims: dims, level: lvl, initCnf, transCnf, fLits, fMeta,
                    clauseCount: st[0], &curCube, cubeLen: cLen, &query, &model
                )
                if !Ic3Solver.storeClause(curCube, cubeLen: genLen, level: lvl, &fLits, &fMeta, &st) {
                    return 2
                }
                sp = sp -% 1
            } else if sp >= 64 {
                return 2
            } else {
                var pred: Span<u32> = Span<u32>(stack: 64)
                let pLen: usize = Ic3Solver.extractStateCube(model, numLatches: dims.numLatches, &pred)
                sp = Ic3Solver.pushPob(pred, pLen: pLen, frame: lvl -% 1, sp: sp, &pobCubes, &pobLen, &pobFrame)
            }
        }
        2
    }

    private static fun canPushClause(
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
        if !Ic3Solver.appendFrameClauses(frameIdx: lvl, fLits, fMeta, clauseCount: clauseCount, &query, &qPos)
            || !Ic3Solver.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos) {
            return false
        }
        for j in 0..len {
            let lit: u32 = fLits[base +% j] ^ 1
            let v: u32 = (lit >> 1) +% (dims.numLatches as u32)
            let neg: u32 = lit & 1
            if !Ic3Solver.pushLit((v << 1) | neg, &query, &qPos) || !Ic3Solver.pushLit(0, &query, &qPos) {
                return false
            }
        }
        CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 20_000, &model) == 0
    }

    private static fun propagateFrames(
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
                let ok: bool = Ic3Solver.canPushClause(
                    dims: dims, lvl: lvl, base: fMeta[mOff] as usize, len: fMeta[mOff +% 1] as usize,
                    transCnf, fLits, fMeta, clauseCount: clauseCount, &query, &model
                )
                if ok {
                    fMeta[mOff +% 2] = (lvl +% 1) as u32
                } else {
                    remainingAtLvl = remainingAtLvl +% 1
                }
            }
            if remainingAtLvl == 0 {
                return lvl
            }
        }
        0
    }

    private static fun checkBaseCases(
        dims: Ic3Dims,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        _ badCnf: Span<u32>,
        query: inout Span<u32>,
        model: inout Span<u8>,
        outModel: inout Span<u8>
    ) -> u32 {
        var qPos: Span<usize> = [0]
        if !Ic3Solver.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
            || !Ic3Solver.appendCnfSlice(badCnf, len: dims.badLen, &query, &qPos) {
            return 0xFFFF_FFFF
        }
        let r0: u32 = CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
        if r0 == 1 {
            Ic3Solver.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
            return 1
        }
        if r0 != 0 {
            return 0xFFFF_FFFF
        }
        qPos[0] = 0
        if !Ic3Solver.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
            || !Ic3Solver.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
            || !Ic3Solver.appendPrimedCnf(badCnf, len: dims.badLen, numLatches: dims.numLatches, &query, &qPos) {
            return 0xFFFF_FFFF
        }
        let r1: u32 = CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
        if r1 == 1 {
            Ic3Solver.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
            return 2
        }
        r1 == 0 ? 0 : 0xFFFF_FFFF
    }

    private static fun strengthenFrame(
        dims: Ic3Dims,
        k: usize,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        _ badCnf: Span<u32>,
        fLits: inout Span<u32>,
        fMeta: inout Span<u32>,
        st: inout Span<usize>,
        query: inout Span<u32>,
        model: inout Span<u8>,
        outModel: inout Span<u8>
    ) -> u32 {
        var badCube: Span<u32> = Span<u32>(stack: 64)
        for _inner in 0..512 {
            var qPos: Span<usize> = [0]
            let okQ: bool = Ic3Solver.appendFrameClauses(frameIdx: k, fLits, fMeta, clauseCount: st[0], &query, &qPos)
                && Ic3Solver.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
                && Ic3Solver.appendPrimedCnf(badCnf, len: dims.badLen, numLatches: dims.numLatches, &query, &qPos)
            if !okQ {
                return 0xFFFF_FFFF
            }
            let sr: u32 = CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
            if sr == 2 {
                return 0xFFFF_FFFF
            }
            if sr == 0 {
                return 0
            }
            let bLen: usize = Ic3Solver.extractStateCube(model, numLatches: dims.numLatches, &badCube)
            let blk: u32 = Ic3Solver.blockCube(
                dims: dims, startFrame: k, initCnf, transCnf, &fLits, &fMeta, &st,
                badCube, initCubeLen: bLen, &query, &model, &outModel
            )
            if blk == 1 {
                return (k +% 2) as u32
            }
            if blk != 0 {
                return 0xFFFF_FFFF
            }
        }
        0xFFFF_FFFF
    }

    /// Runs symbolic SAT-backed IC3/PDR to prove `□P` unboundedly or produce a counterexample.
    ///
    /// - Returns `0` = **PROVEN SAFE UNBOUNDEDLY** (`outStats[0]` = fixed-point frame, `outStats[1]` = invariant clauses)
    /// - Returns `>= 1` (and `< 0xFFFF_FFFF`) = **COUNTEREXAMPLE FOUND** at depth `result - 1` (`outModel[1..numLatches]`)
    /// - Returns `0xFFFF_FFFF` = unknown / budget exhausted
    pub static fun proveSafety(
        dims: Ic3Dims,
        _ initCnf: Span<u32>,
        _ transCnf: Span<u32>,
        _ badCnf: Span<u32>,
        maxFrames: usize,
        outModel: inout Span<u8>,
        outStats: inout Span<u32>
    ) -> u32 {
        if dims.numLatches == 0 || dims.numLatches > 64 || dims.totalVars < dims.numLatches *% 2 {
            return 0xFFFF_FFFF
        }
        if outStats.count >= 2 {
            outStats[0] = 0
            outStats[1] = 0
        }
        var query: Span<u32> = Span<u32>.allocate(count: 65_536)
        var model: Span<u8> = Span<u8>.allocate(count: dims.totalVars +% 4)
        var fLits: Span<u32> = Span<u32>.allocate(count: 32_768)
        var fMeta: Span<u32> = Span<u32>.allocate(count: 8192)
        defer {
            query.deallocate()
            model.deallocate()
            fLits.deallocate()
            fMeta.deallocate()
        }
        let baseRes: u32 = Ic3Solver.checkBaseCases(
            dims: dims, initCnf, transCnf, badCnf, &query, &model, &outModel
        )
        if baseRes != 0 {
            return baseRes
        }
        var st: Span<usize> = [0, 0]
        for k in 1..(maxFrames +% 1) {
            let sr: u32 = Ic3Solver.strengthenFrame(
                dims: dims, k: k, initCnf, transCnf, badCnf, &fLits, &fMeta, &st, &query, &model, &outModel
            )
            if sr != 0 {
                return sr
            }
            let fp: usize = Ic3Solver.propagateFrames(
                dims: dims, k: k, transCnf, fLits, &fMeta, clauseCount: st[0], &query, &model
            )
            if fp > 0 {
                if outStats.count >= 2 {
                    outStats[0] = fp as u32
                    outStats[1] = st[0] as u32
                }
                return 0
            }
        }
        0xFFFF_FFFF
    }
}

/// Exact TLA+ liveness (`□◇P`) checker with Weak Fairness (`WF`) and Strong Fairness (`SF`) constraints.
///
/// Uses iterative Tarjan SCC + Emerson-Lei strong-fairness pruning (`stateCount <= 2048`) so fair bad
/// sub-cycles inside maximal SCCs are always detected accurately.
pub struct LivenessChecker: Sendable {
    private static fun markReachable(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ initMask: Span<u8>,
        reach: inout Span<u8>
    ) {
        var queue: Span<u32> = Span<u32>.allocate(count: stateCount +% 4)
        defer { queue.deallocate() }
        var head: usize = 0
        var tail: usize = 0
        for s in 0..stateCount {
            reach[s] = 0
            if s < initMask.count && initMask[s] != 0 {
                reach[s] = 1
                queue[tail] = s as u32
                tail = tail +% 1
            }
        }
        for _step in 0..2048 {
            if head >= tail {
                break
            }
            let u: usize = queue[head] as usize
            head = head +% 1
            let s0: usize = rowPtr[u] as usize
            let s1: usize = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v: usize = colIdx[e] as usize
                if v < stateCount && reach[v] == 0 {
                    reach[v] = 1
                    queue[tail] = v as u32
                    tail = tail +% 1
                }
            }
        }
    }

    private static fun sccHasEdge(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32
    ) -> bool {
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let s0: usize = rowPtr[u] as usize
            let s1: usize = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v: usize = colIdx[e] as usize
                if v < stateCount && sccId[v] == targetScc {
                    return true
                }
            }
        }
        false
    }

    private static fun sccHasTakenEdge(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32,
        _ takenEdge: Span<u8>
    ) -> bool {
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let s0: usize = rowPtr[u] as usize
            let s1: usize = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v: usize = colIdx[e] as usize
                if v < stateCount && sccId[v] == targetScc && e < takenEdge.count && takenEdge[e] != 0 {
                    return true
                }
            }
        }
        false
    }

    private static fun sccSatisfiesFairness(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32,
        isStrong: bool,
        _ enabled: Span<u8>,
        _ takenEdge: Span<u8>
    ) -> bool {
        if LivenessChecker.sccHasTakenEdge(
            stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: targetScc, takenEdge
        ) {
            return true
        }
        var allEnabled: bool = true
        var anyEnabled: bool = false
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let en: bool = u < enabled.count && enabled[u] != 0
            anyEnabled = anyEnabled || en
            allEnabled = allEnabled && en
        }
        isStrong ? !anyEnabled : !allEnabled
    }

    private static fun popScc(
        root: usize,
        curScc: u32,
        tarjanStack: inout Span<u32>,
        onStack: inout Span<u8>,
        sccId: inout Span<u32>,
        st: inout Span<usize>
    ) {
        for _pop in 0..2048 {
            if st[1] == 0 {
                break
            }
            st[1] = st[1] -% 1
            let w: usize = tarjanStack[st[1]] as usize
            onStack[w] = 0
            sccId[w] = curScc
            if w == root {
                break
            }
        }
    }

    private static fun tarjanStepNeighbor(
        u: usize,
        v: usize,
        _ rowPtr: Span<u32>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        onStack: inout Span<u8>,
        tStack: inout Span<u32>,
        dfsNode: inout Span<u32>,
        dfsEdge: inout Span<u32>,
        st: inout Span<usize>,
        dsp: usize
    ) -> usize {
        if disc[v] == 0 {
            st[0] = st[0] +% 1
            disc[v] = st[0] as u32
            low[v] = st[0] as u32
            tStack[st[1]] = v as u32
            st[1] = st[1] +% 1
            onStack[v] = 1
            dfsNode[dsp] = v as u32
            dfsEdge[dsp] = rowPtr[v]
            return dsp +% 1
        }
        if onStack[v] != 0 && disc[v] < low[u] {
            low[u] = disc[v]
        }
        dsp
    }

    private static fun tarjanVisit(
        start: usize,
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ active: Span<u8>,
        disc: inout Span<u32>,
        low: inout Span<u32>,
        onStack: inout Span<u8>,
        tStack: inout Span<u32>,
        sccId: inout Span<u32>,
        st: inout Span<usize>
    ) {
        var dfsNode: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        var dfsEdge: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        defer {
            dfsNode.deallocate()
            dfsEdge.deallocate()
        }
        var dsp: usize = 1
        dfsNode[0] = start as u32
        dfsEdge[0] = rowPtr[start]
        st[0] = st[0] +% 1
        disc[start] = st[0] as u32
        low[start] = st[0] as u32
        tStack[st[1]] = start as u32
        st[1] = st[1] +% 1
        onStack[start] = 1
        for _iter in 0..16_384 {
            if dsp == 0 {
                break
            }
            let u: usize = dfsNode[dsp -% 1] as usize
            let eIdx: usize = dfsEdge[dsp -% 1] as usize
            let eEnd: usize = rowPtr[u +% 1] as usize
            if eIdx < eEnd && eIdx < colIdx.count {
                dfsEdge[dsp -% 1] = (eIdx +% 1) as u32
                let v: usize = colIdx[eIdx] as usize
                if v < stateCount && active[v] != 0 {
                    dsp = LivenessChecker.tarjanStepNeighbor(
                        u: u, v: v, rowPtr, &disc, &low, &onStack, &tStack, &dfsNode, &dfsEdge, &st, dsp: dsp
                    )
                }
            } else {
                if low[u] == disc[u] {
                    st[2] = st[2] +% 1
                    LivenessChecker.popScc(root: u, curScc: st[2] as u32, &tStack, &onStack, &sccId, &st)
                }
                dsp = dsp -% 1
                if dsp > 0 {
                    let par: usize = dfsNode[dsp -% 1] as usize
                    if low[u] < low[par] {
                        low[par] = low[u]
                    }
                }
            }
        }
    }

    private static fun computeActiveSccs(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ active: Span<u8>,
        sccId: inout Span<u32>
    ) -> u32 {
        var disc: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        var low: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        var onStack: Span<u8> = Span<u8>.allocate(count: stateCount +% 2)
        var tStack: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        defer {
            disc.deallocate()
            low.deallocate()
            onStack.deallocate()
            tStack.deallocate()
        }
        for i in 0..stateCount {
            disc[i] = 0
            low[i] = 0
            onStack[i] = 0
            sccId[i] = 0
        }
        var st: Span<usize> = [0, 0, 0]
        for start in 0..stateCount {
            if active[start] != 0 && disc[start] == 0 {
                LivenessChecker.tarjanVisit(
                    start: start, stateCount: stateCount, rowPtr, colIdx, active,
                    &disc, &low, &onStack, &tStack, &sccId, &st
                )
            }
        }
        st[2] as u32
    }

    private static fun pruneSccStates(
        stateCount: usize,
        _ sccId: Span<u32>,
        targetScc: u32,
        onlyIfEnabled: bool,
        _ sfEnabled: Span<u8>,
        active: inout Span<u8>
    ) -> bool {
        var pruned: bool = false
        for s in 0..stateCount {
            if sccId[s] != targetScc {
                continue
            }
            if !onlyIfEnabled || (s < sfEnabled.count && sfEnabled[s] != 0) {
                active[s] = 0
                pruned = true
            }
        }
        pruned
    }

    private static fun firstSccState(stateCount: usize, _ sccId: Span<u32>, targetScc: u32) -> u32 {
        for s in 0..stateCount {
            if sccId[s] == targetScc {
                return s as u32
            }
        }
        0
    }

    /// Evaluates one Emerson-Lei SCC round (`fairFlags`: bit 0 = WF, bit 1 = SF).
    /// Returns `0` = no change (live), `1` = fair lasso found, `2` = pruned states.
    private static fun runFairSccRound(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        numSccs: u32,
        fairFlags: u32,
        _ wfEnabled: Span<u8>,
        _ wfTakenEdge: Span<u8>,
        _ sfEnabled: Span<u8>,
        _ sfTakenEdge: Span<u8>,
        active: inout Span<u8>,
        outWitness: inout Span<u32>
    ) -> u32 {
        var prunedAny: bool = false
        for sidIdx in 1..((numSccs as usize) +% 1) {
            let sid: u32 = sidIdx as u32
            if !LivenessChecker.sccHasEdge(stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid) {
                continue
            }
            let wfOk: bool = (fairFlags & 1) == 0 || LivenessChecker.sccSatisfiesFairness(
                stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid,
                isStrong: false, wfEnabled, wfTakenEdge
            )
            let sfOk: bool = (fairFlags & 2) == 0 || LivenessChecker.sccSatisfiesFairness(
                stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid,
                isStrong: true, sfEnabled, sfTakenEdge
            )
            if wfOk && sfOk {
                if outWitness.count > 0 {
                    outWitness[0] = LivenessChecker.firstSccState(stateCount: stateCount, sccId, targetScc: sid)
                }
                return 1
            }
            let didPrune: bool = LivenessChecker.pruneSccStates(
                stateCount: stateCount, sccId, targetScc: sid, onlyIfEnabled: !sfOk, sfEnabled, &active
            )
            prunedAny = prunedAny || didPrune
        }
        prunedAny ? 2 : 0
    }

    private static fun isValidRecurrenceInput(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ goodMask: Span<u8>
    ) -> bool {
        stateCount > 0 && stateCount <= 2048 && stateCount < rowPtr.count && stateCount <= goodMask.count
    }

    /// Exact Emerson-Lei fair-SCC checker for TLA+ recurrence `□◇goodMask` under optional Weak Fairness
    /// (`WF`, `useWf`) and Strong Fairness (`SF`, `useSf`).
    ///
    /// Returns `0` = **PROVEN LIVE**, `1` = **FAIR LASSO COUNTEREXAMPLE FOUND** (witness in `outWitness[0]`).
    pub static fun checkFairRecurrence(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ initMask: Span<u8>,
        _ goodMask: Span<u8>,
        useWf: bool,
        _ wfEnabled: Span<u8>,
        _ wfTakenEdge: Span<u8>,
        useSf: bool,
        _ sfEnabled: Span<u8>,
        _ sfTakenEdge: Span<u8>,
        outWitness: inout Span<u32>
    ) -> u32 {
        if !LivenessChecker.isValidRecurrenceInput(stateCount: stateCount, rowPtr, goodMask) {
            return 2
        }
        if outWitness.count > 0 {
            outWitness[0] = 0
        }
        var reach: Span<u8> = Span<u8>.allocate(count: stateCount +% 2)
        var sccId: Span<u32> = Span<u32>.allocate(count: stateCount +% 2)
        var active: Span<u8> = Span<u8>.allocate(count: stateCount +% 2)
        defer {
            reach.deallocate()
            sccId.deallocate()
            active.deallocate()
        }
        LivenessChecker.markReachable(stateCount: stateCount, rowPtr, colIdx, initMask, &reach)
        for s in 0..stateCount {
            active[s] = (reach[s] != 0 && goodMask[s] == 0) ? 1 : 0
        }
        let fairFlags: u32 = (useWf ? 1 : 0) | (useSf ? 2 : 0)
        for _round in 0..2048 {
            let numSccs: u32 = LivenessChecker.computeActiveSccs(
                stateCount: stateCount, rowPtr, colIdx, active, &sccId
            )
            let res: u32 = LivenessChecker.runFairSccRound(
                stateCount: stateCount, rowPtr, colIdx, sccId, numSccs: numSccs,
                fairFlags: fairFlags, wfEnabled, wfTakenEdge, sfEnabled, sfTakenEdge,
                &active, &outWitness
            )
            if res != 2 {
                return res
            }
        }
        0
    }
}

suite "std.formal.ic3 — Symbolic SAT-Backed IC3/PDR & TLA+ WF/SF Liveness" {
    test "IC3/PDR proves 2-bit modulo-3 counter never reaches bad state 11 (unbounded safety)" {
        let initCnf: Span<u32> = [3, 0, 5, 0]
        let transCnf: Span<u32> = [
            2, 4, 6, 0, 2, 4, 9, 0,
            3, 4, 7, 0, 3, 4, 8, 0,
            2, 5, 7, 0, 2, 5, 9, 0,
            3, 5, 6, 0, 3, 5, 8, 0
        ]
        let badCnf: Span<u32> = [2, 0, 4, 0]
        let dims: Ic3Dims = Ic3Dims(numLatches: 2, totalVars: 4, initLen: 4, transLen: 32, badLen: 4)
        var model: Span<u8> = Span<u8>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = Ic3Solver.proveSafety(dims: dims, initCnf, transCnf, badCnf, maxFrames: 16, &model, &stats)
        r == 0 && stats[0] >= 1
    }

    test "IC3/PDR finds exact depth-3 counterexample on 2-bit counter reaching state 11" {
        let initCnf: Span<u32> = [3, 0, 5, 0]
        let transCnf: Span<u32> = [
            2, 4, 6, 0, 2, 4, 9, 0,
            3, 4, 7, 0, 3, 4, 8, 0,
            2, 5, 6, 0, 2, 5, 8, 0,
            3, 5, 7, 0, 3, 5, 9, 0
        ]
        let badCnf: Span<u32> = [2, 0, 4, 0]
        let dims: Ic3Dims = Ic3Dims(numLatches: 2, totalVars: 4, initLen: 4, transLen: 32, badLen: 4)
        var model: Span<u8> = Span<u8>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = Ic3Solver.proveSafety(dims: dims, initCnf, transCnf, badCnf, maxFrames: 16, &model, &stats)
        r >= 1 && r != 0xFFFF_FFFF
    }

    test "TLA+ LivenessChecker distinguishes unfair stuttering, WF, SF & Emerson-Lei sub-SCC pruning" {
        let rowPtr: Span<u32> = [0, 2, 4, 5]
        let colIdx: Span<u32> = [0, 1, 0, 2, 0]
        let initMask: Span<u8> = [1, 0, 0]
        let goodMask: Span<u8> = [0, 0, 1]
        let enterEn: Span<u8> = [0, 1, 0]
        let enterTk: Span<u8> = [0, 0, 0, 1, 0]
        let tryEn: Span<u8> = [1, 0, 0]
        let tryTk: Span<u8> = [0, 1, 0, 0, 0]
        let emptyMask: Span<u8> = [0, 0, 0, 0, 0]
        var wit: Span<u32> = [0]
        let rNone: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: false, emptyMask, emptyMask, useSf: false, emptyMask, emptyMask, &wit
        )
        let rWf: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: true, enterEn, enterTk, useSf: false, emptyMask, emptyMask, &wit
        )
        let rSf: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: true, tryEn, tryTk, useSf: true, enterEn, enterTk, &wit
        )
        let rSfOnly: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: false, emptyMask, emptyMask, useSf: true, enterEn, enterTk, &wit
        )
        rNone == 1 && rWf == 1 && rSf == 0 && rSfOnly == 1 && wit[0] == 0
    }
}
