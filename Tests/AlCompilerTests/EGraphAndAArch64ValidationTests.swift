internal import AlCheck
internal import AlIR
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("Effectful E-Graph optimizer & AArch64 RUP-certified translation validation (t261)")
struct EGraphAndAArch64ValidationTests {
    @Test("EffectfulEGraph simplifies pure algebra while preserving constant_time barrier nodes intact")
    func effectfulEGraphSimplifiesPureAndPreservesCT() {
        var eg = EffectfulEGraph()
        // Pure expression: `((x ^ x) + (y * 2)) + 0` -> simplifies to `y << 1` (cost 4 vs 15)!
        let pureExpr: EGraphExpr = .binary(
            .add,
            .binary(
                .add,
                .binary(.bitXor, .symbol("x"), .symbol("x"), .pure),
                .binary(.mul, .symbol("y"), .constant(2), .pure),
                .pure
            ),
            .constant(0),
            .pure
        )
        let root = eg.addExpr(pureExpr)
        eg.saturate()
        let extracted = eg.extract(root)
        #expect(extracted == .binary(.shl, .symbol("y"), .constant(1), .pure))

        // Effectful constant-time barrier: `x ^ x` marked `.constantTimeBarrier` MUST NOT be folded to 0!
        var ctEg = EffectfulEGraph()
        let ctExpr: EGraphExpr = .binary(.bitXor, .symbol("secret_k"), .symbol("secret_k"), .constantTimeBarrier)
        let ctRoot = ctEg.addExpr(ctExpr)
        ctEg.saturate()
        #expect(ctEg.extract(ctRoot) == ctExpr)
    }

    @Test("AArch64TranslationValidator RUP-certifies TPDE-emitted ARM64 machine code against QF_BV spec")
    func validatesTPDEArm64MachineCodeWithRUP() throws {
        let src = """
            proven mod probe.t261_tv
            pub fun mix(_ a: u64, _ b: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                let s: u64 = a +% b
                (s ^ a) +% 42
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        guard case .function(let fn) = checked.module.declarations.first,
            let sig = checked.functionTypes[fn.name]
        else {
            Issue.record("expected function mix")
            return
        }
        let mc = try #require(TPDEArm64Backend.compileFunction(fn, sig: sig))

        // Exact QF_BV spec: `((x0 + x1) ^ x0) + 42`
        let spec = "(bvadd (bvxor (bvadd x0 x1) x0) #x000000000000002a)"
        let okReport = AArch64TranslationValidator.validate(words: mc.words, paramCount: 2, specFormula: spec)
        #expect(okReport.verified, "expected verified: \(okReport.detail)")
        #expect(okReport.rupCertified, "expected RUP-certified AArch64 proof: \(okReport.detail)")
        #expect(okReport.instructionsLifted >= 4)

        // Mutated spec (`+ 43` instead of `+ 42`) MUST fail with a counterexample!
        let badSpec = "(bvadd (bvxor (bvadd x0 x1) x0) #x000000000000002b)"
        let badReport = AArch64TranslationValidator.validate(words: mc.words, paramCount: 2, specFormula: badSpec)
        #expect(!badReport.verified)
        #expect(badReport.detail.contains("counterexample_sat"))
    }
}
