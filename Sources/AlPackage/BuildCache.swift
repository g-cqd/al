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

    /// Pure-Swift FIPS 180-4 SHA-256 (cross-platform macOS & Linux, zero external crypto deps).
    public static func sha256Hex(_ message: [UInt8]) -> String {
        let k: [UInt32] = [
            0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1, 0x923f_82a4, 0xab1c_5ed5,
            0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3, 0x72be_5d74, 0x80de_b1fe, 0x9bdc_06a7, 0xc19b_f174,
            0xe49b_69c1, 0xefbe_4786, 0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f, 0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da,
            0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7, 0xc6e0_0bf3, 0xd5a7_9147, 0x06ca_6351, 0x1429_2967,
            0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc, 0x5338_0d13, 0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85,
            0xa2bf_e8a1, 0xa81a_664b, 0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070,
            0x19a4_c116, 0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a, 0x5b9c_ca4f, 0x682e_6ff3,
            0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208, 0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7, 0xc671_78f2
        ]
        var h: [UInt32] = [
            0x6a09_e667, 0xbb67_ae85, 0x3c6e_f372, 0xa54f_f53a,
            0x510e_527f, 0x9b05_688c, 0x1f83_d9ab, 0x5be0_cd19
        ]
        var padded = message
        let bitLen = UInt64(message.count) &* 8
        padded.append(0x80)
        while padded.count % 64 != 56 { padded.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            padded.append(UInt8((bitLen >> UInt64(shift)) & 0xFF))
        }
        var w = [UInt32](repeating: 0, count: 64)
        for chunkStart in stride(from: 0, to: padded.count, by: 64) {
            for i in 0 ..< 16 {
                let j = chunkStart + i * 4
                w[i] =
                    (UInt32(padded[j]) << 24) | (UInt32(padded[j + 1]) << 16)
                    | (UInt32(padded[j + 2]) << 8) | UInt32(padded[j + 3])
            }
            for i in 16 ..< 64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0]
            var b = h[1]
            var c = h[2]
            var d = h[3]
            var e = h[4]
            var f = h[5]
            var g = h[6]
            var hh = h[7]
            for i in 0 ..< 64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g
                g = f
                f = e
                e = d &+ t1
                d = c
                c = b
                b = a
                a = t1 &+ t2
            }
            h[0] &+= a
            h[1] &+= b
            h[2] &+= c
            h[3] &+= d
            h[4] &+= e
            h[5] &+= f
            h[6] &+= g
            h[7] &+= hh
        }
        return h.map { hex8($0) }.joined()
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
    }

    private static func hex8(_ v: UInt32) -> String {
        let s = String(v, radix: 16, uppercase: false)
        return s.count >= 8 ? s : String(repeating: "0", count: 8 - s.count) + s
    }
}
