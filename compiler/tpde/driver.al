/// Pure-`al` Zero-LLVM Single-Pass TPDE Driver (`compiler/tpde/driver.al`, `t623`).
///
/// Lowers flat `LlvmBuilder` SSA IR directly into ARM64 machine code via `TpdeArm64Enc`,
/// executes it in-process under Apple Silicon `MAP_JIT` (`TpdeJit`) with **zero `dlopen(libLLVM)`**,
/// or emits linkable Mach-O/ELF `.o` objects (`TpdeObj`). Cleanly returns `-1` on any unsupported
/// opcode/control-flow so the CLI driver falls back seamlessly to `libLLVM`!
///
/// Strictly C11-seed-safe (`W0207`-clean, zero `al.std.*` imports, zero `pub static let`, zero `Span=[...]`).
mod compiler.tpde.driver

use compiler.ast.parse_mod
use compiler.driver.al_fs
use compiler.emit.expr_sugar_synth
use compiler.emit.llvm_bin
use compiler.emit.llvm_builder
use compiler.emit.llvm_builder_core
use compiler.emit.llvm_ir_ty
use compiler.lexer.lexer
use compiler.lexer.token
use compiler.sema.symbols
use compiler.tpde.arm64
use compiler.tpde.jit
use compiler.tpde.macho
use compiler.tpde.riscv64
use compiler.tpde.wasm32
use compiler.tpde.x86_64

/// Zero-LLVM single-pass ARM64 TPDE lowering & `MAP_JIT` execution driver.
pub struct DriverTpde {
    private static fun regForVreg(_ vreg: u32, _ regMap: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } { (vreg < 256 && (vreg as usize) < regMap.count && regMap[vreg as usize] != 0xFF) ? (regMap[vreg as usize] as u32) : 0xFF }

    private static fun allocReg(freeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0] & 0xFFFF
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 { freeMask[0] = freeMask[0] ^ bit
                return r as u32 }
        }
        0xFF
    }

    /// Materializes operand `vreg` (inline immediate `0xC000 | val`, direct SSA param `0x8000 | idx`, or mapped GPR).
    private static fun materializeOperand(vreg: u32, scratchReg: u32, _ regMap: Span<u8>, code: inout Span<u32>, pos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (vreg & 0xC000) == 0xC000 { return TpdeArm64Enc.emitMovImm64(rd: scratchReg, (vreg & 0x3FFF) as u64, &code, &pos) ? scratchReg : 0xFF }
        if (vreg & 0xC000) == 0x8000 { return (vreg & 0x3FFF) < 8 ? (vreg & 0x3FFF) : 0xFF }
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
    /// (`code[0..result)`). Reserves `x0..x(paramCount-1)` for incoming ARM64 ABI args (`0x8000 | idx`).
    pub static fun lowerFlatIrToArm64WithParams(_ ir: Span<u64>, instCount: usize, paramCount: u32, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        if instCount == 0 || instCount *% 2 > ir.count || paramCount > 8 { return 0 }
        var regMap = Span<u8>(stack: 256)
        for i in 0..256 { regMap[i] = 0xFF }
        var freeMask = Span<u32>(stack: 1)
        // Reserve x0..(paramCount-1) for incoming ABI params, x15..x17 for scratch/veneer temps
        let pMask: u32 = paramCount == 0 ? 0 : (((1 as u32) << paramCount) -% 1)
        freeMask[0] = 0x7FFF & (~pMask)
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

    /// Lowers a flat `LlvmBuilder` SSA IR function (`ir[0..instCount*2)`) directly into ARM64 machine code.
    pub static fun lowerFlatIrToArm64(_ ir: Span<u64>, instCount: usize, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        DriverTpde.lowerFlatIrToArm64WithParams(ir, instCount: instCount, paramCount: 0, &code)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into SysV AMD64 (`x86_64`) machine code bytes (`t708`).
    pub static fun lowerFlatIrToX64WithParams(_ ir: Span<u64>, instCount: usize, paramCount: u32, code: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        TpdeX64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: paramCount, &code)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into SysV AMD64 (`x86_64`) machine code bytes (`0` params).
    pub static fun lowerFlatIrToX64(_ ir: Span<u64>, instCount: usize, code: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        TpdeX64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: 0, &code)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into RISC-V 64 (`RV64GC`) machine code words (`t708`).
    pub static fun lowerFlatIrToRiscv64WithParams(_ ir: Span<u64>, instCount: usize, paramCount: u32, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        TpdeRiscv64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: paramCount, &code)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into RISC-V 64 (`RV64GC`) machine code words (`0` params).
    pub static fun lowerFlatIrToRiscv64(_ ir: Span<u64>, instCount: usize, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        TpdeRiscv64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: 0, &code)
    }

    /// Emits a relocatable ELF64 `EM_X86_64` (62) `.o` buffer directly from flat `LlvmBuilder` IR (`t708`).
    pub static fun tryEmitFastElf64X64Obj(_ ir: Span<u64>, instCount: usize, paramCount: u32, outObj: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var code = Span<u8>(stack: 1024)
        let nBytes: usize = TpdeX64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: paramCount, &code)
        nBytes == 0 ? 0 : TpdeObj.writeElf64Bytes(arch: TpdeObj.archX64, code, byteCount: nBytes, &outObj)
    }

    /// Emits a relocatable ELF64 `EM_RISCV` (243) `.o` buffer directly from flat `LlvmBuilder` IR (`t708`).
    pub static fun tryEmitFastElf64Riscv64Obj(_ ir: Span<u64>, instCount: usize, paramCount: u32, outObj: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var code = Span<u32>(stack: 512)
        let nWords: usize = TpdeRiscv64Enc.lowerFlatIrWithParams(ir, instCount: instCount, paramCount: paramCount, &code)
        nWords == 0 ? 0 : TpdeObj.writeElf64Object(arch: TpdeObj.archRiscv64, code, wordCount: nWords, &outObj)
    }

    /// Zero-LLVM `--fast` / `al test` entrypoint: lowers flat `LlvmBuilder` IR to ARM64, runs it directly
    /// under Apple Silicon `MAP_JIT` (`TpdeJit`) with `(arg0, arg1)`, writes result to `outResult[0]`, and returns `0`.
    /// Returns **`-1`** cleanly when any op is unsupported or `MAP_JIT` is unavailable so the caller falls back to `libLLVM`!
    pub static fun tryCompileAndRunFast(
        _ ir: Span<u64>, instCount: usize, argCount: u32, arg0: u64, arg1: u64, outResult: inout Span<u64>
    ) -> i32
    spec { requires outResult.count >= 1 } {
        var code = Span<u32>(stack: 512)
        let nWords: usize = DriverTpde.lowerFlatIrToArm64WithParams(ir, instCount: instCount, paramCount: argCount, &code)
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
    pub static fun tryEmitFastMachoObjWithParams(
        _ symName: Span<u8>, _ ir: Span<u64>, instCount: usize, paramCount: u32, outObj: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var code = Span<u32>(stack: 512)
        let nWords: usize = DriverTpde.lowerFlatIrToArm64WithParams(ir, instCount: instCount, paramCount: paramCount, &code)
        if nWords == 0 { return 0 }
        TpdeObj.writeMachoArm64Object(symName, code, wordCount: nWords, &outObj)
    }

    pub static fun tryEmitFastMachoObj(
        _ symName: Span<u8>, _ ir: Span<u64>, instCount: usize, outObj: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        DriverTpde.tryEmitFastMachoObjWithParams(symName, ir, instCount: instCount, paramCount: 0, &outObj)
    }

    private static fun isMainTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (tokIdx as usize) >= tokens.count { return false }
        let t: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        len == 4 && off +% 4 <= src.count && src[off] == 'm' && src[off +% 1] == 'a' && src[off +% 2] == 'i' && src[off +% 3] == 'n'
    }

    private static fun copyMachoSymName(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if (tokIdx as usize) >= tokens.count || out.count < 3 { return 0 }
        let t: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        if len == 0 || len +% 1 > out.count || off +% len > src.count { return 0 }
        out[0] = '_'
        for i in 0..len { out[1 +% i] = src[off +% i] }
        1 +% len
    }

    private static fun fastTargetArch(optFlags: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let tgtCode: u32 = (optFlags >> 5) & 3
        if tgtCode == 0 { return 0 }
        if tgtCode == 1 { return 1 }
        let subTgt: u32 = (optFlags >> 24) & 7
        (tgtCode == 2 && (subTgt == 5 || subTgt == 6)) ? 2 : 0xFF
    }

    private static fun emitFastObjFile(
        t0: u64, archKind: u32, outPath: Str, _ src: Span<u8>, _ tokens: Span<u64>, nameTok: u32,
        _ irSlice: Span<u64>, instCnt: usize, paramCount: u32
    ) -> i32 {
        var symBuf = Span<u8>(stack: 128)
        let sLen: usize = DriverTpde.copyMachoSymName(src, tokens, tokIdx: nameTok, &symBuf)
        if archKind == 0 && sLen == 0 { return -1 }
        var objBuf = Span<u8>(heap: 16_384)
        let oLen: usize = archKind == 1
            ? DriverTpde.tryEmitFastElf64X64Obj(irSlice, instCount: instCnt, paramCount: paramCount, &objBuf)
            : (archKind == 2
                ? DriverTpde.tryEmitFastElf64Riscv64Obj(irSlice, instCount: instCnt, paramCount: paramCount, &objBuf)
                : DriverTpde.tryEmitFastMachoObjWithParams(symBuf[0..sLen], irSlice, instCount: instCnt, paramCount: paramCount, &objBuf))
        if oLen == 0 {
            objBuf.deallocate()
            return -1
        }
        let ok: bool = DriverFS.writeFile(outPath, objBuf, byteCount: oLen)
        objBuf.deallocate()
        if !ok { return -1 }
        let lbl: Str = archKind == 1 ? "x86_64" : (archKind == 2 ? "RISC-V 64" : "ARM64")
        DriverFS.printStr("al build-obj (TPDE --fast zero-LLVM ")
        DriverFS.printStr(lbl)
        DriverFS.printStr("): 1 files -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (")
        DriverFS.printU32(oLen as u32)
        DriverFS.printStr(" B, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Returns `0` (suppressing `dlopen(libLLVM)` preload) for `--fast` `run` / `build-obj`, else `modeCode`.
    pub static fun preloadModeFor(modeCode: u32, optFlags: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        ((optFlags & 262_144) != 0 && (modeCode == 6 || modeCode == 9)) ? 0 : modeCode
    }

    /// Single-file zero-LLVM `--fast` helper called from `al_cli.al` (`-1` falls back to `libLLVM`).
    pub static fun tryFastSingleFile(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize,
        _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) -> i32 {
        if fileCount != 1 { return -1 }
        let fi0 = order[0] as usize
        let sOff = srcMeta[fi0 *% 2] as usize
        let sLen = srcMeta[fi0 *% 2 +% 1] as usize
        let tOff = fileMeta[0] as usize
        let tLen = fileMeta[1] as usize
        DriverTpde.tryFastBinStream(
            t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath,
            srcPool[sOff..(sOff +% sLen)], tokPool[tOff..(tOff +% tLen)], binPool, wCnt: binMeta[1] as usize
        )
    }

    private static fun parseSingleFnStream(_ binPool: Span<u64>, wCnt: usize, outMeta: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires outMeta.count >= 4 } {
        if wCnt < 7 || wCnt > binPool.count || (binPool[0] & 0xFFFF) != 0xA1F0 { return false }
        let instCnt = (binPool[2] & 0xFFFF_FFFF) as usize
        let cpCnt = ((binPool[2] >> 32) & 0xFFFF_FFFF) as usize
        let ownerTok = (binPool[1] & 0xFFFF_FFFF) as u32
        if instCnt == 0 || cpCnt != 0 || 5 +% (instCnt *% 2) != wCnt || ownerTok != 0xFFFF_FFFF { return false }
        outMeta[0] = instCnt as u32
        outMeta[1] = ((binPool[1] >> 32) & 0xFFFF_FFFF) as u32
        outMeta[2] = ((binPool[0] >> 40) & 0xFF) as u32
        true
    }

    /// Single-file zero-LLVM `--fast` hook for `al run --fast` (`modeCode == 9`) and `al build-obj --fast` (`modeCode == 6`).
    /// Parses the packed `0xA1F0` binary IR stream for a single pure-integer function, executes via Apple Silicon `MAP_JIT`
    /// or writes a linkable ARM64 Mach-O / x86_64 ELF64 / RISC-V 64 ELF64 `.o` with **ZERO `dlopen(libLLVM)`**.
    pub static fun tryFastBinStream(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str,
        _ src: Span<u8>, _ tokens: Span<u64>, _ binPool: Span<u64>, wCnt: usize
    ) -> i32 {
        if (optFlags & 262_144) == 0 || (modeCode != 6 && modeCode != 9) { return -1 }
        let archKind: u32 = DriverTpde.fastTargetArch(optFlags: optFlags)
        if archKind == 0xFF || (modeCode == 9 && archKind != 0) { return -1 }
        var meta = Span<u32>(stack: 4)
        if !DriverTpde.parseSingleFnStream(binPool, wCnt: wCnt, &meta) { return -1 }
        let instCnt = meta[0] as usize
        let irSlice: Span<u64> = binPool[5..(5 +% (instCnt *% 2))]
        if modeCode == 9 {
            if meta[2] != 0 || !DriverTpde.isMainTok(src, tokens, tokIdx: meta[1]) { return -1 }
            var res = Span<u64>(stack: 1)
            return DriverTpde.tryCompileAndRunFast(irSlice, instCount: instCnt, argCount: 0, arg0: 0, arg1: 0, &res) == 0
                ? ((res[0] & 0xFF) as i32) : -1
        }
        DriverTpde.emitFastObjFile(t0: t0, archKind: archKind, outPath: outPath, src, tokens, nameTok: meta[1], irSlice, instCnt: instCnt, paramCount: meta[2])
    }

    /// Compiles raw `al` source text directly into a real WebAssembly 1.0 `.wasm` binary with ZERO LLVM!
    /// Uses `ExprSugarSynth` -> `lexTokenize` -> `AstModParser` -> `SemaTable` -> `LlvmBinEmit` -> `TpdeWasm32Enc.emitBinStream`.
    pub static fun compileModuleToWasm(_ rawSrc: Span<u8>, outWasm: inout Span<u8>) -> usize {
        var expBuf = Span<u8>(heap: 65_536)
        defer { expBuf.deallocate() }
        let eLen: usize = ExprSugarSynth.expandSource(rawSrc, &expBuf)
        let src: Span<u8> = eLen > 0 ? expBuf[0..eLen] : rawSrc
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 { return 0 }
        var syms = Span<u64>(heap: 4096)
        defer { syms.deallocate() }
        var symSt = Span<u32>(stack: 4)
        SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var bin = Span<u64>(heap: 8192)
        defer { bin.deallocate() }
        var bcur = Span<u32>(stack: 16)
        bcur[7] = 1
        let wCnt: usize = LlvmBinEmit.emitModuleBinary(src, toks[0..tn], ast, extra, syms, symbolCount: sc, moduleRoot: root, &bin, &bcur)
        wCnt > 0 ? TpdeWasm32Enc.emitBinStream(src, toks[0..tn], bin, wCnt: wCnt, &outWasm) : 0
    }
}

test "DriverTpde compiles flat LlvmBuilder IR -> ARM64 -> MAP_JIT with ZERO libLLVM, plus clean -1 fallback" {
    // Build `f(a, b) = (a * b + 10) > 100 ? (a ^ b) : (a + b)` using compiler.emit.LlvmBuilder!
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 256)
    LlvmBuilderCore.initialize(&bst)
    let pA: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.parameterBind, LlvmTy.i64, dst: pA, lhs: 0, rhs: 0, aux: 0)
    let pB: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.parameterBind, LlvmTy.i64, dst: pB, lhs: 0, rhs: 0, aux: 1)
    let va = LlvmVal(reg: pA, ty: LlvmTy.i64)
    let vb = LlvmVal(reg: pB, ty: LlvmTy.i64)
    let prod: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, va, vb)
    let c10: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 10)
    let plus10: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, prod, c10)
    let c100: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 100)
    let cmp: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUgt, plus10, c100)
    let xored: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, va, vb)
    let added: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, va, vb)
    let selReg: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.selectOpcode, LlvmTy.i64, dst: selReg, lhs: cmp.reg, rhs: xored.reg, aux: added.reg as u64)
    LlvmBuilder.ret(&ir, &bst, LlvmVal(reg: selReg, ty: LlvmTy.i64), expected: LlvmTy.i64)

    var out = Span<u64>(stack: 1)
    if Target.arch == .arm64 && Target.os == .macOS {
        // Case 1: a=12, b=10 -> 12*10+10=130 > 100 -> 12 ^ 10 = 6
        expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 12, arg1: 10, &out) == 0)
        expect(out[0] == 6)
        // Case 2: a=4, b=5 -> 4*5+10=30 <= 100 -> 4 + 5 = 9
        expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 4, arg1: 5, &out) == 0)
        expect(out[0] == 9)
    }

    // Also emit linkable ARM64 Mach-O, x86_64 ELF64 (EM_X86_64=62), and RISC-V 64 ELF64 (EM_RISCV=243) objects!
    var obj = Span<u8>(stack: 1024)
    let oLen: usize = DriverTpde.tryEmitFastMachoObj(b"_tpde_fast_fn", ir, instCount: bst[0] as usize, &obj)
    expect(oLen >= 256 && obj[0] == 0xCF && obj[1] == 0xFA && obj[2] == 0xED && obj[3] == 0xFE)
    let xLen: usize = DriverTpde.tryEmitFastElf64X64Obj(ir, instCount: bst[0] as usize, paramCount: 2, &obj)
    expect(xLen >= 256 && obj[0] == 0x7F && obj[18] == 62)
    let rLen: usize = DriverTpde.tryEmitFastElf64Riscv64Obj(ir, instCount: bst[0] as usize, paramCount: 2, &obj)
    expect(rLen >= 256 && obj[0] == 0x7F && obj[18] == 243)

    // Unsupported op (e.g. fadd=56) MUST cleanly return -1 / 0 so caller falls back to libLLVM!
    LlvmBuilderCore.push(&ir, &bst, LlvmOp.fadd, LlvmTy.f64, dst: 99, lhs: pA, rhs: pB, aux: 0)
    expect(DriverTpde.tryCompileAndRunFast(ir, instCount: bst[0] as usize, argCount: 2, arg0: 1, arg1: 2, &out) == -1)
    expect(DriverTpde.tryEmitFastElf64X64Obj(ir, instCount: bst[0] as usize, paramCount: 2, &obj) == 0)
    expect(DriverTpde.tryEmitFastElf64Riscv64Obj(ir, instCount: bst[0] as usize, paramCount: 2, &obj) == 0)
}
