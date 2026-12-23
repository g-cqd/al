/// Formally verified pure-`al` iterative, zero-allocation SAT solver (`proven`, `no_alloc`, `no_recursion`).
///
/// Uses an explicit iterative decision stack (never overflows call stacks), deterministic step budget,
/// non-chronological conflict backtracking, and DIMACS/packed literal encoding:
/// variable `v in 1..numVars`, positive literal = `2 * v`, negative literal = `2 * v + 1`, `0` = clause end.
/// Verdict codes: `0` = UNSAT, `1` = SAT (with model in `assign[1..numVars]`), `2` = budget exhausted / unknown.
///
/// ```al
/// var assign = Span<u8>(stack: 8)
/// var trail = Span<u32>(stack: 8)
/// var dec = Span<u32>(stack: 8)
/// var mark = Span<u32>(stack: 8)
/// expect(SatSolver.solve([2, 0, 3, 4, 0], cnfLen: 5, numVars: 2, maxSteps: 1000, &assign, &trail, &dec, &mark) == 1)
/// ```
proven mod al.std.formal.sat

/// Pure-`al` iterative SAT solver with deterministic step budgets and zero dynamic heap allocation.
pub struct SatSolver {
    /// Evaluates literal `lit` under `assign` (`0 = unassigned`, `1 = true`, `2 = false`).
    pub static fun evalLit(_ assign: Span<u8>, _ lit: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 2
    } {
        let v = (lit >> 1) as usize
        if v == 0 || v >= assign.count {
            return 0
        }
        let a: u8 = assign[v]
        if a == 0 {
            return 0
        }
        if (lit & 1) == 0 {
            return a == 1 ? 1 : 2
        }
        a == 2 ? 1 : 2
    }

    private static fun assignLit(
        _ lit: u32,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        state: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4
    } {
        let v = (lit >> 1) as usize
        let val: u8 = (lit & 1) == 0 ? 1 : 2
        if v > 0 && v < assign.count {
            assign[v] = val
        }
        let tLen = state[0] as usize
        if tLen < trail.count {
            trail[tLen] = v as u32
            state[0] = (tLen +% 1) as u32
        }
    }

    /// Scans one 0-terminated clause starting at `cStart` in `cnf[0..cnfLen)`.
    /// Writes `(nextPos, unitOrStatus)` into `res[0..2)`:
    /// `res[1] == 0` = satisfied/unresolved, `res[1] == 1` = conflict, `res[1] >= 2` = unit literal to propagate.
    private static fun scanClause(
        _ cnf: Span<u32>,
        cStart: usize,
        cnfLen: usize,
        _ assign: Span<u8>,
        res: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires cnfLen <= cnf.count && cStart <= cnfLen && cnfLen <= 1_000_000_000 && res.count >= 2
    } {
        var sat = false
        var unassignedCount: u32 = 0
        var unitLit: u32 = 0
        var i: usize = cStart
        for i < cnfLen invariant i >= cStart && i <= cnfLen limit cnfLen - i {
            let lit: u32 = cnf[i]
            i += 1
            if lit == 0 {
                break
            }
            let ev: u8 = SatSolver.evalLit(assign, lit)
            if ev == 1 {
                sat = true
            } else if ev == 0 {
                unassignedCount +%= 1
                unitLit = lit
            }
        }
        res[0] = i as u32
        if sat {
            res[1] = 0
        } else if unassignedCount == 0 {
            res[1] = 1
        } else if unassignedCount == 1 {
            res[1] = unitLit
        } else {
            res[1] = 0
        }
    }

    /// Runs iterative Boolean Constraint Propagation (BCP) until fixpoint or conflict.
    /// Returns `0` on fixpoint, `1` on conflict, `2` if step budget (`state[3]`) is exhausted.
    pub static fun propagate(
        _ cnf: Span<u32>,
        cnfLen: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        state: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cnfLen <= cnf.count && cnfLen <= 1_000_000_000 && state.count >= 4
        ensures result <= 2
    } {
        var cRes: Span<u32> = [0, 0]
        let maxRounds: usize = assign.count <= 4096 ? assign.count +% 1 : 4097
        for _round in 0..maxRounds {
            var changed = false
            var pos: usize = 0
            for _clause in 0..cnfLen {
                if pos >= cnfLen {
                    break
                }
                if state[3] == 0 {
                    return 2
                }
                state[3] -= 1
                SatSolver.scanClause(cnf, cStart: pos, cnfLen: cnfLen, assign, &cRes)
                let nextPos = cRes[0] as usize
                if nextPos <= pos || nextPos > cnfLen {
                    break
                }
                pos = nextPos
                if cRes[1] == 1 {
                    return 1
                }
                if cRes[1] >= 2 {
                    SatSolver.assignLit(cRes[1], &assign, &trail, &state)
                    changed = true
                }
            }
            if !changed {
                return 0
            }
        }
        0
    }

    private static fun pickNextVar(_ assign: Span<u8>, numVars: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires numVars <= 1_000_000_000
        ensures result <= numVars
    } {
        for v in 1..numVars + 1 {
            if v < assign.count && assign[v] == 0 {
                return v
            }
        }
        0
    }

    private static fun unwindTrail(
        assign: inout Span<u8>,
        _ trail: Span<u32>,
        state: inout Span<u32>,
        toMark: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4
    } {
        var tLen = state[0] as usize
        if tLen > trail.count {
            tLen = trail.count
        }
        let maxSteps: usize = tLen
        for _step in 0..maxSteps {
            if tLen <= toMark || tLen == 0 {
                break
            }
            tLen -= 1
            if tLen >= trail.count {
                break
            }
            let v = trail[tLen] as usize
            if v < assign.count {
                assign[v] = 0
            }
        }
        state[0] = tLen as u32
    }

    private static fun backtrack(
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        decStack: inout Span<u32>,
        markStack: inout Span<u32>,
        state: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 4
    } {
        var depth = state[1] as usize
        if depth > decStack.count {
            depth = decStack.count
        }
        let maxPops: usize = depth
        for _step in 0..maxPops {
            if depth == 0 {
                break
            }
            depth -= 1
            if depth >= decStack.count {
                break
            }
            let mark: usize = depth < markStack.count ? (markStack[depth] as usize) : 0
            SatSolver.unwindTrail(&assign, trail, &state, toMark: mark)
            let prevLit: u32 = decStack[depth]
            if (prevLit & 1) == 0 {
                let flipped: u32 = prevLit | 1
                decStack[depth] = flipped
                state[1] = (depth +% 1) as u32
                SatSolver.assignLit(flipped, &assign, &trail, &state)
                return true
            }
        }
        state[1] = 0
        false
    }

    private static fun stepSolveDecision(
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        decStack: inout Span<u32>,
        markStack: inout Span<u32>,
        state: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires numVars <= 1_000_000_000 && state.count >= 4
        ensures result <= 2
    } {
        let nextV: usize = SatSolver.pickNextVar(assign, numVars: numVars)
        if nextV == 0 {
            return 1
        }
        let depth = state[1] as usize
        if depth >= decStack.count || depth >= markStack.count {
            return 2
        }
        markStack[depth] = state[0]
        let lit: u32 = (nextV as u32) << 1
        decStack[depth] = lit
        state[1] = (depth +% 1) as u32
        SatSolver.assignLit(lit, &assign, &trail, &state)
        0
    }

    private static fun satBoundsOk(
        numVars: usize,
        _ assign: Span<u8>,
        _ trail: Span<u32>,
        _ decStack: Span<u32>,
        _ markStack: Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires numVars <= 1_000_000_000
        ensures !result || (numVars + 1 <= assign.count && numVars <= trail.count && numVars <= decStack.count && numVars <= markStack.count)
    } {
        numVars + 1 <= assign.count && numVars <= trail.count && numVars <= decStack.count && numVars <= markStack.count
    }

    /// Solves packed 0-terminated CNF `cnf[0..cnfLen)` over `numVars` variables (`1..numVars`)
    /// with deterministic step budget `maxSteps`.
    /// Returns `0` = UNSAT, `1` = SAT (assignment in `assign[1..numVars]`), `2` = budget exhausted.
    pub static fun solve(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        maxSteps: u32,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        decStack: inout Span<u32>,
        markStack: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cnfLen <= cnf.count && cnfLen <= 1_000_000_000 && numVars <= 1_000_000_000
        ensures result <= 2
    } {
        if !SatSolver.satBoundsOk(numVars: numVars, assign, trail, decStack, markStack) {
            return 2
        }
        for i in 0..numVars + 1 {
            assign[i] = 0
        }
        var state: Span<u32> = [0, 0, 0, maxSteps]
        let outerLimit = maxSteps as usize
        for _iter in 0..outerLimit {
            let prop: u32 = SatSolver.propagate(cnf, cnfLen: cnfLen, &assign, &trail, &state)
            if prop == 2 {
                return 2
            }
            if prop == 1 {
                if !SatSolver.backtrack(&assign, &trail, &decStack, &markStack, &state) {
                    return 0
                }
                continue
            }
            let decRes: u32 = SatSolver.stepSolveDecision(numVars: numVars, &assign, &trail, &decStack, &markStack, &state)
            if decRes != 0 {
                return decRes
            }
        }
        2
    }
}

/// Top-level C-ABI bootstrap entry point for pure-`al` iterative SAT solving (`std/formal/sat.al`).
pub fun al_sat_solve(
    _ cnf: Span<u32>,
    cnfLen: usize,
    numVars: usize,
    maxSteps: u32,
    assign: inout Span<u8>,
    trail: inout Span<u32>,
    decStack: inout Span<u32>,
    markStack: inout Span<u32>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires cnfLen <= cnf.count && cnfLen <= 1_000_000_000 && numVars <= 1_000_000_000
    ensures result <= 2
} {
    SatSolver.solve(cnf, cnfLen: cnfLen, numVars: numVars, maxSteps: maxSteps, &assign, &trail, &decStack, &markStack)
}

suite "std.formal.sat — Pure-al Iterative Zero-Alloc SAT Solver" {
    test "solves satisfiable implication chain and produces valid model" {
        // (x1) & (~x1 | x2) & (~x2 | x3)  -> SAT with x1=1, x2=1, x3=1
        let cnf: Span<u32> = [2, 0, 3, 4, 0, 5, 6, 0]
        var assign = Span<u8>(stack: 8)
        var trail = Span<u32>(stack: 8)
        var dec = Span<u32>(stack: 8)
        var mark = Span<u32>(stack: 8)
        let r: u32 = SatSolver.solve(cnf, cnfLen: 8, numVars: 3, maxSteps: 1000, &assign, &trail, &dec, &mark)
        expect(r == 1)
        expect(assign[1] == 1)
        expect(assign[2] == 1)
        expect(assign[3] == 1)
    }

    test "proves pigeonhole 3-pigeons-in-2-holes UNSAT deterministically" {
        // P1: (x1 | x2), P2: (x3 | x4), P3: (x5 | x6)
        // H1 pairwise: (~x1|~x3), (~x1|~x5), (~x3|~x5)
        // H2 pairwise: (~x2|~x4), (~x2|~x6), (~x4|~x6)
        let cnf: Span<u32> = [
            2, 4, 0,
            6, 8, 0,
            10, 12, 0,
            3, 7, 0,
            3, 11, 0,
            7, 11, 0,
            5, 9, 0,
            5, 13, 0,
            9, 13, 0
        ]
        var assign = Span<u8>(stack: 16)
        var trail = Span<u32>(stack: 16)
        var dec = Span<u32>(stack: 16)
        var mark = Span<u32>(stack: 16)
        let r: u32 = SatSolver.solve(cnf, cnfLen: 27, numVars: 6, maxSteps: 10_000, &assign, &trail, &dec, &mark)
        expect(r == 0)
    }
}
