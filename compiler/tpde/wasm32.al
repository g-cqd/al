/// Pure-`al` Zero-LLVM WebAssembly 1.0 (`wasm32`) Binary Bytecode Emitter (`compiler/tpde/wasm32.al`, `t828`/`t846`).
proven mod compiler.tpde.wasm32

use compiler.parser.cursor
use compiler.tpde.wasm32_agg
use compiler.tpde.wasm32_ext
use compiler.tpde.wasm32_wrap
/// Pure-`al` WebAssembly 1.0 binary encoder & flat-IR / `0xA1F0`-stream lowerer (`TpdeWasm32Enc`).
pub struct TpdeWasm32Enc {
    /// Encodes unsigned 64-bit integer `valIn` as canonical WebAssembly ULEB128.
    pub static fun putUleb(_ valIn: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Ext.putUleb(valIn, &out, &pos) }
    /// Encodes signed 64-bit integer `valIn` as canonical WebAssembly SLEB128.
    pub static fun putSleb(_ valIn: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Ext.putSleb(valIn, &out, &pos) }
    private static fun wasmArithByte(_ op: u32) -> u8
    spec { effects no_alloc, no_recursion } { (op >= 5 && op <= 12) ? (((0x8584_8382_807E_7D7C >> (((op -% 5) *% 8) as u64)) & 0xFF) as u8) : (op == 13 ? 0x86 : (op == 14 ? 0x88 : (op == 47 ? 0x7F : (op == 48 ? 0x81 : (op == 49 ? 0x87 : 0))))) }
    private static fun wasmCmpByte(_ op: u32) -> u8
    spec { effects no_alloc, no_recursion } { (op >= 15 && op <= 20) ? (((0x0000_5A56_5854_5251 >> (((op -% 15) *% 8) as u64)) & 0xFF) as u8) : ((op >= 50 && op <= 53) ? (((0x5955_5753 >> (((op -% 50) *% 8) as u64)) & 0xFF) as u8) : 0) }
    private static fun wasmLoadByte(_ ty: u32) -> u8
    spec { effects no_alloc, no_recursion } { (ty == 1 || ty == 2) ? 0x31 : (ty == 28 ? 0x30 : (ty == 3 ? 0x33 : (ty == 29 ? 0x32 : (ty == 4 ? 0x35 : (ty == 14 ? 0x34 : (ty == 18 ? 0x35 : 0x29)))))) }
    private static fun wasmStoreByte(_ ty: u32) -> u8
    spec { effects no_alloc, no_recursion } { (ty == 1 || ty == 2 || ty == 28) ? 0x3C : ((ty == 3 || ty == 29) ? 0x3D : ((ty == 4 || ty == 14 || ty == 18) ? 0x3E : 0x37)) }
    private static fun maskForTy(_ ty: u32) -> u64
    spec { effects no_alloc, no_recursion } { ty == 1 ? 1 : ((ty == 2 || ty == 28) ? 0xFF : ((ty == 3 || ty == 29) ? 0xFFFF : ((ty == 4 || ty == 14) ? 0xFFFF_FFFF : 0xFFFF_FFFF_FFFF_FFFF))) }
    private static fun sextShiftForSrcTy(_ srcTy: u32) -> i64
    spec { effects no_alloc, no_recursion } { (srcTy == 2 || srcTy == 28) ? 56 : ((srcTy == 3 || srcTy == 29) ? 48 : ((srcTy == 4 || srcTy == 14) ? 32 : 0)) }
    private static fun emitAlloca(dst: u32, ty: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let objW: i64 = (fnInfo.count >= 10 && fnInfo[9] > 0) ? (fnInfo[9] as i64) : 8
        let sz: i64 = (aux >= 8 && aux <= 4096) ? (aux as i64) : (ty == 13 ? (objW *% 8) : 8)
        TpdeWasm32Agg.emitBumpAlloc(bytes: sz, &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: fnInfo[0], &out, &pos)
    }
    private static fun emitMemOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        if op == 2 { TpdeWasm32Enc.emitAlloca(dst: dst, ty: ty, aux: aux, fnInfo, &out, &pos)
            return }
        if op == 4 {
            if ty == 13 { TpdeWasm32Agg.emitStructCopy(lhs: lhs, rhs: rhs, pCnt: pCnt, f64M: f64M, words: fnInfo.count >= 10 ? fnInfo[9] : 8, &out, &pos)
                return }
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(TpdeWasm32Enc.wasmStoreByte(ty), &out, &pos)
            TpdeWasm32Ext.put2(0, 0, &out, &pos)
            return
        }
        if op == 3 {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            if ty != 13 { TpdeWasm32Ext.put2(0xA7, TpdeWasm32Enc.wasmLoadByte(ty), &out, &pos)
                TpdeWasm32Ext.put2(0, 0, &out, &pos) }
        } else { let stride: i64 = TpdeWasm32Agg.gepStride(ty, aux: aux)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            if stride != 1 { TpdeWasm32Ext.putOpSleb(0x42, stride, &out, &pos)
                TpdeWasm32Ext.putB(0x7E, &out, &pos) }
            TpdeWasm32Ext.putB(0x7C, &out, &pos) }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitCastOp(op: u32, ty: u32, dst: u32, lhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        if op == 54 {
            let sh: i64 = TpdeWasm32Enc.sextShiftForSrcTy((aux & 0xFF) as u32)
            if sh > 0 { TpdeWasm32Ext.putOpSleb(0x42, sh, &out, &pos)
                TpdeWasm32Ext.putB(0x86, &out, &pos)
                TpdeWasm32Ext.putOpSleb(0x42, sh, &out, &pos)
                TpdeWasm32Ext.putB(0x87, &out, &pos) }
        } else {
            let mask: u64 = TpdeWasm32Enc.maskForTy(op == 22 ? ty : ((aux & 0xFF) as u32))
            if mask != 0xFFFF_FFFF_FFFF_FFFF { TpdeWasm32Ext.putOpSleb(0x42, mask as i64, &out, &pos)
                TpdeWasm32Ext.putB(0x83, &out, &pos) }
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: fnInfo[0], &out, &pos)
    }
    private static fun pushCallArg(vreg: u32, idx: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(vreg, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        if (((aux >> 52) >> (idx as u64)) & 1) != 0 { TpdeWasm32Ext.putB(0xBF, &out, &pos) }
        else if (((aux >> 56) >> (idx as u64)) & 1) != 0 { TpdeWasm32Ext.putB(0xA7, &out, &pos) }
    }
    private static fun emitCallOp(ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let argc = ((aux >> 16) & 0xF) as u32
        if argc >= 1 { TpdeWasm32Enc.pushCallArg(lhs, idx: 0, aux: aux, fnInfo, &out, &pos) }
        if argc >= 2 { TpdeWasm32Enc.pushCallArg(rhs, idx: 1, aux: aux, fnInfo, &out, &pos) }
        if argc >= 3 { TpdeWasm32Enc.pushCallArg(((aux >> 20) & 0xFFFF) as u32, idx: 2, aux: aux, fnInfo, &out, &pos) }
        if argc >= 4 { TpdeWasm32Enc.pushCallArg(((aux >> 36) & 0xFFFF) as u32, idx: 3, aux: aux, fnInfo, &out, &pos) }
        let isImp: bool = ((aux >> 62) & 1) != 0
        let targetIdx: u64 = (aux & 0xFFFF) +% (isImp ? 0 : (fnInfo[7] as u64))
        TpdeWasm32Ext.putOpUleb(0x10, targetIdx, &out, &pos)
        let rk = ((aux >> 60) & 3) as u32
        if rk != 0 || (!isImp && ty != 0) {
            if rk == 3 { TpdeWasm32Ext.putB(0xBD, &out, &pos) }
            else if rk == 2 { TpdeWasm32Ext.putB(0xAC, &out, &pos) }
            if dst != 0 { TpdeWasm32Ext.setVreg(dst: dst, paramCount: fnInfo[0], &out, &pos) } else { TpdeWasm32Ext.putB(0x1A, &out, &pos) }
        }
    }
    private static fun emitRetOp(op: u32, lhs: u32, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let rk: u32 = fnInfo[1]
        if rk != 0 && op == 31 { TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
            if rk == 3 { TpdeWasm32Ext.putB(0xBF, &out, &pos) } else if rk == 2 { TpdeWasm32Ext.putB(0xA7, &out, &pos) } }
        else if rk != 0 { if rk == 3 { TpdeWasm32Ext.putF64Bits(0, &out, &pos) } else { TpdeWasm32Ext.putOpSleb(rk == 2 ? 0x41 : 0x42, 0, &out, &pos) } }
        if fnInfo[4] != 0 { TpdeWasm32Ext.putOpUleb(0x20, fnInfo[5] as u64, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x24, 0, &out, &pos) }
        TpdeWasm32Ext.putB(0x0F, &out, &pos)
    }
    private static fun emitBranchOp(op: u32, dst: u32, lhs: u32, rhs: u32, brDepth: u32, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        if op == 28 {
            if (dst as usize) >= lblToBlk.count || lblToBlk[dst as usize] == 0xFFFF { pos[1] = 1
                return }
            TpdeWasm32Ext.putOpSleb(0x41, lblToBlk[dst as usize] as i64, &out, &pos)
        } else {
            if (dst as usize) >= lblToBlk.count || (rhs as usize) >= lblToBlk.count || lblToBlk[dst as usize] == 0xFFFF || lblToBlk[rhs as usize] == 0xFFFF { pos[1] = 1
                return }
            TpdeWasm32Ext.putOpSleb(0x41, lblToBlk[dst as usize] as i64, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x41, lblToBlk[rhs as usize] as i64, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x1B, &out, &pos)
        }
        TpdeWasm32Ext.putOpUleb(0x20, fnInfo[3] as u64, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x21, (fnInfo[5] +% 1) as u64, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x21, fnInfo[3] as u64, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x0C, brDepth as u64, &out, &pos)
    }
    private static fun emitPhi2Op(dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let la = (aux & 0xFFFF_FFFF) as usize
        let blkA: u32 = la == 0xFFFF_FFFF ? 0 : (la < lblToBlk.count ? lblToBlk[la] : 0xFFFF)
        if blkA == 0xFFFF { pos[1] = 1
            return }
        TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        TpdeWasm32Ext.pushOperand(rhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x20, (fnInfo[5] +% 1) as u64, &out, &pos)
        TpdeWasm32Ext.putOpSleb(0x41, blkA as i64, &out, &pos)
        TpdeWasm32Ext.put2(0x46, 0x1B, &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: fnInfo[0], &out, &pos)
    }
    private static fun emitScalarArith(op: u32, dst: u32, lhs: u32, rhs: u32, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        let ab: u8 = TpdeWasm32Enc.wasmArithByte(op)
        let cb: u8 = ab == 0 ? TpdeWasm32Enc.wasmCmpByte(op) : 0
        if ab == 0 && cb == 0 { pos[1] = 1
            return }
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putB(ab != 0 ? ab : cb, &out, &pos)
        if cb != 0 { TpdeWasm32Ext.putB(0xAC, &out, &pos) }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitScalarOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        if TpdeWasm32Ext.emitFloatOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, paramCount: pCnt, f64Mask: f64M, &out, &pos)
            || TpdeWasm32Agg.emitAggOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos)
            || TpdeWasm32Agg.emitExtraOp(op: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) { return }
        if op == 1 { TpdeWasm32Ext.putOpSleb(0x42, aux as i64, &out, &pos) }
        else if op == 33 { TpdeWasm32Ext.putOpUleb(0x20, aux & 0xFF, &out, &pos)
            if (aux & 0xFF) < 16 && ((f64M >> ((aux & 0xFF) as u32)) & 1) != 0 { TpdeWasm32Ext.putB(0xBD, &out, &pos) } }
        else if op == 23 { TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.pushOperand((aux & 0xFFFF) as u32, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x1B, &out, &pos) }
        else { TpdeWasm32Enc.emitScalarArith(op: op, dst: dst, lhs: lhs, rhs: rhs, pCnt: pCnt, f64M: f64M, &out, &pos)
            return }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitOneInst(w0: u64, aux: u64, brDepth: u32, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let op = (w0 & 0xFF) as u32
        let ty = ((w0 >> 8) & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        switch op {
            case 0, 30 {}
            case 44 { TpdeWasm32Agg.emitErrorOp(dst: dst, lhs: lhs, aux: aux, fnInfo, &out, &pos) }
            case 31, 32, 39 { TpdeWasm32Enc.emitRetOp(op: op, lhs: lhs, fnInfo, &out, &pos) }
            case 28, 29 { TpdeWasm32Enc.emitBranchOp(op: op, dst: dst, lhs: lhs, rhs: rhs, brDepth: brDepth, fnInfo, lblToBlk, &out, &pos) }
            case 2, 3, 4, 24 { TpdeWasm32Enc.emitMemOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
            case 21, 22, 54 { TpdeWasm32Enc.emitCastOp(op: op, ty: ty, dst: dst, lhs: lhs, aux: aux, fnInfo, &out, &pos) }
            case 34 { TpdeWasm32Enc.emitCallOp(ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
            case 40 { TpdeWasm32Enc.emitPhi2Op(dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, lblToBlk, &out, &pos) }
            default { TpdeWasm32Enc.emitScalarOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
        }
    }
    private static fun recordLabelBlock(i: usize, dst: u32, blkStart: inout Span<u32>, blkEnd: inout Span<u32>, lblToBlk: inout Span<u32>, blkCnt: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blkStart.count >= 256 && blkEnd.count >= 256 && lblToBlk.count >= 256 && blkCnt.count >= 1 } {
        if dst >= 256 { return false }
        if i == 0 { lblToBlk[dst as usize] = 0
            return true }
        let b: u32 = blkCnt[0]
        if b >= 256 { return false }
        blkEnd[(b -% 1) as usize] = i as u32
        blkStart[b as usize] = i as u32
        lblToBlk[dst as usize] = b
        blkCnt[0] = b +% 1
        true
    }
    private static fun scanFnLayout(_ ir: Span<u64>, irOff: usize, instCount: usize, blkStart: inout Span<u32>, blkEnd: inout Span<u32>, lblToBlk: inout Span<u32>, stats: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires blkStart.count >= 256 && blkEnd.count >= 256 && lblToBlk.count >= 256 && stats.count >= 5 } {
        for k in 0..256 { lblToBlk[k] = 0xFFFF }
        var maxVreg: u32 = 0
        var blkCnt = Span<u32>(stack: 1)
        blkCnt[0] = 1
        blkStart[0] = 0
        for i in 0..instCount {
            let w0: u64 = ir[irOff +% i *% 2]
            let op = (w0 & 0xFF) as u32
            let dst = ((w0 >> 16) & 0xFFFF) as u32
            if TpdeWasm32Agg.isStackAllocOp(op) { stats[2] = 1 }
            if op == 28 || op == 29 { stats[3] = 1 }
            if op == 30 { stats[3] = 1
                if !TpdeWasm32Enc.recordLabelBlock(i: i, dst: dst, &blkStart, &blkEnd, &lblToBlk, &blkCnt) { return false } }
            else if op != 28 && op != 29 && dst < 0x8000 && dst > maxVreg { maxVreg = dst }
        }
        blkEnd[(blkCnt[0] -% 1) as usize] = instCount as u32
        stats[0] = maxVreg
        stats[1] = blkCnt[0]
        maxVreg < 2048
    }
    private static fun isTerminatorOp(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } { op == 28 || op == 29 || op == 31 || op == 32 || op == 39 }
    private static fun emitCfgDispatchBody(_ ir: Span<u64>, irOff: usize, blkCnt: u32, _ blkStart: Span<u32>, _ blkEnd: Span<u32>, _ fnInfo: Span<u32>, _ lblToBlk: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        TpdeWasm32Ext.put2(0x03, 0x40, &out, &pos)
        for _ in 0..blkCnt { TpdeWasm32Ext.put2(0x02, 0x40, &out, &pos) }
        TpdeWasm32Ext.putOpUleb(0x20, fnInfo[3] as u64, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x0E, blkCnt as u64, &out, &pos)
        for b in 0..blkCnt { TpdeWasm32Ext.putUleb(b as u64, &out, &pos) }
        TpdeWasm32Ext.putUleb((blkCnt -% 1) as u64, &out, &pos)
        for b in 0..blkCnt {
            TpdeWasm32Ext.putB(0x0B, &out, &pos)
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
                TpdeWasm32Ext.putOpUleb(0x20, fnInfo[3] as u64, &out, &pos)
                TpdeWasm32Ext.putOpUleb(0x21, (fnInfo[5] +% 1) as u64, &out, &pos)
                TpdeWasm32Ext.putOpSleb(0x41, (b +% 1) as i64, &out, &pos)
                TpdeWasm32Ext.putOpUleb(0x21, fnInfo[3] as u64, &out, &pos)
                TpdeWasm32Ext.putOpUleb(0x0C, brDepth as u64, &out, &pos)
            }
        }
        TpdeWasm32Ext.put2(0x0B, 0x00, &out, &pos)
    }
    private static fun emitOneFnBody(_ ir: Span<u64>, _ fnMeta: Span<u32>, f: usize, impCnt: u32, strImpSlot: u32, objWords: u32, body: inout Span<u8>, bPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires bPos.count >= 2 } {
        let irOff = fnMeta[f *% 8] as usize
        let instCount = fnMeta[f *% 8 +% 1] as usize
        if instCount == 0 || irOff +% instCount *% 2 > ir.count { bPos[1] = 1
            return }
        var blkStart = Span<u32>(stack: 256)
        var blkEnd = Span<u32>(stack: 256)
        var lblToBlk = Span<u32>(stack: 256)
        var stats = Span<u32>(stack: 5)
        if !TpdeWasm32Enc.scanFnLayout(ir, irOff: irOff, instCount: instCount, &blkStart, &blkEnd, &lblToBlk, &stats) { bPos[1] = 1
            return }
        let paramCount: u32 = fnMeta[f *% 8 +% 2]
        let i64LocCnt: u32 = stats[0] +% 1
        let hasExtraI32: bool = stats[2] != 0 || stats[3] != 0
        var fnInfo = Span<u32>(stack: 10)
        TpdeWasm32Ext.fillFnInfo(paramCount: paramCount, retKind: fnMeta[f *% 8 +% 3], i64LocCnt: i64LocCnt, hasAlloca: stats[2], f64Mask: fnMeta[f *% 8 +% 6], impCnt: impCnt, &fnInfo)
        fnInfo[8] = strImpSlot
        fnInfo[9] = objWords
        TpdeWasm32Ext.putUleb(hasExtraI32 ? 2 : 1, &body, &bPos)
        TpdeWasm32Ext.putUleb(i64LocCnt as u64, &body, &bPos)
        TpdeWasm32Ext.putB(0x7E, &body, &bPos)
        if hasExtraI32 { TpdeWasm32Ext.put2(3, 0x7F, &body, &bPos) }
        if stats[2] != 0 { TpdeWasm32Ext.putOpUleb(0x23, 0, &body, &bPos)
            TpdeWasm32Ext.putOpUleb(0x21, fnInfo[5] as u64, &body, &bPos) }
        if stats[3] != 0 { TpdeWasm32Enc.emitCfgDispatchBody(ir, irOff: irOff, blkCnt: stats[1], blkStart, blkEnd, fnInfo, lblToBlk, &body, &bPos) }
        else { for i in 0..instCount { TpdeWasm32Enc.emitOneInst(w0: ir[irOff +% i *% 2], aux: ir[irOff +% i *% 2 +% 1], brDepth: 0, fnInfo, lblToBlk, &body, &bPos) } }
        TpdeWasm32Ext.putB(0x0B, &body, &bPos)
    }
    /// Emits a typed WebAssembly 1.0 module with optional `env.al_*` imports, `Table`/`Element`, `i32`/`f64`/`i64` signatures, and Data Section.
    pub static fun emitTypedModule(_ irPool: Span<u64>, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, importMask: u32, _ dataBuf: Span<u8>, dataLen: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if fnCount == 0 || fnCount > 256 || fnCount *% 8 > fnMeta.count || out.count < 64 { return 0 }
        var pos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putAll(0x00, 0x61, 0x73, 0x6D, &out, &pos)
        TpdeWasm32Ext.putAll(0x01, 0x00, 0x00, 0x00, &out, &pos)
        var modFlags = Span<u32>(stack: 2)
        TpdeWasm32Wrap.scanModuleFlags(irPool, fnMeta, fnCount: fnCount, &modFlags)
        let hasInd: bool = modFlags[0] != 0
        let wrapCnt: usize = TpdeWasm32Wrap.emitHeadersWithWraps(importMask: importMask, fnMeta, fnCount: fnCount, namePool, hasTable: hasInd, &out, &pos)
        let impCnt: u32 = TpdeWasm32Ext.importCount(importMask)
        let strSlot: u32 = TpdeWasm32Ext.importSlot(mask: importMask, bit: 4)
        if hasInd { TpdeWasm32Wrap.emitElemSection(impCnt: impCnt, fnCount: fnCount, &out, &pos) }
        var codeSec = Span<u8>(stack: 65_536)
        var cPos = Span<usize>(stack: 2)
        var fnBody = Span<u8>(stack: 32_768)
        var bPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putUleb((fnCount +% wrapCnt) as u64, &codeSec, &cPos)
        for f in 0..fnCount { bPos[0] = 0
            bPos[1] = 0
            TpdeWasm32Enc.emitOneFnBody(irPool, fnMeta, f: f, impCnt: impCnt, strImpSlot: strSlot, objWords: modFlags[1], &fnBody, &bPos)
            if bPos[1] != 0 { return 0 }
            TpdeWasm32Ext.putUleb(bPos[0] as u64, &codeSec, &cPos)
            TpdeWasm32Ext.putBytes(fnBody, lo: 0, len: bPos[0], &codeSec, &cPos) }
        if wrapCnt > 0 { TpdeWasm32Wrap.appendWrapBodies(fnMeta, fnCount: fnCount, impCnt: impCnt, &codeSec, &cPos) }
        TpdeWasm32Ext.emitSection(id: 10, codeSec, &cPos, &out, &pos)
        TpdeWasm32Ext.emitDataSection(dataBuf, dataLen: dataLen, &out, &pos)
        pos[1] == 0 ? pos[0] : 0
    }
    /// Emits a WebAssembly 1.0 `.wasm` binary for `fnCount` functions packed in `irPool` (legacy stride-6 `fnMeta`).
    pub static fun emitModule(_ irPool: Span<u64>, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if fnCount == 0 || fnCount > 128 || fnCount *% 6 > fnMeta.count { return 0 }
        var meta8 = Span<u32>(stack: 1024)
        for f in 0..fnCount { for k in 0..6 { meta8[f *% 8 +% k] = fnMeta[f *% 6 +% k] } }
        var empty = Span<u8>(stack: 1)
        TpdeWasm32Enc.emitTypedModule(irPool, meta8, fnCount: fnCount, namePool, importMask: 0, empty, dataLen: 0, &out)
    }
    /// Emits a single-function WebAssembly 1.0 `.wasm` module exporting `exportName` + `memory`.
    pub static fun emitFunctionModule(_ ir: Span<u64>, instCount: usize, paramCount: u32, retNonVoid: bool, _ exportName: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var meta = Span<u32>(stack: 6)
        meta[1] = instCount as u32
        meta[2] = paramCount
        meta[3] = retNonVoid ? 1 : 0
        meta[5] = exportName.count as u32
        TpdeWasm32Enc.emitModule(ir, meta, fnCount: 1, exportName, &out)
    }
    private static fun packCallArgs(_ bin: Span<u64>, cpW: usize, off: usize, argc: usize, idx: u32, _ fnMeta: Span<u32>, w0: u64, outPair: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires outPair.count >= 2 } {
        let a0: u32 = argc >= 1 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) : 0
        let a1: u32 = argc >= 2 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5) : 0
        let a2: u32 = argc >= 3 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 7) : 0
        let a3: u32 = argc >= 4 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 9) : 0
        let f64M = (fnMeta[(idx as usize) *% 8 +% 6] & 0xF) as u64
        let rk = (fnMeta[(idx as usize) *% 8 +% 3] & 3) as u64
        outPair[0] = (w0 & 0xFFFF_FFFF) | ((a0 as u64) << 32) | ((a1 as u64) << 48)
        outPair[1] = (idx as u64) | ((argc as u64) << 16) | ((a2 as u64) << 20) | ((a3 as u64) << 36) | (f64M << 52) | (rk << 60)
    }
    private static fun rewriteCall(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ recMeta: Span<u32>, w0: u64, _ fnMeta: Span<u32>, _ namePool: Span<u8>, _ strInfo: Span<u32>, impMask: inout Span<u32>, outPair: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires recMeta.count >= 3 && impMask.count >= 1 && outPair.count >= 2 } {
        let cpW = recMeta[0] as usize
        let off = ((w0 >> 32) & 0xFFFF) as usize
        if off +% 3 > (recMeta[1] as usize) { return false }
        let ot: u32 = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off)
        let nt: u32 = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 1)
        let argc = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 2) as usize
        if off +% 3 +% argc *% 2 > (recMeta[1] as usize) { return false }
        var cInfo = Span<u32>(stack: 5)
        cInfo[0] = cpW as u32
        cInfo[1] = off as u32
        cInfo[2] = ot
        cInfo[3] = nt
        cInfo[4] = argc as u32
        let extR: i32 = TpdeWasm32Agg.tryRewriteExtendedCall(src, toks, bin, cInfo, w0: w0, &impMask, &outPair)
        if extR != 0 { return extR > 0 }
        let sp: i32 = TpdeWasm32Ext.tryRewriteSpecialCall(src, toks, bin, cInfo, w0: w0, strInfo, &impMask, &outPair)
        if sp != 0 { return sp > 0 }
        if argc > 4 { return false }
        let idx: u32 = TpdeWasm32Agg.findQualFnIdx(src, toks, ownerTok: ot, nameTok: nt, fnMeta, fnCount: recMeta[2] as usize, namePool)
        if idx == 0xFFFF { return false }
        TpdeWasm32Enc.packCallArgs(bin, cpW: cpW, off: off, argc: argc, idx: idx, fnMeta, w0: w0, &outPair)
        true
    }
    private static fun copyRecName(_ src: Span<u8>, _ toks: Span<u64>, w0: u64, w1: u64, isTest: bool, namePool: inout Span<u8>, at off: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if isTest { return TpdeWasm32Ext.writeTestExportName(testId: ((w0 >> 48) & 0xFFFF) as u32, &namePool, at: off) }
        TpdeWasm32Agg.writeQualName(src, toks, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, &namePool, at: off)
    }
    private static fun registerBinRec(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, pos: usize, hdrW: usize, fnMeta: inout Span<u32>, recInfo: inout Span<u32>, namePool: inout Span<u8>, st: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let w0: u64 = bin[pos]
        let w1: u64 = bin[pos +% 1]
        let w2: u64 = bin[pos +% 2]
        let flags = ((w0 >> 16) & 0xFFFF) as u32
        let instCnt = (w2 & 0xFFFF_FFFF) as usize
        let isTest: bool = (flags & 2) != 0
        if (flags & 20) != 0 || instCnt == 0 { return }
        if st[0] >= 256 || st[2] +% instCnt *% 2 > 32_768 { st[3] = 1
            return }
        let i32Info: u32 = TpdeWasm32Wrap.packI32ParamInfo(w0: w0, w3: bin[pos +% 3])
        if (i32Info & 0x1_0000) != 0 { st[3] = 1
            return }
        let l: usize = TpdeWasm32Enc.copyRecName(src, toks, w0: w0, w1: w1, isTest: isTest, &namePool, at: st[1])
        if l == 0 { st[3] = 1
            return }
        let rf: u32 = TpdeWasm32Wrap.packRetAndF64Mask(w0: w0, w3: bin[pos +% 3], isTest: isTest)
        let f: usize = st[0]
        fnMeta[f *% 8] = st[2] as u32
        fnMeta[f *% 8 +% 1] = instCnt as u32
        fnMeta[f *% 8 +% 2] = ((w0 >> 40) & 0xFF) as u32
        fnMeta[f *% 8 +% 3] = rf & 0xFF
        fnMeta[f *% 8 +% 4] = st[1] as u32
        fnMeta[f *% 8 +% 5] = l as u32
        fnMeta[f *% 8 +% 6] = rf >> 8
        fnMeta[f *% 8 +% 7] = i32Info
        recInfo[f *% 3] = (pos +% hdrW) as u32
        recInfo[f *% 3 +% 1] = instCnt as u32
        recInfo[f *% 3 +% 2] = (w2 >> 32) as u32
        st[0] = f +% 1
        st[1] +%= l
        st[2] +%= instCnt *% 2
    }
    private static fun resolveFnIr(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ recInfo: Span<u32>, f: usize, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, dataBuf: inout Span<u8>, dataPos: inout Span<usize>, impMask: inout Span<u32>, flatIr: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires dataPos.count >= 1 && impMask.count >= 1 } {
        let recWord = recInfo[f *% 3] as usize
        let instCnt = recInfo[f *% 3 +% 1] as usize
        let flatOff = fnMeta[f *% 8] as usize
        var recMeta = Span<u32>(stack: 3)
        recMeta[0] = (recWord +% instCnt *% 2) as u32
        recMeta[1] = recInfo[f *% 3 +% 2]
        recMeta[2] = fnCount as u32
        var pair = Span<u64>(stack: 2)
        var strInfo = Span<u32>(stack: 256)
        for i in 0..instCnt {
            let w0: u64 = bin[recWord +% i *% 2]
            let aux: u64 = bin[recWord +% i *% 2 +% 1]
            let op = (w0 & 0xFF) as u32
            let dr: i32 = TpdeWasm32Agg.resolveDataOrFnRef(src, toks, op: op, w0: w0, aux: aux, fnMeta, fnCount: fnCount, namePool, &dataBuf, &dataPos, &strInfo, &pair)
            if dr < 0 { return false }
            if dr > 0 { flatIr[flatOff +% i *% 2] = pair[0]
                flatIr[flatOff +% i *% 2 +% 1] = pair[1] }
            else if op == 34 && aux == 0 {
                if !TpdeWasm32Enc.rewriteCall(src, toks, bin, recMeta, w0: w0, fnMeta, namePool, strInfo, &impMask, &pair) { return false }
                flatIr[flatOff +% i *% 2] = pair[0]
                flatIr[flatOff +% i *% 2 +% 1] = pair[1]
            } else { flatIr[flatOff +% i *% 2] = w0
                flatIr[flatOff +% i *% 2 +% 1] = aux }
        }
        true
    }
    private static fun patchImportAndIndirect(flatIr: inout Span<u64>, totalWords: usize, impMask: u32, _ fnMeta: Span<u32>, fnCount: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let impCnt: u32 = TpdeWasm32Ext.importCount(impMask)
        let indTy: u32 = TpdeWasm32Agg.findI64ToI64TypeIdx(impCnt: impCnt, fnMeta, fnCount: fnCount)
        var i: usize = 0
        for i +% 2 <= totalWords limit 32_768 {
            let w0: u64 = flatIr[i]
            let aux: u64 = flatIr[i +% 1]
            let op = (w0 & 0xFF) as u32
            if op == 34 && ((aux >> 62) & 1) != 0 {
                flatIr[i +% 1] = (aux & 0xFFFF_FFFF_FFFF_0000) | (TpdeWasm32Ext.importSlot(mask: impMask, bit: (aux & 0xFFFF) as u32) as u64)
            } else if op == 85 {
                if indTy == 0xFFFF { return false }
                flatIr[i +% 1] = indTy as u64
            }
            i +%= 2
        }
        true
    }
    /// Compiles a packed `0xA1F0` `LlvmBinEmit` binary IR stream directly into a WebAssembly 1.0 `.wasm` module!
    pub static fun emitBinStream(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, wCnt: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if wCnt < 7 || wCnt > bin.count { return 0 }
        var fnMeta = Span<u32>(stack: 2048)
        var recInfo = Span<u32>(stack: 768)
        var namePool = Span<u8>(stack: 4096)
        var st = Span<usize>(stack: 4)
        var pos: usize = 0
        for pos +% 5 <= wCnt limit 512 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
            let hdrW: usize = ((w0 >> 40) & 0xFF) > 16 ? 6 : 5
            let w2: u64 = bin[pos +% 2]
            TpdeWasm32Enc.registerBinRec(src, toks, bin, pos: pos, hdrW: hdrW, &fnMeta, &recInfo, &namePool, &st)
            if st[3] != 0 { return 0 }
            pos = pos +% hdrW +% ((w2 & 0xFFFF_FFFF) as usize) *% 2 +% (((w2 >> 32) as usize +% 1) >> 1)
        }
        if st[0] == 0 { return 0 }
        var flatIr = Span<u64>(stack: 32_768)
        var dataBuf = Span<u8>(stack: 4096)
        var dataPos = Span<usize>(stack: 1)
        var impMask = Span<u32>(stack: 1)
        for f in 0..st[0] {
            if !TpdeWasm32Enc.resolveFnIr(src, toks, bin, recInfo, f: f, fnMeta, fnCount: st[0], namePool, &dataBuf, &dataPos, &impMask, &flatIr) { return 0 }
        }
        if !TpdeWasm32Enc.patchImportAndIndirect(&flatIr, totalWords: st[2], impMask: impMask[0], fnMeta, fnCount: st[0]) { return 0 }
        TpdeWasm32Enc.emitTypedModule(flatIr, fnMeta, fnCount: st[0], namePool, importMask: impMask[0], dataBuf, dataLen: dataPos[0], &out)
    }
}
