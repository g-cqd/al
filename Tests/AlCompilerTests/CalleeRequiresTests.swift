internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Callee `requires` at unverified call sites (run-time trap, verify error, unsafe blocks)")
struct CalleeRequiresTests {
    @Test("Unverified callers of a `requires` callee: trapped at run time, or a verify error in `proven`")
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
            pub fun caller(_ a: A, _ s: Span<u8>) -> u8 spec { effects no_alloc } { at(s, 1099511627776) }
            pub fun trustedOutside(_ s: Span<u8>) -> u8 spec { effects unsafe } { at(s, 1099511627776) }
            pub fun trustedInside(_ s: Span<u8>) -> u8 spec { effects unsafe } { unsafe { at(s, 1099511627776) } }
            """
        }
        func body(_ ir: String, _ name: String) -> String {
            ir.components(separatedBy: "define").first { $0.contains("@\(name)(") } ?? ""
        }
        func status(_ rep: ModuleVerificationReport, _ name: String) -> VerificationStatus? {
            rep.receipts.first { $0.functionName == name }?.status
        }
        // `safe`: every unverified call is checked at run time, including every call in an `effects unsafe` function.
        let safe = Checker.check(try Parser.parse(source("")))
        #expect(safe.isValid, "check failed: \(safe.diagnostics)")
        #expect(Verifier.verify(safe).allProven)
        let ir = LLVMEmitter.emit(safe)
        for name in ["caller", "trustedOutside", "trustedInside"] {
            let fn = body(ir, name)
            #expect(fn.contains("icmp ult i64 1099511627776") && fn.contains("@llvm.trap()"), "\(name): \(fn)")
        }

        // `proven`: an unverified call outside an `unsafe { }` block is a verify error; inside one it is trapped.
        let proven = Checker.check(try Parser.parse(source("proven ")))
        #expect(proven.isValid, "check failed: \(proven.diagnostics)")
        let rep = Verifier.verify(proven)
        for name in ["caller", "trustedOutside"] {
            if case .solverError(let msg) = status(rep, name), msg.contains("unverified precondition"),
                msg.contains("'at'")
            {
            } else {
                Issue.record(
                    "\(name) should be an unverified-precondition failure, got \(String(describing: status(rep, name)))"
                )
            }
        }
        #expect(status(rep, "trustedInside") == .deferred(reason: "unsafe-runtime-checked"))
        let provenIR = LLVMEmitter.emit(proven)
        #expect(body(provenIR, "trustedInside").contains("@llvm.trap()"), "\(body(provenIR, "trustedInside"))")
    }
}
