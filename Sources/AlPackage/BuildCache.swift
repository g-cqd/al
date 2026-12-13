internal import AemiDigest
internal import Foundation

/// Content-addressed build & proof receipt cache (`.al-cache/`).
///
/// Keys every compiled module artifact & verification proof by a cryptographic SHA-256 digest of
/// `(compilerSchemaVersion, target, policy, manifestText, sortedPackageSources, dependencyHashes)`
/// and bounds cache growth via LRU pruning.
public struct BuildCache: Sendable {
    public let directoryPath: String

    public init(directoryPath: String) {
        self.directoryPath = directoryPath
    }

    /// Computes a SHA-256 cache key covering the full package source tree, manifest, target,
    /// policy, verifier schema version, and transitive dependency hashes.
    public static func contentKey(
        source: String,
        target: String,
        policy: String,
        dependencyHashes: [String],
        extraSources: [(relativePath: String, contents: String)] = [],
        schemaVersion: String = "al-build-v2"
    ) -> String {
        var payload = "\(schemaVersion)\0\(target)\0\(policy)\0\(dependencyHashes.sorted().joined(separator: ","))\0"
        payload += "root:\(source)\0"
        for item in extraSources.sorted(by: { $0.relativePath < $1.relativePath }) {
            payload += "file:\(item.relativePath)=\(item.contents)\0"
        }
        return sha256Hex(Array(payload.utf8))
    }

    public func lookup(key: String) -> [UInt8]? {
        let path = URL(fileURLWithPath: directoryPath).appendingPathComponent("\(key).bin")
        guard let data = try? Data(contentsOf: path) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path.path)
        return Array(data)
    }

    public func lookupInterface(key: String) -> AlModInterface? {
        let path = URL(fileURLWithPath: directoryPath).appendingPathComponent("\(key).almod")
        guard let data = try? Data(contentsOf: path) else { return nil }
        return try? AlModInterface.decodeJSON(data)
    }

    public func storeInterface(key: String, interface: AlModInterface) {
        let dirURL = URL(fileURLWithPath: directoryPath)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        if let data = try? interface.encodeJSON() {
            let path = dirURL.appendingPathComponent("\(key).almod")
            try? data.write(to: path, options: .atomic)
        }
    }

    public func store(key: String, artifact: [UInt8], maxCacheBytes: Int = 50 * 1024 * 1024) throws(PackageError) {
        let dirURL = URL(fileURLWithPath: directoryPath)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let path = dirURL.appendingPathComponent("\(key).bin")
            try Data(artifact).write(to: path, options: .atomic)
        } catch {
            throw PackageError("failed writing build cache entry '\(key)': \(error)")
        }
        prune(maxBytes: maxCacheBytes)
    }

    /// Evicts oldest cache entries (by modification time) whenever total cache size exceeds `maxBytes`.
    public func prune(maxBytes: Int) {
        let fm = FileManager.default
        let dirURL = URL(fileURLWithPath: directoryPath)
        guard
            let urls = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
            )
        else { return }
        var entries: [(url: URL, size: Int, mtime: Date)] = []
        var total = 0
        for u in urls where u.pathExtension == "bin" {
            let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = rv?.fileSize ?? 0
            let dt = rv?.contentModificationDate ?? .distantPast
            entries.append((u, sz, dt))
            total += sz
        }
        guard total > maxBytes else { return }
        for e in entries.sorted(by: { $0.mtime < $1.mtime }) {
            try? fm.removeItem(at: e.url)
            total -= e.size
            if total <= maxBytes { break }
        }
    }

    /// Hardware-accelerated FIPS 180-4 SHA-256 hex digest via `AemiDigest`.
    public static func sha256Hex(_ message: [UInt8]) -> String {
        ContentDigest.sha256Hex(message)
    }
}
