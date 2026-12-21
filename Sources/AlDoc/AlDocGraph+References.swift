internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlDocIndexer {
    static func collectReferences(
        source: String,
        moduleName: String,
        relFile: String,
        targets: Set<String>,
        into refs: inout [String: [AlDocReference]]
    ) {
        let lexed = Lexer.lex(source)
        let bytes = Array(source.utf8)
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var lineStarts = [0]
        lineStarts.reserveCapacity(lines.count)
        for (i, b) in bytes.enumerated() where b == 0x0A { lineStarts.append(i + 1) }

        func lineNumber(for offset: Int) -> Int {
            var lo = 0
            var hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
            }
            return lo + 1
        }

        var trimmedCache: [Int: String] = [:]
        func trimmedLine(_ ln: Int) -> String {
            if let cached = trimmedCache[ln] { return cached }
            let val = ln - 1 < lines.count ? lines[ln - 1].trimmingCharacters(in: .whitespaces) : ""
            trimmedCache[ln] = val
            return val
        }

        let toks = lexed.tokens
        for i in toks.indices where toks[i].kind == .ident {
            let start = Int(toks[i].offset)
            let end = min(start + Int(toks[i].length), bytes.count)
            let word = String(decoding: bytes[start ..< end], as: UTF8.self)
            var matchedQualified: String?
            if i + 2 < toks.count, toks[i + 1].kind == .dot, toks[i + 2].kind == .ident {
                let mStart = Int(toks[i + 2].offset)
                let mEnd = min(mStart + Int(toks[i + 2].length), bytes.count)
                let member = String(decoding: bytes[mStart ..< mEnd], as: UTF8.self)
                let qualified = "\(word).\(member)"
                if targets.contains(qualified) {
                    matchedQualified = qualified
                }
            }
            let matchedWord = targets.contains(word)
            guard matchedQualified != nil || matchedWord else { continue }

            let ln = lineNumber(for: start)
            let ref = AlDocReference(fromModule: moduleName, fromFile: relFile, line: ln, snippet: trimmedLine(ln))
            if let qualified = matchedQualified {
                refs[qualified, default: []].append(ref)
            }
            if matchedWord {
                refs[word, default: []].append(ref)
            }
        }
    }

    static func deduplicateRefs(
        _ refs: [AlDocReference],
        excludingFile: String,
        excludingLine: Int
    ) -> [AlDocReference] {
        var seen: Set<String> = []
        var out: [AlDocReference] = []
        for r in refs {
            if r.fromFile == excludingFile, r.line == excludingLine { continue }
            let key = "\(r.fromFile):\(r.line)"
            if seen.insert(key).inserted { out.append(r) }
        }
        return out.sorted { ($0.fromFile, $0.line) < ($1.fromFile, $1.line) }
    }
}
