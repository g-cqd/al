/// `i32` Parameter ABI Wrapper & Type-Section Patcher for `TpdeWasm32Enc` (`BSOTA-34` `ATT-03`, `t859`).
///
/// Emits exact WebAssembly `i32` (`0x7F`) parameter signatures for `i32`/`u32`/`bool`/`i16`/`u16`/`i8`/`u8`
/// exported functions while keeping internal `TpdeWasm32Enc` bodies uniform `i64`, so `WitComponentEmit`
/// lifts `(a: i32, b: i32) -> i32` to exact WIT `func(p0: s32, p1: s32) -> s32`.
proven mod compiler.tpde.wasm32_wrap

use compiler.tpde.wasm32_ext

/// Core WebAssembly `i32`-parameter ABI wrapper helpers for `TpdeWasm32Enc`.
pub struct TpdeWasm32Wrap {
    private static fun isUnsupportedParamTy(_ tid: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        tid >= 44 && tid <= 48
    }

    private static fun isSignedI32Ty(_ tid: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        tid == 14 || tid == 28 || tid == 29
    }

    private static fun isUnsignedI32Ty(_ tid: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        tid == 1 || tid == 2 || tid == 3 || tid == 4
    }

    /// Packs `retKind` (bits 0..7) and `f64ParamMask` (bits 8..15) for `TpdeWasm32Enc.registerBinRec`.
    pub static fun packRetAndF64Mask(w0: u64, w3: u64, isTest: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        let pCnt = ((w0 >> 40) & 0xFF) as u32
        let retId = ((w0 >> 32) & 0xFF) as u32
        let retKind: u32 = isTest ? 2 : (retId == 0 ? 0 : (retId == 19 ? 3 : ((retId == 4 || retId == 14) ? 2 : 1)))
        var f64Mask: u32 = 0
        for p in 0..(pCnt < 8 ? pCnt : 8) {
            if (((w3 >> ((p *% 8) as u64)) & 0xFF) as u32) == 19 { f64Mask |= ((1 as u32) << p) }
        }
        retKind | (f64Mask << 8)
    }

    /// Packs `i32` param bitmask in bits `0..7` and signedness bitmask in bits `8..15`.
    /// Returns `0x1_0000` when any parameter is an unsupported aggregate (`Span` or struct) so TPDE falls back to LLVM.
    pub static fun packI32ParamInfo(w0: u64, w3: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let pCnt = ((w0 >> 40) & 0xFF) as u32
        let lim: u32 = pCnt < 8 ? pCnt : 8
        var mask: u32 = 0
        for p in 0..lim {
            let tid = ((w3 >> ((p *% 8) as u64)) & 0xFF) as u32
            if TpdeWasm32Wrap.isUnsupportedParamTy(tid) {
                return 0x1_0000
            }
            if TpdeWasm32Wrap.isSignedI32Ty(tid) {
                mask |= ((1 as u32) << p) | ((1 as u32) << (p +% 8))
            } else if TpdeWasm32Wrap.isUnsignedI32Ty(tid) {
                mask |= ((1 as u32) << p)
            }
        }
        mask
    }

    private static fun skipUleb(_ buf: Span<u8>, p: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires p.count >= 1 } {
        var v: u32 = 0
        var sh: u32 = 0
        for _ in 0..5 {
            if p[0] >= buf.count { return v }
            let b: u8 = buf[p[0]]
            p[0] +%= 1
            v |= (((b & 0x7F) as u32) << sh)
            if (b & 0x80) == 0 { return v }
            sh +%= 7
        }
        v
    }

    private static fun skipTypeEntries(_ out: Span<u8>, count: usize, p: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires p.count >= 1 } {
        for _ in 0..count {
            if p[0] >= out.count || out[p[0]] != 0x60 { return }
            p[0] +%= 1
            let pc = TpdeWasm32Wrap.skipUleb(out, &p) as usize
            p[0] +%= pc
            let rc = TpdeWasm32Wrap.skipUleb(out, &p) as usize
            p[0] +%= rc
        }
    }

    /// Patches Section 1 (`Type`) parameter bytes in-place for appended `i32` wrapper functions (`0x7E -> 0x7F`).
    pub static fun patchWrapperTypeParams(out: inout Span<u8>, impCnt: u32, _ fnMeta: Span<u32>, fnCount: usize)
    spec { effects no_alloc, no_recursion } {
        var p = Span<usize>(stack: 1)
        p[0] = 9
        let _sLen: u32 = TpdeWasm32Wrap.skipUleb(out, &p)
        let _tCnt: u32 = TpdeWasm32Wrap.skipUleb(out, &p)
        TpdeWasm32Wrap.skipTypeEntries(out, count: (impCnt as usize) +% fnCount, &p)
        for f in 0..fnCount {
            let i32Info: u32 = fnMeta[f *% 8 +% 7]
            if (i32Info & 0xFF) == 0 { continue }
            if p[0] >= out.count || out[p[0]] != 0x60 { return }
            p[0] +%= 1
            let pc = TpdeWasm32Wrap.skipUleb(out, &p) as usize
            for k in 0..pc {
                if p[0] < out.count && k < 8 && ((i32Info >> (k as u32)) & 1) != 0 {
                    out[p[0]] = 0x7F
                }
                p[0] +%= 1
            }
            let rc = TpdeWasm32Wrap.skipUleb(out, &p) as usize
            p[0] +%= rc
        }
    }

    /// Emits a thin core WASM wrapper body widening `i32` params (`0xAC` signed / `0xAD` unsigned) and calling `impCnt + f`.
    pub static fun emitI32WrapBody(f: usize, pCnt: u32, i32Info: u32, impCnt: u32, body: inout Span<u8>, bPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires bPos.count >= 2 } {
        TpdeWasm32Ext.putB(0, &body, &bPos)
        for p in 0..pCnt {
            TpdeWasm32Ext.putOpUleb(0x20, p as u64, &body, &bPos)
            if p < 8 && ((i32Info >> p) & 1) != 0 {
                let extOp: u8 = ((i32Info >> (p +% 8)) & 1) != 0 ? 0xAC : 0xAD
                TpdeWasm32Ext.putB(extOp, &body, &bPos)
            }
        }
        TpdeWasm32Ext.putOpUleb(0x10, (impCnt as usize +% f) as u64, &body, &bPos)
        TpdeWasm32Ext.putB(0x0B, &body, &bPos)
    }

    private static fun writeInternalName(f: usize, npAll: inout Span<u8>, at off: usize)
    spec { effects no_alloc, no_recursion } {
        npAll[off] = '_'
        npAll[off +% 1] = '_'
        npAll[off +% 2] = 'a'
        npAll[off +% 3] = 'l'
        npAll[off +% 4] = '_'
        npAll[off +% 5] = '0' +% (((f / 10) % 10) as u8)
        npAll[off +% 6] = '0' +% ((f % 10) as u8)
    }

    /// Appends wrapper metadata entries into `metaAll` and renames wrapped internal functions to `__al_NN`.
    pub static fun buildWrappedMeta(_ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, metaAll: inout Span<u32>, npAll: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var npEnd: usize = 0
        for f in 0..fnCount {
            let end: usize = (fnMeta[f *% 8 +% 4] as usize) +% (fnMeta[f *% 8 +% 5] as usize)
            if end > npEnd { npEnd = end }
            for k in 0..8 { metaAll[f *% 8 +% k] = fnMeta[f *% 8 +% k] }
        }
        if npEnd > namePool.count { npEnd = namePool.count }
        for i in 0..npEnd {
            if i < npAll.count { npAll[i] = namePool[i] }
        }
        var wCnt: usize = 0
        for f in 0..fnCount {
            if (fnMeta[f *% 8 +% 7] & 0xFF) == 0 || fnCount +% wCnt >= 32 || npEnd +% 7 > npAll.count { continue }
            let w: usize = fnCount +% wCnt
            for k in 0..8 { metaAll[w *% 8 +% k] = fnMeta[f *% 8 +% k] }
            metaAll[f *% 8 +% 4] = npEnd as u32
            metaAll[f *% 8 +% 5] = 7
            TpdeWasm32Wrap.writeInternalName(f: f, &npAll, at: npEnd)
            npEnd +%= 7
            wCnt +%= 1
        }
        wCnt
    }

    /// Emits headers (`emitTypedHeaderSections` + optional `Table` + optional `i32` wrapper patching), returning wrapper count.
    pub static fun emitHeadersWithWraps(
        importMask: u32, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, hasTable: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var metaAll = Span<u32>(stack: 256)
        var npAll = Span<u8>(stack: 768)
        let wrapCnt: usize = TpdeWasm32Wrap.buildWrappedMeta(fnMeta, fnCount: fnCount, namePool, &metaAll, &npAll)
        let impCnt: u32 = TpdeWasm32Ext.importCount(importMask)
        if wrapCnt == 0 {
            TpdeWasm32Ext.emitTypedHeaderSections(importMask: importMask, fnMeta, fnCount: fnCount, namePool, hasTable: hasTable, &out, &pos)
        } else {
            TpdeWasm32Ext.emitTypedHeaderSections(importMask: importMask, metaAll, fnCount: fnCount +% wrapCnt, npAll, hasTable: hasTable, &out, &pos)
            TpdeWasm32Wrap.patchWrapperTypeParams(&out, impCnt: impCnt, fnMeta, fnCount: fnCount)
        }
        wrapCnt
    }

    /// Appends thin `i32`-param wrapper bodies for all wrapped functions into `codeSec`.
    pub static fun appendWrapBodies(_ fnMeta: Span<u32>, fnCount: usize, impCnt: u32, codeSec: inout Span<u8>, cPos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires cPos.count >= 2 } {
        var fnBody = Span<u8>(stack: 256)
        var bPos = Span<usize>(stack: 2)
        for f in 0..fnCount {
            if (fnMeta[f *% 8 +% 7] & 0xFF) == 0 { continue }
            bPos[0] = 0
            bPos[1] = 0
            TpdeWasm32Wrap.emitI32WrapBody(f: f, pCnt: fnMeta[f *% 8 +% 2], i32Info: fnMeta[f *% 8 +% 7], impCnt: impCnt, &fnBody, &bPos)
            TpdeWasm32Ext.putUleb(bPos[0] as u64, &codeSec, &cPos)
            TpdeWasm32Ext.putBytes(fnBody, lo: 0, len: bPos[0], &codeSec, &cPos)
        }
    }
}
