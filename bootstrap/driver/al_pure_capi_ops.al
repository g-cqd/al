// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// 100% Pure-`al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Lowering Engine (SH24).
///
/// Consumes compact stride-2 binary word streams emitted by `al1_emit_llvm_bin` directly in pure
/// `al` and constructs verified LLVM IR in-memory via `libLLVM.dylib` C-API calls — ZERO `.ll`
/// text serialization, ZERO `LLVMParseIRInContext`, ZERO C code, ZERO Swift!
mod bootstrap.driver.al_pure_capi_ops

use bootstrap.abi.wire
use bootstrap.driver.al_pure_capi_objc
use bootstrap.driver.al_pure_capi_rt
use bootstrap.driver.al_pure_fs
use bootstrap.parser.cursor

/// Pure-`al` binary-IR to `LLVMModuleRef` builder (Pass A declarations + Pass B instruction lowering).
pub struct PureCapiOps {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(fnAddr), a) }
    }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b) }
    }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c) }
    }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d) }
    }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e) }
    }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, g) }
    }

    private static fun tyOf(_ ct: Span<u64>, _ id: u32) -> u64 {
        switch id {
            case 14 { ct[4] }
            case 15 { ct[5] }
            case 16, 17 { ct[23] }
            case 18 { ct[24] }
            case 19 { ct[25] }
            case 20 { ct[26] }
            case 21 { ct[27] }
            case 22 { ct[28] }
            case 23, 24 { ct[7] }
            default { id <= 13 ? ct[id as usize] : ct[5] }
        }
    }

    private static fun copyTok(_ src: Span<u8>, _ toks: Span<u64>, ti: u32, out: inout Span<u8>, at pos: usize) -> usize {
        if (ti as usize) >= toks.count {
            return pos
        }
        let tok: u64 = toks[ti as usize]
        let off: usize = tokenOffset(tok)
        let n: usize = tokenLength(tok)
        var p: usize = pos
        for i in 0..n {
            if off +% i < src.count && p +% 1 < out.count {
                out[p] = src[off +% i]
                p = p +% 1
            }
        }
        p
    }

    private static fun synthSimd4Name(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FFD0 { "Simd4__add" }
            case 0xFFFF_FFD1 { "Simd4__xor" }
            case 0xFFFF_FFD2 { "Simd4__bswap" }
            case 0xFFFF_FFD3 { "Simd4__rotl" }
            case 0xFFFF_FFD4 { "Simd4__rotate_lanes" }
            case 0xFFFF_FFD5 { "Simd4__sha256h" }
            case 0xFFFF_FFD6 { "Simd4__sha256h2" }
            case 0xFFFF_FFD7 { "Simd4__sha256su0" }
            case 0xFFFF_FFD8 { "Simd4__sha256su1" }
            case 0xFFFF_FFD9 { "Simd4__store" }
            case 0xFFFF_FFDA { "Simd4__store_u32" }
            case 0xFFFF_FFDB { "Simd4__load_u32" }
            default { "Simd4__load" }
        }
    }

    private static fun synthSimd2ExtName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FFA0 { "Simd2__blamka" }
            case 0xFFFF_FFA1 { "Simd2__xar" }
            case 0xFFFF_FFA2 { "Simd2__eor3" }
            case 0xFFFF_FFA3 { "Simd2__reduce_xor" }
            case 0xFFFF_FFA4 { "Simd2__swap" }
            case 0xFFFF_FFA5 { "Simd2__blend_hl" }
            case 0xFFFF_FFA6 { "Simd2__zip_lo" }
            default { "Simd2__zip_hi" }
        }
    }

    private static fun synthSimd2Name(_ nameTok: u32) -> Str {
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFA7 {
            return PureCapiOps.synthSimd2ExtName(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FFB0 { "Simd2__lane" }
            case 0xFFFF_FFB1 { "Simd2__add" }
            case 0xFFFF_FFB2 { "Simd2__xor" }
            case 0xFFFF_FFB3 { "Simd2__bswap" }
            case 0xFFFF_FFB4 { "Simd2__pmull" }
            case 0xFFFF_FFB5 { "Simd2__pmull_hi" }
            case 0xFFFF_FFB6 { "Simd2__store" }
            case 0xFFFF_FFB7 { "Simd2__store_u64" }
            case 0xFFFF_FFB8 { "Simd2__load_u64" }
            default { "Simd2__load" }
        }
    }

    private static fun synthSimd16ExtName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FFC0 { "Simd16__aese" }
            case 0xFFFF_FFC1 { "Simd16__aesmc" }
            case 0xFFFF_FFC2 { "Simd16__xor" }
            case 0xFFFF_FFC3 { "Simd16__movemask" }
            case 0xFFFF_FFC4 { "Simd16__min" }
            case 0xFFFF_FFCA { "Simd16__tbl" }
            case 0xFFFF_FFCB { "Simd16__sub" }
            case 0xFFFF_FFCC { "Simd16__shl" }
            case 0xFFFF_FFCD { "Simd16__shr" }
            default { "Simd16__store" }
        }
    }

    private static fun synthModernSpellingName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FF60 { "HeapBuf__free" }
            case 0xFFFF_FF61 { "UnsafeRawBuffer__load_u8" }
            case 0xFFFF_FF62 { "UnsafeRawBuffer__load_u32" }
            case 0xFFFF_FF63 { "UnsafeRawBuffer__load_u64" }
            case 0xFFFF_FF64 { "UnsafeRawBuffer__store_u8" }
            case 0xFFFF_FF65 { "UnsafeRawBuffer__store_u32" }
            case 0xFFFF_FF66 { "UnsafeRawBuffer__store_u64" }
            case 0xFFFF_FF67 { "UnsafeRawBuffer__makeSpan" }
            case 0xFFFF_FF68 { "UnsafeRawBuffer__makeSpanU32" }
            case 0xFFFF_FF69 { "UnsafeRawBuffer__makeSpanU64" }
            case 0xFFFF_FF6A { "UnsafeRawBuffer__load_u16" }
            case 0xFFFF_FF6B { "UnsafeRawBuffer__load_f32" }
            case 0xFFFF_FF6C { "UnsafeRawBuffer__load_f64" }
            case 0xFFFF_FF6D { "UnsafeRawBuffer__store_u16" }
            case 0xFFFF_FF6E { "UnsafeRawBuffer__store_f32" }
            default { "UnsafeRawBuffer__store_f64" }
        }
    }

    private static fun synthAtomicName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FF50 { "Atomic__load" }
            case 0xFFFF_FF51 { "Atomic__store" }
            case 0xFFFF_FF52 { "Atomic__fetchAdd" }
            case 0xFFFF_FF53 { "Atomic__fetchSubtract" }
            case 0xFFFF_FF54 { "Atomic__compareExchange" }
            case 0xFFFF_FF55 { "Atomic32__load" }
            case 0xFFFF_FF56 { "Atomic32__store" }
            case 0xFFFF_FF57 { "Atomic32__fetchAdd" }
            case 0xFFFF_FF58 { "Atomic32__fetchSubtract" }
            default { "Atomic32__compareExchange" }
        }
    }

    private static fun synthModernOrAtomicName(_ nameTok: u32) -> Str {
        if nameTok == 0xFFFF_FF40 {
            return "__al_noop_fn"
        }
        if nameTok >= 0xFFFF_FF50 && nameTok <= 0xFFFF_FF59 {
            return PureCapiOps.synthAtomicName(nameTok)
        }
        if nameTok >= 0xFFFF_FF60 && nameTok <= 0xFFFF_FF6F {
            return PureCapiOps.synthModernSpellingName(nameTok)
        }
        if nameTok == 0xFFFF_FF99 {
            return "UnsafeRawBuffer__u64ToPointer"
        }
        nameTok == 0xFFFF_FF9A ? "ConstantTime__wipe_bytes" : ""
    }

    private static fun synthHeapName(_ nameTok: u32) -> Str {
        if nameTok <= 0xFFFF_FF9A {
            return PureCapiOps.synthModernOrAtomicName(nameTok)
        }
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFB9 {
            return PureCapiOps.synthSimd2Name(nameTok)
        }
        if nameTok >= 0xFFFF_FFC0 && nameTok <= 0xFFFF_FFCE {
            return PureCapiOps.synthSimd16ExtName(nameTok)
        }
        if nameTok >= 0xFFFF_FFD0 && nameTok <= 0xFFFF_FFDC {
            return PureCapiOps.synthSimd4Name(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FFE4 { "HeapBuf__mmap_u64" }
            case 0xFFFF_FFE3 { "HeapBuf__mmap" }
            case 0xFFFF_FFE2 { "HeapBuf__alloc_u64" }
            case 0xFFFF_FFE1 { "HeapBuf__alloc_u32" }
            case 0xFFFF_FFE5 { "Simd16__eq_mask" }
            case 0xFFFF_FFE6 { "Simd16__any_nonzero" }
            case 0xFFFF_FFE7 { "Simd16__all_zero" }
            case 0xFFFF_FFE8 { "Hasher__combineI64" }
            case 0xFFFF_FFE9 { "Hasher__combineU32" }
            case 0xFFFF_FFEA { "Hasher__combineI32" }
            case 0xFFFF_FFEB { "Hasher__combineU8" }
            case 0xFFFF_FFEC { "Hasher__combineBool" }
            case 0xFFFF_FFED { "Hasher__combineBytes" }
            case 0xFFFF_FFEE { "Hasher__combineU64" }
            default { "HeapBuf__alloc" }
        }
    }

    private static fun isMainName(_ out: Span<u8>, len: usize) -> bool {
        len == 4 && out[0] == 109 && out[1] == 97 && out[2] == 105 && out[3] == 110
    }

    private static fun copyInitTag(_ prefix: Str, d: u32, p: usize, out: inout Span<u8>) -> bool {
        let endWithNul: usize = PureFS.copyStr(prefix, &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        if d < 10 {
            if end < out.count {
                out[end] = (48 +% d) as u8
            }
            if end +% 1 < out.count {
                out[end +% 1] = 0
            }
            return true
        }
        if end +% 2 < out.count {
            out[end] = 49
            out[end +% 1] = (48 +% (d -% 10)) as u8
            out[end +% 2] = 0
        }
        true
    }

    private static fun copyInitHash(_ tag: u32, p: usize, out: inout Span<u8>) -> bool {
        let endWithNul: usize = PureFS.copyStr("init_h", &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        for i in 0..3 {
            let nib: u32 = (tag >> ((8 -% (i *% 4)) as u32)) & 0xF
            if end +% i < out.count {
                out[end +% i] = (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8
            }
        }
        if end +% 3 < out.count {
            out[end +% 3] = 0
        }
        true
    }

    private static fun copySyntheticMemberName(nameTok: u32, p: usize, out: inout Span<u8>) -> bool {
        if nameTok >= 0xFFFF_E000 && nameTok <= 0xFFFF_EFFF {
            return PureCapiOps.copyInitHash(nameTok & 0x0FFF, p: p, &out)
        }
        if nameTok >= 0xFFFF_FF80 && nameTok <= 0xFFFF_FF8F {
            return PureCapiOps.copyInitTag("init_", d: nameTok -% 0xFFFF_FF80, p: p, &out)
        }
        if nameTok == 0xFFFF_FFDD {
            let _ci: usize = PureFS.copyStr("init", &out, at: p)
            return true
        }
        if nameTok >= 0xFFFF_FF91 && nameTok <= 0xFFFF_FF96 {
            let _co: usize = PureFS.copyStr("op_0", &out, at: p)
            if p +% 3 < out.count {
                out[p +% 3] = (48 +% (nameTok -% 0xFFFF_FF90)) as u8
            }
            return true
        }
        if nameTok == 0xFFFF_FF97 {
            let _ci: usize = PureFS.copyStr("fromIntegerLiteral", &out, at: p)
            return true
        }
        if nameTok == 0xFFFF_FF98 {
            let _ca: usize = PureFS.copyStr("fromArrayLiteral", &out, at: p)
            return true
        }
        false
    }

    private static fun copyOverloadName(
        _ src: Span<u8>, _ toks: Span<u64>, nameTok: u32, pIn: usize, out: inout Span<u8>
    ) {
        let ovTag: u32 = nameTok >> 20
        let p: usize = PureCapiOps.copyTok(src, toks, ti: nameTok & 0xFFFFF, &out, at: pIn)
        let endWithNul: usize = PureFS.copyStr("_ov", &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        for i in 0..3 {
            let nib: u32 = (ovTag >> ((8 -% (i *% 4)) as u32)) & 0xF
            if end +% i < out.count {
                out[end +% i] = (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8
            }
        }
        if end +% 3 < out.count {
            out[end +% 3] = 0
        }
    }

    private static fun buildFnName(
        _ src: Span<u8>, _ toks: Span<u64>, flags: u32, testId: u32, ownerTok: u32, nameTok: u32, renameMain: bool, out: inout Span<u8>
    ) {
        if (flags & 2) != 0 {
            PureCapiRt.formatTestName(testId: testId, &out)
            return
        }
        if ownerTok == 0xFFFF_FFDF {
            let _c: usize = PureFS.copyStr(PureCapiOps.synthHeapName(nameTok), &out, at: 0)
            return
        }
        var p: usize = 0
        if ownerTok != 0xFFFF_FFFF {
            p = PureCapiOps.copyTok(src, toks, ti: ownerTok, &out, at: p)
            if p +% 2 < out.count {
                out[p] = 95
                out[p +% 1] = 95
                p = p +% 2
            }
        }
        if PureCapiOps.copySyntheticMemberName(nameTok: nameTok, p: p, &out) {
            return
        }
        if nameTok < 0xFFFF_0000 && (nameTok >> 20) != 0 {
            PureCapiOps.copyOverloadName(src, toks, nameTok: nameTok, pIn: p, &out)
            return
        }
        p = PureCapiOps.copyTok(src, toks, ti: nameTok, &out, at: p)
        if p < out.count {
            out[p] = 0
        }
        if renameMain && ownerTok == 0xFFFF_FFFF && PureCapiOps.isMainName(out, len: p) {
            let _c: usize = PureFS.copyStr("__al_jit_user_main", &out, at: 0)
        }
    }

    private static fun resolveOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, enc: u32, tyId: u32) -> u64 {
        if (enc & 0xC000) == 0xC000 {
            if tyId == 18 || tyId == 19 {
                return PureCapiOps.c1(api[25], PureCapiOps.tyOf(ct, tyId))
            }
            return PureCapiOps.c3(api[24], PureCapiOps.tyOf(ct, tyId), (enc & 0x3FFF) as u64, 0)
        }
        if (enc & 0xC000) == 0x8000 {
            return PureCapiOps.c2(api[5], fnVal, (enc & 0x3FFF) as u64)
        }
        if (enc as usize) < vregs.count && vregs[enc as usize] != 0 {
            return vregs[enc as usize]
        }
        PureCapiOps.c1(api[25], PureCapiOps.tyOf(ct, tyId))
    }

    private static fun formatStrGlobalName(sid: u32, out: inout Span<u8>) {
        out[0] = 46
        out[1] = 115
        out[2] = 116
        out[3] = 114
        out[4] = 46
        var rev: Span<u8> = Span<u8>(stack: 16)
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
    private static fun decodeEscape(_ nb: u8) -> u8 {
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

    private static fun makeStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, ti: u32, sid: u32) -> u64 {
        if (ti as usize) >= toks.count {
            return PureCapiOps.c1(api[25], ct[6])
        }
        let tok: u64 = toks[ti as usize]
        let off: usize = tokenOffset(tok) +% 1
        let rawLen: usize = tokenLength(tok) >= 2 ? (tokenLength(tok) -% 2) : 0
        var unesc: Span<u8> = Span<u8>(stack: 1024)
        var n: usize = 0
        var j: usize = 0
        for j < rawLen && n +% 1 < unesc.count limit 1024 {
            if off +% j >= src.count {
                break
            }
            let b: u8 = src[off +% j]
            if b == 92 && j +% 1 < rawLen && off +% j +% 1 < src.count {
                let nb: u8 = src[off +% j +% 1]
                unesc[n] = PureCapiOps.decodeEscape(nb)
                n = n +% 1
                j = j +% 2
            } else { unesc[n] = b
                n = n +% 1
                j = j +% 1 }
        }
        var gname: Span<u8> = Span<u8>(stack: 32)
        PureCapiOps.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = PureCapiOps.c3(api[27], ct[18], PureCapiOps.c2(api[23], ct[2], (n +% 1) as u64), unsafe { UnsafeRawBuffer.pointerToU64(gname.ptr) })
        let _l: u64 = PureCapiOps.c2(api[6], g, 9)
        let _c: u64 = PureCapiOps.c2(api[29], g, 1)
        let _i: u64 = PureCapiOps.c2(api[28], g, PureCapiOps.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(unesc.ptr) }, n as u64, 0))
        g
    }

    private static fun isTrapInst(_ op: u32, aux: u64) -> bool {
        op == 8 || op == 9 || op == 46 || op == 47 || op == 48 || (op == 24 && aux != 0)
    }

    /// Returns `true` if the binary IR function body contains any runtime `@llvm.trap()` guard
    /// (div/rem, checked GEP, or checked slice) so LLVM `willreturn` is omitted (RT-32 MEDIUM-4).
    private static fun bodyHasTrapOp(_ bin: Span<u64>, instOff: usize, instCnt: usize) -> bool {
        for k in 0..instCnt {
            let idx: usize = instOff +% (k *% 2)
            if idx +% 1 >= bin.count {
                break
            }
            if PureCapiOps.isTrapInst((bin[idx] & 0xFF) as u32, aux: bin[idx +% 1]) {
                return true
            }
        }
        false
    }

    /// Pass A: declares functions from one file's binary IR slice in `ct[18]` (`LLVMModuleRef`).
    /// When `isShard` is true (parallel multi-object build), functions keep external linkage for cross-shard calls.
    private static fun fnQualHash48(_ fname: Span<u8>) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        var i: usize = 0
        var seenSep: bool = false
        for i < fname.count limit 192 {
            let b: u8 = fname[i]
            if b == 0 {
                break
            }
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

    private static fun fnMapPut(_ ct: Span<u64>, _ fname: Span<u8>, fnVal: u64) {
        if ct[31] == 0 || fnVal == 0 {
            return
        }
        var fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(ct[31]), 8192) }
        let key: u64 = PureCapiOps.fnQualHash48(fname)
        PureCapiOps.fnMapPutKey(fnMap, key: key, fnVal: fnVal)
    }

    private static fun fnMapPutKey(fnMap: inout Span<u64>, key: u64, fnVal: u64) {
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

    private static fun fnMapGet(_ ct: Span<u64>, ot: u32, nt: u32) -> u64 {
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

    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        var pos: usize = 0
        var fname: Span<u8> = Span<u8>(stack: 192)
        var ptys: Span<u64> = Span<u64>(stack: 16)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            let w3: u64 = bin[pos +% 3]
            let w4: u64 = bin[pos +% 4]
            if (w0 & 0xFFFF) != 0xA1F0 {
                break
            }
            let flags: u32 = ((w0 >> 16) & 0xFFFF) as u32
            let retId: u32 = ((w0 >> 32) & 0xFF) as u32
            let pCnt: usize = ((w0 >> 40) & 0xFF) as usize
            let testId: u32 = ((w0 >> 48) & 0xFFFF) as u32
            let ownerTok: u32 = (w1 & 0xFFFF_FFFF) as u32
            let nameTok: u32 = (w1 >> 32) as u32
            let instCnt: usize = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt: usize = (w2 >> 32) as usize
            PureCapiOps.buildFnName(src, toks, flags: flags, testId: testId, ownerTok: ownerTok, nameTok: nameTok, renameMain: renameMain, &fname)
            let pLim: usize = pCnt < 16 ? pCnt : 16
            for i in 0..pLim {
                let ptid: u32 = i < 8 ? (((w3 >> ((i *% 8) as u64)) & 0xFF) as u32) : (((w4 >> (((i -% 8) *% 8) as u64)) & 0xFF) as u32)
                ptys[i] = PureCapiOps.tyOf(ct, ptid)
            }
            let fty: u64 = PureCapiOps.c4(api[13], PureCapiOps.tyOf(ct, retId), pLim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(ptys.ptr) } : 0, pLim as u64, 0)
            var fnVal: u64 = PureCapiOps.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) })
            if fnVal == 0 {
                fnVal = PureCapiOps.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) }, fty)
                let isExt: bool = (flags & 4) != 0
                if !isShard && (flags & 1) != 0 {
                    let _sl: u64 = PureCapiOps.c2(api[6], fnVal, 8)
                }
                if !isExt {
                    let trapBit: u32 = PureCapiOps.bodyHasTrapOp(bin, instOff: pos +% 5, instCnt: instCnt) ? 8 : 0
                    PureCapiRt.attachFnAttrs(api, ct, fnVal: fnVal, flags: flags | trapBit, retId: retId, pLim: pLim, w3: w3, w4: w4)
                }
            }
            PureCapiOps.fnMapPut(ct, fname, fnVal: fnVal)
            pos = pos +% 5 +% instCnt *% 2 +% ((cpCnt +% 1) / 2)
        }
    }

    private static fun icmpPred(_ op: u32) -> u64 {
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

    private static fun emitTrapGuard(_ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, condOk: u64) {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let bbOk: u64 = PureCapiOps.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_ok") })
        let bbBad: u64 = PureCapiOps.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_trap") })
        let _br: u64 = PureCapiOps.c4(api[54], b, condOk, bbOk, bbBad)
        let _p1: u64 = PureCapiOps.c2(api[3], b, bbBad)
        let trapTy: u64 = PureCapiOps.c4(api[13], ct[0], 0, 0, 0)
        var trapFn: u64 = PureCapiOps.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        if trapFn == 0 {
            trapFn = PureCapiOps.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") }, trapTy)
        }
        let _tc: u64 = PureCapiOps.c6(api[57], b, trapTy, trapFn, 0, 0, em)
        let _ur: u64 = PureCapiOps.c1(api[72], b)
        let _p2: u64 = PureCapiOps.c2(api[3], b, bbOk)
        // Update current logical label's exit BasicBlock (`bbs[1024 + lbl]`) so subsequent PHI nodes use `bbOk`
        // while keeping `bbs[lbl]` as the original entry block for branches targeting `lbl`!
        let curLbl: u64 = ct[29]
        if curLbl == 0xFFFF_FFFF {
            ct[30] = bbOk
        }
        else if (1024 +% (curLbl as usize)) < bbs.count {
            bbs[1024 +% (curLbl as usize)] = bbOk
        }
    }

    private static fun lowerGuardedDivRem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, op: u32, tyId: u32, lhsV: u64, rhsV: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let ty: u64 = PureCapiOps.tyOf(ct, tyId)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let nz: u64 = PureCapiOps.c5(api[45], b, 33, rhsV, PureCapiOps.c3(api[24], ty, 0, 0), em)
        var ok: u64 = nz
        if op == 47 || op == 48 {
            // Also trap signed MIN / -1 across i32 (14), i64 (15), and i128 (17)!
            let neg1: u64 = PureCapiOps.c3(api[24], ty, 0xFFFF_FFFF_FFFF_FFFF, 1)
            let isNeg1: u64 = PureCapiOps.c5(api[45], b, 32, rhsV, neg1, em)
            var minV: u64 = PureCapiOps.c3(api[24], ty, tyId == 14 ? 0x8000_0000 : 0x8000_0000_0000_0000, 0)
            if tyId == 17 {
                minV = PureCapiOps.c4(api[43], b, PureCapiOps.c3(api[24], ty, 1, 0), PureCapiOps.c3(api[24], ty, 127, 0), em)
            }
            let isMin: u64 = PureCapiOps.c5(api[45], b, 32, lhsV, minV, em)
            let ovf: u64 = PureCapiOps.c4(api[40], b, isNeg1, isMin, em)
            let noOvf: u64 = PureCapiOps.c4(api[42], b, ovf, PureCapiOps.c3(api[24], ct[1], 1, 0), em)
            ok = PureCapiOps.c4(api[40], b, nz, noOvf, em)
        }
        PureCapiOps.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: ok)
        PureCapiOps.c4(api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)], b, lhsV, rhsV, em)
    }

    private static fun lowerCheckedGep(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let idxV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, 5)
        if aux != 0 {
            let lenV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let inBounds: u64 = PureCapiOps.c5(api[45], b, 36, idxV, lenV, em)
            PureCapiOps.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: inBounds)
        }
        var iv: Span<u64> = Span<u64>(stack: 2)
        iv[0] = idxV
        PureCapiOps.c6(api[50], b, ty, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 6), unsafe { UnsafeRawBuffer.pointerToU64(iv.ptr) }, 1, em)
    }

    private static fun lowerCastOrSelect(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, safeTy: u32, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 21 || op == 22 || op == 54 {
            return PureCapiOps.c4(api[op == 21 ? 46 : (op == 54 ? 67 : 47)], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, aux as u32), ty, em)
        }
        if op == 23 {
            return PureCapiOps.c5(api[61], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, aux as u32, 1), PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, safeTy), em)
        }
        if op == 24 {
            return PureCapiOps.lowerCheckedGep(api, &ct, fnVal, vregs, &bbs, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
        }
        op == 25 ? PureCapiOps.c4(api[51], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), aux, em) : 0
    }

    private static fun scalarAlign(_ tid: u32) -> u64 {
        (tid == 5 || tid == 6 || tid == 15) ? 8 : ((tid == 4 || tid == 14) ? 4 : (tid == 3 ? 2 : 1))
    }

    /// Hoists a static `alloca` (`count == 0`) or fixed-size `arrayAlloca` (`count > 0`) into the function's
    /// `entry:` block so loop-local declarations never leak stack memory or defeat LLVM `mem2reg`/SROA!
    private static fun buildEntryAlloca(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, ty: u64, count: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let curBb: u64 = PureCapiOps.c1(api[98], b)
        let entryBb: u64 = PureCapiOps.c1(api[99], fnVal)
        let moved: bool = entryBb != 0 && curBb != entryBb
        if moved {
            let firstInst: u64 = PureCapiOps.c1(api[96], entryBb)
            if firstInst != 0 {
                let _pb: u64 = PureCapiOps.c2(api[97], b, firstInst)
            } else {
                let _pe: u64 = PureCapiOps.c2(api[3], b, entryBb)
            }
        }
        let al: u64 = count > 0
        ? PureCapiOps.c4(api[32], b, ty, PureCapiOps.c3(api[24], ct[5], count, 0), em)
        : PureCapiOps.c3(api[31], b, ty, em)
        if moved && curBb != 0 {
            let _pr: u64 = PureCapiOps.c2(api[3], b, curBb)
        }
        al
    }

    private static fun lowerMemOrCvt(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let safeTy: u32 = tyId == 0 ? 5 : tyId
        let ty: u64 = PureCapiOps.tyOf(ct, safeTy)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 1 {
            return PureCapiOps.c3(api[24], ty, aux, 0)
        }
        if op == 2 {
            let al: u64 = PureCapiOps.buildEntryAlloca(api, ct, fnVal: fnVal, ty: ty, count: 0)
            let ab: u64 = PureCapiOps.scalarAlign(safeTy)
            if ab > 1 {
                let _aa: u64 = PureCapiOps.c2(api[68], al, ab)
            }
            return al
        }
        if op == 3 {
            return PureCapiOps.c4(api[33], b, ty, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 6), em)
        }
        if op == 4 {
            let _s: u64 = PureCapiOps.c3(api[34], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, 6))
            return 0
        }
        PureCapiOps.lowerCastOrSelect(api, &ct, fnVal, vregs, &bbs, op: op, safeTy: safeTy, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
    }

    private static fun isDivRemOp(_ op: u32) -> bool { op == 8 || op == 9 || op == 47 || op == 48 }

    private static fun lowerAluOrMem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if (op >= 5 && op <= 14) || (op >= 47 && op <= 49) {
            let lhsV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId)
            let rhsV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, tyId)
            if PureCapiOps.isDivRemOp(op) {
                return PureCapiOps.lowerGuardedDivRem(api, &ct, fnVal: fnVal, &bbs, op: op, tyId: tyId, lhsV: lhsV, rhsV: rhsV)
            }
            return PureCapiOps.c4(api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)], b, lhsV, rhsV, em)
        }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) {
            return PureCapiOps.c5(api[45], b, PureCapiOps.icmpPred(op), PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        PureCapiOps.lowerMemOrCvt(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
    }

    private static fun isMmapOrMunmap(_ cname: Span<u8>) -> u32 {
        if cname[0] != 109 {
            return 0
        }
        if cname[1] == 109 && cname[2] == 97 && cname[3] == 112 && cname[4] == 0 {
            return 1
        }
        (cname[1] == 117 && cname[2] == 110 && cname[3] == 109 && cname[4] == 97 && cname[5] == 112 && cname[6] == 0) ? 2 : 0
    }

    private static fun isObjCPrefix(_ name: Span<u8>) -> bool {
        name.count >= 6 && name[0] == 79 && name[1] == 98 && name[2] == 106 && name[3] == 67 && name[4] == 95 && name[5] == 95
    }

    private static fun lookupOrDefineCallee(_ api: Span<u64>, _ ct: Span<u64>, ot: u32, nt: u32, _ cname: Span<u8>) -> u64 {
        if (ot & Wire.calleeTagMask()) == Wire.calleeTag() {
            return PureCapiOps.fnMapGet(ct, ot: ot, nt: nt)
        }
        let ex: u64 = PureCapiOps.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(cname.ptr) })
        (ex == 0 && PureCapiOps.isObjCPrefix(cname)) ? PureCapiObjC.defineHelper(api, ct, cname.ptr) : ex
    }

    private static fun lowerIndirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>,
        _ cpool: Span<u32>, off: usize, fnReg: u32, argc: usize, retTyId: u32
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let callee: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, fnReg, 6)
        if callee == 0 {
            ct[22] = ct[22] +% 1
            return 0
        }
        let lim: usize = argc < 16 ? argc : 16
        var args: Span<u64> = Span<u64>(stack: 16)
        var ptys: Span<u64> = Span<u64>(stack: 16)
        for ai in 0..lim {
            let tid: u32 = cpool[off +% 4 +% ai *% 2]
            ptys[ai] = PureCapiOps.tyOf(ct, tid)
            args[ai] = PureCapiOps.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], tid)
        }
        let fnTy: u64 = PureCapiOps.c4(api[13], PureCapiOps.tyOf(ct, retTyId), lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(ptys.ptr) } : 0, lim as u64, 0)
        PureCapiOps.c6(api[57], b, fnTy, callee, lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(args.ptr) } : 0, lim as u64, em)
    }

    private static fun lowerDirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, off: usize, ot: u32, nt: u32, argc: usize, retTyId: u32
    ) -> u64 {
        var cname: Span<u8> = Span<u8>(stack: 192)
        if (ot & Wire.calleeTagMask()) != Wire.calleeTag() {
            PureCapiOps.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        }
        let callee: u64 = PureCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            PureFS.printStr("al-pure-capi: unresolved callee: ")
            PureFS.printStr(cname.ptr)
            PureFS.printStr("\n")
            ct[22] = ct[22] +% 1
            return 0
        }
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let fnTy: u64 = PureCapiOps.c1(api[12], callee)
        let lim: usize = argc < 16 ? argc : 16
        var args: Span<u64> = Span<u64>(stack: 16)
        for ai in 0..lim {
            args[ai] = PureCapiOps.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], cpool[off +% 4 +% ai *% 2])
        }
        let mmKind: u32 = PureCapiOps.isMmapOrMunmap(cname)
        if mmKind != 0 && lim >= 1 && cpool[off +% 4] != 6 {
            args[0] = PureCapiOps.c4(api[49], b, args[0], ct[6], em)
        }
        let callV: u64 = PureCapiOps.c6(api[57], b, fnTy, callee, lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(args.ptr) } : 0, lim as u64, em)
        (mmKind == 1 && retTyId != 6) ? PureCapiOps.c4(api[48], b, callV, ct[5], em) : callV
    }

    private static fun lowerCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, cpCnt: usize, off: usize, retTyId: u32
    ) -> u64 {
        if off +% 2 >= cpCnt {
            return 0
        }
        let ot: u32 = cpool[off]
        let nt: u32 = cpool[off +% 1]
        let argc: usize = cpool[off +% 2] as usize
        if ot == 0xFFFF_FFDE {
            return PureCapiOps.lowerIndirectCallInst(api, &ct, fnVal: fnVal, vregs, cpool, off: off, fnReg: nt, argc: argc, retTyId: retTyId)
        }
        PureCapiOps.lowerDirectCallInst(api, &ct, src, toks, fnVal: fnVal, vregs, cpool, off: off, ot: ot, nt: nt, argc: argc, retTyId: retTyId)
    }

    private static fun spanElemId(_ tyId: u32) -> u32 {
        switch tyId {
            case 8 { 4 }
            case 9 { 5 }
            case 23 { 18 }
            case 24 { 19 }
            default { 2 }
        }
    }

    private static fun spanElemBytes(_ tyId: u32) -> u64 {
        (tyId == 9 || tyId == 24) ? 8 : ((tyId == 8 || tyId == 23) ? 4 : 1)
    }

    private static fun lowerSpanOps(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 27 {
            let elemId: u32 = PureCapiOps.spanElemId(tyId)
            let eb: u64 = PureCapiOps.spanElemBytes(tyId)
            let allocN: u64 = aux > 0 ? aux : 1
            let arr: u64 = PureCapiOps.buildEntryAlloca(api, ct, fnVal: fnVal, ty: PureCapiOps.tyOf(ct, elemId), count: allocN)
            if aux > 0 {
                let _ms: u64 = PureCapiOps.c5(api[60], b, arr, PureCapiOps.c3(api[24], ct[2], 0, 0), PureCapiOps.c3(api[24], ct[5], aux *% eb, 0), eb)
            }
            let s0: u64 = PureCapiOps.c5(api[52], b, PureCapiOps.c1(api[26], ct[7]), arr, 0, em)
            return PureCapiOps.c5(api[52], b, s0, PureCapiOps.c3(api[24], ct[5], aux, 0), 1, em)
        }
        if op == 45 {
            let g: u64 = PureCapiOps.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
            let s0: u64 = PureCapiOps.c5(api[52], b, PureCapiOps.c1(api[26], ct[7]), g, 0, em)
            return PureCapiOps.c5(api[52], b, s0, PureCapiOps.c3(api[24], ct[5], aux, 0), 1, em)
        }
        if op == 46 {
            let sp: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 7)
            let loV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, 5)
            let newLenV: u64 = PureCapiOps.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let baseLenV: u64 = PureCapiOps.c4(api[51], b, sp, 1, em)
            let loOk: u64 = PureCapiOps.c5(api[45], b, 37, loV, baseLenV, em)
            let remV: u64 = PureCapiOps.c4(api[36], b, baseLenV, loV, em)
            let lenOk: u64 = PureCapiOps.c5(api[45], b, 37, newLenV, remV, em)
            PureCapiOps.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: PureCapiOps.c4(api[40], b, loOk, lenOk, em))
            var loA: Span<u64> = Span<u64>(stack: 2)
            loA[0] = loV
            let ety: u64 = PureCapiOps.tyOf(ct, PureCapiOps.spanElemId(tyId))
            let np: u64 = PureCapiOps.c6(api[50], b, ety, PureCapiOps.c4(api[51], b, sp, 0, em), unsafe { UnsafeRawBuffer.pointerToU64(loA.ptr) }, 1, em)
            let s0: u64 = PureCapiOps.c5(api[52], b, PureCapiOps.c1(api[26], ct[7]), np, 0, em)
            return PureCapiOps.c5(api[52], b, s0, newLenV, 1, em)
        }
        0
    }

    private static fun lowerSpanOrObj(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        if op == 27 || op == 45 || op == 46 {
            return PureCapiOps.lowerSpanOps(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        let b: u64 = ct[19]
        let ty: u64 = PureCapiOps.tyOf(ct, tyId)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 35 {
            return PureCapiOps.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
        }
        if op == 36 {
            return PureCapiOps.c5(api[52], b, PureCapiOps.c1(api[26], ty), PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 4), 0, em)
        }
        if op == 37 {
            let s0: u64 = PureCapiOps.c5(api[52], b, PureCapiOps.c1(api[26], ct[12]), PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 4), 0, em)
            return PureCapiOps.c5(api[52], b, s0, PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, 10), 1, em)
        }
        if op == 38 {
            return PureCapiOps.c4(api[51], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId), rhs as u64, em)
        }
        if op == 41 {
            return PureCapiOps.c1(api[25], ct[13])
        }
        if op == 42 {
            return PureCapiOps.c5(api[52], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 13), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, 5), aux, em)
        }
        if op == 43 {
            return PureCapiOps.c4(api[51], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 13), rhs as u64, em)
        }
        0
    }

    private static fun lowerErrOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, lhs: u32, aux: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if aux == 0 {
            let _e0: u64 = PureCapiOps.c3(api[34], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 5), ct[15])
            let _e1: u64 = PureCapiOps.c3(api[34], b, PureCapiOps.c3(api[24], ct[1], 1, 0), ct[14])
            return 0
        }
        if aux == 1 {
            return PureCapiOps.c4(api[33], b, ct[1], ct[14], em)
        }
        if aux == 2 {
            let _e2: u64 = PureCapiOps.c3(api[34], b, PureCapiOps.c3(api[24], ct[1], 0, 0), ct[14])
            return 0
        }
        PureCapiOps.c4(api[33], b, ct[5], ct[15], em)
    }

    private static fun lowerErrOrCtrl(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, _ bbs: Span<u64>,
        op: u32, tyId: u32, dst: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        if op == 28 {
            let _b: u64 = PureCapiOps.c2(api[53], b, bbs[dst as usize])
            return 0
        }
        if op == 29 {
            let _c: u64 = PureCapiOps.c4(api[54], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, 1), bbs[dst as usize], bbs[rhs as usize])
            return 0
        }
        if op == 30 {
            let _p: u64 = PureCapiOps.c2(api[3], b, bbs[dst as usize])
            return 0
        }
        if op == 31 {
            let _r: u64 = PureCapiOps.c2(api[55], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId))
            return 0
        }
        if op == 32 {
            let _v: u64 = PureCapiOps.c1(api[56], b)
            return 0
        }
        if op == 39 {
            let _z: u64 = PureCapiOps.c2(api[55], b, PureCapiOps.c1(api[25], PureCapiOps.tyOf(ct, tyId)))
            return 0
        }
        if op == 44 {
            return PureCapiOps.lowerErrOp(api, ct, fnVal, vregs, lhs: lhs, aux: aux)
        }
        0
    }

    private static fun patchPhis(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, entryBb: u64,
        _ vregs: Span<u64>, _ bbs: Span<u64>, _ phis: Span<u64>, phiCnt: usize
    ) {
        var vals: Span<u64> = Span<u64>(stack: 2)
        var incBbs: Span<u64> = Span<u64>(stack: 2)
        for pi in 0..phiCnt {
            let pb: usize = pi *% 6
            let tyId: u32 = phis[pb +% 1] as u32
            vals[0] = PureCapiOps.resolveOp(api, ct, fnVal, vregs, phis[pb +% 2] as u32, tyId)
            vals[1] = PureCapiOps.resolveOp(api, ct, fnVal, vregs, phis[pb +% 3] as u32, tyId)
            let la: u32 = phis[pb +% 4] as u32
            let lb: u32 = phis[pb +% 5] as u32
            incBbs[0] = la == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (la as usize)]
            incBbs[1] = lb == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (lb as usize)]
            let _ai: u64 = PureCapiOps.c4(api[59], phis[pb], unsafe { UnsafeRawBuffer.pointerToU64(vals.ptr) }, unsafe { UnsafeRawBuffer.pointerToU64(incBbs.ptr) }, 2)
        }
    }

    private static fun initBlocks(
        _ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, instCnt: usize, cpCnt: usize, fnVal: u64,
        vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>
    ) -> u64 {
        let cpOff: usize = instCnt *% 2
        let cpWords: usize = (cpCnt +% 1) / 2
        for i in 0..cpWords {
            if i *% 2 +% 1 < cpool.count {
                let cw: u64 = bin[cpOff +% i]
                cpool[i *% 2] = (cw & 0xFFFF_FFFF) as u32
                cpool[i *% 2 +% 1] = (cw >> 32) as u32
            }
        }
        let entryBb: u64 = PureCapiOps.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("entry") })
        var maxDst: usize = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let d: usize = ((iw >> 16) & 0xFFFF) as usize
            if (iw & 0xFF) == 30 {
                if d < 1024 && 1024 +% d < bbs.count {
                    let bb: u64 = PureCapiOps.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("L") })
                    bbs[d] = bb
                    bbs[1024 +% d] = bb
                }
            } else if d > maxDst && d < vregs.count {
                maxDst = d
            }
        }
        for r in 0..=maxDst {
            if r < vregs.count {
                vregs[r] = 0
            }
        }
        let _pe: u64 = PureCapiOps.c2(api[3], ct[19], entryBb)
        entryBb
    }

    private static fun fcmpPred(_ op: u32) -> u64 {
        switch op {
            case 61 { 1 } // OEQ
            case 62 { 14 } // UNE
            case 63 { 4 } // OLT
            case 64 { 5 } // OLE
            case 65 { 2 } // OGT
            default { 3 } // OGE
        }
    }

    private static fun lowerFloatConst(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, tyId: u32, tokIdx: u32) -> u64 {
        var fbuf: Span<u8> = Span<u8>(stack: 64)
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
        PureCapiOps.c3(api[77], PureCapiOps.tyOf(ct, tyId), unsafe { UnsafeRawBuffer.pointerToU64(fbuf.ptr) }, p as u64)
    }

    private static fun lowerFloatOp(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 55 {
            return PureCapiOps.lowerFloatConst(api, ct, src, toks, tyId: tyId, tokIdx: aux as u32)
        }
        if op >= 56 && op <= 60 {
            return PureCapiOps.c4(api[(22 +% op) as usize], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op >= 61 && op <= 66 {
            return PureCapiOps.c5(api[83], b, PureCapiOps.fcmpPred(op), PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiOps.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op == 67 {
            let sub: usize = ((aux >> 8) & 7) as usize
            return PureCapiOps.c4(api[84 +% sub], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiOps.tyOf(ct, tyId), em)
        }
        PureCapiOps.c4(api[76], b, PureCapiOps.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiOps.tyOf(ct, tyId), em)
    }

    private static fun isAluOrMemOp(_ op: u32) -> bool {
        (op >= 1 && op <= 25) || (op >= 47 && op <= 54)
    }
    private static fun isErrOrCtrlOp(_ op: u32) -> bool {
        (op >= 28 && op <= 32) || op == 39 || op == 44
    }

    private static fun lowerFnRefInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, aux: u64
    ) -> u64 {
        let ot: u32 = ((aux >> 32) & 0xFFFF_FFFF) as u32
        let nt: u32 = (aux & 0xFFFF_FFFF) as u32
        var cname: Span<u8> = Span<u8>(stack: 192)
        PureCapiOps.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        let callee: u64 = PureCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            ct[22] = ct[22] +% 1
        }
        callee
    }

    private static fun lowerInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, bbs: inout Span<u64>, _ cpool: Span<u32>, cpCnt: usize, iw: u64, aux: u64
    ) -> u64 {
        let op: u32 = (iw & 0xFF) as u32
        let tyId: u32 = ((iw >> 8) & 0xFF) as u32
        let dst: u32 = ((iw >> 16) & 0xFFFF) as u32
        let lhs: u32 = ((iw >> 32) & 0xFFFF) as u32
        let rhs: u32 = ((iw >> 48) & 0xFFFF) as u32
        if op == 30 {
            ct[29] = dst as u64
        }
        if op == 69 {
            return PureCapiOps.lowerFnRefInst(api, &ct, src, toks, aux: aux)
        }
        if PureCapiOps.isAluOrMemOp(op) {
            return PureCapiOps.lowerAluOrMem(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op >= 55 && op <= 68 {
            return PureCapiOps.lowerFloatOp(api, ct, src, toks, fnVal, vregs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op == 34 {
            return PureCapiOps.lowerCallInst(api, &ct, src, toks, fnVal, vregs, cpool, cpCnt: cpCnt, off: lhs as usize, retTyId: tyId)
        }
        if PureCapiOps.isErrOrCtrlOp(op) {
            return PureCapiOps.lowerErrOrCtrl(api, ct, fnVal, vregs, bbs, op: op, tyId: tyId, dst: dst, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op != 0 {
            return PureCapiOps.lowerSpanOrObj(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        0
    }

    private static fun emitOneBody(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        instCnt: usize, cpCnt: usize, fnVal: u64, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        if PureCapiOps.c1(api[94], fnVal) != 0 {
            // Duplicate overloaded function body with identical mangled name -> reject cleanly (zero OOB LLVMGetParam SIGSEGV)!
            ct[22] = ct[22] +% 1
            return
        }
        let entryBb: u64 = PureCapiOps.initBlocks(api, ct, bin, instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool)
        ct[29] = 0xFFFF_FFFF
        ct[30] = entryBb
        var phiCnt: usize = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let aux: u64 = bin[k *% 2 +% 1]
            let op: u32 = (iw & 0xFF) as u32
            let tyId: u32 = ((iw >> 8) & 0xFF) as u32
            let dst: u32 = ((iw >> 16) & 0xFFFF) as u32
            var res: u64 = 0
            if op == 40 {
                res = PureCapiOps.c3(api[58], ct[19], PureCapiOps.tyOf(ct, tyId), unsafe { UnsafeRawBuffer.pointerToU64("") })
                if phiCnt *% 6 +% 5 < phis.count {
                    let pb: usize = phiCnt *% 6
                    phis[pb] = res
                    phis[pb +% 1] = tyId as u64
                    phis[pb +% 2] = (iw >> 32) & 0xFFFF
                    phis[pb +% 3] = (iw >> 48) & 0xFFFF
                    phis[pb +% 4] = aux & 0xFFFF_FFFF
                    phis[pb +% 5] = aux >> 32
                    phiCnt = phiCnt +% 1
                }
            } else {
                res = PureCapiOps.lowerInst(api, &ct, src, toks, fnVal, vregs, &bbs, cpool, cpCnt: cpCnt, iw: iw, aux: aux)
            }
            if (res != 0) && dst > 0 && (dst as usize) < vregs.count {
                vregs[dst as usize] = res
            }
            if ct[22] != 0 {
                return
            }
        }
        PureCapiOps.patchPhis(api, ct, fnVal, entryBb: ct[30], vregs, bbs, phis, phiCnt: phiCnt)
    }

    /// Pass B: lowers every non-external function body in one file's binary IR slice via `LLVMBuild*`.
    pub static fun emitFileBodies(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        renameMain: bool, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        var pos: usize = 0
        var fname: Span<u8> = Span<u8>(stack: 192)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            if (w0 & 0xFFFF) != 0xA1F0 {
                break
            }
            let flags: u32 = ((w0 >> 16) & 0xFFFF) as u32
            let testId: u32 = ((w0 >> 48) & 0xFFFF) as u32
            let ownerTok: u32 = (w1 & 0xFFFF_FFFF) as u32
            let nameTok: u32 = (w1 >> 32) as u32
            let instCnt: usize = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt: usize = (w2 >> 32) as usize
            let cpWords: usize = (cpCnt +% 1) / 2
            if (flags & 4) == 0 {
                PureCapiOps.buildFnName(src, toks, flags: flags, testId: testId, ownerTok: ownerTok, nameTok: nameTok, renameMain: renameMain, &fname)
                let fnVal: u64 = PureCapiOps.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) })
                if fnVal != 0 {
                    PureCapiOps.emitOneBody(api, &ct, src, toks, bin[(pos +% 5)..bin.count], instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool, &phis)
                }
            }
            pos = pos +% 5 +% instCnt *% 2 +% cpWords
        }
    }
}
