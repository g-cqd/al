internal import AemiDigest
internal import AemiJSON
internal import Foundation

/// Deterministic JSON, SARIF 2.1.0, and Markdown scorecard renderer for `HarnessReport`.
public enum HarnessRenderer {
    public static func renderJSON(_ report: HarnessReport) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(report) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    public static func renderMarkdown(_ report: HarnessReport) -> String {
        var lines: [String] = []
        let badge = report.allPassed ? "PASS" : "FAIL"
        lines.append("# `al-harness` Scorecard — \(report.manifestName) [\(badge)]")
        lines.append("")
        lines.append(
            "- **Profile:** `\(report.profile.rawValue)` · **Duration:** \(String(format: "%.1f", report.totalDurationMs)) ms"
        )
        lines.append(
            "- **Host:** `\(report.host.os)/\(report.host.arch)` · **Cores:** \(report.host.coreCount) · **loadavg(1m):** \(String(format: "%.2f", report.host.loadAvg1m)) · **UTC:** \(report.host.timestampUTC)"
        )
        lines.append("")
        lines.append("| Axis | Target | Check | Status | Duration (ms) | Summary |")
        lines.append("|---|---|---|---|---:|---|")
        for v in report.verdicts {
            let statusIcon = v.status == .pass ? "PASS" : (v.status == .fail ? "FAIL" : "SKIP")
            let safeSummary = v.summary.replacingOccurrences(of: "|", with: "\\|")
            lines.append(
                "| \(v.axis.rawValue) | `\(v.targetID)` | `\(v.checkName)` | **\(statusIcon)** | \(String(format: "%.1f", v.durationMs)) | \(safeSummary) |"
            )
        }

        let allMetrics = report.verdicts.flatMap { v in v.metrics.map { (v.axis, v.targetID, $0) } }
        if !allMetrics.isEmpty {
            lines.append("")
            lines.append("## Measured Metrics")
            lines.append("")
            lines.append("| Axis | Target | Metric | Value | Limit |")
            lines.append("|---|---|---|---:|---:|")
            for (axis, targetID, m) in allMetrics {
                let lim = m.limit.map { String(format: "%.4g %@", $0, m.unit) } ?? "—"
                lines.append(
                    "| \(axis.rawValue) | `\(targetID)` | `\(m.name)` | \(String(format: "%.4g %@", m.value, m.unit)) | \(lim) |"
                )
            }
        }

        if !report.baselineDeltas.isEmpty {
            lines.append("")
            lines.append("## Baseline Deltas")
            lines.append("")
            lines.append("| Target | Key | Baseline | Current | Regressed | Detail |")
            lines.append("|---|---|---|---|---|---|")
            for d in report.baselineDeltas {
                lines.append(
                    "| `\(d.targetID)` | `\(d.key)` | `\(d.baselineValue)` | `\(d.currentValue)` | \(d.regressed ? "**YES**" : "no") | \(d.detail) |"
                )
            }
        }

        let failures = report.verdicts.flatMap { v in v.findings.map { (v.axis, v.targetID, $0) } }
        if !failures.isEmpty {
            lines.append("")
            lines.append("## Findings (\(failures.count))")
            lines.append("")
            for (axis, targetID, f) in failures {
                lines.append(
                    "- [\(f.severity.rawValue.uppercased())] `\(axis.rawValue)/\(targetID)` `\(f.ruleID)` `\(f.file):\(f.line)`: \(f.message)"
                )
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderSARIF(_ report: HarnessReport) -> String {
        var results: [SarifResult] = []
        var ruleIDs: Set<String> = []

        for v in report.verdicts {
            for f in v.findings {
                ruleIDs.insert(f.ruleID)
                let fp = ContentDigest.sha256Hex(
                    Array("\(v.axis.rawValue)|\(v.targetID)|\(f.ruleID)|\(f.file)|\(f.line)|\(f.message)".utf8)
                )
                results.append(
                    SarifResult(
                        ruleId: f.ruleID,
                        level: f.severity.rawValue,
                        message: SarifMessage(text: "[\(v.axis.rawValue)/\(v.targetID)] \(f.message)"),
                        locations: [
                            SarifLocation(
                                physicalLocation: SarifPhysicalLocation(
                                    artifactLocation: SarifArtifactLocation(uri: f.file),
                                    region: SarifRegion(startLine: f.line, startColumn: 1)
                                )
                            )
                        ],
                        partialFingerprints: ["alHarness/v1": fp]
                    )
                )
            }
        }
        for d in report.baselineDeltas where d.regressed {
            let rid = "harness.baseline.regression"
            ruleIDs.insert(rid)
            let fp = ContentDigest.sha256Hex(Array("\(d.targetID)|\(d.key)|\(d.currentValue)".utf8))
            results.append(
                SarifResult(
                    ruleId: rid,
                    level: "error",
                    message: SarifMessage(
                        text:
                            "[\(d.targetID)] baseline regression on \(d.key): \(d.baselineValue) -> \(d.currentValue) (\(d.detail))"
                    ),
                    locations: [
                        SarifLocation(
                            physicalLocation: SarifPhysicalLocation(
                                artifactLocation: SarifArtifactLocation(uri: "harness.toml"),
                                region: SarifRegion(startLine: 1, startColumn: 1)
                            )
                        )
                    ],
                    partialFingerprints: ["alHarness/v1": fp]
                )
            )
        }
        let log = SarifLog(
            runs: [
                SarifRun(
                    tool: SarifTool(
                        driver: SarifDriver(name: "al-harness", rules: ruleIDs.sorted().map(SarifRule.init(id:)))
                    ),
                    results: results
                )
            ]
        )
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(log) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private struct SarifLog: Encodable {
        let version = "2.1.0"
        let schema = "https://json.schemastore.org/sarif-2.1.0.json"
        let runs: [SarifRun]
        enum CodingKeys: String, CodingKey {
            case version
            case schema = "$schema"
            case runs
        }
    }
    private struct SarifRun: Encodable {
        let tool: SarifTool
        let results: [SarifResult]
    }
    private struct SarifTool: Encodable { let driver: SarifDriver }
    private struct SarifDriver: Encodable {
        let name: String
        let rules: [SarifRule]
    }
    private struct SarifRule: Encodable { let id: String }
    private struct SarifResult: Encodable {
        let ruleId: String
        let level: String
        let message: SarifMessage
        let locations: [SarifLocation]
        let partialFingerprints: [String: String]
    }
    private struct SarifMessage: Encodable { let text: String }
    private struct SarifLocation: Encodable { let physicalLocation: SarifPhysicalLocation }
    private struct SarifPhysicalLocation: Encodable {
        let artifactLocation: SarifArtifactLocation
        let region: SarifRegion
    }
    private struct SarifArtifactLocation: Encodable { let uri: String }
    private struct SarifRegion: Encodable {
        let startLine: Int
        let startColumn: Int
    }
}
