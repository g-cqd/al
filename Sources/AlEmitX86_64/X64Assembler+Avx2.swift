/// Hardware-verified 256-bit x86-64 AVX2 VEX encodings (`ymm0`..`ymm7`).
extension X64Assembler {
    /// `vpxor ymm(dst), ymm(src1), ymm(src2)` (256-bit parallel XOR).
    public mutating func vpxorYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        let b2: UInt8 = 0x80 | (vvvv << 3) | 0x04 | 0x01  // R=1, L=1 (256-bit), pp=01 (66)
        emit([0xC5, b2, 0xEF, Self.modrm(mod: 3, reg: dst, rm: src2)], "vpxor ymm\(dst), ymm\(src1), ymm\(src2)")
    }

    /// `vpor ymm(dst), ymm(src1), ymm(src2)` (256-bit parallel bitwise OR).
    public mutating func vporYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        let b2: UInt8 = 0x80 | (vvvv << 3) | 0x04 | 0x01
        emit([0xC5, b2, 0xEB, Self.modrm(mod: 3, reg: dst, rm: src2)], "vpor ymm\(dst), ymm\(src1), ymm\(src2)")
    }

    /// `vpcmpeqb ymm(dst), ymm(src1), ymm(src2)` (32-way parallel byte equality).
    public mutating func vpcmpeqbYmm(_ dst: UInt8, _ src1: UInt8, _ src2: UInt8) {
        let vvvv = (~src1) & 0x0F
        let b2: UInt8 = 0x80 | (vvvv << 3) | 0x04 | 0x01
        emit([0xC5, b2, 0x74, Self.modrm(mod: 3, reg: dst, rm: src2)], "vpcmpeqb ymm\(dst), ymm\(src1), ymm\(src2)")
    }

    /// `vpmovmskb dst32, ymm(src)` (extracts 32-bit lane hit bitmask in 1 instruction!).
    public mutating func vpmovmskb(_ dst: X64Reg, ymm src: UInt8) {
        let b2: UInt8 = (dst.isExt ? 0x00 : 0x80) | 0x78 | 0x04 | 0x01  // vvvv=1111, L=1, pp=01
        emit([0xC5, b2, 0xD7, Self.modrm(mod: 3, reg: dst.low3, rm: src)], "vpmovmskb \(dst.name32), ymm\(src)")
    }

    /// `vmovd xmm(dst), src32` (moves scalar byte register into low lane of XMM register).
    public mutating func vmovdFromReg(_ xmmDst: UInt8, _ src: X64Reg) {
        let b2: UInt8 = 0x80 | 0x78 | 0x01  // R=1, vvvv=1111, L=0, pp=01
        emit([0xC5, b2, 0x6E, Self.modrm(mod: 3, reg: xmmDst, rm: src.low3)], "vmovd xmm\(xmmDst), \(src.name32)")
    }

    /// `vpbroadcastb ymm(dst), xmm(src)` (broadcasts byte across all 32 lanes of YMM!).
    public mutating func vpbroadcastbYmm(_ dst: UInt8, fromXmm src: UInt8) {
        emit(
            [0xC4, 0xE2, 0x7D, 0x78, Self.modrm(mod: 3, reg: dst, rm: src)],
            "vpbroadcastb ymm\(dst), xmm\(src)"
        )
    }

    /// `vmovdqu ymm(dst), ymmword ptr [base + index]` (unaligned 32-byte AVX2 load!).
    public mutating func vmovdquLoadIndexed(_ dst: UInt8, base: X64Reg, index: X64Reg) {
        let rBit: UInt8 = 0x80
        let xBit: UInt8 = index.isExt ? 0x00 : 0x40
        let bBit: UInt8 = base.isExt ? 0x00 : 0x20
        let vex1: UInt8 = rBit | xBit | bBit | 0x01  // map 0F
        let vex2: UInt8 = 0x7E  // W=0, vvvv=1111, L=1 (256-bit), pp=10 (F3)
        emit(
            [
                0xC4, vex1, vex2, 0x6F, Self.modrm(mod: 0, reg: dst, rm: 4),
                Self.sib(scale: 0, index: index.low3, base: base.low3)
            ],
            "vmovdqu ymm\(dst), ymmword ptr [\(base.name64) + \(index.name64)]"
        )
    }

    /// `vptest ymm(a), ymm(b)` (sets ZF=1 iff all 256 bits of `a & b` are zero).
    public mutating func vptestYmm(_ a: UInt8, _ b: UInt8) {
        emit([0xC4, 0xE2, 0x7D, 0x17, Self.modrm(mod: 3, reg: a, rm: b)], "vptest ymm\(a), ymm\(b)")
    }

    /// `vzeroupper` (avoids AVX->SSE transition penalty before returning across ABI boundary).
    public mutating func vzeroupper() {
        emit([0xC5, 0xF8, 0x77], "vzeroupper")
    }
}
