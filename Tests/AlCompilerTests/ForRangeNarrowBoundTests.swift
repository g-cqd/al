internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("for-range bounds narrower than the i64 induction variable")
struct ForRangeNarrowBoundTests {
    @Test("u32 and u8 struct-field bounds are zero-extended so the IR parses and loops run the right count")
    func narrowFieldBoundsAreWidened() throws {
        let src = """
            mod test.loop_narrow_bound
            pub struct Plain {
                pub let n: u32
                pub let m: u8
            }
            pub fun sum(_ p: Plain) -> u64 spec { effects unsafe } {
                var acc: u64 = 0
                for i in (p.m as u32)..=p.n { acc = acc +% (i as u64) }
                for _j in 0..p.m { acc = acc +% 1 }
                acc
            }
            pub fun main() -> i32 spec { effects unsafe } {
                (sum(Plain(n: 10, m: 3)) == 55) ? 0 : 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("zext i32"))
        #expect(ir.contains("zext i8"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("A negative signed bound is a checked usize conversion: verify refutes it, runtime-checked code traps")
    func negativeSignedBoundIsChecked() throws {
        let src = """
            mod test.loop_signed_bound
            pub fun cnt(_ k: i64, _ e: i64) -> u64 {
                var acc: u64 = 0
                for _i in k..=e { acc = acc +% 1 }
                acc
            }
            pub fun cntGuarded(_ k: i32, _ e: i32) -> u64
            spec { requires k >= 0 && e >= 0 } {
                var acc: u64 = 0
                for _i in k..e { acc = acc +% 1 }
                acc
            }
            pub fun main() -> i32 { (cntGuarded(2, 5) == 3) ? 0 : 1 }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        let failed = report.receipts.filter { $0.status != .proven }
        #expect(failed.map(\.functionName) == ["cnt"], "receipts: \(failed)")
        #expect("\(failed)".contains("for_range_bound_nonnegative"))
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("icmp slt i64"))
        #expect(ir.contains("icmp slt i32"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("A negative literal bound is a check error, not a silently empty loop")
    func negativeLiteralBoundIsRejected() throws {
        for range in ["-3..3", "-3..=3", "0..-1"] {
            let src = """
                mod test.loop_negative_literal
                pub fun main() -> i32 {
                    var acc: i32 = 0
                    for _i in \(range) { acc = acc + 1 }
                    acc
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(
                checked.diagnostics.contains { $0.message.contains("for-range bound cannot be negative") },
                "\(range): \(checked.diagnostics)"
            )
        }
    }
}
