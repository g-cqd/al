import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// Random arithmetic programs, each checked three ways that must agree: a reference evaluator (128-bit integers),
/// the verifier (which must prove `ensures result == expected` for the pinned inputs, or find the overflow), and the
/// compiled code (run by the test runner in a `draft` copy, which keeps runtime checks).
@Suite("Differential arithmetic: reference evaluator vs verifier vs compiled code")
struct DifferentialArithmeticTests {
    @Test("Verifier and compiled code agree with the reference evaluator", arguments: Array(1 ... 20) as [UInt64])
    func agree(seed: UInt64) throws {
        var generator = ArithmeticProgramGenerator(seed: seed)
        let programs = (0 ..< 40).map { _ in generator.program() }

        let proven = Checker.check(try Parser.parse(ArithmeticProgramGenerator.module(programs, policy: "proven")))
        #expect(proven.isValid, "diags: \(proven.diagnostics.prefix(3))")
        let receipts = Dictionary(
            uniqueKeysWithValues: Verifier.verify(proven).receipts.map { ($0.functionName, $0.status) }
        )
        for (i, program) in programs.enumerated() {
            let status = receipts["f\(i)"]
            let detail = "f\(i) \(program.type.name) a=\(program.a) b=\(program.b): \(program.source)"
            if program.expected == nil {
                guard case .counterexampleFound(let obligation) = status else {
                    Issue.record("expected an overflow counterexample, got \(String(describing: status)) for \(detail)")
                    continue
                }
                #expect(
                    obligation.contains("overflow") || obligation.contains("underflow"),
                    "\(obligation) for \(detail)"
                )
            } else {
                #expect(status == .proven, "got \(String(describing: status)) for \(detail) = \(program.expected ?? 0)")
            }
        }

        let draft = Checker.check(try Parser.parse(ArithmeticProgramGenerator.module(programs, policy: "draft")))
        let outcomes = try AlTestRunner.runTests(draft)
        let failed = outcomes.filter { !$0.passed }.map(\.name)
        #expect(failed.isEmpty, "compiled code disagrees: \(failed)")
        #expect(outcomes.count == programs.filter { $0.expected != nil }.count)
    }
}
