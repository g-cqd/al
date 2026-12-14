internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLex
internal import AlLint
internal import AlParse
internal import AlVerify
internal import CAlBootstrap
internal import Foundation
internal import Testing

@Suite("al Self-Hosting: Pure-al Bootstrap Seed, Linter, FormalSAT & LLVM/C11 Compiler")
struct SelfHostTests {
    private static let seedFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/checker/check.al",
        "bootstrap/lint/linter.al",
        "bootstrap/graph/scc.al",
        "bootstrap/analyze/cfg.al",
        "bootstrap/analyze/deadcode.al",
        "bootstrap/analyze/clones.al"
    ]

    private static let seedPublicSymbols = [
        "al_lex_tokenize",
        "al_lint_module_with_limits",
        "al_graph_kahn_sort",
        "al_cfg_dominators",
        "al_cfg_liveness",
        "al_cfg_held_exits",
        "al_dead_leveled_reach",
        "al_dead_group_roots",
        "al_clone_normalize_tokens",
        "al_clone_find_pairs"
    ]

    @Test(
        "Every active bootstrap seed .al file passes AlLinter (0 violations) AND FormalSAT self-verification"
    )
    func bootstrapSelfVerificationAndLinting() throws {
        var totalProvenObligations = 0
        for rel in Self.seedFiles {
            let fileURL = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: fileURL, encoding: .utf8)
            let rawMod = try Parser.parse(src)
            #expect(rawMod.policy >= .proven, "Active bootstrap seed \(rel) must be 'proven mod'")

            let violations = AlLinter.lint(source: src, module: rawMod)
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")

            let mod = ModuleLoader.resolve(rawMod, filePath: fileURL.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker diagnostics in \(rel): \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed on \(rel): \(report.receipts)")
            #expect(
                report.receipts.allSatisfy { $0.status == .proven },
                "Zero deferred functions allowed in proven bootstrap seed \(rel)"
            )
            totalProvenObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
        }
        #expect(totalProvenObligations >= 500)
    }

    @Test("Sources/CAlBootstrap/ seed matches CEmitter.emitBundle(bootstrap/*.al) byte-for-byte (zero drift)")
    func bootstrapSeedZeroDrift() throws {
        let modules = try Self.seedFiles.map { rel -> CheckedModule in
            let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
            return Checker.check(try Parser.parse(src))
        }
        let bundle = CEmitter.emitBundle(
            modules,
            headerName: "al_bootstrap_lexer.h",
            publicSymbols: Set(Self.seedPublicSymbols)
        )
        let onDiskHeader = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent(
                "Sources/CAlBootstrap/include/al_bootstrap_lexer.h"
            ),
            encoding: .utf8
        )
        let onDiskSource = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("Sources/CAlBootstrap/al_bootstrap_lexer.c"),
            encoding: .utf8
        )
        #expect(bundle.header == onDiskHeader, "al_bootstrap_lexer.h drifted; run `al selfhost regen-seed`")
        #expect(bundle.source == onDiskSource, "al_bootstrap_lexer.c drifted; run `al selfhost regen-seed`")
    }

    @Test("Pure-al al_pure_cli.al and all bootstrap LLVM/C11 compiler modules pass strict AlLinter (0 violations)")
    func pureAlCompilerPassesStrictLint() throws {
        let root = TestSupport.repoRoot.appendingPathComponent("bootstrap")
        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: root, includingPropertiesForKeys: nil))
        var checkedCount = 0
        for case let url as URL in enumerator where url.pathExtension == "al" {
            let rel = url.path.replacingOccurrences(of: TestSupport.repoRoot.path + "/", with: "")
            if rel.hasPrefix("bootstrap/tests/") { continue }
            let src = try String(contentsOf: url, encoding: .utf8)
            let mod = try Parser.parse(src)
            let violations = AlLinter.lint(source: src, module: mod)
            #expect(violations.isEmpty, "AlLinter violations in \(rel): \(violations)")
            checkedCount += 1
        }
        #expect(checkedCount >= 40)
    }

    @Test("Pure-al CAlBootstrap lexer & Kahn topological sort match expected outputs")
    func bootstrapLexerAndKahnSort() {
        let src = "pub fun add(_ a: i32, _ b: i32) -> i32 { a + b }\n"
        let bytes = Array(src.utf8)
        var toks = [UInt64](repeating: 0, count: 64)
        var scratch = [UInt8](repeating: 0, count: 32)
        let count = bytes.withUnsafeBufferPointer { bPtr in
            toks.withUnsafeMutableBufferPointer { tPtr in
                scratch.withUnsafeMutableBufferPointer { sPtr in
                    al_lex_tokenize(
                        al_span_u8(ptr: UnsafeMutablePointer(mutating: bPtr.baseAddress), count: bPtr.count),
                        al_span_u64(ptr: tPtr.baseAddress, count: tPtr.count),
                        al_span_u8(ptr: sPtr.baseAddress, count: sPtr.count)
                    )
                }
            }
        }
        #expect(count > 10)

        let rowPtr: [UInt32] = [0, 1, 2, 2]
        let colIdx: [UInt32] = [1, 2]
        var indeg = [UInt32](repeating: 0, count: 3)
        var visited = [UInt8](repeating: 0, count: 3)
        var order = [UInt32](repeating: 0, count: 3)
        let sorted = rowPtr.withUnsafeBufferPointer { rPtr in
            colIdx.withUnsafeBufferPointer { cPtr in
                indeg.withUnsafeMutableBufferPointer { iPtr in
                    visited.withUnsafeMutableBufferPointer { vPtr in
                        order.withUnsafeMutableBufferPointer { oPtr in
                            al_graph_kahn_sort(
                                3,
                                al_span_u32(ptr: UnsafeMutablePointer(mutating: rPtr.baseAddress), count: rPtr.count),
                                al_span_u32(ptr: UnsafeMutablePointer(mutating: cPtr.baseAddress), count: cPtr.count),
                                al_span_u32(ptr: iPtr.baseAddress, count: iPtr.count),
                                al_span_u8(ptr: vPtr.baseAddress, count: vPtr.count),
                                al_span_u32(ptr: oPtr.baseAddress, count: oPtr.count)
                            )
                        }
                    }
                }
            }
        }
        #expect(sorted == 3)
        #expect(order == [0, 1, 2])
    }
}
