import AlCheck
import AlParse
import AlVerify
import Testing

extension ConcurrencyIsolationSoundnessTests {
    /// H5: actors could not be used from workers, because a task body could not wait.
    @Test("A task body and a test may await; another closure may not")
    func whereAwaitIsAllowed() throws {
        let source = """
            mod probe.await_places
            pub struct TaskGroup<T> { pub let dummy: u64 }
            pub global actor Db { }
            isolated(Db) pub fun query(_ x: u64) -> u64 { x +% 1 }
            pub async fun work(_ x: u64) -> u64 { x +% 2 }
            pub fun apply(_ f: (u64) -> u64) -> u64 { f(1) }
            pub actor Counter {
                var count: u64
                pub mutating fun bump() -> u64 {
                    self.count = self.count +% 1
                    self.count
                }
            }
            pub async fun workers(counter: inout Counter) {
                await TaskGroup<u64>.run(workers: 2) { wid in
                    let _a: u64 = await query(wid as u64)
                    let _b: u64 = await counter.bump()
                }
            }
            pub fun unmarkedGroup() {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let _a: u64 = await query(wid as u64)
                }
            }
            pub fun computeOnly() {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let _a: u64 = wid as u64
                }
            }
            pub async fun unmarkedCall() -> u64 { work(1) }
            pub async fun plainClosure() -> u64 { apply({ x in await query(x) }) }
            pub async fun closureInsideTask() {
                await TaskGroup<u64>.run(workers: 2) { wid in
                    let _r: u64 = apply({ x in await query(x) })
                }
            }
            isolated(Db) pub async fun workersCallBack() {
                await TaskGroup<u64>.run(workers: 2) { wid in
                    let _r: u64 = await query(wid as u64)
                }
            }
            pub fun notAsync() -> u64 { await query(1) }
            test "a test is the root of its own program" {
                async let a: u64 = work(1)
                let b: u64 = await query(1)
                b == 2 && await a == 3
            }
            """
        let checked = Checker.check(try Parser.parse(source))
        func messages(_ name: String) -> [String] {
            checked.diagnostics.filter { $0.functionName == name }.map(\.message)
        }
        #expect(messages("plainClosure").contains { $0.contains("'await' cannot be used in a closure") })
        #expect(messages("closureInsideTask").contains { $0.contains("'await' cannot be used in a closure") })
        // The starter of a group is released while its tasks run, so they may call into its actor.
        #expect(messages("workersCallBack").isEmpty && messages("computeOnly").isEmpty)
        // A group whose tasks wait is itself a wait, and has to say so; so has a call to an 'async' function.
        #expect(messages("unmarkedGroup").contains { $0.contains("write 'await TaskGroup.run'") })
        #expect(messages("unmarkedCall").contains { $0.contains("calling 'async' function 'work' requires 'await'") })
        #expect(messages("notAsync").contains { $0.contains("can only be used inside an 'async' function") })
        let clean = checked.diagnostics.filter {
            let name = $0.functionName ?? ""
            return name == "workers" || name.hasPrefix("test ") || name == "Counter.bump"
        }
        #expect(clean.isEmpty, "\(clean)")
        #expect(Set(checked.diagnostics.compactMap(\.functionName)).count == 5, "\(checked.diagnostics)")
    }

    /// Round 35: a wait in the condition of an 'if', a loop or a 'switch', and the join of an 'async let' that
    /// is never awaited, release the actor like any other wait.
    @Test("The verifier forgets an actor's state at waits in conditions and at the join of a child task")
    func actorStateIsForgottenAtEveryKindOfWait() throws {
        let source = """
            mod probe.await_kinds
            pub async fun ping() -> u64 { 1 }
            pub actor Counter {
                pub var count: u64
                pub async fun ifCondition() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    if (await ping()) == 999 {
                        let _x: u64 = 1
                    }
                    before
                }
                pub async fun loopCondition() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    for (await ping()) == 999 limit 2 {
                        let _x: u64 = 1
                    }
                    before
                }
                pub async fun switchSubject() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    switch (await ping()) {
                        case 999 { let _x: u64 = 1 }
                        default { let _y: u64 = 2 }
                    }
                    before
                }
                pub async fun childNeverAwaited() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    async let w: u64 = ping()
                    before
                }
                pub async fun returnsPastChild(_ flag: bool) -> u64
                spec {
                    ensures result == self.count
                }
                {
                    async let w: u64 = ping()
                    if flag {
                        return self.count
                    }
                    self.count
                }
                pub async mutating fun writesAfterWaiting() -> u64
                spec {
                    ensures self.count == 7
                }
                {
                    let _p: u64 = await ping()
                    self.count = 7
                    self.count
                }
            }
            """
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let receipts = Verifier.verify(checked).receipts
        func isProven(_ name: String) -> Bool { receipts.first { $0.functionName == name }?.status == .proven }
        for name in ["ifCondition", "loopCondition", "switchSubject", "childNeverAwaited", "returnsPastChild"] {
            #expect(!isProven("Counter.\(name)"), "\(name) must not be proven")
        }
        // What is written after the last wait is still known.
        #expect(isProven("Counter.writesAfterWaiting"))
    }

    /// The starter of a task group is released while the group runs: its tasks, and anything nested in them,
    /// may call into its actor, and so the verifier must not carry the actor's state across the group.
    @Test("A task group that waits releases its starter, for the checker and for the verifier")
    func taskGroupReleasesItsStarter() throws {
        let source = """
            mod probe.nested_tasks
            pub struct TaskGroup<T> { pub let dummy: u64 }
            pub global actor Db { }
            isolated(Db) pub fun query(_ x: u64) -> u64 { x +% 1 }
            isolated(Db) pub async fun nestedChild() -> u64 {
                await TaskGroup<u64>.run(workers: 2) { _ in
                    async let r: u64 = query(1)
                    let _v: u64 = await r
                }
                0
            }
            pub actor Counter {
                pub var count: u64
                pub fun group() {
                    TaskGroup<u64>.run(workers: 1) { wid in
                        let _x: u64 = wid as u64
                    }
                }
                pub fun throughHelpers() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    self.viaGroup()
                    before
                }
                pub fun viaGroup() { self.group() }
                pub fun acrossGroup() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    TaskGroup<u64>.run(workers: 2) { wid in
                        let _x: u64 = wid as u64
                    }
                    before
                }
                pub async fun acrossWaitingGroup() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    await TaskGroup<u64>.run(workers: 2) { wid in
                        let _x: u64 = await query(wid as u64)
                    }
                    before
                }
                pub async fun waitingHelper() {
                    await TaskGroup<u64>.run(workers: 1) { wid in
                        let _x: u64 = await query(wid as u64)
                    }
                }
                pub async fun throughWaitingHelper() -> u64
                spec {
                    ensures result == self.count
                }
                {
                    let before: u64 = self.count
                    await self.waitingHelper()
                    before
                }
            }
            """
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let receipts = Verifier.verify(checked).receipts
        for name in ["Counter.acrossWaitingGroup", "Counter.throughWaitingHelper"] {
            let receipt = receipts.first { $0.functionName == name }
            #expect(receipt != nil && receipt?.status != .proven, "\(name) must not be proven")
        }
        // A group whose tasks only compute keeps the actor held, and its tasks cannot reach the actor's state.
        for name in ["Counter.acrossGroup", "Counter.throughHelpers"] {
            #expect(receipts.first { $0.functionName == name }?.status == .proven, "\(name) should be proven")
        }
    }
}
