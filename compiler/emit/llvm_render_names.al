/// Isolated Serializer (`LlvmRender`) for Strongly-Typed `LlvmBuilder` IR Streams (SH11).
///
/// The ONLY place in the pure-`al` LLVM backend that writes textual LLVM IR: walks a validated,
/// type-checked `ir: Span<u64>` instruction stream produced by `LlvmBuilder` and serializes it
/// cleanly to standard LLVM IR text (`.ll`) — swappable 1:1 with `libLLVM-C` / binary bitcode!
mod compiler.emit.llvm_render_names

use compiler.abi.wire
use compiler.emit.c11_buf
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.string_decode
use compiler.parser.cursor

/// Pure serializer from validated `LlvmOp`/`LlvmTy` instructions to LLVM IR text.
pub struct LlvmRenderNames {
    pub static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 { return }
        var pos = cur[0] as usize
        let cap: usize = out.count
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
            if b == 0 { break }
            if pos < cap {
                out[pos] = b
                pos = pos +% 1
            }
            i = i +% 1
        }
        cur[0] = pos as u32
    }

    pub static fun putU64(out: inout Span<u8>, cur: inout Span<u32>, _ v: u64) {
        if v < 1000 {
            C11Buf.putU32(&out, &cur, v as u32)
            return
        }
        var buf = Span<u8>(stack: 24)
        var n: usize = 0
        var x: u64 = v
        for x > 0 limit 24 {
            if n < buf.count {
                buf[n] = (48 +% (x % 10)) as u8
                n = n +% 1
            }
            x = x / 10
        }
        for i in 0..n {
            C11Buf.putB(&out, &cur, buf[n -% 1 -% i])
        }
    }

    pub static fun putRegister(out: inout Span<u8>, cur: inout Span<u32>, _ r: u32) {
        if r >= 0xC000 {
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        if r >= 0x8000 {
            C11Buf.putW(&out, &cur, 0x7025, len: 2)
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        C11Buf.putW(&out, &cur, 0x7625, len: 2)
        C11Buf.putU32(&out, &cur, r)
    }

    pub static fun putLabel(out: inout Span<u8>, cur: inout Span<u32>, _ l: u32) {
        if l == 0xFFFF_FFFF {
            C11Buf.putW(&out, &cur, 0x7972746E65, len: 5)
            return
        }
        C11Buf.putB(&out, &cur, 76)
        C11Buf.putU32(&out, &cur, l)
    }

    /// Serializes a nominal `LlvmTy` to its exact LLVM IR type spelling via SWAR `put_w`.
    pub static fun putType(out: inout Span<u8>, cur: inout Span<u32>, _ ty: LlvmTy) {
        if ty.id >= 30 && ty.id <= 39 {
            C11Buf.putW(&out, &cur, 0x727470, len: 3)
            return
        }
        switch ty.id {
            case 0 { C11Buf.putW(&out, &cur, 0x64696F76, len: 4) } // void
            case 1 { C11Buf.putW(&out, &cur, 0x3169, len: 2) } // i1
            case 2, 28 { C11Buf.putW(&out, &cur, 0x3869, len: 2) } // i8
            case 3, 29 { C11Buf.putW(&out, &cur, 0x363169, len: 3) } // i16
            case 4, 14 { C11Buf.putW(&out, &cur, 0x323369, len: 3) } // i32
            case 5, 15 { C11Buf.putW(&out, &cur, 0x343669, len: 3) } // i64
            case 6 { C11Buf.putW(&out, &cur, 0x727470, len: 3) } // ptr
            case 7, 8, 9, 23, 24, 25, 26, 27, 41, 42, 43 { C11Buf.putW(&out, &cur, 0x6E6170735F6C6125, len: 8) } // %al_span
            case 10 { C11Buf.putW(&out, &cur, 0x79546D766C4C25, len: 7) } // %LlvmTy
            case 11 { C11Buf.putW(&out, &cur, 0x704F6D766C4C25, len: 7) } // %LlvmOp
            case 12 { C11Buf.putW(&out, &cur, 0x6C61566D766C4C25, len: 8) } // %LlvmVal
            case 13 { C11Buf.putW(&out, &cur, 0x6A626F5F6C6125, len: 7) } // %al_obj
            case 16, 17 { C11Buf.putW(&out, &cur, 0x38323169, len: 4) } // i128
            case 18 { C11Buf.putW(&out, &cur, 0x74616F6C66, len: 5) } // float
            case 19 { C11Buf.putW(&out, &cur, 0x656C62756F64, len: 6) } // double
            case 20 { LlvmRenderNames.putS("<16 x i8>", &out, &cur) }
            case 21 { LlvmRenderNames.putS("<4 x i32>", &out, &cur) }
            case 22 { LlvmRenderNames.putS("<2 x i64>", &out, &cur) }
            case 40 { LlvmRenderNames.putS("<4 x float>", &out, &cur) }
            default { C11Buf.putW(&out, &cur, 0x343669, len: 3) }
        }
    }

    /// Emits the module header (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`, error globals, `llvm.memset`, `UnsafeRawBuffer`, `HeapBuf`).
    pub static fun emitModuleHeader(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtHeader.emit(&out, &cur)
    }

    pub static fun countStringBytes(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> usize {
        (ti as usize) < tokens.count ? StringDecode.decodedLength(src, tokens[ti as usize]) : 0
    }

    private static fun emitIrRawByte(_ b: u8, out: inout Span<u8>, cur: inout Span<u32>) {
        if b < 32 || b >= 127 || b == 34 || b == 92 {
            let hi: u8 = b >> 4
            let lo: u8 = b & 15
            C11Buf.putB(&out, &cur, 92)
            C11Buf.putB(&out, &cur, (hi < 10 ? (48 +% hi) : (55 +% hi)) as u8)
            C11Buf.putB(&out, &cur, (lo < 10 ? (48 +% lo) : (55 +% lo)) as u8)
            return
        }
        C11Buf.putB(&out, &cur, b)
    }

    /// Emits global `@.str.<id>` definitions for any `LlvmOp.str_lit()` instructions in `ir`.
    pub static fun renderStringGlobals(_ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, instructionCount: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        for k in 0..instructionCount {
            let base: usize = k *% 2
            if base +% 1 >= ir.count { break }
            let w0: u64 = ir[base]
            let opc: u32 = LlvmInstPack.instructionOpcode(w0).code
            if opc != 35 && opc != 45 { continue }
            let ti: u32 = LlvmInstPack.instructionLeft(w0)
            let sid: u32 = LlvmInstPack.instructionRight(w0)
            let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
            let bcnt: usize = StringDecode.decodedLength(src, tok)
            var dec = Span<u8>.allocate(count: bcnt +% 1)
            let _w: usize = StringDecode.decodeInto(src, tok, writeBytes: true, &dec)
            LlvmRenderNames.putS("@.str.", &out, &cur)
            C11Buf.putU32(&out, &cur, sid)
            LlvmRenderNames.putS(" = private unnamed_addr constant [", &out, &cur)
            LlvmRenderNames.putU64(&out, &cur, (bcnt +% 1) as u64)
            LlvmRenderNames.putS(" x i8] c\"", &out, &cur)
            for j in 0..bcnt {
                LlvmRenderNames.emitIrRawByte(dec[j], &out, &cur)
            }
            dec.deallocate()
            LlvmRenderNames.putS("\\00\"\n", &out, &cur)
        }
    }

    pub static fun synthSimd4Name(_ nameToken: u32) -> Str {
        switch nameToken {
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

    pub static fun synthSimd2ExtName(_ nameToken: u32) -> Str {
        switch nameToken {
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

    pub static fun synthSimd2Name(_ nameToken: u32) -> Str {
        if nameToken >= 0xFFFF_FFA0 && nameToken <= 0xFFFF_FFA8 { return LlvmRenderNames.synthSimd2ExtName(nameToken) }
        switch nameToken {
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

    pub static fun synthSimd16ExtName(_ nameToken: u32) -> Str {
        switch nameToken {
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

    pub static fun synthModernSpellingName(_ nameToken: u32) -> Str {
        switch nameToken {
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

    pub static fun synthAtomicName(_ nameToken: u32) -> Str {
        switch nameToken {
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

    private static fun synthMisc4xName(_ nameToken: u32) -> Str {
        switch nameToken {
            case 0xFFFF_FF30 { "__al_async_alloc" }
            case 0xFFFF_FF31 { "__al_async_spawn" }
            case 0xFFFF_FF32 { "__al_async_join" }
            case 0xFFFF_FF33 { "__al_async_span" }
            case 0xFFFF_FF34 { "__al_async_drop" }
            case 0xFFFF_FF35 { "__al_cls_set" }
            case 0xFFFF_FF36 { "__al_cls_get" }
            case 0xFFFF_FF37 { "__al_uadd_sat_i128" }
            case 0xFFFF_FF38 { "__al_usub_sat_i128" }
            case 0xFFFF_FF39 { "__al_sadd_sat_i128" }
            case 0xFFFF_FF3A { "__al_ssub_sat_i128" }
            case 0xFFFF_FF3B { "__al_umul_sat_i128" }
            case 0xFFFF_FF3C { "__al_smul_sat_i128" }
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

    pub static fun synthModernOrAtomicName(_ nameToken: u32) -> Str {
        if nameToken >= 0xFFFF_FF10 && nameToken <= 0xFFFF_FF2F { return LlvmRtHeader.synthSimd4ExtName(nameToken) }
        if nameToken >= 0xFFFF_FF30 && nameToken <= 0xFFFF_FF4F { return LlvmRenderNames.synthMisc4xName(nameToken) }
        if nameToken >= 0xFFFF_FF50 && nameToken <= 0xFFFF_FF59 { return LlvmRenderNames.synthAtomicName(nameToken) }
        if nameToken >= 0xFFFF_FF60 && nameToken <= 0xFFFF_FF6F { return LlvmRenderNames.synthModernSpellingName(nameToken) }
        nameToken == 0xFFFF_FF99 ? "UnsafeRawBuffer__u64ToPointer" : (nameToken == 0xFFFF_FF9A ? "ConstantTime__wipe_bytes" : "")
    }

    pub static fun synthBuiltinName(_ nameToken: u32) -> Str {
        if nameToken <= 0xFFFF_FF9A { return LlvmRenderNames.synthModernOrAtomicName(nameToken) }
        if nameToken >= 0xFFFF_FFA0 && nameToken <= 0xFFFF_FFB9 { return LlvmRenderNames.synthSimd2Name(nameToken) }
        if nameToken >= 0xFFFF_FFC0 && nameToken <= 0xFFFF_FFCE { return LlvmRenderNames.synthSimd16ExtName(nameToken) }
        if nameToken >= 0xFFFF_FFD0 && nameToken <= 0xFFFF_FFDC { return LlvmRenderNames.synthSimd4Name(nameToken) }
        switch nameToken {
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

    private static fun renderSynthSpecialMember(nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        switch nameToken {
            case 0xFFFF_FFDD { LlvmRenderNames.putS("init", &out, &cur) }
            case 0xFFFF_FF97 { LlvmRenderNames.putS("fromIntegerLiteral", &out, &cur) }
            case 0xFFFF_FF98 { LlvmRenderNames.putS("fromArrayLiteral", &out, &cur) }
            case 0xFFFF_FF9B { LlvmRenderNames.putS("release", &out, &cur) }
            case 0xFFFF_FF9C { LlvmRenderNames.putS("subscript_get", &out, &cur) }
            case 0xFFFF_FF9D { LlvmRenderNames.putS("subscript_set", &out, &cur) }
            default { return false }
        }
        true
    }

    pub static fun putCallMemberName(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if nameToken >= 0xFFFF_E000 && nameToken <= 0xFFFF_EFFF {
            LlvmRenderNames.putS("init_h", &out, &cur)
            C11Buf.putU32(&out, &cur, nameToken & 0x0FFF)
        } else if nameToken >= 0xFFFF_FF80 && nameToken <= 0xFFFF_FF8F {
            LlvmRenderNames.putS("init_", &out, &cur)
            C11Buf.putU32(&out, &cur, nameToken -% 0xFFFF_FF80)
        } else if LlvmRenderNames.renderSynthSpecialMember(nameToken: nameToken, &out, &cur) {
            return
        } else if nameToken >= 0xFFFF_FF91 && nameToken <= 0xFFFF_FF96 {
            C11Buf.putW(&out, &cur, 0x5F706F, len: 3)
            C11Buf.putB(&out, &cur, (48 +% (nameToken -% 0xFFFF_FF90)) as u8)
        } else {
            C11Buf.putToken(src, tokens, nameToken, &out, &cur)
        }
    }

    pub static fun putHashedCalleeName(ownerToken: u32, nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 16 {
            return
        }
        let mAddr: u64 = (cur[12] as u64) | ((cur[13] as u64) << 32)
        let bAddr: u64 = (cur[14] as u64) | ((cur[15] as u64) << 32)
        if mAddr == 0 || bAddr == 0 {
            return
        }
        let fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(mAddr), 8192) }
        let fnBuf: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(bAddr), 65_536) }
        let key: u64 = (((ownerToken & 0xFFFF) as u64) | ((nameToken as u64) << 16)) | 0x0001_0000_0000_0000
        var probe: usize = (key as usize) & 4095
        for _ in 0..4096 {
            let slot: usize = probe *% 2
            let k: u64 = fnMap[slot]
            if k == 0 {
                return
            }
            if k == key {
                let off = ((fnMap[slot +% 1] >> 16) & 0xFFFF_FFFF) as usize
                let len = (fnMap[slot +% 1] & 0xFFFF) as usize
                for i in 0..len {
                    if off +% i < fnBuf.count {
                        C11Buf.putB(&out, &cur, fnBuf[off +% i])
                    }
                }
                return
            }
            probe = (probe +% 1) & 4095
        }
    }

    pub static fun renderCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        returnType: LlvmTy, dst: u32, off: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if off +% 2 >= cpool.count {
            return
        }
        let ownerToken: u32 = cpool[off]
        let nameToken: u32 = cpool[off +% 1]
        let argc = cpool[off +% 2] as usize
        LlvmRenderNames.putS("  ", &out, &cur)
        if !LlvmTy.isEquals(returnType, LlvmTy.voidType()) {
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = ", &out, &cur)
        }
        LlvmRenderNames.putS("call ", &out, &cur)
        LlvmRenderNames.putType(&out, &cur, returnType)
        if ownerToken == 0xFFFF_FFDE {
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, nameToken)
        } else {
            LlvmRenderNames.putS(" @", &out, &cur)
            if ownerToken == 0xFFFF_FFDF {
                LlvmRenderNames.putS(LlvmRenderNames.synthBuiltinName(nameToken), &out, &cur)
            } else if (ownerToken & Wire.calleeTagMask()) == Wire.calleeTag() {
                LlvmRenderNames.putHashedCalleeName(ownerToken: ownerToken, nameToken: nameToken, &out, &cur)
            } else {
                if ownerToken != 0xFFFF_FFFF {
                    C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
                    LlvmRenderNames.putS("__", &out, &cur)
                }
                LlvmRenderNames.putCallMemberName(src, tokens, nameToken: nameToken, &out, &cur)
            }
        }
        C11Buf.putB(&out, &cur, 40)
        for i in 0..argc {
            if i > 0 {
                LlvmRenderNames.putS(", ", &out, &cur)
            }
            let slot: usize = off +% 3 +% (i *% 2)
            if slot +% 1 < cpool.count {
                LlvmRenderNames.putType(&out, &cur, LlvmTy.fromIdentifier(cpool[slot +% 1]))
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, cpool[slot])
            }
        }
        LlvmRenderNames.putS(")\n", &out, &cur)
    }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    pub static fun renderStructOps(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        switch op.code {
            case 36 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" undef, i32 ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", 0\n", &out, &cur)
            }
            case 37 {
                LlvmRenderNames.putS("  %st_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue %LlvmVal undef, i32 ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", 0\n  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue %LlvmVal %st_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmRenderNames.putS(", %LlvmTy ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, rhs)
                LlvmRenderNames.putS(", 1\n", &out, &cur)
            }
            case 38 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = extractvalue ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", ", &out, &cur)
                C11Buf.putU32(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 39 {
                LlvmRenderNames.putS("  ret ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" zeroinitializer\n", &out, &cur)
            }
            case 40 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = phi ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" [ ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", %", &out, &cur)
                LlvmRenderNames.putLabel(&out, &cur, (aux & 0xFFFF_FFFF) as u32)
                LlvmRenderNames.putS(" ], [ ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, rhs)
                LlvmRenderNames.putS(", %", &out, &cur)
                LlvmRenderNames.putLabel(&out, &cur, ((aux >> 32) & 0xFFFF_FFFF) as u32)
                LlvmRenderNames.putS(" ]\n", &out, &cur)
            }
            default { LlvmObjRender.renderObjectOrError(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur) }
        }
    }

}
