/// Pure-`al` incremental `push`/`pop` assertion stack and minimal UNSAT core (MUS) extractor.
safe mod al.std.formal.unsat_core

use al.std.formal.cdcl

/// Incremental `push`/`pop` assertion stack and minimal UNSAT core extractor over [[CdclEngine]].
pub struct IncrementalSat: Sendable {
    private static fun buildSubsetCnf(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        numAssertions: usize,
        _ active: Span<u8>,
        dst: inout Span<u32>
    ) -> usize {
        var pos: usize = 0
        for i in 0..numAssertions {
            if active[i] == 0 {
                continue
            }
            let s: usize = starts[i]
            let e: usize = ends[i]
            for k in s..e {
                if pos < dst.count {
                    dst[pos] = clauses[k]
                    pos = pos +% 1
                }
            }
        }
        pos
    }

    /// Checks whether the active assertions `0..activeCount-1` are satisfiable.
    /// Returns `0` = UNSAT, `1` = SAT, `2` = unknown/budget.
    pub static fun checkActive(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        outModel: inout Span<u8>
    ) -> u32 {
        var mask: Span<u8> = Span<u8>(stack: 128)
        if activeCount > 128 {
            return 2
        }
        for i in 0..activeCount {
            mask[i] = 1
        }
        var buf: Span<u32> = Span<u32>.allocate(count: 32_768)
        defer { buf.deallocate() }
        let len: usize = IncrementalSat.buildSubsetCnf(
            clauses, starts, ends, numAssertions: activeCount, mask, &buf
        )
        CdclEngine.solve(buf, cnfLen: len, numVars: numVars, maxConflicts: 40_000, &outModel)
    }

    private static fun fillMask(n: usize, val: u8, mask: inout Span<u8>) {
        for i in 0..n {
            mask[i] = val
        }
    }

    private static fun minimizeCore(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        buf: inout Span<u32>,
        model: inout Span<u8>,
        outCoreMask: inout Span<u8>
    ) -> usize {
        var coreSize: usize = activeCount
        for i in 0..activeCount {
            outCoreMask[i] = 0
            let subLen: usize = IncrementalSat.buildSubsetCnf(
                clauses, starts, ends, numAssertions: activeCount, outCoreMask, &buf
            )
            if CdclEngine.solve(buf, cnfLen: subLen, numVars: numVars, maxConflicts: 40_000, &model) == 0 {
                coreSize = coreSize -% 1
            } else {
                outCoreMask[i] = 1
            }
        }
        coreSize
    }

    /// Computes a **minimal UNSAT core (MUS)** of assertion indices from `0..activeCount-1`.
    /// Writes `1` into `outCoreMask[i]` iff assertion `i` is required for unsatisfiability, and returns
    /// the core size (`0` if the assertions are satisfiable!).
    pub static fun extractUnsatCore(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        outCoreMask: inout Span<u8>
    ) -> usize {
        if activeCount == 0 || activeCount > 128 || activeCount > outCoreMask.count {
            return 0
        }
        var buf: Span<u32> = Span<u32>.allocate(count: 32_768)
        var model: Span<u8> = Span<u8>.allocate(count: numVars +% 4)
        defer {
            buf.deallocate()
            model.deallocate()
        }
        IncrementalSat.fillMask(n: activeCount, val: 1, &outCoreMask)
        let fullLen: usize = IncrementalSat.buildSubsetCnf(
            clauses, starts, ends, numAssertions: activeCount, outCoreMask, &buf
        )
        if CdclEngine.solve(buf, cnfLen: fullLen, numVars: numVars, maxConflicts: 40_000, &model) != 0 {
            IncrementalSat.fillMask(n: activeCount, val: 0, &outCoreMask)
            return 0
        }
        IncrementalSat.minimizeCore(
            clauses, starts, ends, activeCount: activeCount, numVars: numVars, &buf, &model, &outCoreMask
        )
    }
}

suite "std.formal.unsat_core — Incremental SAT & Minimal UNSAT Core (MUS)" {
    test "push/pop and minimal UNSAT core isolates exact 2 conflicting assertions" {
        let clauses: Span<u32> = [2, 0, 4, 0, 3, 0, 6, 0]
        let starts: Span<usize> = [0, 2, 4, 6]
        let ends: Span<usize> = [2, 4, 6, 8]
        var model: Span<u8> = Span<u8>(stack: 8)
        let baseSat: u32 = IncrementalSat.checkActive(clauses, starts, ends, activeCount: 2, numVars: 3, &model)
        var core: Span<u8> = [0, 0, 0, 0]
        let coreSize: usize = IncrementalSat.extractUnsatCore(
            clauses, starts, ends, activeCount: 4, numVars: 3, &core
        )
        expect(baseSat == 1)
        expect(coreSize == 2)
        expect(core[0] == 1)
        expect(core[1] == 0)
        expect(core[2] == 1)
        expect(core[3] == 0)
    }
}
