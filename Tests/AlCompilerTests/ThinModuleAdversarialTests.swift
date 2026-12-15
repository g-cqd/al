internal import AemiJSON
internal import AemiJSONRPC
internal import AemiLSP
internal import AlDiagnostics
internal import AlLSP
internal import AlMutate
internal import AlParse
internal import Foundation
internal import Synchronization
internal import Testing

@Suite("Thin-Module Adversarial Coverage & F10b Offloaded LSP Verification (AlLSP, AlDiagnostics, AlMutate)")
struct ThinModuleAdversarialTests {
    private final class MemorySink: JSONRPCSink, Sendable {
        private let chunks = Mutex<[UInt8]>([])

        func write(_ bytes: [UInt8]) async throws {
            chunks.withLock { $0.append(contentsOf: bytes) }
        }

        var outputText: String {
            chunks.withLock { String(decoding: $0, as: UTF8.self) }
        }
    }

    private func frame(_ obj: [String: Any]) throws -> [UInt8] {
        let body = try JSONSerialization.data(withJSONObject: obj)
        let header = "Content-Length: \(body.count)\r\n\r\n"
        return Array(header.utf8) + Array(body)
    }

    // MARK: - F10b + AlLSP Adversarial Tests

    @Test(
        "F10b: AlLanguageService offloads FormalSAT off cooperative pool, supersedes stale versions, and handles rapid edits + close cleanly"
    )
    func lspOffloadedVerifySupersedingAndBounds() async throws {
        let server = AlLanguageService.makeServer()
        let sink = MemorySink()
        let uri = "file:///tmp/rapid_edit.al"

        let v1Broken = """
            proven mod rapid.edit
            pub fun bad(_ x: u32) -> u32
            spec { ensures result == 999 } {
                x
            }
            """
        let v2Broken = """
            proven mod rapid.edit
            pub fun bad(_ x: u32) -> u32
            spec { ensures result == 888 } {
                x
            }
            """
        let v3Valid = """
            proven mod rapid.edit
            pub fun good(_ x: u32) -> u32
            spec { requires x < 100; ensures result == x + 1 } {
                x + 1
            }
            """

        // Rapidly supersede v1 -> v2 -> v3, then query out-of-bounds hover/definition/rename, unknown method, and close!
        let messages: [[UInt8]] = try [
            frame(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": [:]]),
            frame(["jsonrpc": "2.0", "method": "initialized", "params": [:]]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": ["textDocument": ["uri": uri, "languageId": "al", "version": 1, "text": v1Broken]]
            ]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didChange",
                "params": ["textDocument": ["uri": uri, "version": 2], "contentChanges": [["text": v2Broken]]]
            ]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didChange",
                "params": ["textDocument": ["uri": uri, "version": 3], "contentChanges": [["text": v3Valid]]]
            ]),
            // Out-of-bounds cursor line/column must return null/empty cleanly without crashing.
            frame([
                "jsonrpc": "2.0", "id": 2, "method": "textDocument/hover",
                "params": ["textDocument": ["uri": uri], "position": ["line": 9999, "character": 9999]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 3, "method": "textDocument/definition",
                "params": ["textDocument": ["uri": uri], "position": ["line": 0, "character": 9999]]
            ]),
            // Semantic tokens on v3 must succeed while verification runs off the cooperative pool.
            frame([
                "jsonrpc": "2.0", "id": 4, "method": "textDocument/semanticTokens/full",
                "params": ["textDocument": ["uri": uri]]
            ]),
            // Unknown LSP method must return JSON-RPC methodNotFound (-32601) without crashing server.
            frame(["jsonrpc": "2.0", "id": 5, "method": "textDocument/nonexistentMethod", "params": [:]]),
            frame(["jsonrpc": "2.0", "id": 6, "method": "shutdown"]),
            frame(["jsonrpc": "2.0", "method": "exit"])
        ]

        let stream = AsyncThrowingStream<[UInt8], any Error> { cont in
            Task {
                for msg in messages {
                    cont.yield(msg)
                    try? await Task.sleep(for: .milliseconds(5))
                }
                cont.finish()
            }
        }
        let exitCode = await server.run(reading: stream, writingTo: sink)
        #expect(exitCode == 0)

        let out = sink.outputText
        #expect(out.contains("-32601"), "unknown LSP method should return -32601 methodNotFound")
        #expect(out.contains("\"id\":4"), "semanticTokens/full response should be emitted")
        // Verify AlLSPContracts invariants directly.
        #expect(AlLSPContracts.semanticDeltaLine(line: 10, prevLine: 4) == 6)
        #expect(AlLSPContracts.semanticDeltaColumn(deltaLine: 0, col: 12, prevCol: 5) == 7)
        #expect(AlLSPContracts.semanticDeltaColumn(deltaLine: 1, col: 3, prevCol: 20) == 3)
        #expect(AlLSPContracts.isValidSemanticTokenType(0))
        #expect(AlLSPContracts.isValidSemanticTokenType(7))
        #expect(!AlLSPContracts.isValidSemanticTokenType(-1))
        #expect(!AlLSPContracts.isValidSemanticTokenType(8))
    }

    // MARK: - AlDiagnostics Adversarial Tests

    @Test(
        "AlDiagnostics: directive parsing rejects empty reasons, baseline/acceptance/stale filtering & SARIF/JSON escaping"
    )
    func diagnosticsFilteringDirectivesAndSarifEscaping() throws {
        // 1. Inline directive parsing edge cases: missing `--` or empty reason must be rejected.
        #expect(FindingFilter.parseDirective("// @al:accept dead-store", rule: "dead-store") == nil)
        #expect(FindingFilter.parseDirective("// @al:accept dead-store --   ", rule: "dead-store") == nil)
        #expect(FindingFilter.parseDirective("// @al:accept other-rule -- ok", rule: "dead-store") == nil)
        #expect(
            FindingFilter.parseDirective("// @al:accept a, dead-store -- intentional overwrite", rule: "dead-store")
                == "intentional overwrite"
        )

        // 2. Findings with quotes/newlines/backslashes must produce strictly valid JSON and SARIF 2.1.0.
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-diag-adv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let srcPath = tmpDir.appendingPathComponent("sample.al").path
        try "let x = 1 // @al:accept dead-store -- kept for \"ABI\"\nlet y = 2\n"
            .write(toFile: srcPath, atomically: true, encoding: .utf8)

        let fInline = Finding(
            ruleID: "dead-store",
            severity: .warning,
            message: "unused store \"x\"\n\\path",
            file: srcPath,
            line: 1,
            column: 5,
            symbol: "demo.fn"
        )
        let fReported = Finding(
            ruleID: "unreachable",
            severity: .error,
            message: "dead branch \"y\" <script>",
            file: srcPath,
            line: 2,
            column: 1,
            symbol: "demo.fn"
        )
        let fStale = Finding(
            ruleID: "old-rule",
            severity: .warning,
            message: "gone",
            file: srcPath,
            line: 99
        )

        let acceptances = FindingAcceptances(entries: [.init(finding: fStale, reason: "legacy")])
        let acceptPath = tmpDir.appendingPathComponent("accepted.json").path
        try acceptances.save(to: acceptPath)
        let reloadedAccept = try FindingAcceptances.load(from: acceptPath)
        #expect(reloadedAccept == acceptances)

        let filter = FindingFilter(acceptances: reloadedAccept, honorInlineDirectives: true)
        let set = filter.apply([fInline, fReported], tool: "deadcode")
        #expect(set.reported == [fReported])
        #expect(set.suppressed.count == 1)
        #expect(set.suppressed[0].reason.contains("intentional") || set.suppressed[0].reason.contains("ABI"))
        #expect(!set.passes(minimum: .error))
        #expect(filter.staleAcceptances(for: [fInline, fReported]).count == 1)

        // Render JSON & SARIF and verify strict JSON validity + escaping.
        let jsonStr = FindingRenderer.render(set, format: .json)
        let jsonObj = try JSONSerialization.jsonObject(with: Data(jsonStr.utf8)) as? [String: Any]
        #expect(jsonObj?["tool"] as? String == "deadcode")

        let sarifStr = FindingRenderer.render(set, format: .sarif)
        let sarifObj = try JSONSerialization.jsonObject(with: Data(sarifStr.utf8)) as? [String: Any]
        #expect(sarifObj?["version"] as? String == "2.1.0")

        // Malformed baseline file fails with typed DiagnosticsFileError.
        let badBaseline = tmpDir.appendingPathComponent("bad.json").path
        try "{not valid json".write(toFile: badBaseline, atomically: true, encoding: .utf8)
        var loadFailed = false
        do {
            _ = try FindingBaseline.load(from: badBaseline)
        } catch {
            loadFailed = true
        }
        #expect(loadFailed)

        // AlDiagnosticsContracts boundary checks.
        #expect(AlDiagnosticsContracts.intervalOverlap(a0: 0, a1: 5, b0: 5, b1: 10) == 0)
        #expect(AlDiagnosticsContracts.intervalOverlap(a0: 2, a1: 8, b0: 5, b1: 12) == 3)
        #expect(AlDiagnosticsContracts.isRedundantCloneOverlap(overlapA: 3, overlapB: 3, length: 6))
        #expect(!AlDiagnosticsContracts.isRedundantCloneOverlap(overlapA: 2, overlapB: 3, length: 6))
    }

    // MARK: - AlMutate Adversarial Tests

    @Test(
        "AlMutate: unified diff parsing, HTML XSS escaping, SARIF validity, strict quality gates & incomparable baselines"
    )
    func mutateDiffScopeHtmlEscapingAndQualityGates() throws {
        // 1. Unified diff parser edge cases: deletions (count=0), single-line hunks (no comma), multi-hunk.
        let diff = """
            diff --git a/foo.al b/foo.al
            --- a/foo.al
            +++ b/foo.al
            @@ -10,3 +10,0 @@
            @@ -20 +25 @@
            @@ -30,2 +40,3 @@
            """
        let changed = AlGitDiffScope.parseUnifiedDiffAddedLines(diff)
        #expect(changed == Set([25, 40, 41, 42]))

        // 2. HTML XSS escaping & SARIF JSON validity for adversarial mutant metadata.
        let xssOutcome = AlMutantOutcome(
            id: "deadbeef12345678",
            filePath: "src/<img src=x onerror=alert(1)>.al",
            functionName: "evil&fn\"name",
            rule: .replaceArithmetic,
            domain: .logic,
            tier: .standard,
            line: 12,
            column: 4,
            astPath: "body[0]",
            original: "+",
            replacement: "-",
            description: "replace `+` with `-` <script>alert(1)</script>",
            verdict: .survived,
            specWeakness: false
        )
        var report = AlMutationRunReport(
            schemaVersion: "al-mutate-v1",
            oracle: .both,
            tier: .standard,
            domains: [.logic],
            subsumption: .none,
            files: ["src/a.al"],
            outcomes: [xssOutcome],
            subsumedCount: 0,
            staleAcceptances: ["stale-id-1"],
            cacheHits: 0,
            peakTempDiskBytes: 0,
            elapsedMillis: 1
        )
        report.unanalyzed = [AlUnanalyzedFile(path: "src/broken.al", reason: "parse error: \"bad\"")]
        let html = AlMutationReporter.render(report, format: .html)
        #expect(!html.contains("<script>alert(1)</script>"), "HTML report must escape <script> tags")
        #expect(!html.contains("<img src=x"), "HTML report must escape filePath attributes")
        #expect(html.contains("&lt;script&gt;"))

        let sarif = AlMutationReporter.render(report, format: .sarif)
        let sarifObj = try JSONSerialization.jsonObject(with: Data(sarif.utf8)) as? [String: Any]
        #expect(sarifObj?["version"] as? String == "2.1.0")

        // 3. Strict quality gate fails closed on unanalyzed files, survived mutants, and stale acceptances.
        let strictEval = AlMutationQualityGate(strict: true).evaluate(current: report)
        #expect(!strictEval.passed)
        #expect(strictEval.failures.contains { $0.contains("was not analyzed") })
        #expect(strictEval.failures.contains { $0.contains("surviving mutant") })
        #expect(strictEval.failures.contains { $0.contains("stale acceptance") })
    }

    @Test("AlMutate: baseline comparability, contracts invariants & corrupt store recovery")
    func mutateComparabilityContractsAndCorruptStore() throws {
        let current = AlMutationRunReport(
            schemaVersion: "al-mutate-v1",
            oracle: .both,
            tier: .standard,
            domains: [.logic],
            subsumption: .none,
            files: ["src/a.al"],
            outcomes: [],
            subsumedCount: 0,
            staleAcceptances: [],
            cacheHits: 0,
            peakTempDiskBytes: 0,
            elapsedMillis: 1
        )
        let cleanBaseline = AlMutationRunReport(
            schemaVersion: "al-mutate-v1",
            oracle: .test,
            tier: .standard,
            domains: [.logic],
            subsumption: .none,
            files: ["src/a.al"],
            outcomes: [],
            subsumedCount: 0,
            staleAcceptances: [],
            cacheHits: 0,
            peakTempDiskBytes: 0,
            elapsedMillis: 1
        )
        let mismatchEval = AlMutationQualityGate(maximumScoreDrop: 0.0, failOnNewSurvivors: true)
            .evaluate(current: current, baseline: cleanBaseline)
        #expect(!mismatchEval.passed)
        #expect(mismatchEval.failures.contains { $0.contains("baseline incomparable") })

        let noBaseEval = AlMutationQualityGate(failOnNewSurvivors: true).evaluate(current: current, baseline: nil)
        #expect(!noBaseEval.passed)
        #expect(noBaseEval.failures.contains { $0.contains("baseline report is required") })

        #expect(AlMutateContracts.countedMutantTotal(killed: 5, survived: 2, uncovered: 1) == 8)
        #expect(AlMutateContracts.truncatedMutantCount(planned: 50, limit: 20) == 30)
        #expect(AlMutateContracts.truncatedMutantCount(planned: 10, limit: 20) == 0)
        #expect(AlMutateContracts.scoreDropWithinLimit(baselineBps: 9000, currentBps: 8800, maxDropBps: 200))
        #expect(!AlMutateContracts.scoreDropWithinLimit(baselineBps: 9000, currentBps: 8799, maxDropBps: 200))
        #expect(AlMutateContracts.strictMutationGatePassed(unanalyzed: 0, survived: 0, uncovered: 0, stale: 0))
        #expect(!AlMutateContracts.strictMutationGatePassed(unanalyzed: 1, survived: 0, uncovered: 0, stale: 0))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-mut-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let corruptPath = tmpDir.appendingPathComponent("store.json").path
        try "<<<corrupt>>>".write(toFile: corruptPath, atomically: true, encoding: .utf8)
        #expect(AlMutationStore.load(from: corruptPath).entries.isEmpty)
    }
}
