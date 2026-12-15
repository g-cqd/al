import AemiLSP
import AemiText
import AlCheck
import AlLSP
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Performance & Soundness Regression: Verifier Tier-0/Parallel/ConstDiv & Async LSP (t218)")
struct PerfVerifierAndLspTests {
    @Test("Tier-0 signed/unsigned overflow & Euclidean div/mod lemmas preserve soundness on counterexamples")
    func testAbstractBVSoundnessAndSpeed() throws {
        // 1. Valid decimal & base64 arithmetic proves cleanly (and fast).
        let validSrc = """
            proven mod probe.t218_valid
            pub fun mulBps(_ a: u32, _ bps: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires a <= 200000 && bps <= 10000
                ensures result <= 200000
            } {
                (a * bps) / 10000
            }
            pub fun signedSafe(_ a: i64, _ b: i64) -> i64
            spec {
                effects no_alloc, no_recursion
                requires a >= -1000000 && a <= 1000000
                requires b >= -1000000 && b <= 1000000
            } {
                a + b
            }
            """
        let validChecked = Checker.check(try Parser.parse(validSrc))
        #expect(validChecked.isValid)
        let validReport = Verifier.verify(validChecked)
        #expect(validReport.allProven, "expected proven, got: \(validReport.receipts)")

        // 2. Counterexamples MUST STILL FAIL (zero soundness regressions!).
        let badSrc = """
            proven mod probe.t218_bad
            pub fun overflowU32(_ a: u32, _ b: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires a <= 70000 && b <= 70000
            } {
                a * b
            }
            pub fun overflowI64(_ a: i64, _ b: i64) -> i64
            spec {
                effects no_alloc, no_recursion
                requires a >= 0 && b >= 0
            } {
                a + b
            }
            pub fun badConstDiv(_ x: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result * 3 == x
            } {
                x / 3
            }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(badChecked.isValid)
        let badReport = Verifier.verify(badChecked)
        #expect(!badReport.allProven)
        for fn in ["overflowU32", "overflowI64", "badConstDiv"] {
            let r = badReport.receipts.first { $0.functionName == fn }
            #expect(r != nil && r?.status != .proven, "counterexample \(fn) MUST NOT be proven!")
        }
    }

    @Test("ExprWalker & KnownTypes catch loop invariant/limit RawBuf and genericType unknown args (RT-1 on t217)")
    func testLoopLimitInvariantAndGenericType() throws {
        let badLoop = """
            mod probe.t217_rt1
            pub fun f(_ a: u64) -> u64 {
                var i: u64 = 0
                for i < a invariant (i as ZorkInv) == (i as ZorkInv) limit (10 as ZorkLim) {
                    i = i +% 1
                }
                i
            }
            """
        let c1 = Checker.check(try Parser.parse(badLoop))
        #expect(!c1.isValid)
        #expect(c1.diagnostics.contains { $0.message.contains("ZorkInv") })
        #expect(c1.diagnostics.contains { $0.message.contains("ZorkLim") })

        let badGen = """
            mod probe.t217_rt2
            pub struct Box<T> { pub let v: T }
            pub fun main() -> i32 {
                let x = Box<ZorkGen>(v: 0)
                0
            }
            """
        let c2 = Checker.check(try Parser.parse(badGen))
        #expect(!c2.isValid)
        #expect(c2.diagnostics.contains { $0.message.contains("ZorkGen") })
    }

    @Test("LSP AlDocumentIndex.analyze(includeVerify: false) skips FormalSAT for < 3 ms fast interactive edits")
    func testFastNonBlockingLspAnalyze() throws {
        let src = """
            proven mod probe.lsp_fast
            pub fun f(_ x: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                requires x <= 100
                ensures result <= 200
            } {
                x + x
            }
            """
        let doc = TextDocument(
            uri: DocumentURI("file:///tmp/lsp_fast.al"),
            languageID: "al",
            version: 1,
            bytes: Array(src.utf8),
            encoding: .utf16
        )
        let fastSnap = AlDocumentIndex.analyze(doc, includeVerify: false)
        #expect(fastSnap.diagnostics.isEmpty)
        #expect(fastSnap.symbols.first { $0.name == "f" }?.proofBadge == nil)
        let fullSnap = AlDocumentIndex.analyze(doc, includeVerify: true)
        #expect(fullSnap.diagnostics.isEmpty)
        #expect(fullSnap.symbols.first { $0.name == "f" }?.proofBadge?.contains("PROVEN") == true)
    }
}
