internal import AemiJSON
internal import AlProcess
internal import Foundation

/// Fingerprints of findings that already existed when the baseline was written (`--baseline`).
public struct FindingBaseline: Sendable, Equatable, Codable {
    public let version: Int
    public let fingerprints: [String]

    public init(findings: [Finding]) {
        self.version = 1
        self.fingerprints = Array(Set(findings.map(\.fingerprint))).sorted()
    }

    public static func load(from path: String) throws(DiagnosticsFileError) -> FindingBaseline {
        try DiagnosticsFile.read(FindingBaseline.self, from: path)
    }

    public func save(to path: String) throws(DiagnosticsFileError) {
        try DiagnosticsFile.write(self, to: path)
    }
}

/// Reviewed findings with a reason (`.al-accepted.json`). Entries that match nothing are reported as stale.
public struct FindingAcceptances: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        public let fingerprint: String
        public let ruleID: String
        public let file: String
        public let symbol: String?
        public let reason: String

        public init(finding: Finding, reason: String) {
            self.fingerprint = finding.fingerprint
            self.ruleID = finding.ruleID
            self.file = finding.file
            self.symbol = finding.symbol
            self.reason = reason
        }
    }

    public var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public static func load(from path: String) throws(DiagnosticsFileError) -> FindingAcceptances {
        try DiagnosticsFile.read(FindingAcceptances.self, from: path)
    }

    public func save(to path: String) throws(DiagnosticsFileError) {
        try DiagnosticsFile.write(self, to: path)
    }
}

public struct DiagnosticsFileError: Error, Sendable, Equatable {
    public let message: String
}

enum DiagnosticsFile {
    static func read<T: Decodable>(_ type: T.Type, from path: String) throws(DiagnosticsFileError) -> T {
        guard let data = FileManager.default.contents(atPath: path) else {
            throw DiagnosticsFileError(message: "cannot read '\(path)'")
        }
        do {
            return try AemiJSON.JSONDecoder().decode(T.self, from: data)
        } catch {
            throw DiagnosticsFileError(message: "'\(path)' is not a valid \(T.self) file: \(error)")
        }
    }

    static func write<T: Encodable>(_ value: T, to path: String) throws(DiagnosticsFileError) {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        do {
            let data = try encoder.encode(value)
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            throw DiagnosticsFileError(message: "cannot write '\(path)': \(error)")
        }
    }
}

/// Applies baselines, acceptances, inline `// @al:accept <rule> -- <reason>` comments and changed-line scoping.
public struct FindingFilter: Sendable {
    public var baseline: FindingBaseline?
    public var acceptances: FindingAcceptances?
    /// When set, only findings on these 1-based lines (per file) are reported (`--only-changed <git-ref>`).
    public var changedLines: [String: Set<Int>]?
    public var honorInlineDirectives: Bool

    public init(
        baseline: FindingBaseline? = nil,
        acceptances: FindingAcceptances? = nil,
        changedLines: [String: Set<Int>]? = nil,
        honorInlineDirectives: Bool = true
    ) {
        self.baseline = baseline
        self.acceptances = acceptances
        self.changedLines = changedLines
        self.honorInlineDirectives = honorInlineDirectives
    }

    public func apply(_ findings: [Finding], tool: String) -> FindingSet {
        let baselineSet = Set(baseline?.fingerprints ?? [])
        let accepted = Dictionary(
            (acceptances?.entries ?? []).map { ($0.fingerprint, $0.reason) },
            uniquingKeysWith: { first, _ in first }
        )
        var sourceCache: [String: [Substring]] = [:]
        var reported: [Finding] = []
        var suppressed: [SuppressedFinding] = []
        for finding in Self.sorted(findings) {
            if let reason = accepted[finding.fingerprint] {
                suppressed.append(SuppressedFinding(finding: finding, reason: "accepted: \(reason)"))
            } else if baselineSet.contains(finding.fingerprint) {
                suppressed.append(SuppressedFinding(finding: finding, reason: "in baseline"))
            } else if honorInlineDirectives, let reason = inlineAcceptance(for: finding, cache: &sourceCache) {
                suppressed.append(SuppressedFinding(finding: finding, reason: "inline: \(reason)"))
            } else if let changed = changedLines, !Self.touches(finding, changed) {
                suppressed.append(SuppressedFinding(finding: finding, reason: "outside changed lines"))
            } else {
                reported.append(finding)
            }
        }
        return FindingSet(tool: tool, reported: reported, suppressed: suppressed)
    }

    /// Fingerprints in the acceptance file that matched none of `findings`.
    public func staleAcceptances(for findings: [Finding]) -> [FindingAcceptances.Entry] {
        let present = Set(findings.map(\.fingerprint))
        return (acceptances?.entries ?? []).filter { !present.contains($0.fingerprint) }
    }

    static func sorted(_ findings: [Finding]) -> [Finding] {
        findings.sorted {
            ($0.file, $0.line ?? 0, $0.column ?? 0, $0.ruleID, $0.message)
                < ($1.file, $1.line ?? 0, $1.column ?? 0, $1.ruleID, $1.message)
        }
    }

    private static func touches(_ finding: Finding, _ changed: [String: Set<Int>]) -> Bool {
        guard let lines = changed[finding.file], let line = finding.line else { return false }
        return lines.contains(line)
    }

    /// An `@al:accept <rule> -- <reason>` comment on the finding's line or the line above it.
    private func inlineAcceptance(for finding: Finding, cache: inout [String: [Substring]]) -> String? {
        guard let line = finding.line else { return nil }
        if cache[finding.file] == nil {
            let text = (try? String(contentsOfFile: finding.file, encoding: .utf8)) ?? ""
            cache[finding.file] = text.split(separator: "\n", omittingEmptySubsequences: false)
        }
        let lines = cache[finding.file] ?? []
        for candidate in [line, line - 1] where candidate >= 1 && candidate <= lines.count {
            if let reason = Self.parseDirective(lines[candidate - 1], rule: finding.ruleID) { return reason }
        }
        return nil
    }

    /// Parses `// @al:accept rule-id -- reason`; a reason is required.
    public static func parseDirective(_ line: Substring, rule: String) -> String? {
        guard let marker = line.firstRange(of: "@al:accept") else { return nil }
        let rest = line[marker.upperBound...]
        guard let dashes = rest.firstRange(of: "--") else { return nil }
        let rules = rest[..<dashes.lowerBound].split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        let reason = rest[dashes.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard rules.contains(rule) || rules.contains("all"), !reason.isEmpty else { return nil }
        return reason
    }
}

/// 1-based lines added or modified in a file relative to a git ref (`git diff --unified=0 <ref> -- <file>`).
public enum ChangedLines {
    public static func lines(in file: String, since ref: String) -> Set<Int>? {
        let out = AlProcess.run(
            "/usr/bin/git",
            args: ["diff", "--unified=0", "--no-color", ref, "--", file],
            timeoutSeconds: 30,
            captureStdout: true,
            captureStderr: false
        )
        guard out.status == 0 else { return nil }
        return parseUnifiedDiff(out.stdout)
    }

    /// Lines covered by the `+c,d` side of every `@@` hunk header.
    public static func parseUnifiedDiff(_ text: String) -> Set<Int> {
        var lines: Set<Int> = []
        for raw in text.split(separator: "\n") where raw.hasPrefix("@@") {
            guard let plus = raw.firstIndex(of: "+") else { continue }
            let spec = raw[raw.index(after: plus)...].prefix { $0 != " " }
            let parts = spec.split(separator: ",")
            guard let start = parts.first.flatMap({ Int($0) }) else { continue }
            let count = parts.count > 1 ? (Int(parts[1]) ?? 1) : 1
            if count > 0 { lines.formUnion(start ..< start + count) }
        }
        return lines
    }
}
