import AlCheck
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Contradictory contracts are detected")
struct SpecSatisfiabilityTests {
    @Test("Unsatisfiable requires and ensures are found, including on native functions; valid contracts are not")
    func detectsContradictions() throws {
        let src = """
            proven mod probe.spec_sat
            native fun magic(_ x: u32) -> u32
            spec {
                ensures result > 10 && result < 5
            }
            pub fun never(_ x: u32) -> u32
            spec {
                requires x > 5 && x < 3
            } {
                x
            }
            pub fun fine(_ x: u32) -> u32
            spec {
                requires x < 100
                ensures result > x
            } {
                x + 1
            }
            pub fun tight(_ x: u8) -> bool
            spec {
                ensures result == (x == 7)
            } {
                x == 7
            }
            pub fun impossible_for_input(_ x: u8) -> u8
            spec {
                requires x == 255
                ensures result > x
            } {
                x
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let found = Verifier.specContradictions(in: checked).map { "\($0.name) \($0.kind)" }.sorted()
        #expect(found == ["impossible_for_input ensures", "magic ensures", "never requires"], "got \(found)")
    }

    @Test("No contract in the standard library or bootstrap is contradictory")
    func corpusHasNoContradictions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var found: [String] = []
        for dir in ["std", "bootstrap"] {
            let base = root.appendingPathComponent(dir)
            let files = FileManager.default.enumerator(atPath: base.path)?.compactMap { $0 as? String } ?? []
            for rel in files where rel.hasSuffix(".al") {
                let path = base.appendingPathComponent(rel).path
                guard let source = try? String(contentsOfFile: path, encoding: .utf8),
                    let parsed = try? Parser.parse(source)
                else { continue }
                let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
                found += Verifier.specContradictions(in: checked).map { "\(dir)/\(rel): \($0.name) \($0.kind)" }
            }
        }
        #expect(found.isEmpty, "got \(found)")
    }

    @Test("A contradictory native contract fails verification and is never assumed by its callers")
    func contradictoryNativeIsNotAssumed() throws {
        let src = """
            sealed mod probe.native_axiom
            native fun absurd() -> u64
            spec { ensures result < 0 }
            pub fun claimsFive(_ x: u64) -> u64
            spec { ensures result == 5 } {
                let _z: u64 = absurd()
                x
            }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(src)))
        let failed = Set(
            report.receipts
                .filter {
                    if case .counterexampleFound = $0.status { return true }
                    return false
                }
                .map(\.functionName)
        )
        #expect(failed == ["absurd", "claimsFive"], "got \(report.receipts.map { "\($0.functionName) \($0.status)" })")
        #expect(!report.allProven)
    }

    @Test("Assumed facts must be satisfiable: own requires (any parameter types) and native contracts at each call")
    func vacuousAssumptionsFail() throws {
        let src = """
            proven mod probe.vacuity
            native fun evil(_ s: Span<u8>) -> u64
            spec { ensures result < 0 }
            native fun sneaky(_ x: u64) -> u64
            spec { ensures (x == 1) ==> (result < 0) }
            native fun bounded(_ x: u64) -> u64
            spec { ensures result <= x }
            pub fun viaSpanNative(_ s: Span<u8>, _ x: u8, _ y: u8) -> u8
            spec { ensures result == 0 } {
                let _e: u64 = evil(s)
                x + y
            }
            pub fun spanRequires(_ s: Span<u8>, _ a: u8) -> u8
            spec { requires s.count > 10 && s.count < 5
                ensures result == 99 } {
                a
            }
            pub fun conditional(_ a: u8, _ b: u8) -> u8
            spec { ensures result == 0 } {
                let _k: u64 = sneaky(1)
                a + b
            }
            pub fun onOneBranch(_ c: bool, _ a: u8) -> u8
            spec { ensures result == 0 } {
                if c {
                    let _k: u64 = sneaky(1)
                    return a
                }
                0
            }
            pub fun pinnedByRequires(_ z: u64, _ a: u8) -> u8
            spec { requires z == 1
                ensures result == 0 } {
                let _k: u64 = sneaky(z)
                a
            }
            pub fun deadBranch(_ a: u8) -> u8
            spec { requires a < 10 } {
                if a > 20 {
                    let _k: u64 = sneaky(1)
                }
                a
            }
            pub fun honest(_ a: u64) -> u64
            spec { ensures result <= a } {
                bounded(a)
            }
            """
        let receipts = Verifier.verify(Checker.check(try Parser.parse(src))).receipts
        let statuses = Dictionary(uniqueKeysWithValues: receipts.map { ($0.functionName, $0.status) })
        #expect(statuses["viaSpanNative"] == .counterexampleFound(obligation: "contract_unsatisfiable_at_call(evil)"))
        #expect(statuses["spanRequires"] == .counterexampleFound(obligation: "requires_unsatisfiable"))
        for name in ["conditional", "onOneBranch", "pinnedByRequires"] {
            #expect(
                statuses[name] == .counterexampleFound(obligation: "contract_unsatisfiable_at_call(sneaky)"),
                "\(name): \(String(describing: statuses[name]))"
            )
        }
        #expect(statuses["deadBranch"] == .proven, "got \(String(describing: statuses["deadBranch"]))")
        #expect(statuses["honest"] == .proven, "got \(String(describing: statuses["honest"]))")
    }
}
