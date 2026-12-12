/// x86-64 general-purpose register (`rax`..`r15`).
public enum X64Reg: UInt8, Sendable, Equatable, Hashable {
    case rax = 0
    case rcx = 1
    case rdx = 2
    case rbx = 3
    case rsp = 4
    case rbp = 5
    case rsi = 6
    case rdi = 7
    case r8 = 8
    case r9 = 9
    case r10 = 10
    case r11 = 11
    case r12 = 12
    case r13 = 13
    case r14 = 14
    case r15 = 15

    public var low3: UInt8 { rawValue & 7 }
    public var isExt: Bool { rawValue >= 8 }

    public var name64: String {
        switch self {
            case .rax: return "rax"
            case .rcx: return "rcx"
            case .rdx: return "rdx"
            case .rbx: return "rbx"
            case .rsp: return "rsp"
            case .rbp: return "rbp"
            case .rsi: return "rsi"
            case .rdi: return "rdi"
            case .r8: return "r8"
            case .r9: return "r9"
            case .r10: return "r10"
            case .r11: return "r11"
            case .r12: return "r12"
            case .r13: return "r13"
            case .r14: return "r14"
            case .r15: return "r15"
        }
    }

    public var name32: String {
        switch self {
            case .rax: return "eax"
            case .rcx: return "ecx"
            case .rdx: return "edx"
            case .rbx: return "ebx"
            case .rsp: return "esp"
            case .rbp: return "ebp"
            case .rsi: return "esi"
            case .rdi: return "edi"
            case .r8: return "r8d"
            case .r9: return "r9d"
            case .r10: return "r10d"
            case .r11: return "r11d"
            case .r12: return "r12d"
            case .r13: return "r13d"
            case .r14: return "r14d"
            case .r15: return "r15d"
        }
    }
}

/// x86-64 condition code nibbles (`0x0`..`0xF`).
public enum X64Cond: UInt8, Sendable, Equatable {
    case b = 0x2  // unsigned <
    case ae = 0x3  // unsigned >=
    case e = 0x4  // ==
    case ne = 0x5  // !=
    case be = 0x6  // unsigned <=
    case a = 0x7  // unsigned >
    case l = 0xC  // signed <
    case ge = 0xD  // signed >=
    case le = 0xE  // signed <=
    case g = 0xF  // signed >

    public var mnemonic: String {
        switch self {
            case .b: return "b"
            case .ae: return "ae"
            case .e: return "e"
            case .ne: return "ne"
            case .be: return "be"
            case .a: return "a"
            case .l: return "l"
            case .ge: return "ge"
            case .le: return "le"
            case .g: return "g"
        }
    }
}

public struct X64EmitError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}
