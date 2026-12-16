internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("AX-3 Relational Protocol Axioms (2-Safety FormalSAT + RUP + Seeded Property-Test Oracle)")
struct ProtocolAxiomTests {
    private static let validEquatableHashableSource = """
        proven mod test.ax3_eq_hash

        pub protocol Eq {
            fun equals(self, _ other: Self) -> bool
            axiom reflexive(a: Self) { a.equals(a) }
            axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }
            axiom transitive(a: Self, b: Self, c: Self) where a.equals(b) && b.equals(c) {
                a.equals(c)
            }
        }

        pub protocol Hash: Eq {
            fun hash(self) -> u64
            axiom hashConsistent(a: Self, b: Self) where a.equals(b) {
                a.hash() == b.hash()
            }
        }

        pub struct Point: Hash {
            pub let x: u32
            pub let y: u32

            pub fun equals(self, _ other: Point) -> bool
            spec { effects no_alloc, no_recursion } {
                self.x == other.x && self.y == other.y
            }

            pub fun hash(self) -> u64
            spec { effects no_alloc, no_recursion } {
                ((self.x as u64) << 32) | (self.y as u64)
            }
        }
        """

    private static let brokenEquatableSource = """
        mod test.ax3_broken_eq

        pub protocol Eq {
            fun equals(self, _ other: Self) -> bool
            axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }
        }

        pub struct BadPoint: Eq {
            pub let x: u32
            // Asymmetric! `a.x <= b.x` violates symmetry!
            pub fun equals(self, _ other: BadPoint) -> bool spec { effects no_alloc, no_recursion } { self.x <= other.x }
        }
        """

    private static let vacuousPreconditionSource = """
        mod test.ax3_vacuous

        pub protocol Vac {
            fun f(self) -> u32
            axiom bogus(a: Self) where a.f() < 5 && a.f() > 10 {
                a.f() == 999
            }
        }

        pub struct S: Vac {
            pub let v: u32
            pub fun f(self) -> u32 spec { effects no_alloc, no_recursion } { self.v }
        }
        """

    private static let impureAsyncAxiomSource = """
        mod test.ax3_impure_async
        pub async fun fetch() -> u32 { 1 }
        pub protocol AsyncLaw {
            fun id(self) -> u32
            axiom badWait(a: Self) {
                a.id() == await fetch()
            }
        }
        pub struct S: AsyncLaw {
            pub let v: u32
            pub fun id(self) -> u32 { self.v }
        }
        """

    private static let floatMetricOkSource = """
        mod test.ax3_float_ok

        pub protocol SymmetricMetric {
            fun dist(self, _ other: Self) -> f64
            // Only finite operands: NaN/Inf seeds legitimately break `==` and are excluded by the guard.
            axiom nonNegAndSym(a: Self, b: Self) where a.dist(a) == 0.0 && b.dist(b) == 0.0 {
                a.dist(b) == b.dist(a)
                a.dist(a) == 0.0
            }
        }

        pub struct ScalarF: SymmetricMetric {
            pub let v: f64
            pub fun dist(self, _ other: ScalarF) -> f64 spec { effects no_alloc, no_recursion } {
                let d: f64 = self.v - other.v
                d < 0.0 ? -d : d
            }
        }
        """

    private static let floatMetricBrokenSource = """
        mod test.ax3_float_bad

        pub protocol SymmetricMetric {
            fun dist(self, _ other: Self) -> f64
            axiom sym(a: Self, b: Self) {
                a.dist(b) == b.dist(a)
            }
        }

        pub struct BadScalarF: SymmetricMetric {
            pub let v: f64
            // Asymmetric signed difference!
            pub fun dist(self, _ other: BadScalarF) -> f64 spec { effects no_alloc, no_recursion } {
                self.v - other.v
            }
        }
        """

    private static let nestedOuterInitSource = """
        mod test.ax2_outer_init_ok

        pub struct Inner {
            pub let x: u32
        }

        pub struct Outer {
            private let inner: Inner
            invariant { self.inner.x < 10 }
            pub init() { Self(inner: Inner(x: 1)) }
        }
        """

    @Test("2-safety FormalSAT + RUP proves Equatable & inherited Hashable axioms on Point")
    func testValidEquatableAndHashableAxiomsWithRUP() throws {
        let checked = Checker.check(try Parser.parse(Self.validEquatableHashableSource))
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        #expect(
            checked.protocolAxioms.count == 4,
            "expected 4 instantiated axioms: \(checked.protocolAxioms.map(\.axiomName))"
        )

        let report = Verifier.verify(checked, certifyRUP: true)
        #expect(report.allProven, "FormalSAT failed: \(report.receipts)")
        let axiomReceipts = report.receipts.filter { $0.functionName.contains(".axiom.") }
        #expect(axiomReceipts.count == 4)
        for r in axiomReceipts {
            #expect(r.status == .proven, "axiom not proven: \(r)")
            #expect(r.rupCertified, "axiom RUP certificate missing: \(r)")
        }
    }

    @Test("Broken symmetry, vacuous where guard (R1), and impure async/await axiom are cleanly rejected")
    func testBrokenVacuousAndImpureAxioms() throws {
        let brokenChecked = Checker.check(try Parser.parse(Self.brokenEquatableSource))
        #expect(brokenChecked.isValid, "check failed: \(brokenChecked.diagnostics)")
        let brokenRep = Verifier.verify(brokenChecked)
        #expect(!brokenRep.allProven, "asymmetric equals MUST fail 2-safety axiom check")

        let vacChecked = Checker.check(try Parser.parse(Self.vacuousPreconditionSource))
        #expect(vacChecked.isValid, "check failed: \(vacChecked.diagnostics)")
        let vacRep = Verifier.verify(vacChecked)
        #expect(!vacRep.allProven, "vacuous where precondition MUST fail R1 non-vacuity check")

        let impureChecked = Checker.check(try Parser.parse(Self.impureAsyncAxiomSource))
        #expect(!impureChecked.isValid, "await inside protocol axiom MUST fail checker")
        #expect(impureChecked.diagnostics.contains { $0.message.contains("pure and wait-free") })
    }

    @Test(
        "Float protocol axioms defer to axiom-property-tested in al verify and auto-run seeded property tests in al test"
    )
    func testFloatAxiomPropertyTestOracle() throws {
        // Valid float metric: `al verify` marks `axiom-property-tested` (NEVER falsely `proven`!), `al test` PASSES!
        let okChecked = Checker.check(try Parser.parse(Self.floatMetricOkSource))
        #expect(okChecked.isValid, "check failed: \(okChecked.diagnostics)")
        let okRep = Verifier.verify(okChecked)
        let okAx = okRep.receipts.first { $0.functionName.contains(".axiom.") }
        #expect(
            okAx?.status == .deferred(reason: "axiom-property-tested"),
            "expected deferred property-tested: \(String(describing: okAx))"
        )
        let okOutcomes = try AlTestRunner.runTests(okChecked)
        #expect(
            okOutcomes.count == 1 && okOutcomes[0].passed,
            "valid float axiom property test should pass: \(okOutcomes)"
        )

        // Broken float metric: `al test` automatically catches the asymmetry!
        let badChecked = Checker.check(try Parser.parse(Self.floatMetricBrokenSource))
        #expect(badChecked.isValid, "check failed: \(badChecked.diagnostics)")
        let badOutcomes = try AlTestRunner.runTests(badChecked)
        #expect(
            badOutcomes.count == 1 && !badOutcomes[0].passed,
            "broken float axiom property test MUST fail: \(badOutcomes)"
        )
    }

    @Test("Nested struct invariant Outer.init() { Self(inner: Inner(x: 1)) } proves cleanly (thread-6 note)")
    func testNestedOuterInitInvariant() throws {
        let checked = Checker.check(try Parser.parse(Self.nestedOuterInitSource))
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        let rep = Verifier.verify(checked)
        #expect(rep.allProven, "Outer.init nested invariant should prove: \(rep.receipts)")
    }
}
