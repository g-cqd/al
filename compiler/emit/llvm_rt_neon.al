/// LLVM Text-IR Runtime Helpers for NEON/SIMD Kernel Intrinsics & Carryless Multiply (`proven`).
///
/// Mirrors `compiler/driver/al_capi_neon.al`, `al_capi_simd.al`, and `al_capi_simd2.al`
/// so `al emit-llvm` text IR compiles and executes identically to the direct LLVM C-API backend.
proven mod compiler.emit.llvm_rt_neon

use compiler.parser.cursor

/// Emits LLVM text-IR `define internal` bodies for NEON widening, transpose, bitcast, lane, shift, and CLMUL helpers.
pub struct LlvmRtNeon {
    private static fun isSuffix64(_ src: Span<u8>, mo: usize, ml: usize) -> bool {
        ml >= 2 && mo +% ml <= src.count && src[mo +% ml -% 2] == 54 && src[mo +% ml -% 1] == 52
    }

    private static fun isMathF16(_ src: Span<u8>, mo: usize, ml: usize, isRet: bool) -> bool {
        ml == 12 && mo +% 3 <= src.count && src[mo] == 'f' && src[mo +% 1] == (isRet ? '3' : '1') && src[mo +% 2] == (isRet ? '2' : '6')
    }

    private static fun isMathBitcastInt(_ src: Span<u8>, mo: usize, ml: usize, isRet: bool) -> bool {
        if ml != 9 || mo +% 7 > src.count { return false }
        isRet ? (src[mo] == 'f' && src[mo +% 5] == 'B') : (src[mo] == 'b' && src[mo +% 6] == 'F')
    }

    /// Returns the LLVM type ID (`3=i16`, `4=i32`, `5=i64`, `18=f32`, `19=f64`) for a `Math.*` intrinsic param or return.
    pub static fun mathTypeId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, isRet: bool) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let ml: usize = tokenLength(mt)
        if LlvmRtNeon.isMathF16(src, mo: mo, ml: ml, isRet: isRet) { return 3 }
        let is64: bool = LlvmRtNeon.isSuffix64(src, mo: mo, ml: ml)
        if LlvmRtNeon.isMathBitcastInt(src, mo: mo, ml: ml, isRet: isRet) { return is64 ? 5 : 4 }
        is64 ? 19 : 18
    }
    private static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 { return }
        var p = cur[0] as usize
        for i in 0..4096 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
            if b == 0 { break }
            if p < out.count {
                out[p] = b
                p +%= 1
            }
        }
        cur[0] = p as u32
    }

    private static fun emitSimd4Helpers(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtNeon.putS("define internal <4 x i32> @Simd4__make(i32 %a, i32 %b, i32 %c, i32 %d) alwaysinline nounwind {\nentry:\n  %v0 = insertelement <4 x i32> undef, i32 %a, i32 0\n  %v1 = insertelement <4 x i32> %v0, i32 %b, i32 1\n  %v2 = insertelement <4 x i32> %v1, i32 %c, i32 2\n  %v3 = insertelement <4 x i32> %v2, i32 %d, i32 3\n  ret <4 x i32> %v3\n}\ndefine internal <4 x i32> @Simd4__splat(i32 %x) alwaysinline nounwind {\nentry:\n  %v0 = insertelement <4 x i32> undef, i32 %x, i32 0\n  %v = shufflevector <4 x i32> %v0, <4 x i32> undef, <4 x i32> zeroinitializer\n  ret <4 x i32> %v\n}\ndefine internal i32 @Simd4__lane(<4 x i32> %v, i32 %i) alwaysinline nounwind {\nentry:\n  %m = and i32 %i, 3\n  %r = extractelement <4 x i32> %v, i32 %m\n  ret i32 %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <4 x i32> @Simd4__add(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = add <4 x i32> %a, %b\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__sub(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = sub <4 x i32> %a, %b\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__mul(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = mul <4 x i32> %a, %b\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__xor(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = xor <4 x i32> %a, %b\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__and(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = and <4 x i32> %a, %b\n  ret <4 x i32> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <4 x i32> @Simd4__shl(<4 x i32> %v, i32 %n) alwaysinline nounwind {\nentry:\n  %m = and i32 %n, 31\n  %v0 = insertelement <4 x i32> undef, i32 %m, i32 0\n  %s = shufflevector <4 x i32> %v0, <4 x i32> undef, <4 x i32> zeroinitializer\n  %r = shl <4 x i32> %v, %s\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__shr(<4 x i32> %v, i32 %n) alwaysinline nounwind {\nentry:\n  %m = and i32 %n, 31\n  %v0 = insertelement <4 x i32> undef, i32 %m, i32 0\n  %s = shufflevector <4 x i32> %v0, <4 x i32> undef, <4 x i32> zeroinitializer\n  %r = lshr <4 x i32> %v, %s\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__rotl(<4 x i32> %v, i32 %n) alwaysinline nounwind {\nentry:\n  %m = and i32 %n, 31\n  %inv = sub i32 32, %m\n  %invm = and i32 %inv, 31\n  %a0 = insertelement <4 x i32> undef, i32 %m, i32 0\n  %sa = shufflevector <4 x i32> %a0, <4 x i32> undef, <4 x i32> zeroinitializer\n  %b0 = insertelement <4 x i32> undef, i32 %invm, i32 0\n  %sb = shufflevector <4 x i32> %b0, <4 x i32> undef, <4 x i32> zeroinitializer\n  %lo = shl <4 x i32> %v, %sa\n  %hi = lshr <4 x i32> %v, %sb\n  %r = or <4 x i32> %lo, %hi\n  ret <4 x i32> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <4 x i32> @Simd4__zip_lo(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = shufflevector <4 x i32> %a, <4 x i32> %b, <4 x i32> <i32 0, i32 4, i32 1, i32 5>\n  ret <4 x i32> %r\n}\ndefine internal <4 x i32> @Simd4__zip_hi(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %r = shufflevector <4 x i32> %a, <4 x i32> %b, <4 x i32> <i32 2, i32 6, i32 3, i32 7>\n  ret <4 x i32> %r\n}\ndefine internal <2 x i64> @Simd4__umull_lo(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %la = shufflevector <4 x i32> %a, <4 x i32> undef, <2 x i32> <i32 0, i32 1>\n  %lb = shufflevector <4 x i32> %b, <4 x i32> undef, <2 x i32> <i32 0, i32 1>\n  %za = zext <2 x i32> %la to <2 x i64>\n  %zb = zext <2 x i32> %lb to <2 x i64>\n  %r = mul <2 x i64> %za, %zb\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd4__umull_hi(<4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %ha = shufflevector <4 x i32> %a, <4 x i32> undef, <2 x i32> <i32 2, i32 3>\n  %hb = shufflevector <4 x i32> %b, <4 x i32> undef, <2 x i32> <i32 2, i32 3>\n  %za = zext <2 x i32> %ha to <2 x i64>\n  %zb = zext <2 x i32> %hb to <2 x i64>\n  %r = mul <2 x i64> %za, %zb\n  ret <2 x i64> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <2 x i64> @Simd4__as_simd2(<4 x i32> %v) alwaysinline nounwind {\nentry:\n  %r = bitcast <4 x i32> %v to <2 x i64>\n  ret <2 x i64> %r\n}\ndefine internal <16 x i8> @Simd4__as_simd16(<4 x i32> %v) alwaysinline nounwind {\nentry:\n  %r = bitcast <4 x i32> %v to <16 x i8>\n  ret <16 x i8> %r\n}\ndefine internal <4 x i32> @Simd16__as_simd4(<16 x i8> %v) alwaysinline nounwind {\nentry:\n  %r = bitcast <16 x i8> %v to <4 x i32>\n  ret <4 x i32> %r\n}\n", &out, &cur)
    }

    private static fun emitSimd2AndClmulHelpers(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtNeon.putS("define internal <2 x i64> @Simd2__make(i64 %a, i64 %b) alwaysinline nounwind {\nentry:\n  %v0 = insertelement <2 x i64> undef, i64 %a, i32 0\n  %v1 = insertelement <2 x i64> %v0, i64 %b, i32 1\n  ret <2 x i64> %v1\n}\ndefine internal i64 @Simd2__lane(<2 x i64> %v, i32 %i) alwaysinline nounwind {\nentry:\n  %m = and i32 %i, 1\n  %r = extractelement <2 x i64> %v, i32 %m\n  ret i64 %r\n}\ndefine internal i64 @Simd2__reduce_add(<2 x i64> %v) alwaysinline nounwind {\nentry:\n  %a = extractelement <2 x i64> %v, i32 0\n  %b = extractelement <2 x i64> %v, i32 1\n  %r = add i64 %a, %b\n  ret i64 %r\n}\ndefine internal <2 x i64> @Simd2__add(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = add <2 x i64> %a, %b\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__xor(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = xor <2 x i64> %a, %b\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__and(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = and <2 x i64> %a, %b\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__or(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = or <2 x i64> %a, %b\n  ret <2 x i64> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <2 x i64> @Simd2__shl(<2 x i64> %v, i64 %n) alwaysinline nounwind {\nentry:\n  %m = and i64 %n, 63\n  %v0 = insertelement <2 x i64> undef, i64 %m, i32 0\n  %s = shufflevector <2 x i64> %v0, <2 x i64> undef, <2 x i32> zeroinitializer\n  %r = shl <2 x i64> %v, %s\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__shr(<2 x i64> %v, i64 %n) alwaysinline nounwind {\nentry:\n  %m = and i64 %n, 63\n  %v0 = insertelement <2 x i64> undef, i64 %m, i32 0\n  %s = shufflevector <2 x i64> %v0, <2 x i64> undef, <2 x i32> zeroinitializer\n  %r = lshr <2 x i64> %v, %s\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__zip_lo(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = shufflevector <2 x i64> %a, <2 x i64> %b, <2 x i32> <i32 0, i32 2>\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__zip_hi(<2 x i64> %a, <2 x i64> %b) alwaysinline nounwind {\nentry:\n  %r = shufflevector <2 x i64> %a, <2 x i64> %b, <2 x i32> <i32 1, i32 3>\n  ret <2 x i64> %r\n}\ndefine internal <4 x i32> @Simd2__as_simd4(<2 x i64> %v) alwaysinline nounwind {\nentry:\n  %r = bitcast <2 x i64> %v to <4 x i32>\n  ret <4 x i32> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <2 x i64> @Simd2__umlal_lo(<2 x i64> %acc, <4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %p = call <2 x i64> @Simd4__umull_lo(<4 x i32> %a, <4 x i32> %b)\n  %r = add <2 x i64> %acc, %p\n  ret <2 x i64> %r\n}\ndefine internal <2 x i64> @Simd2__umlal_hi(<2 x i64> %acc, <4 x i32> %a, <4 x i32> %b) alwaysinline nounwind {\nentry:\n  %p = call <2 x i64> @Simd4__umull_hi(<4 x i32> %a, <4 x i32> %b)\n  %r = add <2 x i64> %acc, %p\n  ret <2 x i64> %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal <16 x i8> @Simd16__tbl(<16 x i8> %t, <16 x i8> %idx) alwaysinline nounwind {\nentry:\n  %buf = alloca <16 x i8>, align 16\n  store <16 x i8> %t, ptr %buf, align 16\n  br label %lp\nlp:\n  %i = phi i32 [ 0, %entry ], [ %ni, %lp ]\n  %acc = phi <16 x i8> [ zeroinitializer, %entry ], [ %nacc, %lp ]\n  %k = extractelement <16 x i8> %idx, i32 %i\n  %ok = icmp ult i8 %k, 16\n  %m = and i8 %k, 15\n  %m64 = zext i8 %m to i64\n  %p = getelementptr inbounds i8, ptr %buf, i64 %m64\n  %ld = load i8, ptr %p, align 1\n  %v = select i1 %ok, i8 %ld, i8 0\n  %nacc = insertelement <16 x i8> %acc, i8 %v, i32 %i\n  %ni = add i32 %i, 1\n  %dn = icmp eq i32 %ni, 16\n  br i1 %dn, label %done, label %lp\ndone:\n  ret <16 x i8> %nacc\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal i32 @Math__f32ToBits(float %v) alwaysinline nounwind {\nentry:\n  %r = bitcast float %v to i32\n  ret i32 %r\n}\ndefine internal float @Math__bitsToF32(i32 %b) alwaysinline nounwind {\nentry:\n  %r = bitcast i32 %b to float\n  ret float %r\n}\ndefine internal i64 @Math__f64ToBits(double %v) alwaysinline nounwind {\nentry:\n  %r = bitcast double %v to i64\n  ret i64 %r\n}\ndefine internal double @Math__bitsToF64(i64 %b) alwaysinline nounwind {\nentry:\n  %r = bitcast i64 %b to double\n  ret double %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("declare i32 @llvm.bswap.i32(i32)\ndeclare i64 @llvm.bswap.i64(i64)\ndeclare i32 @llvm.fshl.i32(i32, i32, i32)\ndeclare i64 @llvm.fshl.i64(i64, i64, i64)\ndeclare i32 @llvm.fshr.i32(i32, i32, i32)\ndeclare i64 @llvm.fshr.i64(i64, i64, i64)\ndefine internal i32 @Bits__byteSwap32(i32 %x) alwaysinline nounwind {\nentry:\n  %r = call i32 @llvm.bswap.i32(i32 %x)\n  ret i32 %r\n}\ndefine internal i64 @Bits__byteSwap64(i64 %x) alwaysinline nounwind {\nentry:\n  %r = call i64 @llvm.bswap.i64(i64 %x)\n  ret i64 %r\n}\ndefine internal i32 @Bits__rotateLeft32(i32 %x, i32 %n) alwaysinline nounwind {\nentry:\n  %r = call i32 @llvm.fshl.i32(i32 %x, i32 %x, i32 %n)\n  ret i32 %r\n}\ndefine internal i64 @Bits__rotateLeft64(i64 %x, i64 %n) alwaysinline nounwind {\nentry:\n  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %x, i64 %n)\n  ret i64 %r\n}\ndefine internal i32 @Bits__rotateRight32(i32 %x, i32 %n) alwaysinline nounwind {\nentry:\n  %r = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 %n)\n  ret i32 %r\n}\ndefine internal i64 @Bits__rotateRight64(i64 %x, i64 %n) alwaysinline nounwind {\nentry:\n  %r = call i64 @llvm.fshr.i64(i64 %x, i64 %x, i64 %n)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtNeon.putS("define internal i64 @Bits__clmul64(i64 %a, i64 %b) alwaysinline nounwind {\nentry:\n  br label %lp\nlp:\n  %i = phi i64 [ 0, %entry ], [ %ni, %lp ]\n  %acc = phi i64 [ 0, %entry ], [ %nacc, %lp ]\n  %sh = lshr i64 %b, %i\n  %bit = and i64 %sh, 1\n  %mask = sub i64 0, %bit\n  %sa = shl i64 %a, %i\n  %term = and i64 %sa, %mask\n  %nacc = xor i64 %acc, %term\n  %ni = add i64 %i, 1\n  %dn = icmp eq i64 %ni, 64\n  br i1 %dn, label %done, label %lp\ndone:\n  ret i64 %nacc\n}\n", &out, &cur)
    }

    /// Emits all NEON/SIMD and CLMUL LLVM text-IR helper definitions.
    pub static fun emit(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtNeon.emitSimd4Helpers(&out, &cur)
        LlvmRtNeon.emitSimd2AndClmulHelpers(&out, &cur)
    }
}
