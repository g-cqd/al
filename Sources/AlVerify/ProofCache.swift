internal import Foundation

/// Content-addressed in-memory proof cache keyed by FNV-1a SMT-LIB script hash.
/// Eliminates redundant `FormalSAT` bit-blasting for unchanged obligations across incremental runs.
public final class ProofCache: @unchecked Sendable {
    public static let shared = ProofCache()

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

    public var stats: (hits: Int, misses: Int, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (hits, misses, entries.count)
    }
}
