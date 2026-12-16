internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("AX-2 Type Representation invariant { ... } Blocks on struct & actor")
struct TypeInvariantTests {
    private static let validRingLibSource = """
        proven mod test.ax2_ring_lib

        pub struct RingHead {
            private var head: u64
            let cap: u64

            invariant {
                self.head < 64
                self.cap == 64
            }

            pub fun peekIndex(self) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result < 64
            } {
                self.head
            }

            pub fun advance(mut self)
            spec {
                effects no_alloc, no_recursion
            } {
                self.head = (self.head +% 1) & 63
            }

            pub fun reset(mut self)
            spec {
                effects no_alloc, no_recursion
            } {
                self.head = 0
            }
        }

        pub fun makeZero() -> RingHead
        spec {
            effects no_alloc, no_recursion
        } {
            RingHead(head: 0, cap: 64)
        }
        """

    private static let validRingTestSource =
        validRingLibSource + """

            test "valid struct invariant verifies and runs cleanly" {
                var r: RingHead = makeZero()
                r.advance()
                let i1: u64 = r.peekIndex()
                r.reset()
                let i2: u64 = r.peekIndex()
                i1 == 1 && i2 == 0
            }
            """

    private static let secretFieldSource = """
        proven mod test.ax2_secret

        pub struct SecretBox {
            private var k: secret u64

            invariant {
                self.k < 64
            }

            pub fun readCt(self) -> secret u64
            spec {
                effects no_alloc, no_recursion, constant_time
            } {
                self.k
            }
        }
        """

    private static let badEncapsulationSource = """
        mod test.ax2_pub_var
        pub struct Leaky {
            pub var head: u64
            invariant { self.head < 64 }
        }
        """

    private static let externalMutSource = """
        mod test.ax2_ext_mut
        pub struct Boxed {
            var head: u64
            invariant { self.head < 64 }
        }
        pub fun smash(b: inout Boxed) {
            b.head = 99
        }
        """

    private static let mutEscapeSource = """
        mod test.ax2_mut_escape
        pub struct Boxed {
            private var head: u64
            invariant { self.head < 64 }
            pub mutating fun escape() {
                clobber(inout self.head)
            }
        }
        fun clobber(x: inout u64) { x = 99 }
        """

    private static let rawLoadSource = """
        mod test.ax2_raw_load
        pub struct Guarded {
            private var head: u64
            invariant { self.head < 64 }
        }
        pub fun forge(p: u64) -> Guarded
        spec { effects unsafe } {
            unsafe { UnsafeRawBuffer.load<Guarded>(p, at: 0) }
        }
        """

    private static let unsatInvariantSource = """
        mod test.ax2_unsat
        pub struct Contradictory {
            private var x: u64
            invariant {
                self.x < 5
                self.x > 10
            }
        }
        """

    private static let badConstructSource = """
        mod test.ax2_bad_ctor
        pub struct RingHead {
            private var head: u64
            invariant { self.head < 64 }
        }
        pub fun forge() -> RingHead {
            RingHead(head: 99)
        }
        """

    private static let badMutAndThrowSource = """
        mod test.ax2_bad_throw
        pub enum E { case fail }
        pub struct RingHead {
            private var head: u64
            invariant { self.head < 64 }

            pub mutating fun breakOnThrow(flag: bool) throws(E) {
                self.head = 99
                if flag { throw E.fail }
                self.head = 0
            }
        }
        """

    private static let badActorAwaitSource = """
        mod test.ax2_actor_await
        pub async fun yieldOnce() -> u64 { 1 }
        pub actor Vault {
            private var bal: u64
            invariant { self.bal <= 1000 }

            pub async mutating fun badSuspend() -> u64 {
                self.bal = 9999
                let n: u64 = await yieldOnce()
                self.bal = 0
                n
            }
        }
        """

    private static let validActorAwaitSource = """
        mod test.ax2_actor_ok
        pub async fun yieldOnce() -> u64 { 1 }
        pub actor Vault {
            private var bal: u64
            invariant { self.bal <= 1000 }

            pub async mutating fun safeSuspend() -> u64
            spec { ensures result <= 1000 } {
                self.bal = 500
                let _n: u64 = await yieldOnce()
                // Post-await `self.bal` is havocked but still satisfies `<= 1000`!
                self.bal
            }
        }
        """

    @Test("Valid struct invariant proves methods, emits LLVM !range metadata, and suppresses !range on secret/CT")
    func testValidStructInvariantAndLlvmRange() throws {
        let libChecked = Checker.check(try Parser.parse(Self.validRingLibSource))
        #expect(libChecked.isValid, "check failed: \(libChecked.diagnostics)")
        let report = Verifier.verify(libChecked)
        #expect(report.allProven, "FormalSAT failed: \(report.receipts)")

        let llvm = LLVMEmitter.emit(libChecked)
        #expect(llvm.contains("!range !100000"), "expected !range metadata on proven RingHead.head load")
        #expect(llvm.contains("!{i64 0, i64 64}"), "expected half-open [0, 64) range metadata")

        let runChecked = Checker.check(try Parser.parse(Self.validRingTestSource))
        #expect(runChecked.isValid, "run check failed: \(runChecked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(runChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")

        // R7 CT gate: secret field & constant_time fn must NEVER receive !range metadata!
        let secChecked = Checker.check(try Parser.parse(Self.secretFieldSource))
        #expect(secChecked.isValid, "secret check failed: \(secChecked.diagnostics)")
        let secLlvm = LLVMEmitter.emit(secChecked)
        #expect(!secLlvm.contains("!range"), "secret/CT field load MUST NOT emit !range metadata")
    }

    @Test("R3 & §4.1b static encapsulation: pub var, external write, mut field escape & UnsafeRawBuffer.load rejected")
    func testStaticEncapsulationErrors() throws {
        let cases: [(String, String)] = [
            (Self.badEncapsulationSource, "cannot be 'pub var'"),
            (Self.externalMutSource, "cannot mutate invariant-constrained field"),
            (Self.mutEscapeSource, "cannot pass invariant-constrained field"),
            (Self.rawLoadSource, "UnsafeRawBuffer.load<Guarded>")
        ]
        for (src, expected) in cases {
            let checked = Checker.check(try Parser.parse(src))
            #expect(!checked.isValid, "expected check failure containing '\(expected)'")
            #expect(
                checked.diagnostics.contains { $0.message.contains(expected) },
                "diagnostics \(checked.diagnostics) did not contain '\(expected)'"
            )
        }
    }

    @Test("R1 & R4 FormalSAT: unsat invariant, invalid construction, throw-path breakage & actor await re-entrancy")
    func testFormalInvariantSoundness() throws {
        // R1: unsatisfiable invariant fails verification
        let unsatChecked = Checker.check(try Parser.parse(Self.unsatInvariantSource))
        #expect(unsatChecked.isValid, "check failed: \(unsatChecked.diagnostics)")
        let unsatRep = Verifier.verify(unsatChecked)
        #expect(!unsatRep.allProven, "unsatisfiable invariant MUST fail FormalSAT")

        // Memberwise construction violating invariant fails verification
        let ctorChecked = Checker.check(try Parser.parse(Self.badConstructSource))
        #expect(ctorChecked.isValid, "check failed: \(ctorChecked.diagnostics)")
        #expect(!Verifier.verify(ctorChecked).allProven, "invalid memberwise RingHead(head: 99) MUST fail")

        // R4: mut self method breaking invariant on throw path fails verification
        let throwChecked = Checker.check(try Parser.parse(Self.badMutAndThrowSource))
        #expect(throwChecked.isValid, "check failed: \(throwChecked.diagnostics)")
        #expect(!Verifier.verify(throwChecked).allProven, "throw-path invariant breakage MUST fail")

        // R4 Actor await: breaking invariant before `await` fails verification
        let badActorChecked = Checker.check(try Parser.parse(Self.badActorAwaitSource))
        #expect(badActorChecked.isValid, "check failed: \(badActorChecked.diagnostics)")
        #expect(!Verifier.verify(badActorChecked).allProven, "actor breaking invariant before await MUST fail")

        // R4 Actor await: preserving invariant before `await` + relying on re-assumed post-await invariant PASSES!
        let okActorChecked = Checker.check(try Parser.parse(Self.validActorAwaitSource))
        #expect(okActorChecked.isValid, "check failed: \(okActorChecked.diagnostics)")
        let okActorRep = Verifier.verify(okActorChecked)
        #expect(okActorRep.allProven, "valid actor await invariant should prove: \(okActorRep.receipts)")
    }

    @Test("§4.1b #3 init self-call, R4 defer invariant restore/break & §4.1c #1 draft runtime trap guard")
    func testInitDeferAndDraftBoundary() throws {
        // §4.1b #3: calling `self.method()` inside `init` before invariant is established is rejected
        let badInitSrc = """
            mod test.ax2_init_self
            pub struct RingHead {
                private var head: u64
                invariant { self.head < 64 }
                pub init() {
                    let _x: u64 = self.peek()
                    RingHead(head: 0)
                }
                pub fun peek() -> u64 { self.head }
            }
            """
        let badInit = Checker.check(try Parser.parse(badInitSrc))
        #expect(!badInit.isValid)
        #expect(badInit.diagnostics.contains { $0.message.contains("before the type invariant is established") })

        // R4 defer: restoring invariant in `defer` PROVES, breaking invariant in `defer` FAILS!
        let deferRestoreSrc = """
            mod test.ax2_defer_ok
            pub struct RingHead {
                private var head: u64
                invariant { self.head < 64 }
                pub mutating fun tempMut() {
                    defer { self.head = 0 }
                    self.head = 99
                }
            }
            """
        let deferOk = Checker.check(try Parser.parse(deferRestoreSrc))
        #expect(deferOk.isValid, "check failed: \(deferOk.diagnostics)")
        #expect(Verifier.verify(deferOk).allProven, "defer-restored invariant should prove")

        let deferBreakSrc = """
            mod test.ax2_defer_bad
            pub struct RingHead {
                private var head: u64
                invariant { self.head < 64 }
                pub mutating fun breakInDefer() {
                    defer { self.head = 99 }
                    self.head = 0
                }
            }
            """
        let deferBad = Checker.check(try Parser.parse(deferBreakSrc))
        #expect(deferBad.isValid, "check failed: \(deferBad.diagnostics)")
        #expect(!Verifier.verify(deferBad).allProven, "defer-broken invariant MUST fail")

        // §4.1c #1: `draft` construction emits runtime `@llvm.trap()` guard & zero `!range` metadata!
        let draftSrc = """
            draft mod test.ax2_draft
            pub struct RingHead {
                private var head: u64
                invariant { self.head < 64 }
            }
            pub fun makeAny(h: u64) -> RingHead {
                RingHead(head: h)
            }
            """
        let draftChecked = Checker.check(try Parser.parse(draftSrc))
        #expect(draftChecked.isValid, "draft check failed: \(draftChecked.diagnostics)")
        let draftLlvm = LLVMEmitter.emit(draftChecked)
        #expect(draftLlvm.contains("call void @llvm.trap()"), "draft construction MUST emit runtime invariant trap")
        #expect(!draftLlvm.contains("!range"), "draft module MUST NOT emit !range metadata")
    }
}
