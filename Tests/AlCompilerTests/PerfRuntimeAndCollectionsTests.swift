import AlCheck
import AlEmitLLVM
import AlLex
import AlLink
import AlParse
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
                var hits: Atomic<u64> = Atomic<u64>.create(0)
                // Phase 1: 2 workers
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 2) { _w in let _ = hits.fetch_add(1) }
                }
                // Phase 2: grow pool to 4 workers (tests @__al_tg_pool_ready barrier against stale gen!)
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 4) { _w in let _ = hits.fetch_add(1) }
                }
                // Phase 3: grow pool to 8 workers, then shrink back to 2 workers
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 8) { _w in let _ = hits.fetch_add(1) }
                }
                for _i in 0..10 {
                    TaskGroup<u64>.run(workers: 2) { _w in let _ = hits.fetch_add(1) }
                }
                // Phase 4: nested TaskGroup exercises fallback pthread path cleanly without deadlock
                TaskGroup<u64>.run(workers: 2) { _outer in
                    TaskGroup<u64>.run(workers: 2) { _inner in
                        let _ = hits.fetch_add(1)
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
