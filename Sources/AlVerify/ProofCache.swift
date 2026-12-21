internal import AemiJSON
internal import CAlBootstrap
internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#elseif canImport(Musl)
    internal import Musl
#endif

/// Typed I/O & serialization error for `AlVerify` reports and `ProofCache` persistence.
public struct VerificationIOError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Content-addressed in-memory + disk-persisted proof cache keyed by pure-`al` `CAlBootstrap` SHA-256 SMT-LIB digest
/// and serialized via `AemiJSON` inside a versioned SHA-256 integrity envelope with LRU capping and `flock` merge-on-save.
public final class ProofCache: @unchecked Sendable {
    public static let shared = ProofCache()
    /// Version stamp folded into every proof cache key so encoder/solver upgrades never serve stale proofs.
    public static let schemaVersion = "al-verify-v10|formalsat-qf_abv64-slice-tnum-signed-termgraph-rup-sha256"
    /// Integrity envelope version for on-disk `proofs.json` files.
    public static let envelopeVersion = 3
    /// Maximum number of cached proof entries persisted on disk (LRU-capped by access order).
    public static let maxDiskEntries = 16_384

    private struct DiskEnvelope: Codable {
        let version: Int
        let schema: String
        let buildStamp: String
        let digest: String
        let entries: [String]
    }

    private let lock = NSLock()
    private var enabled: Bool = true
    private var entries: [String: VerificationStatus] = [:]
    private var accessOrder: [String: UInt64] = [:]
    private var accessCounter: UInt64 = 0
    private var hits: Int = 0
    private var misses: Int = 0

    /// Controls whether in-process proof and function-receipt caching are active (`false` under `--no-proof-cache`).
    public var isEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return enabled
        }
        set {
            lock.lock()
            enabled = newValue
            lock.unlock()
        }
    }

    /// A separate cache (tests and tools that must not share state with the process-wide one).
    public init() {}

    /// FIPS 180-4 SHA-256 lowercase hex digest backed directly by FormalSAT-proven pure-`al`
    /// `bootstrap/crypto/sha256.al` (`CAlBootstrap.al_sha256_hex`). Zero `AemiDigest` dependency.
    public static func sha256Hex(_ bytes: [UInt8]) -> String {
        var hex = [UInt8](repeating: 0, count: 64)
        var input = bytes.isEmpty ? [UInt8(0)] : bytes
        input.withUnsafeMutableBufferPointer { inPtr in
            hex.withUnsafeMutableBufferPointer { outPtr in
                let inSpan = al_span_u8(ptr: inPtr.baseAddress, count: bytes.count)
                let outSpan = al_span_u8(ptr: outPtr.baseAddress, count: 64)
                al_sha256_hex(inSpan, bytes.count, outSpan)
            }
        }
        return String(decoding: hex, as: UTF8.self)
    }

    /// FIPS 180-4 SHA-256 lowercase hex digest of UTF-8 text via pure-`al` `CAlBootstrap.al_sha256_hex`.
    public static func sha256Hex(_ text: String) -> String {
        sha256Hex(Array(text.utf8))
    }

    private static func envelopeDigest(version: Int, schema: String, buildStamp: String, keys: [String]) -> String {
        var payload = "ALPC\(version)\0\(schema)\0\(buildStamp)\0"
        for k in keys {
            payload += k
            payload += "\0"
        }
        return sha256Hex(payload)
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let lhs = Array(a.utf8)
        let rhs = Array(b.utf8)
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for i in 0 ..< lhs.count { diff |= lhs[i] ^ rhs[i] }
        return diff == 0
    }

    private static func isValidProvenKey(_ key: String) -> Bool {
        // Never allow RUP-certified mode keys to be restored from disk cache (F1).
        key.hasPrefix(schemaVersion) && !key.contains("::rup::")
    }

    public func lookup(_ key: String) -> VerificationStatus? {
        lock.lock()
        defer { lock.unlock() }
        guard enabled else {
            misses += 1
            return nil
        }
        if let found = entries[key] {
            hits += 1
            accessCounter &+= 1
            accessOrder[key] = accessCounter
            return found
        }
        misses += 1
        return nil
    }

    public func store(_ status: VerificationStatus, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        guard enabled else { return }
        entries[key] = status
        accessCounter &+= 1
        accessOrder[key] = accessCounter
    }

    public func clear() {
        lock.lock()
        entries.removeAll()
        accessOrder.removeAll()
        accessCounter = 0
        hits = 0
        misses = 0
        lock.unlock()
        Verifier.FnReceiptCache.shared.clear()
    }

    /// Loads previously proven obligations from a verified disk JSON cache envelope (e.g. `~/.cache/al/proofs.json`).
    /// Rejects legacy, tampered, corrupt, or cross-build files whose stamp or SHA-256 envelope digest does not match.
    @discardableResult
    public func load(fromPath path: String, buildStamp: String = ProofCache.currentBuildStamp) -> Int {
        guard let keys = Self.decodeVerifiedKeys(fromPath: path, buildStamp: buildStamp) else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        var loaded = 0
        for key in keys where Self.isValidProvenKey(key) {
            entries[key] = .proven
            accessCounter &+= 1
            accessOrder[key] = accessCounter
            loaded += 1
        }
        return loaded
    }

    private static func isSymbolicLink(atPath path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    private static func decodeVerifiedKeys(fromPath path: String, buildStamp: String) -> [String]? {
        guard !isSymbolicLink(atPath: path) else { return nil }
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.readToEnd(),
            let env = try? AemiJSON.JSONDecoder().decode(DiskEnvelope.self, from: data),
            env.version == envelopeVersion,
            env.schema == schemaVersion,
            constantTimeEqual(env.buildStamp, buildStamp)
        else { return nil }
        let expected = envelopeDigest(
            version: env.version,
            schema: env.schema,
            buildStamp: env.buildStamp,
            keys: env.entries
        )
        guard constantTimeEqual(env.digest, expected) else { return nil }
        return env.entries
    }

    /// Atomically merges and persists proven non-RUP obligations to disk under an exclusive `flock`,
    /// wrapped in a build-stamped SHA-256 integrity envelope (`0600` `O_EXCL` temp + `fsync` + `rename`).
    public func save(
        toPath path: String,
        maxEntries: Int = ProofCache.maxDiskEntries,
        buildStamp: String = ProofCache.currentBuildStamp
    ) throws(VerificationIOError) {
        guard !Self.isSymbolicLink(atPath: path) else {
            throw VerificationIOError("refusing to write proof cache through symlink '\(path)'")
        }
        let localSnapshot: [(key: String, rank: UInt64)] = lock.withLock {
            var out: [(String, UInt64)] = []
            out.reserveCapacity(entries.count)
            for (k, v) in entries where v == .proven && Self.isValidProvenKey(k) {
                out.append((k, accessOrder[k] ?? 0))
            }
            return out
        }
        let url = URL(fileURLWithPath: path)
        let dirURL = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: dirURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw VerificationIOError("failed creating proof cache directory for '\(path)': \(error)")
        }
        let lockPath = path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw VerificationIOError("refusing to open proof cache lockfile '\(lockPath)' (errno=\(errno))")
        }
        _ = flock(fd, LOCK_EX)
        defer {
            _ = flock(fd, LOCK_UN)
            close(fd)
        }
        // Merge with existing verified disk entries from the same build stamp only.
        var merged: [String: UInt64] = [:]
        if let existing = Self.decodeVerifiedKeys(fromPath: path, buildStamp: buildStamp) {
            for (idx, k) in existing.enumerated() where Self.isValidProvenKey(k) {
                merged[k] = UInt64(idx + 1)
            }
        }
        let offset = UInt64(merged.count + 1)
        for (k, rank) in localSnapshot {
            merged[k] = offset &+ rank
        }
        let cap = max(1, maxEntries)
        let retained: [String]
        if merged.count > cap {
            retained =
                merged.sorted {
                    if $0.value != $1.value { return $0.value > $1.value }
                    return $0.key < $1.key
                }
                .prefix(cap)
                .map(\.key)
                .sorted()
        } else {
            retained = merged.keys.sorted()
        }
        let digest = Self.envelopeDigest(
            version: Self.envelopeVersion,
            schema: Self.schemaVersion,
            buildStamp: buildStamp,
            keys: retained
        )
        let envelope = DiskEnvelope(
            version: Self.envelopeVersion,
            schema: Self.schemaVersion,
            buildStamp: buildStamp,
            digest: digest,
            entries: retained
        )
        let data: Data
        do {
            var encoder = AemiJSON.JSONEncoder()
            encoder.prettyPrinted = false
            encoder.options.keyOrder = .sorted
            data = try encoder.encode(envelope)
        } catch {
            throw VerificationIOError("failed encoding proof cache for '\(path)': \(error)")
        }
        try Self.writeAtomically(data, toPath: path)
    }

    public var stats: (hits: Int, misses: Int, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (hits, misses, entries.count)
    }
}
