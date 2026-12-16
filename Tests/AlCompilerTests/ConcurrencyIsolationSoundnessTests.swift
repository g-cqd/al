import AlCheck
import AlParse
import AlVerify
import Testing

/// Isolation must hold on every path to an actor's state and to an isolated function, not only on direct calls.
@Suite("Concurrency isolation soundness")
struct ConcurrencyIsolationSoundnessTests {
    private func messages(_ source: String) throws -> [String] {
        Checker.check(try Parser.parse(source)).diagnostics.map(\.message)
    }

    @Test("A method that runs without the actor's isolation cannot touch the actor's mutable state")
    func nonisolatedMethodsCannotTouchActorState() throws {
        let found = try messages(
            """
            mod probe.actor_state
            pub actor Counter {
                pub let id: u32
                var count: u64
                pub fun bump(mut self) -> u64 {
                    self.count = self.count +% 1
                    self.count
                }
                nonisolated pub fun identifier(self) -> u32 { self.id }
                nonisolated pub fun bumpUnlocked(mut self) -> u64 {
                    self.count = self.count +% 1
                    0
                }
                nonisolated pub fun peek(self) -> u64 { self.count }
                nonisolated pub fun sneak(mut self) -> u64 { self.bump() }
                concurrent pub async fun off(self) -> u64 { self.count }
            }
            """
        )
        let expected = [
            "actor field 'Counter.count' cannot be mutated from a 'nonisolated' method",
            "actor field 'Counter.count' cannot be read from a 'nonisolated' method",
            "actor field 'Counter.count' cannot be read from a 'concurrent' method",
            "calling 'Counter.bump' isolated to 'isolated(Counter)' from a different isolation domain requires 'await'"
        ]
        for fragment in expected {
            #expect(found.contains { $0.contains(fragment) }, "missing '\(fragment)' in \(found)")
        }
        // The isolated method and the read of a 'let' field are fine.
        #expect(!found.contains { $0.contains("Counter.id") }, "\(found)")
        #expect(Set(found).count == 4, "\(found)")
    }

    @Test("An isolated function is never a plain function value, inside its actor either")
    func isolatedFunctionsAreNotPlainValues() throws {
        let source = """
            mod probe.function_values
            pub global actor Db { }
            isolated(Db) pub fun query() -> u64 { 1 }
            isolated(Db) pub fun direct() -> u64 { query() + query() }
            pub struct Repo {
                isolated(Db) pub fun load() -> u64 { 1 }
            }
            pub fun plain() -> u64 { 2 }
            pub fun apply(_ g: () -> u64) -> u64 { g() }
            pub fun allowed() -> u64 { apply(plain) }
            isolated(Db) pub fun allowedInside() -> u64 { apply(plain) }
            pub fun bypass() -> u64 { apply(query) }
            pub fun bypassMethod() -> u64 { apply(Repo.load) }
            isolated(Db) pub fun bypassInside() -> u64 { apply(query) }
            isolated(Db) pub fun bypassBinding() -> u64 {
                let g: () -> u64 = query
                apply(g)
            }
            """
        let result = Checker.check(try Parser.parse(source))
        let rejected = Set(
            result.diagnostics.filter { $0.message.contains("cannot be used as a function value") }
                .compactMap(\.functionName)
        )
        #expect(rejected == ["bypass", "bypassInside", "bypassBinding"], "\(result.diagnostics)")
        // A method named as a value is read as a call of it, which needs 'await' as any call does.
        #expect(
            result.diagnostics.contains { $0.functionName == "bypassMethod" && $0.message.contains("requires 'await'") }
        )
        let clean: Set<String> = ["query", "direct", "plain", "apply", "allowed", "allowedInside"]
        #expect(result.diagnostics.allSatisfy { !clean.contains($0.functionName ?? "") }, "\(result.diagnostics)")
    }

    /// Round 30: the function a closure is written in says nothing about the task that will run it.
    @Test("A closure holds no isolation: it cannot call an isolated function or touch actor state")
    func closuresHoldNoIsolation() throws {
        let source = """
            mod probe.closures
            pub global actor Db { }
            isolated(Db) pub fun query(_ x: u64) -> u64 { x +% 1 }
            isolated(Db) pub fun zero() -> u64 { 0 }
            pub fun plain(_ x: u64) -> u64 { x }
            pub fun runParallel(_ f: (u64) -> u64) {
                TaskGroup<u64>.run(workers: 4) { wid in
                    let _r: u64 = f(wid as u64)
                }
            }
            pub fun run0(_ f: () -> u64) -> u64 { f() }
            isolated(Db) pub fun sneakClosure() { runParallel({ x in query(x) }) }
            isolated(Db) pub fun sneakTrailing() { runParallel { x in query(x) } }
            isolated(Db) pub fun sneakBound() {
                let g: (u64) -> u64 = { x in query(x) }
                runParallel(g)
            }
            isolated(Db) pub fun sneakBlock() -> u64 { run0 { zero() } }
            isolated(Db) pub fun sneakGroup() {
                TaskGroup<u64>.run(workers: 4) { wid in
                    let _r: u64 = query(wid as u64)
                }
            }
            isolated(Db) pub fun fine() { runParallel({ x in plain(x) }) }
            pub actor Counter {
                var count: u64
                pub fun leak(self) -> u64 { run0 { self.count } }
            }
            """
        let result = Checker.check(try Parser.parse(source))
        let awaited = Set(
            result.diagnostics.filter { $0.message.contains("requires 'await'") }.compactMap(\.functionName)
        )
        #expect(
            awaited == ["sneakClosure", "sneakTrailing", "sneakBound", "sneakBlock"],
            "\(result.diagnostics)"
        )
        // A task group is joined without suspending, so its tasks can never enter the actor that started them.
        #expect(
            result.diagnostics.contains {
                $0.functionName == "sneakGroup" && $0.message.contains("would wait forever")
            },
            "\(result.diagnostics)"
        )
        #expect(
            result.diagnostics.contains {
                $0.functionName == "Counter.leak" && $0.message.contains("cannot be read from a closure")
            },
            "\(result.diagnostics)"
        )
        #expect(
            result.diagnostics.allSatisfy { $0.functionName != "fine" && $0.functionName != "runParallel" },
            "\(result.diagnostics)"
        )
    }

    /// Round 30: isolation is per instance, so being inside the actor's type is not enough.
    @Test("An actor method reaches only its own instance's mutable state")
    func actorStateIsPerInstance() throws {
        let source = """
            mod probe.instances
            pub actor Counter {
                pub let id: u32
                pub var count: u64
                pub fun bump(mut self) -> u64 {
                    self.count = self.count +% 1
                    self.count
                }
                pub fun sameId(self, other: Counter) -> bool { self.id == other.id }
                pub fun steal(self, mut other: Counter) -> u64 {
                    other.count = 99
                    0
                }
                pub fun peek(self, other: Counter) -> u64 { other.count }
                pub fun viaCopy(mut self) -> u64 {
                    var me = self
                    me.count = 3
                    0
                }
            }
            """
        let result = Checker.check(try Parser.parse(source))
        let rejected = Set(
            result.diagnostics.filter { $0.message.contains("of another instance") }.compactMap(\.functionName)
        )
        #expect(rejected == ["Counter.steal", "Counter.peek", "Counter.viaCopy"], "\(result.diagnostics)")
        #expect(
            result.diagnostics.allSatisfy { $0.functionName != "Counter.bump" && $0.functionName != "Counter.sameId" },
            "\(result.diagnostics)"
        )
    }

    /// Round 31: a method call needs the same per-instance rule as a field access.
    @Test("Calling a method on another instance of the same actor requires await")
    func methodsOnAnotherInstanceNeedAwait() throws {
        let source = """
            mod probe.instance_calls
            pub actor Counter {
                pub var count: u64
                pub fun inc(mut self) {
                    self.count = self.count +% 1
                }
                pub fun twice(mut self) {
                    self.inc()
                    self.inc()
                }
                pub fun stealMethod(self, mut other: Counter) {
                    other.inc()
                }
                pub fun viaCopy(mut self) {
                    var me = self
                    me.inc()
                }
                pub async fun polite(self, mut other: Counter) {
                    await other.inc()
                }
            }
            """
        let result = Checker.check(try Parser.parse(source))
        let rejected = Set(
            result.diagnostics.filter { $0.message.contains("on another instance of actor 'Counter' requires 'await'") }
                .compactMap(\.functionName)
        )
        #expect(rejected == ["Counter.stealMethod", "Counter.viaCopy"], "\(result.diagnostics)")
        let clean: Set<String> = ["Counter.inc", "Counter.twice", "Counter.polite"]
        #expect(result.diagnostics.allSatisfy { !clean.contains($0.functionName ?? "") }, "\(result.diagnostics)")
    }

    /// Round 31: an 'async let' initializer runs on another task while the function that started it goes on.
    @Test("An async let initializer holds no isolation; its calls into an actor are awaited ones")
    func asyncLetInitializersHoldNoIsolation() throws {
        let source = """
            mod probe.async_let
            pub global actor Db { }
            pub global actor Cache { }
            isolated(Db) pub fun query(_ x: u64) -> u64 { x +% 1 }
            isolated(Cache) pub fun cached(_ x: u64) -> u64 { x }
            isolated(Db) pub async fun intoItself() -> u64 {
                async let r: u64 = query(1)
                await r
            }
            isolated(Db) pub async fun intoAnother() -> u64 {
                async let r: u64 = cached(1)
                await r
            }
            pub async fun fromOutside() -> u64 {
                async let r: u64 = query(1)
                await r
            }
            pub actor Counter {
                pub let id: u32
                pub var count: u64
                pub fun idPlus(self) -> u64 { self.id as u64 }
                pub async fun readsState(self) -> u64 {
                    async let r: u64 = self.count
                    await r
                }
                pub async fun readsLet(self) -> u64 {
                    async let r: u64 = self.id as u64
                    await r
                }
                pub async fun callsItself(self) -> u64 {
                    async let r: u64 = self.idPlus()
                    await r
                }
            }
            """
        let result = Checker.check(try Parser.parse(source))
        // Joining an 'async let' releases the actor, so a child may call back into the actor that started it.
        #expect(!result.diagnostics.contains { $0.message.contains("would wait forever") }, "\(result.diagnostics)")
        #expect(
            result.diagnostics.contains {
                $0.functionName == "Counter.readsState"
                    && $0.message.contains("cannot be read from an 'async let' initializer")
            },
            "\(result.diagnostics)"
        )
        let clean: Set<String> = [
            "intoItself", "intoAnother", "fromOutside", "Counter.readsLet", "Counter.callsItself", "Counter.idPlus"
        ]
        #expect(result.diagnostics.allSatisfy { !clean.contains($0.functionName ?? "") }, "\(result.diagnostics)")
    }

    /// An actor gives up its isolation while it waits, so a proof cannot carry what it knew about the actor's
    /// state across an 'await', in the method itself or in one it calls.
    @Test("The verifier forgets an actor's state at every await")
    func actorStateIsForgottenAtAwait() throws {
        let source = """
            mod probe.await_state
            pub actor Counter {
                var count: u64
                pub fun poke(mut self) {
                    self.count = self.count +% 1
                }
                pub async fun pause(self, mut other: Counter) {
                    await other.poke()
                }
                pub async fun acrossAwait(mut self, mut other: Counter) -> bool
                spec {
                    ensures result == true
                }
                {
                    let before: u64 = self.count
                    await other.poke()
                    self.count == before
                }
                pub async fun acrossHelper(mut self, mut other: Counter) -> bool
                spec {
                    ensures result == true
                }
                {
                    let before: u64 = self.count
                    await self.pause(mut other)
                    self.count == before
                }
                pub fun withoutAwait(mut self) -> bool
                spec {
                    ensures result == true
                }
                {
                    let before: u64 = self.count
                    self.count == before
                }
                pub async fun withinOneExpression(mut self, mut other: Counter) -> u64
                spec {
                    ensures result == 0
                }
                {
                    (self.count +% (await other.zero())) -% self.count
                }
                pub fun zero(self) -> u64 { 0 }
            }
            """
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let receipts = Verifier.verify(checked).receipts
        func isProven(_ name: String) -> Bool { receipts.first { $0.functionName == name }?.status == .proven }
        #expect(isProven("Counter.withoutAwait"))
        #expect(!isProven("Counter.acrossAwait"))
        #expect(!isProven("Counter.acrossHelper"))
        #expect(!isProven("Counter.withinOneExpression"))
    }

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
                pub fun bump(mut self) -> u64 {
                    self.count = self.count +% 1
                    self.count
                }
            }
            pub fun workers(mut counter: Counter) {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let _a: u64 = await query(wid as u64)
                    let _b: u64 = await counter.bump()
                }
            }
            pub async fun plainClosure() -> u64 { apply({ x in await query(x) }) }
            pub fun closureInsideTask() {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let _r: u64 = apply({ x in await query(x) })
                }
            }
            isolated(Db) pub fun workersCallBack() {
                TaskGroup<u64>.run(workers: 2) { wid in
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
        #expect(messages("workersCallBack").contains { $0.contains("in a 'TaskGroup' task started from") })
        #expect(messages("notAsync").contains { $0.contains("can only be used inside an 'async' function") })
        let clean = checked.diagnostics.filter {
            let name = $0.functionName ?? ""
            return name == "workers" || name.hasPrefix("test ") || name == "Counter.bump"
        }
        #expect(clean.isEmpty, "\(clean)")
        #expect(Set(checked.diagnostics.compactMap(\.functionName)).count == 4, "\(checked.diagnostics)")
    }
}
