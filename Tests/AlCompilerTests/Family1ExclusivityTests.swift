import AlCheck
import AlParse
import Foundation
import Testing

@Suite("Family 1 exclusivity: mutating/consuming receivers vs &x arguments (RT-64)")
struct Family1ExclusivityTests {
    private static let source = """
        mod p_rt64_receiver_alias
        pub struct C {
            pub var n: i32
            pub mutating fun absorb(_ x: inout i32) {
                self.n = self.n +% 1
                x = x +% 100
            }
            pub mutating fun legacy(_ x: inout i32) { x = x +% 1 }
            pub consuming fun take(_ x: inout i32) -> i32 { self.n +% x }
            pub mutating fun bump(by d: i32) { self.n = self.n +% d }
        }
        pub fun f() -> i32 {
            var c: C = C(n: 1)
            CALL
            c.n
        }
        """

    private func diagnostics(_ call: String) throws -> [String] {
        let src = Self.source.replacingOccurrences(of: "CALL", with: call)
        return Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
    }

    @Test(
        "an &x argument rooted at a mutating or consuming receiver is an overlapping access",
        arguments: [
            "c.absorb(&c.n)",
            "c.legacy(&c.n)",
            "let r: i32 = c.take(&c.n)"
        ]
    )
    func rejectsReceiverArgumentAliasing(call: String) throws {
        let messages = try diagnostics(call)
        #expect(messages.contains { $0.contains("exclusivity violation") }, "diagnostics: \(messages)")
    }

    @Test("a disjoint &x argument stays valid")
    func acceptsDisjointAccesses() throws {
        let messages = try diagnostics(
            """
            var y: i32 = 0
                c.absorb(&y)
            """
        )
        #expect(messages.isEmpty, "diagnostics: \(messages)")
    }

    @Test("a plain protocol requirement takes an implicit borrowing receiver; type-level ones are 'static fun'")
    func protocolRequirementReceivers() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_rt64_protocol_receiver
                pub protocol Counter {
                    mutating fun tick()
                    fun value() -> i32
                    static fun origin() -> i32
                }
                pub struct C: Counter {
                    pub var n: i32
                    pub mutating fun tick() { self.n = self.n +% 1 }
                    pub fun value() -> i32 { self.n }
                    pub static fun origin() -> i32 { 0 }
                }
                extend C {
                    pub mutating fun absorb(_ x: inout C) { x.n = x.n +% self.n }
                }
                pub fun f() -> i32 {
                    var c: C = C(n: C.origin())
                    c.tick()
                    c.absorb(&c)
                    c.value()
                }
                """
            )
        )
        let messages = checked.diagnostics.map(\.message)
        #expect(!messages.contains { $0.contains("does not conform") }, "diagnostics: \(messages)")
        #expect(messages.contains { $0.contains("exclusivity violation") }, "diagnostics: \(messages)")
    }

    @Test("call-site &x works cleanly, 'consume' is contextual, and legacy call-site 'inout x' is rejected")
    func ownershipPrefixesAreContextual() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_rt64_contextual
                pub fun consume() -> i64 { 7 }
                pub fun id(_ v: i64) -> i64 { v }
                pub fun bump(_ v: inout i64) { v = v +% 1 }
                pub fun f() -> i64 {
                    let inout: i64 = 3
                    var x: i64 = id(inout)
                    bump(&x)
                    x +% consume()
                }
                """
            )
        )
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        // Legacy call-site `inout x` must be rejected with a clear fix-it pointing to `&x`.
        let legacyCall = """
            mod p_rt64_legacy_inout
            pub fun bump(_ v: inout i64) { v = v +% 1 }
            pub fun f() -> i64 {
                var x: i64 = 1
                bump(inout x)
                x
            }
            """
        do {
            _ = try Parser.parse(legacyCall)
            Issue.record("expected call-site 'inout x' to be rejected")
        } catch let err {
            #expect(err.message.contains("write '&x'"), "unexpected error: \(err.message)")
        }
    }

    private func conformanceMessages(_ members: String) throws -> [String] {
        let src = """
            mod p_rt65_conformance
            pub protocol HasValue { fun value() -> i32 }
            pub protocol Bump { mutating fun bump() }
            pub struct S: HasValue, Bump {
                pub var x: i32
            \(members)
            }
            pub fun f() -> i32 {
                var s: S = S(x: 1)
                s.bump()
                s.value()
            }
            """
        return Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
    }

    @Test("a member satisfying an instance requirement is an instance method even when it never names 'self'")
    func conformanceMembersGetReceivers() throws {
        let messages = try conformanceMessages(
            """
                pub fun value() -> i32 { 7 }
                pub fun bump() { }
            """
        )
        #expect(messages.isEmpty, "diagnostics: \(messages)")
    }

    @Test(
        "receiver modes must satisfy the requirement: no static, mutating or consuming impl of a non-mutating one",
        arguments: [
            ("pub static fun value() -> i32 { 7 }", "expects 1 parameter(s), found 0"),
            ("pub mutating fun value() -> i32 { self.x }", "is 'mutating' but the requirement is non-mutating"),
            ("pub consuming fun value() -> i32 { self.x }", "is 'consuming' but the requirement is non-mutating")
        ]
    )
    func rejectsWeakerReceiverModes(member: String, expected: String) throws {
        let messages = try conformanceMessages("    \(member)\n    pub mutating fun bump() { }")
        #expect(messages.contains { $0.contains(expected) }, "diagnostics: \(messages)")
    }

    @Test("assigning to an undeclared identifier is an error, not a silent no-op")
    func rejectsAssignmentToUndeclaredName() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_p2c_undeclared
                pub fun main() -> i32 {
                    undefinedThing = 3
                    0
                }
                """
            )
        )
        let messages = checked.diagnostics.map(\.message)
        #expect(messages.contains { $0.contains("assignment to undeclared identifier 'undefinedThing'") })
    }
}
