import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

@Suite("Family 1 computed-property places and owned receivers (RT-66)")
struct Family1PropertyPlaceTests {
    private static let types = """
        mod p_rt66_places
        pub struct R {
            pub var w: i64
            pub var dbl: i64 {
                get { self.w *% 2 }
                set { self.w = newValue / 2 }
            }
            pub var half: i64 { self.w / 2 }
        }
        pub struct O {
            pub var r: R
            pub mutating fun setInner() { self.r.dbl = 10 }
        }
        pub struct S {
            pub var v: i64
            pub consuming fun bumped() -> i64 {
                self.v = self.v +% 5
                self.v
            }
        }
        pub fun tripled(_ s: consuming S) -> i64 {
            s.v = s.v *% 3
            s.v
        }

        """

    private func check(_ body: String) throws -> CheckedModule {
        Checker.check(try Parser.parse(Self.types + body))
    }

    @Test("a setter on a nested place writes through the place, and the verifier proves the result")
    func nestedPlaceSetterWritesBack() throws {
        let checked = try check(
            """
            pub fun f() -> i64 spec { ensures result == 5 } {
                var o: O = O(r: R(w: 1))
                o.r.dbl = 10
                o.r.w
            }
            pub fun g() -> i64 spec { ensures result == 6 } {
                var o: O = O(r: R(w: 1))
                o.r.dbl += 10
                o.r.w
            }
            test "nested setters" {
                var o: O = O(r: R(w: 1))
                o.setInner()
                f() == 5 && g() == 6 && o.r.w == 5
            }
            """
        )
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.receipts.contains { $0.functionName == "f" && $0.status == .proven })
        #expect(report.receipts.contains { $0.functionName == "g" && $0.status == .proven })
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("owned receivers and consuming parameters may be written locally (SE-0377)")
    func ownedReceiversAreWritable() throws {
        let checked = try check(
            """
            test "owned writes" {
                let a: S = S(v: 1)
                let b: S = S(v: 2)
                var c: S = S(v: 7)
                a.bumped() == 6 && tripled(consume b) == 6 && tripled(c) == 21 && c.v == 7
            }
            """
        )
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test(
        "computed properties are not methods, read-only ones are not places, and copies are not written through",
        arguments: [
            ("o.r.half = 3", "read-only computed property 'R.half'"),
            ("let k: i64 = o.r.dbl()", "'dbl' is a property of 'R', not a method"),
            ("o.r.dbl(5)", "'dbl' is a property of 'R', not a method")
        ]
    )
    func rejectsPropertyMisuse(statement: String, expected: String) throws {
        let checked = try check(
            """
            pub fun f() -> i64 {
                var o: O = O(r: R(w: 4))
                \(statement)
                o.r.w
            }
            """
        )
        let messages = checked.diagnostics.map(\.message)
        #expect(messages.contains { $0.contains(expected) }, "diagnostics: \(messages)")
    }

    @Test("a computed property and a method of the same name in one type are rejected at the declaration")
    func rejectsPropertyMethodClash() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_rt66_clash
                pub struct R {
                    pub var w: i64
                    pub var dbl: i64 { self.w *% 2 }
                }
                extend R {
                    pub static fun dbl(_ x: i64) -> i64 { x }
                }
                """
            )
        )
        let messages = checked.diagnostics.map(\.message)
        #expect(messages.contains { $0.contains("'R.dbl' is declared both as a computed property and as a method") })
    }

    @Test("owned scalars and receivers are reassignable locally; postconditions name the argument (RT-67)")
    func ownedReassignmentWritesItsOwnCopy() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_rt67_owned
                pub struct S {
                    pub var v: i64
                    pub consuming fun replaced() -> i64 {
                        self = S(v: 7)
                        self.v
                    }
                }
                pub fun take(_ x: consuming i64) -> i64 spec { ensures result == x +% 1 } {
                    x = x +% 1
                    x
                }
                pub fun legacy(_ x: move i64) -> i64 {
                    x = x +% 2
                    x
                }
                test "owned reassignment" {
                    var c: S = S(v: 1)
                    let r: i64 = c.replaced()
                    take(1) == 2 && legacy(1) == 3 && r == 7 && c.v == 1
                }
                """
            )
        )
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.receipts.contains { $0.functionName == "take" && $0.status == .proven })
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("an 'inout' argument naming a nested stored field writes that field (it used to write a temporary copy)")
    func nestedFieldInoutArgumentWritesBack() throws {
        let checked = Checker.check(
            try Parser.parse(
                """
                mod p_nested_inout_field
                pub struct R {
                    pub var w: i64
                }
                pub struct O {
                    pub var k: i64
                    pub var r: R
                    pub mutating fun grow() { addInto(inout self.r.w, 2) }
                }
                pub fun addInto(_ t: inout i64, _ d: i64) { t = t +% d }
                test "nested inout fields" {
                    var o: O = O(k: 3, r: R(w: 10))
                    addInto(inout o.r.w, 5)
                    addInto(inout o.k, 1)
                    o.grow()
                    o.r.w == 17 && o.k == 4
                }
                """
            )
        )
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }
}
