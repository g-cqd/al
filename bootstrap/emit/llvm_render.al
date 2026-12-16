// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Isolated Serializer (`LlvmRender`) for Strongly-Typed `LlvmBuilder` IR Streams (SH11).
///
/// The ONLY place in the pure-`al` LLVM backend that writes textual LLVM IR: walks a validated,
/// type-checked `ir: Span<u64>` instruction stream produced by `LlvmBuilder` and serializes it
/// cleanly to standard LLVM IR text (`.ll`) — swappable 1:1 with `libLLVM-C` / binary bitcode!
mod bootstrap.emit.llvm_render

use bootstrap.parser.cursor
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_rt_hdr

/// Pure serializer from validated `LlvmOp`/`LlvmTy` instructions to LLVM IR text.
pub struct LlvmRender {
    private fun putS(_ s: Str, mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.count == 0 { return }
        var pos: usize = cur[0] as usize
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

    private fun putU64(mut out: Span<u8>, mut cur: Span<u32>, _ v: u64) {
        if v < 1000 {
            C11Buf.putU32(mut out, mut cur, v as u32)
            return
        }
        var buf: Span<u8> = Span<u8>(stack: 24)
        var n: usize = 0
        var x: u64 = v
        for x > 0 limit 24 {
            if n < buf.count {
                buf[n] = (48 +% (x % 10)) as u8
                n = n +% 1
            }
            x = x / 10
        }
        for i in 0..n { C11Buf.putB(mut out, mut cur, buf[n -% 1 -% i]) }
    }

    private fun putRegister(mut out: Span<u8>, mut cur: Span<u32>, _ r: u32) {
        if r >= 0xC000 {
            C11Buf.putU32(mut out, mut cur, r & 0x3FFF)
            return
        }
        if r >= 0x8000 {
            C11Buf.putW(mut out, mut cur, 0x7025, len: 2)
            C11Buf.putU32(mut out, mut cur, r & 0x3FFF)
            return
        }
        C11Buf.putW(mut out, mut cur, 0x7625, len: 2)
        C11Buf.putU32(mut out, mut cur, r)
    }

    private fun putLabel(mut out: Span<u8>, mut cur: Span<u32>, _ l: u32) {
        if l == 0xFFFF_FFFF {
            C11Buf.putW(mut out, mut cur, 0x7972746E65, len: 5)
            return
        }
        C11Buf.putB(mut out, mut cur, 76)
        C11Buf.putU32(mut out, mut cur, l)
    }

    /// Serializes a nominal `LlvmTy` to its exact LLVM IR type spelling via SWAR `put_w`.
    pub fun putType(mut out: Span<u8>, mut cur: Span<u32>, _ ty: LlvmTy) {
        switch ty.id {
            case 0 { C11Buf.putW(mut out, mut cur, 0x64696F76, len: 4) }             // void
            case 1 { C11Buf.putW(mut out, mut cur, 0x3169, len: 2) }                 // i1
            case 2 { C11Buf.putW(mut out, mut cur, 0x3869, len: 2) }                 // i8
            case 3 { C11Buf.putW(mut out, mut cur, 0x363169, len: 3) }               // i16
            case 4, 14 { C11Buf.putW(mut out, mut cur, 0x323369, len: 3) }           // i32
            case 5, 15 { C11Buf.putW(mut out, mut cur, 0x343669, len: 3) }           // i64
            case 6 { C11Buf.putW(mut out, mut cur, 0x727470, len: 3) }               // ptr
            case 7, 8, 9, 23, 24 { C11Buf.putW(mut out, mut cur, 0x6E6170735F6C6125, len: 8) } // %al_span
            case 10 { C11Buf.putW(mut out, mut cur, 0x79546D766C4C25, len: 7) }      // %LlvmTy
            case 11 { C11Buf.putW(mut out, mut cur, 0x704F6D766C4C25, len: 7) }      // %LlvmOp
            case 12 { C11Buf.putW(mut out, mut cur, 0x6C61566D766C4C25, len: 8) }    // %LlvmVal
            case 13 { C11Buf.putW(mut out, mut cur, 0x6A626F5F6C6125, len: 7) }      // %al_obj
            case 16, 17 { C11Buf.putW(mut out, mut cur, 0x38323169, len: 4) }        // i128
            case 18 { C11Buf.putW(mut out, mut cur, 0x74616F6C66, len: 5) }          // float
            case 19 { C11Buf.putW(mut out, mut cur, 0x656C62756F64, len: 6) }        // double
            case 20 { LlvmRender.putS("<16 x i8>", mut out, mut cur) }
            case 21 { LlvmRender.putS("<4 x i32>", mut out, mut cur) }
            case 22 { LlvmRender.putS("<2 x i64>", mut out, mut cur) }
            default { C11Buf.putW(mut out, mut cur, 0x343669, len: 3) }
        }
    }

    /// Emits the module header (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`, error globals, `llvm.memset`, `UnsafeRawBuffer`, `HeapBuf`).
    pub fun emitModuleHeader(mut out: Span<u8>, mut cur: Span<u32>) {
        LlvmRtHeader.emit(mut out, mut cur)
    }

    private fun countStringBytes(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> usize {
        let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
        let off: usize = tokenOffset(tok) +% 1
        let rawLength: usize = tokenLength(tok) >= 2 ? (tokenLength(tok) -% 2) : 0
        var cnt: usize = 0
        var i: usize = 0
        for i < rawLength limit rawLength {
            if off +% i < src.count && src[off +% i] == 92 && i +% 1 < rawLength { i = i +% 2 } else { i = i +% 1 }
            cnt = cnt +% 1
        }
        cnt
    }

    private fun emitEscapedByte(_ nb: u8, mut out: Span<u8>, mut cur: Span<u32>) {
        switch nb {
            case 110 { LlvmRender.putS("\\0A", mut out, mut cur) }
            case 34  { LlvmRender.putS("\\22", mut out, mut cur) }
            case 92  { LlvmRender.putS("\\5C", mut out, mut cur) }
            default  { C11Buf.putB(mut out, mut cur, nb) }
        }
    }

    /// Emits global `@.str.<id>` definitions for any `LlvmOp.str_lit()` instructions in `ir`.
    pub fun renderStringGlobals(_ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, instructionCount: usize, mut out: Span<u8>, mut cur: Span<u32>) {
        for k in 0..instructionCount {
            let base: usize = k *% 2
            if base +% 1 >= ir.count { break }
            let w0: u64 = ir[base]
            let opc: u32 = LlvmInstPack.instructionOpcode(w0).code
            if opc != 35 && opc != 45 { continue }
            let ti: u32 = LlvmInstPack.instructionLeft(w0)
            let sid: u32 = LlvmInstPack.instructionRight(w0)
            let bcnt: usize = LlvmRender.countStringBytes(src, tokens, ti)
            let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
            let off: usize = tokenOffset(tok) +% 1
            let rawLength: usize = tokenLength(tok) >= 2 ? (tokenLength(tok) -% 2) : 0
            LlvmRender.putS("@.str.", mut out, mut cur)
            C11Buf.putU32(mut out, mut cur, sid)
            LlvmRender.putS(" = private unnamed_addr constant [", mut out, mut cur)
            LlvmRender.putU64(mut out, mut cur, (bcnt +% 1) as u64)
            LlvmRender.putS(" x i8] c\"", mut out, mut cur)
            var j: usize = 0
            for j < rawLength limit rawLength {
                if off +% j >= src.count { break }
                if src[off +% j] == 92 && j +% 1 < rawLength {
                    LlvmRender.emitEscapedByte(src[off +% j +% 1], mut out, mut cur)
                    j = j +% 2
                } else { C11Buf.putB(mut out, mut cur, src[off +% j])
                j = j +% 1 }
            }
            LlvmRender.putS("\\00\"\n", mut out, mut cur)
        }
    }

    private fun renderSignedOp(_ code: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        switch code {
            case 47 { LlvmRender.putS("sdiv ", mut out, mut cur) }
            case 48 { LlvmRender.putS("srem ", mut out, mut cur) }
            case 49 { LlvmRender.putS("ashr ", mut out, mut cur) }
            case 50 { LlvmRender.putS("icmp slt ", mut out, mut cur) }
            case 51 { LlvmRender.putS("icmp sle ", mut out, mut cur) }
            case 52 { LlvmRender.putS("icmp sgt ", mut out, mut cur) }
            default { LlvmRender.putS("icmp sge ", mut out, mut cur) }
        }
    }

    private fun renderBinaryOrCmp(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        LlvmRender.putS("  ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, dst)
        LlvmRender.putS(" = ", mut out, mut cur)
        if op.code >= 47 { LlvmRender.renderSignedOp(op.code, mut out, mut cur) }
        else {
            switch op.code {
                case 5 { LlvmRender.putS("add ", mut out, mut cur) }
                case 6 { LlvmRender.putS("sub ", mut out, mut cur) }
                case 7 { LlvmRender.putS("mul ", mut out, mut cur) }
                case 8 { LlvmRender.putS("udiv ", mut out, mut cur) }
                case 9 { LlvmRender.putS("urem ", mut out, mut cur) }
                case 10 { LlvmRender.putS("and ", mut out, mut cur) }
                case 11 { LlvmRender.putS("or ", mut out, mut cur) }
                case 12 { LlvmRender.putS("xor ", mut out, mut cur) }
                case 13 { LlvmRender.putS("shl ", mut out, mut cur) }
                case 14 { LlvmRender.putS("lshr ", mut out, mut cur) }
                case 15 { LlvmRender.putS("icmp eq ", mut out, mut cur) }
                case 16 { LlvmRender.putS("icmp ne ", mut out, mut cur) }
                case 17 { LlvmRender.putS("icmp ult ", mut out, mut cur) }
                case 18 { LlvmRender.putS("icmp ule ", mut out, mut cur) }
                case 19 { LlvmRender.putS("icmp ugt ", mut out, mut cur) }
                default { LlvmRender.putS("icmp uge ", mut out, mut cur) }
            }
        }
        LlvmRender.putType(mut out, mut cur, ty)
        C11Buf.putB(mut out, mut cur, 32)
        LlvmRender.putRegister(mut out, mut cur, lhs)
        LlvmRender.putS(", ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, rhs)
        C11Buf.putB(mut out, mut cur, 10)
    }

    private fun renderStackSpan(_ spanType: LlvmTy, dst: u32, count: u64, mut out: Span<u8>, mut cur: Span<u32>) {
        let elem: LlvmTy = LlvmTy.spanElement(spanType)
        let bytes: u64 = count *% LlvmTy.spanElementBytes(spanType)
        LlvmRender.putS("  %sa_", mut out, mut cur)
        C11Buf.putU32(mut out, mut cur, dst)
        LlvmRender.putS(" = alloca [", mut out, mut cur)
        LlvmRender.putU64(mut out, mut cur, count)
        LlvmRender.putS(" x ", mut out, mut cur)
        LlvmRender.putType(mut out, mut cur, elem)
        LlvmRender.putS("]\n  call void @llvm.memset.p0.i64(ptr %sa_", mut out, mut cur)
        C11Buf.putU32(mut out, mut cur, dst)
        LlvmRender.putS(", i8 0, i64 ", mut out, mut cur)
        LlvmRender.putU64(mut out, mut cur, bytes)
        LlvmRender.putS(", i1 false)\n  %sp_", mut out, mut cur)
        C11Buf.putU32(mut out, mut cur, dst)
        LlvmRender.putS(" = insertvalue %al_span undef, ptr %sa_", mut out, mut cur)
        C11Buf.putU32(mut out, mut cur, dst)
        LlvmRender.putS(", 0\n  ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, dst)
        LlvmRender.putS(" = insertvalue %al_span %sp_", mut out, mut cur)
        C11Buf.putU32(mut out, mut cur, dst)
        LlvmRender.putS(", i64 ", mut out, mut cur)
        LlvmRender.putU64(mut out, mut cur, count)
        LlvmRender.putS(", 1\n", mut out, mut cur)
    }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private fun renderMemoryOrCast(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        switch op.code {
            case 1 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = add ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(" 0, ", mut out, mut cur)
                LlvmRender.putU64(mut out, mut cur, aux)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 2 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = alloca ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 33 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = alloca ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS("\n  store ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(" %p", mut out, mut cur)
                C11Buf.putU32(mut out, mut cur, lhs)
                LlvmRender.putS(", ptr ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 3 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = load ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(", ptr ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 4 {
                LlvmRender.putS("  store ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", ptr ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, rhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 21, 22, 54 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(op.code == 21 ? " = zext " : (op.code == 54 ? " = sext " : " = trunc "), mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, LlvmTy.fromIdentifier((aux & 0xFF) as u32))
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(" to ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 23 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = select i1 ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, aux as u32)
                LlvmRender.putS(", ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, rhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            default {}
        }
    }

    private fun synthSimd4Name(_ nameToken: u32) -> Str {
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

    private fun synthSimd2ExtName(_ nameToken: u32) -> Str {
        switch nameToken {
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

    private fun synthSimd2Name(_ nameToken: u32) -> Str {
        if nameToken >= 0xFFFF_FFA0 && nameToken <= 0xFFFF_FFA7 { return LlvmRender.synthSimd2ExtName(nameToken) }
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

    private fun synthSimd16ExtName(_ nameToken: u32) -> Str {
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

    private fun synthModernSpellingName(_ nameToken: u32) -> Str {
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

    private fun synthAtomicName(_ nameToken: u32) -> Str {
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

    private fun synthModernOrAtomicName(_ nameToken: u32) -> Str {
        if nameToken == 0xFFFF_FF40 { return "__al_noop_fn" }
        if nameToken >= 0xFFFF_FF50 && nameToken <= 0xFFFF_FF59 { return LlvmRender.synthAtomicName(nameToken) }
        if nameToken >= 0xFFFF_FF60 && nameToken <= 0xFFFF_FF6F { return LlvmRender.synthModernSpellingName(nameToken) }
        if nameToken == 0xFFFF_FF99 { return "UnsafeRawBuffer__u64ToPointer" }
        nameToken == 0xFFFF_FF9A ? "ConstantTime__wipe_bytes" : ""
    }

    private fun synthBuiltinName(_ nameToken: u32) -> Str {
        if nameToken <= 0xFFFF_FF9A { return LlvmRender.synthModernOrAtomicName(nameToken) }
        if nameToken >= 0xFFFF_FFA0 && nameToken <= 0xFFFF_FFB9 { return LlvmRender.synthSimd2Name(nameToken) }
        if nameToken >= 0xFFFF_FFC0 && nameToken <= 0xFFFF_FFCE { return LlvmRender.synthSimd16ExtName(nameToken) }
        if nameToken >= 0xFFFF_FFD0 && nameToken <= 0xFFFF_FFDC { return LlvmRender.synthSimd4Name(nameToken) }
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

    private fun putCallMemberName(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        if nameToken >= 0xFFFF_E000 && nameToken <= 0xFFFF_EFFF {
            LlvmRender.putS("init_h", mut out, mut cur)
            C11Buf.putU32(mut out, mut cur, nameToken & 0x0FFF)
        } else if nameToken >= 0xFFFF_FF80 && nameToken <= 0xFFFF_FF8F {
            LlvmRender.putS("init_", mut out, mut cur)
            C11Buf.putU32(mut out, mut cur, nameToken -% 0xFFFF_FF80)
        } else if nameToken == 0xFFFF_FFDD { LlvmRender.putS("init", mut out, mut cur) }
        else if nameToken == 0xFFFF_FF97 { LlvmRender.putS("fromIntegerLiteral", mut out, mut cur) }
        else if nameToken == 0xFFFF_FF98 { LlvmRender.putS("fromArrayLiteral", mut out, mut cur) }
        else if nameToken >= 0xFFFF_FF91 && nameToken <= 0xFFFF_FF96 {
            C11Buf.putW(mut out, mut cur, 0x5F706F, len: 3)
            C11Buf.putB(mut out, mut cur, (48 +% (nameToken -% 0xFFFF_FF90)) as u8)
        } else { C11Buf.putToken(src, tokens, nameToken, mut out, mut cur) }
    }

    private fun putHashedCalleeName(ownerToken: u32, nameToken: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.count < 16 { return }
        let mAddr: u64 = (cur[12] as u64) | ((cur[13] as u64) << 32)
        let bAddr: u64 = (cur[14] as u64) | ((cur[15] as u64) << 32)
        if mAddr == 0 || bAddr == 0 { return }
        let fnMap: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(mAddr), 8192) }
        let fnBuf: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(bAddr), 65_536) }
        let key: u64 = (((ownerToken & 0xFFFF) as u64) | ((nameToken as u64) << 16)) | 0x0001_0000_0000_0000
        var probe: usize = (key as usize) & 4095
        for _ in 0..4096 {
            let slot: usize = probe *% 2
            let k: u64 = fnMap[slot]
            if k == 0 { return }
            if k == key {
                let off: usize = ((fnMap[slot +% 1] >> 16) & 0xFFFF_FFFF) as usize
                let len: usize = (fnMap[slot +% 1] & 0xFFFF) as usize
                for i in 0..len { if off +% i < fnBuf.count { C11Buf.putB(mut out, mut cur, fnBuf[off +% i]) } }
                return
            }
            probe = (probe +% 1) & 4095
        }
    }

    private fun renderCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        returnType: LlvmTy, dst: u32, off: usize, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if off +% 2 >= cpool.count { return }
        let ownerToken: u32 = cpool[off]
        let nameToken: u32 = cpool[off +% 1]
        let argc: usize = cpool[off +% 2] as usize
        LlvmRender.putS("  ", mut out, mut cur)
        if !LlvmTy.isEquals(returnType, LlvmTy.voidType()) {
            LlvmRender.putRegister(mut out, mut cur, dst)
            LlvmRender.putS(" = ", mut out, mut cur)
        }
        LlvmRender.putS("call ", mut out, mut cur)
        LlvmRender.putType(mut out, mut cur, returnType)
        if ownerToken == 0xFFFF_FFDE {
            C11Buf.putB(mut out, mut cur, 32)
            LlvmRender.putRegister(mut out, mut cur, nameToken)
        } else {
            LlvmRender.putS(" @", mut out, mut cur)
            if ownerToken == 0xFFFF_FFDF {
                LlvmRender.putS(LlvmRender.synthBuiltinName(nameToken), mut out, mut cur)
            } else if (ownerToken & 0xFFFF_0000) == 0xFFFE_0000 {
                LlvmRender.putHashedCalleeName(ownerToken: ownerToken, nameToken: nameToken, mut out, mut cur)
            } else {
                if ownerToken != 0xFFFF_FFFF {
                    C11Buf.putToken(src, tokens, ownerToken, mut out, mut cur)
                    LlvmRender.putS("__", mut out, mut cur)
                }
                LlvmRender.putCallMemberName(src, tokens, nameToken: nameToken, mut out, mut cur)
            }
        }
        C11Buf.putB(mut out, mut cur, 40)
        for i in 0..argc {
            if i > 0 { LlvmRender.putS(", ", mut out, mut cur) }
            let slot: usize = off +% 3 +% (i *% 2)
            if slot +% 1 < cpool.count {
                LlvmRender.putType(mut out, mut cur, LlvmTy.fromIdentifier(cpool[slot +% 1]))
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, cpool[slot])
            }
        }
        LlvmRender.putS(")\n", mut out, mut cur)
    }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private fun renderStructOps(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>) {
        switch op.code {
            case 36 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = insertvalue ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(" undef, i32 ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", 0\n", mut out, mut cur)
            }
            case 37 {
                LlvmRender.putS("  %st_", mut out, mut cur)
                C11Buf.putU32(mut out, mut cur, dst)
                LlvmRender.putS(" = insertvalue %LlvmVal undef, i32 ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", 0\n  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = insertvalue %LlvmVal %st_", mut out, mut cur)
                C11Buf.putU32(mut out, mut cur, dst)
                LlvmRender.putS(", %LlvmTy ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, rhs)
                LlvmRender.putS(", 1\n", mut out, mut cur)
            }
            case 38 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = extractvalue ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", ", mut out, mut cur)
                C11Buf.putU32(mut out, mut cur, rhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 39 {
                LlvmRender.putS("  ret ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(" zeroinitializer\n", mut out, mut cur)
            }
            case 40 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = phi ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(" [ ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", %", mut out, mut cur)
                LlvmRender.putLabel(mut out, mut cur, (aux & 0xFFFF_FFFF) as u32)
                LlvmRender.putS(" ], [ ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, rhs)
                LlvmRender.putS(", %", mut out, mut cur)
                LlvmRender.putLabel(mut out, mut cur, ((aux >> 32) & 0xFFFF_FFFF) as u32)
                LlvmRender.putS(" ]\n", mut out, mut cur)
            }
            default { LlvmObjOps.renderObjectOrError(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, mut out, mut cur) }
        }
    }

    private fun putFloatTokenClean(_ src: Span<u8>, _ tokens: Span<u64>, ti: usize, mut out: Span<u8>, mut cur: Span<u32>) {
        if ti >= tokens.count { return }
        let ftok: u64 = tokens[ti]
        let foff: usize = tokenOffset(ftok)
        let flen: usize = tokenLength(ftok)
        for fi in 0..flen {
            if foff +% fi < src.count && src[foff +% fi] != 95 { C11Buf.putB(mut out, mut cur, src[foff +% fi]) }
        }
    }

    private fun renderFloatOp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64,
        mut out: Span<u8>, mut cur: Span<u32>
    ) {
        LlvmRender.putS("  ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, dst)
        LlvmRender.putS(" = ", mut out, mut cur)
        if op.code == 55 {
            LlvmRender.putS("fadd ", mut out, mut cur)
            LlvmRender.putType(mut out, mut cur, ty)
            LlvmRender.putS(" 0.0, ", mut out, mut cur)
            LlvmRender.putFloatTokenClean(src, tokens, ti: aux as usize, mut out, mut cur)
            C11Buf.putB(mut out, mut cur, 10)
            return
        }
        if op.code == 67 || op.code == 68 {
            let sub: u64 = (aux >> 8) & 7
            let opS: Str = op.code == 68 ? "bitcast " : (sub == 0 ? "fpext " : (sub == 1 ? "fptrunc " : (sub == 2 ? "fptosi " : (sub == 3 ? "fptoui " : (sub == 4 ? "sitofp " : "uitofp ")))))
            LlvmRender.putS(opS, mut out, mut cur)
            LlvmRender.putType(mut out, mut cur, LlvmTy.fromIdentifier((aux & 0xFF) as u32))
            C11Buf.putB(mut out, mut cur, 32)
            LlvmRender.putRegister(mut out, mut cur, lhs)
            LlvmRender.putS(" to ", mut out, mut cur)
            LlvmRender.putType(mut out, mut cur, ty)
            C11Buf.putB(mut out, mut cur, 10)
            return
        }
        LlvmRender.putS(LlvmRender.floatBinName(op.code), mut out, mut cur)
        LlvmRender.putType(mut out, mut cur, ty)
        C11Buf.putB(mut out, mut cur, 32)
        LlvmRender.putRegister(mut out, mut cur, lhs)
        LlvmRender.putS(", ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, rhs)
        C11Buf.putB(mut out, mut cur, 10)
    }

    private fun floatBinName(_ code: u32) -> Str {
        switch code {
            case 56 { "fadd " }
            case 57 { "fsub " }
            case 58 { "fmul " }
            case 59 { "fdiv " }
            case 60 { "frem " }
            case 61 { "fcmp oeq " }
            case 62 { "fcmp une " }
            case 63 { "fcmp olt " }
            case 64 { "fcmp ole " }
            case 65 { "fcmp ogt " }
            default { "fcmp oge " }
        }
    }

    private fun isMemOrCastOp(_ code: u32) -> bool { code <= 4 || code == 21 || code == 22 || code == 23 || code == 33 || code == 54 }
    private fun isBinOrCmpOp(_ code: u32) -> bool { (code >= 5 && code <= 20) || (code >= 47 && code <= 53) }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private fun renderFnRefOp(
        _ src: Span<u8>, _ tokens: Span<u64>, dst: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let ot: u32 = ((aux >> 32) & 0xFFFF_FFFF) as u32
        let nt: u32 = (aux & 0xFFFF_FFFF) as u32
        LlvmRender.putS("  ", mut out, mut cur)
        LlvmRender.putRegister(mut out, mut cur, dst)
        LlvmRender.putS(" = getelementptr i8, ptr @", mut out, mut cur)
        if ot == 0xFFFF_FFDF {
            LlvmRender.putS(LlvmRender.synthBuiltinName(nt), mut out, mut cur)
        } else {
            if ot != 0xFFFF_FFFF {
                C11Buf.putToken(src, tokens, ot, mut out, mut cur)
                LlvmRender.putS("__", mut out, mut cur)
            }
            C11Buf.putToken(src, tokens, nt, mut out, mut cur)
        }
        LlvmRender.putS(", i64 0\n", mut out, mut cur)
    }

    private fun renderGepOrCtrl(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        switch op.code {
            case 24 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = getelementptr inbounds ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                LlvmRender.putS(", ptr ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", i64 ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, rhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 25 {
                LlvmRender.putS("  ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, dst)
                LlvmRender.putS(" = extractvalue %al_span ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", ", mut out, mut cur)
                LlvmRender.putU64(mut out, mut cur, aux)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 27 { LlvmRender.renderStackSpan(ty, dst, aux, mut out, mut cur) }
            case 28 {
                LlvmRender.putS("  br label %", mut out, mut cur)
                LlvmRender.putLabel(mut out, mut cur, dst)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 29 {
                LlvmRender.putS("  br i1 ", mut out, mut cur)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                LlvmRender.putS(", label %", mut out, mut cur)
                LlvmRender.putLabel(mut out, mut cur, dst)
                LlvmRender.putS(", label %", mut out, mut cur)
                LlvmRender.putLabel(mut out, mut cur, rhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 30 {
                LlvmRender.putLabel(mut out, mut cur, dst)
                LlvmRender.putS(":\n", mut out, mut cur)
            }
            case 31 {
                LlvmRender.putS("  ret ", mut out, mut cur)
                LlvmRender.putType(mut out, mut cur, ty)
                C11Buf.putB(mut out, mut cur, 32)
                LlvmRender.putRegister(mut out, mut cur, lhs)
                C11Buf.putB(mut out, mut cur, 10)
            }
            case 32 { LlvmRender.putS("  ret void\n", mut out, mut cur) }
            default {}
        }
    }

    private fun renderOne(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        _ w0: u64, _ aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let op: LlvmOp = LlvmInstPack.instructionOpcode(w0)
        let ty: LlvmTy = LlvmInstPack.instructionType(w0)
        let dst: u32 = LlvmInstPack.instructionDestination(w0)
        let lhs: u32 = LlvmInstPack.instructionLeft(w0)
        let rhs: u32 = LlvmInstPack.instructionRight(w0)
        if op.code == 69 {
            LlvmRender.renderFnRefOp(src, tokens, dst: dst, aux: aux, mut out, mut cur)
            return
        }
        if op.code >= 55 && op.code <= 68 {
            LlvmRender.renderFloatOp(src, tokens, op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, mut out, mut cur)
            return
        }
        if LlvmRender.isBinOrCmpOp(op.code) {
            LlvmRender.renderBinaryOrCmp(op, ty, dst, lhs, rhs, mut out, mut cur)
            return
        }
        if LlvmRender.isMemOrCastOp(op.code) {
            LlvmRender.renderMemoryOrCast(op, ty, dst, lhs, rhs, aux, mut out, mut cur)
            return
        }
        if op.code >= 36 && op.code <= 46 {
            LlvmRender.renderStructOps(op, ty, dst, lhs, rhs, aux, mut out, mut cur)
            return
        }
        if op.code == 34 {
            LlvmRender.renderCall(src, tokens, cpool, returnType: ty, dst: dst, off: lhs as usize, mut out, mut cur)
            return
        }
        if op.code == 35 {
            let bcnt: usize = LlvmRender.countStringBytes(src, tokens, lhs)
            LlvmRender.putS("  ", mut out, mut cur)
            LlvmRender.putRegister(mut out, mut cur, dst)
            LlvmRender.putS(" = getelementptr inbounds [", mut out, mut cur)
            LlvmRender.putU64(mut out, mut cur, (bcnt +% 1) as u64)
            LlvmRender.putS(" x i8], ptr @.str.", mut out, mut cur)
            C11Buf.putU32(mut out, mut cur, rhs)
            LlvmRender.putS(", i64 0, i64 0\n", mut out, mut cur)
            return
        }
        LlvmRender.renderGepOrCtrl(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, mut out, mut cur)
    }

    /// Serializes an entire validated `LlvmBuilder` instruction stream `ir[0..inst_cnt*2]` into `out`.
    pub fun renderBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, _ cpool: Span<u32>,
        instructionCount: usize, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        for i in 0..instructionCount {
            let base: usize = i *% 2
            if base +% 1 < ir.count { LlvmRender.renderOne(src, tokens, cpool, ir[base], ir[base +% 1], mut out, mut cur) }
        }
    }
}
