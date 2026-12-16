internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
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
}
