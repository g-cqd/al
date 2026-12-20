internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Testing

@Suite("Whole-program single-thread atomic demotion pass (t251)")
struct AtomicDemotionTests {
    private static let atomicStub = """
        pub struct Atomic<T> {
            var value: T
            pub init(_ initial: T) { Atomic<T>(value: initial) }
        }
        """

    @Test("Closed single-threaded program demotes Atomic<u64> ops to plain loads/stores/arithmetic")
    func demotesSingleThreadedAtomics() throws {
        let src = """
            safe mod probe.t251_single
            \(Self.atomicStub)
            pub fun main() -> u64 {
                var a: Atomic<u64> = Atomic<u64>(10)
                let prev = a.fetchAdd(5)
                a.store(prev + 20)
                let ok = a.compareExchange(expected: 30, desired: 42)
                if ok { return a.load() }
                return 0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(LLVMEmitter.isProvablySingleThreaded(checked))

        // Default (library / non-whole-program) emission preserves full LLVM atomics.
        let libIR = LLVMEmitter.emit(checked, wholeProgram: false)
        #expect(libIR.contains("atomicrmw add"))
        #expect(libIR.contains("cmpxchg"))
        #expect(libIR.contains("load atomic"))
        #expect(libIR.contains("store atomic"))

        // Whole-program single-threaded emission demotes all Atomic<T> ops to plain scalar instructions.
        let wpIR = LLVMEmitter.emit(checked, wholeProgram: true)
        #expect(!wpIR.contains("atomicrmw"))
        #expect(!wpIR.contains("cmpxchg"))
        #expect(!wpIR.contains("load atomic"))
        #expect(!wpIR.contains("store atomic"))
        #expect(wpIR.contains("aload_demoted"))
        #expect(wpIR.contains("armw_old"))
        #expect(wpIR.contains("cx_ok"))
    }

    @Test("Program containing an actor or async function refuses atomic demotion")
    func preservesAtomicsWhenConcurrencyPresent() throws {
        let src = """
            safe mod probe.t251_concurrent
            \(Self.atomicStub)
            pub actor Worker {
                var count: u64
                pub mutating fun bump() { self.count = self.count +% 1 }
            }
            pub fun main() -> u64 {
                var a: Atomic<u64> = Atomic<u64>(1)
                return a.fetchAdd(1)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(!LLVMEmitter.isProvablySingleThreaded(checked))

        let wpIR = LLVMEmitter.emit(checked, wholeProgram: true)
        #expect(wpIR.contains("atomicrmw add"))
    }
}
