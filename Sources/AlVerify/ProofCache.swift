internal import Foundation

/// Content-addressed in-memory + disk-persisted proof cache keyed by FNV-1a SMT-LIB / TLA+ hash.
/// Eliminates redundant `FormalSAT` / `AemiFormal.Symbolic` IC3 solving across incremental builds.
public final class ProofCache: @unchecked Sendable {
    public static let shared = ProofCache()
    /// Version stamp folded into every proof cache key so encoder/solver upgrades never serve stale proofs.
    public static let schemaVersion = "al-verify-v6|formalsat-qf_abv64-slice-tnum-havoc-paths"

    private let lock = NSLock()
    private var entries: [String: VerificationStatus] = [:]
    private var hits: Int = 0
    private var misses: Int = 0

    private init() {}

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

    /// Loads previously proven obligations from a disk JSON cache (e.g. `.al-cache/proofs.json`).
    @discardableResult
    public func load(fromPath path: String) -> Int {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
        else { return 0 }
        lock.lock()
        defer { lock.unlock() }
        var loaded = 0
        for (key, value) in dict where value == "proven" {
            entries[key] = .proven
            loaded += 1
        }
        return loaded
    }

    /// Atomically persists all proven obligations to disk (e.g. `.al-cache/proofs.json`).
    public func save(toPath path: String) throws {
        let snapshot: [String: String] = lock.withLock {
            var out: [String: String] = [:]
            for (k, v) in entries where v == .proven {
                out[k] = "proven"
            }
            return out
        }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys, .prettyPrinted])
        try data.write(to: url, options: .atomic)
    }

    public var stats: (hits: Int, misses: Int, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (hits, misses, entries.count)
    }
}
