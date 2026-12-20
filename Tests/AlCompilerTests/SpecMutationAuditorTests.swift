internal import AlParse
internal import AlVerify
internal import Testing

@Suite("MutDafny specification-clause mutation auditing (t250)")
struct SpecMutationAuditorTests {
    @Test("Tight specification kills all drop-requires, negate-ensures, and tighten-ensures mutants")
    func tightSpecKillsAllSpecMutants() throws {
        ProofCache.shared.clear()
        let tightSrc = """
            proven mod probe.t250_tight
            pub fun add1(_ x: u64) -> u64
            spec {
                requires x < 100
                ensures result <= 100
                ensures result == x + 1
            } {
                x + 1
            }
            """
        let report = MutationAuditor.auditSpecifications(module: try Parser.parse(tightSrc))
        #expect(report.totalMutants == 4)
        #expect(report.killedMutants == 4, "unexpected survivors: \(report.survivors)")
        #expect(report.survivors.isEmpty)
    }

    @Test("Redundant requires and slack ensures survive spec mutation and are reported explicitly")
    func redundantRequiresAndSlackEnsuresAreDetected() throws {
        ProofCache.shared.clear()
        let slackSrc = """
            proven mod probe.t250_slack
            pub fun inc(_ x: u64, _ unused: u64) -> u64
            spec {
                requires x < 10
                requires unused < 50
                ensures result <= 20
            } {
                x + 1
            }
            """
        let report = MutationAuditor.auditSpecifications(module: try Parser.parse(slackSrc))
        #expect(report.totalMutants == 4)
        // `requires unused < 50` is redundant (dropping it still verifies!) and `result <= 20` is slack
        // (`result < 20` ALSO verifies because max value is 10!).
        #expect(report.survivors.contains { $0.operatorID == .dropRequires && $0.mutation == "drop requires[1]" })
        #expect(report.survivors.contains { $0.operatorID == .tightenEnsures && $0.mutation.contains("<= -> <") })
        // Negating `result <= 20` MUST be killed (proving the function is non-vacuous).
        #expect(!report.survivors.contains { $0.operatorID == .negateEnsures })
    }
}
