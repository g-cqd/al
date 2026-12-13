internal import AemiJSON
internal import Foundation

/// Compact JSON content-addressed verdict cache (`.al-mutate-cache/store.json`, ~150 B/mutant, zero build blobs!).
public struct AlMutationStore: Sendable, Codable {
    public var entries: [String: AlMutantOutcome]

    public init(entries: [String: AlMutantOutcome] = [:]) {
        self.entries = entries
    }

    public func lookup(key: String) -> AlMutantOutcome? {
        entries[key]
    }

    public mutating func record(key: String, outcome: AlMutantOutcome) {
        entries[key] = outcome
    }

    public static func load(from directoryOrFile: String) -> AlMutationStore {
        let url = resolveStoreURL(directoryOrFile)
        guard let data = try? Data(contentsOf: url),
            let decoded = try? AemiJSON.JSONDecoder().decode(AlMutationStore.self, from: data)
        else { return AlMutationStore() }
        return decoded
    }

    public func save(to directoryOrFile: String) throws {
        let url = Self.resolveStoreURL(directoryOrFile)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var encoder = AemiJSON.JSONEncoder()
        encoder.options.keyOrder = .sorted
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }

    public static func clean(at directoryOrFile: String) throws {
        let url = URL(fileURLWithPath: directoryOrFile)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private static func resolveStoreURL(_ path: String) -> URL {
        let url = URL(fileURLWithPath: path)
        if url.pathExtension == "json" { return url }
        return url.appendingPathComponent("store.json")
    }
}

/// One out-of-source equivalent-mutant acceptance entry stored in `.al-mutate-accepted.json`.
public struct AlAcceptedMutantEntry: Sendable, Equatable, Codable {
    public let id: String
    public let anchor: AlMutationAnchor
    public let reason: String

    public init(id: String, anchor: AlMutationAnchor, reason: String) {
        self.id = id
        self.anchor = anchor
        self.reason = reason
    }
}

/// Out-of-source equivalent-mutant acceptance file (`.al-mutate-accepted.json`) with drift-resilient anchor matching.
public struct AlAcceptedMutantsFile: Sendable, Equatable, Codable {
    public var entries: [AlAcceptedMutantEntry]

    public init(entries: [AlAcceptedMutantEntry] = []) {
        self.entries = entries
    }

    /// Matches by exact ID first, then drift-resilient `(filePath, functionName, rule, original, replacement)` within ±5 lines.
    public func match(site: AlMutationSite) -> AlAcceptedMutantEntry? {
        if let exact = entries.first(where: { $0.id == site.id }) {
            return exact
        }
        return entries.first { e in
            e.anchor.filePath == site.filePath
                && e.anchor.functionName == site.functionName
                && e.anchor.rule == site.rule
                && e.anchor.original == site.original
                && e.anchor.replacement == site.replacement
                && abs(e.anchor.line - site.line) <= 5
        }
    }

    public mutating func addOrUpdate(_ entry: AlAcceptedMutantEntry) {
        entries.removeAll { $0.id == entry.id }
        entries.append(entry)
        entries.sort { $0.id < $1.id }
    }

    public static func load(from path: String) -> AlAcceptedMutantsFile {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let decoded = try? AemiJSON.JSONDecoder().decode(AlAcceptedMutantsFile.self, from: data)
        else { return AlAcceptedMutantsFile() }
        return decoded
    }

    public func save(to path: String) throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }
}

/// Git diff line-range extractor for `--diff-base <git-ref>` incremental PR mutation scoping.
public enum AlGitDiffScope {
    /// Returns the set of 1-based added/modified line numbers in `filePath` compared to `diffBase`.
    public static func changedLines(for filePath: String, diffBase: String) -> Set<Int>? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proc.arguments = ["diff", "--unified=0", "--no-color", diffBase, "--", filePath]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return parseUnifiedDiffAddedLines(String(decoding: data, as: UTF8.self))
        } catch {
            return nil
        }
    }

    /// Parses unified diff hunk headers (`@@ -a,b +c,d @@`) into 1-based changed line numbers.
    public static func parseUnifiedDiffAddedLines(_ diffText: String) -> Set<Int> {
        var lines: Set<Int> = []
        for raw in diffText.split(separator: "\n") where raw.hasPrefix("@@") {
            guard let plusIdx = raw.firstIndex(of: "+") else { continue }
            let afterPlus = raw[raw.index(after: plusIdx)...]
            guard let spaceIdx = afterPlus.firstIndex(of: " ") else { continue }
            let spec = afterPlus[..<spaceIdx]
            let parts = spec.split(separator: ",")
            guard let start = Int(parts[0]) else { continue }
            let count = parts.count >= 2 ? (Int(parts[1]) ?? 1) : 1
            if count > 0 {
                for line in start ..< (start + count) { lines.insert(line) }
            }
        }
        return lines
    }
}
