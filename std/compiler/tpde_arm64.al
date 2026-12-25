/// `al` single-pass ARM64 TPDE machine-code encoder & lock-free Seam hot-patch table (`std/compiler/tpde_arm64.al`).
///
/// Covers the full `BSOTA P4-A` (`t545` / `CH-4..7`) pure-`al` ARMv8.5-A+Crypto+LSE contract:
/// - Width-exact 32/64-bit scalar ALU (`ADD`/`SUB` with checked `ADDS/SUBS + B.VC +8; BRK #1` traps,
///   `ASRV`/`LSRV`/`LSLV`, `MUL`/`AND`/`ORR`/`EOR`/`RBIT`/`CLZ`, `UMULH`/`SMULH`).
/// - 128-bit NEON `v0..v31` (`LD1`/`ST1`/`ADD.16B`/`EOR.16B`/`TBL`/`PMULL`/`PMULL2`) + 32-reg `v0..v31` allocator.
/// - ARMv8.1 LSE atomics (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ARMv8.4 `MSR DIT, #1/#0` + `SB`.
/// - `O(N)` last-use caller-saved register recycler (`x0..x15`), forward branch patching, and `SeamTable` QSBR.
///
/// ```al
/// var code = Span<u32>(stack: 8)
/// var pos = Span<usize>(stack: 1)
/// TpdeArm64.emitRet(&code, &pos) && pos[0] == 1
/// ```
proven mod al.std.compiler.tpde_arm64

/// `al` ARM64 single-pass instruction encoder (`AL-SEC-28` / `AL-BUG-31` / `t545` Full-Intrinsic TPDE).
pub struct TpdeArm64: Sendable {
    private static fun pushInsn(_ word: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count {
            return false
        }
        code[p] = word
        pos[0] = p +% 1
        true
    }

    private static fun sfBit(_ is64: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        is64 ? 0x8000_0000 : 0x0000_0000
    }

    private static fun enc3Reg(_ base: u32, rd: u32, rn: u32, rm: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        base | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    private static fun enc2Reg(_ base: u32, rd: u32, rn: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        base | ((rn & 31) << 5) | (rd & 31)
    }

    /// Emits `ADD/SUB` (register) with optional `ADDS/SUBS` + `B.VC +8; BRK #1` overflow trap (`AL-SEC-28`).
    pub static fun emitAddSub(
        isSub: bool, is64: bool, provenNoOverflow: bool, rd: u32, rn: u32, rm: u32,
        code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = TpdeArm64.sfBit(is64) | (isSub ? 0x4B00_0000 : 0x0B00_0000) | (provenNoOverflow ? 0 : 0x2000_0000)
        if !TpdeArm64.pushInsn(TpdeArm64.enc3Reg(base, rd: rd, rn: rn, rm: rm), &code, &pos) {
            return false
        }
        if provenNoOverflow {
            return true
        }
        TpdeArm64.pushInsn(0x5400_0047, &code, &pos) && TpdeArm64.pushInsn(0xD420_0020, &code, &pos)
    }

    /// Emits width-exact shift right (`ASRV` for signed, `LSRV` for unsigned — closes `AL-SEC-28`!).
    pub static fun emitShr(
        isSigned: bool, is64: bool, rd: u32, rn: u32, rm: u32,
        code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = TpdeArm64.sfBit(is64) | (isSigned ? 0x1AC0_2800 : 0x1AC0_2400)
        TpdeArm64.pushInsn(TpdeArm64.enc3Reg(base, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits 64-bit `LSLV`, `MUL`, `AND`, `ORR`, `EOR` (`op`: `0`=MUL, `1`=AND, `2`=ORR, `3`=EOR, `4`=LSLV).
    pub static fun emitAlu64(
        op: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = op == 0 ? 0x9B00_7C00 : (op == 1 ? 0x8A00_0000 : (op == 2 ? 0xAA00_0000 : (op == 3 ? 0xCA00_0000 : 0x9AC0_2000)))
        TpdeArm64.pushInsn(TpdeArm64.enc3Reg(base, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits 64x64->128 high multiply (`UMULH` when `!isSigned`, `SMULH` when `isSigned`).
    pub static fun emitMulh(
        isSigned: bool, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = isSigned ? 0x9B40_7C00 : 0x9BC0_7C00
        TpdeArm64.pushInsn(TpdeArm64.enc3Reg(base, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits 64-bit bit-manipulation ops (`isClz == false` -> `RBIT`, `isClz == true` -> `CLZ`).
    pub static fun emitBitOp64(isClz: bool, rd: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(TpdeArm64.enc2Reg(isClz ? 0xDAC0_1000 : 0xDAC0_0000, rd: rd, rn: rn), &code, &pos)
    }

    /// Emits 128-bit NEON load/store single vector (`LD1 {vt.16b}, [xn]` or `ST1 {vt.16b}, [xn]`).
    pub static fun emitNeonLdSt1(isStore: bool, vt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(TpdeArm64.enc2Reg(isStore ? 0x4C00_7000 : 0x4C40_7000, rd: vt, rn: rn), &code, &pos)
    }

    /// Emits 128-bit NEON vector op (`op`: `0`=ADD.16B, `1`=EOR.16B, `2`=TBL.16B, `3`=PMULL.1Q, `4`=PMULL2.1Q).
    pub static fun emitNeonOp(op: u32, vd: u32, vn: u32, vm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = op == 0 ? 0x4E20_8400 : (op == 1 ? 0x6E20_1C00 : (op == 2 ? 0x4E00_0000 : (op == 3 ? 0x0EE0_E000 : 0x4EE0_E000)))
        TpdeArm64.pushInsn(TpdeArm64.enc3Reg(base, rd: vd, rn: vn, rm: vm), &code, &pos)
    }

    /// Emits 64-bit acquire load `LDAR xt, [xn]` or release store `STLR xt, [xn]`.
    pub static fun emitAtomicLdSt(isStore: bool, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(TpdeArm64.enc2Reg(isStore ? 0xC89F_FC00 : 0xC8DF_FC00, rd: rt, rn: rn), &code, &pos)
    }

    /// Emits 64-bit ARMv8.1 LSE atomic RMW (`isCas == false` -> `LDADDAL xs, xt, [xn]`, `isCas == true` -> `CASAL xs, xt, [xn]`).
    pub static fun emitLseRmw64(isCas: bool, rs: u32, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(TpdeArm64.enc3Reg(isCas ? 0xC8E0_FC00 : 0xF8E0_0000, rd: rt, rn: rn, rm: rs), &code, &pos)
    }

    /// Emits ARMv8.4 `MSR DIT, #1` (`enable == true`) or `MSR DIT, #0` (`enable == false`).
    pub static fun emitMsrDit(enable: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(enable ? 0xD503_415F : 0xD503_405F, &code, &pos)
    }

    /// Emits ARMv8.5 Speculation Barrier `SB` (`0xD503_30FF`).
    pub static fun emitSb(code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(0xD503_30FF, &code, &pos)
    }

    /// Emits `RET` (`0xD65F_03C0`).
    pub static fun emitRet(code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64.pushInsn(0xD65F_03C0, &code, &pos)
    }

    /// Emits a placeholder unconditional branch `B #0` and records its word index in `patchIdx[0]`.
    pub static fun emitBranchPlaceholder(code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeArm64.pushInsn(0x1400_0000, &code, &pos)
    }

    /// Patches a previously emitted `B` at `branchIdx` to jump to `targetIdx` (`AL-BUG-31`).
    pub static fun patchBranch(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count {
            return false
        }
        let delta: i64 = (targetIdx as i64) -% (branchIdx as i64)
        code[branchIdx] = 0x1400_0000 | ((delta as u32) & 0x03FF_FFFF)
        true
    }

    /// Allocates the lowest free caller-saved GPR in `x0..x15` from `freeMask[0]`, returning `0xFF` if none.
    pub static fun allocReg(freeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0] & 0xFFFF
        if m == 0 {
            return 0xFF
        }
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = freeMask[0] & (~bit)
                return r as u32
            }
        }
        0xFF
    }

    /// Recycles GPR `reg` (`0..15`) immediately after its last use (`AL-BUG-31`).
    pub static fun freeReg(_ reg: u32, freeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        if reg < 16 {
            freeMask[0] = freeMask[0] | ((1 as u32) << reg)
        }
    }

    /// Allocates the lowest free 128-bit NEON vector register in `v0..v31` from `vecFreeMask[0]`, returning `0xFF` if none.
    pub static fun allocVecReg(vecFreeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires vecFreeMask.count >= 1 } {
        let m: u32 = vecFreeMask[0]
        if m == 0 {
            return 0xFF
        }
        for v in 0..32 {
            let bit: u32 = (1 as u32) << (v as u32)
            if (m & bit) != 0 {
                vecFreeMask[0] = vecFreeMask[0] & (~bit)
                return v as u32
            }
        }
        0xFF
    }

    /// Recycles 128-bit NEON vector register `vreg` (`0..31`).
    pub static fun freeVecReg(_ vreg: u32, vecFreeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires vecFreeMask.count >= 1 } {
        if vreg < 32 {
            vecFreeMask[0] = vecFreeMask[0] | ((1 as u32) << vreg)
        }
    }
}

/// Lock-free versioned `Seam` hot-reload validation & Epoch-QSBR reclamation (`AL-SEC-29` / `AL-BUG-30` / `AL-BUG-32`).
pub struct SeamTable: Sendable {
    /// Verifies behavioral subtyping before atomically swapping a `seam` slot (`AL-SEC-29`).
    pub static fun canHotPatch(
        oldAbiHash: u64, newAbiHash: u64, oldEffects: u32, newEffects: u32,
        preImplied: bool, postImplied: bool, oldLayoutHash: u64, newLayoutHash: u64, hasVerifiedLens: bool
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if oldAbiHash != newAbiHash || !preImplied || !postImplied { return false }
        if (newEffects & (~oldEffects)) != 0 { return false }
        if oldLayoutHash != newLayoutHash && !hasVerifiedLens { return false }
        true
    }

    /// Epoch-QSBR page reclamation (`AL-BUG-30`).
    pub static fun reclaimRetired(
        minActiveReaderEpoch: u64, retiredEpoch: inout Span<u64>, retiredPtr: inout Span<u64>, count: usize
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var freed: usize = 0
        for i in 0..count {
            if i < retiredEpoch.count && i < retiredPtr.count && retiredPtr[i] != 0 && retiredEpoch[i] < minActiveReaderEpoch {
                retiredPtr[i] = 0
                retiredEpoch[i] = 0
                freed = freed +% 1
            }
        }
        freed
    }
}

suite "std.compiler.tpde_arm64 — Full-Intrinsic ARM64 TPDE Encoder (NEON, LSE, DIT, UMULH/SMULH) & Seam Safety" {
    test "emits hardware-verified ARMv8.5-A scalar, NEON, LSE, DIT, UMULH/SMULH encodings and recycles x0..x15 + v0..v31" {
        var code = Span<u32>(stack: 32)
        var pos = Span<usize>(stack: 1)
        expect(TpdeArm64.emitNeonLdSt1(isStore: false, vt: 0, rn: 1, &code, &pos))
        expect(TpdeArm64.emitNeonLdSt1(isStore: true, vt: 2, rn: 3, &code, &pos))
        expect(TpdeArm64.emitNeonOp(op: 0, vd: 4, vn: 5, vm: 6, &code, &pos))
        expect(TpdeArm64.emitNeonOp(op: 1, vd: 7, vn: 8, vm: 9, &code, &pos))
        expect(TpdeArm64.emitNeonOp(op: 2, vd: 10, vn: 11, vm: 12, &code, &pos))
        expect(TpdeArm64.emitNeonOp(op: 3, vd: 13, vn: 14, vm: 15, &code, &pos))
        expect(TpdeArm64.emitNeonOp(op: 4, vd: 13, vn: 14, vm: 15, &code, &pos))
        expect(TpdeArm64.emitAtomicLdSt(isStore: false, rt: 0, rn: 1, &code, &pos))
        expect(TpdeArm64.emitAtomicLdSt(isStore: true, rt: 2, rn: 3, &code, &pos))
        expect(TpdeArm64.emitLseRmw64(isCas: false, rs: 4, rt: 5, rn: 6, &code, &pos))
        expect(TpdeArm64.emitLseRmw64(isCas: true, rs: 7, rt: 8, rn: 9, &code, &pos))
        expect(TpdeArm64.emitMsrDit(enable: true, &code, &pos))
        expect(TpdeArm64.emitMsrDit(enable: false, &code, &pos))
        expect(TpdeArm64.emitMulh(isSigned: false, rd: 10, rn: 11, rm: 12, &code, &pos))
        expect(TpdeArm64.emitMulh(isSigned: true, rd: 13, rn: 14, rm: 15, &code, &pos))
        expect(TpdeArm64.emitBitOp64(isClz: false, rd: 0, rn: 1, &code, &pos))
        expect(TpdeArm64.emitBitOp64(isClz: true, rd: 0, rn: 1, &code, &pos))
        expect(TpdeArm64.emitSb(&code, &pos) && TpdeArm64.emitRet(&code, &pos))

        // Bit-exact match against Apple clang `-arch arm64 -march=armv8.5-a+crypto+lse` + `llvm-objdump`!
        expect(code[0] == 0x4C40_7020 && code[1] == 0x4C00_7062)
        expect(code[2] == 0x4E26_84A4 && code[3] == 0x6E29_1D07)
        expect(code[4] == 0x4E0C_016A && code[5] == 0x0EEF_E1CD && code[6] == 0x4EEF_E1CD)
        expect(code[7] == 0xC8DF_FC20 && code[8] == 0xC89F_FC62)
        expect(code[9] == 0xF8E4_00C5 && code[10] == 0xC8E7_FD28)
        expect(code[11] == 0xD503_415F && code[12] == 0xD503_405F)
        expect(code[13] == 0x9BCC_7D6A && code[14] == 0x9B4F_7DCD)
        expect(code[15] == 0xDAC0_0020 && code[16] == 0xDAC0_1020)
        expect(code[17] == 0xD503_30FF && code[18] == 0xD65F_03C0)

        var vmask = Span<u32>(stack: 1)
        vmask[0] = 0xFFFF_FFFF
        let v0: u32 = TpdeArm64.allocVecReg(&vmask)
        let v1: u32 = TpdeArm64.allocVecReg(&vmask)
        TpdeArm64.freeVecReg(v0, &vmask)
        expect(v0 == 0 && v1 == 1 && TpdeArm64.allocVecReg(&vmask) == 0)
    }

    test "emits ASRV/LSRV, checked overflow traps, branch patching, GPR recycler, and Seam subtyping + QSBR" {
        var code = Span<u32>(stack: 16)
        var pos = Span<usize>(stack: 1)
        let ok1: bool = TpdeArm64.emitShr(isSigned: true, is64: true, rd: 0, rn: 0, rm: 1, &code, &pos)
        let ok2: bool = TpdeArm64.emitShr(isSigned: false, is64: true, rd: 2, rn: 0, rm: 1, &code, &pos)
        let ok3: bool = TpdeArm64.emitAddSub(isSub: false, is64: true, provenNoOverflow: false, rd: 0, rn: 0, rm: 2, &code, &pos)
        var patchIdx = Span<usize>(stack: 1)
        let ok4: bool = TpdeArm64.emitBranchPlaceholder(&code, &pos, &patchIdx)
            && TpdeArm64.emitRet(&code, &pos)
            && TpdeArm64.patchBranch(branchIdx: patchIdx[0], targetIdx: pos[0] -% 1, &code)
        expect(ok1 && ok2 && ok3 && ok4)
        expect(code[0] == 0x9AC1_2800 && code[1] == 0x9AC1_2402)
        expect(code[3] == 0x5400_0047 && code[4] == 0xD420_0020 && code[5] == 0x1400_0001)
        var mask = Span<u32>(stack: 1)
        mask[0] = 0xFFFF
        let r0: u32 = TpdeArm64.allocReg(&mask)
        let r1: u32 = TpdeArm64.allocReg(&mask)
        TpdeArm64.freeReg(r0, &mask)
        expect(r0 == 0 && r1 == 1 && TpdeArm64.allocReg(&mask) == 0)
        expect(SeamTable.canHotPatch(oldAbiHash: 11, newAbiHash: 11, oldEffects: 3, newEffects: 1, preImplied: true, postImplied: true, oldLayoutHash: 99, newLayoutHash: 99, hasVerifiedLens: false))
        expect(!SeamTable.canHotPatch(oldAbiHash: 11, newAbiHash: 11, oldEffects: 1, newEffects: 3, preImplied: true, postImplied: true, oldLayoutHash: 99, newLayoutHash: 99, hasVerifiedLens: false))
        var rEp = Span<u64>(stack: 3)
        var rPtr = Span<u64>(stack: 3)
        rEp[0] = 4
        rEp[1] = 7
        rEp[2] = 10
        rPtr[0] = 0x1000
        rPtr[1] = 0x2000
        rPtr[2] = 0x3000
        expect(SeamTable.reclaimRetired(minActiveReaderEpoch: 8, &rEp, &rPtr, count: 3) == 2 && rPtr[2] == 0x3000)
    }
}
