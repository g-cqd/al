import AlCheck
import AlParse
import Testing

@Suite("Call arguments must be in the same value category as their parameters")
struct ArgumentCategoryTests {
    private func errors(_ src: String) throws -> [String] {
        Checker.check(try Parser.parse("mod probe.categories\n" + src)).diagnostics
            .filter { $0.message.contains("but the parameter expects") }
            .map { "\($0.functionName ?? "") \($0.message)" }
    }

    @Test("Integers, bools, spans and functions cannot stand in for one another")
    func rejectsCategoryMismatches() throws {
        let found = try errors(
            """
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun first(_ s: Span<u64>) -> u64 { s[0] }
            pub fun flag(_ b: bool) -> bool { b }
            pub fun a() -> u64 { apply(4096, 1) }
            pub fun b() -> u64 { first(4096) }
            pub fun c() -> bool { flag(1) }
            pub fun d(_ s: Span<u64>) -> u64 { apply(1, s) }
            """
        )
        #expect(
            found == [
                "a argument 1 of 'apply' is an integer but the parameter expects a function",
                "b argument 1 of 'first' is an integer but the parameter expects a span",
                "c argument 1 of 'flag' is an integer but the parameter expects a bool",
                "d argument 1 of 'apply' is an integer but the parameter expects a function",
                "d argument 2 of 'apply' is a span but the parameter expects an integer"
            ],
            "got \(found)"
        )
    }

    @Test("Widening, literals, closures, methods and generic parameters are accepted")
    func acceptsValidCalls() throws {
        let found = try errors(
            """
            pub struct Acc {
                var total: u64
                pub fun add(mut self, _ v: u64) { self.total = self.total +% v }
            }
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun wide(_ x: u64) -> u64 { x }
            pub fun id<T>(_ x: T) -> T { x }
            pub fun go(_ small: u32) -> u64 {
                var acc: Acc = Acc(total: 0)
                acc.add(3)
                let k: u64 = 2
                apply({ x in x +% k }, wide(5)) +% id(7)
            }
            """
        )
        #expect(found.isEmpty, "got \(found)")
    }

    @Test("Named functions, structs and calls through function-typed locals are category-checked too")
    func namedFunctionsStructsAndIndirectCalls() throws {
        let found = try errors(
            """
            pub struct Pair {
                let a: u64
                let b: u64
            }
            pub fun helper(_ x: u64) -> u64 { x }
            pub fun takeSpan(_ s: Span<u64>) -> u64 { s.count as u64 }
            pub fun takePair(_ p: Pair) -> u64 { p.a }
            pub fun a() -> u64 { takeSpan(helper) }
            pub fun b() -> u64 { takeSpan(Pair(a: 1, b: 2)) }
            pub fun c() -> u64 { takePair(5) }
            pub fun d() -> u64 {
                var buf: Span<u8> = Span<u8>(stack: 4)
                let f: (u64) -> u64 = { x in x +% 1 }
                f(buf)
            }
            pub fun fine() -> u64 {
                let f: (u64) -> u64 = { x in x +% 1 }
                takePair(Pair(a: 1, b: 2)) +% f(3)
            }
            """
        )
        #expect(
            found == [
                "a argument 1 of 'takeSpan' is a function but the parameter expects a span",
                "b argument 1 of 'takeSpan' is a 'Pair' but the parameter expects a span",
                "c argument 1 of 'takePair' is an integer but the parameter expects a 'Pair'",
                "d argument 1 of 'f' is a span but the parameter expects an integer"
            ],
            "got \(found)"
        )
    }
}
