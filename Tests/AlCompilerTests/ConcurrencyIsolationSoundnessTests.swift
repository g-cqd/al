import AlCheck
import AlParse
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

    @Test("An isolated function is not a plain function value outside its actor")
    func isolatedFunctionsAreNotPlainValues() throws {
        let source = """
            mod probe.function_values
            pub global actor Db { }
            isolated(Db) pub fun query() -> u64 { 1 }
            isolated(Db) pub fun twice(_ g: () -> u64) -> u64 { g() + g() }
            isolated(Db) pub fun inside() -> u64 { twice(query) }
            pub struct Repo {
                isolated(Db) pub fun load() -> u64 { 1 }
            }
            pub fun plain() -> u64 { 2 }
            pub fun apply(_ g: () -> u64) -> u64 { g() }
            pub fun allowed() -> u64 { apply(plain) }
            pub fun bypass() -> u64 { apply(query) }
            pub fun bypassMethod() -> u64 { apply(Repo.load) }
            """
        let found = try messages(source)
        #expect(found.contains { $0.contains("'query' is isolated to 'Db' and cannot be used as a function value") })
        // A method named as a value is read as a call of it, which needs 'await' as any call does.
        #expect(found.contains { $0.contains("calling 'Repo.load' isolated to 'isolated(Db)'") })
        let aboutAllowed = found.filter { $0.contains("plain") || $0.contains("inside") || $0.contains("twice") }
        #expect(aboutAllowed.isEmpty, "inside the actor, and for a plain function, it is allowed: \(found)")
    }
}
