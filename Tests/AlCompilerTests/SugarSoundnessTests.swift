import AlCheck
import AlLink
import AlParse
import Testing

/// Regressions for the literal and contextual-member sugar: element types follow the expected `Span<T>`,
/// `let` stack buffers keep their length, `throw .case` resolves against `throws(E)`, and `Str` length or
/// subscript is rejected instead of compiling to 0.
@Suite("Sugar soundness: typed span literals, let buffers, throw shorthand, Str access")
struct SugarSoundnessTests {
    private func run(_ src: String) throws -> [Bool] {
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        return try AlTestRunner.runTests(checked).map(\.passed)
    }

    @Test("Array literals take the element type of the declared or parameter Span<T>")
    func spanLiteralElementTypes() throws {
        let results = try run(
            """
            mod probe.span_lit
            pub fun sum8(_ xs: Span<u8>) -> u64 {
                var acc: u64 = 0
                for x in xs { acc = acc +% (x as u64) }
                acc
            }
            pub fun sum32(_ xs: Span<u32>) -> u64 {
                var acc: u64 = 0
                for i in 0..xs.count { acc = acc +% (xs[i] as u64) }
                acc
            }
            test "typed binding" {
                let b: Span<u8> = [7, 2, 250]
                sum8(b) == 259 && b.count == 3 && b[2] == 250
            }
            test "argument" { sum8([1, 2, 3]) == 6 && sum32([100000, 1]) == 100001 }
            test "slice of literal" {
                let b: Span<u8> = [1, 2, 3, 4]
                sum8(b[1..3]) == 5
            }
            """
        )
        #expect(results == [true, true, true])
    }

    @Test("A `let` stack buffer passed to a function keeps its pointer and length")
    func letStackBufferBinding() throws {
        let results = try run(
            """
            mod probe.let_buf
            pub fun lenof(_ xs: Span<u8>) -> usize { xs.count }
            test "let buffer" {
                let a: Span<u8> = Span<u8>(stack: 3)
                lenof(a) == 3
            }
            """
        )
        #expect(results == [true])
    }

    @Test("`throw .case` resolves against the function's throws(E) type")
    func throwContextualMember() throws {
        let results = try run(
            """
            mod probe.throw_short
            pub enum E {
                case a
                case b
            }
            pub fun t(_ x: u8) throws(E) -> u8 {
                if x == 0 { throw .a }
                x
            }
            test "throws" {
                do {
                    let _v: u8 = try t(0)
                    false
                } catch _ {
                    true
                }
            }
            """
        )
        #expect(results == [true])
    }

    @Test("String literals iterate with their length; an unsized `Str`'s length or subscript is rejected")
    func strAccess() throws {
        let literal = try run(
            """
            mod probe.str_lit
            pub fun sum8(_ xs: Span<u8>) -> u64 {
                var acc: u64 = 0
                for x in xs { acc = acc +% (x as u64) }
                acc
            }
            test "literal" {
                var k: u64 = 0
                for c in "abc" { k = k +% (c as u64) }
                k == 294 && "abcd".count == 4 && sum8("abc") == 294
            }
            """
        )
        #expect(literal == [true])
        let checked = Checker.check(
            try Parser.parse(
                """
                mod probe.str_access
                pub fun n(_ s: Str) -> usize { s.count }
                pub fun mk() -> Str { "xyz" }
                test "value" {
                    let s: Str = mk()
                    s[0] == 120
                }
                """
            )
        )
        let flagged = Set(
            checked.diagnostics.filter { $0.message.contains("has no known length") }.compactMap(\.functionName)
        )
        #expect(flagged == ["n", "test value"], "got \(checked.diagnostics)")
    }
}
