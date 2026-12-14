internal import AemiDigest
internal import AemiJSON
internal import Foundation

/// Typed I/O & serialization error for `AlVerify` reports and `ProofCache` persistence.
public struct VerificationIOError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Content-addressed in-memory + disk-persisted proof cache keyed by `AemiDigest` SHA-256 SMT-LIB / TLA+ digest
/// and serialized via `AemiJSON`. Eliminates redundant `FormalSAT` / `AemiFormal.Symbolic` IC3 solving across builds.
public final class ProofCache: @unchecked Sendable {
    public static let shared = ProofCache()
    /// Version stamp folded into every proof cache key so encoder/solver upgrades never serve stale proofs.
    public static let schemaVersion = "al-verify-v8|formalsat-qf_abv64-slice-tnum-havoc-paths-rup-sha256-tseitin"

    private let lock = NSLock()
    private var entries: [String: VerificationStatus] = [:]
    private var hits: Int = 0
    private var misses: Int = 0

    /// A separate cache (tests and tools that must not share state with the process-wide one).
    public init() {}

    /// Hardware-accelerated FIPS 180-4 SHA-256 hex digest via `AemiDigest`.
    public static func sha256Hex(_ text: String) -> String {
        ContentDigest.sha256Hex(Array(text.utf8))
    }

    public func lookup(_ key: String) -> VerificationStatus? {
        lock.lock()
        defer { lock.unlock() }
        if let found = entries[key] {
            hits += 1
            return found
        }
        misses += 1
        return nil
    }

    public func store(_ status: VerificationStatus, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        entries[key] = status
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        hits = 0
        misses = 0
    }

    /// Loads previously proven obligations from a disk JSON cache (e.g. `~/.cache/al/proofs.json`).
    @discardableResult
    public func load(fromPath path: String) -> Int {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let dict = try? AemiJSON.JSONDecoder().decode([String: String].self, from: data)
        else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        var loaded = 0
        for (key, value) in dict where value == "proven" && key.hasPrefix(Self.schemaVersion) {
            entries[key] = .proven
            loaded += 1
        }
        return loaded
    }

    /// Atomically persists all proven obligations to disk (e.g. `~/.cache/al/proofs.json`) via `AemiJSON`.
    public func save(toPath path: String) throws(VerificationIOError) {
        let snapshot: [String: String] = lock.withLock {
            var out: [String: String] = [:]
            for (k, v) in entries where v == .proven {
                out[k] = "proven"
            }
            return out
        }
        let url = URL(fileURLWithPath: path)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            var encoder = AemiJSON.JSONEncoder()
            encoder.prettyPrinted = true
            encoder.options.keyOrder = .sorted
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            throw VerificationIOError("failed saving proof cache to '\(path)': \(error)")
        }
    }

    public var stats: (hits: Int, misses: Int, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (hits, misses, entries.count)
    }
}
