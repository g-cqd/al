import AlCheck
import AlParse
import AlVerify
import Testing

/// Regression tests for values the SMT encoder cannot model. Each one used to be lowered to the
/// constant `0`, which let a false `ensures result == 0` be reported as proven.
@Suite("Verifier soundness: unmodelled values are havocked, never constant")
struct VerifierSoundnessTests {
    private func verify(_ src: String) throws -> ModuleVerificationReport {
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        return Verifier.verify(checked)
    }

    private func status(_ report: ModuleVerificationReport, _ fn: String) -> VerificationStatus? {
        report.receipts.first { $0.functionName == fn }?.status
    }

    @Test("A native call result is unconstrained unless the native spec says otherwise")
    func nativeCallIsHavocked() throws {
        let unconstrained = try verify(
            """
            proven mod t.native_havoc
            native fun rand_u32() -> u32
            pub fun f() -> u32
            spec { ensures result == 0 } {
                rand_u32()
            }
            """
        )
        #expect(status(unconstrained, "f") != .proven, "native result must not be assumed to be 0")

        let contracted = try verify(
            """
            proven mod t.native_contract
            native fun bounded() -> u32
            spec { ensures result < 10 }
            pub fun g() -> u32
            spec { ensures result < 10 } {
                bounded()
            }
            """
        )
        #expect(status(contracted, "g") == .proven, "the native ensures clause is assumed on the result")
    }

    @Test("A call past the inline depth is unconstrained, not zero")
    func deepCallIsHavocked() throws {
        let report = try verify(
            """
            proven mod t.deep_havoc
            fun d4(_ x: u32) -> u32 { x +% 7 }
            fun d3(_ x: u32) -> u32 { d4(x) }
            fun d2(_ x: u32) -> u32 { d3(x) }
            fun d1(_ x: u32) -> u32 { d2(x) }
            pub fun top(_ x: u32) -> u32
            spec { ensures result == 0 } {
                d1(x)
            }
            """
        )
        #expect(status(report, "top") != .proven)
    }

    @Test("Float comparisons are unconstrained, so a branch on them cannot be proven away")
    func floatComparisonIsHavocked() throws {
        let report = try verify(
            """
            proven mod t.float_havoc
            pub fun pick(_ x: u32) -> u32
            spec { ensures result == 0 } {
                let f: f32 = x as f32
                if f > 1.0 { 7 } else { 0 }
            }
            """
        )
        #expect(status(report, "pick") != .proven)
    }
}
