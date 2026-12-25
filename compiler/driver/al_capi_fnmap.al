/// `al` Zero-Text LLVM C-API Function-Declaration Table & Module Registration.
///
/// Extracted from `DriverCapiDecl` (`compiler.driver.al_capi_decl`) so declaration-pass hashing,
/// trap-analysis, POSIX variadic classification, and `LLVMAddFunction` registration stay isolated
/// from instruction lowering.
mod compiler.driver.al_capi_fnmap

use compiler.abi.wire
use compiler.driver.al_capi_names
use compiler.driver.al_capi_rt
use compiler.emit.llvm_pco

/// Function-declaration symbol map and Pass-A LLVM module registration helpers.
pub struct DriverCapiFnMap {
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
            if DriverCapiFnMap.isTrapInst(op, aux: aux) {
                return true
            }
            if op == 30 {
                let lid = ((w0 >> 16) & 0xFFFF) as u32
                if !seenLbl || lid > maxLbl {
                    maxLbl = lid
                }
                seenLbl = true
            }
            else if seenLbl && DriverCapiFnMap.isBackEdge(op, w0: w0, aux: aux, maxLbl: maxLbl) {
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

    /// Inserts `(key, fnVal)` into the 16,384-slot open-addressed function pointer map.
    pub static fun fnMapPutKey(fnMap: inout Span<u64>, key: u64, fnVal: u64) {
        var probe: usize = (key as usize) & 16_383
        for _ in 0..16_384 {
            let slot: usize = probe *% 2
            let cur: u64 = fnMap[slot]
            if cur == 0 || cur == key {
                fnMap[slot] = key
                fnMap[slot +% 1] = fnVal
                return
            }
            probe = (probe +% 1) & 16_383
        }
    }

    /// Inserts `(fname, fnVal)` into the module's function map stored at `ct[31]`.
    pub static fun fnMapPut(_ ct: Span<u64>, _ fname: Span<u8>, fnVal: u64) {
        if ct[31] == 0 || fnVal == 0 {
            return
        }
        var fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ct[31] as Str, 32_768) }
        DriverCapiFnMap.fnMapPutKey(&fnMap, key: DriverCapiFnMap.fnQualHash48(fname), fnVal: fnVal)
    }

    /// Looks up a previously declared `LLVMValueRef` by packed `(ownerHashLo16, nameHash32)`.
    pub static fun fnMapGet(_ ct: Span<u64>, ot: u32, nt: u32) -> u64 {
        if ct[31] == 0 {
            return 0
        }
        let fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ct[31] as Str, 32_768) }
        let key: u64 = (((ot & 0xFFFF) as u64) | ((nt as u64) << 16)) | 0x0001_0000_0000_0000
        var probe: usize = (key as usize) & 16_383
        for _ in 0..16_384 {
            let slot: usize = probe *% 2
            let cur: u64 = fnMap[slot]
            if cur == 0 {
                return 0
            }
            if cur == key {
                return fnMap[slot +% 1]
            }
            probe = (probe +% 1) & 16_383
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
        let isVa: bool = isExt && pLim >= 2 && DriverCapiFnMap.isPosixVarArg2(fname)
        DriverCapiNames.c4(
            api[13], DriverCapiNames.tyOf(ct, retId),
            pLim > 0 ? ptys.rawPtr as u64 : 0,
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
        let existing: u64 = DriverCapiNames.c2(api[11], ct[18], fname.rawPtr as u64)
        if existing != 0 {
            return existing
        }
        let fnVal: u64 = DriverCapiNames.c3(api[10], ct[18], fname.rawPtr as u64, fty)
        let flags = meta[2] as u32
        let ownerTok = meta[3] as u32
        if !isShard && ((flags & 128) != 0 || ((flags & 1) != 0 && (ownerTok >> 16) == 0)) {
            let _sl: u64 = DriverCapiNames.c2(api[6], fnVal, 8)
        }
        if (flags & 4) == 0 {
            let instCnt = meta[1] as usize
            let instOff = (meta[0] as usize) +% 5
            let trapBit: u32 = DriverCapiFnMap.bodyHasTrapOp(bin, instOff: instOff, instCnt: instCnt) ? 8 : 0
            let ihBit: u32 = DriverCapiFnMap.inlineAttrBits(isShard: isShard, flags: flags, ownerTok: ownerTok, instCnt: instCnt)
            let memCls: u32 = (flags & 8) == 0 ? LlvmPco.analyzeBinMemClass(bin, instOff: instOff, instCnt: instCnt) : 0
            DriverCapiRt.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags | trapBit | ihBit | ((memCls & 3) << 10), retId: meta[4] as u32, pLim: meta[5] as usize, w3: meta[6], w4: meta[7])
        }
        fnVal
    }

    private static fun bloomMark(key: u64, refBits: inout Span<u64>) {
        if refBits.count < 64 { return }
        let b0 = (key & 4095) as usize
        let b1 = ((key >> 12) & 4095) as usize
        refBits[b0 >> 6] = refBits[b0 >> 6] | ((1 as u64) << ((b0 & 63) as u64))
        refBits[b1 >> 6] = refBits[b1 >> 6] | ((1 as u64) << ((b1 & 63) as u64))
    }

    private static fun bloomContains(key: u64, _ refBits: Span<u64>) -> bool {
        if refBits.count < 64 { return true }
        let b0 = (key & 4095) as usize
        let b1 = ((key >> 12) & 4095) as usize
        ((refBits[b0 >> 6] >> ((b0 & 63) as u64)) & 1) != 0
            && ((refBits[b1 >> 6] >> ((b1 & 63) as u64)) & 1) != 0
    }

    private static fun markCalleeRef(_ src: Span<u8>, _ toks: Span<u64>, ot: u32, nt: u32, cname: inout Span<u8>, refBits: inout Span<u64>) {
        if ot == 0xFFFF_FFDE { return }
        if (ot & Wire.calleeTagMask()) == Wire.calleeTag() {
            let key: u64 = (((ot & 0xFFFF) as u64) | ((nt as u64) << 16)) | 0x0001_0000_0000_0000
            DriverCapiFnMap.bloomMark(key: key, &refBits)
            return
        }
        DriverCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        DriverCapiFnMap.bloomMark(key: DriverCapiFnMap.fnQualHash48(cname), &refBits)
    }

    private static fun cpoolU32(_ bin: Span<u64>, cpWordOff: usize, idx: usize) -> u32 {
        let wIdx: usize = cpWordOff +% (idx >> 1)
        if wIdx >= bin.count { return 0 }
        let sh = ((idx & 1) *% 32) as u64
        ((bin[wIdx] >> sh) & 0xFFFF_FFFF) as u32
    }

    /// Scans one shard-local file's binary IR and marks every referenced direct callee (`op 34`) & fnPtr (`op 69`) in `refBits`.
    pub static fun collectRefBloom(_ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, refBits: inout Span<u64>) {
        var pos: usize = 0
        var cname = Span<u8>(stack: 192)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
            let w2: u64 = bin[pos +% 2]
            let instCnt = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt = (w2 >> 32) as usize
            let instOff: usize = pos +% 5
            let cpWordOff: usize = instOff +% instCnt *% 2
            if ((w0 >> 16) & 4) == 0 {
                for k in 0..instCnt {
                    let idx: usize = instOff +% k *% 2
                    if idx +% 1 >= bin.count { break }
                    let iw: u64 = bin[idx]
                    let op = (iw & 0xFF) as u32
                    if op == 34 {
                        let off = ((iw >> 32) & 0xFFFF) as usize
                        if off +% 2 < cpCnt {
                            let ot: u32 = DriverCapiFnMap.cpoolU32(bin, cpWordOff: cpWordOff, idx: off)
                            let nt: u32 = DriverCapiFnMap.cpoolU32(bin, cpWordOff: cpWordOff, idx: off +% 1)
                            DriverCapiFnMap.markCalleeRef(src, toks, ot: ot, nt: nt, &cname, &refBits)
                        }
                    } else if op == 69 {
                        let aux: u64 = bin[idx +% 1]
                        DriverCapiFnMap.markCalleeRef(src, toks, ot: ((aux >> 32) & 0xFFFF_FFFF) as u32, nt: (aux & 0xFFFF_FFFF) as u32, &cname, &refBits)
                    }
                }
            }
            pos = cpWordOff +% ((cpCnt +% 1) / 2)
        }
    }

    /// Pass A: declares functions from one file's binary IR slice in `ct[18]` (`LLVMModuleRef`),
    /// skipping foreign functions not present in `refBits` when `useFilter` is true (demand-only decls).
    pub static fun declareFileFnsFiltered(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool, _ refBits: Span<u64>, useFilter: bool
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
            let nextPos: usize = pos +% 5 +% instCnt *% 2 +% ((((w2 >> 32) as usize) +% 1) / 2)
            DriverCapiNames.buildFnName(src, toks, flags: flags, testId: ((w0 >> 48) & 0xFFFF) as u32, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, renameMain: renameMain, &fname)
            if useFilter && !DriverCapiFnMap.bloomContains(key: DriverCapiFnMap.fnQualHash48(fname), refBits) {
                pos = nextPos
                continue
            }
            let pLim: usize = pCnt < 16 ? pCnt : 16
            for i in 0..pLim {
                let ptid: u32 = i < 8 ? (((w3 >> ((i *% 8) as u64)) & 0x7F) as u32) : (((w4 >> (((i -% 8) *% 8) as u64)) & 0x7F) as u32)
                ptys[i] = DriverCapiNames.tyOf(ct, ptid)
            }
            let fty: u64 = DriverCapiFnMap.buildDeclFnType(api, ct, retId: retId, ptys, pLim: pLim, isExt: (flags & 4) != 0, fname)
            meta[0] = pos as u64
            meta[1] = instCnt as u64
            meta[2] = flags as u64
            meta[3] = w1 & 0xFFFF_FFFF
            meta[4] = retId as u64
            meta[5] = pLim as u64
            meta[6] = w3
            meta[7] = w4
            DriverCapiFnMap.fnMapPut(ct, fname, fnVal: DriverCapiFnMap.registerDeclFn(api, ct, bin, fname, fty: fty, meta, isShard: isShard))
            pos = nextPos
        }
    }

    /// Declares all local functions in `[cfg[1]..cfg[2])` and demand-only referenced foreign functions across `0..cfg[0]`.
    pub static fun declareShardFiles(
        _ api: Span<u64>, _ ct: Span<u64>, _ cfg: Span<u32>, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) {
        let fileCount = cfg[0] as usize
        let fStart = cfg[1] as usize
        let fEnd = cfg[2] as usize
        let isShard: bool = cfg[3] != 0
        let renameMain: bool = (cfg[5] & 2) != 0
        let filterForeign: bool = isShard && cfg[4] == 0
        var refBits = Span<u64>(stack: 64)
        if filterForeign {
            for idx in fStart..fEnd {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let tO = fileMeta[mBase] as usize
                let tC = fileMeta[mBase +% 1] as usize
                let bO = binMeta[idx *% 2] as usize
                let bW = binMeta[idx *% 2 +% 1] as usize
                DriverCapiFnMap.collectRefBloom(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], &refBits)
            }
        }
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let bO = binMeta[idx *% 2] as usize
            let bW = binMeta[idx *% 2 +% 1] as usize
            DriverCapiFnMap.declareFileFnsFiltered(api, ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], isShard: isShard, renameMain: renameMain, refBits, useFilter: filterForeign && (idx < fStart || idx >= fEnd))
        }
    }

    /// Pass A: declares all functions from one file's binary IR slice in `ct[18]` (`LLVMModuleRef`).
    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        var empty = Span<u64>(stack: 1)
        DriverCapiFnMap.declareFileFnsFiltered(api, ct, src, toks, bin, isShard: isShard, renameMain: renameMain, empty, useFilter: false)
    }
}

test "DriverCapiFnMap trap detection and qualified symbol hashing behave consistently" {
    expect(DriverCapiFnMap.isTrapInst(8, aux: 0))
    expect(DriverCapiFnMap.isTrapInst(24, aux: 1))
    expect(!DriverCapiFnMap.isTrapInst(24, aux: 0))
    expect(!DriverCapiFnMap.isTrapInst(5, aux: 0))
    var n1 = Span<u8>(stack: 12)
    n1[0] = 65
    n1[1] = 95
    n1[2] = 95
    n1[3] = 102
    n1[4] = 0
    let h1: u64 = DriverCapiFnMap.fnQualHash48(n1)
    expect((h1 & 0x0001_0000_0000_0000) != 0)
}
