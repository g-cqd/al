internal import Foundation

/// Structured representation of an `al` `///` documentation comment.
///
/// Supports full Markdown (headings, lists, tables, fenced ` ```al ` blocks, `[[Symbol]]` cross-links)
/// plus structured `@` directives: `@param`, `@returns`, `@throws`, `@effects`, `@requires`,
/// `@ensures`, `@see`, `@note`, and `@warning`.
public struct AlDocComment: Sendable, Equatable, Codable {
    public struct ParamDoc: Sendable, Equatable, Codable {
        public let name: String
        public let description: String

        public init(name: String, description: String) {
            self.name = name
            self.description = description
        }
    }

    public struct ThrowsDoc: Sendable, Equatable, Codable {
        public let typeName: String
        public let description: String

        public init(typeName: String, description: String) {
            self.typeName = typeName
            self.description = description
        }
    }

    public let summary: String
    public let discussion: String
    public let params: [ParamDoc]
    public let returns: String?
    public let throwsList: [ThrowsDoc]
    public let effects: [String]
    public let requires: [String]
    public let ensures: [String]
    public let seeAlso: [String]
    public let notes: [String]
    public let warnings: [String]

    public var isEmpty: Bool {
        summary.isEmpty && discussion.isEmpty && params.isEmpty && returns == nil
            && throwsList.isEmpty && seeAlso.isEmpty
    }

    /// Formats the parsed comment into clean Markdown suitable for LSP / VS Code hover tooltips.
    public func toHoverMarkdown() -> String {
        var parts: [String] = []
        if !summary.isEmpty { parts.append(summary) }
        if !discussion.isEmpty { parts.append(discussion) }
        if !params.isEmpty {
            let rows = params.map { "- **`\($0.name)`**: \($0.description)" }.joined(separator: "\n")
            parts.append("**Parameters**\n\(rows)")
        }
        if let returns, !returns.isEmpty {
            parts.append("**Returns:** \(returns)")
        }
        if !throwsList.isEmpty {
            let rows =
                throwsList.map {
                    $0.typeName.isEmpty ? "- \($0.description)" : "- **`\($0.typeName)`**: \($0.description)"
                }
                .joined(separator: "\n")
            parts.append("**Throws**\n\(rows)")
        }
        if !effects.isEmpty {
            parts.append("**Effects:** \(effects.joined(separator: ", "))")
        }
        if !notes.isEmpty {
            parts.append(notes.map { "> **Note:** \($0)" }.joined(separator: "\n"))
        }
        if !warnings.isEmpty {
            parts.append(warnings.map { "> **Warning:** \($0)" }.joined(separator: "\n"))
        }
        if !seeAlso.isEmpty {
            parts.append("**See also:** \(seeAlso.map { "`\($0)`" }.joined(separator: ", "))")
        }
        return parts.joined(separator: "\n\n")
    }
}

/// Parses raw `///` documentation text into a structured `AlDocComment`.
public enum AlDocCommentParser {
    public static func parse(_ raw: String) -> AlDocComment {
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var proseLines: [String] = []
        var params: [AlDocComment.ParamDoc] = []
        var returns: String?
        var throwsList: [AlDocComment.ThrowsDoc] = []
        var effects: [String] = []
        var requires: [String] = []
        var ensures: [String] = []
        var seeAlso: [String] = []
        var notes: [String] = []
        var warnings: [String] = []
        var inCodeFence = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                proseLines.append(line)
                continue
            }
            if !inCodeFence, trimmed.hasPrefix("@") {
                let (tag, rest) = splitTag(trimmed)
                switch tag {
                    case "@param":
                        let (name, desc) = splitFirstWord(rest)
                        if !name.isEmpty { params.append(.init(name: name, description: desc)) }
                    case "@returns", "@return":
                        returns = rest
                    case "@throws":
                        let (ty, desc) = splitFirstWord(rest)
                        throwsList.append(.init(typeName: ty, description: desc))
                    case "@effects", "@effect":
                        if !rest.isEmpty { effects.append(rest) }
                    case "@requires":
                        if !rest.isEmpty { requires.append(rest) }
                    case "@ensures":
                        if !rest.isEmpty { ensures.append(rest) }
                    case "@see":
                        for item in rest.split(separator: ",") {
                            let clean = item.trimmingCharacters(in: .whitespaces)
                                .replacingOccurrences(of: "[[", with: "")
                                .replacingOccurrences(of: "]]", with: "")
                                .trimmingCharacters(in: CharacterSet(charactersIn: "`"))
                            if !clean.isEmpty { seeAlso.append(clean) }
                        }
                    case "@note":
                        if !rest.isEmpty { notes.append(rest) }
                    case "@warning":
                        if !rest.isEmpty { warnings.append(rest) }
                    default:
                        proseLines.append(line)
                }
            } else {
                proseLines.append(line)
            }
        }

        let (summary, discussion) = splitSummaryAndDiscussion(proseLines)
        return AlDocComment(
            summary: summary,
            discussion: discussion,
            params: params,
            returns: returns,
            throwsList: throwsList,
            effects: effects,
            requires: requires,
            ensures: ensures,
            seeAlso: seeAlso,
            notes: notes,
            warnings: warnings
        )
    }

    private static func splitTag(_ trimmed: String) -> (String, String) {
        if let sp = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" }) {
            return (String(trimmed[..<sp]), trimmed[sp...].trimmingCharacters(in: .whitespaces))
        }
        return (trimmed, "")
    }

    private static func splitFirstWord(_ text: String) -> (String, String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let sp = t.firstIndex(where: { $0 == " " || $0 == "\t" }) {
            return (
                String(t[..<sp]).trimmingCharacters(in: CharacterSet(charactersIn: "`:")),
                t[sp...].trimmingCharacters(in: .whitespaces)
            )
        }
        return (t.trimmingCharacters(in: CharacterSet(charactersIn: "`:")), "")
    }

    private static func splitSummaryAndDiscussion(_ lines: [String]) -> (String, String) {
        var idx = 0
        while idx < lines.count, lines[idx].trimmingCharacters(in: .whitespaces).isEmpty { idx += 1 }
        var summaryLines: [String] = []
        while idx < lines.count {
            let t = lines[idx].trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") || t.hasPrefix("```") { break }
            summaryLines.append(t)
            idx += 1
        }
        while idx < lines.count, lines[idx].trimmingCharacters(in: .whitespaces).isEmpty { idx += 1 }
        let discussion = lines[idx...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (summaryLines.joined(separator: " "), discussion)
    }
}
