import AlCheck
import AlLink
import AlLint
import AlParse
import Testing

@Suite("async defer, async defer on_error, async linear auto-release & actor safety")
struct AsyncDeferTests {
    @Test("async defer & async defer(on_error) execute in LIFO order across normal, early return, loop break & throw")
    func testAsyncDeferExecutionAndLIFO() throws {
        let parsed = try Parser.parse(AsyncDeferSources.lifoAndErrors)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("Linear struct with async fun release(move self) auto-synthesizes async defer { await x.release() }")
    func testAsyncLinearAutoRelease() throws {
        let parsed = try Parser.parse(AsyncDeferSources.asyncAutoRelease)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("isolated(Actor) async fun with async defer { await otherActor } releases/reacquires lock without deadlock")
    func testActorIsolatedAsyncDeferNoDeadlock() throws {
        let parsed = try Parser.parse(AsyncDeferSources.actorAsyncDefer)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("Static safety rejections: async defer in sync fun, await/async let in sync defer, async release in sync fun")
    func testAsyncDeferStaticRejections() throws {
        let c1 = Checker.check(try Parser.parse(AsyncDeferSources.rejSyncAsyncDefer))
        #expect(!c1.isValid)
        #expect(c1.diagnostics.contains { $0.message.contains("'async defer' can only be used inside an 'async'") })

        let c2 = Checker.check(try Parser.parse(AsyncDeferSources.rejAwaitInSyncDefer))
        #expect(!c2.isValid)
        #expect(
            c2.diagnostics.contains { $0.message.contains("'await' inside a 'defer' block requires 'async defer'") }
        )

        let c3 = Checker.check(try Parser.parse(AsyncDeferSources.rejAwaitInSyncOnErr))
        #expect(!c3.isValid)
        #expect(
            c3.diagnostics.contains { $0.message.contains("'await' inside a 'defer' block requires 'async defer'") }
        )

        let c4 = Checker.check(try Parser.parse(AsyncDeferSources.rejAsyncLetInSyncDefer))
        #expect(!c4.isValid)
        #expect(
            c4.diagnostics.contains { $0.message.contains("'async let' inside a 'defer' block requires 'async defer'") }
        )

        let c5 = Checker.check(try Parser.parse(AsyncDeferSources.rejAsyncLinearInSync))
        #expect(!c5.isValid)
        #expect(c5.diagnostics.contains { $0.message.contains("linear value") })
    }
}

private enum AsyncDeferSources {
    static let lifoAndErrors: String = #"""
        mod test.async_defer_exec

        pub enum CleanupErr { case boom }

        async fun record(_ log: u64, _ code: u64) {
            unsafe {
                let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                UnsafeRawBuffer.store<u64>(log, at: n +% 1, code)
                UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
            }
        }

        async fun normalAndEarly(_ log: u64, early: bool) -> u32 {
            async defer { await record(log, 1) }
            defer {
                unsafe {
                    let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                    UnsafeRawBuffer.store<u64>(log, at: n +% 1, 2)
                    UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
                }
            }
            if early { return 10 }
            async defer { await record(log, 3) }
            20
        }

        async fun throwingPath(_ log: u64, fail: bool) throws(CleanupErr) -> u32 {
            async defer { await record(log, 10) }
            async defer on_error { await record(log, 20) }
            async defer(on_err) { await record(log, 30) }
            if fail { throw .boom }
            99
        }

        async fun loopBreakPath(_ log: u64) -> u32 {
            var sum: u32 = 0
            for i in 0..5 {
                async defer { await record(log, 100 +% (i as u64)) }
                sum = sum +% (i as u32)
                if i == 2 { break }
            }
            sum
        }

        suite "async defer runtime" {
            test "LIFO normal, early return, on_error throw, and loop break" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 256) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }

                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r1: u32 = await normalAndEarly(log, early: false)
                let ok1: bool = unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 1
                }

                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r2: u32 = await normalAndEarly(log, early: true)
                let ok2: bool = unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 1
                }

                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r3: u32 = do { try await throwingPath(log, fail: false) } catch _ { 0 }
                let ok3: bool = r3 == 99 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 1
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 10
                }

                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let threw: bool = do {
                    let _v: u32 = try await throwingPath(log, fail: true)
                    false
                } catch _ { true }
                let ok4: bool = threw && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 30
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 20
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 10
                }

                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r5: u32 = await loopBreakPath(log)
                let ok5: bool = r5 == 3 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 100
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 101
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 102
                }

                r1 == 20 && r2 == 10 && ok1 && ok2 && ok3 && ok4 && ok5
            }
        }
        """#

    static let asyncAutoRelease: String = #"""
        mod test.async_auto_release

        pub linear struct AsyncHandle {
            let log: u64
            let id: u64

            pub fun open(_ log: u64, id: u64) -> AsyncHandle { AsyncHandle(log: log, id: id) }

            pub async fun release(move self) {
                unsafe {
                    let n: u64 = UnsafeRawBuffer.load<u64>(self.log, at: 0)
                    UnsafeRawBuffer.store<u64>(self.log, at: n +% 1, self.id)
                    UnsafeRawBuffer.store<u64>(self.log, at: 0, n +% 1)
                }
            }
        }

        async fun useHandles(_ log: u64) -> u32 {
            let h1: AsyncHandle = AsyncHandle.open(log, id: 11)
            let h2: AsyncHandle = AsyncHandle.open(log, id: 22)
            42
        }

        suite "async auto-release" {
            test "auto-releases async linear handles in LIFO order without manual async defer" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let v: u32 = await useHandles(log)
                v == 42 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 22
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 11
                }
            }
        }
        """#

    static let actorAsyncDefer: String = #"""
        mod test.async_defer_actor

        pub enum ActorErr { case fail }

        global actor AuditActor {}
        global actor WorkerActor {}

        isolated(AuditActor) async fun audit(_ log: u64, _ tag: u64) {
            unsafe {
                let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                UnsafeRawBuffer.store<u64>(log, at: n +% 1, tag)
                UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
            }
        }

        isolated(WorkerActor) async fun work(_ log: u64, shouldFail: bool) throws(ActorErr) -> u32 {
            async defer { await audit(log, 77) }
            async defer on_error { await audit(log, 88) }
            if shouldFail { throw .fail }
            7
        }

        isolated(WorkerActor) async fun ping() -> u32 { 123 }

        suite "actor async defer" {
            test "normal and throwing exits release actor lock cleanly (no deadlock on subsequent call)" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let a: u32 = do { try await work(log, shouldFail: false) } catch _ { 0 }
                let threw: bool = do {
                    let _b: u32 = try await work(log, shouldFail: true)
                    false
                } catch _ { true }
                let alive: u32 = await ping()
                a == 7 && threw && alive == 123 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 77
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 88
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 77
                }
            }
        }
        """#

    static let rejSyncAsyncDefer: String = """
        mod test.rej1
        async fun clean() {}
        fun syncFn() {
            async defer { await clean() }
        }
        """

    static let rejAwaitInSyncDefer: String = """
        mod test.rej2
        async fun clean() {}
        async fun bad() {
            defer { await clean() }
        }
        """

    static let rejAwaitInSyncOnErr: String = """
        mod test.rej3
        async fun clean() {}
        async fun bad() {
            defer on_error { await clean() }
        }
        """

    static let rejAsyncLetInSyncDefer: String = """
        mod test.rej4
        async fun work() -> u32 { 1 }
        async fun bad() {
            defer {
                async let x: u32 = work()
                let _y: u32 = x
            }
        }
        """

    static let rejAsyncLinearInSync: String = """
        mod test.rej5
        pub linear struct AsyncRes {
            let x: u32
            pub async fun release(move self) {}
        }
        fun syncLeak() {
            let _r: AsyncRes = AsyncRes(x: 1)
        }
        """
}
