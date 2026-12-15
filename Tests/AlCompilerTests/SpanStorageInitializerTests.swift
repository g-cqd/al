import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// `Span<T>(stack:)`, `(heap:)` and `(mapped:)` choose the storage explicitly, replacing the type-suffixed
/// `StackBuf.alloc_u64` / `HeapBuf.alloc` / `HeapBuf.mmap_u64` calls; heap and mapped storage is released when the
/// binding's scope ends, and every form keeps an exact length for the verifier.
@Suite("Span storage initializers", .serialized)
struct SpanStorageInitializerTests {
    private static let source = """
        proven mod probe.storage
        pub fun stackSum() -> u64
        spec {
            ensures result == 7
        } {
            var s = Span<u64>(stack: 4)
            s[0] = 3
            s[3] = 4
            s[0] + s[3]
        }
        pub fun heapLast(_ n: usize) -> u8
        spec {
            requires n >= 1 && n <= 4096
            ensures result == 9
        } {
            var h = Span<u8>(heap: n)
            h[n - 1] = 9
            h[n - 1]
        }
        pub fun mappedFirst() -> u64
        spec {
            ensures result == 5
        } {
            var m = Span<u64>(mapped: 512)
            m[511] = 5
            m[511]
        }
        test "storage" {
            stackSum() == 7 && heapLast(100) == 9 && mappedFirst() == 5
        }
        """

    @Test("Each storage form type-checks, proves its contract and runs")
    func storageForms() throws {
        let checked = Checker.check(try Parser.parse(Self.source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "\(report.receipts.map { "\($0.functionName): \($0.status)" })")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("An index past a stack span's length is caught by the verifier")
    func stackLengthIsExact() throws {
        let src = """
            proven mod probe.storage_oob
            pub fun outOfBounds() -> u64
            spec {
                ensures result == 0
            } {
                var s = Span<u64>(stack: 4)
                s[4]
            }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        #expect(!report.allProven)
    }

    @Test("Mapped storage exists only for byte and 64-bit elements")
    func mappedElementTypes() throws {
        let src = "mod probe.storage_bad\npub fun f() -> u32 {\n    var m = Span<u32>(mapped: 8)\n    m[0]\n}\n"
        #expect(!Checker.check(try Parser.parse(src)).isValid)
    }

    @Test("A stack span needs a constant count")
    func stackCountMustBeConstant() throws {
        let src = """
            mod probe.stackdyn
            pub fun stackDyn(_ n: usize) -> u64 {
                var b = Span<u64>(stack: n)
                b[0] = 77
                b[0]
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("needs a constant element count") }, "\(diags)")
    }
}
