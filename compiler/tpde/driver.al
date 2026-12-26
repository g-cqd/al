/// Pure-`al` Zero-LLVM Single-Pass TPDE Driver (`compiler/tpde/driver.al`, `t623`).
///
/// Lowers flat `LlvmBuilder` SSA IR directly into ARM64 machine code via `TpdeArm64Enc`,
/// executes it in-process under Apple Silicon `MAP_JIT` (`TpdeJit`) with **zero `dlopen(libLLVM)`**,
/// or emits linkable Mach-O/ELF `.o` objects (`TpdeObj`). Cleanly returns `-1` on any unsupported
/// opcode/control-flow so the CLI driver falls back seamlessly to `libLLVM`!
///
/// Strictly C11-seed-safe (`W0207`-clean, zero `al.std.*` imports, zero `pub static let`, zero `Span=[...]`).
mod compiler.tpde.driver

use compiler.emit.llvm_builder
use compiler.emit.llvm_builder_core
use compiler.emit.llvm_ir_ty
use compiler.tpde.arm64
use compiler.tpde.jit
use compiler.tpde.macho

/// Zero-LLVM single-pass ARM64 TPDE lowering & `MAP_JIT` execution driver.
pub struct DriverTpde {
    private static fun regForVreg(_ vreg: u32, _ regMap: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if vreg < 256 && (vreg as usize) < regMap.count && regMap[vreg as usize] != 0xFF {
            return regMap[vreg as usize] as u32
        }
        0xFF
    }

    private static fun allocReg(freeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0] & 0xFFFF
        if m == 0 { return 0xFF }
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = freeMask[0] ^ bit
                return r as u32
            }
        }
        0xFF
    }

    /// Materializes operand `vreg` (either inline immediate `0xC000 | val` or mapped physical GPR) into a register.
    private static fun materializeOperand(
        vreg: u32, scratchReg: u32, _ regMap: Span<u8>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (vreg & 0xC000) == 0xC000 {
            let imm = (vreg & 0x3FFF) as u64
            if !TpdeArm64Enc.emitMovImm64(rd: scratchReg, imm, &code, &pos) { return 0xFF }
            return scratchReg
        }
        DriverTpde.regForVreg(vreg, regMap)
    }

    private static fun icmpCondCode(_ opCode: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        switch opCode {
            case 15 { 0 }  // EQ
            case 16 { 1 }  // NE
            case 17 { 3 }  // ULT -> CC/LO
            case 18 { 9 }  // ULE -> LS
            case 19 { 8 }  // UGT -> HI
            case 20 { 2 }  // UGE -> CS/HS
            case 50 { 11 } // SLT -> LT
            case 51 { 13 } // SLE -> LE
            case 52 { 12 } // SGT -> GT
            default { 10 } // SGE -> GE
        }
    }

    private static fun lowerArithOrBit(
        opCode: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if opCode == 5 || opCode == 6 {
            return TpdeArm64Enc.emitAddSub(isSub: opCode == 6, is64: true, provenNoOverflow: true, rd: rd, rn: rn, rm: rm, &code, &pos)
        }
        if opCode == 9 || opCode == 48 {
            return TpdeArm64Enc.emitAlu64(op: opCode == 9 ? 7 : 8, rd: 16, rn: rn, rm: rm, &code, &pos)
                && TpdeArm64Enc.emitMsub64(rd: rd, rn: 16, rm: rm, ra: rn, &code, &pos)
        }
        let alu: u32 = opCode == 7 ? 0 : (opCode == 8 ? 7 : (opCode == 47 ? 8 : (opCode == 49 ? 6 : (opCode -% 9))))
        TpdeArm64Enc.emitAlu64(op: alu, rd: rd, rn: rn, rm: rm, &code, &pos)
    }

    private static fun lowerCmpOrSelect(
        opCode: u32, dst: u32, lhs: u32, rhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let rd: u32 = DriverTpde.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 23 {
            let condR: u32 = DriverTpde.materializeOperand(lhs, scratchReg: 16, regMap, &code, &pos)
            let tR: u32 = DriverTpde.materializeOperand(rhs, scratchReg: 17, regMap, &code, &pos)
            let fR: u32 = DriverTpde.materializeOperand((aux & 0xFFFF) as u32, scratchReg: 15, regMap, &code, &pos)
            if condR == 0xFF || tR == 0xFF || fR == 0xFF { return false }
            return TpdeArm64Enc.emitCmp64(rn: condR, rm: 31, &code, &pos)
                && TpdeArm64Enc.emitCsel64(rd: rd, rn: tR, rm: fR, cond: 1, &code, &pos)
        }
        let rn: u32 = DriverTpde.materializeOperand(lhs, scratchReg: 16, regMap, &code, &pos)
        let rm: u32 = DriverTpde.materializeOperand(rhs, scratchReg: 17, regMap, &code, &pos)
        if rn == 0xFF || rm == 0xFF { return false }
        TpdeArm64Enc.emitCmp64(rn: rn, rm: rm, &code, &pos)
            && TpdeArm64Enc.emitCset64(rd: rd, cond: DriverTpde.icmpCondCode(opCode), &code, &pos)
    }

    private static fun lowerCastOrConst(
        opCode: u32, dst: u32, lhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let rd: u32 = DriverTpde.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 1 { return TpdeArm64Enc.emitMovImm64(rd: rd, aux, &code, &pos) }
        let rn: u32 = DriverTpde.materializeOperand(lhs, scratchReg: 16, regMap, &code, &pos)
        rn != 0xFF && TpdeArm64Enc.emitMovReg(rd: rd, rn: rn, &code, &pos)
    }

    private static fun lowerReturnInst(
        opCode: u32, lhs: u32, _ regMap: Span<u8>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if opCode == 31 {
            let rv: u32 = DriverTpde.materializeOperand(lhs, scratchReg: 0, regMap, &code, &pos)
            return rv != 0xFF && TpdeArm64Enc.emitMovReg(rd: 0, rn: rv, &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos)
        }
        (opCode == 32 || opCode == 39) && TpdeArm64Enc.emitMovImm64(rd: 0, 0, &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos)
    }

    private static fun lowerSimpleInst(
        opCode: u32, dst: u32, lhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        if opCode == 0 { return true }
        if opCode == 33 {
            let pReg = (aux & 7) as u32
            if (dst as usize) >= regMap.count { return false }
            regMap[dst as usize] = pReg as u8
            freeMask[0] = freeMask[0] & (~((1 as u32) << pReg))
            return true
        }
        if opCode == 1 || opCode == 21 || opCode == 22 || opCode == 54 {
            return DriverTpde.lowerCastOrConst(opCode: opCode, dst: dst, lhs: lhs, aux: aux, &regMap, &freeMask, &code, &pos)
        }
        DriverTpde.lowerReturnInst(opCode: opCode, lhs: lhs, regMap, &code, &pos)
    }

    private static fun isSimpleOp(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode == 0 || opCode == 1 || opCode == 21 || opCode == 22 || opCode == 54
            || opCode == 31 || opCode == 32 || opCode == 33 || opCode == 39
    }

    private static fun isArithBitOp(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (opCode >= 5 && opCode <= 14) || opCode == 47 || opCode == 48 || opCode == 49
    }

    private static fun lowerOneInst(
        w0: u64, aux: u64, regMap: inout Span<u8>, freeMask: inout Span<u32>,
        code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let opCode = (w0 & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        if DriverTpde.isSimpleOp(opCode) {
            return DriverTpde.lowerSimpleInst(opCode: opCode, dst: dst, lhs: lhs, aux: aux, &regMap, &freeMask, &code, &pos)
        }
        if (opCode >= 15 && opCode <= 20) || (opCode >= 50 && opCode <= 53) || opCode == 23 {
            return DriverTpde.lowerCmpOrSelect(opCode: opCode, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &regMap, &freeMask, &code, &pos)
        }
        if DriverTpde.isArithBitOp(opCode) {
            let rn: u32 = DriverTpde.materializeOperand(lhs, scratchReg: 16, regMap, &code, &pos)
            let rm: u32 = DriverTpde.materializeOperand(rhs, scratchReg: 17, regMap, &code, &pos)
            let rd: u32 = DriverTpde.allocReg(&freeMask)
            if rn == 0xFF || rm == 0xFF || rd == 0xFF || (dst as usize) >= regMap.count { return false }
            regMap[dst as usize] = rd as u8
            return DriverTpde.lowerArithOrBit(opCode: opCode, rd: rd, rn: rn, rm: rm, &code, &pos)
        }
        false
    }

    /// Lowers a flat `LlvmBuilder` SSA IR function (`ir[0..instCount*2)`) directly into ARM64 machine code
    /// (`code[0..result)`). Returns emitted instruction word count (`> 0`), or `0` if any instruction
    /// requires fallback to `libLLVM` (e.g. calls, heap allocs, floats, or >15 live regs).
    pub static fun lowerFlatIrToArm64(_ ir: Span<u64>, instCount: usize, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        if instCount == 0 || instCount *% 2 > ir.count { return 0 }
        var regMap = Span<u8>(stack: 256)
        for i in 0..256 { regMap[i] = 0xFF }
        var freeMask = Span<u32>(stack: 1)
        // Reserve x0..x14 for SSA allocation; x15..x17 are scratch/veneer temps
        freeMask[0] = 0x7FFF
        var pos = Span<usize>(stack: 1)
        for i in 0..instCount {
            let w0: u64 = ir[i *% 2]
            let aux: u64 = ir[i *% 2 +% 1]
            if !DriverTpde.lowerOneInst(w0: w0, aux: aux, &regMap, &freeMask, &code, &pos) {
                return 0
            }
        }
        pos[0]
    }

    /// Zero-LLVM `--fast` / `al test` entrypoint: lowers flat `LlvmBuilder` IR to ARM64, runs it directly
    /// under Apple Silicon `MAP_JIT` (`TpdeJit`) with `(arg0, arg1)`, writes result to `outResult[0]`, and returns `0`.
    /// Returns **`-1`** cleanly when any op is unsupported or `MAP_JIT` is unavailable so the caller falls back to `libLLVM`!
    pub static fun tryCompileAndRunFast(
        _ ir: Span<u64>, instCount: usize, argCount: u32, arg0: u64, arg1: u64, outResult: inout Span<u64>
    ) -> i32
    spec { requires outResult.count >= 1 } {
        var code = Span<u32>(stack: 512)
        let nWords: usize = DriverTpde.lowerFlatIrToArm64(ir, instCount: instCount, &code)
        if nWords == 0 { return -1 }
        var arena = Span<u64>(stack: 8)
        if !TpdeJit.mapArena(&arena, capacityBytes: 16_384) { return -1 }
        if !TpdeJit.loadAndSeal(&arena, code, wordCount: nWords) {
            TpdeJit.unmapArena(&arena)
            return -1
        }
        outResult[0] = argCount == 0
            ? TpdeJit.invoke0(arena)
            : (argCount == 1 ? TpdeJit.invoke1(arena, arg0) : TpdeJit.invoke2(arena, arg0, arg1))
        TpdeJit.unmapArena(&arena)
        0
    }

    /// Zero-LLVM `--fast` Mach-O `.o` emitter: lowers flat `LlvmBuilder` IR directly to a linkable ARM64 `.o` buffer.
    /// Returns emitted `.o` byte length (`> 0`), or `0` to fall back to `libLLVM`.
    pub static fun tryEmitFastMachoObj(
        _ symName: Span<u8>, _ ir: Span<u64>, instCount: usize, outObj: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var code = Span<u32>(stack: 512)
        let nWords: usize = DriverTpde.lowerFlatIrToArm64(ir, instCount: instCount, &code)
        if nWords == 0 { return 0 }
        TpdeObj.writeMachoArm64Object(symName, code, wordCount: nWords, &outObj)
    }
}

test "DriverTpde compiles flat LlvmBuilder IR -> ARM64 -> MAP_JIT with ZERO libLLVM, plus clean -1 fallback" {
    // Build `f(a, b) = (a * b + 10) > 100 ? (a ^ b) : (a + b)` using compiler.emit.LlvmBuilder!
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 256)
    LlvmBuilderCore.initialize(&bst)
    let pA: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.parameterBind(), LlvmTy.i64(), dst: pA, lhs: 0, rhs: 0, aux: 0)
    let pB: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.parameterBind(), LlvmTy.i64(), dst: pB, lhs: 0, rhs: 0, aux: 1)
    let va = LlvmVal(reg: pA, ty: LlvmTy.i64())
    let vb = LlvmVal(reg: pB, ty: LlvmTy.i64())
    let prod: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), va, vb)
    let c10: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64(), 10)
    let plus10: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), prod, c10)
    let c100: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64(), 100)
    let cmp: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUgt(), plus10, c100)
    let xored: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), va, vb)
    let added: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), va, vb)
    let selReg: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.selectOpcode(), LlvmTy.i64(), dst: selReg, lhs: cmp.reg, rhs: xored.reg, aux: added.reg as u64)
    LlvmBuilder.ret(&ir, &bst, LlvmVal(reg: selReg, ty: LlvmTy.i64()), expected: LlvmTy.i64())

    var out = Span<u64>(stack: 1)
    // Case 1: a=12, b=10 -> 12*10+10=130 > 100 -> 12 ^ 10 = 6
    expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 12, arg1: 10, &out) == 0)
    expect(out[0] == 6)
    // Case 2: a=4, b=5 -> 4*5+10=30 <= 100 -> 4 + 5 = 9
    expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 4, arg1: 5, &out) == 0)
    expect(out[0] == 9)

    // Also emit linkable ARM64 Mach-O MH_OBJECT directly from the same IR!
    var obj = Span<u8>(stack: 1024)
    let oLen: usize = DriverTpde.tryEmitFastMachoObj(b"_tpde_fast_fn", ir, instCount: bst[0] as usize, &obj)
    expect(oLen >= 256 && obj[0] == 0xCF && obj[1] == 0xFA && obj[2] == 0xED && obj[3] == 0xFE)

    // Unsupported op (e.g. fadd=56) MUST cleanly return -1 so caller falls back to libLLVM!
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.fadd(), LlvmTy.f64(), dst: 99, lhs: pA, rhs: pB, aux: 0)
    expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 1, arg1: 2, &out) == -1)
}
