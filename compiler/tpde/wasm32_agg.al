/// Pure-`al` Zero-LLVM WebAssembly 1.0 Aggregate, Span, Interpolation, Intrinsic & Closure Extensions (`compiler/tpde/wasm32_agg.al`).
/// Uncapped shadow-stack objects (`41..43`), `Span<T>` (`27/45/46`), `IO.println`, `Math.*`, `Bits.*`, and `call_indirect` (`85`).
proven mod compiler.tpde.wasm32_agg

use compiler.parser.cursor
use compiler.tpde.wasm32_ext
use compiler.tpde.wasm32_wrap

/// Pure-`al` WebAssembly 1.0 aggregate, Span, interpolation, intrinsic, and indirect-call lowering helpers.
pub struct TpdeWasm32Agg {
    /// Returns `true` iff `op` allocates from the shadow stack (`global 0`).
    pub static fun isStackAllocOp(_ op: u32) -> bool spec { effects no_alloc, no_recursion } { op == 2 || op == 27 || op == 36 || op == 37 || op == 41 || op == 45 || op == 46 || op == 86 }
    /// Returns element byte stride for `Span<T>` LLVM type IDs (`tyId == 9/24/26 -> 8`, `8/23/25 -> 4`, `41/42 -> 2`, else `1`).
    pub static fun spanElemBytes(_ tyId: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if tyId == 9 || tyId == 24 || tyId == 26 { return 8 }
        (tyId == 8 || tyId == 23 || tyId == 25) ? 4 : ((tyId == 41 || tyId == 42) ? 2 : 1)
    }
    /// Returns natural byte stride for `gep` (`op == 24`) element type IDs.
    pub static fun gepStride(_ tyId: u32, aux: u64) -> i64 spec { effects no_alloc, no_recursion } {
        switch tyId {
            case 5, 6, 15, 19 { 8 } case 4, 14, 18 { 4 } case 3, 29 { 2 }
            case 0 { (aux > 0 && aux <= 1024) ? (aux as i64) : 1 } default { 1 }
        }
    }
    /// Allocates `bytes` from the downward shadow stack (`global 0`) with stack-underflow trap (`$sp < bytes + 1024 -> unreachable`, BSOTA-44C F-03).
    pub static fun emitBumpAlloc(bytes: i64, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putOpUleb(0x23, 0, &out, &pos)
        TpdeWasm32Ext.putOpSleb(0x41, bytes +% 1024, &out, &pos)
        TpdeWasm32Ext.putAll(0x49, 0x04, 0x40, 0x00, &out, &pos)
        TpdeWasm32Ext.putB(0x0B, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x23, 0, &out, &pos)
        TpdeWasm32Ext.putOpSleb(0x41, bytes, &out, &pos)
        TpdeWasm32Ext.put2(0x6B, 0x24, &out, &pos)
        TpdeWasm32Ext.put2(0, 0x23, &out, &pos)
        TpdeWasm32Ext.put2(0, 0xAC, &out, &pos)
    }
    /// Emits `objectZero` (`41`), `objectSet` (`42`), `objectGet` (`43`), `structNew1/2` (`36/37`), `fieldGet` (`38`), `extractValue` (`25`), `stackSpan` (`27`), `stringSpan` (`45`), `spanSlice` (`46`), and uncapped `structCopy` (`op == 4 && ty == 13`).
    pub static fun emitStructCopy(lhs: u32, rhs: u32, pCnt: u32, f64M: u32, words: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        let lim: usize = words > 0 ? (words as usize) : 8
        for k in 0..lim {
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x29, &out, &pos)
            TpdeWasm32Ext.putB(0, &out, &pos)
            TpdeWasm32Ext.putUleb((k *% 8) as u64, &out, &pos)
            TpdeWasm32Ext.put2(0x37, 0, &out, &pos)
            TpdeWasm32Ext.putUleb((k *% 8) as u64, &out, &pos)
        }
    }
    pub static fun emitAggOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        if op == 41 || op == 42 || op == 43 { return TpdeWasm32Agg.emitObjectOp(op: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
        if op == 36 || op == 37 || op == 38 || op == 25 { return TpdeWasm32Agg.emitPairOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
        if op == 27 || op == 45 || op == 46 { return TpdeWasm32Agg.emitSpanOp(op: op, ty: ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, fnInfo, &out, &pos) }
        false
    }
    private static fun emitObjectOp(op: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        let objWords: u32 = fnInfo.count >= 10 && fnInfo[9] > 0 ? fnInfo[9] : 8
        if op == 41 {
            TpdeWasm32Agg.emitBumpAlloc(bytes: (objWords as i64) *% 8, &out, &pos)
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            for k in 0..(objWords as usize) {
                TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
                TpdeWasm32Ext.putB(0xA7, &out, &pos)
                TpdeWasm32Ext.putOpSleb(0x42, 0, &out, &pos)
                TpdeWasm32Ext.put2(0x37, 0, &out, &pos)
                TpdeWasm32Ext.putUleb((k *% 8) as u64, &out, &pos)
            }
            return true
        }
        if op == 42 {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.put2(0x37, 0, &out, &pos)
            TpdeWasm32Ext.putUleb(aux *% 8, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            return true
        }
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.put2(0xA7, 0x29, &out, &pos)
        TpdeWasm32Ext.putB(0, &out, &pos)
        TpdeWasm32Ext.putUleb((rhs as u64) *% 8, &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
        true
    }
    /// Emits `errorOpcode` (`op == 44`) using fixed linear-memory TLS slots (`0x40` = flag, `0x48` = error value).
    pub static fun emitErrorOp(dst: u32, lhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        if aux == 0 {
            TpdeWasm32Ext.putOpSleb(0x41, 0x48, &out, &pos)
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: fnInfo[6], &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 0, 0x41, &out, &pos)
            TpdeWasm32Ext.putSleb(0x40, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, 1, &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 0, 0x01, &out, &pos)
            pos[0] -%= 1
        } else if aux == 2 {
            TpdeWasm32Ext.putOpSleb(0x41, 0x40, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, 0, &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 0, 0x01, &out, &pos)
            pos[0] -%= 1
        } else {
            TpdeWasm32Ext.putOpSleb(0x41, aux == 1 ? 0x40 : 0x48, &out, &pos)
            TpdeWasm32Ext.putAll(0x29, 0, 0, 0x01, &out, &pos)
            pos[0] -%= 1
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
        }
    }
    private static fun emitPairFieldStore(dst: u32, val: u32, off: u8, isConst: bool, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putB(0xA7, &out, &pos)
        if isConst { TpdeWasm32Ext.putOpSleb(0x42, val as i64, &out, &pos) } else { TpdeWasm32Ext.pushOperand(val, paramCount: pCnt, f64ParamMask: f64M, &out, &pos) }
        TpdeWasm32Ext.putAll(0x37, 0, off, 0x01, &out, &pos)
        pos[0] -%= 1
    }
    private static fun emitPairOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        if op == 36 || op == 37 {
            let isThrow3: bool = op == 36 && ty == 44
            if isThrow3 { TpdeWasm32Ext.putOpSleb(0x41, 0x50, &out, &pos)
                TpdeWasm32Ext.putB(0xAC, &out, &pos) } else { TpdeWasm32Agg.emitBumpAlloc(bytes: 16, &out, &pos) }
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            TpdeWasm32Agg.emitPairFieldStore(dst: dst, val: lhs, off: 0, isConst: false, pCnt: pCnt, f64M: f64M, &out, &pos)
            if op == 37 || isThrow3 { TpdeWasm32Agg.emitPairFieldStore(dst: dst, val: rhs, off: 8, isConst: false, pCnt: pCnt, f64M: f64M, &out, &pos) }
            if isThrow3 { TpdeWasm32Agg.emitPairFieldStore(dst: dst, val: (aux & 1) as u32, off: 16, isConst: true, pCnt: pCnt, f64M: f64M, &out, &pos) }
            return true
        }
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.put2(0xA7, 0x29, &out, &pos)
        TpdeWasm32Ext.putB(0, &out, &pos)
        TpdeWasm32Ext.putUleb((op == 25 ? (aux & 7) : ((rhs as u64) & 7)) *% 8, &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
        true
    }
    private static fun emitSpanSliceGuard(lhs: u32, rhs: u32, lenV: u32, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putAll(0xA7, 0x29, 0, 8, &out, &pos)
        TpdeWasm32Ext.putAll(0x56, 0x04, 0x40, 0x00, &out, &pos)
        TpdeWasm32Ext.putB(0x0B, &out, &pos)
        TpdeWasm32Ext.pushOperand(lenV, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putAll(0xA7, 0x29, 0, 8, &out, &pos)
        TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.put2(0x7D, 0x56, &out, &pos)
        TpdeWasm32Ext.putAll(0x04, 0x40, 0x00, 0x0B, &out, &pos)
    }
    private static fun emitSpanOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        let elemB = TpdeWasm32Agg.spanElemBytes(ty) as i64
        if op == 27 {
            let cnt: i64 = (aux > 0 && aux <= 1024) ? (aux as i64) : 1
            TpdeWasm32Agg.emitBumpAlloc(bytes: ((cnt *% elemB +% 7) / 8) *% 8 +% 16, &out, &pos)
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, 16, &out, &pos)
            TpdeWasm32Ext.putAll(0x7C, 0x37, 0, 0, &out, &pos)
            TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, cnt, &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 8, 0x01, &out, &pos)
            pos[0] -%= 1
            return true
        }
        if op == 45 {
            TpdeWasm32Agg.emitBumpAlloc(bytes: 16, &out, &pos)
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, (aux & 0xFFFF_FFFF) as i64, &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 0, 0x01, &out, &pos)
            pos[0] -%= 1
            TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(0xA7, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, (aux >> 32) as i64, &out, &pos)
            TpdeWasm32Ext.putAll(0x37, 0, 8, 0x01, &out, &pos)
            pos[0] -%= 1
            return true
        }
        let lenV = (aux & 0xFFFF) as u32
        TpdeWasm32Agg.emitSpanSliceGuard(lhs: lhs, rhs: rhs, lenV: lenV, pCnt: pCnt, f64M: f64M, &out, &pos)
        TpdeWasm32Agg.emitBumpAlloc(bytes: 16, &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
        TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putB(0xA7, &out, &pos)
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putAll(0xA7, 0x29, 0, 0, &out, &pos)
        TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        if elemB != 1 { TpdeWasm32Ext.putOpSleb(0x42, elemB, &out, &pos)
            TpdeWasm32Ext.putB(0x7E, &out, &pos) }
        TpdeWasm32Ext.putAll(0x7C, 0x37, 0, 0, &out, &pos)
        TpdeWasm32Ext.pushOperand(dst, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putB(0xA7, &out, &pos)
        TpdeWasm32Ext.pushOperand(lenV, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        TpdeWasm32Ext.putAll(0x37, 0, 8, 0x01, &out, &pos)
        pos[0] -%= 1
        true
    }
    private static fun emitByteSwap64(dst: u32, lhs: u32, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putOpSleb(0x42, 0, &out, &pos)
        for k in 0..8 {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, (k *% 8) as i64, &out, &pos)
            TpdeWasm32Ext.putB(0x88, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, 0xFF, &out, &pos)
            TpdeWasm32Ext.putB(0x83, &out, &pos)
            TpdeWasm32Ext.putOpSleb(0x42, ((7 -% k) *% 8) as i64, &out, &pos)
            TpdeWasm32Ext.put2(0x86, 0x84, &out, &pos)
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitMathExtraOp(op: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        if op == 77 {
            TpdeWasm32Ext.putB(0xBF, &out, &pos)
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.put2(0xBF, 0xA2, &out, &pos)
            TpdeWasm32Ext.pushOperand((aux & 0xFFFF) as u32, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putAll(0xBF, 0xA0, 0xBD, 0x01, &out, &pos)
            pos[0] -%= 1
        } else { TpdeWasm32Ext.putAll(0xBF, op == 73 ? 0x9C : (op == 74 ? 0x9B : (op == 75 ? 0x9D : 0x9E)), 0xBD, 0x01, &out, &pos)
            pos[0] -%= 1 }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitBitsExtraOp(op: u32, dst: u32, lhs: u32, rhs: u32, pCnt: u32, f64M: u32, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if op == 83 { TpdeWasm32Agg.emitByteSwap64(dst: dst, lhs: lhs, pCnt: pCnt, f64M: f64M, &out, &pos)
            return }
        TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
        if op == 81 || op == 82 { TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.putB(op == 81 ? 0x89 : 0x8A, &out, &pos) } else { TpdeWasm32Ext.putB(op == 78 ? 0x7B : (op == 79 ? 0x79 : 0x7A), &out, &pos) }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
    }
    private static fun emitExtraPrintCstr(lhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let impSlot: u32 = fnInfo.count >= 9 ? fnInfo[8] : (fnInfo[7] > 0 ? (fnInfo[7] -% 1) : 0)
        let lenLoc: u64 = fnInfo[3] +% 1
        TpdeWasm32Ext.putOpSleb(0x41, 0, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x21, lenLoc, &out, &pos)
        TpdeWasm32Ext.putAll(0x02, 0x40, 0x03, 0x40, &out, &pos)
        TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        TpdeWasm32Ext.putB(0xA7, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x20, lenLoc, &out, &pos)
        TpdeWasm32Ext.putAll(0x6A, 0x2D, 0, 0, &out, &pos)
        TpdeWasm32Ext.putAll(0x45, 0x0D, 1, 0x20, &out, &pos)
        TpdeWasm32Ext.putUleb(lenLoc, &out, &pos)
        TpdeWasm32Ext.putAll(0x41, 1, 0x6A, 0x21, &out, &pos)
        TpdeWasm32Ext.putUleb(lenLoc, &out, &pos)
        TpdeWasm32Ext.putAll(0x0C, 0, 0x0B, 0x0B, &out, &pos)
        TpdeWasm32Ext.pushOperand(lhs, paramCount: fnInfo[0], f64ParamMask: fnInfo[6], &out, &pos)
        TpdeWasm32Ext.putB(0xA7, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x20, lenLoc, &out, &pos)
        TpdeWasm32Ext.putOpUleb(0x10, impSlot, &out, &pos)
        if aux != 0 { TpdeWasm32Ext.putAll(0x41, 0, 0x41, 0, &out, &pos)
            TpdeWasm32Ext.putOpUleb(0x10, impSlot, &out, &pos) }
    }
    /// Emits extended unary/binary/ternary intrinsics (`73..83`: `Math.*`, `Bits.*`, `call_indirect` `85`, `print_cstr` `86`).
    pub static fun emitExtraOp(op: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, _ fnInfo: Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 && pos.count >= 2 } {
        let pCnt: u32 = fnInfo[0]
        let f64M: u32 = fnInfo[6]
        if op >= 73 && op <= 77 { TpdeWasm32Agg.emitMathExtraOp(op: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, pCnt: pCnt, f64M: f64M, &out, &pos)
            return true }
        if op >= 78 && op <= 83 { TpdeWasm32Agg.emitBitsExtraOp(op: op, dst: dst, lhs: lhs, rhs: rhs, pCnt: pCnt, f64M: f64M, &out, &pos)
            return true }
        if op == 85 {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.pushOperand(rhs, paramCount: pCnt, f64ParamMask: f64M, &out, &pos)
            TpdeWasm32Ext.put2(0xA7, 0x11, &out, &pos)
            TpdeWasm32Ext.putUleb(aux, &out, &pos)
            TpdeWasm32Ext.putB(0, &out, &pos)
            TpdeWasm32Ext.setVreg(dst: dst, paramCount: pCnt, &out, &pos)
            return true
        }
        if op == 86 { TpdeWasm32Agg.emitExtraPrintCstr(lhs: lhs, aux: aux, fnInfo, &out, &pos)
            return true }
        false
    }
    private static fun mathUnaryOp(_ src: Span<u8>, _ toks: Span<u64>, nt: u32) -> u64 spec { effects no_alloc, no_recursion } {
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"floor64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"floor") { return 73 }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"ceil64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"ceil") { return 74 }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"trunc64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"trunc") { return 75 }
        (TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"round64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"round")) ? 76 : 0
    }
    private static fun bitsUnaryOp(_ src: Span<u8>, _ toks: Span<u64>, nt: u32) -> u64 spec { effects no_alloc, no_recursion } {
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"popcount64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"popcount32") { return 78 }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"leadingZeros64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"leadingZeros32") { return 79 }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"trailingZeros64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"trailingZeros32") { return 80 }
        TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"byteSwap64") ? 83 : 0
    }
    private static fun tryRewriteMath(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && outPair.count >= 2 } {
        if !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"Math") { return 0 }
        let cpW = cInfo[0] as usize
        let off = cInfo[1] as usize
        let nt: u32 = cInfo[3]
        let a0: u32 = cInfo[4] >= 1 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) : 0
        if cInfo[4] == 1 {
            let op: u64 = TpdeWasm32Agg.mathUnaryOp(src, toks, nt: nt)
            if op != 0 { outPair[0] = op | (19 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32)
                outPair[1] = 0
                return 1 }
        }
        if cInfo[4] == 3 && (TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"fma64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"fma")) {
            outPair[0] = 77 | (19 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32) | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5) as u64) << 48)
            outPair[1] = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 7) as u64
            return 1
        }
        0
    }
    private static fun tryRewriteBits(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && outPair.count >= 2 } {
        if !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"Bits") { return 0 }
        let cpW = cInfo[0] as usize
        let off = cInfo[1] as usize
        let nt: u32 = cInfo[3]
        let a0: u32 = cInfo[4] >= 1 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) : 0
        if cInfo[4] == 1 {
            let op: u64 = TpdeWasm32Agg.bitsUnaryOp(src, toks, nt: nt)
            if op != 0 { outPair[0] = op | (5 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32)
                outPair[1] = 0
                return 1 }
        }
        if cInfo[4] == 2 {
            let op: u64 = TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"rotateLeft64") ? 81 : (TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"rotateRight64") ? 82 : 0)
            if op != 0 { outPair[0] = op | (5 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32) | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5) as u64) << 48)
                outPair[1] = 0
                return 1 }
        }
        0
    }
    private static fun tryRewriteMathOrBits(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && outPair.count >= 2 } {
        let m: i32 = TpdeWasm32Agg.tryRewriteMath(src, toks, bin, cInfo, w0: w0, &outPair)
        m != 0 ? m : TpdeWasm32Agg.tryRewriteBits(src, toks, bin, cInfo, w0: w0, &outPair)
    }
    private static fun tryRewriteInterpArg3(_ bin: Span<u64>, cpW: usize, off: usize, nt: u32, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires impMask.count >= 1 && outPair.count >= 2 } {
        if nt != 0xFFFF_FF49 && nt != 0xFFFF_FF4F { return 0 }
        let isF: bool = nt == 0xFFFF_FF4F
        impMask[0] = impMask[0] | (isF ? 8 : 4)
        outPair[0] = 34 | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5) as u64) << 32) | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 7) as u64) << 48)
        outPair[1] = isF ? 0x4210_0000_0002_0008 : 0x4300_0000_0002_0004
        1
    }
    private static fun tryRewriteInterpCall(_ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        if cInfo[2] != 0xFFFF_FFDF { return 0 }
        let cpW = cInfo[0] as usize
        let off = cInfo[1] as usize
        let nt: u32 = cInfo[3]
        let argc = cInfo[4] as usize
        if nt == 0xFFFF_FF99 && argc == 1 { outPair[0] = 5 | (6 << 8) | (w0 & 0xFFFF_0000) | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) as u64) << 32) | ((0xC000 as u64) << 48)
            outPair[1] = 0
            return 1 }
        if nt == 0xFFFF_FF48 { outPair[0] = 1 | (7 << 8) | (w0 & 0xFFFF_0000)
            outPair[1] = 0
            return 1 }
        if nt == 0xFFFF_FF60 && argc == 1 { impMask[0] = impMask[0] | 32
            outPair[0] = 34 | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) as u64) << 32)
            outPair[1] = 0x4000_0000_0001_0020
            return 1 }
        if argc == 3 { return TpdeWasm32Agg.tryRewriteInterpArg3(bin, cpW: cpW, off: off, nt: nt, &impMask, &outPair) }
        if argc != 2 { return 0 }
        let vReg: u32 = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5)
        if nt == 0xFFFF_FF4D { impMask[0] = impMask[0] | 2
            outPair[0] = 34 | ((vReg as u64) << 32)
            outPair[1] = 0x4010_0000_0001_0002
            return 1 }
        if nt >= 0xFFFF_FF4B && nt <= 0xFFFF_FF4E { impMask[0] = impMask[0] | 1
            outPair[0] = 34 | ((vReg as u64) << 32)
            outPair[1] = 0x4000_0000_0001_0001
            return 1 }
        0
    }
    private static fun tryRewriteIoCall(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        if cInfo[4] != 1 || !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"IO") { return 0 }
        let isLn: bool = TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[3], b"println")
        if !isLn && !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[3], b"print") { return 0 }
        let a0Ty: u32 = TpdeWasm32Ext.readCp(bin, cpW: cInfo[0] as usize, idx: (cInfo[1] as usize) +% 4)
        if a0Ty == 7 { impMask[0] = impMask[0] | 4
            outPair[0] = 34 | ((0xC000 as u64) << 32) | ((0xC000 as u64) << 48)
            outPair[1] = 0x4300_0000_0002_0004
            return 1 }
        if a0Ty == 6 { impMask[0] = impMask[0] | 4
            outPair[0] = 86 | ((TpdeWasm32Ext.readCp(bin, cpW: cInfo[0] as usize, idx: (cInfo[1] as usize) +% 3) as u64) << 32)
            outPair[1] = isLn ? 1 : 0
            return 1 }
        0
    }
    /// Rewrites `Math.*`, `Bits.*`, `__al_interp_*`, `UnsafeRawBuffer.{alloc,free}`, `u64ToPointer`, `IO.println`, and `0xFFFF_FFDE` indirect calls.
    pub static fun tryRewriteExtendedCall(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        let ic: i32 = TpdeWasm32Agg.tryRewriteInterpCall(bin, cInfo, w0: w0, &impMask, &outPair)
        if ic != 0 { return ic }
        let ab: i32 = TpdeWasm32Wrap.tryRewriteAllocOrBits(src, toks, bin, cInfo, w0: w0, &impMask, &outPair)
        if ab != 0 { return ab }
        let mb: i32 = TpdeWasm32Agg.tryRewriteMathOrBits(src, toks, bin, cInfo, w0: w0, &outPair)
        if mb != 0 { return mb }
        if cInfo[2] == 0xFFFF_FFDE && cInfo[4] == 1 {
            outPair[0] = 85 | (w0 & 0xFFFF_FF00) | ((TpdeWasm32Ext.readCp(bin, cpW: cInfo[0] as usize, idx: (cInfo[1] as usize) +% 3) as u64) << 32) | ((cInfo[3] as u64) << 48)
            outPair[1] = 0
            return 1
        }
        TpdeWasm32Agg.tryRewriteIoCall(src, toks, bin, cInfo, &impMask, &outPair)
    }
    /// Formats qualified function export name (`"Owner__name"` when `ownerTok != 0xFFFF_FFFF`, else `"name"`).
    pub static fun writeQualName(_ src: Span<u8>, _ toks: Span<u64>, ownerTok: u32, nameTok: u32, namePool: inout Span<u8>, at off: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if (nameTok as usize) >= toks.count { return 0 }
        let no: usize = tokenOffset(toks[nameTok as usize])
        let nl: usize = tokenLength(toks[nameTok as usize])
        if nl == 0 || no +% nl > src.count { return 0 }
        var p: usize = off
        if ownerTok != 0xFFFF_FFFF && (ownerTok as usize) < toks.count {
            let oo: usize = tokenOffset(toks[ownerTok as usize])
            let ol: usize = tokenLength(toks[ownerTok as usize])
            if ol == 0 || oo +% ol > src.count || p +% ol +% 2 +% nl > namePool.count { return 0 }
            for k in 0..ol { namePool[p +% k] = src[oo +% k] }
            p +%= ol
            namePool[p] = '_'
            namePool[p +% 1] = '_'
            p +%= 2
        } else if p +% nl > namePool.count { return 0 }
        for k in 0..nl { namePool[p +% k] = src[no +% k] }
        p +% nl -% off
    }
    /// Matches `(ownerTok, nameTok)` against `namePool` (`"Owner__name"` or `"name"`), returning function index or `0xFFFF`.
    pub static fun findQualFnIdx(_ src: Span<u8>, _ toks: Span<u64>, ownerTok: u32, nameTok: u32, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        var tmp = Span<u8>(stack: 96)
        let tl: usize = TpdeWasm32Agg.writeQualName(src, toks, ownerTok: ownerTok, nameTok: nameTok, &tmp, at: 0)
        if tl == 0 { return 0xFFFF }
        for f in 0..fnCount {
            let no = fnMeta[f *% 8 +% 4] as usize
            if (fnMeta[f *% 8 +% 5] as usize) == tl && no +% tl <= namePool.count {
                var eq = true
                for k in 0..tl { if tmp[k] != namePool[no +% k] { eq = false
                    break } }
                if eq { return f as u32 }
            }
        }
        0xFFFF
    }
    /// Emits WebAssembly 1.0 `Table` (`id = 4`, `funcref`, size `fnCount`) section when `hasIndirect` is true.
    pub static fun emitTableSection(fnCount: usize, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var sec = Span<u8>(stack: 32)
        var sPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putAll(1, 0x70, 0x00, 0, &sec, &sPos)
        sPos[0] -%= 1
        TpdeWasm32Ext.putUleb(fnCount as u64, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 4, sec, &sPos, &out, &pos)
    }
    /// Emits WebAssembly 1.0 `Element` (`id = 9`) populating table slots `0..fnCount` with `impCnt + f` (uncapped).
    pub static fun emitElemSection(impCnt: u32, fnCount: usize, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } { TpdeWasm32Wrap.emitElemSection(impCnt: impCnt, fnCount: fnCount, &out, &pos) }
    private static fun resolveStrDataOp(_ src: Span<u8>, _ toks: Span<u64>, op: u32, w0: u64, dataBuf: inout Span<u8>, dataPos: inout Span<usize>, strInfo: inout Span<u32>, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires dataPos.count >= 1 && outPair.count >= 2 } {
        var strSpan = Span<u32>(stack: 2)
        let dst = ((w0 >> 16) & 0xFFFF) as usize
        if !TpdeWasm32Ext.decodeStrToData(src, toks, tok: ((w0 >> 32) & 0xFFFF) as u32, &dataBuf, &dataPos, &strSpan) { return -1 }
        if dataPos[0] < dataBuf.count { dataBuf[dataPos[0]] = 0
            dataPos[0] +%= 1 }
        if dst < strInfo.count { strInfo[dst] = (strSpan[0] << 14) | (strSpan[1] & 0x3FFF) }
        outPair[0] = (op == 35 ? 1 : 45) | (w0 & 0xFFFF_FF00)
        outPair[1] = op == 35 ? (strSpan[0] as u64) : ((strSpan[0] as u64) | ((strSpan[1] as u64) << 32))
        1
    }
    /// Resolves string literal (`35`/`45`), `ptrtoint`/`inttoptr` (`67`), or `fnRef` (`69`) into `pair[0..2]`.
    pub static fun resolveDataOrFnRef(_ src: Span<u8>, _ toks: Span<u64>, op: u32, w0: u64, aux: u64, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, dataBuf: inout Span<u8>, dataPos: inout Span<usize>, strInfo: inout Span<u32>, outPair: inout Span<u64>) -> i32 spec { effects no_alloc, no_recursion; requires dataPos.count >= 1 && outPair.count >= 2 } {
        if op == 67 && ((aux >> 8) & 0xFF) >= 6 { outPair[0] = 68 | (5 << 8) | (w0 & 0xFFFF_FFFF_FFFF_0000)
            outPair[1] = 0
            return 1 }
        if op == 55 { outPair[0] = w0
            outPair[1] = TpdeWasm32Ext.parseF64Bits(src, toks, tokIdx: aux as u32)
            return 1 }
        if op == 35 || op == 45 { return TpdeWasm32Agg.resolveStrDataOp(src, toks, op: op, w0: w0, &dataBuf, &dataPos, &strInfo, &outPair) }
        if op == 69 {
            let fIdx: u32 = TpdeWasm32Agg.findQualFnIdx(src, toks, ownerTok: ((aux >> 32) & 0xFFFF_FFFF) as u32, nameTok: (aux & 0xFFFF_FFFF) as u32, fnMeta, fnCount: fnCount, namePool)
            if fIdx == 0xFFFF { return -1 }
            outPair[0] = 1 | (w0 & 0xFFFF_FF00)
            outPair[1] = fIdx as u64
            return 1
        }
        0
    }
    /// Returns the first `Type` section index whose signature is `(i64) -> i64`, or `0xFFFF` if none.
    pub static fun findI64ToI64TypeIdx(impCnt: u32, _ fnMeta: Span<u32>, fnCount: usize) -> u32 spec { effects no_alloc, no_recursion } {
        for f in 0..fnCount { if fnMeta[f *% 8 +% 2] == 1 && fnMeta[f *% 8 +% 3] == 1 && fnMeta[f *% 8 +% 6] == 0 { return impCnt +% (f as u32) } }
        0xFFFF
    }
}
