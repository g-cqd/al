/// Pure-`al` Zero-Text LLVM C-API Function-Declaration Table & Module Registration (SH24).
///
/// Extracted from `PureCapiDecl` (`compiler.driver.al_pure_capi_decl`) so declaration-pass hashing,
/// trap-analysis, POSIX variadic classification, and `LLVMAddFunction` registration stay isolated
/// from instruction lowering.
mod compiler.driver.al_pure_capi_fnmap

use compiler.driver.al_pure_capi_names
use compiler.driver.al_pure_capi_rt
use compiler.emit.llvm_pco

/// Function-declaration symbol map and Pass-A LLVM module registration helpers.
pub struct PureCapiFnMap {
    /// Returns `true` when opcode `op` (with operand `aux`) can trap at runtime.
    pub static fun isTrapInst(_ op: u32, aux: u64) -> bool {
        op == 8 || op == 9 || op == 34 || op == 46 || op == 47 || op == 48 || (op == 24 && aux != 0)
    }

    private static fun isBackEdge(_ op: u32, w0: u64, aux: u64, maxLbl: u32) -> bool {
        (op == 28 && (((w0 >> 32) & 0xFFFF) as u32) <= maxLbl)
            || (op == 29 && ((((w0 >> 48) & 0xFFFF) as u32) <= maxLbl || (aux as u32) <= maxLbl))
    }

    /// Scans a binary-IR function body for trapping instructions or backward control-flow edges.
    pub static fun bodyHasTrapOp(_ bin: Span<u64>, instOff: usize, instCnt: usize) -> bool {
        var maxLbl: u32 = 0
        var seenLbl = false
        for k in 0..instCnt {
            let idx: usize = instOff +% (k *% 2)
            if idx +% 1 >= bin.count {
                break
            }
            let w0: u64 = bin[idx]
            let op = (w0 & 0xFF) as u32
            let aux: u64 = bin[idx +% 1]
            if PureCapiFnMap.isTrapInst(op, aux: aux) {
                return true
            }
            if op == 30 {
                let lid = ((w0 >> 16) & 0xFFFF) as u32
                if !seenLbl || lid > maxLbl {
                    maxLbl = lid
                }
                seenLbl = true
            }
            else if seenLbl && PureCapiFnMap.isBackEdge(op, w0: w0, aux: aux, maxLbl: maxLbl) {
                return true
            }
        }
        false
    }

    /// Computes a 48-bit FNV-1a qualified hash (mapping the first `__` to `.`) with bit 48 set.
    pub static fun fnQualHash48(_ fname: Span<u8>) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        var i: usize = 0
        var seenSep = false
        for i < fname.count limit 192 {
            let b: u8 = fname[i]
            if b == 0 {
                break
            }
            if !seenSep && b == 95 && i +% 1 < fname.count && fname[i +% 1] == 95 {
                h = (h ^ 0x2E) *% 1_099_511_628_211
                seenSep = true
                i +%= 2
            }
            else {
                h = (h ^ (b as u64)) *% 1_099_511_628_211
                i +%= 1
            }
        }
        (h & 0xFFFF_FFFF_FFFF) | 0x0001_0000_0000_0000
    }

    /// Inserts `(key, fnVal)` into the 4096-slot open-addressed function pointer map.
    pub static fun fnMapPutKey(fnMap: inout Span<u64>, key: u64, fnVal: u64) {
        var probe: usize = (key as usize) & 4095
        for _ in 0..4096 {
            let slot: usize = probe *% 2
            let cur: u64 = fnMap[slot]
            if cur == 0 || cur == key {
                fnMap[slot] = key
                fnMap[slot +% 1] = fnVal
                return
            }
            probe = (probe +% 1) & 4095
        }
    }

    /// Inserts `(fname, fnVal)` into the module's function map stored at `ct[31]`.
    pub static fun fnMapPut(_ ct: Span<u64>, _ fname: Span<u8>, fnVal: u64) {
        if ct[31] == 0 || fnVal == 0 {
            return
        }
        var fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(ct[31]), 8192) }
        PureCapiFnMap.fnMapPutKey(&fnMap, key: PureCapiFnMap.fnQualHash48(fname), fnVal: fnVal)
    }

    /// Looks up a previously declared `LLVMValueRef` by packed `(ownerHashLo16, nameHash32)`.
    pub static fun fnMapGet(_ ct: Span<u64>, ot: u32, nt: u32) -> u64 {
        if ct[31] == 0 {
            return 0
        }
        let fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(ct[31]), 8192) }
        let key: u64 = (((ot & 0xFFFF) as u64) | ((nt as u64) << 16)) | 0x0001_0000_0000_0000
        var probe: usize = (key as usize) & 4095
        for _ in 0..4096 {
            let slot: usize = probe *% 2
            let cur: u64 = fnMap[slot]
            if cur == 0 {
                return 0
            }
            if cur == key {
                return fnMap[slot +% 1]
            }
            probe = (probe +% 1) & 4095
        }
        0
    }

    private static fun isPosixVarArg2(_ f: Span<u8>) -> bool {
        // Apple ARM64 ABI requires variadic declarations for POSIX `open`, `fcntl`, `ioctl`.
        let w: u64 = (f[0] as u64) | ((f[1] as u64) << 8) | ((f[2] as u64) << 16)
        | ((f[3] as u64) << 24) | ((f[4] as u64) << 32) | ((f[5] as u64) << 40)
        (w & 0xFF_FFFF_FFFF) == 0x6E65706F || w == 0x6C746E6366 || w == 0x6C74636F69
    }

    private static fun buildDeclFnType(
        _ api: Span<u64>, _ ct: Span<u64>, retId: u32, _ ptys: Span<u64>, pLim: usize, isExt: bool, _ fname: Span<u8>
    ) -> u64 {
        let isVa: bool = isExt && pLim >= 2 && PureCapiFnMap.isPosixVarArg2(fname)
        PureCapiNames.c4(
            api[13], PureCapiNames.tyOf(ct, retId),
            pLim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(ptys.ptr) } : 0,
            (isVa ? 2 : pLim) as u64, isVa ? 1 : 0
        )
    }

    private static fun inlineAttrBits(isShard: bool, flags: u32, ownerTok: u32, instCnt: usize) -> u32 {
        if (flags & 1) == 0 || instCnt == 0 {
            return 0
        }
        if !isShard && (ownerTok >> 16) == 0 && instCnt <= 20 {
            return 64
        }
        instCnt <= 160 ? 32 : 0
    }

    private static fun registerDeclFn(
        _ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, _ fname: Span<u8>, fty: u64,
        _ meta: Span<u64>, isShard: bool
    ) -> u64 {
        let existing: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) })
        if existing != 0 {
            return existing
        }
        let fnVal: u64 = PureCapiNames.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) }, fty)
        let flags = meta[2] as u32
        let ownerTok = meta[3] as u32
        if !isShard && ((flags & 128) != 0 || ((flags & 1) != 0 && (ownerTok >> 16) == 0)) {
            let _sl: u64 = PureCapiNames.c2(api[6], fnVal, 8)
        }
        if (flags & 4) == 0 {
            let instCnt = meta[1] as usize
            let instOff = (meta[0] as usize) +% 5
            let trapBit: u32 = PureCapiFnMap.bodyHasTrapOp(bin, instOff: instOff, instCnt: instCnt) ? 8 : 0
            let ihBit: u32 = PureCapiFnMap.inlineAttrBits(isShard: isShard, flags: flags, ownerTok: ownerTok, instCnt: instCnt)
            let memCls: u32 = (flags & 8) == 0 ? LlvmPco.analyzeBinMemClass(bin, instOff: instOff, instCnt: instCnt) : 0
            PureCapiRt.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags | trapBit | ihBit | ((memCls & 3) << 10), retId: meta[4] as u32, pLim: meta[5] as usize, w3: meta[6], w4: meta[7])
        }
        fnVal
    }

    /// Pass A: declares functions from one file's binary IR slice in `ct[18]` (`LLVMModuleRef`).
    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        var pos: usize = 0
        var fname = Span<u8>(stack: 192)
        var ptys = Span<u64>(stack: 16)
        var meta = Span<u64>(stack: 8)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 {
                break
            }
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            let w3: u64 = bin[pos +% 3]
            let w4: u64 = bin[pos +% 4]
            let flags = ((w0 >> 16) & 0xFFFF) as u32
            let retId = ((w0 >> 32) & 0xFF) as u32
            let pCnt = ((w0 >> 40) & 0xFF) as usize
            let instCnt = (w2 & 0xFFFF_FFFF) as usize
            PureCapiNames.buildFnName(src, toks, flags: flags, testId: ((w0 >> 48) & 0xFFFF) as u32, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, renameMain: renameMain, &fname)
            let pLim: usize = pCnt < 16 ? pCnt : 16
            for i in 0..pLim {
                let ptid: u32 = i < 8 ? (((w3 >> ((i *% 8) as u64)) & 0xFF) as u32) : (((w4 >> (((i -% 8) *% 8) as u64)) & 0xFF) as u32)
                ptys[i] = PureCapiNames.tyOf(ct, ptid)
            }
            let fty: u64 = PureCapiFnMap.buildDeclFnType(api, ct, retId: retId, ptys, pLim: pLim, isExt: (flags & 4) != 0, fname)
            meta[0] = pos as u64
            meta[1] = instCnt as u64
            meta[2] = flags as u64
            meta[3] = w1 & 0xFFFF_FFFF
            meta[4] = retId as u64
            meta[5] = pLim as u64
            meta[6] = w3
            meta[7] = w4
            PureCapiFnMap.fnMapPut(ct, fname, fnVal: PureCapiFnMap.registerDeclFn(api, ct, bin, fname, fty: fty, meta, isShard: isShard))
            pos = pos +% 5 +% instCnt *% 2 +% ((((w2 >> 32) as usize) +% 1) / 2)
        }
    }
}

test "PureCapiFnMap trap detection and qualified symbol hashing behave consistently" {
    expect(PureCapiFnMap.isTrapInst(8, aux: 0))
    expect(PureCapiFnMap.isTrapInst(24, aux: 1))
    expect(!PureCapiFnMap.isTrapInst(24, aux: 0))
    expect(!PureCapiFnMap.isTrapInst(5, aux: 0))
    var n1 = Span<u8>(stack: 12)
    n1[0] = 65
    n1[1] = 95
    n1[2] = 95
    n1[3] = 102
    n1[4] = 0
    let h1: u64 = PureCapiFnMap.fnQualHash48(n1)
    expect((h1 & 0x0001_0000_0000_0000) != 0)
}
