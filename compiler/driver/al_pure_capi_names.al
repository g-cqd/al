/// 100% Pure-`al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Lowering Engine (SH24).
///
/// Consumes compact stride-2 binary word streams emitted by `al1_emit_llvm_bin` directly in pure
/// `al` and constructs verified LLVM IR in-memory via `libLLVM.dylib` C-API calls — ZERO `.ll`
/// text serialization, ZERO `LLVMParseIRInContext`, ZERO C code, ZERO Swift!
mod compiler.driver.al_pure_capi_names

use compiler.abi.wire
use compiler.driver.al_pure_capi_objc
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fs
use compiler.parser.cursor

/// Pure-`al` binary-IR to `LLVMModuleRef` builder (Pass A declarations + Pass B instruction lowering).
pub struct PureCapiNames {
    pub static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(fnAddr), a) }
    }
    pub static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b) }
    }
    pub static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c) }
    }
    pub static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d) }
    }
    pub static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e) }
    }
    pub static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, g) }
    }

    private static fun tyOfHi(_ ct: Span<u64>, _ id: u32) -> u64 {
        if id >= 30 && id <= 39 { return ct[6] }
        if (id >= 23 && id <= 27) || (id >= 41 && id <= 43) { return ct[7] }
        if id == 40 { return ct[32] }
        id == 28 ? ct[2] : (id == 29 ? ct[3] : ct[5])
    }

    pub static fun tyOf(_ ct: Span<u64>, _ id: u32) -> u64 {
        if id >= 23 { return PureCapiNames.tyOfHi(ct, id) }
        switch id {
            case 14 { ct[4] }
            case 15 { ct[5] }
            case 16, 17 { ct[23] }
            case 18 { ct[24] }
            case 19 { ct[25] }
            case 20 { ct[26] }
            case 21 { ct[27] }
            case 22 { ct[28] }
            default { id <= 13 ? ct[id as usize] : ct[5] }
        }
    }

    pub static fun copyTok(_ src: Span<u8>, _ toks: Span<u64>, ti: u32, out: inout Span<u8>, at pos: usize) -> usize {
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

    pub static fun synthSimd4Name(_ nameTok: u32) -> Str {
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

    pub static fun synthSimd2ExtName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FFA0 { "Simd2__blamka" }
            case 0xFFFF_FFA1 { "Simd2__xar" }
            case 0xFFFF_FFA2 { "Simd2__eor3" }
            case 0xFFFF_FFA3 { "Simd2__reduce_xor" }
            case 0xFFFF_FFA8 { "Simd2__reduce_add" }
            case 0xFFFF_FFA4 { "Simd2__swap" }
            case 0xFFFF_FFA5 { "Simd2__blend_hl" }
            case 0xFFFF_FFA6 { "Simd2__zip_lo" }
            default { "Simd2__zip_hi" }
        }
    }

    pub static fun synthSimd2Name(_ nameTok: u32) -> Str {
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFA8 {
            return PureCapiNames.synthSimd2ExtName(nameTok)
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

    pub static fun synthSimd16ExtName(_ nameTok: u32) -> Str {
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

    pub static fun synthModernSpellingName(_ nameTok: u32) -> Str {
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

    pub static fun synthAtomicName(_ nameTok: u32) -> Str {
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

    private static fun synthMisc4xName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FF40 { "__al_noop_fn" }
            case 0xFFFF_FF41 { "ConstantTime__beginTimingSafe" }
            case 0xFFFF_FF42 { "ConstantTime__endTimingSafe" }
            case 0xFFFF_FF43 { "HeapBuf__munmap" }
            case 0xFFFF_FF44 { "HeapBuf__munmap_u64" }
            case 0xFFFF_FF45 { "__al_str_eq" }
            case 0xFFFF_FF46 { "__al_bytes_eq" }
            case 0xFFFF_FF47 { "UnsafeRawBuffer__pointerToU64" }
            case 0xFFFF_FF48 { "__al_interp_new" }
            case 0xFFFF_FF49 { "__al_interp_bytes" }
            case 0xFFFF_FF4A { "__al_interp_cstr" }
            case 0xFFFF_FF4B { "__al_interp_i64" }
            case 0xFFFF_FF4C { "__al_interp_u64" }
            case 0xFFFF_FF4D { "__al_interp_f64" }
            case 0xFFFF_FF4E { "__al_interp_bool" }
            default { "__al_interp_f64_fixed" }
        }
    }

    /// Writes `__al_async_<id>\0` into `out[0...]`.
    pub static fun formatAsyncName(asyncId: u32, out: inout Span<u8>) {
        let p: usize = PureFS.copyStr("__al_async_", &out, at: 0)
        var pos: usize = p > 0 ? (p -% 1) : 0
        var rev = Span<u8>(stack: 16)
        var v: u32 = asyncId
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
            if pos +% i < out.count { out[pos +% i] = rev[n -% 1 -% i] }
        }
        if pos +% n < out.count { out[pos +% n] = 0 }
    }

    private static fun synthWideAndSyncName(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FF37 { "__al_uadd_sat_i128" }
            case 0xFFFF_FF38 { "__al_usub_sat_i128" }
            case 0xFFFF_FF39 { "__al_sadd_sat_i128" }
            case 0xFFFF_FF3A { "__al_ssub_sat_i128" }
            case 0xFFFF_FF3B { "__al_umul_sat_i128" }
            case 0xFFFF_FF3C { "__al_smul_sat_i128" }
            case 0xFFFF_FF3D { "os_unfair_lock_lock" }
            case 0xFFFF_FF3E { "os_unfair_lock_unlock" }
            default { "__al_tg_run" }
        }
    }

    private static fun synthAsyncName(_ nameTok: u32) -> Str {
        if nameTok >= 0xFFFF_FF37 { return PureCapiNames.synthWideAndSyncName(nameTok) }
        switch nameTok {
            case 0xFFFF_FF30 { "__al_async_alloc" }
            case 0xFFFF_FF31 { "__al_async_spawn" }
            case 0xFFFF_FF32 { "__al_async_join" }
            case 0xFFFF_FF33 { "__al_async_span" }
            case 0xFFFF_FF34 { "__al_async_drop" }
            case 0xFFFF_FF35 { "__al_cls_set" }
            default { "__al_cls_get" }
        }
    }

    private static fun synthSimd4F32Name(_ nameTok: u32) -> Str {
        switch nameTok {
            case 0xFFFF_FF20 { "Simd4F32__make" }
            case 0xFFFF_FF21 { "Simd4F32__splat" }
            case 0xFFFF_FF22 { "Simd4F32__load" }
            case 0xFFFF_FF23 { "Simd4F32__fma" }
            case 0xFFFF_FF24 { "Simd4F32__store" }
            case 0xFFFF_FF25 { "Simd4F32__lane" }
            case 0xFFFF_FF26 { "Simd4F32__reduce_add" }
            case 0xFFFF_FF27 { "Simd4F32__add" }
            case 0xFFFF_FF28 { "Simd4F32__sub" }
            default { "Simd4F32__mul" }
        }
    }

    private static fun synthSimd4ExtName(_ nameTok: u32) -> Str {
        if nameTok >= 0xFFFF_FF20 { return PureCapiNames.synthSimd4F32Name(nameTok) }
        switch nameTok {
            case 0xFFFF_FF10 { "Simd4__lane" }
            case 0xFFFF_FF11 { "Simd4__min" }
            case 0xFFFF_FF12 { "Simd4__max" }
            case 0xFFFF_FF13 { "Simd4__reduce_add" }
            case 0xFFFF_FF14 { "Simd4__sub" }
            default { "Simd4__mul" }
        }
    }

    pub static fun synthModernOrAtomicName(_ nameTok: u32) -> Str {
        if nameTok <= 0xFFFF_FF2F { return PureCapiNames.synthSimd4ExtName(nameTok) }
        if nameTok <= 0xFFFF_FF3F { return PureCapiNames.synthAsyncName(nameTok) }
        if nameTok <= 0xFFFF_FF4F { return PureCapiNames.synthMisc4xName(nameTok) }
        if nameTok <= 0xFFFF_FF59 { return PureCapiNames.synthAtomicName(nameTok) }
        if nameTok <= 0xFFFF_FF6F { return PureCapiNames.synthModernSpellingName(nameTok) }
        if nameTok == 0xFFFF_FF95 { return "UnsafeRawBuffer__trap" }
        if nameTok == 0xFFFF_FF96 { return "ConstantTime__select_u8" }
        if nameTok == 0xFFFF_FF97 { return "ConstantTime__select_u32" }
        if nameTok == 0xFFFF_FF98 { return "ConstantTime__select_u64" }
        nameTok == 0xFFFF_FF99 ? "UnsafeRawBuffer__u64ToPointer" : (nameTok == 0xFFFF_FF9A ? "ConstantTime__wipe_bytes" : "")
    }

    pub static fun synthHeapName(_ nameTok: u32) -> Str {
        if nameTok <= 0xFFFF_FF9A {
            return PureCapiNames.synthModernOrAtomicName(nameTok)
        }
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFB9 {
            return PureCapiNames.synthSimd2Name(nameTok)
        }
        if nameTok >= 0xFFFF_FFC0 && nameTok <= 0xFFFF_FFCE {
            return PureCapiNames.synthSimd16ExtName(nameTok)
        }
        if nameTok >= 0xFFFF_FFD0 && nameTok <= 0xFFFF_FFDC {
            return PureCapiNames.synthSimd4Name(nameTok)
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

    pub static fun isMainName(_ out: Span<u8>, len: usize) -> bool {
        len == 4 && out[0] == 109 && out[1] == 97 && out[2] == 105 && out[3] == 110
    }

    pub static fun copyInitTag(_ prefix: Str, d: u32, p: usize, out: inout Span<u8>) -> bool {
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

    pub static fun copyInitHash(_ tag: u32, p: usize, out: inout Span<u8>) -> bool {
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

    private static fun copySpecialSynthMember(nameTok: u32, p: usize, out: inout Span<u8>) -> bool {
        switch nameTok {
            case 0xFFFF_FFDD { let _c: usize = PureFS.copyStr("init", &out, at: p) }
            case 0xFFFF_FF97 { let _c: usize = PureFS.copyStr("fromIntegerLiteral", &out, at: p) }
            case 0xFFFF_FF98 { let _c: usize = PureFS.copyStr("fromArrayLiteral", &out, at: p) }
            case 0xFFFF_FF9B { let _c: usize = PureFS.copyStr("release", &out, at: p) }
            case 0xFFFF_FF9C { let _c: usize = PureFS.copyStr("subscript_get", &out, at: p) }
            case 0xFFFF_FF9D { let _c: usize = PureFS.copyStr("subscript_set", &out, at: p) }
            default { return false }
        }
        true
    }

    pub static fun copySyntheticMemberName(nameTok: u32, p: usize, out: inout Span<u8>) -> bool {
        if nameTok >= 0xFFFF_E000 && nameTok <= 0xFFFF_EFFF { return PureCapiNames.copyInitHash(nameTok & 0x0FFF, p: p, &out) }
        if nameTok >= 0xFFFF_FF80 && nameTok <= 0xFFFF_FF8F { return PureCapiNames.copyInitTag("init_", d: nameTok -% 0xFFFF_FF80, p: p, &out) }
        if nameTok >= 0xFFFF_FF91 && nameTok <= 0xFFFF_FF96 {
            let _co: usize = PureFS.copyStr("op_0", &out, at: p)
            if p +% 3 < out.count { out[p +% 3] = (48 +% (nameTok -% 0xFFFF_FF90)) as u8 }
            return true
        }
        PureCapiNames.copySpecialSynthMember(nameTok: nameTok, p: p, &out)
    }

    pub static fun copyOverloadName(
        _ src: Span<u8>, _ toks: Span<u64>, nameTok: u32, pIn: usize, out: inout Span<u8>
    ) {
        let ovTag: u32 = nameTok >> 20
        let p: usize = PureCapiNames.copyTok(src, toks, ti: nameTok & 0xFFFFF, &out, at: pIn)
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

    private static fun buildSynthFnName(flags: u32, testId: u32, ownerTok: u32, nameTok: u32, out: inout Span<u8>) -> bool {
        if (flags & 16) != 0 {
            PureCapiNames.formatAsyncName(asyncId: testId, &out)
            return true
        }
        if (flags & 2) != 0 {
            PureCapiRt.formatTestName(testId: testId, &out)
            return true
        }
        if ownerTok == 0xFFFF_FFDD {
            PureCapiNames.formatAsyncName(asyncId: nameTok, &out)
            return true
        }
        if ownerTok == 0xFFFF_FFDF {
            let _c: usize = PureFS.copyStr(PureCapiNames.synthHeapName(nameTok), &out, at: 0)
            return true
        }
        false
    }

    private static fun copyOwnerPrefix(_ src: Span<u8>, _ toks: Span<u64>, ownerTok: u32, out: inout Span<u8>) -> usize {
        if ownerTok == 0xFFFF_FE01 || ownerTok == 0xFFFF_FE02 {
            let end: usize = PureFS.copyStr(ownerTok == 0xFFFF_FE01 ? "Array__" : "Dictionary__", &out, at: 0)
            return end > 0 ? (end -% 1) : 0
        }
        if ownerTok == 0xFFFF_FFFF { return 0 }
        let p: usize = PureCapiNames.copyTok(src, toks, ti: ownerTok & 0xFFFF, &out, at: 0)
        if p +% 2 < out.count {
            out[p] = 95
            out[p +% 1] = 95
            var pos: usize = p +% 2
            let argTok: u32 = ownerTok >> 16
            if argTok != 0 {
                pos = PureCapiNames.copyTok(src, toks, ti: argTok -% 1, &out, at: pos)
                if pos +% 2 < out.count {
                    out[pos] = 95
                    out[pos +% 1] = 95
                    pos = pos +% 2
                }
            }
            return pos
        }
        p
    }

    pub static fun buildFnName(
        _ src: Span<u8>, _ toks: Span<u64>, flags: u32, testId: u32, ownerTok: u32, nameTok: u32, renameMain: bool, out: inout Span<u8>
    ) {
        if PureCapiNames.buildSynthFnName(flags: flags, testId: testId, ownerTok: ownerTok, nameTok: nameTok, &out) {
            return
        }
        var p: usize = PureCapiNames.copyOwnerPrefix(src, toks, ownerTok: ownerTok, &out)
        if PureCapiNames.copySyntheticMemberName(nameTok: nameTok, p: p, &out) {
            return
        }
        if nameTok < 0xFFFF_0000 && (nameTok >> 20) != 0 {
            PureCapiNames.copyOverloadName(src, toks, nameTok: nameTok, pIn: p, &out)
            return
        }
        p = PureCapiNames.copyTok(src, toks, ti: nameTok, &out, at: p)
        if p < out.count {
            out[p] = 0
        }
        if renameMain && ownerTok == 0xFFFF_FFFF && PureCapiNames.isMainName(out, len: p) {
            let _c: usize = PureFS.copyStr("__al_jit_user_main", &out, at: 0)
        }
    }
}
