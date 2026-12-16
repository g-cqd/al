import AlCheck
import AlLink
import AlParse
import Testing

/// A `{ … }` block passed where a zero-parameter function is expected is that function's body, whatever it
/// returns: it runs each time the function is called, and its value is checked against the return type.
@Suite("Trailing blocks as zero-parameter closures", .serialized)
struct TrailingBlockClosureTests {
    @Test("Value-returning trailing blocks run per call and nest")
    func valueReturningBlocks() throws {
        let src = """
            mod probe.trailing
            pub struct View {
                pub let id: u64
            }
            fun leaf(_ id: u64) -> View {
                View(id: id)
            }
            fun stack(spacing: u64 = 8, _ body: () -> View) -> View {
                let inner: View = body()
                View(id: inner.id +% spacing)
            }
            fun twice(_ body: () -> u64) -> u64 {
                body() +% body()
            }
            fun never(_ body: () -> void) -> u64 {
                1
            }
            test "blocks" {
                var calls: Span<u64> = Span<u64>(stack: 1)
                let v: View = stack(spacing: 12) { leaf(5) }
                let nested: View = stack { stack(spacing: 1) { leaf(2) } }
                let t: u64 = twice {
                    calls[0] = calls[0] +% 1
                    20
                }
                let skipped: u64 = never { calls[0] = calls[0] +% 100 }
                v.id == 17 && nested.id == 11 && t == 40 && calls[0] == 2 && skipped == 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("A block of the wrong type, or a literal out of range, is rejected")
    func mismatchedBlocks() throws {
        let src = """
            mod probe.trailing_bad
            fun twice(_ body: () -> u64) -> u64 {
                body() +% body()
            }
            fun small(_ body: () -> u8) -> u8 {
                body()
            }
            pub fun wrongType() -> u64 {
                twice { true }
            }
            pub fun outOfRange() -> u8 {
                small { 300 }
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("type mismatch in closure argument 1 of 'twice'") }, "\(diags)")
        #expect(diags.contains { $0.contains("300 does not fit closure argument 1 of 'small'") }, "\(diags)")
    }
}
