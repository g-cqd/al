import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import Foundation
import Testing

@Suite("Test Assertion Framework, Diagnostics, Trap & Leak Detection (T2)")
struct TestAssertionFrameworkTests {
    private func checkSource(_ source: String) throws -> CheckedModule {
        let mod = try Parser.parse(source)
        return Checker.check(mod)
    }

    @Test("expect accumulates multiple failures with exact left/right values in ORC JIT and fork AOT")
    func expectAccumulatesFailuresWithExactValues() throws {
        let src = """
            mod t2_expect_accum

            test "all expectations pass" {
                let x: i64 = 42
                let y: f64 = 1.5
                expect(x == 42)
                expect(y == 1.5, "halfway")
                expect(true == true)
            }

            test "multiple expectations accumulate" {
                let a: i64 = 7
                let b: u64 = 10
                expect(a == 42, "first mismatch")
                expect(b > 20, "second mismatch")
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        for timeout: Int? in [nil, 5000] {
            let outcomes = try AlTestRunner.runTests(checked, timeoutMs: timeout)
            #expect(outcomes.count == 2)
            #expect(outcomes[0].passed == true)
            #expect(outcomes[0].failureMessage == nil)
            #expect(outcomes[1].passed == false)
            let msg = try #require(outcomes[1].failureMessage)
            #expect(msg.contains("expect failed: (a == 42) [left=7, right=42]: first mismatch"), "msg: \(msg)")
            #expect(msg.contains("expect failed: (b > 20) [left=10, right=20]: second mismatch"), "msg: \(msg)")
        }
    }

    @Test("require aborts test immediately on failure without running subsequent assertions")
    func requireAbortsImmediatelyAndEvaluatesOnce() throws {
        let src = """
            mod t2_require_abort

            struct Counter {
                var hits: i64
                mutating fun bump() -> i64 {
                    self.hits = self.hits + 1
                    self.hits
                }
            }

            test "require stops early" {
                let x: i64 = 3
                require(x == 99, "must be 99")
                expect(x == 100, "should never run")
            }

            test "expect evaluates comparison operands exactly once" {
                var c: Counter = Counter(hits: 0)
                expect(c.bump() == 1)
                expect(c.hits == 1)
                expect(c.bump() == 999)
                expect(c.hits == 2)
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes[0].passed == false)
        let msg0 = try #require(outcomes[0].failureMessage)
        #expect(msg0.contains("require failed: (x == 99) [left=3, right=99]: must be 99"), "msg0: \(msg0)")
        #expect(!msg0.contains("should never run"), "require did not abort early: \(msg0)")

        // In test 2, c.bump() == 999 fails with left=2, right=999, and c.hits == 2 STILL passes (evaluated once!).
        #expect(outcomes[1].passed == false)
        let msg1 = try #require(outcomes[1].failureMessage)
        #expect(msg1.contains("[left=2, right=999]"), "msg1: \(msg1)")
        #expect(!msg1.contains("c.hits == 2"), "operand was evaluated more than once: \(msg1)")
    }

    @Test("expectTrap passes on deliberate trap and fails cleanly when block does not trap")
    func expectTrapVerifiesTraps() throws {
        let src = """
            mod t2_expect_trap

            fun triggerOob() -> u8 {
                let buf: Span<u8> = Span<u8>.allocate(count: 2)
                let v: u8 = buf[50]
                buf.deallocate()
                v
            }

            test "catches expected trap" {
                expectTrap("oob must trap") {
                    let _v: u8 = triggerOob()
                }
            }

            test "fails when block does not trap" {
                expectTrap("expected trap here") {
                    let _x: i64 = 1 + 1
                }
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes[0].passed == true, "outcomes: \(outcomes)")
        #expect(outcomes[1].passed == false)
        let msg = try #require(outcomes[1].failureMessage)
        #expect(msg.contains("completed without trapping"), "msg: \(msg)")
        #expect(msg.contains("expected trap here"), "msg: \(msg)")
    }

    @Test("checker rejects test assertions outside tests and invalid assertion argument types")
    func checkerValidatesAssertionUsage() throws {
        let outside = try checkSource(
            """
            mod t2_outside
            fun helper() -> void {
                expect(true)
            }
            """
        )
        #expect(!outside.isValid)
        #expect(outside.diagnostics.contains { $0.code == "test-assertion-outside-test" })

        let badCond = try checkSource(
            """
            mod t2_bad_cond
            test "bad" {
                expect(42)
            }
            """
        )
        #expect(!badCond.isValid)
        #expect(badCond.diagnostics.contains { $0.code == "invalid-assertion-condition" })

        let badMsg = try checkSource(
            """
            mod t2_bad_msg
            test "bad msg" {
                expect(true, 123)
            }
            """
        )
        #expect(!badMsg.isValid)
        #expect(badMsg.diagnostics.contains { $0.code == "invalid-assertion-message" })
    }

    @Test("file with both pub fun main() and inline tests runs cleanly in ORC JIT and fork AOT")
    func userMainCoexistsWithInlineTests() throws {
        let src = """
            mod t2_with_main

            pub fun main() -> i32 { 0 }

            test "coexists with main" {
                expect(2 + 2 == 4)
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let jitOutcomes = try AlTestRunner.runTests(checked)
        #expect(jitOutcomes.count == 1 && jitOutcomes[0].passed)

        let forkOutcomes = try AlTestRunner.runTests(checked, timeoutMs: 5000)
        #expect(forkOutcomes.count == 1 && forkOutcomes[0].passed)
    }

    @Test("per-test leak detection passes with defer deallocate and catches unfreed allocations")
    func perTestHeapLeakDetection() throws {
        let src = """
            mod t2_leak_check

            test "clean free via defer" {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                defer { buf.deallocate() }
                buf[0] = 7
                expect(buf[0] == 7)
            }

            test "intentional leak caught" {
                unsafe {
                    let ptr: u64 = UnsafeRawBuffer.alloc(16)
                    expect(ptr != 0)
                }
            }

            test "clean test after leak stays green" {
                var buf: Span<u8> = Span<u8>.allocate(count: 8)
                buf.deallocate()
                expect(true)
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        for timeout: Int? in [nil, 5000] {
            let outcomes = try AlTestRunner.runTests(checked, timeoutMs: timeout, checkLeaks: true)
            #expect(outcomes.count == 3)
            #expect(outcomes[0].passed == true, "defer free should not leak: \(outcomes[0])")
            #expect(outcomes[1].passed == false)
            #expect(
                outcomes[1].failureMessage?.contains("heap leak detected: 1 unfreed allocation") == true,
                "unexpected leak message: \(String(describing: outcomes[1].failureMessage))"
            )
            #expect(outcomes[2].passed == true, "subsequent test should reset leak counter: \(outcomes[2])")
        }
    }

    @Test("require inside defer preserves outer defers and rejects unguarded linear or heap values")
    func requireRespectsOuterDefersAndLinearOwnership() throws {
        // RT-53 HIGH-1a: require(false) inside an inner defer must still run all outer defers (zero heap leak!)
        let deferSrc = """
            mod rt53_require_in_defer

            test "require in inner defer still frees outer defer allocation" {
                let p: u64 = unsafe { UnsafeRawBuffer.alloc(64) }
                defer { unsafe { UnsafeRawBuffer.free(p) } }
                defer {
                    require(1 == 2, "inner defer require")
                    expect(1 == 3, "should not run after inner require")
                }
                expect(true)
            }
            """
        let deferChecked = try checkSource(deferSrc)
        #expect(deferChecked.isValid, "diagnostics: \(deferChecked.diagnostics)")
        for timeout: Int? in [nil, 5000] {
            let outcomes = try AlTestRunner.runTests(deferChecked, timeoutMs: timeout, checkLeaks: true)
            #expect(outcomes.count == 1)
            #expect(outcomes[0].passed == false)
            let msg = try #require(outcomes[0].failureMessage)
            #expect(msg.contains("inner defer require"), "msg: \(msg)")
            #expect(!msg.contains("should not run"), "inner defer continued after require: \(msg)")
            #expect(!msg.contains("heap leak detected"), "outer defer was skipped (leaked!): \(msg)")
        }

        // RT-53 HIGH-1b: require before unconsumed manual linear value or unfreed heap span is rejected at check time
        let linearLeak = try checkSource(
            """
            mod rt53_linear_require
            linear struct Tok {
                let id: i64
                consuming fun destroy() -> void {}
            }
            test "unguarded linear before require" {
                let t: Tok = Tok(id: 1)
                require(1 == 2)
                t.destroy()
            }
            """
        )
        #expect(!linearLeak.isValid, "expected linear leak diagnostic before require")
        #expect(linearLeak.diagnostics.contains { $0.message.contains("linear value 't' is leaked") })

        let heapLeak = try checkSource(
            """
            mod rt53_heap_require
            test "unguarded heap span before require" {
                let b: Span<u8> = Span<u8>.allocate(count: 8)
                require(1 == 2)
                b.deallocate()
            }
            """
        )
        #expect(!heapLeak.isValid, "expected heap-ownership diagnostic before require")
        #expect(heapLeak.diagnostics.contains { $0.code == "heap-ownership" })

        // Guarding with defer makes both linear and heap spans valid!
        let guarded = try checkSource(
            """
            mod rt53_guarded_require
            linear struct Tok {
                let id: i64
                consuming fun destroy() -> void {}
            }
            test "defer-guarded linear and heap before require" {
                let t: Tok = Tok(id: 1)
                defer { t.destroy() }
                let b: Span<u8> = Span<u8>.allocate(count: 8)
                defer { b.deallocate() }
                require(1 == 2, "safe abort")
            }
            """
        )
        #expect(guarded.isValid, "diagnostics: \(guarded.diagnostics)")
        let guardedOutcomes = try AlTestRunner.runTests(guarded, checkLeaks: true)
        #expect(guardedOutcomes.count == 1 && !guardedOutcomes[0].passed)
        #expect(guardedOutcomes[0].failureMessage?.contains("heap leak") == false)
    }

    @Test("RT-54: worker expect propagates, trailing unsafe void passes, expectTrap traps inline ops")
    func rt54WorkerExpectTrailingUnsafeAndInlineTrap() throws {
        // CRITICAL-1: expect(false) inside TaskGroup and async let worker threads propagates cleanly across ORC, AOT & TSan
        let workerSrc = """
            mod rt54_worker_expect

            async test "expect false inside TaskGroup worker" {
                await TaskGroup<u64>.run(workers: 2) { wid in
                    if wid == 1 {
                        expect(1 == 2, "worker failed!")
                    }
                }
                expect(true)
            }

            async test "expect false inside async let worker" {
                async let w: i32 = {
                    expect(3 == 4, "async let failed!")
                    1
                }
                let _v: i32 = await w
                expect(true)
            }

            async test "expect true inside TaskGroup passes cleanly" {
                await TaskGroup<u64>.run(workers: 2) { wid in
                    expect(wid < 2)
                }
            }
            """
        let workerChecked = try checkSource(workerSrc)
        #expect(workerChecked.isValid, "diagnostics: \(workerChecked.diagnostics)")
        for (tsan, timeout): (Bool, Int?) in [(false, nil), (false, 5000), (true, nil)] {
            let outcomes = try AlTestRunner.runTests(workerChecked, sanitizeThread: tsan, timeoutMs: timeout)
            #expect(outcomes.count == 3)
            #expect(outcomes[0].passed == false, "TaskGroup expect(false) must fail (tsan=\(tsan))")
            #expect(
                outcomes[0].failureMessage?.contains("worker failed!") == true,
                "msg0: \(String(describing: outcomes[0].failureMessage))"
            )
            #expect(outcomes[1].passed == false, "async let expect(false) must fail (tsan=\(tsan))")
            #expect(
                outcomes[1].failureMessage?.contains("async let failed!") == true,
                "msg1: \(String(describing: outcomes[1].failureMessage))"
            )
            #expect(outcomes[2].passed == true, "TaskGroup expect(true) must pass (tsan=\(tsan)): \(outcomes[2])")
        }

        // HIGH-1: void test whose body ends with `unsafe { ... }` passes cleanly
        let unsafeVoidSrc = """
            mod rt54_unsafe_void

            test "unsafe block wrapping expect(true) passes" {
                unsafe {
                    let p: u64 = UnsafeRawBuffer.alloc(16)
                    expect(p != 0)
                    UnsafeRawBuffer.free(p)
                }
            }
            """
        let unsafeVoidChecked = try checkSource(unsafeVoidSrc)
        #expect(unsafeVoidChecked.isValid, "diagnostics: \(unsafeVoidChecked.diagnostics)")
        let unsafeOutcomes = try AlTestRunner.runTests(unsafeVoidChecked, checkLeaks: true)
        #expect(unsafeOutcomes.count == 1 && unsafeOutcomes[0].passed, "outcomes: \(unsafeOutcomes)")

        // HIGH-2: expectTrap closure emits runtime checks so inline div0 and u8 overflow trap!
        let inlineTrapSrc = """
            mod rt54_inline_trap

            test "expectTrap catches inline div0 and overflow" {
                expectTrap("inline div0") {
                    var d: i32 = 0
                    let _x: i32 = 1 / d
                }
                expectTrap("inline u8 overflow") {
                    var a: u8 = 250
                    var b: u8 = 10
                    let _c: u8 = a + b
                }
            }
            """
        let trapChecked = try checkSource(inlineTrapSrc)
        #expect(trapChecked.isValid, "diagnostics: \(trapChecked.diagnostics)")
        let trapOutcomes = try AlTestRunner.runTests(trapChecked)
        #expect(trapOutcomes.count == 1 && trapOutcomes[0].passed, "outcomes: \(trapOutcomes)")

        // RT-55 HIGH-1: require(...) inside TaskGroup, async let, or expectTrap closure is rejected at check time
        let reqInTaskGroup = try checkSource(
            """
            mod rt55_req_tg
            test "require in taskgroup" {
                TaskGroup<u64>.run(workers: 2) { wid in
                    if wid == 1 { require(1 == 2, "nope") }
                }
            }
            """
        )
        #expect(!reqInTaskGroup.isValid)
        #expect(reqInTaskGroup.diagnostics.contains { $0.code == "require-in-detached-code" })

        let reqInAsyncLet = try checkSource(
            """
            mod rt55_req_al
            async test "require in async let" {
                async let w: i32 = {
                    require(1 == 2, "nope")
                    1
                }
                let _v: i32 = await w
            }
            """
        )
        #expect(!reqInAsyncLet.isValid)
        #expect(reqInAsyncLet.diagnostics.contains { $0.code == "require-in-detached-code" })

        let reqInTrap = try checkSource(
            """
            mod rt55_req_trap
            test "require in expectTrap" {
                expectTrap {
                    require(false)
                }
            }
            """
        )
        #expect(!reqInTrap.isValid)
        #expect(reqInTrap.diagnostics.contains { $0.code == "require-in-detached-code" })

        // RT-56 MEDIUM-1: zero-param let-bound `{ ... }` closure is also rejected as detached code
        let reqInLetClosure = try checkSource(
            """
            mod rt56_let_closure
            test "require in let-bound void closure" {
                let f: () -> void = {
                    require(false, "cl_void")
                }
                f()
            }
            """
        )
        #expect(!reqInLetClosure.isValid)
        #expect(reqInLetClosure.diagnostics.contains { $0.code == "require-in-detached-code" })
    }

    @Test("std/testing/expect.al passes check, verify, and all native tests")
    func stdTestingExpectModulePasses() throws {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("std/testing/expect.al").path
        let src = try String(contentsOfFile: path, encoding: .utf8)
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked, checkLeaks: true)
        #expect(outcomes.count == 3)
        let allPassed = outcomes.allSatisfy(\.passed)
        #expect(allPassed, "outcomes: \(outcomes)")
    }
}
