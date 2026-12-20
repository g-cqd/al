import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// Random arithmetic programs across all widths (`u8` ... `u128`, `i32` ... `i128`), checked four ways that must
/// agree: an exact `LiteralInt` reference evaluator, the checker (accepting valid programs and rejecting invalid
/// constant expressions / out-of-range constants), the verifier (proving `ensures result == expected` or finding the
/// safety fault), and compiled code (matching the exact value or trapping in `draft` mode).
@Suite("Differential arithmetic: reference evaluator vs verifier vs compiled code", .serialized)
struct DifferentialArithmeticTests {
    @Test("Verifier and compiled code agree with the reference evaluator", arguments: Array(1 ... 20) as [UInt64])
    func agree(seed: UInt64) throws {
        var generator = ArithmeticProgramGenerator(seed: seed)
        var compileErrors: [ArithmeticProgramGenerator.Program] = []
        let programs = (0 ..< 40).map { _ in generator.program(compileErrors: &compileErrors) }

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
                let safety = ["overflow", "underflow", "shift_in_bounds", "div_by_zero", "mod_by_zero"]
                #expect(safety.contains { obligation.contains($0) }, "\(obligation) for \(detail)")
            } else {
                #expect(
                    status == .proven,
                    "got \(String(describing: status)) for \(detail) = \(program.expected?.description ?? "?")"
                )
            }
        }

        let draft = Checker.check(try Parser.parse(ArithmeticProgramGenerator.module(programs, policy: "draft")))
        let outcomes = try AlTestRunner.runTests(draft)
        let failed = outcomes.filter { !$0.passed }.map(\.name)
        #expect(failed.isEmpty, "compiled code disagrees: \(failed)")
        #expect(outcomes.count == programs.filter { $0.expected != nil }.count)

        // Unverified (draft) code must trap on the faulting programs rather than compute something.
        for program in programs.filter({ $0.expected == nil }).prefix(3) {
            let ty = program.type
            let src =
                ArithmeticProgramGenerator.module([program], policy: "draft")
                + "test \"faults\" { f0(\(ty.literal(program.a)), \(ty.literal(program.b))) == 0 }\n"
            let faulting = Checker.check(try Parser.parse(src))
            let faultOutcomes = try AlTestRunner.runTests(faulting)
            let msg = faultOutcomes.first?.failureMessage ?? ""
            #expect(
                faultOutcomes.count == 1 && !faultOutcomes[0].passed
                    && (msg.contains("SIGTRAP (signal 5)") || msg.contains("SIGILL (signal 4)")),
                "no trap for \(ty.name) a=\(program.a) b=\(program.b): \(faultOutcomes) \(program.source)"
            )
        }

        // Compile-error constant expressions (div by zero, out-of-range constants, >256-bit shifts) must be rejected.
        for bad in compileErrors {
            let checked = Checker.check(try Parser.parse(ArithmeticProgramGenerator.module([bad], policy: "draft")))
            #expect(!checked.isValid, "expected compile error for \(bad.type.name): \(bad.source)")
        }
    }
}
