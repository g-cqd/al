/// 100% Pure-`al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Lowering Engine (SH24).
mod compiler.driver.al_pure_capi_decl

use compiler.abi.wire
use compiler.driver.al_pure_capi_names
use compiler.driver.al_pure_capi_objc
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fs
use compiler.emit.string_decode
use compiler.parser.cursor

/// Pure-`al` binary-IR to `LLVMModuleRef` builder (Pass A declarations + Pass B instruction lowering).
pub struct PureCapiDecl {
    pub static fun resolveOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, enc: u32, tyId: u32) -> u64 {
        if (enc & 0xC000) == 0xC000 {
            if tyId == 18 || tyId == 19 {
                return PureCapiNames.c1(api[25], PureCapiNames.tyOf(ct, tyId))
            }
            return PureCapiNames.c3(api[24], PureCapiNames.tyOf(ct, tyId), (enc & 0x3FFF) as u64, 0)
        }
        if (enc & 0xC000) == 0x8000 {
            return PureCapiNames.c2(api[5], fnVal, (enc & 0x3FFF) as u64)
        }
        if (enc as usize) < vregs.count && vregs[enc as usize] != 0 {
            return vregs[enc as usize]
        }
        PureCapiNames.c1(api[25], PureCapiNames.tyOf(ct, tyId))
    }

    pub static fun formatStrGlobalName(sid: u32, out: inout Span<u8>) {
        out[0] = 46
        out[1] = 115
        out[2] = 116
        out[3] = 114
        out[4] = 46
        var rev = Span<u8>(stack: 16)
        var v: u32 = sid
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        for v > 0 && n < 12 limit 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n = n +% 1
        }
        for i in 0..n {
            out[5 +% i] = rev[n -% 1 -% i]
        }
        out[5 +% n] = 0
    }

    /// Byte denoted by the escape `\<nb>` in a string literal (`\n \r \t \0`; any other escaped byte stands for itself).
    pub static fun decodeEscape(_ nb: u8) -> u8 {
        if nb == 110 {
            return 10
        }
        if nb == 114 {
            return 13
        }
        if nb == 116 {
            return 9
        }
        if nb == 48 {
            return 0
        }
        nb
    }

    pub static fun makePackedStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, packed: u64, n: usize, sid: u32) -> u64 {
        var bytes = Span<u8>(stack: 12)
        for i in 0..n {
            bytes[i] = ((packed >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        bytes[n] = 0
        var gname = Span<u8>(stack: 32)
        PureCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = PureCapiNames.c3(api[27], ct[18], PureCapiNames.c2(api[23], ct[2], (n +% 1) as u64), unsafe { UnsafeRawBuffer.pointerToU64(gname.ptr) })
        let _l: u64 = PureCapiNames.c2(api[6], g, 9)
        let _c: u64 = PureCapiNames.c2(api[29], g, 1)
        let _i: u64 = PureCapiNames.c2(api[28], g, PureCapiNames.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(bytes.ptr) }, n as u64, 0))
        g
    }

    pub static fun makeStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, ti: u32, sid: u32) -> u64 {
        if (ti as usize) >= toks.count {
            return PureCapiNames.c1(api[25], ct[6])
        }
        let tok: u64 = toks[ti as usize]
        let n: usize = StringDecode.decodedLength(src, tok)
        var unesc = Span<u8>.allocate(count: n +% 1)
        let _w: usize = StringDecode.decodeInto(src, tok, writeBytes: true, &unesc)
        unesc[n] = 0
        var gname = Span<u8>(stack: 32)
        PureCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = PureCapiNames.c3(api[27], ct[18], PureCapiNames.c2(api[23], ct[2], (n +% 1) as u64), unsafe { UnsafeRawBuffer.pointerToU64(gname.ptr) })
        let _l: u64 = PureCapiNames.c2(api[6], g, 9)
        let _c: u64 = PureCapiNames.c2(api[29], g, 1)
        let _i: u64 = PureCapiNames.c2(api[28], g, PureCapiNames.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(unesc.ptr) }, n as u64, 0))
        unesc.deallocate()
        g
    }

    pub static fun isTrapInst(_ op: u32, aux: u64) -> bool {
        op == 8 || op == 9 || op == 34 || op == 46 || op == 47 || op == 48 || (op == 24 && aux != 0)
    }

    private static fun isBackEdge(_ op: u32, w0: u64, aux: u64, maxLbl: u32) -> bool {
        (op == 28 && (((w0 >> 32) & 0xFFFF) as u32) <= maxLbl)
            || (op == 29 && ((((w0 >> 48) & 0xFFFF) as u32) <= maxLbl || (aux as u32) <= maxLbl))
    }

    pub static fun bodyHasTrapOp(_ bin: Span<u64>, instOff: usize, instCnt: usize) -> bool {
        var maxLbl: u32 = 0
        var seenLbl = false
        for k in 0..instCnt {
            let idx: usize = instOff +% (k *% 2)
            if idx +% 1 >= bin.count { break }
            let w0: u64 = bin[idx]
            let op = (w0 & 0xFF) as u32
            let aux: u64 = bin[idx +% 1]
            if PureCapiDecl.isTrapInst(op, aux: aux) { return true }
            if op == 30 {
                let lid = ((w0 >> 16) & 0xFFFF) as u32
                if !seenLbl || lid > maxLbl { maxLbl = lid }
                seenLbl = true
            } else if seenLbl && PureCapiDecl.isBackEdge(op, w0: w0, aux: aux, maxLbl: maxLbl) { return true }
        }
        false
    }

    /// Pass A: declares functions from one file's binary IR slice in `ct[18]` (`LLVMModuleRef`).
    pub static fun fnQualHash48(_ fname: Span<u8>) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        var i: usize = 0
        var seenSep = false
        for i < fname.count limit 192 {
            let b: u8 = fname[i]
            if b == 0 { break }
            if !seenSep && b == 95 && i +% 1 < fname.count && fname[i +% 1] == 95 {
                h = (h ^ 0x2E) *% 1_099_511_628_211
                seenSep = true
                i = i +% 2
            } else {
                h = (h ^ (b as u64)) *% 1_099_511_628_211
                i = i +% 1
            }
        }
        (h & 0xFFFF_FFFF_FFFF) | 0x0001_0000_0000_0000
    }

    pub static fun fnMapPut(_ ct: Span<u64>, _ fname: Span<u8>, fnVal: u64) {
        if ct[31] == 0 || fnVal == 0 { return }
        var fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(ct[31]), 8192) }
        PureCapiDecl.fnMapPutKey(fnMap, key: PureCapiDecl.fnQualHash48(fname), fnVal: fnVal)
    }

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
        let w: u64 = (f[0] as u64) | ((f[1] as u64) << 8) | ((f[2] as u64) << 16) | ((f[3] as u64) << 24) | ((f[4] as u64) << 32) | ((f[5] as u64) << 40)
        (w & 0xFF_FFFF_FFFF) == 0x6E65706F || w == 0x6C746E6366 || w == 0x6C74636F69
    }

    private static fun buildDeclFnType(_ api: Span<u64>, _ ct: Span<u64>, retId: u32, _ ptys: Span<u64>, pLim: usize, isExt: bool, _ fname: Span<u8>) -> u64 {
        let isVa: bool = isExt && pLim >= 2 && PureCapiDecl.isPosixVarArg2(fname)
        PureCapiNames.c4(api[13], PureCapiNames.tyOf(ct, retId), pLim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(ptys.ptr) } : 0, (isVa ? 2 : pLim) as u64, isVa ? 1 : 0)
    }

    private static fun inlineAttrBits(isShard: bool, flags: u32, ownerTok: u32, instCnt: usize) -> u32 {
        if (flags & 1) == 0 || instCnt == 0 { return 0 }
        if !isShard && (ownerTok >> 16) == 0 && instCnt <= 20 { return 64 }
        instCnt <= 160 ? 32 : 0
    }
    private static fun registerDeclFn(
        _ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, _ fname: Span<u8>, fty: u64,
        _ meta: Span<u64>, isShard: bool
    ) -> u64 {
        let existing: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) })
        if existing != 0 { return existing }
        let fnVal: u64 = PureCapiNames.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) }, fty)
        let flags = meta[2] as u32
        let ownerTok = meta[3] as u32
        if !isShard && ((flags & 128) != 0 || ((flags & 1) != 0 && (ownerTok >> 16) == 0)) { let _sl: u64 = PureCapiNames.c2(api[6], fnVal, 8) }
        if (flags & 4) == 0 {
            let instCnt = meta[1] as usize
            let trapBit: u32 = PureCapiDecl.bodyHasTrapOp(bin, instOff: (meta[0] as usize) +% 5, instCnt: instCnt) ? 8 : 0
            let ihBit: u32 = PureCapiDecl.inlineAttrBits(isShard: isShard, flags: flags, ownerTok: ownerTok, instCnt: instCnt)
            PureCapiRt.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags | trapBit | ihBit, retId: meta[4] as u32, pLim: meta[5] as usize, w3: meta[6], w4: meta[7])
        }
        fnVal
    }

    pub static fun declareFileFns(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, isShard: bool, renameMain: bool) {
        var pos: usize = 0
        var fname = Span<u8>(stack: 192)
        var ptys = Span<u64>(stack: 16)
        var meta = Span<u64>(stack: 8)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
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
            let fty: u64 = PureCapiDecl.buildDeclFnType(api, ct, retId: retId, ptys, pLim: pLim, isExt: (flags & 4) != 0, fname)
            meta[0] = pos as u64
            meta[1] = instCnt as u64
            meta[2] = flags as u64
            meta[3] = w1 & 0xFFFF_FFFF
            meta[4] = retId as u64
            meta[5] = pLim as u64
            meta[6] = w3
            meta[7] = w4
            PureCapiDecl.fnMapPut(ct, fname, fnVal: PureCapiDecl.registerDeclFn(api, ct, bin, fname, fty: fty, meta, isShard: isShard))
            pos = pos +% 5 +% instCnt *% 2 +% ((((w2 >> 32) as usize) +% 1) / 2)
        }
    }

    pub static fun icmpPred(_ op: u32) -> u64 {
        switch op {
            case 15 { 32 }
            case 16 { 33 }
            case 17 { 36 }
            case 18 { 37 }
            case 19 { 34 }
            case 20 { 35 }
            case 50 { 40 }
            case 51 { 41 }
            case 52 { 38 }
            default { 39 }
        }
    }

    pub static fun emitTrapGuard(_ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, condOk: u64) {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let bbOk: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_ok") })
        let bbBad: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_trap") })
        let brInst: u64 = PureCapiNames.c4(api[54], b, condOk, bbOk, bbBad)
        if ct.count >= 36 && ct[35] != 0 && api.count >= 110 && api[109] != 0 {
            let _md: u64 = PureCapiNames.c3(api[109], brInst, ct[34], ct[35])
        }
        let _p1: u64 = PureCapiNames.c2(api[3], b, bbBad)
        let trapTy: u64 = PureCapiNames.c4(api[13], ct[0], 0, 0, 0)
        var trapFn: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        if trapFn == 0 {
            trapFn = PureCapiNames.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") }, trapTy)
        }
        let _tc: u64 = PureCapiNames.c6(api[57], b, trapTy, trapFn, 0, 0, em)
        let _ur: u64 = PureCapiNames.c1(api[72], b)
        let _p2: u64 = PureCapiNames.c2(api[3], b, bbOk)
        // Update current logical label's exit BasicBlock (`bbs[1024 + lbl]`) so subsequent PHI nodes use `bbOk`
        // while keeping `bbs[lbl]` as the original entry block for branches targeting `lbl`!
        let curLbl: u64 = ct[29]
        if curLbl == 0xFFFF_FFFF { ct[30] = bbOk } else if (1024 +% (curLbl as usize)) < bbs.count { bbs[1024 +% (curLbl as usize)] = bbOk }
    }

    private static fun isSafeConstDivisor(_ api: Span<u64>, op: u32, tyId: u32, rhsV: u64) -> bool {
        if tyId == 16 || tyId == 17 || api.count < 109 || api[107] == 0 { return false }
        if PureCapiNames.c1(api[107], rhsV) == 0 { return false }
        let sVal: u64 = PureCapiNames.c1(api[108], rhsV)
        sVal != 0 && ((op != 47 && op != 48) || sVal != 0xFFFF_FFFF_FFFF_FFFF)
    }

    private static fun buildSignedNoOverflowGuard(_ api: Span<u64>, _ ct: Span<u64>, tyId: u32, ty: u64, lhsV: u64, rhsV: u64, nz: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let isNeg1: u64 = PureCapiNames.c5(api[45], b, 32, rhsV, PureCapiNames.c3(api[24], ty, 0xFFFF_FFFF_FFFF_FFFF, 1), em)
        var minV: u64 = PureCapiNames.c3(api[24], ty, tyId == 14 ? 0x8000_0000 : 0x8000_0000_0000_0000, 0)
        if tyId == 17 { minV = PureCapiNames.c4(api[43], b, PureCapiNames.c3(api[24], ty, 1, 0), PureCapiNames.c3(api[24], ty, 127, 0), em) }
        let ovf: u64 = PureCapiNames.c4(api[40], b, isNeg1, PureCapiNames.c5(api[45], b, 32, lhsV, minV, em), em)
        PureCapiNames.c4(api[40], b, nz, PureCapiNames.c4(api[42], b, ovf, PureCapiNames.c3(api[24], ct[1], 1, 0), em), em)
    }

    pub static fun lowerGuardedDivRem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, op: u32, tyId: u32, lhsV: u64, rhsV: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let ty: u64 = PureCapiNames.tyOf(ct, tyId)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if !PureCapiDecl.isSafeConstDivisor(api, op: op, tyId: tyId, rhsV: rhsV) {
            let nz: u64 = PureCapiNames.c5(api[45], b, 33, rhsV, PureCapiNames.c3(api[24], ty, 0, 0), em)
            let ok: u64 = (op == 47 || op == 48) ? PureCapiDecl.buildSignedNoOverflowGuard(api, ct, tyId: tyId, ty: ty, lhsV: lhsV, rhsV: rhsV, nz: nz) : nz
            PureCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: ok)
        }
        PureCapiNames.c4(api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)], b, lhsV, rhsV, em)
    }

    pub static fun lowerCheckedGep(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let idxV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5)
        if aux != 0 {
            let lenV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let inBounds: u64 = PureCapiNames.c5(api[45], b, 36, idxV, lenV, em)
            PureCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: inBounds)
        }
        var iv = Span<u64>(stack: 2)
        iv[0] = idxV
        PureCapiNames.c6(api[50], b, ty, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6), unsafe { UnsafeRawBuffer.pointerToU64(iv.ptr) }, 1, em)
    }

    pub static fun lowerCastOrSelect(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, safeTy: u32, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 21 || op == 22 || op == 54 {
            return PureCapiNames.c4(api[op == 21 ? 46 : (op == 54 ? 67 : 47)], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, aux as u32), ty, em)
        }
        if op == 23 {
            return PureCapiNames.c5(api[61], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 1), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, safeTy), em)
        }
        if op == 24 {
            return PureCapiDecl.lowerCheckedGep(api, &ct, fnVal, vregs, &bbs, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
        }
        op == 25 ? PureCapiNames.c4(api[51], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), aux, em) : 0
    }

    pub static fun scalarAlign(_ tid: u32) -> u64 {
        (tid == 5 || tid == 6 || tid == 15 || (tid >= 30 && tid <= 39)) ? 8 : ((tid == 4 || tid == 14) ? 4 : ((tid == 3 || tid == 29) ? 2 : 1))
    }

    /// Hoists a static `alloca` (`count == 0`) or fixed-size `arrayAlloca` (`count > 0`) into the function's
    /// `entry:` block so loop-local declarations never leak stack memory or defeat LLVM `mem2reg`/SROA!
    pub static fun buildEntryAlloca(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, ty: u64, count: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let curBb: u64 = PureCapiNames.c1(api[98], b)
        let entryBb: u64 = PureCapiNames.c1(api[99], fnVal)
        let moved: bool = entryBb != 0 && curBb != entryBb
        if moved {
            let firstInst: u64 = PureCapiNames.c1(api[96], entryBb)
            if firstInst != 0 {
                let _pb: u64 = PureCapiNames.c2(api[97], b, firstInst)
            } else {
                let _pe: u64 = PureCapiNames.c2(api[3], b, entryBb)
            }
        }
        let al: u64 = count > 0
        ? PureCapiNames.c4(api[32], b, ty, PureCapiNames.c3(api[24], ct[5], count, 0), em)
        : PureCapiNames.c3(api[31], b, ty, em)
        if moved && curBb != 0 {
            let _pr: u64 = PureCapiNames.c2(api[3], b, curBb)
        }
        al
    }

    pub static fun lowerMemOrCvt(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let safeTy: u32 = tyId == 0 ? 5 : tyId
        let ty: u64 = PureCapiNames.tyOf(ct, safeTy)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 1 { return PureCapiNames.c3(api[24], ty, aux, 0) }
        if op == 2 {
            let al: u64 = PureCapiDecl.buildEntryAlloca(api, ct, fnVal: fnVal, ty: ty, count: 0)
            let ab: u64 = PureCapiDecl.scalarAlign(safeTy)
            if ab > 1 { let _aa: u64 = PureCapiNames.c2(api[68], al, ab) }
            return al
        }
        if op == 3 { return PureCapiNames.c4(api[33], b, ty, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6), em) }
        if op == 4 {
            let _s: u64 = PureCapiNames.c3(api[34], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 6))
            return 0
        }
        PureCapiDecl.lowerCastOrSelect(api, &ct, fnVal, vregs, &bbs, op: op, safeTy: safeTy, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
    }

    pub static fun isDivRemOp(_ op: u32) -> bool { op == 8 || op == 9 || op == 47 || op == 48 }

    private static fun aluFnSlot(_ api: Span<u64>, op: u32, aux: u64) -> u64 {
        if op == 5 && aux == 1 && api.count >= 116 && api[115] != 0 { return api[115] }
        api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)]
    }
    pub static fun lowerAluOrMem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if (op >= 5 && op <= 14) || (op >= 47 && op <= 49) {
            let lhsV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId)
            let rhsV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId)
            if PureCapiDecl.isDivRemOp(op) { return PureCapiDecl.lowerGuardedDivRem(api, &ct, fnVal: fnVal, &bbs, op: op, tyId: tyId, lhsV: lhsV, rhsV: rhsV) }
            return PureCapiNames.c4(PureCapiDecl.aluFnSlot(api, op: op, aux: aux), b, lhsV, rhsV, em)
        }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) {
            return PureCapiNames.c5(api[45], b, PureCapiDecl.icmpPred(op), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        PureCapiDecl.lowerMemOrCvt(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
    }

    pub static fun fcmpPred(_ op: u32) -> u64 {
        switch op {
            case 61 { 1 } // OEQ
            case 62 { 14 } // UNE
            case 63 { 4 } // OLT
            case 64 { 5 } // OLE
            case 65 { 2 } // OGT
            default { 3 } // OGE
        }
    }

    pub static fun lowerFloatConst(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, tyId: u32, tokIdx: u32) -> u64 {
        var fbuf = Span<u8>(stack: 64)
        var p: usize = 0
        if (tokIdx as usize) < toks.count {
            let tok: u64 = toks[tokIdx as usize]
            let off: usize = tokenOffset(tok)
            let n: usize = tokenLength(tok)
            for i in 0..n {
                if off +% i < src.count && p +% 1 < fbuf.count && src[off +% i] != 95 {
                    fbuf[p] = src[off +% i]
                    p = p +% 1
                }
            }
        }
        if p == 0 {
            fbuf[0] = 48
            p = 1
        }
        fbuf[p] = 0
        PureCapiNames.c3(api[77], PureCapiNames.tyOf(ct, tyId), unsafe { UnsafeRawBuffer.pointerToU64(fbuf.ptr) }, p as u64)
    }

    pub static fun lowerFloatOp(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 55 {
            return PureCapiDecl.lowerFloatConst(api, ct, src, toks, tyId: tyId, tokIdx: aux as u32)
        }
        if op >= 56 && op <= 60 {
            return PureCapiNames.c4(api[(22 +% op) as usize], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op >= 61 && op <= 66 {
            return PureCapiNames.c5(api[83], b, PureCapiDecl.fcmpPred(op), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op == 67 {
            let sub = ((aux >> 8) & 7) as usize
            return PureCapiNames.c4(api[84 +% sub], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiNames.tyOf(ct, tyId), em)
        }
        PureCapiNames.c4(api[76], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiNames.tyOf(ct, tyId), em)
    }
}
