internal import AemiJSON
internal import Foundation

/// Supported report formats for `al mutate run` / `al mutate analyze`.
public enum AlMutationReportFormat: String, CaseIterable, Sendable {
    case text
    case json
    case agent
    case githubSummary = "github-summary"
    case html
    case sarif
}

/// Multi-format renderer for `AlMutationRunReport` (`text`, `json`, `agent`, `github-summary`, standalone `html`, `sarif`).
public enum AlMutationReporter {
    public static func render(_ report: AlMutationRunReport, format: AlMutationReportFormat) -> String {
        switch format {
            case .text: return renderText(report)
            case .json: return renderJSON(report)
            case .agent: return renderAgent(report)
            case .githubSummary: return renderGitHubSummary(report)
            case .html: return renderHTML(report)
            case .sarif: return renderSARIF(report)
        }
    }

    private static func renderText(_ report: AlMutationRunReport) -> String {
        let kb = Double(report.peakTempDiskBytes) / 1024.0
        var lines: [String] = [
            String(
                format:
                    "al mutate (%@): %.1f%% score (%d/%d killed | proof=%.1f%% | both=%d proof=%d check=%d test=%d timeout=%d | equiv=%d acc=%d surv=%d uncov=%d | subsumed=%d cache=%d | peak=%.1f KB | %llu ms)",
                report.oracle.rawValue,
                report.mutationScorePercent,
                report.killedMutants,
                report.countedMutants,
                report.proofScorePercent,
                report.count(of: .killedByBoth),
                report.count(of: .killedByProof),
                report.count(of: .killedByCheck),
                report.count(of: .killedByTest),
                report.count(of: .killedByTimeout),
                report.equivalentMutants,
                report.acceptedMutants,
                report.survivedMutants,
                report.uncoveredMutants,
                report.subsumedCount,
                report.cacheHits,
                kb,
                report.elapsedMillis
            )
        ]
        if let truncated = report.truncatedCount, truncated > 0 {
            lines.append(
                "note: \(truncated) mutant(s) were not planned because functions exceeded --max-per-function"
            )
        }
        for o in report.outcomes where o.verdict == .survived || o.verdict == .uncovered {
            lines.append(
                "  \(o.verdict.rawValue.uppercased()) [\(o.id)] \(o.filePath):\(o.line):\(o.column) \(o.functionName) (\(o.rule.rawValue)): \(o.description)"
            )
        }
        for o in report.outcomes where o.specWeakness {
            lines.append(
                "  SPEC-GAP [\(o.id)] \(o.filePath):\(o.line) \(o.functionName) (\(o.rule.rawValue)): survived FormalSAT, caught by test"
            )
        }
        for stale in report.staleAcceptances {
            lines.append("  STALE-ACCEPT [\(stale)] acceptance entry no longer matches any site")
        }
        for file in report.unanalyzed ?? [] {
            lines.append("  NOT-ANALYZED \(file.path): \(file.reason)")
        }
        return lines.joined(separator: "\n")
    }

    private static func renderJSON(_ report: AlMutationRunReport) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(report) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Minimal, self-contained survivor cards ready for coding agents (`--format agent`).
    private static func renderAgent(_ report: AlMutationRunReport) -> String {
        let actionable = report.outcomes.filter {
            $0.verdict == .survived || $0.verdict == .uncovered || $0.specWeakness
        }
        let unanalyzed = report.unanalyzed ?? []
        if !unanalyzed.isEmpty {
            let list = unanalyzed.map { "- `\($0.path)`: \($0.reason)" }.joined(separator: "\n")
            return "FAIL: \(unanalyzed.count) file(s) could not be analyzed; fix them first.\n\(list)"
        }
        if actionable.isEmpty {
            return String(
                format: "PASS: %.1f%% mutation score (%d/%d killed, 0 survivors, 0 spec gaps).",
                report.mutationScorePercent,
                report.killedMutants,
                report.countedMutants
            )
        }
        var lines: [String] = [
            String(
                format: "# al mutate agent report — %.1f%% (%d/%d killed, %d actionable)",
                report.mutationScorePercent,
                report.killedMutants,
                report.countedMutants,
                actionable.count
            )
        ]
        for o in actionable {
            let tag = o.specWeakness ? "SPEC_WEAKNESS" : o.verdict.rawValue.uppercased()
            let hint =
                o.specWeakness
                ? "Tighten `ensures` contract on `\(o.functionName)` so FormalSAT rejects `\(o.original) -> \(o.replacement)`."
                : "Add a `test` assertion or `ensures` clause on `\(o.functionName)` distinguishing `\(o.original)` from `\(o.replacement)`."
            lines.append("- **[\(tag)]** `\(o.id)` `\(o.filePath):\(o.line):\(o.column)` in `\(o.functionName)`")
            lines.append(
                "  - Rule: `\(o.rule.rawValue)` (`\(o.domain.rawValue)`/\(o.tier.rawValue)) — `\(o.description)`"
            )
            lines.append("  - Action: \(hint)")
        }
        return lines.joined(separator: "\n")
    }

    private static func renderGitHubSummary(_ report: AlMutationRunReport) -> String {
        var out = """
            ## `al mutate` Dual-Oracle Summary

            | Metric | Value |
            | --- | ---: |
            | Mutation Score | **\(String(format: "%.1f%%", report.mutationScorePercent))** (`\(report.killedMutants)/\(report.countedMutants)`) |
            | Formal Proof Score | **\(String(format: "%.1f%%", report.proofScorePercent))** |
            | Killed (Both / Proof / Check / Test / Timeout) | `\(report.count(of: .killedByBoth))` / `\(report.count(of: .killedByProof))` / `\(report.count(of: .killedByCheck))` / `\(report.count(of: .killedByTest))` / `\(report.count(of: .killedByTimeout))` |
            | Proven Equivalent (FormalSAT) | `\(report.equivalentMutants)` |
            | Survived / Uncovered / Spec Gaps | `\(report.survivedMutants)` / `\(report.uncoveredMutants)` / `\(report.specWeaknessCount)` |
            | Peak Temp Disk / Elapsed | `\(String(format: "%.1f KB", Double(report.peakTempDiskBytes) / 1024.0))` / `\(report.elapsedMillis) ms` |

            """
        let gaps = report.outcomes.filter { $0.verdict == .survived || $0.verdict == .uncovered }
        if !gaps.isEmpty {
            out +=
                "\n### Surviving & Uncovered Mutants\n\n| ID | Location | Function | Rule | Verdict | Change |\n| --- | --- | --- | --- | --- | --- |\n"
            for o in gaps {
                out +=
                    "| `\(o.id)` | `\(o.filePath):\(o.line)` | `\(o.functionName)` | `\(o.rule.rawValue)` | `\(o.verdict.rawValue)` | `\(o.description)` |\n"
            }
        }
        return out
    }

    /// Standalone offline single-file HTML report (zero external CDN/JS dependencies).
    private static func renderHTML(_ report: AlMutationRunReport) -> String {
        var rows = ""
        for o in report.outcomes {
            let cls = o.verdict.isKilled ? "killed" : (o.verdict == .survived ? "survived" : "neutral")
            rows +=
                "<tr class=\"\(cls)\"><td><code>\(esc(o.id))</code></td><td>\(esc(o.filePath)):\(o.line)</td><td><code>\(esc(o.functionName))</code></td><td>\(esc(o.rule.rawValue))</td><td>\(esc(o.verdict.rawValue))</td><td>\(esc(o.description))</td></tr>\n"
        }
        return """
            <!doctype html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <title>al mutate report</title>
            <style>
            body{font-family:system-ui,-apple-system,sans-serif;margin:2rem;background:#0b0e14;color:#e6edf3}
            table{border-collapse:collapse;width:100%;margin-top:1rem;font-size:13px}
            th,td{border:1px solid #30363d;padding:6px 10px;text-align:left}
            th{background:#161b22}
            tr.killed td:nth-child(5){color:#3fb950;font-weight:600}
            tr.survived td:nth-child(5){color:#f85149;font-weight:700}
            tr.neutral td:nth-child(5){color:#d29922}
            .kpi{display:flex;gap:1.5rem;flex-wrap:wrap;margin:1rem 0}
            .card{background:#161b22;border:1px solid #30363d;border-radius:8px;padding:12px 16px}
            </style>
            </head>
            <body>
            <h1>al mutate Dual-Oracle Report</h1>
            <div class="kpi">
              <div class="card"><strong>Score:</strong> \(String(format: "%.1f%%", report.mutationScorePercent)) (\(report.killedMutants)/\(report.countedMutants))</div>
              <div class="card"><strong>Proof Score:</strong> \(String(format: "%.1f%%", report.proofScorePercent))</div>
              <div class="card"><strong>Equivalent:</strong> \(report.equivalentMutants)</div>
              <div class="card"><strong>Survived:</strong> \(report.survivedMutants)</div>
              <div class="card"><strong>Peak Disk:</strong> \(String(format: "%.1f KB", Double(report.peakTempDiskBytes) / 1024.0))</div>
            </div>
            <table>
            <thead><tr><th>ID</th><th>Location</th><th>Function</th><th>Rule</th><th>Verdict</th><th>Mutation</th></tr></thead>
            <tbody>
            \(rows)</tbody>
            </table>
            </body>
            </html>
            """
    }

    private struct SarifRegion: Encodable {
        let startLine: Int
        let startColumn: Int
    }
    private struct SarifArtifactLocation: Encodable { let uri: String }
    private struct SarifPhysicalLocation: Encodable {
        let artifactLocation: SarifArtifactLocation
        let region: SarifRegion
    }
    private struct SarifLocation: Encodable { let physicalLocation: SarifPhysicalLocation }
    private struct SarifMessage: Encodable { let text: String }
    private struct SarifResult: Encodable {
        let ruleId: String
        let level: String
        let message: SarifMessage
        let locations: [SarifLocation]
    }
    private struct SarifDriver: Encodable { let name: String }
    private struct SarifTool: Encodable { let driver: SarifDriver }
    private struct SarifRun: Encodable {
        let tool: SarifTool
        let results: [SarifResult]
    }
    private struct SarifReport: Encodable {
        let version: String
        let schema: String
        let runs: [SarifRun]
        enum CodingKeys: String, CodingKey {
            case version
            case schema = "$schema"
            case runs
        }
    }

    private static func renderSARIF(_ report: AlMutationRunReport) -> String {
        let gaps = report.outcomes.filter { $0.verdict == .survived || $0.verdict == .uncovered }
        let notAnalyzed: [SarifResult] = (report.unanalyzed ?? [])
            .map { file in
                SarifResult(
                    ruleId: "not-analyzed",
                    level: "error",
                    message: SarifMessage(text: "file was not mutation-tested: \(file.reason)"),
                    locations: [
                        SarifLocation(
                            physicalLocation: SarifPhysicalLocation(
                                artifactLocation: SarifArtifactLocation(uri: file.path),
                                region: SarifRegion(startLine: 1, startColumn: 1)
                            )
                        )
                    ]
                )
            }
        let results: [SarifResult] =
            notAnalyzed
            + gaps.map { o in
                SarifResult(
                    ruleId: o.rule.rawValue,
                    level: o.verdict == .survived ? "error" : "warning",
                    message: SarifMessage(
                        text: "\(o.verdict.rawValue) mutant [\(o.id)] in \(o.functionName): \(o.description)"
                    ),
                    locations: [
                        SarifLocation(
                            physicalLocation: SarifPhysicalLocation(
                                artifactLocation: SarifArtifactLocation(uri: o.filePath),
                                region: SarifRegion(startLine: max(1, o.line), startColumn: max(1, o.column))
                            )
                        )
                    ]
                )
            }
        let sarif = SarifReport(
            version: "2.1.0",
            schema: "https://json.schemastore.org/sarif-2.1.0.json",
            runs: [SarifRun(tool: SarifTool(driver: SarifDriver(name: "al mutate")), results: results)]
        )
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(sarif) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func esc(_ s: String) -> String {
        s.replacing("&", with: "&amp;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }
}
