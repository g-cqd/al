enum MarkdownDirectives {
    /// Removes standalone `<!-- al:snippet ... -->` sync markers before Markdown rendering so
    /// Esperluette does not escape and display them as visible text in rendered HTML or `.md` pages.
    static func stripSnippetComments(_ source: String) -> String {
        var inFence = false
        var out: [Substring] = []
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        out.reserveCapacity(lines.count)
        for line in lines {
            let trimmed = trimWhitespace(line)
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                out.append(line)
                continue
            }
            if !inFence && isSnippetDirective(trimmed) {
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    private static func trimWhitespace(_ line: Substring) -> Substring {
        var start = line.startIndex
        var end = line.endIndex
        while start < end && line[start].isWhitespace {
            start = line.index(after: start)
        }
        while end > start {
            let prev = line.index(before: end)
            if line[prev].isWhitespace {
                end = prev
            } else {
                break
            }
        }
        return line[start ..< end]
    }

    private static func isSnippetDirective(_ trimmed: Substring) -> Bool {
        guard trimmed.hasPrefix("<!--"), trimmed.hasSuffix("-->") else {
            return false
        }
        let inner = trimmed.dropFirst(4).dropLast(3).drop(while: \.isWhitespace)
        guard inner.hasPrefix("al:snippet") else {
            return false
        }
        let after = inner.dropFirst("al:snippet".count)
        return after.isEmpty || after.first?.isWhitespace == true
    }
}
