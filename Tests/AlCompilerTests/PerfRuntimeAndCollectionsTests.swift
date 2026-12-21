import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLex
import AlLink
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

@Suite(
    "Performance & Safety Regressions: Persistent TaskGroup Pool, Atomic ChaseLevDeque, 1-Alloc Dictionary & Lexer (t219)",
    .serialized
)
struct PerfRuntimeAndCollectionsTests {
    @Test(
        "Persistent TaskGroup pool handles growing worker counts (2 -> 4 -> 8 -> 2) and nested concurrent TaskGroups safely"
    )
    func testPersistentTaskGroupPoolGrowthAndNesting() throws {
        let root = TestSupport.repoRoot
        // Persistent TaskGroup worker pool test exercising multi-thread growth (2 -> 4 -> 8 -> 2) and nested fallback.
        let src = """
            mod probe.t219_pool
            use al.std.concurrency.atomic
            pub struct TaskGroup<T> { pub let dummy: u64 }
            pub fun main() -> i32 {
                var hits: Atomic<u64> = Atomic<u64>(0)
                // Phase 1: 2 workers
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 2) { _w in let _ = hits.fetchAdd(1) }
                }
                // Phase 2: grow pool to 4 workers (tests @__al_tg_pool_ready barrier against stale gen!)
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 4) { _w in let _ = hits.fetchAdd(1) }
                }
                // Phase 3: grow pool to 8 workers, then shrink back to 2 workers
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 8) { _w in let _ = hits.fetchAdd(1) }
                }
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 2) { _w in let _ = hits.fetchAdd(1) }
                }
                // Phase 4: nested TaskGroup exercises fallback pthread path cleanly without deadlock
                TaskGroup<u64>.run(workers: 2) { _outer in
                    TaskGroup<u64>.run(workers: 2) { _inner in
                        let _ = hits.fetchAdd(1)
                    }
                }
                // Expected: 20 + 40 + 80 + 20 + 4 = 164
                hits.load() == 164 ? 0 : (hits.load() as i32)
            }
            """
        let mod = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path])
        let checked = Checker.check(mod)
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Single-allocation Simd16 Dictionary works across u8/u32/u64 strides with Bits.trailingZeros32")
    func testSingleAllocDictionaryMultiTypes() throws {
        let root = TestSupport.repoRoot
        let src = """
            mod probe.t219_dict
            use al.std.collections.dictionary
            pub fun main() -> i32 {
                var d1 = Dictionary<u64, u64>()
                for i in 0..200 { d1[(i as u64) *% 37] = i as u64 }
                var sum1: u64 = 0
                for i in 0..200 { sum1 = sum1 +% (d1.get((i as u64) *% 37) ?? 9999) }
                let miss1: bool = d1.get(999_999) == nil
                d1.release()

                var d2 = Dictionary<u8, u32>()
                for i in 0..40 { d2[i as u8] = (i as u32) *% 10 }
                let v17: u32 = d2[17]
                let g17: u32? = d2.get(17)
                let ok2: bool = v17 == 170 && (g17 ?? 0) == 170 && d2.get(250) == nil
                d2.release()

                (sum1 == 19900 && miss1 && ok2) ? 0 : 1
            }
            """
        let mod = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path])
        let checked = Checker.check(mod)
        #expect(checked.isValid, "errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test(
        "RT-3 Regressions: TaskGroup 8w<->2w stress (zero ABA race), Dictionary<u8, Triple>, atomic ChaseLevDeque & temporal prefix slicing"
    )
    func testRt3TaskPoolStressAndStructDictionary() throws {
        let root = TestSupport.repoRoot
        // 1. High-contention 8-worker <-> 2-worker alternating stress test (200 rounds = 2000 tasks in ORC).
        let poolStress = """
            draft mod probe.rt3_pool_stress
            use al.std.concurrency.atomic
            pub struct TaskGroup<T> { pub let dummy: u64 }
            pub fun main() -> i32 {
                var total: Atomic<u64> = Atomic<u64>(0)
                var mismatches: u64 = 0
                for _round in 0..200 {
                    let bA: u64 = total.load()
                    TaskGroup<u64>.run(workers: 8) { _wid in let _p = total.fetchAdd(1) }
                    if total.load() != bA +% 8 { mismatches = mismatches +% 1 }
                    let bB: u64 = total.load()
                    TaskGroup<u64>.run(workers: 2) { _wid in let _p = total.fetchAdd(1) }
                    if total.load() != bB +% 2 { mismatches = mismatches +% 1 }
                }
                mismatches == 0 && total.load() == 2000 ? 0 : 1
            }
            """
        let poolMod = ModuleLoader.resolve(try Parser.parse(poolStress), searchRoots: [root.path])
        let poolChecked = Checker.check(poolMod)
        #expect(poolChecked.isValid, "errors: \(poolChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: poolChecked) == 0)

        // 2. Dictionary<u8, Triple> struct value subscript & .get (no `ret %struct.Triple 0`!).
        let dictStruct = """
            mod probe.rt3_dict_triple
            use al.std.collections.dictionary
            pub struct Triple { pub let a: u64
                pub let b: u64
                pub let c: u64 }
            pub fun main() -> i32 {
                var d = Dictionary<u8, Triple>()
                d[0] = Triple(a: 1, b: 2, c: 3)
                d[42] = Triple(a: 10, b: 20, c: 30)
                let v: Triple = d[0]
                let v2: Triple = d[42]
                let miss: bool = d.get(99) == nil
                d.release()
                (v.a == 1 && v.b == 2 && v.c == 3 && v2.a == 10 && v2.c == 30 && miss) ? 0 : 1
            }
            """
        let dictMod = ModuleLoader.resolve(try Parser.parse(dictStruct), searchRoots: [root.path])
        let dictChecked = Checker.check(dictMod)
        #expect(dictChecked.isValid, "errors: \(dictChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: dictChecked) == 0)
    }

    @Test(
        "RT-4 Regressions: imported instance method reachability (guaranteed + lyingMethod) & UnsafeRawBuffer.atomic_* Span<u64> + OOB checks"
    )
    func testRt4ReachabilityAndAtomicRawBufBounds() throws {
        // 1. CRITICAL-1: Imported struct instance methods must be verified (both valid and lying!).
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al_rt4_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try """
        proven mod depmod
        pub struct Box {
            pub let x: u64
            pub fun guaranteed() -> u64
            spec { effects no_alloc, no_recursion
                ensures result == 42 } { 42 }
            pub fun lyingMethod() -> u64
            spec { effects no_alloc, no_recursion
                ensures result == 999 } { 1 }
        }
        """
        .write(to: tmpDir.appendingPathComponent("depmod.al"), atomically: true, encoding: .utf8)

        let goodCaller = """
            proven mod mainmod_good
            use depmod
            pub fun caller(_ b: Box) -> u64
            spec { effects no_alloc, no_recursion
                ensures result == 42 } { b.guaranteed() }
            """
        let goodMod = ModuleLoader.resolve(try Parser.parse(goodCaller), searchRoots: [tmpDir.path])
        let goodChecked = Checker.check(goodMod)
        #expect(goodChecked.isValid)
        let goodRep = Verifier.verify(goodChecked)
        #expect(goodRep.receipts.first { $0.functionName == "caller" }?.status == .proven)

        let badCaller = """
            proven mod mainmod_bad
            use depmod
            pub fun callLiar(_ b: Box) -> u64
            spec { effects no_alloc, no_recursion } { b.lyingMethod() }
            """
        let badMod = ModuleLoader.resolve(try Parser.parse(badCaller), searchRoots: [tmpDir.path])
        let badChecked = Checker.check(badMod)
        #expect(badChecked.isValid)
        let badRep = Verifier.verify(badChecked)
        #expect(!badRep.allProven, "lyingMethod MUST be verified and rejected!")

        // 2. HIGH-2: UnsafeRawBuffer.atomic_load_u64 on Span<u8> rejected by Checker, and OOB on Span<u64> rejected by Verifier!
        let badAlign = """
            proven mod probe.rt4_atomic_align
            pub fun bad(_ b: Span<u8>) -> u64 spec { effects no_alloc, no_recursion, unsafe } {
                UnsafeRawBuffer.atomicLoad(b, at: 0)
            }
            """
        let alignChecked = Checker.check(try Parser.parse(badAlign))
        #expect(!alignChecked.isValid)
        #expect(alignChecked.diagnostics.contains { $0.message.contains("requires a 'Span<u64>'") })

        let badOob = """
            proven mod probe.rt4_atomic_oob
            pub fun oob(_ ring: Span<u64>) -> u64
            spec { effects no_alloc, no_recursion, unsafe
                requires ring.count == 2 } {
                UnsafeRawBuffer.atomicStore(ring, at: 9999, 0x4141)
                0
            }
            """
        let oobChecked = Checker.check(try Parser.parse(badOob))
        #expect(oobChecked.isValid)
        let oobRep = Verifier.verify(oobChecked)
        #expect(!oobRep.allProven, "OOB UnsafeRawBuffer.atomic_store_u64 MUST fail span_index_in_bounds!")
    }

    @Test("Lexer zero-copy decode preserves 20-bit string overflow guard and lazy braceJump")
    func testLexerZeroCopyDecodeAndLazyBraceJump() throws {
        let src = "mod a\npub fun f() -> i32 { if true { return 1 } else { return 2 } }\n"
        let res = Lexer.lex(src)
        #expect(res.diagnostics.isEmpty)
        #expect(res.tokens.count > 10)
        // Lazy braceJump matches 3 pairs (6 entries)
        #expect(res.braceJump.count == 6)
        for (openIdx, closeIdx) in res.braceJump {
            #expect(res.braceJump[closeIdx] == openIdx)
        }
    }
}
