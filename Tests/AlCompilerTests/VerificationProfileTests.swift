internal import AlCheck
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Verification profiling, deterministic step budgets & counterexample models (t249)")
struct VerificationProfileTests {
    @Test("Counterexample extraction reports concrete failing variable assignments and JSON profile")
    func counterexampleModelAndProfileReport() throws {
        ProofCache.shared.clear()
        let badSrc = """
            proven mod probe.t249_bad
            pub fun add1(_ x: u64) -> u64
            spec {
                requires x <= 10
                ensures result <= 10
            } {
                x + 1
            }
            """
        let parsed = try Parser.parse(badSrc)
        let checked = Checker.check(parsed)
        #expect(checked.isValid)

        let report = Verifier.verify(checked, certifyRUP: false, stepBudget: 500_000)
        #expect(!report.allProven)
        let rec = try #require(report.receipts.first { $0.functionName == "add1" })
        #expect(rec.status == .counterexampleFound(obligation: "ensures[0]"))
        // The ONLY failing input under `x <= 10` for `x + 1 <= 10` is `x = 10`!
        #expect(rec.counterexampleModel["x"] == "10", "got model: \(rec.counterexampleModel)")
        #expect(rec.profile.solverStepBudget == 500_000)
        #expect(rec.profile.solverStepsUsed > 0)

        let json = report.toProfileReportJSON()
        #expect(json.contains("\"solver_steps_used\""))
        #expect(json.contains("\"solver_step_budget\""))
        #expect(json.contains("\"counterexample\""))
        #expect(json.contains("\"x\""))
    }

    @Test("Proven module emits deterministic profile telemetry with slice counts and zero counterexample")
    func provenProfileTelemetry() throws {
        ProofCache.shared.clear()
        let okSrc = """
            proven mod probe.t249_ok
            pub fun bump(_ a: u32, _ unused: u32) -> u32
            spec {
                requires a < 100
                requires unused < 500
                ensures result == a + 1
            } {
                a + 1
            }
            """
        let parsed = try Parser.parse(okSrc)
        let checked = Checker.check(parsed)
        #expect(checked.isValid)

        let report = Verifier.verify(checked, certifyRUP: true, stepBudget: 2_000_000)
        #expect(report.allProven)
        #expect(report.allRUPCertified)
        let rec = try #require(report.receipts.first { $0.functionName == "bump" })
        #expect(rec.counterexampleModel.isEmpty)
        #expect(rec.profile.solverStepBudget == 2_000_000)
        #expect(rec.profile.smtObligationsSolved >= 1)
        #expect(
            rec.profile.assumptionsAfterSlice <= rec.profile.assumptionsBeforeSlice * rec.profile.smtObligationsSolved
        )
    }
}
