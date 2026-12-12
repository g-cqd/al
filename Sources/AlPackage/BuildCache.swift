internal import Foundation

/// Content-addressed build & proof receipt cache (`.al-cache/`).
///
/// Keys every compiled module artifact & verification proof by a deterministic 128-bit content
/// hash of `(source, target, policy, dependencyHashes)` — eliminating redundant SMT proving
/// and recompilation across workspaces!
public struct BuildCache: Sendable {
    public let directoryPath: String

    public init(directoryPath: String) {
        self.directoryPath = directoryPath
    }

    public static func contentKey(
        source: String,
        target: String,
        policy: String,
        dependencyHashes: [String]
    ) -> String {
        let payload = "\(target)|\(policy)|\(dependencyHashes.joined(separator: ","))|\(source)"
        return hash128Hex(payload)
    }

    public func lookup(key: String) -> [UInt8]? {
        let path = URL(fileURLWithPath: directoryPath).appendingPathComponent("\(key).bin")
        guard let data = try? Data(contentsOf: path) else { return nil }
        return Array(data)
    }

    public func store(key: String, artifact: [UInt8]) throws(PackageError) {
        let dirURL = URL(fileURLWithPath: directoryPath)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let path = dirURL.appendingPathComponent("\(key).bin")
            try Data(artifact).write(to: path)
        } catch {
            throw PackageError("failed writing build cache entry '\(key)': \(error)")
        }
    }

    private static func hash128Hex(_ text: String) -> String {
        var h1: UInt64 = 0xcbf2_9ce4_8422_2325
        var h2: UInt64 = 0x8422_2325_cbf2_9ce4
        for byte in text.utf8 {
            h1 ^= UInt64(byte)
            h1 &*= 0x100_0000_01b3
            h2 ^= UInt64(byte) &* 31
            h2 &*= 0x100_0000_01b3
        }
        return hex16(h1) + hex16(h2)
    }

    private static func hex16(_ v: UInt64) -> String {
        let s = String(v, radix: 16, uppercase: false)
        return s.count >= 16 ? s : String(repeating: "0", count: 16 - s.count) + s
    }
}
