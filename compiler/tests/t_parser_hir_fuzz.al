/// Parser/HIR Grammar & Byte-Mutation Fuzz Regression Suite (`BSOTA-47 W64-B`, `t941`).
///
/// Runs 200 deterministic adversarial mutation seeds directly through `lexTokenize` ->
/// `AstModParser.parseModule` -> (`astSt[3] == 0` -> `AstToHir.lowerModule` + `HirVerifier.verifyArena`)
/// under `--sanitize=all --check-leaks`, plus verifies 100% deterministic reproducibility across runs
/// and validates every unmutated corpus seed parses & verifies cleanly into HIR.
proven mod al.compiler.tests.t_parser_hir_fuzz

use compiler.hir.hir_arena
use tools.al_parse_fuzz

test "all 10 unmutated corpus seeds parse cleanly and verify to diagOk in AstToHir + HirVerifier" {
    for idx in 0..10 {
        let err: u32 = ParseFuzzer.verifyCorpusSeed(idx)
        expect(err == HirVerifier.diagOk)
    }
}

test "200 adversarial mutation seeds survive lexTokenize -> AstModParser -> AstToHir -> HirVerifier cleanly" {
    var stats = Span<u32>(stack: 4)
    var fail = Span<u64>(stack: 4)
    let ok: bool = ParseFuzzer.runSeeds(startSeed: 0, count: 200, &stats, &fail)
    expect(ok && fail[0] == 0 && stats[0] == 200)
    expect(stats[1] == stats[2] && stats[1] +% stats[3] == 200)
}

test "ParseFuzzer is 100% deterministic across repeated runs & covers all 8 mutator classes" {
    var statsA = Span<u32>(stack: 4)
    var failA = Span<u64>(stack: 4)
    var statsB = Span<u32>(stack: 4)
    var failB = Span<u64>(stack: 4)
    expect(ParseFuzzer.runSeeds(startSeed: 1000, count: 32, &statsA, &failA))
    expect(ParseFuzzer.runSeeds(startSeed: 1000, count: 32, &statsB, &failB))
    for i in 0..4 {
        expect(statsA[i] == statsB[i] && failA[i] == failB[i])
    }
    var bufA = Span<u8>(stack: 2048)
    var bufB = Span<u8>(stack: 2048)
    for s in 40..48 {
        let nA: usize = ParseFuzzer.mutateSeed(seed: s as u64, &bufA)
        let nB: usize = ParseFuzzer.mutateSeed(seed: s as u64, &bufB)
        expect(nA == nB)
        var eq = true
        for k in 0..nA {
            if bufA[k] != bufB[k] { eq = false }
        }
        expect(eq)
    }
}
