/// Hardware-verified ARM64 NEON (128-bit SIMD) & speculative constant-time (`CSDB`) encodings.
extension Arm64Assembler {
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
}
