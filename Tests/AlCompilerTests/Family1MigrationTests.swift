import AlParse
import Testing

@Suite("Family 1 migration: exact rewrites that never change the program (t32)")
struct Family1MigrationTests {
    private static let legacy = """
        mod legacy
        pub struct C {
            pub var v: i64

            pub fun read() -> i64 { self.v }
            pub mutating fun bump(by d: i64) { self.v = self.v +% d }
            pub consuming fun finish() -> i64 { self.v }
            pub static fun make(start: i64) -> Self { Self(v: start) }
            pub fun unusedSelf(self) -> i64 { 7 }
        }
        pub fun addInto(t: inout i64, _ d: i64) { t = t +% d }
        pub fun take(c: consuming C) -> i64 { c.v }
        pub fun main() -> i32 {
            var x: i64 = 1
            addInto(inout x, 2)
            var c: C = C(v: 1)
            take(consume c) as i32
        }
        """

    private static let migrated = """
        mod legacy
        pub struct C {
            pub var v: i64

            pub fun read() -> i64 { self.v }
            pub mutating fun bump(by d: i64) { self.v = self.v +% d }
            pub consuming fun finish() -> i64 { self.v }
            pub static fun make(start: i64) -> Self { Self(v: start) }
            pub fun unusedSelf(self) -> i64 { 7 }
        }
        pub fun addInto(t: inout i64, _ d: i64) { t = t +% d }
        pub fun take(c: consuming C) -> i64 { c.v }
        pub fun main() -> i32 {
            var x: i64 = 1
            addInto(inout x, 2)
            var c: C = C(v: 1)
            take(consume c) as i32
        }
        """

    private func rewritten(_ source: String) throws -> (text: String, plan: MigrationPlan) {
        let plan = try Migration.plan(for: source)
        return (try #require(Migration.apply(plan.edits, to: source)), plan)
    }

    @Test("every legacy spelling becomes its Family 1 form, and the program is unchanged")
    func rewritesEveryForm() throws {
        let (text, plan) = try rewritten(Self.legacy)
        #expect(text == Self.migrated)
        #expect(Migration.firstDifference(Self.legacy, text) == nil)
        #expect(plan.deferredUnusedSelf.count == 1)
    }

    @Test("running the tool again changes nothing")
    func isIdempotent() throws {
        let (text, _) = try rewritten(Self.legacy)
        let again = try Migration.plan(for: text)
        #expect(again.edits.isEmpty)
    }

    @Test("a receiver-less method that is not static keeps its meaning: it becomes 'static fun'")
    func receiverlessBecomesStatic() throws {
        let source = "mod m\npub struct S {\n    pub var v: i64\n    pub fun twice(_ x: i64) -> i64 { x * 2 }\n}\n"
        let (text, _) = try rewritten(source)
        #expect(text.contains("pub static fun twice("))
        let parsed = try Parser.parse(text)
        guard case .structDecl(let s) = parsed.declarations[0] else {
            Issue.record("not a struct")
            return
        }
        #expect(s.methods[0].isStatic && s.methods[0].params.count == 1)
    }

    @Test("a legacy actor method stays isolated to its actor; 'static' alone would make it nonisolated")
    func actorIsolationIsPreserved() throws {
        let source = "mod m\npub actor Counter {\n    var n: u32\n    pub fun helper(_ x: u32) -> u32 { x }\n}\n"
        let (text, _) = try rewritten(source)
        #expect(text.contains("static isolated(Counter) fun helper("))
        #expect(Migration.firstDifference(source, text) == nil)
    }

    @Test("a parameter named like a mode word ('out', 'consuming') is a name, not a mode")
    func modeWordsCanBeNames() throws {
        let source = "mod m\npub fun fill(mut out: i64, mut consuming: i64) { out = consuming }\n"
        let (text, _) = try rewritten(source)
        #expect(text == "mod m\npub fun fill(out: inout i64, consuming: inout i64) { out = consuming }\n")
        #expect(Migration.firstDifference(source, text) == nil)
    }

    @Test("protocol requirements lose 'self' and gain 'mutating' / 'consuming'")
    func protocolRequirements() throws {
        let source =
            "mod m\npub protocol P {\n    fun a(self) -> i64\n    fun b(mut self)\n    fun c(move self) -> i64\n}\n"
        let (text, _) = try rewritten(source)
        #expect(
            text
                == "mod m\npub protocol P {\n    fun a() -> i64\n    mutating fun b()\n    consuming fun c() -> i64\n}\n"
        )
        #expect(Migration.firstDifference(source, text) == nil)
    }

    @Test("operators and subscripts with an explicit 'self' are reported, not rewritten")
    func operatorsAreLeftAlone() throws {
        let source =
            "mod m\npub struct S {\n    pub var v: i64\n    pub operator fun ==(self, _ o: S) -> bool { self.v == o.v }\n}\n"
        let plan = try Migration.plan(for: source)
        #expect(plan.edits.isEmpty)
        #expect(plan.unsupported.count == 1)
    }

    @Test("edits that overlap are refused instead of corrupting the file")
    func overlappingEditsAreRefused() {
        let edits = [
            MigrationEdit(offset: 0, length: 5, replacement: ""),
            MigrationEdit(offset: 3, length: 2, replacement: "x")
        ]
        #expect(Migration.apply(edits, to: "hello world") == nil)
    }

    @Test("the finishing pass drops 'self' from a method that never names it")
    func cutoverEditsFinishDeferredMethods() throws {
        let plan = try Migration.plan(for: Self.legacy)
        let text = try #require(Migration.apply(plan.edits + plan.cutoverEdits, to: Self.legacy))
        #expect(text.contains("pub fun unusedSelf() -> i64 { 7 }"))
    }
}
