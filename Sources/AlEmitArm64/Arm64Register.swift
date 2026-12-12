/// General-purpose ARM64 register (`x0`..`x30`, `xzr` = 31).
public struct Arm64Reg: Sendable, Equatable, Hashable {
    public let raw: UInt32

    public init(_ raw: UInt32) { self.raw = raw & 31 }

    public static let x0 = Arm64Reg(0)
    public static let x1 = Arm64Reg(1)
    public static let x2 = Arm64Reg(2)
    public static let x3 = Arm64Reg(3)
    public static let x4 = Arm64Reg(4)
    public static let x5 = Arm64Reg(5)
    public static let x6 = Arm64Reg(6)
    public static let x7 = Arm64Reg(7)
    public static let x8 = Arm64Reg(8)
    public static let x9 = Arm64Reg(9)
    public static let x10 = Arm64Reg(10)
    public static let x11 = Arm64Reg(11)
    public static let x12 = Arm64Reg(12)
    public static let x13 = Arm64Reg(13)
    public static let x14 = Arm64Reg(14)
    public static let x15 = Arm64Reg(15)
    public static let x16 = Arm64Reg(16)
    public static let x19 = Arm64Reg(19)
    public static let x20 = Arm64Reg(20)
    public static let x21 = Arm64Reg(21)
    public static let x22 = Arm64Reg(22)
    public static let xzr = Arm64Reg(31)

    public var name64: String { raw == 31 ? "xzr" : "x\(raw)" }
    public var name32: String { raw == 31 ? "wzr" : "w\(raw)" }
}

/// 128-bit ARM64 NEON SIMD register (`v0`..`v31`).
public struct Arm64VReg: Sendable, Equatable, Hashable {
    public let raw: UInt32

    public init(_ raw: UInt32) { self.raw = raw & 31 }

    public static let v0 = Arm64VReg(0)
    public static let v1 = Arm64VReg(1)
    public static let v2 = Arm64VReg(2)
    public static let v3 = Arm64VReg(3)
    public static let v4 = Arm64VReg(4)

    public var name: String { "v\(raw)" }
    public var qName: String { "q\(raw)" }
    public var bName: String { "b\(raw)" }
}

/// ARM64 condition codes.
public enum Arm64Cond: UInt32, Sendable, Equatable {
    case eq = 0x0
    case ne = 0x1
    case hs = 0x2  // unsigned >=
    case lo = 0x3  // unsigned <
    case hi = 0x8  // unsigned >
    case ls = 0x9  // unsigned <=
    case ge = 0xA  // signed >=
    case lt = 0xB  // signed <
    case gt = 0xC  // signed >
    case le = 0xD  // signed <=

    public var inverted: Arm64Cond {
        Arm64Cond(rawValue: rawValue ^ 1) ?? .ne
    }

    public var mnemonic: String {
        switch self {
            case .eq: return "eq"
            case .ne: return "ne"
            case .hs: return "hs"
            case .lo: return "lo"
            case .hi: return "hi"
            case .ls: return "ls"
            case .ge: return "ge"
            case .lt: return "lt"
            case .gt: return "gt"
            case .le: return "le"
        }
    }
}

public struct Arm64EmitError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}
