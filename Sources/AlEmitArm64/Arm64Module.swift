/// Relocation record for a direct `bl` call to a sibling function in the same ``Arm64Module``.
public struct Arm64CallReloc: Sendable, Equatable {
    public let insnIndex: Int
    public let callee: String

    public init(insnIndex: Int, callee: String) {
        self.insnIndex = insnIndex
        self.callee = callee
    }
}

/// Relocation record for a 4-instruction 64-bit `rodata` pointer load (`movz`/`movk`).
public struct Arm64RodataReloc: Sendable, Equatable {
    public let insnIndex: Int
    public let reg: Arm64Reg
    public let rodataOffset: Int

    public init(insnIndex: Int, reg: Arm64Reg, rodataOffset: Int) {
        self.insnIndex = insnIndex
        self.reg = reg
        self.rodataOffset = rodataOffset
    }
}

/// Single compiled ARM64 + NEON function: raw 32-bit machine words, relocations, and disassembly.
public struct Arm64Function: Sendable, Equatable {
    public let name: String
    public let instructions: [UInt32]
    public let disassembly: [String]
    public let usesNeon: Bool
    public let usesConstantTimeBarrier: Bool
    public let callRelocs: [Arm64CallReloc]
    public let rodataRelocs: [Arm64RodataReloc]

    public init(
        name: String,
        instructions: [UInt32],
        disassembly: [String],
        usesNeon: Bool,
        usesConstantTimeBarrier: Bool,
        callRelocs: [Arm64CallReloc] = [],
        rodataRelocs: [Arm64RodataReloc] = []
    ) {
        self.name = name
        self.instructions = instructions
        self.disassembly = disassembly
        self.usesNeon = usesNeon
        self.usesConstantTimeBarrier = usesConstantTimeBarrier
        self.callRelocs = callRelocs
        self.rodataRelocs = rodataRelocs
    }

    public var byteCount: Int { instructions.count * 4 }

    public var bytes: [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(byteCount)
        for word in instructions {
            out.append(UInt8(truncatingIfNeeded: word))
            out.append(UInt8(truncatingIfNeeded: word >> 8))
            out.append(UInt8(truncatingIfNeeded: word >> 16))
            out.append(UInt8(truncatingIfNeeded: word >> 24))
        }
        return out
    }

    public func formatDisassembly() -> String {
        var lines = ["; \(name) (\(byteCount) bytes, neon=\(usesNeon), csdb=\(usesConstantTimeBarrier))"]
        var pc = 0
        for item in disassembly {
            if item.hasSuffix(":") {
                lines.append(item)
            } else {
                let hex = Self.hexPad(UInt64(instructions[pc]), width: 8)
                let addr = Self.hexPad(UInt64(pc * 4), width: 4)
                lines.append("  \(addr):  \(hex)    \(item)")
                pc += 1
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func hexPad(_ value: UInt64, width: Int) -> String {
        let raw = String(value, radix: 16, uppercase: false)
        if raw.count >= width { return raw }
        return String(repeating: "0", count: width - raw.count) + raw
    }
}

/// Complete ARM64 + NEON compiled binary module with read-only UTF-8 string pool (`rodata`).
public struct Arm64Module: Sendable, Equatable {
    public let moduleName: String
    public let functions: [Arm64Function]
    public let rodata: [UInt8]

    public init(moduleName: String, functions: [Arm64Function], rodata: [UInt8] = []) {
        self.moduleName = moduleName
        self.functions = functions
        self.rodata = rodata
    }

    public func function(named name: String) -> Arm64Function? {
        functions.first { $0.name == name }
    }

    public func formatDisassembly() -> String {
        functions.map { $0.formatDisassembly() }.joined(separator: "\n\n")
    }
}
