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
            if (fnMeta[f *% 8 +% 7] & 0xFF) == 0 || fnCount +% wCnt >= 256 || npEnd +% 7 > npAll.count { continue }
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

    /// Computes the number of WebAssembly function imports active in `mask` (bits `0..5`).
    pub static fun importCount(_ mask: u32) -> u32 spec { effects no_alloc, no_recursion } { (mask & 1) +% ((mask >> 1) & 1) +% ((mask >> 2) & 1) +% ((mask >> 3) & 1) +% ((mask >> 4) & 1) +% ((mask >> 5) & 1) }

    /// Returns the 0-based import index for `bit` (`1, 2, 4, 8, 16, 32`) inside `mask`.
    pub static fun importSlot(mask: u32, bit: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var slot: u32 = 0
        var b: u32 = 1
        for _ in 0..6 {
            if b == bit { return slot }
            if (mask & b) != 0 { slot +%= 1 }
            b = b << 1
        }
        slot
    }

    /// Emits Type section entries for all active `env.al_*` imports (`al_print_{i64,f64,str,f64_fixed}`, `al_{alloc,free}`).
    pub static fun emitImportTypeEntries(importMask: u32, sec: inout Span<u8>, sPos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires sPos.count >= 2 } {
        if (importMask & 1) != 0 { TpdeWasm32Ext.putAll(0x60, 1, 0x7E, 0, &sec, &sPos) }
        if (importMask & 2) != 0 { TpdeWasm32Ext.putAll(0x60, 1, 0x7C, 0, &sec, &sPos) }
        if (importMask & 4) != 0 { TpdeWasm32Ext.putAll(0x60, 2, 0x7F, 0x7F, &sec, &sPos)
            TpdeWasm32Ext.putB(0, &sec, &sPos) }
        if (importMask & 8) != 0 { TpdeWasm32Ext.putAll(0x60, 2, 0x7C, 0x7F, &sec, &sPos)
            TpdeWasm32Ext.putB(0, &sec, &sPos) }
        if (importMask & 16) != 0 { TpdeWasm32Ext.putAll(0x60, 1, 0x7E, 1, &sec, &sPos)
            TpdeWasm32Ext.putB(0x7E, &sec, &sPos) }
        if (importMask & 32) != 0 { TpdeWasm32Ext.putAll(0x60, 1, 0x7E, 0, &sec, &sPos) }
    }

    private static fun emitOneImport(_ name: Span<u8>, tyIdx: u64, sec: inout Span<u8>, sPos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires sPos.count >= 2 } {
        TpdeWasm32Ext.putUleb(3, &sec, &sPos)
        TpdeWasm32Ext.putBytes(b"env", lo: 0, len: 3, &sec, &sPos)
        TpdeWasm32Ext.putUleb(name.count as u64, &sec, &sPos)
        TpdeWasm32Ext.putBytes(name, lo: 0, len: name.count, &sec, &sPos)
        TpdeWasm32Ext.putOpUleb(0x00, tyIdx, &sec, &sPos)
    }

    /// Emits Import Section (`id = 2`) for active `env.al_*` imports (zero imports emitted when `importMask == 0`).
    pub static fun emitImportSec(importMask: u32, sec: inout Span<u8>, sPos: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires sPos.count >= 2 && pos.count >= 2 } {
        if importMask == 0 { return }
        TpdeWasm32Ext.putUleb(TpdeWasm32Wrap.importCount(importMask) as u64, &sec, &sPos)
        var tIdx: u64 = 0
        if (importMask & 1) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_print_i64", tyIdx: tIdx, &sec, &sPos)
            tIdx +%= 1 }
        if (importMask & 2) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_print_f64", tyIdx: tIdx, &sec, &sPos)
            tIdx +%= 1 }
        if (importMask & 4) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_print_str", tyIdx: tIdx, &sec, &sPos)
            tIdx +%= 1 }
        if (importMask & 8) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_print_f64_fixed", tyIdx: tIdx, &sec, &sPos)
            tIdx +%= 1 }
        if (importMask & 16) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_alloc", tyIdx: tIdx, &sec, &sPos)
            tIdx +%= 1 }
        if (importMask & 32) != 0 { TpdeWasm32Wrap.emitOneImport(b"al_free", tyIdx: tIdx, &sec, &sPos) }
        TpdeWasm32Ext.emitSection(id: 2, sec, &sPos, &out, &pos)
    }

    /// Scans `irPool` for indirect calls (`op == 85`) and maximum object word count across `objectSet`/`objectGet` (uncapped!).
    pub static fun scanModuleFlags(_ irPool: Span<u64>, _ fnMeta: Span<u32>, fnCount: usize, outFlags: inout Span<u32>) spec { effects no_alloc, no_recursion; requires outFlags.count >= 2 } {
        outFlags[0] = 0
        outFlags[1] = 8
        for f in 0..fnCount {
            let off = fnMeta[f *% 8] as usize
            let cnt = fnMeta[f *% 8 +% 1] as usize
            for i in 0..cnt {
                if off +% i *% 2 +% 1 >= irPool.count { break }
                let w0: u64 = irPool[off +% i *% 2]
                let op = (w0 & 0xFF) as u32
                if op == 85 { outFlags[0] = 1 }
                else if op == 42 {
                    let w: u64 = irPool[off +% i *% 2 +% 1] +% 1
                    if w > (outFlags[1] as u64) { outFlags[1] = w as u32 }
                } else if op == 43 {
                    let w2: u32 = (((w0 >> 48) & 0xFFFF) as u32) +% 1
                    if w2 > outFlags[1] { outFlags[1] = w2 }
                }
            }
        }
    }

    /// Emits `Element` (`id = 9`) section populating table slots `0..fnCount` with `impCnt + f` (uncapped, exact LEB128 sizing).
    pub static fun emitElemSection(impCnt: u32, fnCount: usize, out: inout Span<u8>, pos: inout Span<usize>) spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var hdr = Span<u8>(stack: 16)
        var hPos = Span<usize>(stack: 2)
        TpdeWasm32Ext.putAll(1, 0, 0x41, 0, &hdr, &hPos)
        TpdeWasm32Ext.putB(0x0B, &hdr, &hPos)
        TpdeWasm32Ext.putUleb(fnCount as u64, &hdr, &hPos)
        var bodyBytes: usize = hPos[0]
        var scratch = Span<u8>(stack: 10)
        var sPos = Span<usize>(stack: 2)
        for f in 0..fnCount {
            sPos[0] = 0
            sPos[1] = 0
            TpdeWasm32Ext.putUleb((impCnt as usize +% f) as u64, &scratch, &sPos)
            bodyBytes +%= sPos[0]
        }
        TpdeWasm32Ext.putOpUleb(9, bodyBytes as u64, &out, &pos)
        TpdeWasm32Ext.putBytes(hdr, lo: 0, len: hPos[0], &out, &pos)
        for f in 0..fnCount { TpdeWasm32Ext.putUleb((impCnt as usize +% f) as u64, &out, &pos) }
    }

    private static fun tryRewriteMathBits(_ src: Span<u8>, _ toks: Span<u64>, a0: u32, nt: u32, w0: u64, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires outPair.count >= 2 } {
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"f64ToBits") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"bitsToF64") {
            outPair[0] = 68 | (5 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32)
            outPair[1] = 0
            return 1
        }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"f32ToBits") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"bitsToF32") {
            outPair[0] = 68 | (4 << 8) | (w0 & 0xFFFF_0000) | ((a0 as u64) << 32)
            outPair[1] = 0
            return 1
        }
        0
    }

    /// Rewrites `UnsafeRawBuffer.{alloc,free}` / `HeapBuf.{allocate,deallocate}` and `Math.{f64ToBits,bitsToF64,f32ToBits,bitsToF32}`.
    pub static fun tryRewriteAllocOrBits(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, _ cInfo: Span<u32>, w0: u64, impMask: inout Span<u32>, outPair: inout Span<u64>) -> i32
    spec { effects no_alloc, no_recursion; requires cInfo.count >= 5 && impMask.count >= 1 && outPair.count >= 2 } {
        if cInfo[4] != 1 { return 0 }
        let a0: u32 = TpdeWasm32Ext.readCp(bin, cpW: cInfo[0] as usize, idx: (cInfo[1] as usize) +% 3)
        let nt: u32 = cInfo[3]
        if TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"Math") { return TpdeWasm32Wrap.tryRewriteMathBits(src, toks, a0: a0, nt: nt, w0: w0, &outPair) }
        if !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"UnsafeRawBuffer") && !TpdeWasm32Ext.tokEq(src, toks, tok: cInfo[2], b"HeapBuf") { return 0 }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"alloc") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"allocate") {
            impMask[0] = impMask[0] | 16
            outPair[0] = 34 | (w0 & 0xFFFF_FF00) | ((a0 as u64) << 32)
            outPair[1] = 0x5000_0000_0001_0010
            return 1
        }
        if TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"free") || TpdeWasm32Ext.tokEq(src, toks, tok: nt, b"deallocate") {
            impMask[0] = impMask[0] | 32
            outPair[0] = 34 | ((a0 as u64) << 32)
            outPair[1] = 0x4000_0000_0001_0020
            return 1
        }
        0
    }

    /// Emits headers (`emitTypedHeaderSections` + optional `Table` + optional `i32` wrapper patching), returning wrapper count.
    pub static fun emitHeadersWithWraps(
        importMask: u32, _ fnMeta: Span<u32>, fnCount: usize, _ namePool: Span<u8>, hasTable: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos.count >= 2 } {
        var metaAll = Span<u32>(stack: 2048)
        var npAll = Span<u8>(stack: 4096)
        let wrapCnt: usize = TpdeWasm32Wrap.buildWrappedMeta(fnMeta, fnCount: fnCount, namePool, &metaAll, &npAll)
        let impCnt: u32 = TpdeWasm32Wrap.importCount(importMask)
        var sec = Span<u8>(stack: 8192)
        var sPos = Span<usize>(stack: 2)
        let totFn: usize = fnCount +% wrapCnt
        let metaRef: Span<u32> = wrapCnt == 0 ? fnMeta : metaAll
        let npRef: Span<u8> = wrapCnt == 0 ? namePool : npAll
        TpdeWasm32Ext.putUleb((impCnt as usize +% totFn) as u64, &sec, &sPos)
        TpdeWasm32Wrap.emitImportTypeEntries(importMask: importMask, &sec, &sPos)
        TpdeWasm32Ext.emitFnTypeEntries(metaRef, fnCount: totFn, &sec, &sPos)
        TpdeWasm32Ext.emitSection(id: 1, sec, &sPos, &out, &pos)
        TpdeWasm32Wrap.emitImportSec(importMask: importMask, &sec, &sPos, &out, &pos)
        TpdeWasm32Ext.emitPostImportHeaders(impCnt: impCnt, metaRef, fnCount: totFn, npRef, hasTable: hasTable, &sec, &sPos, &out, &pos)
        if wrapCnt > 0 { TpdeWasm32Wrap.patchWrapperTypeParams(&out, impCnt: impCnt, fnMeta, fnCount: fnCount) }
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
