/// Direct ARM64 + NEON binary machine-code assembler (zero external assembler/LLVM required).
public struct Arm64Assembler: Sendable {
    struct BranchPatch: Sendable {
        enum Kind: Sendable {
            case unconditional
            case conditional(Arm64Cond)
            case cbz(Arm64Reg, is64: Bool)
            case cbnz(Arm64Reg, is64: Bool)
        }
        let insnIndex: Int
        let label: String
        let kind: Kind
    }

    public private(set) var instructions: [UInt32] = []
    public private(set) var disassembly: [String] = []
    private var labels: [String: Int] = [:]
    private var patches: [BranchPatch] = []

    public init() {}

    mutating func emit(_ word: UInt32, _ text: String) {
        instructions.append(word)
        disassembly.append(text)
    }

    public mutating func bindLabel(_ name: String) {
        labels[name] = instructions.count
        disassembly.append("\(name):")
    }

    public mutating func resolveBranches() throws(Arm64EmitError) {
        for patch in patches {
            guard let target = labels[patch.label] else {
                throw Arm64EmitError("unresolved ARM64 label '\(patch.label)'")
            }
            let delta = target - patch.insnIndex
            switch patch.kind {
                case .unconditional:
                    let imm26 = UInt32(bitPattern: Int32(delta)) & 0x03FF_FFFF
                    instructions[patch.insnIndex] = 0x1400_0000 | imm26
                case .conditional(let cond):
                    let imm19 = UInt32(bitPattern: Int32(delta)) & 0x7FFFF
                    instructions[patch.insnIndex] = 0x5400_0000 | (imm19 << 5) | cond.rawValue
                case .cbz(let reg, let is64):
                    let sf: UInt32 = is64 ? 0x8000_0000 : 0
                    let imm19 = UInt32(bitPattern: Int32(delta)) & 0x7FFFF
                    instructions[patch.insnIndex] = sf | 0x3400_0000 | (imm19 << 5) | reg.raw
                case .cbnz(let reg, let is64):
                    let sf: UInt32 = is64 ? 0x8000_0000 : 0
                    let imm19 = UInt32(bitPattern: Int32(delta)) & 0x7FFFF
                    instructions[patch.insnIndex] = sf | 0x3500_0000 | (imm19 << 5) | reg.raw
            }
        }
    }

    // MARK: - Scalar ALU & Moves

    public mutating func movReg(_ rd: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x2A00_03E0 | (rm.raw << 16) | rd.raw,
            "mov \(is64 ? rd.name64 : rd.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func movImm(_ rd: Arm64Reg, _ value: UInt64, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        let lo = UInt32(value & 0xFFFF)
        emit(sf | 0x5280_0000 | (lo << 5) | rd.raw, "movz \(is64 ? rd.name64 : rd.name32), #0x\(String(lo, radix: 16))")
        let shifts: [UInt32] = is64 ? [1, 2, 3] : [1]
        for hw in shifts {
            let chunk = UInt32((value >> (UInt64(hw) * 16)) & 0xFFFF)
            if chunk != 0 {
                emit(
                    sf | 0x7280_0000 | (hw << 21) | (chunk << 5) | rd.raw,
                    "movk \(is64 ? rd.name64 : rd.name32), #0x\(String(chunk, radix: 16)), lsl #\(hw * 16)"
                )
            }
        }
    }

    public mutating func addReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x0B00_0000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "add \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func addImm(_ rd: Arm64Reg, _ rn: Arm64Reg, _ imm12: UInt32, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1100_0000 | ((imm12 & 0xFFF) << 10) | (rn.raw << 5) | rd.raw,
            "add \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), #\(imm12)"
        )
    }

    public mutating func subReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x4B00_0000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "sub \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func subImm(_ rd: Arm64Reg, _ rn: Arm64Reg, _ imm12: UInt32, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x5100_0000 | ((imm12 & 0xFFF) << 10) | (rn.raw << 5) | rd.raw,
            "sub \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), #\(imm12)"
        )
    }

    public mutating func mulReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1B00_7C00 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "mul \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func andReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x0A00_0000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "and \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func orrReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x2A00_0000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "orr \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func eorReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x4A00_0000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "eor \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func lsrImm64(_ rd: Arm64Reg, _ rn: Arm64Reg, _ shift: UInt32) {
        emit(0xD340_FC00 | ((shift & 63) << 16) | (rn.raw << 5) | rd.raw, "lsr \(rd.name64), \(rn.name64), #\(shift)")
    }

    public mutating func lsrImm32(_ rd: Arm64Reg, _ rn: Arm64Reg, _ shift: UInt32) {
        emit(0x5300_7C00 | ((shift & 31) << 16) | (rn.raw << 5) | rd.raw, "lsr \(rd.name32), \(rn.name32), #\(shift)")
    }

    public mutating func asrImm64(_ rd: Arm64Reg, _ rn: Arm64Reg, _ shift: UInt32) {
        emit(0x9340_FC00 | ((shift & 63) << 16) | (rn.raw << 5) | rd.raw, "asr \(rd.name64), \(rn.name64), #\(shift)")
    }

    public mutating func asrImm32(_ rd: Arm64Reg, _ rn: Arm64Reg, _ shift: UInt32) {
        emit(0x1300_7C00 | ((shift & 31) << 16) | (rn.raw << 5) | rd.raw, "asr \(rd.name32), \(rn.name32), #\(shift)")
    }

    public mutating func lslReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1AC0_2000 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "lsl \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func lsrReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1AC0_2400 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "lsr \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func asrReg(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1AC0_2800 | (rm.raw << 16) | (rn.raw << 5) | rd.raw,
            "asr \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func cmpReg(_ rn: Arm64Reg, _ rm: Arm64Reg, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x6B00_001F | (rm.raw << 16) | (rn.raw << 5),
            "cmp \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32)"
        )
    }

    public mutating func cmpImm(_ rn: Arm64Reg, _ imm12: UInt32, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x7100_001F | ((imm12 & 0xFFF) << 10) | (rn.raw << 5),
            "cmp \(is64 ? rn.name64 : rn.name32), #\(imm12)"
        )
    }

    /// Branchless conditional select (`csel`) — zero branch mispredictions and constant-time safe!
    public mutating func csel(_ rd: Arm64Reg, _ rn: Arm64Reg, _ rm: Arm64Reg, _ cond: Arm64Cond, is64: Bool = true) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        emit(
            sf | 0x1A80_0000 | (rm.raw << 16) | (cond.rawValue << 12) | (rn.raw << 5) | rd.raw,
            "csel \(is64 ? rd.name64 : rd.name32), \(is64 ? rn.name64 : rn.name32), \(is64 ? rm.name64 : rm.name32), \(cond.mnemonic)"
        )
    }

    public mutating func cset(_ rd: Arm64Reg, _ cond: Arm64Cond, is64: Bool = false) {
        let sf: UInt32 = is64 ? 0x8000_0000 : 0
        let inv = cond.inverted.rawValue
        emit(sf | 0x1A9F_07E0 | (inv << 12) | rd.raw, "cset \(is64 ? rd.name64 : rd.name32), \(cond.mnemonic)")
    }

    public mutating func ldrbReg(_ rt: Arm64Reg, base: Arm64Reg, index: Arm64Reg) {
        emit(
            0x3860_6800 | (index.raw << 16) | (base.raw << 5) | rt.raw,
            "ldrb \(rt.name32), [\(base.name64), \(index.name64)]"
        )
    }

    public mutating func branch(_ label: String) {
        patches.append(BranchPatch(insnIndex: instructions.count, label: label, kind: .unconditional))
        emit(0x1400_0000, "b \(label)")
    }

    public mutating func branchCond(_ cond: Arm64Cond, _ label: String) {
        patches.append(BranchPatch(insnIndex: instructions.count, label: label, kind: .conditional(cond)))
        emit(0x5400_0000 | cond.rawValue, "b.\(cond.mnemonic) \(label)")
    }

    public mutating func cbz(_ reg: Arm64Reg, _ label: String, is64: Bool = true) {
        patches.append(BranchPatch(insnIndex: instructions.count, label: label, kind: .cbz(reg, is64: is64)))
        emit((is64 ? 0xB400_0000 : 0x3400_0000) | reg.raw, "cbz \(is64 ? reg.name64 : reg.name32), \(label)")
    }

    public mutating func cbnz(_ reg: Arm64Reg, _ label: String, is64: Bool = true) {
        patches.append(BranchPatch(insnIndex: instructions.count, label: label, kind: .cbnz(reg, is64: is64)))
        emit((is64 ? 0xB500_0000 : 0x3500_0000) | reg.raw, "cbnz \(is64 ? reg.name64 : reg.name32), \(label)")
    }

    public mutating func ret() {
        emit(0xD65F_03C0, "ret")
    }
}
