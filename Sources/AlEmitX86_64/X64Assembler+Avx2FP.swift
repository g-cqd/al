/// Hardware-verified 256-bit x86-64 AVX2 + FMA3 FP32 encodings (`ymm0`..`ymm7`) for direct `AlIR` lowering.
extension X64Assembler {
    /// `vmovups ymm(dst), ymmword ptr [base]` — 256-bit (`8 × f32`) unaligned AVX2 load.
    public mutating func vmovupsLoad(_ dst: UInt8, base: X64Reg) {
        let bBit: UInt8 = base.isExt ? 0x00 : 0x20
        emit(
            [0xC4, 0xC0 | bBit | 0x01, 0x7C, 0x10, Self.modrm(mod: 0, reg: dst, rm: base.low3)],
            "vmovups ymm\(dst), ymmword ptr [\(base.name64)]"
        )
    }

    /// `vmovups ymmword ptr [base], ymm(src)` — 256-bit (`8 × f32`) unaligned AVX2 store.
    public mutating func vmovupsStore(base: X64Reg, src: UInt8) {
        let bBit: UInt8 = base.isExt ? 0x00 : 0x20
        emit(
            [0xC4, 0xC0 | bBit | 0x01, 0x7C, 0x11, Self.modrm(mod: 0, reg: src, rm: base.low3)],
            "vmovups ymmword ptr [\(base.name64)], ymm\(src)"
        )
    }

    /// `vbroadcastss ymm(dst), xmm(src)` — broadcasts scalar `f32` across all 8 AVX2 lanes.
    public mutating func vbroadcastssYmm(_ dst: UInt8, fromXmm src: UInt8) {
        emit(
            [0xC4, 0xE2, 0x7D, 0x18, Self.modrm(mod: 3, reg: dst, rm: src)],
            "vbroadcastss ymm\(dst), xmm\(src)"
        )
    }

    /// `vbroadcastss ymm(dst), dword ptr [base]` — broadcasts 32-bit float from memory across all 8 AVX2 lanes.
    public mutating func vbroadcastssYmmMem(_ dst: UInt8, base: X64Reg) {
        let bBit: UInt8 = base.isExt ? 0x00 : 0x20
        emit(
            [0xC4, 0xC0 | bBit | 0x02, 0x7D, 0x18, Self.modrm(mod: 0, reg: dst, rm: base.low3)],
            "vbroadcastss ymm\(dst), dword ptr [\(base.name64)]"
        )
    }

    /// `vxorps ymm(dst), ymm(src1), ymm(src2)` — zero or XOR 8 × f32 lanes.
    public mutating func vxorpsYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        emit(
            [0xC5, 0x80 | (vvvv << 3) | 0x04, 0x57, Self.modrm(mod: 3, reg: dst, rm: src2)],
            "vxorps ymm\(dst), ymm\(src1), ymm\(src2)"
        )
    }

    /// `vaddps ymm(dst), ymm(src1), ymm(src2)` — 8-wide FP32 AVX2 add.
    public mutating func vaddpsYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        emit(
            [0xC5, 0x80 | (vvvv << 3) | 0x04, 0x58, Self.modrm(mod: 3, reg: dst, rm: src2)],
            "vaddps ymm\(dst), ymm\(src1), ymm\(src2)"
        )
    }

    /// `vmulps ymm(dst), ymm(src1), ymm(src2)` — 8-wide FP32 AVX2 multiply.
    public mutating func vmulpsYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        emit(
            [0xC5, 0x80 | (vvvv << 3) | 0x04, 0x59, Self.modrm(mod: 3, reg: dst, rm: src2)],
            "vmulps ymm\(dst), ymm\(src1), ymm\(src2)"
        )
    }

    /// `vmaxps ymm(dst), ymm(src1), ymm(src2)` — 8-wide FP32 AVX2 max (branchless ReLU).
    public mutating func vmaxpsYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        emit(
            [0xC5, 0x80 | (vvvv << 3) | 0x04, 0x5F, Self.modrm(mod: 3, reg: dst, rm: src2)],
            "vmaxps ymm\(dst), ymm\(src1), ymm\(src2)"
        )
    }

    /// `vfmadd231ps ymm(dst), ymm(src1), ymm(src2)` — 8-wide FMA3 (`dst = src1 * src2 + dst`).
    public mutating func vfmadd231psYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        emit(
            [0xC4, 0xE2, (vvvv << 3) | 0x05, 0xB8, Self.modrm(mod: 3, reg: dst, rm: src2)],
            "vfmadd231ps ymm\(dst), ymm\(src1), ymm\(src2)"
        )
    }
}
