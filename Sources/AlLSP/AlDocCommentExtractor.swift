internal import Foundation

/// Extracts `///` documentation comments directly preceding declarations in `.al` source files.
public enum AlDocCommentExtractor {
    /// Returns a map from declaration name (e.g. `"MetalDevice"`, `"run_vec_add_u32"`) to its joined
    /// Markdown `///` documentation comment text.
    public static func extract(from lines: [String]) -> [String: String] {
        var docs: [String: String] = [:]
        var currentOwner: String?

        for idx in lines.indices {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if let owner = parseTypeDeclName(trimmed) {
                currentOwner = owner
                if let comment = collectPrecedingDoc(before: idx, in: lines) {
                    docs[owner] = comment
                }
                continue
            }
            if trimmed == "}" {
                currentOwner = nil
                continue
            }
            if let fnName = parseFunDeclName(trimmed) ?? parseConstDeclName(trimmed) {
                if let comment = collectPrecedingDoc(before: idx, in: lines) {
                    docs[fnName] = comment
                    if let owner = currentOwner {
                        docs["\(owner).\(fnName)"] = comment
                    }
                }
            }
        }
        return docs
    }

    /// Collects contiguous `///` lines immediately above `lineIndex` (skipping blank/attribute annotations).
    public static func collectPrecedingDoc(before lineIndex: Int, in lines: [String]) -> String? {
        var collected: [String] = []
        var cursor = lineIndex - 1
        while cursor >= 0 {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("///") else {
                break
            }
            let body = String(trimmed.dropFirst(3))
            collected.append(body.hasPrefix(" ") ? String(body.dropFirst()) : body)
            cursor -= 1
        }
        guard !collected.isEmpty else { return nil }
        return collected.reversed().joined(separator: "\n")
    }

    private static func parseTypeDeclName(_ trimmed: String) -> String? {
        let keywords = ["struct ", "enum ", "protocol ", "session ", "actor "]
        for kw in keywords {
            if let range = trimmed.range(of: kw) {
                let tail = trimmed[range.upperBound...]
                let name = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                if !name.isEmpty { return String(name) }
            }
        }
        return nil
    }

    private static func parseFunDeclName(_ trimmed: String) -> String? {
        guard let range = trimmed.range(of: "fun ") else { return nil }
        let tail = trimmed[range.upperBound...]
        let name = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return name.isEmpty ? nil : String(name)
    }

    private static func parseConstDeclName(_ trimmed: String) -> String? {
        let validPrefix =
            trimmed.hasPrefix("let ") || trimmed.hasPrefix("pub let ") || trimmed.hasPrefix("private let ")
            || trimmed.hasPrefix("static let ") || trimmed.hasPrefix("pub static let ")
            || trimmed.hasPrefix("private static let ")
        guard validPrefix, let range = trimmed.range(of: "let ") else { return nil }
        let tail = trimmed[range.upperBound...]
        let name = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return name.isEmpty ? nil : String(name)
    }
}
