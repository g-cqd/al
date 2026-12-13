/// Hardware-verified ARM64 NEON FP32 (`4s` vector & scalar `s`) encodings for direct `AlIR` lowering.
extension Arm64Assembler {
    /// `ldr qt, [xn, #offset]` — 128-bit (`4 × f32`) NEON load (`offset` must be a multiple of 16).
    public mutating func ldrQImm(_ vt: Arm64VReg, base: Arm64Reg, offsetBytes: UInt32 = 0) {
        let imm12 = (offsetBytes / 16) & 0xFFF
        emit(
            0x3DC0_0000 | (imm12 << 10) | (base.raw << 5) | vt.raw,
            "ldr \(vt.qName), [\(base.name64), #\(offsetBytes)]"
        )
    }

    /// `str qt, [xn, #offset]` — 128-bit (`4 × f32`) NEON store (`offset` must be a multiple of 16).
    public mutating func strQImm(_ vt: Arm64VReg, base: Arm64Reg, offsetBytes: UInt32 = 0) {
        let imm12 = (offsetBytes / 16) & 0xFFF
        emit(
            0x3D80_0000 | (imm12 << 10) | (base.raw << 5) | vt.raw,
            "str \(vt.qName), [\(base.name64), #\(offsetBytes)]"
        )
    }

    /// `ldr st, [xn, #offset]` — 32-bit scalar `f32` load (`offset` must be a multiple of 4).
    public mutating func ldrSImm(_ vt: Arm64VReg, base: Arm64Reg, offsetBytes: UInt32 = 0) {
        let imm12 = (offsetBytes / 4) & 0xFFF
        emit(
            0xBD40_0000 | (imm12 << 10) | (base.raw << 5) | vt.raw,
            "ldr s\(vt.raw), [\(base.name64), #\(offsetBytes)]"
        )
    }

    /// `str st, [xn, #offset]` — 32-bit scalar `f32` store (`offset` must be a multiple of 4).
    public mutating func strSImm(_ vt: Arm64VReg, base: Arm64Reg, offsetBytes: UInt32 = 0) {
        let imm12 = (offsetBytes / 4) & 0xFFF
        emit(
            0xBD00_0000 | (imm12 << 10) | (base.raw << 5) | vt.raw,
            "str s\(vt.raw), [\(base.name64), #\(offsetBytes)]"
        )
    }

    /// `dup vd.4s, vn.s[0]` — broadcasts scalar `f32` in lane 0 across all 4 NEON FP32 lanes.
    public mutating func dup4sLane0(_ vd: Arm64VReg, from vn: Arm64VReg) {
        emit(0x4E04_0400 | (vn.raw << 5) | vd.raw, "dup \(vd.name).4s, \(vn.name).s[0]")
    }

    /// `fadd vd.4s, vn.4s, vm.4s` — 4-wide FP32 vector add.
    public mutating func fadd4s(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x4E20_D400 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "fadd \(vd.name).4s, \(vn.name).4s, \(vm.name).4s"
        )
    }

    /// `fmul vd.4s, vn.4s, vm.4s` — 4-wide FP32 vector multiply.
    public mutating func fmul4s(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x6E20_DC00 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "fmul \(vd.name).4s, \(vn.name).4s, \(vm.name).4s"
        )
    }

    /// `fmla vd.4s, vn.4s, vm.4s` — 4-wide FP32 fused multiply-accumulate (`vd += vn * vm`).
    public mutating func fmla4s(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x4E20_CC00 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "fmla \(vd.name).4s, \(vn.name).4s, \(vm.name).4s"
        )
    }

    /// `fmax vd.4s, vn.4s, vm.4s` — 4-wide FP32 vector max (used for branchless ReLU).
    public mutating func fmax4s(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x4E20_F400 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "fmax \(vd.name).4s, \(vn.name).4s, \(vm.name).4s"
        )
    }

    /// `fmadd sd, sn, sm, sa` — scalar FP32 fused multiply-add (`sd = sn * sm + sa`).
    public mutating func fmaddS(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg, _ va: Arm64VReg) {
        emit(
            0x1F00_0000 | (vm.raw << 16) | (va.raw << 10) | (vn.raw << 5) | vd.raw,
            "fmadd s\(vd.raw), s\(vn.raw), s\(vm.raw), s\(va.raw)"
        )
    }

    /// `fmax sd, sn, sm` — scalar FP32 max.
    public mutating func fmaxS(_ vd: Arm64VReg, _ vn: Arm64VReg, _ vm: Arm64VReg) {
        emit(
            0x1E20_4800 | (vm.raw << 16) | (vn.raw << 5) | vd.raw,
            "fmax s\(vd.raw), s\(vn.raw), s\(vm.raw)"
        )
    }
}
