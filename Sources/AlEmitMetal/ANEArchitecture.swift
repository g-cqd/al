/// MIL opset version targeted by `ANEMILEmitter` (`func main<opset>(...)`).
public enum ANEMILOpset: String, Sendable, Equatable, Hashable, Comparable {
    case ios15
    case ios16
    case ios17
    case ios18
    case ios19

    private var order: Int {
        switch self {
            case .ios15: return 15
            case .ios16: return 16
            case .ios17: return 17
            case .ios18: return 18
            case .ios19: return 19
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.order < rhs.order }
}

/// Complete Apple Neural Engine hardware ISA lineage from A11 (2017) through M6 / A20 / Watch S11+ (2026+).
public enum ANEISAGeneration: String, Sendable, Equatable, Hashable {
    case legacyA11 = "ane-h10-a11"
    case legacyA12 = "ane-h11-a12"
    case legacyA13 = "ane-h12-a13"
    case watchM10 = "ane-m10"
    case gen13 = "ane-h13"
    case gen14 = "ane-h14"
    case gen15 = "ane-h15"
    case gen16 = "ane-h16"
    case watchM11 = "ane-m11"
    case gen17 = "ane-h17"
    case gen18Phone = "ane-h18"
    case gen18Mac19 = "ane-h18g-h19"
    case watchM12 = "ane-m12"
    case unknown

    public static func classify(hwxSubtype: UInt32) -> Self {
        switch hwxSubtype {
            case 0x00: return .watchM10
            case 0x04: return .gen13
            case 0x05: return .gen14
            case 0x06: return .gen15
            case 0x07: return .gen16
            case 0x08: return .watchM11
            case 0x09: return .gen17
            case 0x0a: return .gen18Phone
            case 0x0b: return .gen18Mac19
            case 0x11: return .watchM12
            default: return .unknown
        }
    }
}

/// Hardware specification for a single Apple Neural Engine target across the entire 2017–2026+ lineup.
public struct ANEArchitecture: Sendable, Equatable, Hashable {
    public let name: String
    public let canonicalTarget: String
    public let hwxSubtype: UInt32?
    public let isaGeneration: ANEISAGeneration
    public let cores: Int
    public let recommendedOpset: ANEMILOpset
    public let supportsNativeSiLU: Bool
    public let supportsNativeINT8: Bool
    public let supportsNativeINT4: Bool
    public let supportsDirectPrecompiledHWX: Bool

    /// Whether `ANECompiler.framework`'s `ANECCompile` compiles offline `0xBEEFFACE` HWX for this target.
    public var supportsOfflineANECCompile: Bool { hwxSubtype != nil }

    public static let defaultMac = Self.named("h15g")!

    private static func legacy(_ name: String, _ gen: ANEISAGeneration, cores: Int) -> Self {
        Self(
            name: name,
            canonicalTarget: name,
            hwxSubtype: nil,
            isaGeneration: gen,
            cores: cores,
            recommendedOpset: .ios15,
            supportsNativeSiLU: false,
            supportsNativeINT8: false,
            supportsNativeINT4: false,
            supportsDirectPrecompiledHWX: false
        )
    }

    private static func modern(
        _ name: String,
        canon: String? = nil,
        sub: UInt32,
        gen: ANEISAGeneration,
        cores: Int = 16,
        opset: ANEMILOpset = .ios18
    ) -> Self {
        let isWatch = gen == .watchM10 || gen == .watchM11 || gen == .watchM12
        let hasQuant = gen != .watchM10
        let directHWX = !isWatch && gen != .gen13
        return Self(
            name: name,
            canonicalTarget: canon ?? name,
            hwxSubtype: sub,
            isaGeneration: gen,
            cores: cores,
            recommendedOpset: opset,
            supportsNativeSiLU: true,
            supportsNativeINT8: hasQuant,
            supportsNativeINT4: hasQuant,
            supportsDirectPrecompiledHWX: directHWX
        )
    }

    public static let known: [Self] = [
        legacy("h10", .legacyA11, cores: 2),
        legacy("h11", .legacyA12, cores: 8),
        legacy("h12", .legacyA13, cores: 8),
        modern("m10", sub: 0x00, gen: .watchM10, cores: 2, opset: .ios16),
        modern("h13", sub: 0x04, gen: .gen13),
        modern("h13g", sub: 0x04, gen: .gen13),
        modern("h13s", canon: "h13g", sub: 0x04, gen: .gen13),
        modern("h13d", canon: "h13g", sub: 0x04, gen: .gen13),
        modern("h13c", canon: "h13g", sub: 0x04, gen: .gen13, cores: 32),
        modern("h14", sub: 0x05, gen: .gen14),
        modern("h14g", sub: 0x05, gen: .gen14),
        modern("h14s", canon: "h14g", sub: 0x05, gen: .gen14),
        modern("h14d", canon: "h14g", sub: 0x05, gen: .gen14),
        modern("h14c", sub: 0x05, gen: .gen14, cores: 32),
        modern("h15", sub: 0x06, gen: .gen15),
        modern("h15g", sub: 0x06, gen: .gen15),
        modern("h15s", canon: "h15g", sub: 0x06, gen: .gen15),
        modern("h15d", canon: "h15g", sub: 0x06, gen: .gen15),
        modern("h15c", sub: 0x06, gen: .gen15, cores: 32),
        modern("h16", sub: 0x07, gen: .gen16),
        modern("h16g", sub: 0x07, gen: .gen16),
        modern("h16s", sub: 0x07, gen: .gen16),
        modern("h16c", sub: 0x07, gen: .gen16, cores: 32),
        modern("m11", sub: 0x08, gen: .watchM11, cores: 4),
        modern("h17", sub: 0x09, gen: .gen17, opset: .ios19),
        modern("h17g", sub: 0x09, gen: .gen17, opset: .ios19),
        modern("h17s", sub: 0x09, gen: .gen17, opset: .ios19),
        modern("h17d", sub: 0x09, gen: .gen17, opset: .ios19),
        modern("h17c", sub: 0x09, gen: .gen17, cores: 32, opset: .ios19),
        modern("h18", sub: 0x0a, gen: .gen18Phone, opset: .ios19),
        modern("h18g", sub: 0x0b, gen: .gen18Mac19, opset: .ios19),
        modern("h19", sub: 0x0b, gen: .gen18Mac19, opset: .ios19),
        modern("m12", sub: 0x11, gen: .watchM12, cores: 4, opset: .ios19)
    ]

    public static func named(_ name: String) -> Self? {
        let key = resolveTargetName(name)
        return known.first { $0.name == key }
    }

    /// Resolves friendly chip aliases (`a11`..`a20`, `m1`..`m6`, `s6`..`s11`) or raw ANE part names (`h10`..`h19`, `m10`..`m12`).
    public static func resolveTargetName(_ aliasOrArch: String) -> String {
        let lower = aliasOrArch.lowercased()
        switch lower {
            case "a11": return "h10"
            case "a12", "a12x", "a12z": return "h11"
            case "a13": return "h12"
            case "a14", "h13p": return "h13"
            case "a15", "h14p": return "h14"
            case "a16", "h15p": return "h15"
            case "a17", "a17-pro", "h16p": return "h16"
            case "a18", "a18-pro", "h17p": return "h17"
            case "a19", "a19-pro", "h18p": return "h18"
            case "a20", "h19p": return "h19"
            case "m1": return "h13g"
            case "m1-pro": return "h13s"
            case "m1-max": return "h13d"
            case "m1-ultra": return "h13c"
            case "m2": return "h14g"
            case "m2-pro": return "h14s"
            case "m2-max": return "h14d"
            case "m2-ultra": return "h14c"
            case "m3": return "h15g"
            case "m3-pro": return "h15s"
            case "m3-max": return "h15d"
            case "m3-ultra": return "h15c"
            case "m4": return "h16g"
            case "m4-pro", "m4-max": return "h16s"
            case "m4-ultra": return "h16c"
            case "m5": return "h17g"
            case "m5-pro": return "h17s"
            case "m5-max": return "h17d"
            case "m5-ultra": return "h17c"
            case "m6": return "h18g"
            case "s6", "s7", "s8": return "m10"
            case "s9", "s10": return "m11"
            case "s11": return "m12"
            default: return lower
        }
    }
}
