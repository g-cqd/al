internal import AlCheck
internal import AlDoc
internal import AlParse
internal import Foundation

extension AlBuiltinDocs {
    /// Core `.al` files whose `///` comments populate `AlBuiltinDocs` directly (Slice D3).
    /// Intrinsics come from `std/intrinsics/*.al`; standard library wrappers come from their real
    /// `.al` modules so `al doc` and `AlLSP` always read the exact same single source of truth.
    private static let sourceRelativePaths: [String] = [
        "intrinsics/memory.al",
        "intrinsics/simd.al",
        "intrinsics/runtime.al",
        "platform/gpu/device.al",
        "crypto/constant_time.al",
        "concurrency/atomic.al",
        "concurrency/sync.al",
        "concurrency/task.al"
    ]

    static let sourceLoadedEntries: [Entry] = loadEntriesFromStdlibSources()

    private static func loadEntriesFromStdlibSources() -> [Entry] {
        guard let stdlibRoot = ModuleLoader.trustedStdlibRoots().first else { return [] }
        var out: [Entry] = []
        var seenTypes: Set<String> = []
        var seenMethods: Set<String> = []

        for rel in sourceRelativePaths {
            let fullPath = (stdlibRoot as NSString).appendingPathComponent(rel)
            let symbols = AlDocIndexer.indexFileSyntaxOnly(filePath: fullPath, relativeFile: rel)
            for sym in symbols where sym.visibility == "public" {
                let entry = makeEntry(from: sym)
                if let owner = entry.owner {
                    let key =
                        entry.name == "init"
                        ? "\(owner).\(entry.signature)"
                        : "\(owner).\(entry.name)"
                    if seenMethods.insert(key).inserted { out.append(entry) }
                } else if seenTypes.insert(entry.name).inserted {
                    out.append(entry)
                }
            }
        }
        return out
    }

    private static func makeEntry(from sym: AlDocSymbol) -> Entry {
        let params = extractParams(from: sym)
        let example = extractFirstExample(from: sym.doc.discussion)
        return Entry(
            name: sym.name,
            owner: sym.owner,
            signature: sym.signature,
            summary: sym.doc.summary,
            example: example,
            params: params
        )
    }

    private static func extractParams(from sym: AlDocSymbol) -> [String] {
        if !sym.doc.params.isEmpty {
            return sym.doc.params.map { "\($0.name): \($0.description)" }
        }
        guard let open = sym.signature.firstIndex(of: "("),
            let close = findMatchingParen(in: sym.signature, from: open)
        else { return [] }
        let inner = sym.signature[sym.signature.index(after: open) ..< close]
        let rawParams = splitTopLevelComma(String(inner))
        return rawParams.compactMap { raw -> String? in
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t == "self" || t == "mut self" || t == "move self" { return nil }
            return t
        }
    }

    private static func findMatchingParen(in text: String, from open: String.Index) -> String.Index? {
        var depth = 0
        var i = open
        while i < text.endIndex {
            let ch = text[i]
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
                if depth == 0 { return i }
            }
            i = text.index(after: i)
        }
        return nil
    }

    private static func splitTopLevelComma(_ text: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var depth = 0
        for ch in text {
            if ch == "(" || ch == "<" || ch == "[" {
                depth += 1
                cur.append(ch)
            } else if ch == ")" || ch == ">" || ch == "]" {
                depth = max(0, depth - 1)
                cur.append(ch)
            } else if ch == ",", depth == 0 {
                out.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func extractFirstExample(from discussion: String) -> String? {
        let lines = discussion.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var inFence = false
        var code: [String] = []
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if !inFence {
                if t.hasPrefix("```al") { inFence = true }
            } else if t.hasPrefix("```") {
                return code.isEmpty ? nil : code.joined(separator: "\n")
            } else {
                code.append(line)
            }
        }
        return nil
    }
}
