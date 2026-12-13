public import AlIR
public import Foundation

/// Content-addressed binary cache deduplicating compiled GPU (`AGX`) and ANE (`HWX`) slices by
/// `(semanticHash, machineCodeClass, osBuild)`. Portable AIR `.metallib` and MIL `program(1.3)` remain
/// canonical truth; OS updates invalidate cached slices cleanly via `osBuild`.
public struct TargetArtifactCache: Sendable {
    public struct Key: Sendable, Equatable, Hashable {
        public let semanticHash: String
        public let machineCodeClass: String
        public let osBuild: String

        public init(semanticHash: String, machineCodeClass: String, osBuild: String) {
            self.semanticHash = semanticHash
            self.machineCodeClass = machineCodeClass
            self.osBuild = osBuild
        }
    }

    public struct Stats: Sendable, Equatable {
        public var hits: Int = 0
        public var misses: Int = 0
        public var uniqueEntries: Int = 0
    }

    private var store: [Key: Data] = [:]
    public private(set) var stats = Stats()

    public init() {}

    /// Resolves a deduplicated cache key for a GPU architecture (`24 parts -> 6 classes`).
    public static func gpuKey(
        for fn: AlIRFunction,
        arch: String,
        osBuild: String = currentOSBuild()
    ) -> Key {
        let profile = TargetProfile.forGPU(arch)
        return Key(semanticHash: fn.semanticHashHex(), machineCodeClass: profile.machineCodeClass, osBuild: osBuild)
    }

    /// Resolves a deduplicated cache key for an ANE architecture (`33 parts -> 10 HWX classes + legacy`).
    public static func aneKey(
        for fn: AlIRFunction,
        arch: String,
        osBuild: String = currentOSBuild()
    ) -> Key {
        let resolved = ANEArchitecture.named(arch) ?? .defaultMac
        let cls = resolved.hwxSubtype.map { String(format: "ane-sub-0x%02x", $0) } ?? "ane-legacy-mil"
        return Key(semanticHash: fn.semanticHashHex(), machineCodeClass: cls, osBuild: osBuild)
    }

    public mutating func lookupOrInsert(_ key: Key, build: () throws -> Data) rethrows -> Data {
        if let cached = store[key] {
            stats.hits += 1
            return cached
        }
        stats.misses += 1
        let data = try build()
        store[key] = data
        stats.uniqueEntries = store.count
        return data
    }

    public static func currentOSBuild() -> String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }
}
