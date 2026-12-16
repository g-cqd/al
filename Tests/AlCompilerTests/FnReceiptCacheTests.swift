import Testing

@testable import AlCheck
@testable import AlParse
@testable import AlVerify

@Suite("FnReceiptCache Soundness & Invalidation")
struct FnReceiptCacheTests {
    @Test("Does not serve stale .proven receipt when callee spec or body changes")
    func invalidatesOnCalleeChange() throws {
        ProofCache.shared.clear()
        let good = """
            proven mod test.fn_cache_callee
            pub fun helper(_ x: u64) -> u64 spec { requires x < 100; ensures result > 0 } { x + 1 }
            pub fun caller(_ x: u64) -> u64 spec { requires x < 100; ensures result > 0 } { helper(x) }
            """
        let bad = """
            proven mod test.fn_cache_callee
            pub fun helper(_ x: u64) -> u64 spec { requires x < 100; ensures result >= 0 } { 0 }
            pub fun caller(_ x: u64) -> u64 spec { requires x < 100; ensures result > 0 } { helper(x) }
            """
        let rGood = Verifier.verify(Checker.check(try Parser.parse(good)))
        #expect(rGood.allProven)

        let rBad = Verifier.verify(Checker.check(try Parser.parse(bad)))
        let callerReceipt = try #require(rBad.receipts.first(where: { $0.functionName == "caller" }))
        #expect(callerReceipt.status != .proven)
    }

    @Test("Does not serve stale .proven receipt when referenced StructLayout changes")
    func invalidatesOnStructLayoutChange() throws {
        ProofCache.shared.clear()
        let narrow = """
            proven mod test.fn_cache_struct
            pub struct Box { pub let value: u8 }
            pub fun readPlusOne(_ b: Box) -> u16 { (b.value as u16) + 1 }
            """
        let wide = """
            proven mod test.fn_cache_struct
            pub struct Box { pub let value: u16 }
            pub fun readPlusOne(_ b: Box) -> u16 { (b.value as u16) + 1 }
            """
        let rNarrow = Verifier.verify(Checker.check(try Parser.parse(narrow)))
        #expect(rNarrow.allProven)

        let rWide = Verifier.verify(Checker.check(try Parser.parse(wide)))
        let fnReceipt = try #require(rWide.receipts.first(where: { $0.functionName == "readPlusOne" }))
        #expect(fnReceipt.status != .proven)
    }

    @Test("Does not serve stale .proven receipt when constant initializer changes")
    func invalidatesOnConstantChange() throws {
        ProofCache.shared.clear()
        let safeConst = """
            proven mod test.fn_cache_const
            pub struct Limits { pub static let bias: u8 = 10 }
            pub fun addBias(_ x: u8) -> u8 spec { requires x <= 200 } { x + Limits.bias }
            """
        let overflowConst = """
            proven mod test.fn_cache_const
            pub struct Limits { pub static let bias: u8 = 100 }
            pub fun addBias(_ x: u8) -> u8 spec { requires x <= 200 } { x + Limits.bias }
            """
        let rSafe = Verifier.verify(Checker.check(try Parser.parse(safeConst)))
        #expect(rSafe.allProven)

        let rOverflow = Verifier.verify(Checker.check(try Parser.parse(overflowConst)))
        let fnReceipt = try #require(rOverflow.receipts.first(where: { $0.functionName == "addBias" }))
        #expect(fnReceipt.status != .proven)
    }

    @Test("Bypasses FnReceiptCache under certifyRUP and still emits valid RUP certificates")
    func bypassesUnderCertifyRUP() throws {
        ProofCache.shared.clear()
        let src = """
            proven mod test.fn_cache_rup
            pub fun inc(_ x: u32) -> u32 spec { requires x < 1000; ensures result > x } { x + 1 }
            """
        let checked = Checker.check(try Parser.parse(src))
        let warm = Verifier.verify(checked, certifyRUP: false)
        #expect(warm.allProven)
        let certified = Verifier.verify(checked, certifyRUP: true)
        #expect(certified.allProven)
        #expect(certified.allRUPCertified)
    }

    @Test("Does not serve stale .proven receipt when struct invariant changes (AX-2)")
    func invalidatesOnStructInvariantChange() throws {
        ProofCache.shared.clear()
        let tight = """
            proven mod test.fn_cache_inv
            pub struct Bounded {
                pub let value: u32
                invariant { self.value <= 100 }
                pub fun addOne(self) -> u32 spec { ensures result <= 101 } { self.value + 1 }
            }
            """
        let loose = """
            proven mod test.fn_cache_inv
            pub struct Bounded {
                pub let value: u32
                invariant { self.value <= 1000 }
                pub fun addOne(self) -> u32 spec { ensures result <= 101 } { self.value + 1 }
            }
            """
        let rTight = Verifier.verify(Checker.check(try Parser.parse(tight)))
        #expect(rTight.allProven)

        let rLoose = Verifier.verify(Checker.check(try Parser.parse(loose)))
        let fnReceipt = try #require(rLoose.receipts.first(where: { $0.functionName == "Bounded.addOne" }))
        #expect(fnReceipt.status != .proven)
    }
}
