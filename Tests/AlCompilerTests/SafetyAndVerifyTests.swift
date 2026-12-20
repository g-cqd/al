internal import AlCheck
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("al Safety Checker & FormalSAT Verifier")
struct SafetyAndVerifyTests {
    @Test("Checker enforces secrecy, linearity, Free/Linear kinds, limit & seam monomorphism")
    func checkerSecurityAndLinearity() throws {
        let secretBranch = """
            sealed mod aemi.bad
            pub fun leak(_ a: secret u8, _ b: secret u8) -> u8
            spec { effects constant_time } {
                if a == b { 1 } else { 0 }
            }
            """
        #expect(!Checker.check(try Parser.parse(secretBranch)).isValid)

        let leakedLinear = "mod aemi.bad\npub fun drop_sock(_ s: move linear Socket) { let x = 1 }\n"
        #expect(
            Checker.check(try Parser.parse(leakedLinear)).diagnostics.contains { $0.message.contains("never consumed") }
        )

        let linearInArena = "mod aemi.bad\npub fun bad(_ a: Arena<Socket>) { }\n"
        #expect(Checker.check(try Parser.parse(linearInArena)).diagnostics.contains { $0.message.contains("Free") })

        let missingLimit = "mod aemi.bad\npub fun spin(_ n: u32) -> u32 { var i: u32 = 0\nfor i < n { i += 1 }\ni }\n"
        #expect(Checker.check(try Parser.parse(missingLimit)).diagnostics.contains { $0.message.contains("limit") })

        let genericSeam = "seam mod aemi.bad\npub fun id<T>(_ x: T) -> T { x }\n"
        #expect(Checker.check(try Parser.parse(genericSeam)).diagnostics.contains { $0.message.contains("seam") })
    }

    @Test("FormalSAT proves ternary clamp, 32-bit midpoint, equivalence & catches overflow mutations")
    func formalSATVerificationAndMutationTesting() throws {
        let validSrc = """
            proven mod aemi.math

            pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
            spec {
                requires low <= high
                ensures  result >= low && result <= high
            } {
                value < low ? low : (value > high ? high : value)
            }

            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec {
                requires lo <= hi
                ensures  result >= lo && result <= hi
            } {
                lo + ((hi - lo) >> 1)
            }
            """
        let validChecked = Checker.check(try Parser.parse(validSrc))
        #expect(validChecked.isValid)
        let validReport = Verifier.verify(validChecked)
        #expect(validReport.allProven)
        #expect(validReport.receipts.count == 2)

        // Buggy midpoint `(lo + hi) >> 1` caught for 32-bit overflow!
        let buggyMid = """
            proven mod aemi.bad
            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec { requires lo <= hi
                ensures result >= lo && result <= hi } {
                (lo + hi) >> 1
            }
            """
        let buggyReport = Verifier.verify(Checker.check(try Parser.parse(buggyMid)))
        #expect(!buggyReport.allProven)

        // Bit-level equivalence: scalar saturating add == `a +| b`!
        let equivSrc = """
            proven mod aemi.equiv
            pub fun add_sat_scalar(_ a: u8, _ b: u8) -> u8 spec { ensures true } {
                (255 - a) < b ? 255 : a + b
            }
            pub fun add_sat_op(_ a: u8, _ b: u8) -> u8 spec { ensures true } { a +| b }
            """
        let eqMod = try Parser.parse(equivSrc)
        let eqChecked = Checker.check(eqMod)
        guard case .function(let fnA) = eqMod.declarations[0],
            case .function(let fnB) = eqMod.declarations[1],
            let sig = eqChecked.functionTypes["add_sat_scalar"]
        else {
            Issue.record("expected two functions")
            return
        }
        #expect(Verifier.verifyEquivalence(fnA, fnB, sig: sig) == .proven)
    }
}
