/// Compile-time target platform & deployment facts shared across `AlParse`, `AlCheck`, `AlVerify`,
/// `AlEmitLLVM`, `AlLink`, and `AlPackage` (Slice S5 / S3 interface).
///
/// Rule 5 & 8 (`docs/architecture/static-config-docs-4-pass-research.md` §4.1b):
/// - Version comparisons ALWAYS name an OS (`isAtLeast(os:version:)`) and evaluate to `false` on any
///   other OS; bare version numbers are never compared across operating systems.
/// - `cacheKey` encodes the full target valuation so proof caches & receipts cannot alias across targets.
public struct TargetFacts: Sendable, Equatable, Hashable {
    public enum OperatingSystem: String, Sendable, Equatable, Hashable, CaseIterable {
        case macOS = "macos"
        case iOS = "ios"
        case linux = "linux"
        case wasm = "wasm"

        /// Parses a case-insensitive OS identifier (`macos`, `ios`, `linux`, `wasm`).
        public static func parse(_ raw: String) -> OperatingSystem? {
            switch raw.lowercased() {
                case "macos", "macosx", "darwin": return .macOS
                case "ios": return .iOS
                case "linux": return .linux
                case "wasm", "wasm32": return .wasm
                default: return nil
            }
        }
    }

    public enum Architecture: String, Sendable, Equatable, Hashable, CaseIterable {
        case arm64
        case x86_64
        case wasm32

        public var pointerBits: UInt8 {
            self == .wasm32 ? 32 : 64
        }
    }

    public enum Environment: String, Sendable, Equatable, Hashable, CaseIterable {
        case device
        case simulator
    }

    /// Semantic `major.minor.patch` deployment version (`<= 65535` per component for exact 48-bit packing).
    public struct OSVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
        public let major: UInt16
        public let minor: UInt16
        public let patch: UInt16

        public init(major: UInt16, minor: UInt16 = 0, patch: UInt16 = 0) {
            self.major = major
            self.minor = minor
            self.patch = patch
        }

        /// Parses `major`, `major.minor`, or `major.minor.patch` (strictly ASCII digits, no signs/spaces).
        public static func parse(_ raw: String) -> OSVersion? {
            let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
            guard (1 ... 3).contains(parts.count) else { return nil }
            var nums: [UInt16] = []
            nums.reserveCapacity(3)
            for p in parts {
                guard !p.isEmpty, p.allSatisfy({ $0 >= "0" && $0 <= "9" }),
                    let v = UInt16(p)
                else { return nil }
                nums.append(v)
            }
            return OSVersion(
                major: nums[0],
                minor: nums.count > 1 ? nums[1] : 0,
                patch: nums.count > 2 ? nums[2] : 0
            )
        }

        /// Monotonic packed 48-bit integer `(major << 32) | (minor << 16) | patch`, matching
        /// the runtime `OS.version` helper (`@__al_os_version_packed`).
        public var packedU64: UInt64 {
            (UInt64(major) << 32) | (UInt64(minor) << 16) | UInt64(patch)
        }

        public var description: String {
            "\(major).\(minor).\(patch)"
        }

        /// Apple LLVM target triple version string (`major.minor` when `patch == 0`, else `major.minor.patch`).
        public var tripleString: String {
            patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
        }

        public static func < (lhs: OSVersion, rhs: OSVersion) -> Bool {
            lhs.packedU64 < rhs.packedU64
        }
    }

    public let os: OperatingSystem
    public let arch: Architecture
    public let environment: Environment
    public let minimumOS: OSVersion
    public let isDebug: Bool

    public var pointerBits: UInt8 { arch.pointerBits }

    /// Default minimum deployment target when neither `--min-os` nor `al.toml` specifies one.
    public static func defaultMinimumOS(for os: OperatingSystem) -> OSVersion {
        switch os {
            case .macOS: return OSVersion(major: 15, minor: 0, patch: 0)
            case .iOS: return OSVersion(major: 18, minor: 0, patch: 0)
            case .linux, .wasm: return OSVersion(major: 0, minor: 0, patch: 0)
        }
    }

    public init(
        os: OperatingSystem,
        arch: Architecture,
        environment: Environment = .device,
        minimumOS: OSVersion? = nil,
        isDebug: Bool = false
    ) {
        self.os = os
        self.arch = arch
        self.environment = environment
        self.minimumOS = minimumOS ?? Self.defaultMinimumOS(for: os)
        self.isDebug = isDebug
    }

    /// Host compiler target facts (`macOS arm64` on Apple Silicon, `linux x86_64` on Linux x64, etc.).
    public static var host: TargetFacts {
        #if os(Linux)
            #if arch(arm64)
                return TargetFacts(os: .linux, arch: .arm64)
            #else
                return TargetFacts(os: .linux, arch: .x86_64)
            #endif
        #else
            #if arch(x86_64)
                return TargetFacts(os: .macOS, arch: .x86_64)
            #else
                return TargetFacts(os: .macOS, arch: .arm64)
            #endif
        #endif
    }

    /// Parses a CLI `--min-os <os>=<major>[.<minor>[.<patch>]]` specification (e.g. `macos=15.0`, `ios=18.2`).
    public static func parseMinOSFlag(_ raw: String) -> (os: OperatingSystem, version: OSVersion)? {
        let parts = raw.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
            let os = OperatingSystem.parse(String(parts[0])),
            let ver = OSVersion.parse(String(parts[1]))
        else { return nil }
        return (os, ver)
    }

    /// Returns a copy with `minimumOS` updated if `os == self.os` (otherwise returns `self` unchanged).
    public func withMinimumOS(_ version: OSVersion, for targetOS: OperatingSystem) -> TargetFacts {
        guard targetOS == os else { return self }
        return TargetFacts(
            os: os,
            arch: arch,
            environment: environment,
            minimumOS: version,
            isDebug: isDebug
        )
    }

    /// Rule 5: returns `true` iff `self.os == requiredOS && self.minimumOS >= version`.
    /// Always `false` on any other operating system.
    public func isAtLeast(os requiredOS: OperatingSystem, version: OSVersion) -> Bool {
        self.os == requiredOS && self.minimumOS >= version
    }

    /// Returns `true` when a symbol requiring `(requiredOS, requiredVersion)` must be emitted as an
    /// `extern_weak` symbol on this target (Rule 7: available above the deployment minimum on the same OS).
    public func requiresWeakImport(for requiredOS: OperatingSystem, introducedIn requiredVersion: OSVersion) -> Bool {
        self.os == requiredOS && requiredVersion > self.minimumOS
    }

    /// Canonical LLVM target triple reflecting `os`, `arch`, `environment`, and `minimumOS`.
    public var llvmTriple: String {
        switch os {
            case .macOS:
                let archStr = arch == .x86_64 ? "x86_64" : "arm64"
                return "\(archStr)-apple-macosx\(minimumOS.tripleString)"
            case .iOS:
                let archStr = arch == .x86_64 ? "x86_64" : "arm64"
                let sim = environment == .simulator ? "-simulator" : ""
                return "\(archStr)-apple-ios\(minimumOS.tripleString)\(sim)"
            case .linux:
                let archStr = arch == .arm64 ? "aarch64" : "x86_64"
                return "\(archStr)-unknown-linux-gnu"
            case .wasm:
                return "wasm32-unknown-unknown"
        }
    }

    /// Canonical list of all supported compilation targets checked by `al check --all-targets`.
    public static let allSupportedTargets: [TargetFacts] = [
        TargetFacts(os: .macOS, arch: .arm64, environment: .device),
        TargetFacts(os: .iOS, arch: .arm64, environment: .device),
        TargetFacts(os: .iOS, arch: .arm64, environment: .simulator),
        TargetFacts(os: .linux, arch: .x86_64, environment: .device)
    ]

    /// Concise human-readable label for diagnostics (`macos/arm64`, `ios/arm64-simulator`, `linux/x86_64`).
    public var displayLabel: String {
        let envSuffix = environment == .simulator ? "-simulator" : ""
        return "\(os.rawValue)/\(arch.rawValue)\(envSuffix)"
    }

    /// Deterministic target-valuation key included in proof-cache entries and verification receipts (Rule 8).
    public var cacheKey: String {
        "\(os.rawValue)-\(arch.rawValue)-\(environment.rawValue)-\(minimumOS)-\(isDebug ? "debug" : "release")"
    }
}
