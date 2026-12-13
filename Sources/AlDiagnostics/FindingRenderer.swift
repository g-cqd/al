internal import AemiJSON

/// Output formats shared by every `al` analysis command.
public enum FindingFormat: String, Sendable, CaseIterable {
    case text
    case json
    case sarif
}

public enum FindingRenderer {
    public static func render(_ set: FindingSet, format: FindingFormat) -> String {
        switch format {
            case .text: return renderText(set)
            case .json: return encode(set)
            case .sarif: return renderSARIF(set)
        }
    }

    private static func renderText(_ set: FindingSet) -> String {
        var lines = set.reported.map { f in
            let symbol = f.symbol.map { " [\($0)]" } ?? ""
            return "\(f.position): \(f.severity.rawValue) \(f.ruleID)\(symbol): \(f.message)"
        }
        let errors = set.reported.filter { $0.severity == .error }.count
        let warnings = set.reported.filter { $0.severity == .warning }.count
        var summary = "\(set.tool): \(errors) error(s), \(warnings) warning(s)"
        if !set.suppressed.isEmpty { summary += ", \(set.suppressed.count) suppressed" }
        lines.append(summary)
        return lines.joined(separator: "\n")
    }

    private static func encode<T: Encodable>(_ value: T) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(value) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - SARIF 2.1.0

    private struct Log: Encodable {
        let version = "2.1.0"
        let schema = "https://json.schemastore.org/sarif-2.1.0.json"
        let runs: [Run]

        enum CodingKeys: String, CodingKey {
            case version
            case schema = "$schema"
            case runs
        }
    }

    private struct Run: Encodable {
        let tool: Tool
        let results: [Result]
    }

    private struct Tool: Encodable {
        let driver: Driver
    }

    private struct Driver: Encodable {
        let name: String
        let rules: [Rule]
    }

    private struct Rule: Encodable {
        let id: String
    }

    private struct Result: Encodable {
        let ruleId: String
        let level: String
        let message: Message
        let locations: [Location]
        let partialFingerprints: [String: String]
        let suppressions: [Suppression]?
    }

    private struct Message: Encodable {
        let text: String
    }

    private struct Location: Encodable {
        let physicalLocation: PhysicalLocation
    }

    private struct PhysicalLocation: Encodable {
        let artifactLocation: ArtifactLocation
        let region: Region
    }

    private struct ArtifactLocation: Encodable {
        let uri: String
    }

    private struct Region: Encodable {
        let startLine: Int
        let startColumn: Int
    }

    private struct Suppression: Encodable {
        let kind: String
        let justification: String
    }

    private static func renderSARIF(_ set: FindingSet) -> String {
        let all = set.reported.map { ($0, nil as String?) } + set.suppressed.map { ($0.finding, $0.reason) }
        let results = all.map { finding, suppressedReason in
            Result(
                ruleId: finding.ruleID,
                level: finding.severity.rawValue,
                message: Message(text: finding.symbol.map { "[\($0)] \(finding.message)" } ?? finding.message),
                locations: [
                    Location(
                        physicalLocation: PhysicalLocation(
                            artifactLocation: ArtifactLocation(uri: finding.file),
                            region: Region(
                                startLine: max(1, finding.line ?? 1),
                                startColumn: max(1, finding.column ?? 1)
                            )
                        )
                    )
                ],
                partialFingerprints: ["alFingerprint/v1": finding.fingerprint],
                suppressions: suppressedReason.map { [Suppression(kind: "external", justification: $0)] }
            )
        }
        let rules = Array(Set(all.map(\.0.ruleID))).sorted().map(Rule.init(id:))
        let log = Log(runs: [Run(tool: Tool(driver: Driver(name: "al \(set.tool)", rules: rules)), results: results)])
        return encode(log)
    }
}
