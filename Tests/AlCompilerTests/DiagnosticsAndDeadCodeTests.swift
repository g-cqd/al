import AlCheck
import AlDiagnostics
import AlParse
import Foundation
import Testing

@Suite("AlDiagnostics findings and al deadcode")
struct DiagnosticsAndDeadCodeTests {
    private func deadCode(_ src: String, file: String = "probe.al") throws -> [Finding] {
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        return DeadCode.analyze(checked, file: file)
    }

    private static let probe = """
        safe mod probe.dead

        struct Meters {
            let v: u32
            pub fun scaled(self, by k: u32) -> u32 { self.v *% k }
        }
        struct Seconds {
            let v: u32
            pub fun scaled(self, by k: u32) -> u32 { self.v +% k }
        }
        enum Mode {
            case fast
            case slow
            case legacy
        }

        fun helper_a() -> u32 { helper_b() +% 1 }
        fun helper_b() -> u32 { 2 }
        fun only_for_tests(_ x: u32) -> u32 { x +% 40 }
        fun twice(_ x: u32) -> u32 { x *% 2 }
        fun apply(_ f: (u32) -> u32, _ x: u32) -> u32 { f(x) }
        fun area(w: u32) -> u32 { w }
        fun area(w: u32, h: u32) -> u32 { w *% h }

        pub fun entry(_ m: Meters, _ mode: Mode) -> u32 {
            let k: u32 = switch mode {
                case .fast { 2 }
                case .slow { 1 }
                default { 0 }
            }
            m.scaled(by: k) +% apply(twice, 3) +% area(w: 2, h: 3)
        }

        suite "Probe" {
            test "uses a helper" { only_for_tests(2) == 42 }
        }
        """

    @Test("Reports dead groups, test-only code, unused types, cases and overloads at their own lines")
    func deadCodeFindings() throws {
        let findings = try deadCode(Self.probe)
        let summary = findings.map { "\($0.ruleID) \($0.symbol ?? "") @\($0.line ?? 0)" }.sorted()
        #expect(
            summary == [
                "referenced-only-by-tests only_for_tests @19",
                "unused-enum-case Mode.legacy @11",
                "unused-function area @22",
                "unused-function helper_a @17",
                "unused-type Seconds @7"
            ],
            "got \(summary)"
        )
        #expect(findings.first { $0.symbol == "helper_a" }?.message.contains("helper_b") == true)
    }

    @Test("Same-named methods, function values and matched cases are not reported")
    func noFalsePositives() throws {
        let symbols = Set(try deadCode(Self.probe).compactMap(\.symbol))
        for live in ["Meters", "Meters.scaled", "twice", "apply", "entry", "Mode.fast", "Mode.slow", "helper_b"] {
            #expect(!symbols.contains(live), "\(live) must not be reported")
        }
    }

    @Test("Fingerprints ignore line moves; baselines, acceptances and inline directives suppress")
    func suppressionAndFingerprints() throws {
        let a = Finding(ruleID: "r", severity: .warning, message: "m", file: "f.al", line: 3, symbol: "s")
        let moved = Finding(ruleID: "r", severity: .warning, message: "m", file: "f.al", line: 40, symbol: "s")
        #expect(a.fingerprint == moved.fingerprint)

        let other = Finding(ruleID: "r", severity: .warning, message: "other", file: "f.al", line: 5, symbol: "t")
        var filter = FindingFilter(baseline: FindingBaseline(findings: [a]))
        filter.acceptances = FindingAcceptances(entries: [.init(finding: other, reason: "reviewed")])
        let set = filter.apply([moved, other], tool: "t")
        #expect(set.reported.isEmpty && set.suppressed.count == 2)
        #expect(set.passes())

        let stale = Finding(ruleID: "r", severity: .warning, message: "gone", file: "f.al")
        let staleFilter = FindingFilter(acceptances: FindingAcceptances(entries: [.init(finding: stale, reason: "x")]))
        #expect(staleFilter.staleAcceptances(for: [a]).count == 1)

        #expect(
            FindingFilter.parseDirective("// @al:accept unused-function -- kept for FFI", rule: "unused-function")
                == "kept for FFI"
        )
        #expect(FindingFilter.parseDirective("// @al:accept unused-function", rule: "unused-function") == nil)
        #expect(FindingFilter.parseDirective("// @al:accept other-rule -- x", rule: "unused-function") == nil)
        #expect(ChangedLines.parseUnifiedDiff("@@ -1,0 +5,2 @@\n+a\n+b\n@@ -9 +12 @@\n") == [5, 6, 12])
    }

    @Test("SARIF output carries rule ids, positions, fingerprints and suppressions")
    func sarifRendering() throws {
        let f = Finding(ruleID: "unused-type", severity: .warning, message: "x", file: "a.al", line: 7, column: 1)
        let set = FindingSet(
            tool: "deadcode",
            reported: [f],
            suppressed: [SuppressedFinding(finding: f, reason: "in baseline")]
        )
        let sarif = FindingRenderer.render(set, format: .sarif)
        #expect(sarif.contains("\"version\" : \"2.1.0\"") || sarif.contains("\"version\":\"2.1.0\""))
        #expect(sarif.contains("unused-type") && sarif.contains("alFingerprint/v1") && sarif.contains("in baseline"))
        #expect(sarif.contains("\"startLine\" : 7") || sarif.contains("\"startLine\":7"))
    }

    @Test("Checker diagnostics become findings with rule ids and positions")
    func checkerFindings() throws {
        let src = "safe mod t\n\npub fun leaky() -> u8 {\n    var h: Span<u8> = Span<u8>.allocate(count: 4)\n    0\n}\n"
        let checked = Checker.check(try Parser.parse(src))
        let findings = checked.findings(file: "t.al")
        #expect(findings.contains { $0.ruleID == "heap-ownership" && $0.line == 3 && $0.severity == .error })
    }
}
