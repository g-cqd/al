/// Pure-`al` symbolic SAT-backed IC3/PDR safety prover (`std/formal/ic3.al`).
///
/// Implements Bradley's Incremental Construction of Inductive Clauses (`IC3`/`PDR`) on top of
/// `al.std.formal.cdcl.CdclEngine` and `al.std.formal.ic3_frames.Ic3Frames`.
safe mod al.std.formal.ic3

use al.std.formal.cdcl
use al.std.formal.ic3_frames

/// Symbolic SAT-backed IC3/PDR safety prover over Boolean transition systems.
pub struct Ic3Solver: Sendable {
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
            let okInit: bool = Ic3Frames.isBlockedInInit(
                dims: dims, initCnf, trial, cubeLen: tLen, &query, &tmpModel
            )
            let okStep: bool = okInit && Ic3Frames.checkRelativeInduction(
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
                Ic3Frames.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
                return 1
            }
            for i in 0..cLen {
                curCube[i] = pobCubes[top *% 64 +% i]
            }
            let r: u32 = Ic3Frames.checkRelativeInduction(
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
                if !Ic3Frames.storeClause(curCube, cubeLen: genLen, level: lvl, &fLits, &fMeta, &st) {
                    return 2
                }
                sp = sp -% 1
            } else if sp >= 64 {
                return 2
            } else {
                var pred: Span<u32> = Span<u32>(stack: 64)
                let pLen: usize = Ic3Frames.extractStateCube(model, numLatches: dims.numLatches, &pred)
                sp = Ic3Solver.pushPob(pred, pLen: pLen, frame: lvl -% 1, sp: sp, &pobCubes, &pobLen, &pobFrame)
            }
        }
        2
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
        if !Ic3Frames.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
            || !Ic3Frames.appendCnfSlice(badCnf, len: dims.badLen, &query, &qPos) {
            return 0xFFFF_FFFF
        }
        let r0: u32 = CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
        if r0 == 1 {
            Ic3Frames.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
            return 1
        }
        if r0 != 0 {
            return 0xFFFF_FFFF
        }
        qPos[0] = 0
        if !Ic3Frames.appendCnfSlice(initCnf, len: dims.initLen, &query, &qPos)
            || !Ic3Frames.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
            || !Ic3Frames.appendPrimedCnf(badCnf, len: dims.badLen, numLatches: dims.numLatches, &query, &qPos) {
            return 0xFFFF_FFFF
        }
        let r1: u32 = CdclEngine.solve(query, cnfLen: qPos[0], numVars: dims.totalVars, maxConflicts: 40_000, &model)
        if r1 == 1 {
            Ic3Frames.copyModelLatches(model, numLatches: dims.numLatches, &outModel)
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
            let okQ: bool = Ic3Frames.appendFrameClauses(frameIdx: k, fLits, fMeta, clauseCount: st[0], &query, &qPos)
                && Ic3Frames.appendCnfSlice(transCnf, len: dims.transLen, &query, &qPos)
                && Ic3Frames.appendPrimedCnf(badCnf, len: dims.badLen, numLatches: dims.numLatches, &query, &qPos)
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
            let bLen: usize = Ic3Frames.extractStateCube(model, numLatches: dims.numLatches, &badCube)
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
            let fp: usize = Ic3Frames.propagateFrames(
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

suite "std.formal.ic3 — Symbolic SAT-Backed IC3/PDR Safety Prover" {
    test "IC3/PDR proves 2-bit modulo-3 counter never reaches bad state 11 and catches binary counter" {
        let initCnf: Span<u32> = [3, 0, 5, 0]
        let safeTrans: Span<u32> = [
            2, 4, 6, 0, 2, 4, 9, 0,
            3, 4, 7, 0, 3, 4, 8, 0,
            2, 5, 7, 0, 2, 5, 9, 0,
            3, 5, 6, 0, 3, 5, 8, 0
        ]
        let bugTrans: Span<u32> = [
            2, 4, 6, 0, 2, 4, 9, 0,
            3, 4, 7, 0, 3, 4, 8, 0,
            2, 5, 6, 0, 2, 5, 8, 0,
            3, 5, 7, 0, 3, 5, 9, 0
        ]
        let badCnf: Span<u32> = [2, 0, 4, 0]
        let dims: Ic3Dims = Ic3Dims(numLatches: 2, totalVars: 4, initLen: 4, transLen: 32, badLen: 4)
        var model: Span<u8> = Span<u8>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let rSafe: u32 = Ic3Solver.proveSafety(dims: dims, initCnf, safeTrans, badCnf, maxFrames: 16, &model, &stats)
        let rBug: u32 = Ic3Solver.proveSafety(dims: dims, initCnf, bugTrans, badCnf, maxFrames: 16, &model, &stats)
        expect(rSafe == 0)
        expect(rBug >= 1)
        expect(rBug != 0xFFFF_FFFF)
    }
}
