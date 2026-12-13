internal import Foundation

/// Typed I/O & serialization error for `AlVerify` reports and `ProofCache` persistence.
public struct VerificationIOError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Content-addressed in-memory + disk-persisted proof cache keyed by FIPS 180-4 SHA-256 SMT-LIB / TLA+ digest.
/// Eliminates redundant `FormalSAT` / `AemiFormal.Symbolic` IC3 solving across incremental builds.
public final class ProofCache: @unchecked Sendable {
    public static let shared = ProofCache()
    /// Version stamp folded into every proof cache key so encoder/solver upgrades never serve stale proofs.
    public static let schemaVersion = "al-verify-v7|formalsat-qf_abv64-slice-tnum-havoc-paths-rup-sha256"

    private static let sha256K: [UInt32] = [
        0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1, 0x923f_82a4, 0xab1c_5ed5,
        0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3, 0x72be_5d74, 0x80de_b1fe, 0x9bdc_06a7, 0xc19b_f174,
        0xe49b_69c1, 0xefbe_4786, 0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f, 0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da,
        0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7, 0xc6e0_0bf3, 0xd5a7_9147, 0x06ca_6351, 0x1429_2967,
        0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc, 0x5338_0d13, 0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85,
        0xa2bf_e8a1, 0xa81a_664b, 0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070,
        0x19a4_c116, 0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a, 0x5b9c_ca4f, 0x682e_6ff3,
        0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208, 0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7, 0xc671_78f2
    ]

    private let lock = NSLock()
    private var entries: [String: VerificationStatus] = [:]
    private var hits: Int = 0
    private var misses: Int = 0

    private init() {}

    /// Pure-Swift FIPS 180-4 SHA-256 hex digest (collision-resistant cryptographic cache keys).
    public static func sha256Hex(_ text: String) -> String {
        var bytes = Array(text.utf8)
        let bitLen = UInt64(bytes.count) &* 8
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((bitLen >> shift) & 0xff))
        }

        var h0: UInt32 = 0x6a09_e667
        var h1: UInt32 = 0xbb67_ae85
        var h2: UInt32 = 0x3c6e_f372
        var h3: UInt32 = 0xa54f_f53a
        var h4: UInt32 = 0x510e_527f
        var h5: UInt32 = 0x9b05_688c
        var h6: UInt32 = 0x1f83_d9ab
        var h7: UInt32 = 0x5be0_cd19

        var w = [UInt32](repeating: 0, count: 64)
        for chunkStart in stride(from: 0, to: bytes.count, by: 64) {
            for i in 0 ..< 16 {
                let j = chunkStart + i * 4
                w[i] =
                    (UInt32(bytes[j]) << 24) | (UInt32(bytes[j + 1]) << 16)
                    | (UInt32(bytes[j + 2]) << 8) | UInt32(bytes[j + 3])
            }
            for i in 16 ..< 64 {
                let s0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h0
            var b = h1
            var c = h2
            var d = h3
            var e = h4
            var f = h5
            var g = h6
            var h = h7
            for i in 0 ..< 64 {
                let s1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let t1 = h &+ s1 &+ ch &+ sha256K[i] &+ w[i]
                let s0 = ror(a, 2) ^ ror(a, 13) ^ ror(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                h = g
                g = f
                f = e
                e = d &+ t1
                d = c
                c = b
                b = a
                a = t1 &+ t2
            }
            h0 &+= a
            h1 &+= b
            h2 &+= c
            h3 &+= d
            h4 &+= e
            h5 &+= f
            h6 &+= g
            h7 &+= h
        }
        return [h0, h1, h2, h3, h4, h5, h6, h7].map { String(format: "%08x", $0) }.joined()
    }

    private static func ror(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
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
            let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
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

    /// Atomically persists all proven obligations to disk (e.g. `~/.cache/al/proofs.json`).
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
            let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys, .prettyPrinted])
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
