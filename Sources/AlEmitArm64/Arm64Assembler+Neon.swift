/// Hardware-verified ARM64 NEON (128-bit SIMD) & speculative constant-time (`CSDB`) encodings.
extension Arm64Assembler {
    /// ARMv8.4-A hardware Data Independent Timing PSTATE toggle (`msr dit, #1` / `msr dit, #0`).
    public mutating func msrDIT(_ enable: Bool) {
        emit(enable ? 0xD503_415F : 0xD503_405F, enable ? "msr dit, #1" : "msr dit, #0")
    }

    /// ARMv8 Consumption of Speculative Data Barrier (`csdb`) — stops Spectre v1 speculative leakage!
    public mutating func csdb() {
        emit(0xD503_229F, "csdb")
    }

    /// `rbit xd, xn` — bit-reverse 64-bit register (used with `clz` for fast `ctz`).
    public mutating func rbit64(_ rd: Arm64Reg, _ rn: Arm64Reg) {
        emit(0xDAC0_0000 | (rn.raw << 5) | rd.raw, "rbit \(rd.name64), \(rn.name64)")
    }

    /// `clz xd, xn` — count leading zeros on 64-bit register.
    public mutating func clz64(_ rd: Arm64Reg, _ rn: Arm64Reg) {
        emit(0xDAC0_1000 | (rn.raw << 5) | rd.raw, "clz \(rd.name64), \(rn.name64)")
    }

    /// `movi vd.16b, #0` — zero a 128-bit NEON vector register.
    public mutating func moviZero16b(_ vd: Arm64VReg) {
        emit(0x4F00_E400 | vd.raw, "movi \(vd.name).16b, #0")
    }

    /// `dup vd.16b, wn` — broadcast scalar byte into all 16 lanes of a NEON register.
    public mutating func dup16b(_ vd: Arm64VReg, from rn: Arm64Reg) {
        emit(0x4E01_0C00 | (rn.raw << 5) | vd.raw, "dup \(vd.name).16b, \(rn.name32)")
    }

    /// `ldr qt, [xn, xm]` — unaligned 128-bit (16-byte) NEON vector load at `base + index`.
    public mutating func ldrQ(_ vt: Arm64VReg, base: Arm64Reg, index: Arm64Reg) {
        emit(
            0x3CE0_6800 | (index.raw << 16) | (base.raw << 5) | vt.raw,
            "ldr \(vt.qName), [\(base.name64), \(index.name64)]"
        )
    }

    /// `cmeq vd.16b, vn.16b, vm.16b` — 16-way parallel byte equality (`0xFF` on match, `0x00` else).
    public mutating func cmeq16b(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x6E20_8C00 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "cmeq \(vd.name).16b, \(vn.name).16b, \(vm.name).16b"
        )
    }

    /// `shrn vd.8b, vn.8h, #4` — exact 4-bit narrowing movemask (`aemi_neon_scan` trick: 16 bytes -> 64 bits!).
    public mutating func shrn4(_ vd: Arm64VReg, _ vn: Arm64VReg) {
        emit(0x0F0C_8400 | (vn.raw << 5) | vd.raw, "shrn \(vd.name).8b, \(vn.name).8h, #4")
    }

    /// `umov xd, vn.d[0]` — move low 64-bit lane of NEON register to general-purpose `x` register.
    public mutating func umovD0(_ rd: Arm64Reg, from vn: Arm64VReg) {
        emit(0x4E08_3C00 | (vn.raw << 5) | rd.raw, "umov \(rd.name64), \(vn.name).d[0]")
    }

    /// `umov wd, vn.b[0]` — move low byte of NEON register to general-purpose `w` register.
    public mutating func umovB0(_ rd: Arm64Reg, from vn: Arm64VReg) {
        emit(0x0E01_3C00 | (vn.raw << 5) | rd.raw, "umov \(rd.name32), \(vn.name).b[0]")
    }

    /// `eor vd.16b, vn.16b, vm.16b` — 16-byte parallel XOR (constant-time).
    public mutating func eor16b(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x6E20_1C00 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "eor \(vd.name).16b, \(vn.name).16b, \(vm.name).16b"
        )
    }

    /// `orr vd.16b, vn.16b, vm.16b` — 16-byte parallel bitwise OR (constant-time accumulate).
    public mutating func orr16b(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x4EA0_1C00 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "orr \(vd.name).16b, \(vn.name).16b, \(vm.name).16b"
        )
    }

    /// `umaxv bd, vn.16b` — unsigned horizontal maximum across all 16 lanes.
    public mutating func umaxv16b(_ vd: Arm64VReg, _ vn: Arm64VReg) {
        emit(0x6E30_A800 | (vn.raw << 5) | vd.raw, "umaxv \(vd.bName), \(vn.name).16b")
    }

    // MARK: - Call Frame, Direct/Indirect Calls & 64-bit Loads

    /// Standard AAPCS64 frame prologue saving `x29`, `x30`, `x19`..`x22` (48-byte 16B-aligned frame).
    public mutating func emitPrologue() {
        emit(0xA9BD_7BFD, "stp x29, x30, [sp, #-48]!")
        emit(0x9100_03FD, "mov x29, sp")
        emit(0xA901_53F3, "stp x19, x20, [sp, #16]")
        emit(0xA902_5BF5, "stp x21, x22, [sp, #32]")
    }

    /// Standard AAPCS64 frame epilogue restoring `x19`..`x22`, `x29`, `x30`.
    public mutating func emitEpilogue() {
        emit(0xA942_5BF5, "ldp x21, x22, [sp, #32]")
        emit(0xA941_53F3, "ldp x19, x20, [sp, #16]")
        emit(0xA8C3_7BFD, "ldp x29, x30, [sp], #48")
    }

    /// `ldr xt, [xn, #(index * 8)]` — load 64-bit field/function pointer from struct.
    public mutating func ldrU64(_ rt: Arm64Reg, base rn: Arm64Reg, slotIndex: UInt32) {
        emit(
            0xF940_0000 | ((slotIndex & 0xFFF) << 10) | (rn.raw << 5) | rt.raw,
            "ldr \(rt.name64), [\(rn.name64), #\(slotIndex * 8)]"
        )
    }

    /// `blr xn` — indirect function call through register.
    public mutating func blr(_ rn: Arm64Reg) {
        emit(0xD63F_0000 | (rn.raw << 5), "blr \(rn.name64)")
    }

    /// Emits a placeholder `bl <callee>` instruction and returns its word index for JIT/link patching.
    public mutating func blPlaceholder(_ callee: String) -> Int {
        let idx = instructions.count
        emit(0x9400_0000, "bl \(callee)")
        return idx
    }

    /// Emits a 4-instruction `movz`/`movk` 64-bit address placeholder and returns its starting word index.
    public mutating func movAddr64Placeholder(_ rd: Arm64Reg, label: String) -> Int {
        let idx = instructions.count
        emit(0xD280_0000 | rd.raw, "movz \(rd.name64), #0 ; @\(label)")
        emit(0xF2A0_0000 | rd.raw, "movk \(rd.name64), #0, lsl #16")
        emit(0xF2C0_0000 | rd.raw, "movk \(rd.name64), #0, lsl #32")
        emit(0xF2E0_0000 | rd.raw, "movk \(rd.name64), #0, lsl #48")
        return idx
    }
}
