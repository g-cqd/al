import AlCheck
import AlEmitLLVM
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Functions the verifier does not prove keep their runtime checks")
struct RuntimeCheckedEntryPointsTests {
    private let src = """
        mod probe.entry_points
        pub fun readAt(_ b: Span<u8>, _ i: usize) -> u8 { b[i] }
        pub fun mixer(out: inout Span<u8>, _ i: usize)
        spec { effects unsafe } {
            out[i] = 1
        }
        fun main() -> i32
        spec { effects io<Console> } {
            let b: Span<u8> = [1, 2, 3]
            let i: usize = 4096
            b[i] as i32
        }
        """

    @Test("main with an io effect and effects-unsafe functions are reported runtime-checked, not proven")
    func reportedRuntimeChecked() throws {
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        let statuses = Dictionary(uniqueKeysWithValues: report.receipts.map { ($0.functionName, $0.status) })
        #expect(statuses["main"] == .deferred(reason: "io-entrypoint"), "got \(statuses)")
        #expect(statuses["mixer"] == .deferred(reason: "unsafe-runtime-checked"), "got \(statuses)")
        #expect(statuses["readAt"] == .deferred(reason: "safe-runtime-bounds"), "got \(statuses)")
        let categories = report.receipts.map { CoverageAnalyzer.classify($0) }
        #expect(categories.allSatisfy { $0 == .safeRuntimeBounds }, "got \(categories)")
    }

    @Test("Their span accesses are emitted with bounds checks")
    func emittedWithChecks() throws {
        let ir = LLVMEmitter.emit(Checker.check(try Parser.parse(src)))
        for name in ["mixer", "main"] {
            guard let start = ir.range(of: "@\(name)(") else {
                Issue.record("no definition of \(name)")
                continue
            }
            let body = ir[start.lowerBound...].prefix { $0 != "}" }
            #expect(body.contains("llvm.trap"), "no bounds trap in \(name)")
        }
    }

    @Test("In a proven module, main is verified like any other function")
    func provenMainIsVerified() throws {
        let proven = src.replacingOccurrences(of: "mod probe.entry_points", with: "proven mod probe.entry_points")
            .replacingOccurrences(of: "spec { effects unsafe } {", with: "{")
        let report = Verifier.verify(Checker.check(try Parser.parse(proven)))
        let mainStatus = report.receipts.first { $0.functionName == "main" }?.status
        #expect(
            mainStatus == .counterexampleFound(obligation: "span_index_in_bounds"),
            "got \(String(describing: mainStatus))"
        )
    }

    @Test("A proven main taking a capability and passing literals to span parameters is verified")
    func provenMainWithCapabilityAndLiterals() throws {
        let src = """
            proven mod probe.capability_main
            pub fun firstLen(_ buf: Span<u8>) -> usize
            spec { ensures result <= buf.count } {
                buf.count
            }
            pub fun main(io: ConsoleCap) -> i32
            spec { effects io<ConsoleCap> } {
                let n: usize = firstLen("hello")
                io.printInt(n)
                let m: usize = firstLen([1, 2, 3])
                io.printInt(m)
                0
            }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        #expect(report.allProven, "got \(report.receipts.map { "\($0.functionName) \($0.status)" })")
        #expect(report.receipts.first { $0.functionName == "main" }?.smtHash != "io-entrypoint")
    }

    @Test("After a loop with a constant limit, the loop condition is not assumed false (the cap may end it)")
    func constantLimitDoesNotImplyExit() throws {
        let src = """
            mod probe.capped
            pub fun spin(_ x: u64) -> u64
            spec { ensures result == 0 } {
                var k: u64 = x
                for k > 0 limit 5 {
                    k = k | 1
                }
                k
            }
            pub fun drain(_ x: u64) -> u64
            spec { ensures result == 0 } {
                var k: u64 = x
                for k > 0 limit k {
                    k = k - 1
                }
                k
            }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        let statuses = Dictionary(uniqueKeysWithValues: report.receipts.map { ($0.functionName, $0.status) })
        #expect(statuses["spin"] == .counterexampleFound(obligation: "ensures[0]"), "got \(statuses)")
        #expect(statuses["drain"] == .proven, "got \(statuses)")
    }

    @Test("In a draft module, functions with a spec are not verified, so they keep their overflow and bounds checks")
    func draftModulesKeepChecks() throws {
        let src = """
            draft mod probe.draft_checks
            pub fun add(_ a: u8, _ b: u8) -> u8
            spec { ensures true } {
                a + b
            }
            pub fun at(_ s: Span<u8>, _ i: usize) -> u8
            spec { ensures true } {
                s[i]
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let ir = LLVMEmitter.emit(checked)
        for name in ["add", "at"] {
            guard let start = ir.range(of: "@\(name)(") else {
                Issue.record("no definition of \(name)")
                continue
            }
            let rest = ir[start.lowerBound...]
            let body = rest.range(of: "\n}\n").map { rest[..<$0.lowerBound] } ?? rest
            #expect(body.contains("llvm.trap"), "no runtime check in \(name)")
        }
        let statuses = Verifier.verify(checked).receipts.map(\.status)
        #expect(statuses.allSatisfy { $0 == .deferred(reason: "draft-skipped") }, "got \(statuses)")
    }
}
