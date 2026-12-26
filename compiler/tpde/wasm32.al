/// Pure-`al` Zero-LLVM WebAssembly 1.0 (`wasm32`) Binary Bytecode Emitter (`compiler/tpde/wasm32.al`, `t828`).
///
/// Compiles flat 2-word `LlvmBuilder` SSA IR (`ir: Span<u64>`) or packed `0xA1F0` `LlvmBinEmit` streams
/// directly into a 100% spec-compliant WebAssembly 1.0 `.wasm` binary (Type/Function/Memory/Global/Export/Code
/// sections, canonical ULEB128/SLEB128, O(1) `br_table` CFG trampoline, recursion-safe shadow-stack `alloca`,
/// linear-memory `load`/`store`/`gep`, `unreachable` traps, and sibling/recursive `call`).
///
/// Strictly `proven mod`, `no_alloc`, `no_recursion`, zero `unsafe`, `W0207`-clean, C11-seed-safe,
/// and self-compilable to `wasm32` so the browser playground compiles `al` source -> `.wasm` live!
proven mod compiler.tpde.wasm32

use compiler.parser.cursor

/// Pure-`al` WebAssembly 1.0 binary encoder & flat-IR / `0xA1F0`-stream lowerer (`TpdeWasm32Enc`).
pub struct TpdeWasm32Enc {
    private static fun putB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] +%= 1 } else { pos[1] = 1 }
    }
    private static fun put2(_ a: u8, _ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Enc.putB(a, &out, &pos)
        TpdeWasm32Enc.putB(b, &out, &pos) }
    private static fun putBytes(_ src: Span<u8>, lo: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if lo +% len > src.count || pos[0] +% len > out.count { pos[1] = 1
            return }
        for i in 0..len { out[pos[0]] = src[lo +% i]
            pos[0] +%= 1 }
    }

    /// Encodes unsigned 64-bit integer `valIn` as canonical WebAssembly ULEB128.
    pub static fun putUleb(_ valIn: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var v: u64 = valIn
        for _ in 0..10 {
            var b = (v & 0x7F) as u8
            v = v >> 7
            TpdeWasm32Enc.putB(v != 0 ? (b | 0x80) : b, &out, &pos)
            if v == 0 { return }
        }
        pos[1] = 1
    }

    /// Encodes signed 64-bit integer `valIn` as canonical WebAssembly SLEB128 (exact for full `i64` range).
    pub static fun putSleb(_ valIn: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var v: i64 = valIn
        for _ in 0..10 {
            let byte = (v & 0x7F) as u8
            v = v >> 7
            let done: bool = (v == 0 && (byte & 0x40) == 0) || (v == -1 && (byte & 0x40) != 0)
            TpdeWasm32Enc.putB(done ? byte : (byte | 0x80), &out, &pos)
            if done { return }
        }
        pos[1] = 1
    }
    private static fun putAll(_ a: u8, _ b: u8, _ c: u8, _ d: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Enc.put2(a, b, &out, &pos)
        TpdeWasm32Enc.put2(c, d, &out, &pos) }
    private static fun putOpUleb(_ op: u8, _ val: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Enc.putB(op, &out, &pos)
        TpdeWasm32Enc.putUleb(val, &out, &pos) }
    private static fun putOpSleb(_ op: u8, _ val: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Enc.putB(op, &out, &pos)
        TpdeWasm32Enc.putSleb(val, &out, &pos) }
    private static fun emitSection(id: u8, _ payload: Span<u8>, pPos: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pPos.count >= 2 && pos.count >= 2 } {
        if pPos[1] != 0 { pos[1] = 1 } else {
            TpdeWasm32Enc.putOpUleb(id, pPos[0] as u64, &out, &pos)
            TpdeWasm32Enc.putBytes(payload, lo: 0, len: pPos[0], &out, &pos)
        }
        pPos[0] = 0
        pPos[1] = 0
    }
    private static fun pushOperand(vreg: u32, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if (vreg & 0xC000) == 0xC000 { TpdeWasm32Enc.putOpSleb(0x42, (vreg & 0x3FFF) as i64, &out, &pos)
            return }
        TpdeWasm32Enc.putOpUleb(0x20, ((vreg & 0xC000) == 0x8000 ? (vreg & 0x3FFF) : (paramCount +% vreg)) as u64, &out, &pos)
    }
    private static fun setVreg(dst: u32, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Enc.putOpUleb(0x21, (paramCount +% dst) as u64, &out, &pos) }
    private static fun wasmArithByte(_ op: u32) -> u8
    spec { effects no_alloc, no_recursion } { (op >= 5 && op <= 12) ? (((0x8584_8382_807E_7D7C >> (((op -% 5) *% 8) as u64)) & 0xFF) as u8) : (op == 13 ? 0x86 : (op == 14 ? 0x88 : (op == 47 ? 0x7F : (op == 48 ? 0x81 : (op == 49 ? 0x87 : 0))))) }
    private static fun wasmCmpByte(_ op: u32) -> u8
    spec { effects no_alloc, no_recursion } { (op >= 15 && op <= 20) ? (((0x0000_5A56_5854_5251 >> (((op -% 15) *% 8) as u64)) & 0xFF) as u8) : ((op >= 50 && op <= 53) ? (((0x5955_5753 >> (((op -% 50) *% 8) as u64)) & 0xFF) as u8) : 0) }
    private static fun wasmLoadByte(_ ty: u32) -> u8
    spec { effects no_alloc, no_recursion } { (ty == 1 || ty == 2) ? 0x31 : (ty == 28 ? 0x30 : (ty == 3 ? 0x33 : (ty == 29 ? 0x32 : (ty == 4 ? 0x35 : (ty == 14 ? 0x34 : 0x29))))) }
    private static fun wasmStoreByte(_ ty: u32) -> u8
    spec { effects no_alloc, no_recursion } { (ty == 1 || ty == 2 || ty == 28) ? 0x3C : ((ty == 3 || ty == 29) ? 0x3D : ((ty == 4 || ty == 14) ? 0x3E : 0x37)) }
    private static fun maskForTy(_ ty: u32) -> u64
    spec { effects no_alloc, no_recursion } { ty == 1 ? 1 : ((ty == 2 || ty == 28) ? 0xFF : ((ty == 3 || ty == 29) ? 0xFFFF : ((ty == 4 || ty == 14) ? 0xFFFF_FFFF : 0xFFFF_FFFF_FFFF_FFFF))) }
    private static fun sextShiftForSrcTy(_ srcTy: u32) -> i64
    spec { effects no_alloc, no_recursion } { (srcTy == 2 || srcTy == 28) ? 56 : ((srcTy == 3 || srcTy == 29) ? 48 : ((srcTy == 4 || srcTy == 14) ? 32 : 0)) }
    private static fun emitAlloca(dst: u32, aux: u64, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Enc.putOpUleb(0x23, 0, &out, &pos)
        TpdeWasm32Enc.putOpSleb(0x41, (aux >= 8 && aux <= 4096) ? (aux as i64) : 8, &out, &pos)
        TpdeWasm32Enc.putB(0x6B, &out, &pos)
        TpdeWasm32Enc.putOpUleb(0x24, 0, &out, &pos)
        TpdeWasm32Enc.putOpUleb(0x23, 0, &out, &pos)
        TpdeWasm32Enc.putB(0xAC, &out, &pos)
        TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun emitMemOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if op == 2 { TpdeWasm32Enc.emitAlloca(dst: dst, aux: aux, paramCount: paramCount, &out, &pos)
            return }
        if op == 3 { TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.put2(0xA7, TpdeWasm32Enc.wasmLoadByte(ty), &out, &pos)
            TpdeWasm32Enc.put2(0, 0, &out, &pos)
            TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
            return }
        if op == 4 { TpdeWasm32Enc.pushOperand(rhs, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.putB(0xA7, &out, &pos)
            TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.putB(TpdeWasm32Enc.wasmStoreByte(ty), &out, &pos)
            TpdeWasm32Enc.put2(0, 0, &out, &pos)
            return }
        let stride: i64 = (aux > 0 && aux <= 1024) ? (aux as i64) : 1
        TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
        TpdeWasm32Enc.pushOperand(rhs, paramCount: paramCount, &out, &pos)
        if stride != 1 { TpdeWasm32Enc.putOpSleb(0x42, stride, &out, &pos)
            TpdeWasm32Enc.putB(0x7E, &out, &pos) }
        TpdeWasm32Enc.putB(0x7C, &out, &pos)
        TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun emitCastOp(op: u32, ty: u32, dst: u32, lhs: u32, aux: u64, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
        if op == 54 {
            let sh: i64 = TpdeWasm32Enc.sextShiftForSrcTy((aux & 0xFF) as u32)
            if sh > 0 { TpdeWasm32Enc.putOpSleb(0x42, sh, &out, &pos)
                TpdeWasm32Enc.putB(0x86, &out, &pos)
                TpdeWasm32Enc.putOpSleb(0x42, sh, &out, &pos)
                TpdeWasm32Enc.putB(0x87, &out, &pos) }
        } else {
            let mask: u64 = TpdeWasm32Enc.maskForTy(op == 22 ? ty : ((aux & 0xFF) as u32))
            if mask != 0xFFFF_FFFF_FFFF_FFFF { TpdeWasm32Enc.putOpSleb(0x42, mask as i64, &out, &pos)
                TpdeWasm32Enc.putB(0x83, &out, &pos) }
        }
        TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun emitCallOp(ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        let argc = ((aux >> 16) & 0xF) as u32
        if argc >= 1 { TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos) }
        if argc >= 2 { TpdeWasm32Enc.pushOperand(rhs, paramCount: paramCount, &out, &pos) }
        if argc >= 3 { TpdeWasm32Enc.pushOperand(((aux >> 20) & 0xFFFF) as u32, paramCount: paramCount, &out, &pos) }
        if argc >= 4 { TpdeWasm32Enc.pushOperand(((aux >> 36) & 0xFFFF) as u32, paramCount: paramCount, &out, &pos) }
        TpdeWasm32Enc.putOpUleb(0x10, aux & 0xFFFF, &out, &pos)
        if ty != 0 {
            if dst != 0 { TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos) } else { TpdeWasm32Enc.putB(0x1A, &out, &pos) }
        }
    }
    private static fun emitRetOp(op: u32, lhs: u32, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 6 && pos.count >= 2 } {
        if fnInfo[1] != 0 && op == 31 { TpdeWasm32Enc.pushOperand(lhs, paramCount: fnInfo[0], &out, &pos) }
        else if fnInfo[1] != 0 { TpdeWasm32Enc.putOpSleb(0x42, 0, &out, &pos) }
        if fnInfo[4] != 0 { TpdeWasm32Enc.putOpUleb(0x20, fnInfo[5] as u64, &out, &pos)
            TpdeWasm32Enc.putOpUleb(0x24, 0, &out, &pos) }
        TpdeWasm32Enc.putB(0x0F, &out, &pos)
    }
    private static fun emitBranchOp(op: u32, dst: u32, lhs: u32, rhs: u32, brDepth: u32, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 6 && pos.count >= 2 } {
        if op == 28 {
            if (dst as usize) >= lblToBlk.count || lblToBlk[dst as usize] == 0xFFFF { pos[1] = 1
                return }
            TpdeWasm32Enc.putOpSleb(0x41, lblToBlk[dst as usize] as i64, &out, &pos)
        } else {
            if (dst as usize) >= lblToBlk.count || (rhs as usize) >= lblToBlk.count || lblToBlk[dst as usize] == 0xFFFF || lblToBlk[rhs as usize] == 0xFFFF { pos[1] = 1
                return }
            TpdeWasm32Enc.putOpSleb(0x41, lblToBlk[dst as usize] as i64, &out, &pos)
            TpdeWasm32Enc.putOpSleb(0x41, lblToBlk[rhs as usize] as i64, &out, &pos)
            TpdeWasm32Enc.pushOperand(lhs, paramCount: fnInfo[0], &out, &pos)
            TpdeWasm32Enc.put2(0xA7, 0x1B, &out, &pos)
        }
        TpdeWasm32Enc.putOpUleb(0x21, fnInfo[3] as u64, &out, &pos)
        TpdeWasm32Enc.putOpUleb(0x0C, brDepth as u64, &out, &pos)
    }
    private static fun emitScalarOp(op: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if op == 1 { TpdeWasm32Enc.putOpSleb(0x42, aux as i64, &out, &pos)
            TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
            return }
        if op == 33 { TpdeWasm32Enc.putOpUleb(0x20, aux & 0xFF, &out, &pos)
            TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
            return }
        if op == 23 { TpdeWasm32Enc.pushOperand(rhs, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.pushOperand((aux & 0xFFFF) as u32, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
            TpdeWasm32Enc.put2(0xA7, 0x1B, &out, &pos)
            TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
            return }
        let ab: u8 = TpdeWasm32Enc.wasmArithByte(op)
        let cb: u8 = ab == 0 ? TpdeWasm32Enc.wasmCmpByte(op) : 0
        if ab == 0 && cb == 0 { pos[1] = 1
            return }
        TpdeWasm32Enc.pushOperand(lhs, paramCount: paramCount, &out, &pos)
        TpdeWasm32Enc.pushOperand(rhs, paramCount: paramCount, &out, &pos)
        TpdeWasm32Enc.putB(ab != 0 ? ab : cb, &out, &pos)
        if cb != 0 { TpdeWasm32Enc.putB(0xAC, &out, &pos) }
        TpdeWasm32Enc.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun emitOneInst(w0: u64, aux: u64, brDepth: u32, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 6 && pos.count >= 2 } {
        let op = (w0 & 0xFF) as u32
        let ty = ((w0 >> 8) & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        switch op {
            case 0, 30 {}
            case 44 { TpdeWasm32Enc.putB(0x00, &out, &pos) }
            case 31, 32, 39 { TpdeWasm32Enc.emitRetOp(op: op, lhs: lhs, fnInfo, &out, &pos) }
            case 28, 29 { TpdeWasm32Enc.emitBranchOp(op: op, dst: dst, lhs: lhs, rhs: rhs, brDepth: brDepth, fnInfo, lblToBlk, &out, &pos) }
            case 2, 3, 4, 24 { TpdeWasm32Enc.emitMemOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, paramCount: fnInfo[0], &out, &pos) }
            case 21, 22, 54 { TpdeWasm32Enc.emitCastOp(op: op, ty: ty, dst: dst, lhs: lhs, aux: aux, paramCount: fnInfo[0], &out, &pos) }
            case 34 { TpdeWasm32Enc.emitCallOp(ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, paramCount: fnInfo[0], &out, &pos) }
            default { TpdeWasm32Enc.emitScalarOp(op: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, paramCount: fnInfo[0], &out, &pos) }
        }
    }
    private static fun recordLabelBlock(i: usize, dst: u32, blkStart: inout Span<u32>, blkEnd: inout Span<u32>, lblToBlk: inout Span<u32>, blkCnt: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blkStart.count >= 64 && blkEnd.count >= 64 && lblToBlk.count >= 64 && blkCnt.count >= 1 } {
        if dst >= 64 { return false }
        if i == 0 { lblToBlk[dst as usize] = 0
            return true }
        let b: u32 = blkCnt[0]
        if b >= 64 { return false }
        blkEnd[(b -% 1) as usize] = i as u32
        blkStart[b as usize] = i as u32
        lblToBlk[dst as usize] = b
        blkCnt[0] = b +% 1
        true
    }
    private static fun scanFnLayout(_ ir: Span<u64>, irOff: usize, instCount: usize, blkStart: inout Span<u32>, blkEnd: inout Span<u32>, lblToBlk: inout Span<u32>, stats: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blkStart.count >= 64 && blkEnd.count >= 64 && lblToBlk.count >= 64 && stats.count >= 4 } {
        for k in 0..64 { lblToBlk[k] = 0xFFFF }
        var maxVreg: u32 = 0
        var blkCnt = Span<u32>(stack: 1)
        blkCnt[0] = 1
        blkStart[0] = 0
        for i in 0..instCount {
            let w0: u64 = ir[irOff +% i *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            if op == 2 { stats[2] = 1 }
            if op == 28 || op == 29 { stats[3] = 1 }
            if op == 30 { stats[3] = 1
                if !TpdeWasm32Enc.recordLabelBlock(i: i, dst: dst, &blkStart, &blkEnd, &lblToBlk, &blkCnt) { return false } }
            else if op != 28 && op != 29 && dst < 0x8000 && dst > maxVreg { maxVreg = dst }
        }
        blkEnd[(blkCnt[0] -% 1) as usize] = instCount as u32
        stats[0] = maxVreg
        stats[1] = blkCnt[0]
        maxVreg < 512
    }
    private static fun isTerminatorOp(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } { op == 28 || op == 29 || op == 31 || op == 32 || op == 39 || op == 44 }
    private static fun emitCfgDispatchBody(_ ir: Span<u64>, irOff: usize, blkCnt: u32, _ blkStart: Span<u32>, _ blkEnd: Span<u32>, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 6 && pos.count >= 2 } {
        TpdeWasm32Enc.put2(0x03, 0x40, &out, &pos)
        for _ in 0..blkCnt { TpdeWasm32Enc.put2(0x02, 0x40, &out, &pos) }
        TpdeWasm32Enc.putOpUleb(0x20, fnInfo[3] as u64, &out, &pos)
        TpdeWasm32Enc.putOpUleb(0x0E, blkCnt as u64, &out, &pos)
        for b in 0..blkCnt { TpdeWasm32Enc.putUleb(b as u64, &out, &pos) }
        TpdeWasm32Enc.putUleb((blkCnt -% 1) as u64, &out, &pos)
        for b in 0..blkCnt {
            TpdeWasm32Enc.putB(0x0B, &out, &pos)
            let brDepth: u32 = blkCnt -% 1 -% b
            let sIdx = blkStart[b as usize] as usize
            let eIdx = blkEnd[b as usize] as usize
            var lastOp: u32 = 0
            for i in sIdx..eIdx {
                let w0: u64 = ir[irOff +% i *% 2]
                lastOp = (w0 & 0xFF) as u32
                TpdeWasm32Enc.emitOneInst(w0: w0, aux: ir[irOff +% i *% 2 +% 1], brDepth: brDepth, fnInfo, lblToBlk, &out, &pos)
            }
            if b +% 1 < blkCnt && !TpdeWasm32Enc.isTerminatorOp(lastOp) {
                TpdeWasm32Enc.putOpSleb(0x41, (b +% 1) as i64, &out, &pos)
                TpdeWasm32Enc.putOpUleb(0x21, fnInfo[3] as u64, &out, &pos)
                TpdeWasm32Enc.putOpUleb(0x0C, brDepth as u64, &out, &pos)
            }
        }
        TpdeWasm32Enc.put2(0x0B, 0x00, &out, &pos)
    }
    private static fun emitOneFnBody(_ ir: Span<u64>, irOff: usize, instCount: usize, paramCount: u32, retNonVoid: bool, body: inout Span<u8>, bPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires bPos.count >= 2 } {
        if instCount == 0 || irOff +% instCount *% 2 > ir.count { bPos[1] = 1
            return }
        var blkStart = Span<u32>(stack: 64)
        var blkEnd = Span<u32>(stack: 64)
        var lblToBlk = Span<u32>(stack: 64)
        var stats = Span<u32>(stack: 4)
        if !TpdeWasm32Enc.scanFnLayout(ir, irOff: irOff, instCount: instCount, &blkStart, &blkEnd, &lblToBlk, &stats) { bPos[1] = 1
            return }
        let i64LocCnt: u32 = stats[0] +% 1
        let hasExtraI32: bool = stats[2] != 0 || stats[3] != 0
        var fnInfo = Span<u32>(stack: 6)
        fnInfo[0] = paramCount
        fnInfo[1] = retNonVoid ? 1 : 0
        fnInfo[2] = i64LocCnt
        fnInfo[3] = paramCount +% i64LocCnt
        fnInfo[4] = stats[2]
        fnInfo[5] = paramCount +% i64LocCnt +% 1
        TpdeWasm32Enc.putUleb(hasExtraI32 ? 2 : 1, &body, &bPos)
        TpdeWasm32Enc.putUleb(i64LocCnt as u64, &body, &bPos)
        TpdeWasm32Enc.putB(0x7E, &body, &bPos)
        if hasExtraI32 { TpdeWasm32Enc.put2(2, 0x7F, &body, &bPos) }
        if stats[2] != 0 { TpdeWasm32Enc.putOpUleb(0x23, 0, &body, &bPos)
            TpdeWasm32Enc.putOpUleb(0x21, fnInfo[5] as u64, &body, &bPos) }
        if stats[3] != 0 { TpdeWasm32Enc.emitCfgDispatchBody(ir, irOff: irOff, blkCnt: stats[1], blkStart, blkEnd, fnInfo, lblToBlk, &body, &bPos) }
        else { for i in 0..instCount { TpdeWasm32Enc.emitOneInst(w0: ir[irOff +% i *% 2], aux: ir[irOff +% i *% 2 +% 1], brDepth: 0, fnInfo, lblToBlk, &body, &bPos) } }
        TpdeWasm32Enc.putB(0x0B, &body, &bPos)
    }
    private static fun emitModuleSections(_ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var sec = Span<u8>(stack: 1024)
        var sPos = Span<usize>(stack: 2)
        TpdeWasm32Enc.putUleb(fnCount as u64, &sec, &sPos)
        for f in 0..fnCount {
            let pCnt: u32 = fnMeta[f *% 6 +% 2]
            TpdeWasm32Enc.putOpUleb(0x60, pCnt as u64, &sec, &sPos)
            for _ in 0..pCnt { TpdeWasm32Enc.putB(0x7E, &sec, &sPos) }
            if fnMeta[f *% 6 +% 3] != 0 { TpdeWasm32Enc.put2(1, 0x7E, &sec, &sPos) } else { TpdeWasm32Enc.putB(0, &sec, &sPos) }
        }
        TpdeWasm32Enc.emitSection(id: 1, sec, &sPos, &out, &pos)
        TpdeWasm32Enc.putUleb(fnCount as u64, &sec, &sPos)
        for f in 0..fnCount { TpdeWasm32Enc.putUleb(f as u64, &sec, &sPos) }
        TpdeWasm32Enc.emitSection(id: 3, sec, &sPos, &out, &pos)
        TpdeWasm32Enc.put2(1, 0, &sec, &sPos)
        TpdeWasm32Enc.putB(1, &sec, &sPos)
        TpdeWasm32Enc.emitSection(id: 5, sec, &sPos, &out, &pos)
        TpdeWasm32Enc.putAll(1, 0x7F, 1, 0x41, &sec, &sPos)
        TpdeWasm32Enc.putSleb(65_536, &sec, &sPos)
        TpdeWasm32Enc.putB(0x0B, &sec, &sPos)
        TpdeWasm32Enc.emitSection(id: 6, sec, &sPos, &out, &pos)
        TpdeWasm32Enc.putUleb((fnCount +% 1) as u64, &sec, &sPos)
        TpdeWasm32Enc.putUleb(6, &sec, &sPos)
        TpdeWasm32Enc.putBytes(b"memory", lo: 0, len: 6, &sec, &sPos)
        TpdeWasm32Enc.put2(0x02, 0, &sec, &sPos)
        for f in 0..fnCount {
            let nLen = fnMeta[f *% 6 +% 5] as usize
            TpdeWasm32Enc.putUleb(nLen as u64, &sec, &sPos)
            TpdeWasm32Enc.putBytes(namePool, lo: fnMeta[f *% 6 +% 4] as usize, len: nLen, &sec, &sPos)
            TpdeWasm32Enc.putOpUleb(0x00, f as u64, &sec, &sPos)
        }
        TpdeWasm32Enc.emitSection(id: 7, sec, &sPos, &out, &pos)
    }

    /// Emits a complete WebAssembly 1.0 `.wasm` binary for `fnCount` functions packed in `irPool`.
    pub static fun emitModule(_ irPool: Span<u64>, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if fnCount == 0 || fnCount > 32 || fnCount *% 6 > fnMeta.count || out.count < 64 { return 0 }
        var pos = Span<usize>(stack: 2)
        TpdeWasm32Enc.putAll(0x00, 0x61, 0x73, 0x6D, &out, &pos)
        TpdeWasm32Enc.putAll(0x01, 0x00, 0x00, 0x00, &out, &pos)
        TpdeWasm32Enc.emitModuleSections(fnMeta, fnCount: fnCount, namePool, &out, &pos)
        var codeSec = Span<u8>(stack: 16_384)
        var cPos = Span<usize>(stack: 2)
        var fnBody = Span<u8>(stack: 8192)
        var bPos = Span<usize>(stack: 2)
        TpdeWasm32Enc.putUleb(fnCount as u64, &codeSec, &cPos)
        for f in 0..fnCount {
            bPos[0] = 0
            bPos[1] = 0
            TpdeWasm32Enc.emitOneFnBody(irPool, irOff: fnMeta[f *% 6] as usize, instCount: fnMeta[f *% 6 +% 1] as usize, paramCount: fnMeta[f *% 6 +% 2], retNonVoid: fnMeta[f *% 6 +% 3] != 0, &fnBody, &bPos)
            if bPos[1] != 0 { return 0 }
            TpdeWasm32Enc.putUleb(bPos[0] as u64, &codeSec, &cPos)
            TpdeWasm32Enc.putBytes(fnBody, lo: 0, len: bPos[0], &codeSec, &cPos)
        }
        TpdeWasm32Enc.emitSection(id: 10, codeSec, &cPos, &out, &pos)
        pos[1] == 0 ? pos[0] : 0
    }

    /// Emits a complete single-function WebAssembly 1.0 `.wasm` module exporting `exportName` + `memory`.
    pub static fun emitFunctionModule(_ ir: Span<u64>, instCount: usize, paramCount: u32, retNonVoid: bool, _ exportName: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var meta = Span<u32>(stack: 6)
        meta[1] = instCount as u32
        meta[2] = paramCount
        meta[3] = retNonVoid ? 1 : 0
        meta[5] = exportName.count as u32
        TpdeWasm32Enc.emitModule(ir, meta, fnCount: 1, exportName, &out)
    }
    private static fun readCp(_ bin: Span<u64>, cpW: usize, idx: usize) -> u32
    spec { effects no_alloc, no_recursion } { (cpW +% (idx >> 1)) >= bin.count ? 0xFFFF_FFFF : ((idx & 1) == 0 ? ((bin[cpW +% (idx >> 1)] & 0xFFFF_FFFF) as u32) : ((bin[cpW +% (idx >> 1)] >> 32) as u32)) }
    private static fun findFnIdx(_ src: Span<u8>, _ toks: Span<u64>, tok: u32, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if (tok as usize) >= toks.count { return 0xFFFF }
        let o: usize = tokenOffset(toks[tok as usize])
        let l: usize = tokenLength(toks[tok as usize])
        if l == 0 || o +% l > src.count { return 0xFFFF }
        for f in 0..fnCount {
            let no = fnMeta[f *% 6 +% 4] as usize
            if (fnMeta[f *% 6 +% 5] as usize) == l && no +% l <= namePool.count {
                var eq = true
                for k in 0..l { if src[o +% k] != namePool[no +% k] { eq = false
                    break } }
                if eq { return f as u32 }
            }
        }
        0xFFFF
    }
    private static fun rewriteCall(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, cpW: usize, cpCnt: usize, w0: u64, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, outPair: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires outPair.count >= 2 } {
        let off = ((w0 >> 32) & 0xFFFF) as usize
        if off +% 3 > cpCnt { return false }
        let ot: u32 = TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off)
        let nt: u32 = TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 1)
        if ot == 0xFFFF_FFDF && nt == 0xFFFF_FF95 { outPair[0] = 44
            outPair[1] = 0
            return true }
        let argc = TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 2) as usize
        if ot != 0xFFFF_FFFF || argc > 4 || off +% 3 +% argc *% 2 > cpCnt { return false }
        let idx: u32 = TpdeWasm32Enc.findFnIdx(src, toks, tok: nt, fnMeta, fnCount: fnCount, namePool)
        if idx == 0xFFFF { return false }
        let a0: u32 = argc >= 1 ? TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 3) : 0
        let a1: u32 = argc >= 2 ? TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 5) : 0
        let a2: u32 = argc >= 3 ? TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 7) : 0
        let a3: u32 = argc >= 4 ? TpdeWasm32Enc.readCp(bin, cpW: cpW, idx: off +% 9) : 0
        outPair[0] = (w0 & 0xFFFF_FFFF) | ((a0 as u64) << 32) | ((a1 as u64) << 48)
        outPair[1] = (idx as u64) | ((argc as u64) << 16) | ((a2 as u64) << 20) | ((a3 as u64) << 36)
        true
    }
    private static fun registerBinRec(_ src: Span<u8>, _ toks: Span<u64>, w0: u64, w1: u64, w2: u64, recWord: usize, fnMeta: inout Span<u32>, recInfo: inout Span<u32>, namePool: inout Span<u8>, st: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires st.count >= 3 } {
        let instCnt = (w2 & 0xFFFF_FFFF) as usize
        let nTok = (w1 >> 32) as usize
        if ((w0 >> 16) & 6) != 0 || (w1 & 0xFFFF_FFFF) != 0xFFFF_FFFF || instCnt == 0 || nTok >= toks.count || st[0] >= 32 { return }
        let o: usize = tokenOffset(toks[nTok])
        let l: usize = tokenLength(toks[nTok])
        if l == 0 || o +% l > src.count || st[1] +% l > namePool.count || st[2] +% instCnt *% 2 > 2048 { return }
        for k in 0..l { namePool[st[1] +% k] = src[o +% k] }
        let f: usize = st[0]
        fnMeta[f *% 6] = st[2] as u32
        fnMeta[f *% 6 +% 1] = instCnt as u32
        fnMeta[f *% 6 +% 2] = ((w0 >> 40) & 0xFF) as u32
        fnMeta[f *% 6 +% 3] = ((w0 >> 32) & 0xFF) != 0 ? 1 : 0
        fnMeta[f *% 6 +% 4] = st[1] as u32
        fnMeta[f *% 6 +% 5] = l as u32
        recInfo[f *% 3] = recWord as u32
        recInfo[f *% 3 +% 1] = instCnt as u32
        recInfo[f *% 3 +% 2] = (w2 >> 32) as u32
        st[0] = f +% 1
        st[1] +%= l
        st[2] +%= instCnt *% 2
    }
    private static fun resolveFnIr(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, recWord: usize, instCnt: usize, cpCnt: usize, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, flatIr: inout Span<u64>, flatOff: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var pair = Span<u64>(stack: 2)
        for i in 0..instCnt {
            let w0: u64 = bin[recWord +% i *% 2]
            let aux: u64 = bin[recWord +% i *% 2 +% 1]
            if (w0 & 0xFF) == 34 && aux == 0 {
                if !TpdeWasm32Enc.rewriteCall(src, toks, bin, cpW: recWord +% instCnt *% 2, cpCnt: cpCnt, w0: w0, fnMeta, fnCount: fnCount, namePool, &pair) { return false }
                flatIr[flatOff +% i *% 2] = pair[0]
                flatIr[flatOff +% i *% 2 +% 1] = pair[1]
            } else { flatIr[flatOff +% i *% 2] = w0
                flatIr[flatOff +% i *% 2 +% 1] = aux }
        }
        true
    }

    /// Compiles a packed `0xA1F0` `LlvmBinEmit` binary IR stream directly into a WebAssembly 1.0 `.wasm` module!
    pub static fun emitBinStream(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, wCnt: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if wCnt < 7 || wCnt > bin.count { return 0 }
        var fnMeta = Span<u32>(stack: 192)
        var recInfo = Span<u32>(stack: 96)
        var namePool = Span<u8>(stack: 512)
        var st = Span<usize>(stack: 3)
        var pos: usize = 0
        for pos +% 5 <= wCnt limit 256 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
            let hdrW: usize = ((w0 >> 40) & 0xFF) > 16 ? 6 : 5
            let w2: u64 = bin[pos +% 2]
            TpdeWasm32Enc.registerBinRec(src, toks, w0: w0, w1: bin[pos +% 1], w2: w2, recWord: pos +% hdrW, &fnMeta, &recInfo, &namePool, &st)
            pos = pos +% hdrW +% ((w2 & 0xFFFF_FFFF) as usize) *% 2 +% (((w2 >> 32) as usize +% 1) >> 1)
        }
        if st[0] == 0 { return 0 }
        var flatIr = Span<u64>(stack: 2048)
        for f in 0..st[0] {
            if !TpdeWasm32Enc.resolveFnIr(src, toks, bin, recWord: recInfo[f *% 3] as usize, instCnt: recInfo[f *% 3 +% 1] as usize, cpCnt: recInfo[f *% 3 +% 2] as usize, fnMeta, fnCount: st[0], namePool, &flatIr, flatOff: fnMeta[f *% 6] as usize) { return 0 }
        }
        TpdeWasm32Enc.emitModule(flatIr, fnMeta, fnCount: st[0], namePool, &out)
    }
}
