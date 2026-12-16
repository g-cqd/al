import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

@Suite("RT-10-12 Defer Soundness: FormalSAT pathGuard isolation, heap Span & closure return inside defer")
struct DeferSoundnessTests {
    @Test("RT-10-12 CRITICAL-1: Verifier refutes false mut-param & mut-self postconditions after bare return in defer")
    func testRT1012VerifierRefutesFalsePostconditionsAfterDeferReturn() throws {
        let badParamChecked = Checker.check(try Parser.parse(DeferSoundnessSources.badSpecParam))
        #expect(badParamChecked.isValid, "Diagnostics: \(badParamChecked.diagnostics)")
        let badParamReport = Verifier.verify(badParamChecked)
        #expect(!badParamReport.allProven, "RT-10-12 CRITICAL-1: Verifier falsely proved `ensures x == 99`!")

        let badSelfChecked = Checker.check(try Parser.parse(DeferSoundnessSources.badSpecSelf))
        #expect(badSelfChecked.isValid, "Diagnostics: \(badSelfChecked.diagnostics)")
        let badSelfReport = Verifier.verify(badSelfChecked)
        #expect(!badSelfReport.allProven, "RT-10-12 CRITICAL-1: Verifier falsely proved `ensures self.v == 99`!")
    }

    @Test("RT-10-12 CRITICAL-1/2 & HIGH-1: exact spec proves; heap Span + closure return inside defer execute cleanly")
    func testRT1012ExactSpecHeapSpanAndClosureInDefer() throws {
        let checked = Checker.check(try Parser.parse(DeferSoundnessSources.soundAndClosureInDefer))
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "Valid RT-10-12 specs failed verification: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("RT-10-13 HIGH-1: wrong return type inside closure is statically rejected (never crashes LLVM ORC)")
    func testRT1013ClosureWrongReturnTypeRejected() throws {
        let badClosure = Checker.check(try Parser.parse(DeferSoundnessSources.rt1013BadClosureReturn))
        #expect(!badClosure.isValid, "RT-10-13 HIGH-1: closure returning Str for (i32)->i32 must fail al check!")
        #expect(badClosure.diagnostics.contains { $0.message.contains("return from closure") })
    }
}

private enum DeferSoundnessSources {
    static let badSpecParam: String = """
        mod test.rt10_12_bad_param
        pub fun badSpec(_ flag: bool, x: inout u64) -> u64 spec {
            ensures x == 99
        } {
            defer {
                if flag {
                    x = 1
                    return
                }
                x = 99
            }
            0
        }
        """

    static let badSpecSelf: String = """
        mod test.rt10_12_bad_self
        pub struct Box {
            pub var v: u64
            pub mutating fun badSelf(_ flag: bool) -> u64 spec {
                ensures self.v == 99
            } {
                defer {
                    if flag {
                        self.v = 1
                        return
                    }
                    self.v = 99
                }
                0
            }
        }
        """

    static let soundAndClosureInDefer: String = #"""
        mod test.rt10_12_sound_and_closure

        pub fun apply(_ x: i32, _ f: (i32) -> i32) -> i32 { f(x) }

        pub fun exactSpec(_ flag: bool, x: inout u64) -> u64 spec {
            ensures (flag ? x == 1 : x == 99)
        } {
            defer {
                if flag {
                    x = 1
                    return
                }
                x = 99
            }
            0
        }

        pub fun heapWithDeferReturn(_ flag: bool) -> i32 {
            var buf: Span<u8> = Span<u8>(heap: 16)
            buf[0] = 42
            defer {
                if flag { return }
                buf[0] = 7
            }
            buf[0] as i32
        }

        pub fun closureInsideDefer(out: inout i32) -> i32 {
            defer { out = apply(20, { n in return n +% 1 }) }
            1
        }

        suite "RT-10-12 soundness, heap span & closure in defer" {
            test "exactSpec, heapWithDeferReturn, and closureInsideDefer all execute cleanly" {
                var a: u64 = 0
                let _r1: u64 = exactSpec(true, inout a)
                var b: u64 = 0
                let _r2: u64 = exactSpec(false, inout b)
                let h1: i32 = heapWithDeferReturn(true)
                let h2: i32 = heapWithDeferReturn(false)
                var cOut: i32 = 0
                let cRet: i32 = closureInsideDefer(inout cOut)
                a == 1 && b == 99 && h1 == 42 && h2 == 42 && cRet == 1 && cOut == 21
            }
        }
        """#

    static let rt1013BadClosureReturn: String = """
        mod test.rt10_13_cl_badtype
        pub fun apply(_ x: i32, _ f: (i32) -> i32) -> i32 { f(x) }
        pub fun testBad() -> i32 {
            apply(20, { n in return "not_an_i32" })
        }
        """
}
