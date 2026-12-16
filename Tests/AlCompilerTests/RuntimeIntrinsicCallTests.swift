import AlCheck
import AlLink
import AlParse
import Foundation
import Testing

/// A method call on a struct value must name a declared method, a function-typed field, or a runtime intrinsic
/// of that struct's type; atomic operations are type- and arity-checked and have Swift-style spellings.
@Suite("Runtime intrinsic method calls", .serialized)
struct RuntimeIntrinsicCallTests {
    private func check(_ source: String) throws -> CheckedModule {
        Checker.check(ModuleLoader.resolve(try Parser.parse(source), searchRoots: [TestSupport.repoRoot.path]))
    }

    @Test("Swift-style atomic operations, with an ordering argument on load/store")
    func atomicSpellings() throws {
        let checked = try check(
            """
            mod probe.atomics
            use al.std.concurrency.atomic
            test "atomics" {
                var counter: Atomic<u64> = Atomic<u64>(10)
                let previous: u64 = counter.fetchAdd(5)
                let again: u64 = counter.fetchSubtract(3)
                let swapped: bool = counter.compareExchange(expected: 12, desired: 99)
                counter.store(7, ordering: .sequentiallyConsistent)
                let strong: u64 = counter.load(ordering: .sequentiallyConsistent)
                counter.store(8, ordering: .releasing)
                let weak: u64 = counter.load(ordering: .acquiring)
                previous == 10 && again == 15 && swapped && strong == 7 && weak == 8 && counter.load() == 8
            }
            """
        )
        #expect(checked.isValid, "\(checked.diagnostics.map(\.message))")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("Wrong result types, extra arguments, unknown orderings and unknown methods are rejected")
    func invalidCalls() throws {
        let diags = try check(
            """
            mod probe.badcalls
            use al.std.concurrency.atomic
            pub struct Plain {
                pub var v: u64
            }
            pub fun wrongType() -> bool {
                var counter: Atomic<u64> = Atomic<u64>(1)
                let x: bool = counter.load()
                x
            }
            pub fun extraArguments() -> u64 {
                var counter: Atomic<u64> = Atomic<u64>(1)
                counter.load(1, 2, 3)
            }
            pub fun relaxed() -> u64 {
                var counter: Atomic<u64> = Atomic<u64>(1)
                counter.load(ordering: .relaxed)
            }
            pub fun noSuchOperation() -> u64 {
                var counter: Atomic<u64> = Atomic<u64>(1)
                counter.frobnicate()
            }
            pub fun intrinsicOnPlainStruct() -> u64 {
                var p: Plain = Plain(v: 1)
                p.load()
            }
            """
        )
        .diagnostics.map { "\($0.functionName ?? ""): \($0.message)" }
        #expect(diags.contains { $0.hasPrefix("wrongType:") && $0.contains("type mismatch") }, "\(diags)")
        #expect(diags.contains { $0.hasPrefix("extraArguments:") && $0.contains("takes 0 argument(s), got 3") })
        #expect(diags.contains { $0.hasPrefix("relaxed:") && $0.contains("takes 0 argument(s), got 1") })
        #expect(diags.contains { $0.contains("'Atomic' has no operation named 'frobnicate'") })
        #expect(diags.contains { $0.contains("type 'Plain' has no method 'load'") })
    }
}
