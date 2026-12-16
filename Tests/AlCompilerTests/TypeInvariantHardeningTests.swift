internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("AX-2 RT-AX-2P2 Soundness & Encapsulation Hardening")
struct TypeInvariantHardeningTests {
    private static let constFloatStructSrc = """
        mod test.rt_const_f32
        pub struct RingF {
            pub let w: f32
            pub let head: u32
            invariant { self.head < 256 }
            pub static let bad: RingF = RingF(w: 1.0, head: 999)
        }
        """

    private static let corruptOtherSrc = """
        mod test.rt_corrupt_other
        pub struct Small {
            private var x: u64
            invariant { self.x < 10 }
            pub fun corruptOther(self, mut other: Small) { other.x = 99 }
        }
        """

    private static let sneakMethodSrc = """
        mod test.rt_sneak_method
        pub struct Boxed {
            private var x: u64
            invariant { self.x < 10 }
            pub fun readSmall(self) -> u64 spec { ensures result < 10 } {
                var acc: u64 = self.x
                for i in 0..1 invariant acc == self.x { acc = acc +% 0 }
                acc
            }
            pub fun sneakViaMethod(mut self) -> u64 spec { ensures result < 10 } {
                self.x = 99
                let stolen: u64 = self.readSmall()
                self.x = 0
                stolen
            }
        }
        """

    private static let sneakFreeSrc = """
        mod test.rt_sneak_free
        pub struct Boxed {
            private var x: u64
            invariant { self.x < 10 }
            pub fun readSmall(self) -> u64 spec { ensures result < 10 } { self.x }
            pub fun sneakViaFree(mut self) -> u64 spec { ensures result < 10 } {
                self.x = 99
                let stolen: u64 = readSmallFree(self)
                self.x = 0
                stolen
            }
        }
        pub fun readSmallFree(_ b: Boxed) -> u64 spec { ensures result < 10 } { b.readSmall() }
        """

    private static let nestedCtorSrc = """
        mod test.rt_nested_ctor
        pub struct Inner {
            private let v: u64
            invariant { self.v < 10 }
            pub fun get(self) -> u64 spec { ensures result < 10 } { self.v }
        }
        pub struct Outer {
            private let inner: Inner
            pub fun makeBad() -> Outer { Outer(inner: Inner(v: 99)) }
        }
        """

    private static let switchAndExtendInitSrc = """
        mod test.rt_init_switch
        pub struct S {
            private var x: u32
            invariant { self.x < 10 }
            pub fun peek(self) -> u32 { self.x }
            pub init(_ mode: i32) {
                switch mode {
                    case 1 { let _a: u32 = self.peek() }
                    default { let _b: u32 = 0 }
                }
                Self(x: 5)
            }
        }
        extend S {
            pub init(_ a: i32, _ b: i32) {
                let _c: u32 = self.peek()
                Self(x: 5)
            }
        }
        """

    private static let impureCallInInvariantSrc = """
        mod test.rt_impure_inv
        pub fun allocIt() -> bool {
            let p: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 8) }
            unsafe { UnsafeRawBuffer.free(p) }
            true
        }
        pub struct S {
            pub let x: u32
            invariant { allocIt() }
        }
        """

    private static let nestedMutEscapeSrc = """
        mod test.rt_nested_mut
        pub struct Inner { pub var x: u32 }
        pub struct Outer {
            private var inner: Inner
            invariant { self.inner.x < 10 }
            pub fun escape(mut self) { clobber(mut self.inner.x) }
        }
        fun clobber(mut v: u32) { v = 99 }
        """

    private static let draftMutMethodSrc = """
        draft mod test.rt_draft_mut
        pub struct Box {
            private var x: u32
            invariant { self.x < 10 }
            pub fun setX(mut self, _ v: u32) { self.x = v }
        }
        """

    @Test(
        "RT-AX-2P2 FormalSAT: float constant-value, mut other, sneak method/free calls & nested Outer(Inner(99)) fail"
    )
    func testFormalHardening() throws {
        for (label, src) in [
            ("RingF float static let", Self.constFloatStructSrc),
            ("corruptOther(mut other)", Self.corruptOtherSrc),
            ("sneakViaMethod", Self.sneakMethodSrc),
            ("sneakViaFree", Self.sneakFreeSrc),
            ("nested Outer(Inner(99))", Self.nestedCtorSrc)
        ] {
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "\(label) check failed: \(checked.diagnostics)")
            let report = Verifier.verify(checked)
            #expect(!report.allProven, "\(label) MUST fail FormalSAT verification: \(report.receipts)")
        }
    }

    @Test("RT-AX-2P2 Checker & LLVM: switch/extend init, impure invariant callee, nested mut escape & draft mut trap")
    func testCheckerAndDraftRuntimeHardening() throws {
        let initChk = Checker.check(try Parser.parse(Self.switchAndExtendInitSrc))
        let initErrs = initChk.diagnostics.filter { $0.message.contains("before the type invariant is established") }
        #expect(initErrs.count == 2, "expected errors on BOTH switch-in-init and extend-init: \(initChk.diagnostics)")

        let impureChk = Checker.check(try Parser.parse(Self.impureCallInInvariantSrc))
        #expect(
            impureChk.diagnostics.contains { $0.message.contains("impure function 'allocIt'") },
            "expected impure invariant callee rejection: \(impureChk.diagnostics)"
        )

        let nestChk = Checker.check(try Parser.parse(Self.nestedMutEscapeSrc))
        #expect(
            nestChk.diagnostics.contains {
                $0.message.contains("cannot pass invariant-constrained field 'Outer.inner'")
            },
            "expected nested mut self.inner.x escape rejection: \(nestChk.diagnostics)"
        )

        let draftChk = Checker.check(try Parser.parse(Self.draftMutMethodSrc))
        #expect(draftChk.isValid, "draft check failed: \(draftChk.diagnostics)")
        let draftIr = LLVMEmitter.emit(draftChk)
        #expect(draftIr.contains("call void @llvm.trap()"), "draft mut self method MUST emit epilogue trap guard")
    }

    @Test("AX-2 regressions: self-method in invariant (no SIGBUS) & mixed linear-nested struct (SymbolRenderer)")
    func testSelfMethodInvariantAndMixedLinearStruct() throws {
        // RT-AX-2P2 SIGBUS catch (thread-6 & thread-11): calling `self.limit()` inside `invariant` must not recurse!
        let selfMethodSrc = """
            mod test.ax2_self_method_inv
            pub struct Box {
                private let v: u32
                invariant { self.v < self.limit() }
                pub fun limit(self) -> u32 spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }
                pub fun get(self) -> u32 spec { ensures result < 10 } { self.v }
            }
            """
        let boxChk = Checker.check(try Parser.parse(selfMethodSrc))
        #expect(boxChk.isValid, "check failed: \(boxChk.diagnostics)")
        let boxRep = Verifier.verify(boxChk)
        #expect(boxRep.allProven, "Box with self.limit() invariant must prove without SIGBUS: \(boxRep.receipts)")

        // thread-8 SymbolRenderer catch: struct with nested linear struct + u32 invariant field!
        let mixedLinearSrc = """
            mod test.ax2_mixed_linear
            pub linear struct Scratch {
                private let ptr: u64
                pub fun release(move self) {}
            }
            pub linear struct Renderer {
                private let scratch: Scratch
                private let maxTileSize: u32
                invariant { self.maxTileSize >= 32 && self.maxTileSize <= 512 }
                pub init() {
                    let s: Scratch = Scratch(ptr: 0)
                    Self(scratch: move s, maxTileSize: 64)
                }
                pub fun tileSize(self) -> u32 spec { ensures result >= 32 && result <= 512 } { self.maxTileSize }
                pub fun release(move self) {
                    let s: Scratch = move self.scratch
                    s.release()
                }
            }
            """
        let renChk = Checker.check(try Parser.parse(mixedLinearSrc))
        #expect(renChk.isValid, "Renderer check failed: \(renChk.diagnostics)")
        let renRep = Verifier.verify(renChk)
        for name in ["Renderer.invariant", "Renderer.init"] {
            #expect(renRep.receipts.first { $0.functionName == name }?.status == .proven, "\(name): \(renRep.receipts)")
        }
        // `tileSize` takes a receiver with a nested linear field, which is not a QF_BV parameter yet: its
        // `ensures` cannot be proven, so it must be reported as an unverified contract, never as a silent pass.
        let tile = renRep.receipts.first { $0.functionName == "Renderer.tileSize" }?.status
        if case .solverError(let msg) = tile, msg.contains("unverified contract") {
        } else {
            Issue.record("Renderer.tileSize: expected unverified contract, got \(String(describing: tile))")
        }
    }

    @Test("Invariant guard keyed by (type, instance): cross-type invariant method chains verify without recursion")
    func testInvariantGuardKeyedByInstance() throws {
        // thread-11 LOW: A's invariant calls self.cap(), which reads B.lim() on a field whose own invariant also
        // calls a method. Verification must terminate and keep B's proofs. (A.get stays `deferred` because a
        // nested-struct receiver is not a QF_BV parameter yet; that deferral is pre-existing and fails closed.)
        let crossTypeSrc = """
            mod test.ax2_guard_cross
            pub struct B {
                private let n: u32
                invariant { self.n < self.top() }
                pub fun top(self) -> u32 spec { effects no_alloc, no_recursion; ensures result == 50 } { 50 }
                pub fun lim(self) -> u32 spec { effects no_alloc, no_recursion; ensures result < 50 } { self.n }
            }
            pub struct A {
                private let v: u32
                private let b: B
                invariant { self.v < self.cap() }
                pub fun cap(self) -> u32 spec { effects no_alloc, no_recursion; ensures result < 50 } { self.b.lim() }
                pub fun get(self) -> u32 spec { ensures result < 50 } { self.v }
            }
            """
        let cross = Checker.check(try Parser.parse(crossTypeSrc))
        #expect(cross.isValid, "check failed: \(cross.diagnostics)")
        let rep = Verifier.verify(cross)
        for name in ["A.invariant", "B.invariant", "B.top", "B.lim"] {
            #expect(rep.receipts.first { $0.functionName == name }?.status == .proven, "\(name): \(rep.receipts)")
        }
        #expect(rep.receipts.first { $0.functionName == "A.get" }?.status != .proven || rep.allProven)
    }

    @Test("A deferred function's unproven `ensures` fails verify instead of passing as runtime-checked")
    func testDeferredEnsuresFailsVerify() throws {
        let src = """
            mod test.deferred_ensures
            pub struct B {
                private let n: u64
                invariant { self.n < 8 }
                pub fun lim(self) -> u64 spec { effects no_alloc, no_recursion; ensures result < 8 } { self.n }
            }
            pub struct A {
                private let p: B
                private let q: B
                private let v: u64
                invariant { self.v < self.cap() }
                pub fun cap(self) -> u64 spec { effects no_alloc, no_recursion } { self.p.lim() + self.q.lim() }
                pub fun lie(self) -> u64 spec { ensures result < 7 } { self.v }
            }
            pub fun idx(_ a: A) -> u64 spec { ensures result < 7 } { a.lie() }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        let rep = Verifier.verify(checked)
        #expect(!rep.allProven, "a false `ensures` on a deferred function must fail verify: \(rep.receipts)")
        for name in ["A.lie", "idx"] {
            let status = rep.receipts.first { $0.functionName == name }?.status
            if case .solverError(let msg) = status, msg.contains("unverified contract") {
            } else {
                Issue.record("\(name) should be an unverified-contract failure, got \(String(describing: status))")
            }
        }
        // Without `ensures`, a deferred function stays deferred (runtime bounds checks still apply).
        let cap = rep.receipts.first { $0.functionName == "A.cap" }?.status
        #expect(cap == .deferred(reason: "non-bv-deferred"))
    }

    @Test("An unverified caller of a `requires` callee: runtime-checked below `proven`, a verify error in `proven`")
    func testDeferredCallerCannotBreakCalleeRequires() throws {
        func source(_ policy: String) -> String {
            """
            \(policy)mod test.deferred_requires
            pub fun at(_ s: Span<u8>, _ k: usize) -> u8 spec { requires k < s.count } { s[k] }
            pub struct B {
                private let w: u64
                pub fun lim(self) -> u64 spec { effects no_alloc, no_recursion } { 7 }
                invariant { self.w < self.lim() }
            }
            pub struct A { private let p: B }
            pub fun caller(_ a: A, _ s: Span<u8>) -> u8 { at(s, 1099511627776) }
            pub fun trusted(_ s: Span<u8>) -> u8 spec { effects unsafe } { at(s, 1099511627776) }
            """
        }
        // `safe`: the call is checked at run time in the caller.
        let safe = Checker.check(try Parser.parse(source("")))
        #expect(safe.isValid, "check failed: \(safe.diagnostics)")
        #expect(Verifier.verify(safe).allProven)
        let ir = LLVMEmitter.emit(safe)
        let callerIR = ir.components(separatedBy: "define").first { $0.contains("@caller(") } ?? ""
        #expect(callerIR.contains("icmp ult i64 1099511627776") && callerIR.contains("@llvm.trap()"), "\(callerIR)")
        // `effects unsafe` is an explicit trust boundary: no call-site check.
        let trustedIR = ir.components(separatedBy: "define").first { $0.contains("@trusted(") } ?? ""
        #expect(!trustedIR.contains("@llvm.trap()"), "\(trustedIR)")

        // `proven`: an unverified caller is a verify error.
        let proven = Checker.check(try Parser.parse(source("proven ")))
        #expect(proven.isValid, "check failed: \(proven.diagnostics)")
        let rep = Verifier.verify(proven)
        let status = rep.receipts.first { $0.functionName == "caller" }?.status
        if case .solverError(let msg) = status, msg.contains("unverified precondition"), msg.contains("'at'") {
        } else {
            Issue.record(
                "proven caller should be an unverified-precondition failure, got \(String(describing: status))"
            )
        }
    }
}
