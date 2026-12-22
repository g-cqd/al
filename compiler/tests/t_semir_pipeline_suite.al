/// Dedicated End-to-End `SemPipeline` (LRAT Self-Check + Call-Graph Effect & Capability Audit) Suite (`proven`).
proven mod compiler.tests.t_semir_pipeline_suite

use compiler.lexer.lexer
use compiler.semir.check_effects
use compiler.semir.pipeline

test "SemPipeline passes LRAT self-check and detects transitive no_alloc violations across call graphs" {
    expect(SemPipeline.verifyLratSelfCheck())
    let src: Span<u8> = b"proven mod demo.pipe\npub fun clamp10(_ x: u64) -> u64 { x +% 1 }\n"
    var toks = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var counts = Span<u32>(stack: 8)
    SemPipeline.auditSourceCapabilities(src, toks[0..tn], &counts)
    expect(counts[0] == 0 && counts[3] == 1)

    // Call graph: fn 0 (declares `no_alloc` = 1) -> fn 1 (performs `alloc` = 16) => diagNoAllocViolated (1).
    let rowPtr: Span<u32> = [0, 1, 1]
    let colIdx: Span<u32> = [1]
    let declaredOpen: Span<u64> = [0, 0]
    let directAlloc: Span<u64> = [0, SemEffectCheck.effAlloc()]
    expect(SemPipeline.auditModuleEffects(fnCount: 2, rowPtr, colIdx, declaredOpen, directAlloc) == SemEffectCheck.diagOk())
    let declaredStrict: Span<u64> = [SemEffectCheck.effNoAlloc(), 0]
    expect(SemPipeline.auditModuleEffects(fnCount: 2, rowPtr, colIdx, declaredStrict, directAlloc) == SemEffectCheck.diagNoAllocViolated())
}
