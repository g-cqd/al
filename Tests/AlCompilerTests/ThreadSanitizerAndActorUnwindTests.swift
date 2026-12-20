internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Slice C7a & H4 Addendum: --sanitize=thread (TSan) & Un-awaited async let Normal Block Exit")
struct ThreadSanitizerAndActorUnwindTests {
    @Test("RT-34 Addendum CRITICAL-1: un-awaited async let hitting normal block exit releases actor lock cleanly")
    func unawaitedAsyncLetNormalBlockExitReleasesActorLock() throws {
        let src = """
            mod test.rt34_addendum_block_exit

            global actor A {}
            isolated(A) pub async fun callA() -> i32 { 42 }
            pub async fun trampoline() -> i32 { await callA() }
            isolated(A) pub async fun normalEnd() -> i32 {
                async let w: i32 = trampoline()
                1
            }

            actor BoxActor {
                var v: i32
                pub fun ping() -> i32 { self.v }
                pub async mutating fun normalEndInst() -> i32 {
                    async let w: i32 = await self.ping()
                    self.v = 7
                    self.v
                }
            }

            test "un-awaited async let at normal block exit never deadlocks global or instance actor" {
                let r1: i32 = await normalEnd()
                var b: BoxActor = BoxActor(v: 3)
                let r2: i32 = await b.normalEndInst()
                r1 == 1 && r2 == 7
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        let outcomes = try AlTestRunner.runTests(checked, sanitizeThread: true)
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.passed == true)
    }

    @Test("C7a IR: sanitizeThread emits sanitize_thread on functions, TaskGroup/async-let/closure thunks, and pool")
    func sanitizeThreadIRAttributes() throws {
        let src = """
            mod test.tsan_ir

            pub struct TaskGroup<T> { pub let dummy: u64 }

            pub fun pureAdd(a: u64, b: u64) -> u64 { a +% b }

            pub async fun runWork() -> u64 {
                let f: (u64) -> u64 = { x in x +% 1 }
                TaskGroup<u64>.run(workers: 2) { wid in
                    let _ = f(wid)
                }
                async let r: u64 = pureAdd(a: 3, b: 4)
                await r
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64, sanitizeThread: true)
        #expect(
            ir.contains(
                "define i64 @pureAdd(i64 noundef %a, i64 noundef %b) local_unnamed_addr nounwind sanitize_thread"
            )
        )
        #expect(!ir.contains("memory(none)"))
        #expect(ir.contains("define internal ptr @__al_tg_pool_loop(ptr %id_ptr) nounwind sanitize_thread"))
        #expect(ir.contains("define internal ptr @__al_task_worker_"))
        #expect(ir.contains("define internal ptr @__al_al_worker_"))
        #expect(ir.contains("define internal i64 @__al_cl_"))
        for line in ir.split(separator: "\n") where line.hasPrefix("define ") {
            #expect(
                line.contains("sanitize_thread"),
                "Expected sanitize_thread on every emitted function definition: \(line)"
            )
        }

        let plainIR = LLVMEmitter.emit(checked, sanitizeThread: false)
        #expect(!plainIR.contains("sanitize_thread"))
    }

    @Test("C7a Live TSan: synchronized TaskGroup + global actor + Atomic passes with zero TSan warnings")
    func liveThreadSanitizerCleanSuite() throws {
        let src = """
            mod test.tsan_live_clean

            pub struct Atomic<T> { pub var value: T }
            pub struct TaskGroup<T> { pub let dummy: u64 }

            global actor CounterActor {}
            isolated(CounterActor) pub fun bump(_ x: u64) -> u64 { x +% 1 }

            test "synchronized TaskGroup + actor + Atomic + async let is TSan-clean" {
                var acc: Atomic<u64> = Atomic<u64>(0)
                await TaskGroup<u64>.run(workers: 4) { wid in
                    let v: u64 = await bump(wid)
                    let _ = acc.fetchAdd(v)
                }
                async let a: u64 = bump(10)
                async let b: u64 = bump(20)
                let total: u64 = acc.load() +% (await a) +% (await b)
                total == (1 + 2 + 3 + 4) + 11 + 21
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        let outcomes = try AlTestRunner.runTests(checked, sanitizeThread: true)
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.passed == true)
    }

    @Test("C7a Live TSan: unsynchronized UnsafeRawBuffer write across 2 workers is caught by ThreadSanitizer")
    func liveThreadSanitizerDetectsDataRace() throws {
        let src = """
            mod test.tsan_live_race

            pub struct TaskGroup<T> { pub let dummy: u64 }

            test "unsynchronized shared UnsafeRawBuffer write triggers ThreadSanitizer data race" {
                unsafe {
                    let buf: u64 = UnsafeRawBuffer.alloc(bytes: 16)
                    defer { UnsafeRawBuffer.free(buf) }
                    TaskGroup<u64>.run(workers: 2) { wid in
                        for i in 0..4000 {
                            let prev: u64 = UnsafeRawBuffer.load<u64>(buf, at: 0)
                            UnsafeRawBuffer.store<u64>(buf, at: 0, prev +% wid +% (i as u64))
                        }
                    }
                    UnsafeRawBuffer.load<u64>(buf, at: 0) >= 0
                }
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        do {
            _ = try AlTestRunner.runTests(checked, sanitizeThread: true)
            Issue.record("Expected ThreadSanitizer to detect the unsynchronized UnsafeRawBuffer data race")
        } catch {
            #expect(error.message.contains("failed under ThreadSanitizer"))
            #expect(error.message.contains("ThreadSanitizer"))
            #expect(error.message.contains("data race"))
        }
    }

    @Test("TaskGroup.run bare early return emits ret ptr null (with defer cleanup) instead of ret void")
    func taskGroupBareEarlyReturnEmitsNullPtr() throws {
        let src = """
            mod test.tg_early_return

            pub struct Atomic<T> { pub var value: T }
            pub struct TaskGroup<T> { pub let dummy: u64 }

            test "bare return inside TaskGroup.run worker runs defer and returns ptr null" {
                var defers: Atomic<u64> = Atomic<u64>(0)
                var afters: Atomic<u64> = Atomic<u64>(0)
                TaskGroup<u64>.run(workers: 4) { wid in
                    defer { let _ = defers.fetchAdd(1) }
                    if wid < 2 { return }
                    let _ = afters.fetchAdd(1)
                }
                defers.load() == 4 && afters.load() == 2
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        let ir = LLVMEmitter.emit(checked)
        let workerBody = try #require(
            ir.components(separatedBy: "define internal ptr @__al_task_worker_1(").dropFirst().first?
                .components(separatedBy: "\n}\n").first
        )
        #expect(!workerBody.contains("ret void"))
        #expect(workerBody.contains("ret ptr null"))

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.passed == true)

        let tsanOutcomes = try AlTestRunner.runTests(checked, sanitizeThread: true)
        #expect(tsanOutcomes.count == 1)
        #expect(tsanOutcomes.first?.passed == true)
    }

    @Test("H4 refined (b): await TaskGroup.run releases actor lock, sync compute TaskGroup.run keeps lock held")
    func taskGroupActorLockReleaseOnlyWhenAwaited() throws {
        let src = """
            mod test.tg_actor_lock_policy

            pub struct Atomic<T> { pub var value: T }
            pub struct TaskGroup<T> { pub let dummy: u64 }

            global actor Db {}

            isolated(Db) pub fun pingDb(_ x: u64) -> u64 { x +% 1 }

            isolated(Db) pub async fun awaitedGroup() -> u64 {
                var acc: Atomic<u64> = Atomic<u64>(0)
                await TaskGroup<u64>.run(workers: 4) { wid in
                    let v: u64 = await pingDb(wid)
                    let _ = acc.fetchAdd(v)
                }
                acc.load()
            }

            isolated(Db) pub fun syncComputeGroup() -> u64 {
                var acc: Atomic<u64> = Atomic<u64>(0)
                TaskGroup<u64>.run(workers: 4) { wid in
                    let _ = acc.fetchAdd(wid +% 1)
                }
                acc.load()
            }

            test "awaited TaskGroup.run unlocks Db and sync compute TaskGroup.run stays locked" {
                let a: u64 = await awaitedGroup()
                let b: u64 = await syncComputeGroup()
                a == 10 && b == 10
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Check errors: \(checked.diagnostics.map(\.message))")

        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        // Extract @syncComputeGroup body and assert it unlocks only ONCE (in epilogue), NOT mid-function!
        let syncBody = try #require(
            ir.components(separatedBy: "define i64 @syncComputeGroup(").dropFirst().first?
                .components(separatedBy: "\n}\n").first
        )
        let syncUnlocks = syncBody.components(separatedBy: "os_unfair_lock_unlock").count - 1
        #expect(syncUnlocks == 1, "Expected sync compute TaskGroup.run to keep actor lock held (only epilogue unlock)")

        // Extract @awaitedGroup body and assert it unlocks TWICE (before TaskGroup.run + epilogue)!
        let awaitedBody = try #require(
            ir.components(separatedBy: "define i64 @awaitedGroup(").dropFirst().first?
                .components(separatedBy: "\n}\n").first
        )
        let awaitedUnlocks = awaitedBody.components(separatedBy: "os_unfair_lock_unlock").count - 1
        #expect(awaitedUnlocks >= 2, "Expected awaited TaskGroup.run to release actor lock around worker dispatch")

        let outcomes = try AlTestRunner.runTests(checked, sanitizeThread: true)
        #expect(outcomes.count == 1)
        #expect(outcomes.first?.passed == true)
    }
}
