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
        for dir in ["stdlib", "bootstrap"] {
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
}
