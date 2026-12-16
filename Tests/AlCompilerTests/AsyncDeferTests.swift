import AlCheck
import AlLink
import AlLint
import AlParse
import AlVerify
import Testing

@Suite("Unified async-capable defer, defer { error in ... }, actor auto-release & RT-10-10 safety")
struct AsyncDeferTests {
    @Test("Unified defer supports await, defer { error in if let error ... }, LIFO normal/early/loop/throw")
    func testUnifiedDeferWithAsyncAndErrorBinding() throws {
        let parsed = try Parser.parse(UnifiedDeferSources.lifoAndErrorBinding)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("Linear struct with async fun release(move self) auto-releases in async fun AND inside actor methods")
    func testAsyncLinearAutoReleaseInFunctionAndActor() throws {
        let parsed = try Parser.parse(UnifiedDeferSources.asyncAutoReleaseAndActor)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("isolated(Actor) async fun with defer { error in if let error { await otherActor } } avoids deadlock")
    func testActorIsolatedAsyncDeferWithErrorNoDeadlock() throws {
        let parsed = try Parser.parse(UnifiedDeferSources.actorDeferError)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("guard let error else { return } inside defer exits ONLY that defer (preserves return value & outer defers)")
    func testGuardLetEarlyReturnInsideDefer() throws {
        let parsed = try Parser.parse(UnifiedDeferSources.guardLetEarlyReturnInDefer)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT verify failed: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed)
    }

    @Test("RT-10-10 & RT-10-11 static safety: value return, break/throw/try escaping defer, non-throwing error defer")
    func testDeferStaticSafetyRejections() throws {
        let c1 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejAwaitInSyncFnDefer))
        #expect(!c1.isValid)
        #expect(c1.diagnostics.contains { $0.message.contains("'await'") })

        let c2 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejReturnInDefer))
        #expect(!c2.isValid)
        #expect(
            c2.diagnostics.contains { $0.message.contains("'return' inside a 'defer' block cannot return a value") }
        )

        let c3 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejTryEscapingDefer))
        #expect(!c3.isValid)
        #expect(c3.diagnostics.contains { $0.message.contains("'try' cannot propagate errors out of a 'defer'") })

        let c4 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejThrowEscapingDefer))
        #expect(!c4.isValid)
        #expect(c4.diagnostics.contains { $0.message.contains("'throw' cannot exit a 'defer'") })

        let c5 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejBreakEscapingDefer))
        #expect(!c5.isValid)
        #expect(c5.diagnostics.contains { $0.message.contains("'break' / 'continue' cannot transfer control") })

        let c6 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejAsyncLinearInSync))
        #expect(!c6.isValid)
        #expect(c6.diagnostics.contains { $0.message.contains("linear value") })

        // RT-10-11 MEDIUM-1: defer { error in ... } in non-throwing function is cleanly rejected
        let c7 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejDeferErrorInNonThrowing))
        #expect(!c7.isValid)
        #expect(c7.diagnostics.contains { $0.message.contains("requires a 'throws' function") })

        // Early `return` inside `defer` before consuming an outer linear resource must reject the leak
        let c8 = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.rejOuterLinearLeakOnDeferEarlyReturn))
        #expect(!c8.isValid)
        #expect(c8.diagnostics.contains { $0.message.contains("linear value") })

        // Local loop break inside defer and caught try inside defer are both allowed!
        let okLocal = Checker.check(try Parser.parse(UnifiedDeferNegativeSources.allowLocalLoopAndDoCatchInDefer))
        #expect(okLocal.isValid, "Valid local loop/do-catch in defer rejected: \(okLocal.diagnostics)")
        let verifyReport = Verifier.verify(okLocal)
        #expect(verifyReport.allProven, "FormalSAT verify failed on defer { error in ... }: \(verifyReport.receipts)")
    }
}

private enum UnifiedDeferSources {
    static let lifoAndErrorBinding: String = #"""
        mod test.unified_defer_exec

        pub enum CleanupErr {
            case boom(u64)
            case mild
        }

        async fun record(_ log: u64, _ code: u64) {
            unsafe {
                let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                UnsafeRawBuffer.store<u64>(log, at: n +% 1, code)
                UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
            }
        }

        async fun normalAndEarly(_ log: u64, early: bool) -> u32 {
            defer { await record(log, 1) }
            defer {
                unsafe {
                    let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                    UnsafeRawBuffer.store<u64>(log, at: n +% 1, 2)
                    UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
                }
            }
            if early { return 10 }
            defer { await record(log, 3) }
            20
        }

        async fun throwingPath(_ log: u64, failCode: u64) throws(CleanupErr) -> u32 {
            defer { error in
                if let error {
                    switch error {
                        case .boom(let v) {
                            await record(log, v)
                        }
                        case .mild {
                            await record(log, 55)
                        }
                    }
                } else {
                    await record(log, 10)
                }
                await record(log, 999)
            }
            if failCode > 0 { throw CleanupErr.boom(failCode) }
            42
        }

        async fun loopBreakPath(_ log: u64) -> u32 {
            var sum: u32 = 0
            for i in 0..5 {
                defer { await record(log, 100 +% (i as u64)) }
                sum = sum +% (i as u32)
                if i == 2 { break }
            }
            sum
        }

        suite "unified defer runtime" {
            test "async defer by default + defer { error in if let error ... else ... } across all exits" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 256) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }

                // 1. Normal exit LIFO: 3, 2, 1
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r1: u32 = await normalAndEarly(log, early: false)
                let ok1: bool = unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 1
                }

                // 2. Early return LIFO: 2, 1
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r2: u32 = await normalAndEarly(log, early: true)
                let ok2: bool = unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 1
                }

                // 3. Throwing function happy path: error is nil -> else branch (10), then unconditional (999)
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r3: u32 = do { try await throwingPath(log, failCode: 0) } catch _ { 0 }
                let ok3: bool = r3 == 42 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 10
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 999
                }

                // 4. Throwing function error path: if let error receives .boom(777), then unconditional (999)
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let threw: bool = do {
                    let _v: u32 = try await throwingPath(log, failCode: 777)
                    false
                } catch _ { true }
                let ok4: bool = threw && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 777
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 999
                }

                // 5. Loop break runs per-iteration defer with await: 100, 101, 102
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

    static let asyncAutoReleaseAndActor: String = #"""
        mod test.async_auto_release_actor

        pub linear struct AsyncHandle {
            let log: u64
            let id: u64

            pub static fun open(_ log: u64, id: u64) -> AsyncHandle { AsyncHandle(log: log, id: id) }

            pub async consuming fun release() {
                unsafe {
                    let n: u64 = UnsafeRawBuffer.load<u64>(self.log, at: 0)
                    UnsafeRawBuffer.store<u64>(self.log, at: n +% 1, self.id)
                    UnsafeRawBuffer.store<u64>(self.log, at: 0, n +% 1)
                }
            }
        }

        pub actor Worker {
            pub var total: u64

            pub async mutating fun run(_ log: u64) -> u64 {
                let h: AsyncHandle = AsyncHandle.open(log, id: 33)
                self.total = self.total +% h.id
                self.total
            }
        }

        async fun useHandles(_ log: u64) -> u32 {
            let h1: AsyncHandle = AsyncHandle.open(log, id: 11)
            let h2: AsyncHandle = AsyncHandle.open(log, id: 22)
            42
        }

        suite "async auto-release in fun and actor" {
            test "auto-releases async linear handles in LIFO order in async fun and inside actor methods" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let v: u32 = await useHandles(log)
                var w: Worker = Worker(total: 0)
                let a: u64 = await w.run(log)
                v == 42 && a == 33 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 3
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 22
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 11
                        && UnsafeRawBuffer.load<u64>(log, at: 3) == 33
                }
            }
        }
        """#

    static let actorDeferError: String = #"""
        mod test.actor_defer_error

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
            defer { error in
                if let error {
                    let _e: ActorErr = error
                    await audit(log, 88)
                } else {
                    await audit(log, 77)
                }
            }
            if shouldFail { throw .fail }
            7
        }

        isolated(WorkerActor) async fun ping() -> u32 { 123 }

        suite "actor unified defer" {
            test "normal and throwing exits inspect error, await other actor, and release lock cleanly" {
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
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 77
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 88
                }
            }
        }
        """#

    static let guardLetEarlyReturnInDefer: String = #"""
        mod test.defer_guard_let_return

        pub enum StepErr {
            case failed(u64)
        }

        async fun record(_ log: u64, _ code: u64) {
            unsafe {
                let n: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)
                UnsafeRawBuffer.store<u64>(log, at: n +% 1, code)
                UnsafeRawBuffer.store<u64>(log, at: 0, n +% 1)
            }
        }

        async fun runWithGuardDefer(_ log: u64, failCode: u64) throws(StepErr) -> u32 {
            // Outer defer MUST still run even when inner defer exits early via `guard let error else { return }`!
            defer { await record(log, 1) }
            defer { error in
                guard let error else { return }
                switch error {
                    case .failed(let code) {
                        await record(log, code)
                    }
                }
            }
            if failCode > 0 { throw StepErr.failed(failCode) }
            42
        }

        suite "guard let inside defer" {
            test "guard let error else { return } exits only that defer, keeps return value & runs outer defer" {
                let log: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
                defer { unsafe { UnsafeRawBuffer.free(log) } }

                // 1. Happy path: inner defer exits early via `guard let error else { return }`, outer defer logs 1, returns 42
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let r1: u32 = do { try await runWithGuardDefer(log, failCode: 0) } catch _ { 0 }
                let ok1: bool = r1 == 42 && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 1
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 1
                }

                // 2. Error path: inner defer logs 503, then outer defer logs 1 (LIFO: 503, 1)
                unsafe { UnsafeRawBuffer.store<u64>(log, at: 0, 0) }
                let threw: bool = do {
                    let _v: u32 = try await runWithGuardDefer(log, failCode: 503)
                    false
                } catch _ { true }
                let ok2: bool = threw && unsafe {
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 2
                        && UnsafeRawBuffer.load<u64>(log, at: 1) == 503
                        && UnsafeRawBuffer.load<u64>(log, at: 2) == 1
                }

                ok1 && ok2
            }
        }
        """#
}

private enum UnifiedDeferNegativeSources {
    static let rejAwaitInSyncFnDefer: String = """
        mod test.rej1
        async fun clean() {}
        fun syncFn() {
            defer { await clean() }
        }
        """

    static let rejReturnInDefer: String = """
        mod test.rej2
        async fun bad() -> u32 {
            defer { return 99 }
            1
        }
        """

    static let rejTryEscapingDefer: String = """
        mod test.rej3
        enum E { case boom }
        async fun fail() throws(E) -> u32 { throw .boom }
        async fun bad() throws(E) -> u32 {
            defer { let _x: u32 = try await fail() }
            1
        }
        """

    static let rejThrowEscapingDefer: String = """
        mod test.rej4
        enum E { case boom }
        async fun bad() throws(E) -> u32 {
            defer { throw .boom }
            1
        }
        """

    static let rejBreakEscapingDefer: String = """
        mod test.rej5
        fun bad() {
            for i in 0..4 {
                defer { if i == 1 { break } }
            }
        }
        """

    static let rejAsyncLinearInSync: String = """
        mod test.rej6
        pub linear struct AsyncRes {
            let x: u32
            pub async consuming fun release() {}
        }
        fun syncLeak() {
            let _r: AsyncRes = AsyncRes(x: 1)
        }
        """

    static let rejDeferErrorInNonThrowing: String = """
        mod test.rej7
        pub fun nonThrow(log: inout i32) -> i32 {
            defer { error in
                if let error { log = error + 100 } else { log = 7 }
            }
            0
        }
        """

    static let rejOuterLinearLeakOnDeferEarlyReturn: String = """
        mod test.rej8
        enum E { case boom }
        pub linear struct Token {
            let id: u32
            pub consuming fun close() {}
        }
        fun leak(flag: bool) throws(E) -> u32 {
            let t: Token = Token(id: 1)
            defer { error in
                guard let error else { return }
                let _e: E = error
                t.close()
            }
            if flag { throw .boom }
            0
        }
        """

    static let allowLocalLoopAndDoCatchInDefer: String = """
        mod test.ok_local
        enum E { case boom }
        async fun fail() throws(E) -> u32 { throw .boom }
        async fun good(log: inout i32) throws(E) -> u32 {
            defer { error in
                if let error {
                    let _e: E = error
                    log = log +% 1
                } else {
                    log = log +% 2
                }
            }
            defer {
                for i in 0..3 {
                    if i == 1 { break }
                }
                let _v: u32 = do { try await fail() } catch _ { 0 }
            }
            1
        }
        """
}
