internal import AlVerify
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

    private static let envelopeMagic: [UInt8] = Array("ALBC1\0\0\0".utf8)
    private static let envelopeHeaderSize = 8 + 64

    private static func isSafeKey(_ key: String) -> Bool {
        !key.isEmpty && key.utf8.allSatisfy(AlPackageContracts.isSafeCacheKeyByte)
    }

    private static func envelopeDigest(key: String, artifact: [UInt8]) -> [UInt8] {
        var msg = Array(key.utf8)
        msg.append(0)
        msg.append(contentsOf: artifact)
        return Array(sha256Hex(msg).utf8)
    }

    private static func wrapEnvelope(key: String, payload: [UInt8]) -> [UInt8] {
        var envelope: [UInt8] = []
        envelope.reserveCapacity(Self.envelopeHeaderSize + payload.count)
        envelope.append(contentsOf: Self.envelopeMagic)
        envelope.append(contentsOf: Self.envelopeDigest(key: key, artifact: payload))
        envelope.append(contentsOf: payload)
        return envelope
    }

    private static func unwrapEnvelope(key: String, data: Data) -> [UInt8]? {
        guard AlPackageContracts.isValidCacheEnvelopeLength(data.count) else { return nil }
        let raw = Array(data)
        guard Array(raw[0 ..< 8]) == Self.envelopeMagic else { return nil }
        let storedDigest = Array(raw[8 ..< Self.envelopeHeaderSize])
        let payload = Array(raw[Self.envelopeHeaderSize...])
        let expectedDigest = Self.envelopeDigest(key: key, artifact: payload)
        // Constant-time digest comparison to reject tampered or key-substituted cache artifacts.
        var diff: UInt8 = 0
        for i in 0 ..< 64 { diff |= storedDigest[i] ^ expectedDigest[i] }
        return diff == 0 ? payload : nil
    }

    public func lookup(key: String) -> [UInt8]? {
        guard Self.isSafeKey(key) else { return nil }
        let path = URL(fileURLWithPath: directoryPath).appendingPathComponent("\(key).bin")
        guard let data = try? Data(contentsOf: path),
            let payload = Self.unwrapEnvelope(key: key, data: data)
        else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path.path)
        return payload
    }

    public func lookupInterface(key: String) -> AlModInterface? {
        guard Self.isSafeKey(key) else { return nil }
        let path = URL(fileURLWithPath: directoryPath).appendingPathComponent("\(key).almod")
        guard let data = try? Data(contentsOf: path),
            let payload = Self.unwrapEnvelope(key: "almod:\(key)", data: data)
        else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path.path)
        return try? AlModInterface.decodeJSON(Data(payload))
    }

    public func storeInterface(key: String, interface: AlModInterface, maxCacheBytes: Int = 50 * 1024 * 1024) {
        guard Self.isSafeKey(key) else { return }
        let dirURL = URL(fileURLWithPath: directoryPath)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        if let rawData = try? interface.encodeJSON() {
            let envelope = Self.wrapEnvelope(key: "almod:\(key)", payload: Array(rawData))
            let path = dirURL.appendingPathComponent("\(key).almod")
            try? Data(envelope).write(to: path, options: .atomic)
            prune(maxBytes: maxCacheBytes)
        }
    }

    public func store(key: String, artifact: [UInt8], maxCacheBytes: Int = 50 * 1024 * 1024) throws(PackageError) {
        guard Self.isSafeKey(key) else {
            throw PackageError("invalid build cache key '\(key)'")
        }
        let dirURL = URL(fileURLWithPath: directoryPath)
        let envelope = Self.wrapEnvelope(key: key, payload: artifact)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let path = dirURL.appendingPathComponent("\(key).bin")
            try Data(envelope).write(to: path, options: .atomic)
        } catch {
            throw PackageError("failed writing build cache entry '\(key)': \(error)")
        }
        prune(maxBytes: maxCacheBytes)
    }

    /// Evicts oldest `.bin` and `.almod` cache entries (by modification time) whenever total cached payload size exceeds `maxBytes`.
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
        for u in urls where u.pathExtension == "bin" || u.pathExtension == "almod" {
            let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let rawSize = rv?.fileSize ?? 0
            let sz = max(0, rawSize - Self.envelopeHeaderSize)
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

    /// FIPS 180-4 SHA-256 hex digest via FormalSAT-proven pure-`al` `CAlBootstrap.al_sha256_hex`.
    public static func sha256Hex(_ message: [UInt8]) -> String {
        ProofCache.sha256Hex(message)
    }
}
