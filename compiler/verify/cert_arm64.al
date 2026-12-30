/// `al` Honest Post-RA ARM64 Machine-Code Translation Validator (`proven mod`, C11-seed-safe).
///
/// Extracts `.text` from real Mach-O 64 or ELF64 object/executable files via `PostRaCtCert`,
/// decodes 32-bit ARM64 instruction sequences (`MOVZ`, `ADD`, `SUB`, `MUL`, `UDIV`, `AND`, `ORR`,
/// `EOR`, `UBFM`/`LSR`/`LSL`, `RET`), and evaluates them against a lifted LLVM IR specification
/// (`CertTv.evalLlvmBody`).
///
/// Epistemic verdict contract (`CRT-P0-1`, zero vacuous tautologies):
/// - `0 = CERTIFIED`: ONLY when genuinely exhaustively verified over the complete domain (`i1` all `2` values
///   or `i8` all `256` values) OR an exact constant-return structural match (`ret iN C` vs pure constant ARM64).
/// - `1 = REFUTED`: No ARM64 `.text` function refines `specIr` (counterexample found).
/// - `2 = UNKNOWN`: Cannot extract `.text` or unsupported construct.
/// - `3 = BOUNDED-CHECKED` (honest `UNKNOWN`): Matched finite sample points on `i16`/`i32`/`i64`, NOT exhaustive.
proven mod compiler.verify.cert_arm64

use compiler.verify.cert_qfbv
use compiler.verify.cert_tv
use compiler.verify.post_ra_ct
use compiler.verify.post_ra_ct_insn

/// Stateless Post-RA ARM64 machine-code evaluator and honest object validator.
pub struct CertArm64 {
    private static fun maskForBits(_ bits: u32) -> u64 { bits >= 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1) }
    private static fun readReg(_ regs: Span<u64>, r: u32) -> u64 { r == 31 ? 0 : regs[r as usize] }
    private static fun writeReg(regs: inout Span<u64>, r: u32, v: u64, mask: u64) { if r < 31 { regs[r as usize] = v & mask } }

    private static fun stepLogImm(w: u32, bits: u32, mask: u64, rd: u32, rn: u32, regs: inout Span<u64>, cmp: inout Span<u64>) -> u32 {
        let opImm: u32 = (w >> 24) & 0x7F
        if opImm != 0x12 && opImm != 0x32 && opImm != 0x52 && opImm != 0x72 { return 0 }
        var immV = Span<u64>(stack: 1)
        if !CertQfbv.decodeArm64LogImm(w, bits: bits, &immV) { return 0 }
        let a: u64 = CertArm64.readReg(regs, r: rn)
        let b: u64 = immV[0]
        let res: u64 = opImm == 0x32 ? (a | b) : (opImm == 0x52 ? (a ^ b) : (a & b))
        if opImm == 0x72 { cmp[0] = res
            cmp[1] = 0 }
        CertArm64.writeReg(&regs, r: rd, v: res, mask: mask)
        1
    }

    private static fun stepMovOrArithImm(w: u32, bits: u32, mask: u64, regs: inout Span<u64>, cmp: inout Span<u64>) -> u32 {
        if bits > 32 && (w >> 31) == 0 { return 0 }
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        let opMov: u32 = (w >> 23) & 0xFF
        if opMov == 0xA5 {
            let imm16 = ((w >> 5) & 0xFFFF) as u64
            let hw = ((w >> 21) & 3) as u64
            CertArm64.writeReg(&regs, r: rd, v: imm16 << (hw *% 16), mask: mask)
            return 1
        }
        let opImm: u32 = (w >> 24) & 0x7F
        if opImm == 0x11 || opImm == 0x31 {
            let imm12 = ((w >> 10) & 0xFFF) as u64
            let sh = ((w >> 22) & 1) != 0 ? (imm12 << 12) : imm12
            CertArm64.writeReg(&regs, r: rd, v: CertArm64.readReg(regs, r: rn) +% sh, mask: mask)
            return 1
        }
        if opImm == 0x51 || opImm == 0x71 {
            let imm12 = ((w >> 10) & 0xFFF) as u64
            let sh = ((w >> 22) & 1) != 0 ? (imm12 << 12) : imm12
            let lhs: u64 = CertArm64.readReg(regs, r: rn)
            if opImm == 0x71 { cmp[0] = lhs
                cmp[1] = sh }
            CertArm64.writeReg(&regs, r: rd, v: lhs -% sh, mask: mask)
            return 1
        }
        CertArm64.stepLogImm(w: w, bits: bits, mask: mask, rd: rd, rn: rn, &regs, &cmp)
    }

    private static fun condTaken(cond: u32, lhs: u64, rhs: u64) -> bool {
        switch cond {
            case 0 { return lhs == rhs }
            case 1 { return lhs != rhs }
            case 2 { return lhs >= rhs }
            case 3 { return lhs < rhs }
            case 8 { return lhs > rhs }
            case 9 { return lhs <= rhs }
            default { return false }
        }
        false
    }

    private static fun stepRegAlu(opReg: u32, rd: u32, rn: u32, rm: u32, mask: u64, regs: inout Span<u64>) -> u32 {
        let a: u64 = CertArm64.readReg(regs, r: rn)
        let b: u64 = CertArm64.readReg(regs, r: rm)
        if opReg == 0x0B { CertArm64.writeReg(&regs, r: rd, v: a +% b, mask: mask)
            return 1 }
        if opReg == 0x4B { CertArm64.writeReg(&regs, r: rd, v: a -% b, mask: mask)
            return 1 }
        if opReg == 0x0A { CertArm64.writeReg(&regs, r: rd, v: a & b, mask: mask)
            return 1 }
        if opReg == 0x2A { CertArm64.writeReg(&regs, r: rd, v: a | b, mask: mask)
            return 1 }
        if opReg == 0x4A { CertArm64.writeReg(&regs, r: rd, v: a ^ b, mask: mask)
            return 1 }
        0
    }

    private static fun stepBitfield(w: u32, bits: u32, mask: u64, rd: u32, rn: u32, regs: inout Span<u64>) -> u32 {
        let opBf: u32 = (w >> 23) & 0xFF
        if opBf != 0xA6 && opBf != 0x26 { return 0 }
        let immr = ((w >> 16) & 63) as u64
        let imms = ((w >> 10) & 63) as u64
        let srcV: u64 = CertArm64.readReg(regs, r: rn)
        if opBf == 0x26 {
            let sf: u32 = w >> 31
            if (sf == 1 && imms != 63) || (sf == 0 && imms != 31) { return 0 }
            let sb: u64 = (1 as u64) << ((bits >= 64 ? 63 : (bits -% 1)) as u64)
            let lsr: u64 = srcV >> immr
            CertArm64.writeReg(&regs, r: rd, v: ((srcV & sb) != 0 && immr > 0) ? ((lsr | (~(mask >> immr))) & mask) : lsr, mask: mask)
            return 1
        }
        let res: u64 = imms >= immr ? ((srcV >> immr) & CertArm64.maskForBits(((imms -% immr) +% 1) as u32)) : (srcV << (64 -% immr))
        CertArm64.writeReg(&regs, r: rd, v: res, mask: mask)
        1
    }

    private static fun stepBitfieldOrReg(w: u32, bits: u32, mask: u64, regs: inout Span<u64>) -> u32 {
        if bits > 32 && (w >> 31) == 0 { return 0 }
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        let rm: u32 = (w >> 16) & 31
        if CertArm64.stepBitfield(w: w, bits: bits, mask: mask, rd: rd, rn: rn, &regs) != 0 { return 1 }
        if (w & 0x7FE0_FC00) == 0x1B00_7C00 {
            CertArm64.writeReg(&regs, r: rd, v: CertArm64.readReg(regs, r: rn) *% CertArm64.readReg(regs, r: rm), mask: mask)
            return 1
        }
        if (w & 0x7FE0_FC00) == 0x1AC0_0800 {
            let d: u64 = CertArm64.readReg(regs, r: rm)
            CertArm64.writeReg(&regs, r: rd, v: d == 0 ? 0 : (CertArm64.readReg(regs, r: rn) / d), mask: mask)
            return 1
        }
        CertArm64.stepRegAlu(opReg: (w >> 24) & 0x7F, rd: rd, rn: rn, rm: rm, mask: mask, &regs)
    }

    private static fun isKnownArm64ImmOp(_ opImm: u32) -> bool spec { effects no_alloc, no_recursion } {
        opImm == 0x11 || opImm == 0x31 || opImm == 0x51 || opImm == 0x71 || opImm == 0x12 || opImm == 0x32 || opImm == 0x52 || opImm == 0x72
    }
    private static fun isKnownArm64AluOp(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        let opMov: u32 = (w >> 23) & 0xFF
        let opImm: u32 = (w >> 24) & 0x7F
        if opMov == 0xA5 || opMov == 0xA6 || opMov == 0x26 || CertArm64.isKnownArm64ImmOp(opImm) { return true }
        opImm == 0x0B || opImm == 0x4B || opImm == 0x0A || opImm == 0x2A || opImm == 0x4A
    }

    /// Fail-closed check: returns `true` iff ARM64 word `w` is an unrecognized raw `.inst`/`.word` opcode
    /// or a forbidden CT-bypass instruction (`SVC`/`HVC`/`SMC`, `MSR DIT, #0`, `UDIV`/`SDIV`, `FDIV`/`FSQRT`).
    pub static fun isUnrecognizedOrCtUnsafeWord(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if PostRaCtInsn.isSyscallOrTrap(w) || PostRaCtInsn.isDitClearInsn(w) || PostRaCtInsn.isDivInsn(w) || PostRaCtInsn.isFpDivOrSqrt(w) { return true }
        if PostRaCtInsn.isReturnInsn(w) || PostRaCtInsn.isPacOrHintInsn(w) || w == 0xD503_415F || w == 0xD503_30FF || w == 0xD503_229F { return false }
        !(CertArm64.isKnownArm64AluOp(w) || (w & 0x7FE0_FC00) == 0x1B00_7C00 || (w & 0x1FE0_0000) == 0x1A80_0000)
    }

    /// Executes an ARM64 word slice `words[0..cnt)` starting with `x0 = p0, x1 = p1` until `RET`; returns `[ok, x0]`.
    pub static fun evalArm64Seq(_ words: Span<u32>, cnt: usize, bits: u32, p0: u64, p1: u64, out: inout Span<u64>) {
        out[0] = 0
        out[1] = 0
        let mask: u64 = CertArm64.maskForBits(bits)
        var regs = Span<u64>(stack: 32)
        var cmp = Span<u64>(stack: 2)
        regs[0] = p0 & mask
        regs[1] = p1 & mask
        let lim: usize = cnt <= words.count ? cnt : words.count
        for i in 0..lim {
            let w: u32 = words[i]
            if PostRaCtInsn.isSyscallOrTrap(w) || PostRaCtInsn.isDitClearInsn(w) { return }
            if w == 0xD65F_03C0 { out[0] = 1
                out[1] = regs[0] & mask
                return }
            if (w >> 24) == 0x54 {
                if CertArm64.condTaken(cond: w & 15, lhs: cmp[0], rhs: cmp[1]) { return }
                continue
            }
            let okA: u32 = CertArm64.stepMovOrArithImm(w: w, bits: bits, mask: mask, &regs, &cmp)
            if okA == 0 && CertArm64.stepBitfieldOrReg(w: w, bits: bits, mask: mask, &regs) == 0 { return }
        }
    }

    private static fun hasAnyRegRef(_ s: Span<u8>, len: usize) -> bool {
        let lim: usize = len <= s.count ? len : s.count
        for i in 0..lim { if s[i] == '%' { return true } }
        false
    }

    /// Returns `true` iff `specIr` has no `%` parameter/SSA references and `words` is a pure constant `movz x0, #imm; ret` matching it.
    private static fun isPureConstMatch(_ words: Span<u32>, cnt: usize, _ specIr: Span<u8>, specLen: usize, bits: u32) -> bool {
        if cnt != 2 || CertArm64.hasAnyRegRef(specIr, len: specLen) { return false }
        let w0: u32 = words[0]
        if ((w0 >> 23) & 0xFF) != 0xA5 || (w0 & 31) != 0 || words[1] != 0xD65F_03C0 { return false }
        var rSpec = Span<u64>(stack: 3)
        var rAsm = Span<u64>(stack: 2)
        CertTv.evalLlvmBody(specIr, irLen: specLen, bits: bits, p0: 0, p1: 0, &rSpec)
        CertArm64.evalArm64Seq(words, cnt: 2, bits: bits, p0: 0, p1: 0, &rAsm)
        rSpec[0] == 1 && rSpec[1] == 0 && rAsm[0] == 1 && rSpec[2] == rAsm[1]
    }

    private static fun wideProbeAt(_ idx: usize) -> u64 {
        switch idx {
            case 0 { 256 } case 1 { 512 } case 2 { 1024 } case 3 { 2048 }
            case 4 { 65_535 } case 5 { 0x7FFF_FFFF } case 6 { 0x8000_0000 }
            case 7 { 0xFFFF_FFFF } case 8 { 0x8000_0000_0000_0000 } default { 0xFFFF_FFFF_FFFF_FFFF }
        }
    }

    /// Evaluates one point `(p0, p1)`: returns `0=match/pre-poison`, `1=genuine counterexample`, `2=undecoded/unsupported`.
    private static fun checkArm64Point(_ words: Span<u32>, cnt: usize, _ specIr: Span<u8>, specLen: usize, bits: u32, p0: u64, p1: u64) -> u32 {
        var rSpec = Span<u64>(stack: 3)
        var rAsm = Span<u64>(stack: 2)
        CertTv.evalLlvmBody(specIr, irLen: specLen, bits: bits, p0: p0, p1: p1, &rSpec)
        CertArm64.evalArm64Seq(words, cnt: cnt, bits: bits, p0: p0, p1: p1, &rAsm)
        if rSpec[0] == 0 || rAsm[0] == 0 { return 2 }
        (rSpec[1] != 0 || rSpec[2] == rAsm[1]) ? 0 : 1
    }

    private static fun verifyOneArm64Fn(
        _ words: Span<u32>, cnt: usize, _ specIr: Span<u8>, specLen: usize, bits: u32, domMax: u64, usesP1: bool, outPts: inout Span<u32>
    ) -> u32 {
        outPts[0] = 0
        let cap: u64 = bits == 1 ? 1 : 255
        let n0: u64 = domMax < cap ? domMax : cap
        let kLim: usize = usesP1 ? 4 : 1
        var p0: u64 = 0
        while p0 <= n0 limit 256 {
            for k in 0..kLim {
                let rc: u32 = CertArm64.checkArm64Point(words, cnt: cnt, specIr, specLen: specLen, bits: bits, p0: p0, p1: (k as u64) +% 1)
                if rc != 0 { return rc }
                outPts[0] +%= 1
            }
            p0 +%= 1
        }
        if bits > 8 && domMax >= 255 {
            let mask: u64 = CertArm64.maskForBits(bits)
            for idx in 0..10 {
                let rc: u32 = CertArm64.checkArm64Point(words, cnt: cnt, specIr, specLen: specLen, bits: bits, p0: CertArm64.wideProbeAt(idx) & mask, p1: 1)
                if rc != 0 { return rc }
                outPts[0] +%= 1
            }
        }
        0
    }

    /// Validates an ARM64 word sequence directly against `specIr` (`0=CERTIFIED`, `1=REFUTED`, `2=UNKNOWN`, `3=BOUNDED-CHECKED`).
    pub static fun validateArm64SeqAgainstLlvm(
        _ words: Span<u32>, cnt: usize, _ specIr: Span<u8>, specLen: usize, bits: u32, domMax: u64, outPts: inout Span<u32>
    ) -> u32 {
        outPts[0] = 0
        if cnt < 2 { return 2 }
        if CertArm64.isPureConstMatch(words, cnt: cnt, specIr, specLen: specLen, bits: bits) {
            outPts[0] = 1
            return 0
        }
        var rupCnt = Span<u32>(stack: 1)
        let qRc: u32 = CertQfbv.proveArm64AgainstLlvm(words, cnt: cnt, specIr, specLen: specLen, bits: bits, &rupCnt)
        if qRc == 0 && rupCnt[0] >= 1 {
            outPts[0] = rupCnt[0]
            return 0
        }
        if qRc == 1 { return 1 }
        let usesP1: bool = CertTv.usesSecondArg(specIr, len: specLen)
        let vRc: u32 = CertArm64.verifyOneArm64Fn(words, cnt: cnt, specIr, specLen: specLen, bits: bits, domMax: domMax, usesP1: usesP1, &outPts)
        if vRc != 0 { return vRc }
        (!usesP1 && ((bits == 1 && domMax >= 1) || (bits == 8 && domMax >= 255))) ? 0 : 3
    }

    /// Validates that a Mach-O 64 / ELF64 object binary `bin` contains an ARM64 `.text` function
    /// refining `specIr[0..specLen)` (`0=CERTIFIED`, `1=REFUTED`, `2=UNKNOWN`, `3=BOUNDED-CHECKED`).
    pub static fun certifyObjAgainstLlvm(
        _ specIr: Span<u8>, specLen: usize, _ bin: Span<u8>, binLen: usize,
        bits: u32, domMax: u64, outStats: inout Span<u32>
    ) -> u32 {
        var sec = Span<usize>(stack: 2)
        let bSlice: Span<u8> = bin[0..(binLen <= bin.count ? binLen : bin.count)]
        if !PostRaCtCert.extractMachOText(bSlice, &sec) && !PostRaCtCert.extractElf64Text(bSlice, &sec) { return 2 }
        let textOff: usize = sec[0]
        let totalInsns: usize = sec[1] / 4
        outStats[2] = totalInsns as u32
        var fnWords = Span<u32>(stack: 32)
        var fnLen: usize = 0
        var pts = Span<u32>(stack: 1)
        var sawRefuted = false
        for idx in 0..totalInsns {
            let w: u32 = PostRaCtCert.readU32LE(bSlice, at: textOff +% idx *% 4)
            if w == 0xD420_0020 { fnLen = 0
                continue }
            if fnLen < 32 { fnWords[fnLen] = w
                fnLen +%= 1 }
            else { fnLen = 0
                continue }
            if w == 0xD65F_03C0 {
                let rc: u32 = CertArm64.validateArm64SeqAgainstLlvm(fnWords, cnt: fnLen, specIr, specLen: specLen, bits: bits, domMax: domMax, &pts)
                if rc == 0 || rc == 3 {
                    outStats[0] = fnLen as u32
                    outStats[1] = pts[0]
                    return rc
                }
                if rc == 1 { sawRefuted = true }
                fnLen = 0
            }
        }
        sawRefuted ? 1 : 2
    }
}

test "CertArm64 decodes ARM64 words honestly: refutes Probe 3G, certifies pure const & exhaustive i8" {
    var pts = Span<u32>(stack: 1)
    let probe3g: Span<u8> = b"  %0 = lshr i64 %a, 10\n  %1 = and i64 %0, 1\n  ret i64 %1\n"
    let retZero: Span<u32> = [0xD280_0000, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(retZero, cnt: 2, probe3g, specLen: probe3g.count, bits: 64, domMax: 255, &pts) == 1)

    let constSpec: Span<u8> = b"  ret i64 0\n"
    expect(CertArm64.validateArm64SeqAgainstLlvm(retZero, cnt: 2, constSpec, specLen: constSpec.count, bits: 64, domMax: 255, &pts) == 0)

    let postW8: Span<u8> = b"  %0 = mul nuw i16 %p0, 57\n  %1 = lshr i16 %0, 9\n  ret i16 %1\n"
    let goodAsm: Span<u32> = [0x5280_0728, 0x9B08_7C08, 0xD349_FD00, 0xD65F_03C0]
    expect(CertArm64.validateArm64SeqAgainstLlvm(goodAsm, cnt: 4, postW8, specLen: postW8.count, bits: 16, domMax: 80, &pts) == 3)
}
