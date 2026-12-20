internal import Foundation

extension AlDocIndexer {
    /// Groups `.al` files into topological dependency waves (leaf modules first) so shared
    /// dependencies (`std/core/bytes.al`, `std/http/types.al`, etc.) verify ONCE and populate
    /// `ProofCache`/`FnReceiptCache` before dependent modules start verifying.
    static func buildDependencyWaves(files: [URL]) -> [[Int]] {
        var modToIdx: [String: Int] = [:]
        var importsByIdx: [[String]] = Array(repeating: [], count: files.count)
        for (idx, url) in files.enumerated() {
            guard let src = try? String(contentsOfFile: url.path, encoding: .utf8) else { continue }
            var imps: [String] = []
            for rawLine in src.split(separator: "\n", maxSplits: 64) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("use ") {
                    let target = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                    if !target.isEmpty { imps.append(target) }
                } else if line.contains("mod ") {
                    let parts = line.split(separator: " ")
                    if let mi = parts.firstIndex(of: "mod"), mi + 1 < parts.count {
                        modToIdx[String(parts[mi + 1])] = idx
                    }
                }
            }
            importsByIdx[idx] = imps
        }
        var inDegree = Array(repeating: 0, count: files.count)
        var dependents: [[Int]] = Array(repeating: [], count: files.count)
        for idx in 0 ..< files.count {
            var seen: Set<Int> = []
            for imp in importsByIdx[idx] {
                if let dep = modToIdx[imp], dep != idx, seen.insert(dep).inserted {
                    dependents[dep].append(idx)
                    inDegree[idx] += 1
                }
            }
        }
        var waves: [[Int]] = []
        var frontier = (0 ..< files.count).filter { inDegree[$0] == 0 }
        var placed = 0
        while !frontier.isEmpty {
            waves.append(frontier)
            placed += frontier.count
            var next: [Int] = []
            for u in frontier {
                for v in dependents[u] {
                    inDegree[v] -= 1
                    if inDegree[v] == 0 { next.append(v) }
                }
            }
            frontier = next
        }
        if placed < files.count {
            waves.append((0 ..< files.count).filter { inDegree[$0] > 0 })
        }
        return waves
    }

    static func extractMemberIdentifier(from member: AlDocMemberDetail) -> String? {
        let sig = member.signature.trimmingCharacters(in: .whitespaces)
        switch member.kind {
            case "case":
                guard sig.hasPrefix("case ") else { return nil }
                let rest = sig.dropFirst("case ".count)
                let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                return name.isEmpty ? nil : String(name)
            case "field":
                let tokens = sig.split(separator: " ")
                for (idx, tok) in tokens.enumerated() where (tok == "let" || tok == "var") && idx + 1 < tokens.count {
                    let raw = tokens[idx + 1]
                    let name = raw.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    if !name.isEmpty { return String(name) }
                }
                return nil
            case "requirement":
                guard let funRange = sig.range(of: "fun ") else { return nil }
                let rest = sig[funRange.upperBound...]
                let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                return name.isEmpty ? nil : String(name)
            default:
                return nil
        }
    }
}
