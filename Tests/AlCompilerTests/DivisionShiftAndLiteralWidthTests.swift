import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Signed division overflow, shift range and literal-only widths")
struct DivisionShiftAndLiteralWidthTests {
    private func statuses(_ src: String) throws -> [String: VerificationStatus] {
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        return Dictionary(uniqueKeysWithValues: report.receipts.map { ($0.functionName, $0.status) })
    }

    @Test("Signed MIN / -1 and MIN % -1 are verification failures, not proven")
    func signedDivisionOverflowIsAnObligation() throws {
        let found = try statuses(
            """
            proven mod probe.sdiv
            pub fun d(_ a: i32, _ b: i32) -> i32
            spec { requires b != 0 } { a / b }
            pub fun r(_ a: i64, _ b: i64) -> i64
            spec { requires b != 0 } { a % b }
            pub fun safe(_ a: i32, _ b: i32) -> i32
            spec { requires b > 0 } { a / b }
            """
        )
        #expect(found["d"] == .counterexampleFound(obligation: "signed_div_overflow"), "got \(found)")
        #expect(found["r"] == .counterexampleFound(obligation: "signed_div_overflow"), "got \(found)")
        #expect(found["safe"] == .proven, "got \(found)")
    }

    @Test("Unverified code traps on MIN / -1 and on shifts by the width or more, and guarded arms are not evaluated")
    func runtimeChecksTrap() throws {
        let base = """
            draft mod probe.rtc
            pub fun d(_ a: i32, _ b: i32) -> i32 { a / b }
            pub fun l(_ a: u32, _ b: u32) -> u32 { a << b }
            pub fun guarded(_ a: u32, _ b: u32) -> u32 { b < 32 ? a << b : 0 }
            pub fun q(_ a: u32, _ b: u32) -> u32 { b != 0 ? a / b : 0 }

            """
        let valid = Checker.check(
            try Parser.parse(
                base + #"test "valid" { d(-7, 2) == -3 && l(5, 3) == 40 && guarded(1, 40) == 0 && q(7, 0) == 0 }"#
            )
        )
        #expect(try AlTestRunner.runTests(valid).allSatisfy(\.passed))
        for call in ["d(-2147483648, -1) == 0", "l(5, 32) == 0"] {
            let faulting = Checker.check(try Parser.parse(base + "test \"faults\" { \(call) }"))
            let outcomes = try AlTestRunner.runTests(faulting)
            #expect(outcomes.count == 1 && !outcomes[0].passed, "\(call) did not fail")
            let msg = outcomes[0].failureMessage ?? ""
            #expect(
                msg.contains("SIGTRAP (signal 5)") || msg.contains("SIGILL (signal 4)"),
                "\(call) did not trap: \(String(describing: outcomes[0].failureMessage))"
            )
        }
    }

    @Test("Literal-only comparisons and switch subjects are 64-bit in the verifier and the compiled code alike")
    func literalOnlyComparisonsAgree() throws {
        let src = """
            proven mod probe.literal_width
            pub fun cmp() -> u64
            spec { ensures result == 1 } {
                let ok: bool = (5000000000 >> 1) == 2500000000
                ok ? 1 : 0
            }
            pub fun sw() -> u64
            spec { ensures result == 1 } {
                switch (5000000000 >> 1) {
                    case 2500000000 { 1 }
                    default { 0 }
                }
            }
            pub fun inCast(_ c: u8) -> u8
            spec { ensures result == 1 } {
                (switch c { case 0 { (1 << 33) >> 33 } default { ({ (1 << 33) >> 33 }) } }) as u8
            }
            """
        let found = try statuses(src)
        #expect(found.values.allSatisfy { $0 == .proven }, "got \(found)")
        let draft =
            src.replacingOccurrences(of: "proven mod", with: "draft mod")
            + #"test "agree" { cmp() == 1 && sw() == 1 && inCast(0) == 1 && inCast(9) == 1 }"#
        #expect(try AlTestRunner.runTests(Checker.check(try Parser.parse(draft))).allSatisfy(\.passed))
    }
}
