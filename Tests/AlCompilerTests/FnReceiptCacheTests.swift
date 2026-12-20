import Testing

@testable import AlCheck
@testable import AlParse
@testable import AlVerify

@Suite("FnReceiptCache Soundness & Invalidation")
struct FnReceiptCacheTests {
    @Test("Does not serve stale .proven receipt when callee spec or body changes")
    func invalidatesOnCalleeChange() throws {
        Verifier.FnReceiptCache.shared.clear()
        let good = """
            proven mod test.fn_cache_callee
            pub fun helper(_ x: u64) -> u64 spec { requires x < 100
                ensures result > 0 } { x + 1 }
            pub fun caller(_ x: u64) -> u64 spec { requires x < 100
                ensures result > 0 } { helper(x) }
            """
        let bad = """
            proven mod test.fn_cache_callee
            pub fun helper(_ x: u64) -> u64 spec { requires x < 100
                ensures result >= 0 } { 0 }
            pub fun caller(_ x: u64) -> u64 spec { requires x < 100
                ensures result > 0 } { helper(x) }
            """
        let rGood = Verifier.verify(Checker.check(try Parser.parse(good)))
        #expect(rGood.allProven)

        let rBad = Verifier.verify(Checker.check(try Parser.parse(bad)))
        let callerReceipt = try #require(rBad.receipts.first(where: { $0.functionName == "caller" }))
        #expect(callerReceipt.status != .proven)
    }

    @Test("Does not serve stale .proven receipt when referenced StructLayout changes")
    func invalidatesOnStructLayoutChange() throws {
        Verifier.FnReceiptCache.shared.clear()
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
        Verifier.FnReceiptCache.shared.clear()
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
        Verifier.FnReceiptCache.shared.clear()
        let src = """
            proven mod test.fn_cache_rup
            pub fun inc(_ x: u32) -> u32 spec { requires x < 1000
                ensures result > x } { x + 1 }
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
        Verifier.FnReceiptCache.shared.clear()
        let tight = """
            proven mod test.fn_cache_inv
            pub struct Bounded {
                pub let value: u32
                invariant { self.value <= 100 }
                pub fun addOne() -> u32 spec { ensures result <= 101 } { self.value + 1 }
            }
            """
        let loose = """
            proven mod test.fn_cache_inv
            pub struct Bounded {
                pub let value: u32
                invariant { self.value <= 1000 }
                pub fun addOne() -> u32 spec { ensures result <= 101 } { self.value + 1 }
            }
            """
        let rTight = Verifier.verify(Checker.check(try Parser.parse(tight)))
        #expect(rTight.allProven)

        let rLoose = Verifier.verify(Checker.check(try Parser.parse(loose)))
        let fnReceipt = try #require(rLoose.receipts.first(where: { $0.functionName == "Bounded.addOne" }))
        #expect(fnReceipt.status != .proven)
    }

    @Test("RT-43 CRITICAL-1: invalidates on contextual .fallback enum constant in free function spec")
    func invalidatesOnContextualEnumConstant() throws {
        Verifier.FnReceiptCache.shared.clear()
        let good = """
            mod test.rt43_ctx_good
            pub enum Mode { case on
                case off
                pub static let fallback: Mode = .off }
            pub fun check(_ m: Mode) -> bool spec { ensures result == (m == .fallback) } { m == .off }
            """
        let bad = """
            mod test.rt43_ctx_bad
            pub enum Mode { case on
                case off
                pub static let fallback: Mode = .on }
            pub fun check(_ m: Mode) -> bool spec { ensures result == (m == .fallback) } { m == .off }
            """
        #expect(Verifier.verify(Checker.check(try Parser.parse(good))).allProven)
        let rBad = Verifier.verify(Checker.check(try Parser.parse(bad)))
        let receipt = try #require(rBad.receipts.first(where: { $0.functionName == "check" }))
        #expect(receipt.status != .proven)
    }

    @Test("RT-43 CRITICAL-2: invalidates on chained sibling static constant inside constant initializer")
    func invalidatesOnChainedSiblingConstant() throws {
        Verifier.FnReceiptCache.shared.clear()
        let safe = """
            proven mod test.rt43_chain_good
            pub struct S {
                pub static let a: u8 = 10
                pub static let b: u8 = a + 5
            }
            pub fun addB(_ x: u8) -> u8 spec { requires x <= 200 } { x + S.b }
            """
        let bad = """
            proven mod test.rt43_chain_bad
            pub struct S {
                pub static let a: u8 = 100
                pub static let b: u8 = a + 5
            }
            pub fun addB(_ x: u8) -> u8 spec { requires x <= 200 } { x + S.b }
            """
        #expect(Verifier.verify(Checker.check(try Parser.parse(safe))).allProven)
        let rBad = Verifier.verify(Checker.check(try Parser.parse(bad)))
        let receipt = try #require(rBad.receipts.first(where: { $0.functionName == "addB" }))
        #expect(receipt.status != .proven)
    }

    @Test("RT-43 CRITICAL-3: invalidates when helper method called inside struct invariant changes")
    func invalidatesOnInvariantInstanceMethodChange() throws {
        Verifier.FnReceiptCache.shared.clear()
        let good = """
            mod test.rt43_inv_method_good
            pub struct Box {
                let v: u64
                pub static fun limit() -> u64 spec { effects no_alloc, no_recursion } { 10 }
                invariant { self.v < Box.limit() }
                pub fun get() -> u64 spec { ensures result < 10 } { self.v }
            }
            """
        let bad = """
            mod test.rt43_inv_method_bad
            pub struct Box {
                let v: u64
                pub static fun limit() -> u64 spec { effects no_alloc, no_recursion } { 99 }
                invariant { self.v < Box.limit() }
                pub fun get() -> u64 spec { ensures result < 10 } { self.v }
            }
            """
        let cGood = Checker.check(try Parser.parse(good))
        #expect(cGood.isValid)
        #expect(Verifier.verify(cGood).allProven)
        let cBad = Checker.check(try Parser.parse(bad))
        #expect(cBad.isValid)
        let rBad = Verifier.verify(cBad)
        let receipt = try #require(rBad.receipts.first(where: { $0.functionName == "Box.get" }))
        #expect(receipt.status != .proven)
    }

    @Test("RT-43 CRITICAL-3b: invalidates when self.limit() instance method inside invariant changes (852c9c7)")
    func invalidatesOnInvariantSelfInstanceMethodChange() throws {
        Verifier.FnReceiptCache.shared.clear()
        let good = """
            mod test.rt43_inv_self_good
            pub struct Box {
                let v: u64
                pub fun limit() -> u64 spec { effects no_alloc, no_recursion } { 10 }
                invariant { self.v < self.limit() }
                pub fun get() -> u64 spec { ensures result < 10 } { self.v }
            }
            """
        let bad = """
            mod test.rt43_inv_self_bad
            pub struct Box {
                let v: u64
                pub fun limit() -> u64 spec { effects no_alloc, no_recursion } { 99 }
                invariant { self.v < self.limit() }
                pub fun get() -> u64 spec { ensures result < 10 } { self.v }
            }
            """
        let cGood = Checker.check(try Parser.parse(good))
        #expect(cGood.isValid)
        #expect(Verifier.verify(cGood).allProven)
        let cBad = Checker.check(try Parser.parse(bad))
        #expect(cBad.isValid)
        let rBad = Verifier.verify(cBad)
        let receipt = try #require(rBad.receipts.first(where: { $0.functionName == "Box.get" }))
        #expect(receipt.status != .proven)
    }

    @Test("RT-43 HIGH-1: a disabled ProofCache neither stores nor serves entries")
    func respectsProofCacheDisabledFlag() {
        // A private instance: toggling `ProofCache.shared` would race with suites running in parallel.
        let cache = ProofCache()
        cache.isEnabled = false
        cache.store(.proven, for: "rt43::disabled::key")
        #expect(cache.lookup("rt43::disabled::key") == nil)
        cache.isEnabled = true
        #expect(cache.lookup("rt43::disabled::key") == nil)
        cache.store(.proven, for: "rt43::disabled::key")
        #expect(cache.lookup("rt43::disabled::key") == .proven)
    }
}
