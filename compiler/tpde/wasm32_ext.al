/// Pure-`al` Zero-LLVM WebAssembly 1.0 Extensions (`compiler/tpde/wasm32_ext.al`, `t846`).
proven mod compiler.tpde.wasm32_ext

use compiler.parser.cursor

/// Pure-`al` WebAssembly 1.0 floating-point, import/data-section, and call-rewriter helpers.
pub struct TpdeWasm32Ext {
    pub static fun putB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] +%= 1 } else { pos[1] = 1 }
    }
    pub static fun put2(_ a: u8, _ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putB(a, &out, &pos)
        TpdeWasm32Ext.putB(b, &out, &pos)
    }
    pub static fun putAll(_ a: u8, _ b: u8, _ c: u8, _ d: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.put2(a, b, &out, &pos)
        TpdeWasm32Ext.put2(c, d, &out, &pos)
    }
    pub static fun putBytes(_ src: Span<u8>, lo: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if lo +% len > src.count || pos[0] +% len > out.count { pos[1] = 1
            return }
        for i in 0..len { out[pos[0]] = src[lo +% i]
            pos[0] +%= 1 }
    }
    pub static fun putUleb(_ valIn: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var v: u64 = valIn
        for _ in 0..10 {
            let b = (v & 0x7F) as u8
            v = v >> 7
            TpdeWasm32Ext.putB(v != 0 ? (b | 0x80) : b, &out, &pos)
            if v == 0 { return }
        }
        pos[1] = 1
    }
    pub static fun putSleb(_ valIn: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var v: i64 = valIn
        for _ in 0..10 {
            let byte = (v & 0x7F) as u8
            v = v >> 7
            let done: bool = (v == 0 && (byte & 0x40) == 0) || (v == -1 && (byte & 0x40) != 0)
            TpdeWasm32Ext.putB(done ? byte : (byte | 0x80), &out, &pos)
            if done { return }
        }
        pos[1] = 1
    }
    pub static fun putOpUleb(_ op: u8, _ val: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putB(op, &out, &pos)
        TpdeWasm32Ext.putUleb(val, &out, &pos)
    }
    pub static fun putOpSleb(_ op: u8, _ val: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putB(op, &out, &pos)
        TpdeWasm32Ext.putSleb(val, &out, &pos)
    }
    pub static fun putF64Bits(_ bits: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putB(0x44, &out, &pos)
        for k in 0..8 { TpdeWasm32Ext.putB(((bits >> ((k *% 8) as u64)) & 0xFF) as u8, &out, &pos) }
    }
    pub static fun emitSection(id: u8, _ payload: Span<u8>, pPos: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pPos.count >= 2 && pos.count >= 2 } {
        if pPos[1] != 0 { pos[1] = 1 } else {
            TpdeWasm32Ext.putOpUleb(id, pPos[0] as u64, &out, &pos)
            TpdeWasm32Ext.putBytes(payload, lo: 0, len: pPos[0], &out, &pos)
        }
        pPos[0] = 0
        pPos[1] = 0
    }
    pub static fun pushOperand(vreg: u32, paramCount: u32, f64ParamMask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if (vreg & 0xC000) == 0xC000 { TpdeWasm32Ext.putOpSleb(0x42, (vreg & 0x3FFF) as i64, &out, &pos)
            return }
        if (vreg & 0xC000) == 0x8000 {
            let p: u32 = vreg & 0x3FFF
            TpdeWasm32Ext.putOpUleb(0x20, p as u64, &out, &pos)
            if p < 16 && ((f64ParamMask >> p) & 1) != 0 { TpdeWasm32Ext.putB(0xBD, &out, &pos) }
            return
        }
        TpdeWasm32Ext.putOpUleb(0x20, (paramCount +% vreg) as u64, &out, &pos)
    }
    pub static fun setVreg(dst: u32, paramCount: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.putOpUleb(0x21, (paramCount +% dst) as u64, &out, &pos)
    }
    private static fun parseExp10(_ src: Span<u8>, from: usize, hi: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        var i: usize = from
        var neg = false
        if i < hi && (src[i] == '+' || src[i] == '-') { neg = src[i] == '-'
            i +%= 1 }
        var exp: i64 = 0
        for i < hi limit 128 {
            let b: u8 = src[i]
            if b >= '0' && b <= '9' && exp < 400 { exp = (exp *% 10) +% ((b -% '0') as i64) }
            i +%= 1
        }
        neg ? (0 -% exp) : exp
    }
    private static fun pow10Bit(_ b: i64) -> f64 spec { effects no_alloc, no_recursion } {
        switch b {
            case 0 { 10.0 } case 1 { 100.0 } case 2 { 1.0e4 } case 3 { 1.0e8 } case 4 { 1.0e16 }
            case 5 { 1.0e32 } case 6 { 1.0e64 } case 7 { 1.0e128 } default { 1.0e256 }
        }
    }
    private static fun scalePow10(_ val: f64, exp10: i64) -> f64 spec { effects no_alloc, no_recursion } {
        if exp10 == 0 { return val }
        var p: f64 = 1.0
        let e: i64 = exp10 > 0 ? exp10 : (0 -% exp10)
        for b in 0..9 { if ((e >> (b as i64)) & 1) != 0 { p = p * TpdeWasm32Ext.pow10Bit(b as i64) } }
        exp10 > 0 ? (val * p) : (val / p)
    }
    private static fun parseMantissa(_ src: Span<u8>, off: usize, hi: usize, outExp: inout Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires outExp.count >= 1 } {
        var i: usize = off
        var mant: u64 = 0
        var digits: usize = 0
        var exp10: i64 = 0
        var seenDot = false
        for i < hi limit 512 {
            let b: u8 = src[i]
            if b == 'e' || b == 'E' { exp10 +%= TpdeWasm32Ext.parseExp10(src, from: i +% 1, hi: hi)
                break }
            if b == '.' { seenDot = true }
            else if b >= '0' && b <= '9' {
                if digits < 18 { mant = (mant *% 10) +% ((b -% '0') as u64)
                    if mant != 0 { digits +%= 1 }
                    if seenDot { exp10 -%= 1 } }
                else if !seenDot { exp10 +%= 1 }
            }
            i +%= 1
        }
        outExp[0] = exp10 as u64
        mant
    }
    /// Parses decimal float literal token `tokIdx` into exact IEEE-754 `f64` bit pattern.
    pub static fun parseF64Bits(_ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if (tokIdx as usize) >= toks.count { return 0 }
        let off: usize = tokenOffset(toks[tokIdx as usize])
        let len: usize = tokenLength(toks[tokIdx as usize])
        if len == 0 || off +% len > src.count { return 0 }
        var expBox = Span<u64>(stack: 1)
        let mant: u64 = TpdeWasm32Ext.parseMantissa(src, off: off, hi: off +% len, &expBox)
        Math.f64ToBits(TpdeWasm32Ext.scalePow10(mant as f64, exp10: expBox[0] as i64))
    }
    private static fun pushAsF32(vreg: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(vreg, paramCount: paramCount, f64ParamMask: f64Mask, &out, &pos)
        TpdeWasm32Ext.put2(0xA7, 0xBE, &out, &pos)
    }
    private static fun pushAsF64(vreg: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.pushOperand(vreg, paramCount: paramCount, f64ParamMask: f64Mask, &out, &pos)
        TpdeWasm32Ext.putB(0xBF, &out, &pos)
    }
    private static fun emitFpCast(ty: u32, dst: u32, lhs: u32, aux: u64, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        let srcTy = (aux & 0xFF) as u32
        let sub = ((aux >> 8) & 0xFF) as u32
        if sub == 0 {
            TpdeWasm32Ext.pushAsF32(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.put2(0xBB, 0xBD, &out, &pos)
        } else if sub == 1 {
            TpdeWasm32Ext.pushAsF64(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.putAll(0xB6, 0xBC, 0xAD, 0x01, &out, &pos)
            pos[0] -%= 1
        } else if sub == 2 || sub == 3 {
            if srcTy == 18 { TpdeWasm32Ext.pushAsF32(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
                TpdeWasm32Ext.putB(sub == 2 ? 0xAE : 0xAF, &out, &pos) }
            else { TpdeWasm32Ext.pushAsF64(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
                TpdeWasm32Ext.putB(sub == 2 ? 0xB0 : 0xB1, &out, &pos) }
        } else {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: paramCount, f64ParamMask: f64Mask, &out, &pos)
            if ty == 18 { TpdeWasm32Ext.putAll(sub == 4 ? 0xB4 : 0xB5, 0xBC, 0xAD, 0x01, &out, &pos)
                pos[0] -%= 1 }
            else { TpdeWasm32Ext.put2(sub == 4 ? 0xB9 : 0xBA, 0xBD, &out, &pos) }
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun wasmFcmpByte(op: u32, isF32: bool) -> u8
    spec { effects no_alloc, no_recursion } {
        let base: u8 = isF32 ? 0x5B : 0x61
        switch op {
            case 61 { base }
            case 62 { base +% 1 }
            case 63 { base +% 2 }
            case 64 { base +% 4 }
            case 65 { base +% 3 }
            default { base +% 5 }
        }
    }
    private static fun emitFpArithOrCmp(op: u32, isF32: bool, dst: u32, lhs: u32, rhs: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if isF32 { TpdeWasm32Ext.pushAsF32(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.pushAsF32(rhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos) }
        else { TpdeWasm32Ext.pushAsF64(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.pushAsF64(rhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos) }
        if op >= 61 && op <= 66 {
            TpdeWasm32Ext.put2(TpdeWasm32Ext.wasmFcmpByte(op: op, isF32: isF32), 0xAD, &out, &pos)
        } else {
            let ab: u8 = (isF32 ? 0x92 : 0xA0) +% ((op -% 56) as u8)
            TpdeWasm32Ext.putB(ab, &out, &pos)
            if isF32 { TpdeWasm32Ext.put2(0xBC, 0xAD, &out, &pos) } else { TpdeWasm32Ext.putB(0xBD, &out, &pos) }
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }
    private static fun emitFpUnary(op: u32, isF32: bool, dst: u32, lhs: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if isF32 {
            TpdeWasm32Ext.pushAsF32(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.putB(op == 70 ? 0x8C : (op == 71 ? 0x91 : 0x8B), &out, &pos)
            TpdeWasm32Ext.put2(0xBC, 0xAD, &out, &pos)
        } else {
            TpdeWasm32Ext.pushAsF64(lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.put2(op == 70 ? 0x9A : (op == 71 ? 0x9F : 0x99), 0xBD, &out, &pos)
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }

    private static fun emitFconstOrBitcast(op: u32, ty: u32, dst: u32, lhs: u32, aux: u64, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if op == 55 {
            TpdeWasm32Ext.putF64Bits(aux, &out, &pos)
            if ty == 18 { TpdeWasm32Ext.putAll(0xB6, 0xBC, 0xAD, 0x01, &out, &pos)
                pos[0] -%= 1 }
            else { TpdeWasm32Ext.putB(0xBD, &out, &pos) }
        } else {
            TpdeWasm32Ext.pushOperand(lhs, paramCount: paramCount, f64ParamMask: f64Mask, &out, &pos)
            if ty == 4 || ty == 14 || ty == 18 { TpdeWasm32Ext.putOpSleb(0x42, 0xFFFF_FFFF, &out, &pos)
                TpdeWasm32Ext.putB(0x83, &out, &pos) }
        }
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }

    private static fun putHexBytes(_ hex: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var i: usize = 0
        while i +% 1 < hex.count limit 2048 {
            let hi: u8 = hex[i] >= 'A' ? (hex[i] -% 'A' +% 10) : (hex[i] -% '0')
            let lo: u8 = hex[i +% 1] >= 'A' ? (hex[i +% 1] -% 'A' +% 10) : (hex[i +% 1] -% '0')
            TpdeWasm32Ext.putB((hi << 4) | lo, &out, &pos)
            i +%= 2
        }
    }
    private static fun pushAsF64From(_ isF32: bool, vreg: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if isF32 { TpdeWasm32Ext.pushAsF32(vreg, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            TpdeWasm32Ext.putB(0xBB, &out, &pos) }
        else { TpdeWasm32Ext.pushAsF64(vreg, paramCount: paramCount, f64Mask: f64Mask, &out, &pos) }
    }
    private static fun emitFrem(isF32: bool, dst: u32, lhs: u32, rhs: u32, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        TpdeWasm32Ext.put2(0x41, 0x00, &out, &pos)
        TpdeWasm32Ext.pushAsF64From(isF32, vreg: lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
        TpdeWasm32Ext.putHexBytes(b"3903304100", &out, &pos)
        TpdeWasm32Ext.pushAsF64From(isF32, vreg: rhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
        TpdeWasm32Ext.putHexBytes(b"39033841004100290330428080808080808080807F833703284100410029033042FFFFFFFFFFFFFFFFFF00833703084100410029033842FFFFFFFFFFFFFFFFFF00833703104100410029030842348837031841004100290310423488370320027C410029031050410029031842FF0F517241002903104280808080808080F8FF005672044041002B033041002B0338A241002B033041002B0338A2A30C010B41002903084100290310580440410029030841002903105104404100290328BF0C020B41002B03300C010B41002903185004404100410029030879420B7D370318410041002903084100290318863703084100420141002903187D370318054100410029030842FFFFFFFFFFFFFF0783428080808080808008843703080B41002903205004404100410029031079420B7D37032041004100290310410029032086370310", &out, &pos)
        TpdeWasm32Ext.putHexBytes(b"4100420141002903207D370320054100410029031042FFFFFFFFFFFFFF0783428080808080808008843703100B0240034041002903184100290320570D01410029030841002903105A04404100410029030841002903107D37030841002903085004404100290328BF0C040B0B410041002903084201863703084100410029031842017D3703180C000B0B410029030841002903105A04404100410029030841002903107D37030841002903085004404100290328BF0C020B0B4100410029030879420B7D370320410041002903084100290320863703084100410029031841002903207D3703184100290318420055047C4100290328410029031842348684410029030842FFFFFFFFFFFFFF078384BF0541002903284100290308420141002903187D8884BF0B0B", &out, &pos)
        TpdeWasm32Ext.putHexBytes(isF32 ? b"B6BCAD" : b"BD", &out, &pos)
        TpdeWasm32Ext.setVreg(dst: dst, paramCount: paramCount, &out, &pos)
    }

    /// Lowers IEEE-754 floating-point ops (`55..68`, `70..72`, 100% `LlvmOp` parity!) into WebAssembly 1.0 bytecode.
    pub static fun emitFloatOp(op: u32, ty: u32, dst: u32, lhs: u32, rhs: u32, aux: u64, paramCount: u32, f64Mask: u32, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if op == 55 || op == 68 { TpdeWasm32Ext.emitFconstOrBitcast(op: op, ty: ty, dst: dst, lhs: lhs, aux: aux, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            return true }
        if op == 60 { TpdeWasm32Ext.emitFrem(isF32: ty == 18, dst: dst, lhs: lhs, rhs: rhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            return true }
        if op == 67 { TpdeWasm32Ext.emitFpCast(ty: ty, dst: dst, lhs: lhs, aux: aux, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            return true }
        if op == 70 || op == 71 || op == 72 { TpdeWasm32Ext.emitFpUnary(op: op, isF32: ty == 18, dst: dst, lhs: lhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            return true }
        if (op >= 56 && op <= 59) || (op >= 61 && op <= 66) {
            TpdeWasm32Ext.emitFpArithOrCmp(op: op, isF32: ty == 18, dst: dst, lhs: lhs, rhs: rhs, paramCount: paramCount, f64Mask: f64Mask, &out, &pos)
            return true
        }
        false
    }

    pub static fun importCount(_ mask: u32) -> u32
    spec { effects no_alloc, no_recursion } { (mask & 1) +% ((mask >> 1) & 1) +% ((mask >> 2) & 1) +% ((mask >> 3) & 1) +% ((mask >> 4) & 1) +% ((mask >> 5) & 1) }

    pub static fun importSlot(mask: u32, bit: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var slot: u32 = 0
        var b: u32 = 1
        for _ in 0..6 {
            if b == bit { return slot }
            if (mask & b) != 0 { slot +%= 1 }
            b = b << 1
        }
        slot
    }

    pub static fun emitFnTypeEntries(_ fnMeta: Span<u32>, fnCount: usize, sec: inout Span<u8>, sPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires sPos.count >= 2 } {
        for f in 0..fnCount {
            let pCnt: u32 = fnMeta[f *% 8 +% 2]
            let f64M: u32 = fnMeta[f *% 8 +% 6]
            let rk: u32 = fnMeta[f *% 8 +% 3]
            TpdeWasm32Ext.putOpUleb(0x60, pCnt as u64, &sec, &sPos)
            for p in 0..pCnt { TpdeWasm32Ext.putB((p < 16 && ((f64M >> p) & 1) != 0) ? 0x7C : 0x7E, &sec, &sPos) }
            if rk == 0 { TpdeWasm32Ext.putB(0, &sec, &sPos) }
            else { TpdeWasm32Ext.put2(1, rk == 3 ? 0x7C : (rk == 2 ? 0x7F : 0x7E), &sec, &sPos) }
        }
    }

    /// Emits Function (`3`), optional Table (`4`), Memory (`5`), Global (`6`), and Export (`7`) sections.
    pub static fun emitPostImportHeaders(impCnt: u32, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, hasTable: bool, sec: inout Span<u8>, sPos: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires sPos.count >= 2 && pos.count >= 2 } {
        TpdeWasm32Ext.putUleb(fnCount as u64, &sec, &sPos)
        for f in 0..fnCount { TpdeWasm32Ext.putUleb((impCnt as usize +% f) as u64, &sec, &sPos) }
        TpdeWasm32Ext.emitSection(id: 3, sec, &sPos, &out, &pos)
        if hasTable { TpdeWasm32Ext.putAll(1, 0x70, 0x00, 0, &sec, &sPos)
            sPos[0] -%= 1
            TpdeWasm32Ext.putUleb(fnCount as u64, &sec, &sPos)
            TpdeWasm32Ext.emitSection(id: 4, sec, &sPos, &out, &pos) }
        TpdeWasm32Ext.put2(1, 0, &sec, &sPos)
        TpdeWasm32Ext.putB(2, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 5, sec, &sPos, &out, &pos)
        TpdeWasm32Ext.putAll(1, 0x7F, 1, 0x41, &sec, &sPos)
        TpdeWasm32Ext.putSleb(65_536, &sec, &sPos)
        TpdeWasm32Ext.putB(0x0B, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 6, sec, &sPos, &out, &pos)
        TpdeWasm32Ext.putUleb((fnCount +% 1) as u64, &sec, &sPos)
        TpdeWasm32Ext.putUleb(6, &sec, &sPos)
        TpdeWasm32Ext.putBytes(b"memory", lo: 0, len: 6, &sec, &sPos)
        TpdeWasm32Ext.put2(0x02, 0, &sec, &sPos)
        for f in 0..fnCount {
            let nLen = fnMeta[f *% 8 +% 5] as usize
            TpdeWasm32Ext.putUleb(nLen as u64, &sec, &sPos)
            TpdeWasm32Ext.putBytes(namePool, lo: fnMeta[f *% 8 +% 4] as usize, len: nLen, &sec, &sPos)
            TpdeWasm32Ext.putOpUleb(0x00, (impCnt as usize +% f) as u64, &sec, &sPos)
        }
        TpdeWasm32Ext.emitSection(id: 7, sec, &sPos, &out, &pos)
    }

    /// Emits active Data Section (`id = 11`) at linear-memory offset `65536` when `dataLen > 0`.
    pub static fun emitDataSection(_ dataBuf: Span<u8>, dataLen: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        if dataLen == 0 { return }
        var sec = Span<u8>(stack: 4160)
        var sPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.put2(1, 0, &sec, &sPos)
        TpdeWasm32Ext.putOpSleb(0x41, 65_536, &sec, &sPos)
        TpdeWasm32Ext.putB(0x0B, &sec, &sPos)
        TpdeWasm32Ext.putUleb(dataLen as u64, &sec, &sPos)
        TpdeWasm32Ext.putBytes(dataBuf, lo: 0, len: dataLen, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 11, sec, &sPos, &out, &pos)
    }

    /// Writes `"__al_test_<N>"` into `namePool` at `off`, returning byte length (`0` if out of space).
    pub static fun writeTestExportName(testId: u32, namePool: inout Span<u8>, at off: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let pref: Span<u8> = b"__al_test_"
        if off +% 16 > namePool.count { return 0 }
        for k in 0..10 { namePool[off +% k] = pref[k] }
        var p: usize = off +% 10
        if testId >= 10 { namePool[p] = '0' +% ((testId / 10) as u8)
            p +%= 1 }
        namePool[p] = '0' +% ((testId % 10) as u8)
        p +% 1 -% off
    }

    pub static fun tokEq(_ src: Span<u8>, _ toks: Span<u64>, tok: u32, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if (tok as usize) >= toks.count { return false }
        let o: usize = tokenOffset(toks[tok as usize])
        let l: usize = tokenLength(toks[tok as usize])
        if l != lit.count || o +% l > src.count { return false }
        for k in 0..l { if src[o +% k] != lit[k] { return false } }
        true
    }

    private static fun unescapeByte(_ nx: u8) -> u8
    spec { effects no_alloc, no_recursion } { nx == 'n' ? 10 : (nx == 't' ? 9 : (nx == 'r' ? 13 : nx)) }

    /// Decodes a plain string literal token `"..."` (no `\(...)` interpolation) into `dataBuf`.
    /// Writes `(memAddr, byteLen)` into `outSpan[0..2]` and returns `true` on success.
    pub static fun decodeStrToData(_ src: Span<u8>, _ toks: Span<u64>, tok: u32, dataBuf: inout Span<u8>, dataPos: inout Span<usize>, outSpan: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires dataPos.count >= 1 && outSpan.count >= 2 } {
        if (tok as usize) >= toks.count { return false }
        let o: usize = tokenOffset(toks[tok as usize])
        let l: usize = tokenLength(toks[tok as usize])
        if l < 2 || o +% l > src.count || src[o] != '"' { return false }
        let startOff: usize = dataPos[0]
        var i: usize = o +% 1
        let end: usize = o +% l -% 1
        for i < end limit 4096 {
            var ch: u8 = src[i]
            if ch == '\\' && i +% 1 < end {
                let nx: u8 = src[i +% 1]
                if nx == '(' { return false }
                ch = TpdeWasm32Ext.unescapeByte(nx)
                i +%= 2
            } else { i +%= 1 }
            if dataPos[0] >= dataBuf.count { return false }
            dataBuf[dataPos[0]] = ch
            dataPos[0] +%= 1
        }
        outSpan[0] = (65_536 +% startOff) as u32
        outSpan[1] = (dataPos[0] -% startOff) as u32
        true
    }

    pub static fun fillFnInfo(paramCount: u32, retKind: u32, i64LocCnt: u32, hasAlloca: u32, f64Mask: u32, impCnt: u32, fnInfo: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires fnInfo.count >= 8 } {
        fnInfo[0] = paramCount
        fnInfo[1] = retKind
        fnInfo[2] = i64LocCnt
        fnInfo[3] = paramCount +% i64LocCnt
        fnInfo[4] = hasAlloca
        fnInfo[5] = paramCount +% i64LocCnt +% 1
        fnInfo[6] = f64Mask
        fnInfo[7] = impCnt
    }

    pub static fun readCp(_ bin: Span<u64>, cpW: usize, idx: usize) -> u32
    spec { effects no_alloc, no_recursion } { (cpW +% (idx >> 1)) >= bin.count ? 0xFFFF_FFFF : ((idx & 1) == 0 ? ((bin[cpW +% (idx >> 1)] & 0xFFFF_FFFF) as u32) : ((bin[cpW +% (idx >> 1)] >> 32) as u32)) }

    private static fun isPrintCall(_ src: Span<u8>, _ toks: Span<u64>, ot: u32, nt: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if TpdeWasm32Ext.tokEq(src, toks, tok: ot, b"IO") {
            return TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"println") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"print")
        }
        ot == 0xFFFF_FFFF && (TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"al_print_i64")
            || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"al_print_f64")
            || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"al_print_str"))
    }

    private static fun rewritePrintArg1(a0: u32, a0Ty: u32, isF64: bool, _ strInfo: Span<u32>, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires impMask.count >= 1 && outPair.count >= 2 } {
        if a0Ty == 6 {
            if (a0 as usize) >= strInfo.count || strInfo[a0 as usize] == 0 { return -1 }
            impMask[0] = impMask[0] | 4
            outPair[0] = 34 | ((a0 as u64) << 32) | (((0xC000 | (strInfo[a0 as usize] & 0x3FFF)) as u64) << 48)
            outPair[1] = 0x4300_0000_0002_0004
            return 1
        }
        let bit: u32 = isF64 ? 2 : 1
        impMask[0] = impMask[0] | bit
        outPair[0] = 34 | ((a0 as u64) << 32)
        outPair[1] = (bit as u64) | 0x4000_0000_0001_0000 | (bit == 2 ? 0x0010_0000_0000_0000 : 0)
        1
    }

    private static fun tryRewritePrint(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, _ strInfo: Span<u32>, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        let cpW = cInfo[0] as usize
        let off = cInfo[1] as usize
        let nt: u32 = cInfo[3]
        let argc = cInfo[4] as usize
        if !TpdeWasm32Ext.isPrintCall(src, toks, ot: cInfo[2], nt: nt) { return 0 }
        let a0: u32 = argc >= 1 ? TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 3) : 0
        if argc == 2 && TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"al_print_str") {
            impMask[0] = impMask[0] | 4
            outPair[0] = 34 | ((a0 as u64) << 32) | ((TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 5) as u64) << 48)
            outPair[1] = 0x4300_0000_0002_0004
            return 1
        }
        if argc != 1 { return -1 }
        let a0Ty: u32 = TpdeWasm32Ext.readCp(bin, cpW: cpW, idx: off +% 4)
        TpdeWasm32Ext.rewritePrintArg1(a0: a0, a0Ty: a0Ty, isF64: a0Ty == 19 || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"al_print_f64"), strInfo, &impMask, &outPair)
    }

    /// Rewrites trap, `__al_expect_fail`, `Math.sqrt64`/`abs64`, and `IO.println`/`al_print_*` calls.
    /// `cInfo` = `[cpW, off, ot, nt, argc]`. Returns `1` if handled, `0` if normal call, `-1` if unsupported.
    pub static fun tryRewriteSpecialCall(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, _ strInfo: Span<u32>, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        let ot: u32 = cInfo[2]
        let nt: u32 = cInfo[3]
        if ot == 0xFFFF_FFDF && (nt == 0xFFFF_FF95 || nt == 0xFFFF_FF9E) {
            outPair[0] = nt == 0xFFFF_FF95 ? 44 : 0
            outPair[1] = 0
            return 1
        }
        if cInfo[4] == 1 && TpdeWasm32Ext.tokEq(src, toks, tok: ot, b"Math") {
            let isSqrt: bool = TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"sqrt64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"sqrt")
            let isAbs: bool = TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"abs64") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"abs")
            if isSqrt || isAbs {
                let a0: u32 = TpdeWasm32Ext.readCp(bin, cpW: cInfo[0] as usize, idx: (cInfo[1] as usize) +% 3)
                outPair[0] = (isSqrt ? 71 : 72) | (19 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32)
                outPair[1] = 0
                return 1
            }
        }
        TpdeWasm32Ext.tryRewritePrint(src, toks, bin, cInfo, strInfo, &impMask, &outPair)
    }
}
