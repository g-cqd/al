/// Direct x86-64 + 256-bit AVX2 binary machine-code assembler (zero external assembler/LLVM).
public struct X64Assembler: Sendable {
    struct RelPatch: Sendable {
        let immOffset: Int
        let nextIP: Int
        let label: String
    }

    public private(set) var bytes: [UInt8] = []
    public private(set) var lines: [(offset: Int, length: Int, text: String)] = []
    private var labels: [String: Int] = [:]
    private var patches: [RelPatch] = []

    public init() {}

    mutating func emit(_ chunk: [UInt8], _ text: String) {
        let start = bytes.count
        bytes.append(contentsOf: chunk)
        lines.append((offset: start, length: chunk.count, text: text))
    }

    public mutating func bindLabel(_ name: String) {
        labels[name] = bytes.count
        lines.append((offset: bytes.count, length: 0, text: "\(name):"))
    }

    public mutating func resolveBranches() throws(X64EmitError) {
        for patch in patches {
            guard let target = labels[patch.label] else {
                throw X64EmitError("unresolved x86-64 label '\(patch.label)'")
            }
            let delta = Int32(target - patch.nextIP)
            let bits = UInt32(bitPattern: delta)
            bytes[patch.immOffset] = UInt8(truncatingIfNeeded: bits)
            bytes[patch.immOffset + 1] = UInt8(truncatingIfNeeded: bits >> 8)
            bytes[patch.immOffset + 2] = UInt8(truncatingIfNeeded: bits >> 16)
            bytes[patch.immOffset + 3] = UInt8(truncatingIfNeeded: bits >> 24)
        }
    }

    // MARK: - REX & ModRM Helpers

    static func rex(w: Bool = false, r: Bool = false, x: Bool = false, b: Bool = false) -> UInt8? {
        guard w || r || x || b else { return nil }
        return 0x40 | (w ? 8 : 0) | (r ? 4 : 0) | (x ? 2 : 0) | (b ? 1 : 0)
    }

    static func modrm(mod: UInt8, reg: UInt8, rm: UInt8) -> UInt8 {
        ((mod & 3) << 6) | ((reg & 7) << 3) | (rm & 7)
    }

    static func sib(scale: UInt8, index: UInt8, base: UInt8) -> UInt8 {
        ((scale & 3) << 6) | ((index & 7) << 3) | (base & 7)
    }

    private mutating func emitRR(_ opcode: UInt8, dst: X64Reg, src: X64Reg, is64: Bool, opName: String) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, r: src.isExt, b: dst.isExt) { out.append(rexByte) }
        out.append(opcode)
        out.append(Self.modrm(mod: 3, reg: src.low3, rm: dst.low3))
        emit(out, "\(opName) \(is64 ? dst.name64 : dst.name32), \(is64 ? src.name64 : src.name32)")
    }

    // MARK: - Scalar ALU, Branchless CMOV & LFENCE

    public mutating func movReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x89, dst: dst, src: src, is64: is64, opName: "mov")
    }

    public mutating func movImm32(_ dst: X64Reg, _ value: Int32) {
        var out: [UInt8] = []
        if dst.isExt { out.append(0x41) }
        out.append(0xB8 + dst.low3)
        let bits = UInt32(bitPattern: value)
        out.append(contentsOf: [
            UInt8(truncatingIfNeeded: bits),
            UInt8(truncatingIfNeeded: bits >> 8),
            UInt8(truncatingIfNeeded: bits >> 16),
            UInt8(truncatingIfNeeded: bits >> 24)
        ])
        emit(out, "mov \(dst.name32), \(value)")
    }

    public mutating func xorZero(_ reg: X64Reg) {
        emitRR(0x31, dst: reg, src: reg, is64: false, opName: "xor")
    }

    public mutating func addReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x01, dst: dst, src: src, is64: is64, opName: "add")
    }

    public mutating func addImm8(_ dst: X64Reg, _ imm: Int8, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, b: dst.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x83, Self.modrm(mod: 3, reg: 0, rm: dst.low3), UInt8(bitPattern: imm)])
        emit(out, "add \(is64 ? dst.name64 : dst.name32), \(imm)")
    }

    public mutating func subReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x29, dst: dst, src: src, is64: is64, opName: "sub")
    }

    public mutating func subImm8(_ dst: X64Reg, _ imm: Int8, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, b: dst.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x83, Self.modrm(mod: 3, reg: 5, rm: dst.low3), UInt8(bitPattern: imm)])
        emit(out, "sub \(is64 ? dst.name64 : dst.name32), \(imm)")
    }

    public mutating func imulReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, r: dst.isExt, b: src.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x0F, 0xAF, Self.modrm(mod: 3, reg: dst.low3, rm: src.low3)])
        emit(out, "imul \(is64 ? dst.name64 : dst.name32), \(is64 ? src.name64 : src.name32)")
    }

    public mutating func andReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x21, dst: dst, src: src, is64: is64, opName: "and")
    }

    public mutating func orReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x09, dst: dst, src: src, is64: is64, opName: "or")
    }

    public mutating func xorReg(_ dst: X64Reg, _ src: X64Reg, is64: Bool = true) {
        emitRR(0x31, dst: dst, src: src, is64: is64, opName: "xor")
    }

    public mutating func shrImm(_ dst: X64Reg, _ shift: UInt8, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, b: dst.isExt) { out.append(rexByte) }
        if shift == 1 {
            out.append(contentsOf: [0xD1, Self.modrm(mod: 3, reg: 5, rm: dst.low3)])
        } else {
            out.append(contentsOf: [0xC1, Self.modrm(mod: 3, reg: 5, rm: dst.low3), shift])
        }
        emit(out, "shr \(is64 ? dst.name64 : dst.name32), \(shift)")
    }

    public mutating func cmpReg(_ lhs: X64Reg, _ rhs: X64Reg, is64: Bool = true) {
        emitRR(0x39, dst: lhs, src: rhs, is64: is64, opName: "cmp")
    }

    public mutating func cmpImm8(_ lhs: X64Reg, _ imm: Int8, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, b: lhs.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x83, Self.modrm(mod: 3, reg: 7, rm: lhs.low3), UInt8(bitPattern: imm)])
        emit(out, "cmp \(is64 ? lhs.name64 : lhs.name32), \(imm)")
    }

    public mutating func testReg(_ lhs: X64Reg, _ rhs: X64Reg, is64: Bool = false) {
        emitRR(0x85, dst: lhs, src: rhs, is64: is64, opName: "test")
    }

    /// Branchless conditional move (`cmovcc dst, src`).
    public mutating func cmov(_ cond: X64Cond, dst: X64Reg, src: X64Reg, is64: Bool = true) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(w: is64, r: dst.isExt, b: src.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x0F, 0x40 | cond.rawValue, Self.modrm(mod: 3, reg: dst.low3, rm: src.low3)])
        emit(out, "cmov\(cond.mnemonic) \(is64 ? dst.name64 : dst.name32), \(is64 ? src.name64 : src.name32)")
    }

    public mutating func setccAl(_ cond: X64Cond) {
        emit([0x0F, 0x90 | cond.rawValue, 0xC0], "set\(cond.mnemonic) al")
        emit([0x0F, 0xB6, 0xC0], "movzx eax, al")
    }

    public mutating func movzxByteIndexed(_ dst: X64Reg, base: X64Reg, index: X64Reg) {
        var out: [UInt8] = []
        if let rexByte = Self.rex(r: dst.isExt, x: index.isExt, b: base.isExt) { out.append(rexByte) }
        out.append(contentsOf: [
            0x0F, 0xB6,
            Self.modrm(mod: 0, reg: dst.low3, rm: 4),
            Self.sib(scale: 0, index: index.low3, base: base.low3)
        ])
        emit(out, "movzx \(dst.name32), byte ptr [\(base.name64) + \(index.name64)]")
    }

    public mutating func tzcnt32(_ dst: X64Reg, _ src: X64Reg) {
        var out: [UInt8] = [0xF3]
        if let rexByte = Self.rex(r: dst.isExt, b: src.isExt) { out.append(rexByte) }
        out.append(contentsOf: [0x0F, 0xBC, Self.modrm(mod: 3, reg: dst.low3, rm: src.low3)])
        emit(out, "tzcnt \(dst.name32), \(src.name32)")
    }

    /// x86-64 speculative execution barrier (`lfence`).
    public mutating func lfence() {
        emit([0x0F, 0xAE, 0xE8], "lfence")
    }

    public mutating func jmp(_ label: String) {
        let immOff = bytes.count + 1
        emit([0xE9, 0, 0, 0, 0], "jmp \(label)")
        patches.append(RelPatch(immOffset: immOff, nextIP: bytes.count, label: label))
    }

    public mutating func jcc(_ cond: X64Cond, _ label: String) {
        let immOff = bytes.count + 2
        emit([0x0F, 0x80 | cond.rawValue, 0, 0, 0, 0], "j\(cond.mnemonic) \(label)")
        patches.append(RelPatch(immOffset: immOff, nextIP: bytes.count, label: label))
    }

    public mutating func ret() {
        emit([0xC3], "ret")
    }
}
