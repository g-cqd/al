/// Severity of a finding, in SARIF terms.
public enum FindingSeverity: String, Sendable, Codable, Comparable, CaseIterable {
    case note
    case warning
    case error

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// One diagnostic from any `al` tool (`check`, `deadcode`, `lint`, `audit`, `mutate`), in one shape.
///
/// The fingerprint identifies the same problem across edits that move it to another line: it hashes the
/// rule, file, enclosing symbol and message, never the line number.
public struct Finding: Sendable, Equatable, Codable {
    public let ruleID: String
    public let severity: FindingSeverity
    public let message: String
    public let file: String
    public let line: Int?
    public let column: Int?
    /// Declaration the finding belongs to (`Type.method`, `function`, `Type`), when known.
    public let symbol: String?
    public let fingerprint: String

    public init(
        ruleID: String,
        severity: FindingSeverity,
        message: String,
        file: String,
        line: Int? = nil,
        column: Int? = nil,
        symbol: String? = nil
    ) {
        self.ruleID = ruleID
        self.severity = severity
        self.message = message
        self.file = file
        self.line = line
        self.column = column
        self.symbol = symbol
        self.fingerprint = Self.fingerprint(ruleID: ruleID, file: file, symbol: symbol, message: message)
    }

    /// 16-hex FNV-1a 64 of `rule|file|symbol|message`.
    public static func fingerprint(ruleID: String, file: String, symbol: String?, message: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in "\(ruleID)|\(file)|\(symbol ?? "")|\(message)".utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }

    /// `file:line:col` (or as much of it as is known).
    public var position: String {
        switch (line, column) {
            case (let l?, let c?): return "\(file):\(l):\(c)"
            case (let l?, nil): return "\(file):\(l)"
            default: return file
        }
    }
}

/// The findings a tool reports, split into those that count and those a baseline or acceptance hid.
public struct FindingSet: Sendable, Equatable, Codable {
    public let tool: String
    public let reported: [Finding]
    public let suppressed: [SuppressedFinding]

    public init(tool: String, reported: [Finding], suppressed: [SuppressedFinding] = []) {
        self.tool = tool
        self.reported = reported
        self.suppressed = suppressed
    }

    /// `true` when nothing at `minimum` severity or above remains.
    public func passes(minimum: FindingSeverity = .warning) -> Bool {
        !reported.contains { $0.severity >= minimum }
    }
}

/// A finding hidden by a baseline, an acceptance entry or an inline `@al:accept`, with the reason.
public struct SuppressedFinding: Sendable, Equatable, Codable {
    public let finding: Finding
    public let reason: String

    public init(finding: Finding, reason: String) {
        self.finding = finding
        self.reason = reason
    }
}
