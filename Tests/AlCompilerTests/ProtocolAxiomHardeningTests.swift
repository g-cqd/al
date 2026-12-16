internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("AX-3 RT-AX-3-S0 hardening: enum conformers, fail-closed purity, IEEE-754 oracle & vacuous guards")
struct ProtocolAxiomHardeningTests {
    private static let enumLieSource = """
        mod test.ax3_enum_lie
        pub protocol AlwaysFalse {
            fun tag(self) -> u32
            axiom lie(a: Self) { a.tag() == 999 }
        }
        pub enum BadEnum: AlwaysFalse {
            case one
            case two
            pub fun tag(self) -> u32 spec { effects no_alloc, no_recursion } { 1 }
        }
        """

    private static let payloadEnumSource = """
        mod test.ax3_payload_enum
        pub protocol Tagged {
            fun tag(self) -> u32
            axiom small(a: Self) { a.tag() < 10 }
        }
        pub enum Shape: Tagged {
            case dot
            case circle(u32)
            pub fun tag(self) -> u32 spec { effects no_alloc, no_recursion } { 1 }
        }
        """

    private static let allocCalleeSource = """
        mod test.ax3_alloc_callee
        pub fun allocLeak() -> bool {
            let p: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 8) }
            unsafe { UnsafeRawBuffer.free(p) }
            true
        }
        pub protocol P {
            fun id(self) -> u32
            axiom allocCall(a: Self) { allocLeak() }
        }
        pub struct S: P {
            pub let x: u32
            pub fun id(self) -> u32 spec { effects no_alloc, no_recursion } { self.x }
        }
        """

    private static let chainedUnsafeSource = """
        mod test.ax3_chained
        pub protocol P {
            fun idSelf(self) -> Self
            axiom chainedUnsafe(a: Self) { a.idSelf().badUnsafe() }
        }
        pub struct S: P {
            pub let x: u32
            pub fun idSelf(self) -> S spec { effects no_alloc, no_recursion } { self }
            pub fun badUnsafe(self) -> bool spec { effects unsafe } { true }
        }
        """

    private static let switchUnsafeSource = """
        mod test.ax3_switch_unsafe
        pub protocol P {
            fun id(self) -> u32
            axiom sw(a: Self) {
                switch a.x {
                    case 0 { unsafe { true } }
                    default { true }
                }
            }
        }
        pub struct S: P {
            pub let x: u32
            pub fun id(self) -> u32 spec { effects no_alloc, no_recursion } { self.x }
        }
        """

    private static let nanReflexiveSource = """
        mod test.ax3_nan_refl
        pub protocol FloatLaws {
            fun same(self, _ other: Self) -> bool
            axiom falseReflexive(a: Self) { a.same(a) }
        }
        pub struct Scalar: FloatLaws {
            pub let x: f64
            pub fun same(self, _ other: Scalar) -> bool spec { effects no_alloc, no_recursion } {
                self.x == other.x
            }
        }
        """

    private static let vacuousFloatGuardSource = """
        mod test.ax3_vacuous_float
        pub protocol FloatLaws {
            fun get(self) -> f64
            axiom vacuousWhereLie(a: Self) where a.get() > 123.0 && a.get() < 124.0 { false }
        }
        pub struct Scalar: FloatLaws {
            pub let x: f64
            pub fun get(self) -> f64 spec { effects no_alloc, no_recursion } { self.x }
        }
        """

    @Test("Unit enum axioms are verified (false law refuted) and payload enum axioms fail closed")
    func testEnumConformers() throws {
        let lie = Checker.check(try Parser.parse(Self.enumLieSource))
        #expect(lie.isValid, "check failed: \(lie.diagnostics)")
        #expect(lie.protocolAxioms.count == 1, "enum conformance must instantiate its axiom")
        let rep = Verifier.verify(lie)
        let receipt = rep.receipts.first { $0.functionName == "BadEnum.axiom.AlwaysFalse.lie" }
        #expect(receipt != nil, "enum axiom must produce a receipt: \(rep.receipts)")
        #expect(receipt?.status != .proven && !rep.allProven, "false enum axiom MUST NOT verify: \(rep.receipts)")

        let payload = Checker.check(try Parser.parse(Self.payloadEnumSource))
        #expect(!payload.isValid)
        #expect(payload.diagnostics.contains { $0.message.contains("payload enum 'Shape'") })
    }

    @Test("Purity is fail-closed: allocating callee, chained impure receiver and unsafe inside switch are rejected")
    func testPurityBypassesRejected() throws {
        for (label, src) in [
            ("alloc callee", Self.allocCalleeSource),
            ("chained receiver", Self.chainedUnsafeSource),
            ("switch unsafe", Self.switchUnsafeSource)
        ] {
            let checked = Checker.check(try Parser.parse(src))
            #expect(!checked.isValid, "\(label) MUST be rejected")
            #expect(
                checked.diagnostics.contains { $0.message.contains("must be pure and wait-free") },
                "\(label): \(checked.diagnostics)"
            )
        }
    }

    @Test("Float oracle seeds NaN/Inf/subnormals and fails vacuous guards")
    func testFloatOracleEdgesAndVacuity() throws {
        let nan = Checker.check(try Parser.parse(Self.nanReflexiveSource))
        #expect(nan.isValid, "check failed: \(nan.diagnostics)")
        let nanOut = try AlTestRunner.runTests(nan)
        #expect(nanOut.count == 1 && !nanOut[0].passed, "NaN breaks `x == x` reflexivity; oracle MUST fail: \(nanOut)")

        let vac = Checker.check(try Parser.parse(Self.vacuousFloatGuardSource))
        #expect(vac.isValid, "check failed: \(vac.diagnostics)")
        let vacOut = try AlTestRunner.runTests(vac)
        #expect(vacOut.count == 1 && !vacOut[0].passed, "a guard no seed satisfies MUST fail: \(vacOut)")
    }

    @Test("Enum axioms calling methods prove or refute (no sort mismatch); `.case` guards resolve against Self")
    func testEnumMethodAxiomsAndContextualGuards() throws {
        let truthSrc = """
            mod test.ax3_enum_truth
            pub protocol Tagged {
                fun tag(self) -> u32
                axiom inRange(a: Self) { a.tag() >= 1 && a.tag() <= 2 }
                axiom allOne(a: Self) { a.tag() == 1 }
            }
            pub enum TwoEnum: Tagged {
                case one
                case two
                pub fun tag(self) -> u32 spec { effects no_alloc, no_recursion } {
                    switch self {
                        case .one { 1 }
                        case .two { 2 }
                    }
                }
            }
            """
        let truth = Checker.check(try Parser.parse(truthSrc))
        #expect(truth.isValid, "check failed: \(truth.diagnostics)")
        let rep = Verifier.verify(truth)
        let inRange = rep.receipts.first { $0.functionName == "TwoEnum.axiom.Tagged.inRange" }
        let allOne = rep.receipts.first { $0.functionName == "TwoEnum.axiom.Tagged.allOne" }
        #expect(inRange?.status == .proven, "true enum law must prove: \(rep.receipts)")
        if case .counterexampleFound = allOne?.status {
        } else {
            Issue.record("false enum law must get a real counterexample, got \(String(describing: allOne?.status))")
        }

        let flipSrc = """
            mod test.ax3_enum_flip
            pub protocol Flag {
                fun flip(self) -> Self
                axiom onFlips(a: Self) where a == .on { a.flip() == .off }
            }
            pub enum Mode: Flag {
                case on
                case off
                pub fun flip(self) -> Mode spec { effects no_alloc, no_recursion } {
                    switch self {
                        case .on { .off }
                        case .off { .on }
                    }
                }
            }
            """
        let flip = Checker.check(try Parser.parse(flipSrc))
        #expect(flip.isValid, "contextual `.on` guard must resolve: \(flip.diagnostics)")
        let flipRep = Verifier.verify(flip)
        #expect(flipRep.allProven, "flip law must prove: \(flipRep.receipts)")
    }

    @Test("Enum methods with implicit self, u8 results and switch bodies: true laws prove, false laws are refuted")
    func testEnumImplicitSelfAndNarrowResults() throws {
        func axiomStatus(_ src: String) throws -> VerificationStatus? {
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "check failed: \(checked.diagnostics)")
            return Verifier.verify(checked).receipts.first { $0.functionName.contains(".axiom.") }?.status
        }
        func guarded(_ rhs: String) -> String {
            """
            mod test.ax3_enum_guard
            pub protocol P {
                fun code() -> u8
                axiom onIsOne(a: Self) where a == .on { a.code() == \(rhs) }
            }
            pub enum Mode: P {
                case on
                case off
                pub fun code() -> u8 spec { effects no_alloc, no_recursion } { self == .on ? 1 : 2 }
            }
            """
        }
        func switched(_ fallback: String) -> String {
            """
            mod test.ax3_enum_switch
            pub protocol Small {
                fun tag() -> u8
                axiom bounded(a: Self) { a.tag() < 3 }
            }
            pub enum Mode: Small {
                case on
                case off
                case idle
                pub fun tag() -> u8 spec { effects no_alloc, no_recursion } {
                    switch self {
                        case .on { 0 }
                        case .off { 1 }
                        default { \(fallback) }
                    }
                }
            }
            """
        }
        #expect(try axiomStatus(guarded("1")) == .proven)
        #expect(try axiomStatus(guarded("2")) == .counterexampleFound(obligation: "axiom_P_onIsOne[0]"))
        #expect(try axiomStatus(switched("2")) == .proven)
        #expect(try axiomStatus(switched("7")) == .counterexampleFound(obligation: "axiom_Small_bounded[0]"))
    }
}
