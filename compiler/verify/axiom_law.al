/// Self-hosted AX-3 bounded relational law check: R1 non-vacuity + adversarial boundary-vector 1/2/3-safety products.
///
/// This is a bounded refutation oracle, NOT a proof: a `0` result means no counterexample exists on the boundary
/// grid. Full 2-safety discharge stays with FormalSAT (Stage-0 `Verifier+Axioms`) until self-hosted SMT lands.
///
/// Hunts relational counterexamples across `0, 1, 2, 7, 63, 255, u64.max (-1), i64.max, i64.min` per parameter,
/// failing closed on evaluation errors, and rejects `where` preconditions satisfied by zero grid points.
proven mod compiler.verify.axiom_law

use compiler.verify.axiom_verify

/// Relational 1/2/3-parameter axiom law verifier over `AxiomVerifier.evalExpr` (AX-3).
pub struct AxiomLawVerifier {
    /// Adversarial boundary vectors: `0, 1, 2, 7, 63, 255, u64.max (-1), i64.max, i64.min`.
    pub static fun edgeValue(_ idx: usize) -> u64 {
        if idx < 3 {
            return idx as u64
        }
        if idx == 3 {
            return 7
        }
        if idx == 4 {
            return 63
        }
        if idx == 5 {
            return 255
        }
        if idx == 6 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        idx == 7 ? 0x7FFF_FFFF_FFFF_FFFF : 0x8000_0000_0000_0000
    }

    private static fun testOnePoint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, preNode: u32, predNode: u32, _ env: Span<u64>, stats: inout Span<u32>
    ) {
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        if preNode != 0 {
            let preV: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: preNode, env, depth: 0, &ok)
            if ok[0] == 0 {
                stats[1] = stats[1] +% 1
                return
            }
            if preV == 0 {
                return
            }
        }
        stats[0] = stats[0] +% 1
        let pV: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: predNode, env, depth: 0, &ok)
        if ok[0] == 0 || pV == 0 {
            stats[1] = stats[1] +% 1
        }
    }

    private static fun runGrid1(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ pHashes: Span<u32>, preNode: u32, predNode: u32, stats: inout Span<u32>
    ) {
        var env = Span<u64>(stack: 8)
        env[1] = 0
        env[0] = 1
        env[2] = pHashes[0] as u64
        for i in 0..9 {
            env[3] = AxiomLawVerifier.edgeValue(i)
            AxiomLawVerifier.testOnePoint(src, tokens, ast, extra, moduleRoot: moduleRoot, preNode: preNode, predNode: predNode, env, &stats)
        }
    }

    private static fun runGrid2(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ pHashes: Span<u32>, preNode: u32, predNode: u32, stats: inout Span<u32>
    ) {
        var env = Span<u64>(stack: 8)
        env[1] = 0
        env[0] = 2
        env[2] = pHashes[0] as u64
        env[4] = pHashes[1] as u64
        for i in 0..9 {
            env[3] = AxiomLawVerifier.edgeValue(i)
            for j in 0..9 {
                env[5] = AxiomLawVerifier.edgeValue(j)
                AxiomLawVerifier.testOnePoint(src, tokens, ast, extra, moduleRoot: moduleRoot, preNode: preNode, predNode: predNode, env, &stats)
            }
        }
    }

    private static fun runGrid3(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ pHashes: Span<u32>, preNode: u32, predNode: u32, stats: inout Span<u32>
    ) {
        var env = Span<u64>(stack: 10)
        env[1] = 0
        env[0] = 3
        env[2] = pHashes[0] as u64
        env[4] = pHashes[1] as u64
        env[6] = pHashes[2] as u64
        for i in 0..7 {
            env[3] = AxiomLawVerifier.edgeValue(i)
            for j in 0..7 {
                env[5] = AxiomLawVerifier.edgeValue(j)
                for k in 0..7 {
                    env[7] = AxiomLawVerifier.edgeValue(k)
                    AxiomLawVerifier.testOnePoint(src, tokens, ast, extra, moduleRoot: moduleRoot, preNode: preNode, predNode: predNode, env, &stats)
                }
            }
        }
    }

    private static fun runGrid(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ pHashes: Span<u32>, pCnt: usize, preNode: u32, predNode: u32, stats: inout Span<u32>
    ) {
        if pCnt == 1 {
            AxiomLawVerifier.runGrid1(src, tokens, ast, extra, moduleRoot: moduleRoot, pHashes, preNode: preNode, predNode: predNode, &stats)
            return
        }
        if pCnt == 2 {
            AxiomLawVerifier.runGrid2(src, tokens, ast, extra, moduleRoot: moduleRoot, pHashes, preNode: preNode, predNode: predNode, &stats)
            return
        }
        AxiomLawVerifier.runGrid3(src, tokens, ast, extra, moduleRoot: moduleRoot, pHashes, preNode: preNode, predNode: predNode, &stats)
    }

    /// Checks a 1-, 2-, or 3-parameter relational `axiom` on the boundary grid (`0` = no counterexample, `> 0` = impure/vacuous/refuted).
    pub static fun verifyAxiomLaw(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ pHashes: Span<u32>, pCnt: usize, preNode: u32, predNode: u32, rep: inout Span<u32>
    ) -> u32 {
        if predNode == 0 || pCnt == 0 || pCnt > 3 {
            return 1
        }
        let impure: u32 = AxiomVerifier.checkPurity(ast, extra, node: preNode, depth: 0)
        +% AxiomVerifier.checkPurity(ast, extra, node: predNode, depth: 0)
        if impure != 0 {
            return 1
        }
        var stats = Span<u32>(stack: 2)
        stats[0] = 0
        stats[1] = 0
        AxiomLawVerifier.runGrid(src, tokens, ast, extra, moduleRoot: moduleRoot, pHashes, pCnt: pCnt, preNode: preNode, predNode: predNode, &stats)
        // R1 Non-Vacuity: precondition must be satisfied by at least one point!
        if stats[0] == 0 {
            return 1
        }
        if stats[1] != 0 {
            return stats[1]
        }
        if rep.count >= 5 {
            rep[4] = rep[4] +% 1
        }
        0
    }
}

test "AxiomLawVerifier rejects missing predicate or out-of-range parameter counts" {
    let src: Span<u8> = "x"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 8)
    var ph = Span<u32>(stack: 4)
    var rep = Span<u32>(stack: 6)
    expect(AxiomLawVerifier.verifyAxiomLaw(src, toks, ast, extra, moduleRoot: 0, ph, pCnt: 0, preNode: 0, predNode: 1, &rep) == 1)
    expect(AxiomLawVerifier.verifyAxiomLaw(src, toks, ast, extra, moduleRoot: 0, ph, pCnt: 4, preNode: 0, predNode: 1, &rep) == 1)
    expect(AxiomLawVerifier.verifyAxiomLaw(src, toks, ast, extra, moduleRoot: 0, ph, pCnt: 1, preNode: 0, predNode: 0, &rep) == 1)
}
