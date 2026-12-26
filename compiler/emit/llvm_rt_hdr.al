/// `al` LLVM IR Module Header & Runtime Helper Emission.
///
/// Emits `%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`, error globals,
/// `HeapBuf__alloc*`/`free`, `UnsafeRawBuffer__stringByte`/`argvAt`/`pointerToU64`/`u64ToPointer`,
/// and generic indirect C-ABI trampolines `UnsafeRawBuffer__call0..call7` for direct `dlopen`/`dlsym`.
proven mod compiler.emit.llvm_rt_hdr

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_rt_neon
use compiler.parser.cursor

/// Emits the complete module header and internal runtime helpers into the LLVM IR output buffer.
pub struct LlvmRtHeader {
    private static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 {
            return
        }
        var p = cur[0] as usize
        for i in 0..4096 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
            if b == 0 {
                break
            }
            if p < out.count {
                out[p] = b
                p +%= 1
            }
        }
        cur[0] = p as u32
    }

    private static fun emitCallTrampolines(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__pointerToU64(ptr %p) nounwind alwaysinline {\nentry:\n  %v = ptrtoint ptr %p to i64\n  ret i64 %v\n}\ndefine internal ptr @UnsafeRawBuffer__u64ToPointer(i64 %v) nounwind alwaysinline {\nentry:\n  %p = inttoptr i64 %v to ptr\n  ret ptr %p\n}\n", &out, &cur)
        if cur.count >= 11 && (cur[10] & 1024) != 0 {
            LlvmRtHeader.putS("define internal i8 @UnsafeRawBuffer__load_u8(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i8, ptr %p, i64 %i\n  %v = load i8, ptr %e\n  ret i8 %v\n}\ndefine internal i32 @UnsafeRawBuffer__load_u32(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i32, ptr %p, i64 %i\n  %v = load i32, ptr %e\n  ret i32 %v\n}\ndefine internal i64 @UnsafeRawBuffer__load_u64(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  %lo32 = load i32, ptr %e, align 4\n  %hp = getelementptr inbounds i32, ptr %e, i64 1\n  %hi32 = load i32, ptr %hp, align 4\n  %lo64 = zext i32 %lo32 to i64\n  %hi64 = zext i32 %hi32 to i64\n  %hish = shl i64 %hi64, 32\n  %v = or i64 %lo64, %hish\n  ret i64 %v\n}\n", &out, &cur)
        } else {
            LlvmRtHeader.putS("define internal i8 @UnsafeRawBuffer__load_u8(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i8, ptr %p, i64 %i\n  %v = load i8, ptr %e\n  ret i8 %v\n}\ndefine internal i32 @UnsafeRawBuffer__load_u32(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i32, ptr %p, i64 %i\n  %v = load i32, ptr %e\n  ret i32 %v\n}\ndefine internal i64 @UnsafeRawBuffer__load_u64(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  %v = load i64, ptr %e\n  ret i64 %v\n}\n", &out, &cur)
        }
        LlvmRtHeader.putS("define internal i16 @UnsafeRawBuffer__load_u16(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i16, ptr %p, i64 %i\n  %v = load i16, ptr %e\n  ret i16 %v\n}\ndefine internal float @UnsafeRawBuffer__load_f32(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds float, ptr %p, i64 %i\n  %v = load float, ptr %e\n  ret float %v\n}\ndefine internal double @UnsafeRawBuffer__load_f64(ptr %p, i64 %i) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds double, ptr %p, i64 %i\n  %v = load double, ptr %e\n  ret double %v\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal void @UnsafeRawBuffer__store_u16(ptr %p, i64 %i, i16 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i16, ptr %p, i64 %i\n  store i16 %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_f32(ptr %p, i64 %i, float %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds float, ptr %p, i64 %i\n  store float %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_f64(ptr %p, i64 %i, double %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds double, ptr %p, i64 %i\n  store double %v, ptr %e\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("declare ptr @realloc(ptr, i64)\ndeclare i32 @pthread_key_create(ptr, ptr)\ndeclare ptr @pthread_getspecific(i64)\ndeclare i32 @pthread_setspecific(i64, ptr)\n@__al_tls_key = internal global i64 0, align 8\n@__al_tls_lock = internal global i32 0, align 4\n@__al_tls_ready = internal global i32 0, align 4\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @__al_tls_ensure_key() {\nentry:\n  %r0 = load atomic i32, ptr @__al_tls_ready acquire, align 4\n  %ok0 = icmp ne i32 %r0, 0\n  br i1 %ok0, label %done, label %init\ninit:\n  %prev = atomicrmw xchg ptr @__al_tls_lock, i32 1 acq_rel\n  %won = icmp eq i32 %prev, 0\n  br i1 %won, label %create, label %spin\ncreate:\n  %rc = call i32 @pthread_key_create(ptr @__al_tls_key, ptr null)\n  store atomic i32 1, ptr @__al_tls_ready release, align 4\n  br label %done\nspin:\n  %r1 = load atomic i32, ptr @__al_tls_ready acquire, align 4\n  %ok1 = icmp ne i32 %r1, 0\n  br i1 %ok1, label %done, label %spin\ndone:\n  %k = load i64, ptr @__al_tls_key, align 8\n  ret i64 %k\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__alloc(i64 %n) {\nentry:\n  %p = call ptr @calloc(i64 %n, i64 1)\n  %i = ptrtoint ptr %p to i64\n  ret i64 %i\n}\ndefine internal i64 @UnsafeRawBuffer__realloc(i64 %p, i64 %n) {\nentry:\n  %q = inttoptr i64 %p to ptr\n  %r = call ptr @realloc(ptr %q, i64 %n)\n  %i = ptrtoint ptr %r to i64\n  ret i64 %i\n}\ndefine internal void @UnsafeRawBuffer__free(i64 %p) {\nentry:\n  %q = inttoptr i64 %p to ptr\n  call void @free(ptr %q)\n  ret void\n}\ndefine internal i64 @UnsafeRawBuffer__tlsGet() {\nentry:\n  %k = call i64 @__al_tls_ensure_key()\n  %p = call ptr @pthread_getspecific(i64 %k)\n  %v = ptrtoint ptr %p to i64\n  ret i64 %v\n}\ndefine internal void @UnsafeRawBuffer__tlsSet(i64 %v) {\nentry:\n  %k = call i64 @__al_tls_ensure_key()\n  %p = inttoptr i64 %v to ptr\n  %rc = call i32 @pthread_setspecific(i64 %k, ptr %p)\n  ret void\n}\n", &out, &cur)
        if cur.count >= 11 && (cur[10] & 1024) != 0 {
            LlvmRtHeader.putS("define internal void @UnsafeRawBuffer__store_u8(ptr %p, i64 %i, i8 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i8, ptr %p, i64 %i\n  store i8 %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_u32(ptr %p, i64 %i, i32 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i32, ptr %p, i64 %i\n  store i32 %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_u64(ptr %p, i64 %i, i64 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  %lo = trunc i64 %v to i32\n  %hs = lshr i64 %v, 32\n  %hi = trunc i64 %hs to i32\n  store volatile i32 %lo, ptr %e, align 4\n  %hp = getelementptr inbounds i32, ptr %e, i64 1\n  store volatile i32 %hi, ptr %hp, align 4\n  ret void\n}\n", &out, &cur)
        } else {
            LlvmRtHeader.putS("define internal void @UnsafeRawBuffer__store_u8(ptr %p, i64 %i, i8 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i8, ptr %p, i64 %i\n  store i8 %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_u32(ptr %p, i64 %i, i32 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i32, ptr %p, i64 %i\n  store i32 %v, ptr %e\n  ret void\n}\ndefine internal void @UnsafeRawBuffer__store_u64(ptr %p, i64 %i, i64 %v) nounwind alwaysinline {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  store i64 %v, ptr %e\n  ret void\n}\n", &out, &cur)
        }
        LlvmRtHeader.putS("define internal %al_span @UnsafeRawBuffer__makeSpan(ptr %p, i64 %n) nounwind alwaysinline {\nentry:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @UnsafeRawBuffer__makeSpanU32(ptr %p, i64 %n) nounwind alwaysinline {\nentry:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @UnsafeRawBuffer__makeSpanU64(ptr %p, i64 %n) nounwind alwaysinline {\nentry:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call0(ptr %f) {\nentry:\n  %r = call i64 %f()\n  ret i64 %r\n}\ndefine internal i64 @UnsafeRawBuffer__call1(ptr %f, i64 %a) {\nentry:\n  %r = call i64 %f(i64 %a)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call2(ptr %f, i64 %a, i64 %b) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call3(ptr %f, i64 %a, i64 %b, i64 %c) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b, i64 %c)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call4(ptr %f, i64 %a, i64 %b, i64 %c, i64 %d) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b, i64 %c, i64 %d)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call5(ptr %f, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call6(ptr %f, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %g) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %g)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__call7(ptr %f, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %g, i64 %h) {\nentry:\n  %r = call i64 %f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %g, i64 %h)\n  ret i64 %r\n}\n\n", &out, &cur)
    }

    private static fun emitConstantTimeHelpers(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtHeader.putS("define internal i32 @ConstantTime__barrier(i32 %x) {\nentry:\n  %r = call i32 asm sideeffect \"\", \"=r,0\"(i32 %x)\n  ret i32 %r\n}\ndefine internal i8 @ConstantTime__select_u8(i1 %c, i8 %a, i8 %b) {\nentry:\n  %cw = zext i1 %c to i32\n  %aw = zext i8 %a to i32\n  %bw = zext i8 %b to i32\n  %rw = call i32 asm sideeffect \"cmp $1, #0\\0Acsel $0, $2, $3, ne\", \"=&r,r,r,r,~{cc}\"(i32 %cw, i32 %aw, i32 %bw)\n  %r = trunc i32 %rw to i8\n  ret i8 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i32 @ConstantTime__select_u32(i1 %c, i32 %a, i32 %b) {\nentry:\n  %cw = zext i1 %c to i32\n  %r = call i32 asm sideeffect \"cmp $1, #0\\0Acsel $0, $2, $3, ne\", \"=&r,r,r,r,~{cc}\"(i32 %cw, i32 %a, i32 %b)\n  ret i32 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @ConstantTime__select_u64(i1 %c, i64 %a, i64 %b) {\nentry:\n  %cw = zext i1 %c to i64\n  %r = call i64 asm sideeffect \"cmp $1, #0\\0Acsel $0, $2, $3, ne\", \"=&r,r,r,r,~{cc}\"(i64 %cw, i64 %a, i64 %b)\n  ret i64 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("declare i64 @timingsafe_enable_if_supported()\ndeclare void @timingsafe_restore_if_supported(i64)\ndefine internal i64 @ConstantTime__beginTimingSafe() {\nentry:\n  %t = call i64 @timingsafe_enable_if_supported()\n  ret i64 %t\n}\ndefine internal void @ConstantTime__endTimingSafe(i64 %p) {\nentry:\n  call void asm sideeffect \"csdb\", \"~{memory}\"()\n  call void @timingsafe_restore_if_supported(i64 %p)\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i1 @ConstantTime__isDITEnabled() {\nentry:\n  %d = call i64 asm sideeffect \"mrs $0, s3_3_c4_c2_5\", \"=r\"()\n  %m = and i64 %d, 16777216\n  %r = icmp ne i64 %m, 0\n  ret i1 %r\n}\ndefine internal void @ConstantTime__specBarrier() {\nentry:\n  call void asm sideeffect \".inst 0xd50330ff\", \"~{memory}\"()\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("declare i32 @llvm.cttz.i32(i32, i1)\ndefine internal i32 @Bits__trailingZeros32(i32 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i32 @llvm.cttz.i32(i32 %x, i1 false)\n  ret i32 %r\n}\ndeclare i64 @llvm.cttz.i64(i64, i1)\ndefine internal i64 @Bits__trailingZeros64(i64 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i64 @llvm.cttz.i64(i64 %x, i1 false)\n  ret i64 %r\n}\ndeclare i32 @llvm.ctlz.i32(i32, i1)\ndefine internal i32 @Bits__leadingZeros32(i32 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i32 @llvm.ctlz.i32(i32 %x, i1 false)\n  ret i32 %r\n}\ndeclare i64 @llvm.ctlz.i64(i64, i1)\ndefine internal i64 @Bits__leadingZeros64(i64 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i64 @llvm.ctlz.i64(i64 %x, i1 false)\n  ret i64 %r\n}\ndeclare i32 @llvm.ctpop.i32(i32)\ndefine internal i32 @Bits__popcount32(i32 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i32 @llvm.ctpop.i32(i32 %x)\n  ret i32 %r\n}\ndeclare i64 @llvm.ctpop.i64(i64)\ndefine internal i64 @Bits__popcount64(i64 %x) alwaysinline nounwind #0 {\nentry:\n  %r = call i64 @llvm.ctpop.i64(i64 %x)\n  ret i64 %r\n}\ndeclare float @llvm.sqrt.f32(float)\ndefine internal float @Math__sqrt32(float %x) alwaysinline nounwind #0 {\nentry:\n  %r = call float @llvm.sqrt.f32(float %x)\n  ret float %r\n}\ndeclare double @llvm.sqrt.f64(double)\ndefine internal double @Math__sqrt64(double %x) alwaysinline nounwind #0 {\nentry:\n  %r = call double @llvm.sqrt.f64(double %x)\n  ret double %r\n}\ndeclare float @llvm.fma.f32(float, float, float)\ndefine internal float @Math__fma32(float %a, float %b, float %c) alwaysinline nounwind #0 {\nentry:\n  %r = call float @llvm.fma.f32(float %a, float %b, float %c)\n  ret float %r\n}\ndeclare double @llvm.fma.f64(double, double, double)\ndefine internal double @Math__fma64(double %a, double %b, double %c) alwaysinline nounwind #0 {\nentry:\n  %r = call double @llvm.fma.f64(double %a, double %b, double %c)\n  ret double %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal <16 x i8> @Simd16__splat(i8 %x) alwaysinline nounwind {\nentry:\n  %v0 = insertelement <16 x i8> undef, i8 %x, i32 0\n  %v = shufflevector <16 x i8> %v0, <16 x i8> undef, <16 x i32> zeroinitializer\n  ret <16 x i8> %v\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal <16 x i8> @Simd16__load(%al_span %s, i64 %i) alwaysinline nounwind {\nentry:\n  %n = extractvalue %al_span %s, 1\n  %r1 = icmp ule i64 %i, %n\n  %rem = sub i64 %n, %i\n  %r2 = icmp uge i64 %rem, 16\n  %ok = and i1 %r1, %r2\n  br i1 %ok, label %good, label %bad\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %b = extractvalue %al_span %s, 0\n  %p = getelementptr inbounds i8, ptr %b, i64 %i\n  %v = load <16 x i8>, ptr %p, align 1\n  ret <16 x i8> %v\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i64 @UnsafeRawBuffer__atomicLoad(ptr %p, i64 %i) {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  %v = load atomic i64, ptr %e monotonic, align 8\n  ret i64 %v\n}\ndefine internal void @UnsafeRawBuffer__atomicStore(ptr %p, i64 %i, i64 %v) {\nentry:\n  %e = getelementptr inbounds i64, ptr %p, i64 %i\n  store atomic i64 %v, ptr %e monotonic, align 8\n  ret void\n}\n", &out, &cur)
        if (cur.count >= 11 && (cur[10] & 512) != 0) {
            LlvmRtHeader.putS("define internal i64 @Atomic__load(ptr %p) alwaysinline nounwind {\nentry:\n  %v = load i64, ptr %p, align 8\n  ret i64 %v\n}\ndefine internal void @Atomic__store(ptr %p, i64 %v) alwaysinline nounwind {\nentry:\n  store i64 %v, ptr %p, align 8\n  ret void\n}\ndefine internal i64 @Atomic__fetchAdd(ptr %p, i64 %d) alwaysinline nounwind {\nentry:\n  %o = load i64, ptr %p, align 8\n  %n = add i64 %o, %d\n  store i64 %n, ptr %p, align 8\n  ret i64 %o\n}\ndefine internal i64 @Atomic__fetchSubtract(ptr %p, i64 %d) alwaysinline nounwind {\nentry:\n  %o = load i64, ptr %p, align 8\n  %n = sub i64 %o, %d\n  store i64 %n, ptr %p, align 8\n  ret i64 %o\n}\ndefine internal i1 @Atomic__compareExchange(ptr %p, i64 %e, i64 %d) alwaysinline nounwind {\nentry:\n  %o = load i64, ptr %p, align 8\n  %eq = icmp eq i64 %o, %e\n  %nv = select i1 %eq, i64 %d, i64 %o\n  store i64 %nv, ptr %p, align 8\n  ret i1 %eq\n}\n", &out, &cur)
        } else {
            LlvmRtHeader.putS("define internal i64 @Atomic__load(ptr %p) {\nentry:\n  %v = load atomic i64, ptr %p seq_cst, align 8\n  ret i64 %v\n}\ndefine internal void @Atomic__store(ptr %p, i64 %v) {\nentry:\n  store atomic i64 %v, ptr %p seq_cst, align 8\n  ret void\n}\ndefine internal i64 @Atomic__fetchAdd(ptr %p, i64 %d) {\nentry:\n  %o = atomicrmw add ptr %p, i64 %d seq_cst\n  ret i64 %o\n}\ndefine internal i64 @Atomic__fetchSubtract(ptr %p, i64 %d) {\nentry:\n  %o = atomicrmw sub ptr %p, i64 %d seq_cst\n  ret i64 %o\n}\ndefine internal i1 @Atomic__compareExchange(ptr %p, i64 %e, i64 %d) {\nentry:\n  %r = cmpxchg ptr %p, i64 %e, i64 %d seq_cst seq_cst\n  %ok = extractvalue { i64, i1 } %r, 1\n  ret i1 %ok\n}\n", &out, &cur)
        }
        LlvmRtHeader.putS("define internal i32 @Atomic32__load(ptr %p) {\nentry:\n  %v = load atomic i32, ptr %p seq_cst, align 4\n  ret i32 %v\n}\ndefine internal void @Atomic32__store(ptr %p, i32 %v) {\nentry:\n  store atomic i32 %v, ptr %p seq_cst, align 4\n  ret void\n}\ndefine internal i32 @Atomic32__fetchAdd(ptr %p, i32 %d) {\nentry:\n  %o = atomicrmw add ptr %p, i32 %d seq_cst\n  ret i32 %o\n}\ndefine internal i32 @Atomic32__fetchSubtract(ptr %p, i32 %d) {\nentry:\n  %o = atomicrmw sub ptr %p, i32 %d seq_cst\n  ret i32 %o\n}\ndefine internal i1 @Atomic32__compareExchange(ptr %p, i32 %e, i32 %d) {\nentry:\n  %r = cmpxchg ptr %p, i32 %e, i32 %d seq_cst seq_cst\n  %ok = extractvalue { i32, i1 } %r, 1\n  ret i1 %ok\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal <16 x i8> @UnsafeRawBuffer__loadSIMD16(i64 %p, i64 %i) {\nentry:\n  %q = inttoptr i64 %p to ptr\n  %g = getelementptr inbounds i8, ptr %q, i64 %i\n  %v = load <16 x i8>, ptr %g, align 1\n  ret <16 x i8> %v\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i32 @Simd16__movemask(<16 x i8> %v) alwaysinline nounwind {\nentry:\n  %m = icmp slt <16 x i8> %v, zeroinitializer\n  %b = bitcast <16 x i1> %m to i16\n  %r = zext i16 %b to i32\n  ret i32 %r\n}\ndefine internal <16 x i8> @Simd16__min(<16 x i8> %a, <16 x i8> %b) alwaysinline nounwind {\nentry:\n  %c = icmp ult <16 x i8> %a, %b\n  %r = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b\n  ret <16 x i8> %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal <16 x i8> @Simd16__eq_mask(<16 x i8> %a, <16 x i8> %b) alwaysinline nounwind {\nentry:\n  %c = icmp eq <16 x i8> %a, %b\n  %m = sext <16 x i1> %c to <16 x i8>\n  ret <16 x i8> %m\n}\ndefine internal <16 x i8> @Simd16__and(<16 x i8> %a, <16 x i8> %b) alwaysinline nounwind {\nentry:\n  %r = and <16 x i8> %a, %b\n  ret <16 x i8> %r\n}\ndefine internal <16 x i8> @Simd16__or(<16 x i8> %a, <16 x i8> %b) alwaysinline nounwind {\nentry:\n  %r = or <16 x i8> %a, %b\n  ret <16 x i8> %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal i1 @Simd16__any_nonzero(<16 x i8> %v) alwaysinline nounwind {\nentry:\n  %u = bitcast <16 x i8> %v to i128\n  %r = icmp ne i128 %u, 0\n  ret i1 %r\n}\ndefine internal i1 @Simd16__all_zero(<16 x i8> %v) alwaysinline nounwind {\nentry:\n  %u = bitcast <16 x i8> %v to i128\n  %r = icmp eq i128 %u, 0\n  ret i1 %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal void @ConstantTime__wipe_bytes(%al_span %s, i64 %eb) {\nentry:\n  %p = extractvalue %al_span %s, 0\n  %n = extractvalue %al_span %s, 1\n  %b = mul i64 %n, %eb\n  call void @llvm.memset.p0.i64(ptr %p, i8 0, i64 %b, i1 true)\n  call void asm sideeffect \"\", \"r,~{memory}\"(ptr %p)\n  ret void\n}\ndefine internal void @ConstantTime__wipe(%al_span %s) {\nentry:\n  call void @ConstantTime__wipe_bytes(%al_span %s, i64 1)\n  ret void\n}\ndefine internal void @__al_noop_fn() nounwind {\nentry:\n  ret void\n}\n\n", &out, &cur)
    }

    private static fun hostTargetAttr() -> Str {
        if Target.arch == .x86_64 { return "attributes #0 = { nounwind \"target-cpu\"=\"x86-64-v3\" }\n" }
        if Target.os == .macOS { return Target.arch == .arm64 ? "attributes #0 = { nounwind \"target-cpu\"=\"apple-m1\" }\n" : "attributes #0 = { nounwind }\n" }
        "attributes #0 = { nounwind }\n"
    }

    private static fun emitTargetAttrs(out: inout Span<u8>, cur: inout Span<u32>) {
        let tgt: u32 = cur.count >= 11 ? (cur[10] & 3) : 0
        let attrS: Str = tgt == 1 ? "attributes #0 = { nounwind \"target-cpu\"=\"x86-64-v3\" }\n" : ((tgt == 2 || tgt == 3) ? "attributes #0 = { nounwind }\n" : LlvmRtHeader.hostTargetAttr())
        LlvmRtHeader.putS(attrS, &out, &cur)
    }

    /// Emits `%al_span`, `%al_obj`, runtime globals, target CPU attribute group `#0`, and internal helpers.
    pub static fun emit(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtHeader.putS("; Generated by al2 strongly-typed LLVM IR Builder (zero string concat in lowering)\n", &out, &cur)
        if cur.count >= 11 && (cur[10] & 3) == 3 {
            LlvmRtHeader.putS("target triple = \"air64-apple-macosx14.0.0\"\ntarget datalayout = \"e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v32:32:32-v64:64:64-v128:128:128\"\n!air.version = !{!0}\n!0 = !{i32 2, i32 6, i32 0}\n", &out, &cur)
        } else if cur.count >= 11 && (cur[10] & 3) == 2 {
            LlvmRtHeader.putS("target triple = \"wasm32-unknown-unknown\"\ntarget datalayout = \"e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20\"\n", &out, &cur)
        } else if cur.count >= 11 && (cur[10] & 3) == 1 {
            LlvmRtHeader.putS("target triple = \"x86_64-unknown-linux-gnu\"\n", &out, &cur)
        }
        LlvmRtHeader.emitTargetAttrs(&out, &cur)
        LlvmRtHeader.putS("%al_span = type { ptr, i64 }\n%al_obj = type [64 x i64]\n%al_throw = type { i64, i64, i1 }\n%al_reg1 = type [1 x i64]\n%al_reg2 = type [2 x i64]\n%al_reg3 = type [3 x i64]\n%al_reg4 = type [4 x i64]\n%LlvmTy = type { i32 }\n%LlvmOp = type { i32 }\n%LlvmVal = type { i32, %LlvmTy }\n", &out, &cur)
        LlvmRtHeader.putS("@__al_err_flag = internal global i1 false\n@__al_err_val = internal global %al_obj zeroinitializer\ndeclare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)\ndeclare void @llvm.trap() noreturn nounwind cold\ndeclare noalias ptr @calloc(i64 noundef, i64 noundef) nounwind\ndeclare void @free(ptr nocapture) nounwind\ndeclare ptr @mmap(ptr, i64 noundef, i32 noundef, i32 noundef, i32 noundef, i64 noundef) nounwind\ndeclare i32 @munmap(ptr, i64 noundef) nounwind\n", &out, &cur)
        LlvmRtHeader.putS("declare i32 @strcmp(ptr, ptr) nounwind readonly\ndeclare i32 @memcmp(ptr, ptr, i64) nounwind readonly\ndeclare ptr @memcpy(ptr, ptr, i64) nounwind\ndeclare i64 @strlen(ptr) nounwind readonly\ndeclare i32 @snprintf(ptr, i64, ptr, ...) nounwind\n", &out, &cur)
        LlvmRtHeader.putS("define internal i1 @__al_str_eq(ptr %a, ptr %b) nounwind {\nentry:\n  %c = call i32 @strcmp(ptr %a, ptr %b)\n  %e = icmp eq i32 %c, 0\n  ret i1 %e\n}\ndefine internal i1 @__al_bytes_eq(ptr %a, i64 %n1, ptr %b, i64 %n2) nounwind {\nentry:\n  %sl = icmp eq i64 %n1, %n2\n  br i1 %sl, label %lenok, label %no\nlenok:\n  %z = icmp eq i64 %n1, 0\n  br i1 %z, label %yes, label %docmp\ndocmp:\n  %c = call i32 @memcmp(ptr %a, ptr %b, i64 %n1)\n  %e = icmp eq i32 %c, 0\n  ret i1 %e\nno:\n  ret i1 false\nyes:\n  ret i1 true\n}\n", &out, &cur)
        LlvmRtHeader.putS("@.al_ifmt_i = private unnamed_addr constant [5 x i8] c\"%lld\\00\"\n@.al_ifmt_u = private unnamed_addr constant [5 x i8] c\"%llu\\00\"\n@.al_ifmt_f = private unnamed_addr constant [5 x i8] c\"%.6g\\00\"\n@.al_ifmt_fx = private unnamed_addr constant [5 x i8] c\"%.*f\\00\"\n@.al_ifmt_t = private unnamed_addr constant [5 x i8] c\"true\\00\"\n@.al_ifmt_fa = private unnamed_addr constant [6 x i8] c\"false\\00\"\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @__al_interp_new() nounwind {\nentry:\n  %p = call ptr @calloc(i64 4096, i64 1)\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 0, 1\n  ret %al_span %s1\n}\ndefine internal %al_span @__al_interp_bytes(%al_span %s, ptr %src, i64 %n) nounwind {\nentry:\n  %p = extractvalue %al_span %s, 0\n  %l = extractvalue %al_span %s, 1\n  %rem = sub i64 4095, %l\n  %fits = icmp ule i64 %n, %rem\n  %take = select i1 %fits, i64 %n, i64 %rem\n  %z = icmp eq i64 %take, 0\n  br i1 %z, label %dn, label %cp\ncp:\n  %d = getelementptr inbounds i8, ptr %p, i64 %l\n  call ptr @memcpy(ptr %d, ptr %src, i64 %take)\n  %nl = add i64 %l, %take\n  %np = getelementptr inbounds i8, ptr %p, i64 %nl\n  store i8 0, ptr %np\n  %r = insertvalue %al_span %s, i64 %nl, 1\n  ret %al_span %r\ndn:\n  ret %al_span %s\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @__al_interp_cstr(%al_span %s, ptr %p) nounwind {\nentry:\n  %l = call i64 @strlen(ptr %p)\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %p, i64 %l)\n  ret %al_span %r\n}\ndefine internal %al_span @__al_interp_i64(%al_span %s, i64 %v) nounwind {\nentry:\n  %b = alloca [64 x i8]\n  %n = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %b, i64 64, ptr @.al_ifmt_i, i64 %v)\n  %ok = icmp sgt i32 %n, 0\n  %n64 = zext i32 %n to i64\n  %sn = select i1 %ok, i64 %n64, i64 0\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %b, i64 %sn)\n  ret %al_span %r\n}\ndefine internal %al_span @__al_interp_u64(%al_span %s, i64 %v) nounwind {\nentry:\n  %b = alloca [64 x i8]\n  %n = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %b, i64 64, ptr @.al_ifmt_u, i64 %v)\n  %ok = icmp sgt i32 %n, 0\n  %n64 = zext i32 %n to i64\n  %sn = select i1 %ok, i64 %n64, i64 0\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %b, i64 %sn)\n  ret %al_span %r\n}\ndefine internal %al_span @__al_interp_f64(%al_span %s, double %v) nounwind {\nentry:\n  %b = alloca [64 x i8]\n  %n = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %b, i64 64, ptr @.al_ifmt_f, double %v)\n  %ok = icmp sgt i32 %n, 0\n  %n64 = zext i32 %n to i64\n  %sn = select i1 %ok, i64 %n64, i64 0\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %b, i64 %sn)\n  ret %al_span %r\n}\ndefine internal %al_span @__al_interp_bool(%al_span %s, i1 %v) nounwind {\nentry:\n  %p = select i1 %v, ptr @.al_ifmt_t, ptr @.al_ifmt_fa\n  %n = select i1 %v, i64 4, i64 5\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %p, i64 %n)\n  ret %al_span %r\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @__al_interp_f64_fixed(%al_span %s, double %v, i32 %dec) nounwind {\nentry:\n  %b = alloca [64 x i8]\n  %n = call i32 (ptr, i64, ptr, ...) @snprintf(ptr %b, i64 64, ptr @.al_ifmt_fx, i32 %dec, double %v)\n  %ok = icmp sgt i32 %n, 0\n  %n64 = zext i32 %n to i64\n  %sn = select i1 %ok, i64 %n64, i64 0\n  %r = call %al_span @__al_interp_bytes(%al_span %s, ptr %b, i64 %sn)\n  ret %al_span %r\n}\ndefine internal i8 @UnsafeRawBuffer__stringByte(ptr %s, i64 %i) nounwind alwaysinline {\nentry:\n  %p = getelementptr inbounds i8, ptr %s, i64 %i\n  %b = load i8, ptr %p\n  ret i8 %b\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal ptr @UnsafeRawBuffer__argvAt(ptr %a, i64 %i) nounwind alwaysinline {\nentry:\n  %p = getelementptr inbounds ptr, ptr %a, i64 %i\n  %v = load ptr, ptr %p\n  ret ptr %v\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal preserve_mostcc void @UnsafeRawBuffer__trap() noreturn nounwind cold {\nentry:\n  call void @llvm.trap()\n  unreachable\n}\ndefine internal void @__al_bounds_chk(i64 %i, i64 %n) alwaysinline nounwind {\nentry:\n  %ok = icmp ult i64 %i, %n\n  br i1 %ok, label %g, label %b\nb:\n  call void @llvm.trap()\n  unreachable\ng:\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__alloc(i64 %n) {\nentry:\n  %p = call ptr @calloc(i64 %n, i64 1)\n  %z = icmp eq i64 %n, 0\n  %nn = icmp ne ptr %p, null\n  %ok = or i1 %z, %nn\n  br i1 %ok, label %good, label %bad\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__alloc_u32(i64 %n) {\nentry:\n  %p = call ptr @calloc(i64 %n, i64 4)\n  %z = icmp eq i64 %n, 0\n  %nn = icmp ne ptr %p, null\n  %ok = or i1 %z, %nn\n  br i1 %ok, label %good, label %bad\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__alloc_u64(i64 %n) {\nentry:\n  %p = call ptr @calloc(i64 %n, i64 8)\n  %z = icmp eq i64 %n, 0\n  %nn = icmp ne ptr %p, null\n  %ok = or i1 %z, %nn\n  br i1 %ok, label %good, label %bad\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__alloc_obj(i64 %n) {\nentry:\n  %p = call ptr @calloc(i64 %n, i64 512)\n  %z = icmp eq i64 %n, 0\n  %nn = icmp ne ptr %p, null\n  %ok = or i1 %z, %nn\n  br i1 %ok, label %good, label %bad\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__mmap(i64 %n) {\nentry:\n  %nz = icmp ne i64 %n, 0\n  br i1 %nz, label %domap, label %bad\ndomap:\n  %p = call ptr @mmap(ptr null, i64 %n, i32 3, i32 4098, i32 -1, i64 0)\n  %mf = icmp eq ptr %p, inttoptr (i64 -1 to ptr)\n  %nl = icmp eq ptr %p, null\n  %bd = or i1 %mf, %nl\n  br i1 %bd, label %bad, label %good\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal %al_span @HeapBuf__mmap_u64(i64 %n) {\nentry:\n  %nz = icmp ne i64 %n, 0\n  %oksz = icmp ule i64 %n, 2305843009213693951\n  %szok = and i1 %nz, %oksz\n  br i1 %szok, label %domap, label %bad\ndomap:\n  %b = mul i64 %n, 8\n  %p = call ptr @mmap(ptr null, i64 %b, i32 3, i32 4098, i32 -1, i64 0)\n  %mf = icmp eq ptr %p, inttoptr (i64 -1 to ptr)\n  %nl = icmp eq ptr %p, null\n  %bd = or i1 %mf, %nl\n  br i1 %bd, label %bad, label %good\nbad:\n  call void @llvm.trap()\n  unreachable\ngood:\n  %s0 = insertvalue %al_span undef, ptr %p, 0\n  %s1 = insertvalue %al_span %s0, i64 %n, 1\n  ret %al_span %s1\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal void @HeapBuf__free(%al_span %s) {\nentry:\n  %p = extractvalue %al_span %s, 0\n  call void @free(ptr %p)\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal void @HeapBuf__munmap(%al_span %s) {\nentry:\n  %p = extractvalue %al_span %s, 0\n  %n = extractvalue %al_span %s, 1\n  call i32 @munmap(ptr %p, i64 %n)\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.putS("define internal void @HeapBuf__munmap_u64(%al_span %s) {\nentry:\n  %p = extractvalue %al_span %s, 0\n  %n = extractvalue %al_span %s, 1\n  %b = mul i64 %n, 8\n  call i32 @munmap(ptr %p, i64 %b)\n  ret void\n}\n", &out, &cur)
        LlvmRtHeader.emitCallTrampolines(&out, &cur)
        LlvmRtHeader.emitConstantTimeHelpers(&out, &cur)
        LlvmRtNeon.emit(&out, &cur)
    }

    /// Resolves span element width from trailing digits (`*32` / `*64`).
    pub static fun spanTypeFromName(_ src: Span<u8>, _ tokens: Span<u64>, _ mtok: u32) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let ml: usize = tokenLength(mt)
        if ml >= 2 && tokenOffset(mt) +% ml -% 1 < src.count {
            let b: u8 = src[tokenOffset(mt) +% ml -% 1]
            if b == 52 { return LlvmTy.spanU64() }
            if b == 50 { return LlvmTy.spanU32() }
        }
        LlvmTy.spanU8()
    }

    private static fun firstByteOf(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u8 {
        if (tokIdx as usize) >= tokens.count {
            return 0
        }
        let off: usize = tokenOffset(tokens[tokIdx as usize])
        off < src.count ? src[off] : 0
    }

    /// Whether token `ot` names the canonical `UnsafeRawBuffer` raw-buffer namespace.
    private static fun isRawBufferNamespace(_ src: Span<u8>, _ ot: u64, firstByte: u8) -> bool {
        firstByte == 85 && AstArena.tokenIsLongWord(src, ot, 0x6152656661736E55, 0x72656666754277, len: 15)
    }

    private static fun isHeapFreeOrMunmap(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool {
        if (mtok as usize) >= tokens.count {
            return false
        }
        let tok: u64 = tokens[mtok as usize]
        if AstArena.tokenIsWord(src, tok, 0x65657266, len: 4) {
            return true
        }
        let off: usize = tokenOffset(tok)
        tokenLength(tok) >= 6 && off +% 1 < src.count && src[off] == 109 && src[off +% 1] == 117
    }

    private static fun classifySimdNamespace(_ src: Span<u8>, _ ot: u64) -> u32 {
        if AstArena.tokenIsWord(src, ot, 0x3631646D6953, len: 6) { return 7 }
        if AstArena.tokenIsWord(src, ot, 0x34646D6953, len: 5) { return 8 }
        if AstArena.tokenIsWord(src, ot, 0x32646D6953, len: 5) { return 9 }
        AstArena.tokenIsWord(src, ot, 0x38646D6953, len: 5) ? 12 : 0
    }

    private static fun classifyRtNamespace(_ src: Span<u8>, _ ot: u64, firstByte: u8) -> u32 {
        if LlvmRtHeader.isRawBufferNamespace(src, ot, firstByte: firstByte) {
            return 1
        }
        switch firstByte {
            case 72 { AstArena.tokenIsWord(src, ot, 0x66754270616548, len: 7) ? 2 : 0 }
            case 67 { tokenLength(ot) == 12 ? 5 : 0 }
            case 66 { AstArena.tokenIsWord(src, ot, 0x73746942, len: 4) ? 6 : 0 }
            case 77 { AstArena.tokenIsWord(src, ot, 0x6874614D, len: 4) ? 10 : 0 }
            case 79 { AstArena.tokenIsWord(src, ot, 0x436A624F, len: 4) ? 11 : 0 }
            case 83 { LlvmRtHeader.classifySimdNamespace(src, ot) }
            default { 0 }
        }
    }

    /// Identifies built-in runtime namespaces (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`).
    pub static fun builtinRtKind(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, mtok: u32) -> u32 {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count {
            return 0
        }
        let ot: u64 = tokens[ownerToken as usize]
        let ns: u32 = LlvmRtHeader.classifyRtNamespace(src, ot, firstByte: LlvmRtHeader.firstByteOf(src, tokens, ownerToken))
        if ns == 1 {
            return LlvmRtHeader.firstByteOf(src, tokens, mtok) == 117 ? 4 : 1
        }
        if ns == 2 {
            return LlvmRtHeader.isHeapFreeOrMunmap(src, tokens, mtok) ? 3 : 2
        }
        ns
    }

    private static fun ctReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let ml: usize = tokenLength(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        switch m0 {
            case 'e', 'w' { 0 }
            case 'i' { 1 }
            case 'b' { ml == 7 ? 4 : 5 }
            default {
                if m0 == 's' && ml == 11 {
                    return 0
                }
                let last: u8 = ml > 0 && mo +% ml -% 1 < src.count ? src[mo +% ml -% 1] : 0
                last == '8' ? 2 : (last == '2' ? 4 : 5)
            }
        }
    }

    private static fun isLoadSimd16(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsLongWord(src, mt, 0x444D495364616F6C, 0x3631, len: 10)
    }

    private static fun isRawbufU64FirstArg(_ src: Span<u8>, _ mt: u64, m0: u8) -> bool {
        if m0 == 102 || m0 == 114 || m0 == 116 {
            return true
        }
        if m0 == 108 {
            return LlvmRtHeader.isLoadSimd16(src, mt)
        }
        AstArena.tokenIsWord(src, mt, 0x636F6C6C61, len: 5)
    }

    private static fun rawbufReturnA(_ src: Span<u8>, _ mt: u64) -> u32 {
        if AstArena.tokenIsLongWord(src, mt, 0x745363696D6F7461, 0x65726F, len: 11) {
            return 0
        }
        if AstArena.tokenIsLongWord(src, mt, 0x6F4C63696D6F7461, 0x6461, len: 10) {
            return LlvmTy.i64().id
        }
        AstArena.tokenIsWord(src, mt, 0x636F6C6C61, len: 5) ? LlvmTy.i64().id : LlvmTy.pointerType().id
    }

    private static fun rawbufReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        switch m0 {
            case 102 { 0 }
            case 108 { LlvmRtHeader.isLoadSimd16(src, mt) ? LlvmTy.simd16().id : LlvmTy.i64().id }
            case 116 { AstArena.tokenIsWord(src, mt, 0x746547736C74, len: 6) ? LlvmTy.i64().id : 0 }
            case 97 { LlvmRtHeader.rawbufReturnA(src, mt) }
            case 109 { LlvmRtHeader.spanTypeFromName(src, tokens, mtok).id }
            case 115 { (mo +% 2 < src.count && src[mo +% 2] == 111) ? 0 : LlvmTy.i8().id }
            default { LlvmTy.i64().id }
        }
    }

    private static fun simd16ReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 97 {
            return LlvmTy.i1().id
        }
        if m0 == 109 {
            let tok: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
            return AstArena.tokenIsWord(src, tok, 0x656B616D, len: 4) ? LlvmTy.simd16().id : LlvmTy.i32().id
        }
        LlvmTy.simd16().id
    }

    private static fun simd16ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 115 || m0 == 109 {
            return LlvmTy.i8()
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.spanU8() : LlvmTy.i64()
        }
        LlvmTy.simd16()
    }

    private static fun ctParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let retId: u32 = LlvmRtHeader.ctReturnId(src, tokens, mtok)
        if retId == 2 || retId == 4 || retId == 5 {
            if LlvmRtHeader.firstByteOf(src, tokens, mtok) == 115 && argIdx == 0 {
                return LlvmTy.i1()
            }
            return LlvmTy.fromIdentifier(retId)
        }
        LlvmTy.fromIdentifier(fallbackId)
    }

    private static fun simd4ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 109 || m0 == 115 {
            return LlvmTy.i32()
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.fromIdentifier(fallbackId) : LlvmTy.i64()
        }
        LlvmTy.simd4()
    }

    private static fun simd2ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 109 || m0 == 115 {
            return LlvmTy.i64()
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.fromIdentifier(fallbackId) : LlvmTy.i64()
        }
        LlvmTy.simd2()
    }

    private static fun rawbufParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        if argIdx != 0 {
            return LlvmTy.i64()
        }
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        LlvmRtHeader.isRawbufU64FirstArg(src, mt, m0: m0) ? LlvmTy.i64() : LlvmTy.pointerType()
    }

    private static fun isObjCVoidMsg(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsLongWord(src, mt, 0x746E696F5067736D, 0x30, len: 9)
            || AstArena.tokenIsWord(src, mt, 0x307463655267736D, len: 8)
            || AstArena.tokenIsLongWord(src, mt, 0x656C65726F747561, 0x706F50657361, len: 14)
    }

    private static fun objcReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        if m0 == 118 || m0 == 100 || m0 == 115 {
            return 0
        }
        if AstArena.tokenIsLongWord(src, mt, 0x74616F6C4667736D, 0x30, len: 9) {
            return LlvmTy.f64().id
        }
        LlvmRtHeader.isObjCVoidMsg(src, mt) ? 0 : LlvmTy.i64().id
    }

    private static fun isObjCFloatArg(_ src: Span<u8>, _ mt: u64, m0: u8, argIdx: usize) -> bool {
        if argIdx < 2 || argIdx > 5 { return false }
        if (m0 == 118 && tokenLength(mt) >= 9) || AstArena.tokenIsWord(src, mt, 0x337463655267736D, len: 8) { return true }
        argIdx == 2 && AstArena.tokenIsLongWord(src, mt, 0x466874695767736D, 0x3174616F6C, len: 13)
    }

    private static fun isObjCPtrArg0(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsWord(src, mt, 0x736C63, len: 3) || AstArena.tokenIsWord(src, mt, 0x676E69727473736E, len: 8)
    }

    private static fun isObjCSetBytes(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsWord(src, mt, 0x7365747942746573, len: 8) || AstArena.tokenIsLongWord(src, mt, 0x7365747942746573, 0x323355, len: 11)
    }

    private static fun objcParamType1(_ src: Span<u8>, _ mt: u64, m0: u8) -> LlvmTy {
        (m0 == 109 || m0 == 118) ? LlvmTy.pointerType() : (LlvmRtHeader.isObjCSetBytes(src, mt) ? LlvmTy.i32() : LlvmTy.i64())
    }

    private static fun objcParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        if argIdx == 0 { return LlvmRtHeader.isObjCPtrArg0(src, mt) ? LlvmTy.pointerType() : LlvmTy.i64() }
        if argIdx == 1 { return LlvmRtHeader.objcParamType1(src, mt, m0: m0) }
        if argIdx == 2 && m0 == 115 && tokenLength(mt) == 19 { return LlvmTy.userObject() }
        LlvmRtHeader.isObjCFloatArg(src, mt, m0: m0, argIdx: argIdx) ? LlvmTy.f64() : LlvmTy.i64()
    }

    private static fun bitsIs64(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let ml: usize = tokenLength(mt)
        let mo: usize = tokenOffset(mt)
        ml >= 2 && mo +% ml <= src.count && src[mo +% ml -% 2] == 54 && src[mo +% ml -% 1] == 52
    }

    /// Expected parameter type for built-in runtime calls (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`, `Simd4`, `Simd2`, `Math`, `ObjC`).
    pub static fun builtinParamType(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        switch rtKind {
            case 1 { LlvmRtHeader.rawbufParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 2, 4 { LlvmTy.i64() }
            case 5 { LlvmRtHeader.ctParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 6 { LlvmRtHeader.bitsIs64(src, tokens, mtok: mtok) ? LlvmTy.i64() : LlvmTy.i32() }
            case 7 { LlvmRtHeader.simd16ParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 8 { LlvmRtHeader.simd4ParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 9 { LlvmRtHeader.simd2ParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 10 { LlvmTy.fromIdentifier(LlvmRtNeon.mathTypeId(src, tokens, mtok: mtok, isRet: false)) }
            case 11 { LlvmRtHeader.objcParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 12 { LlvmTy.i16() }
            default { LlvmTy.fromIdentifier(fallbackId) }
        }
    }

    private static fun builtinReturnIdExt(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32) -> u32 {
        switch rtKind {
            case 7 { LlvmRtHeader.simd16ReturnId(src, tokens, mtok) }
            case 8 { LlvmTy.simd4().id }
            case 9 { LlvmTy.simd2().id }
            case 10 { LlvmRtNeon.mathTypeId(src, tokens, mtok: mtok, isRet: true) }
            case 11 { LlvmRtHeader.objcReturnId(src, tokens, mtok) }
            case 12 { LlvmTy.simd8U16().id }
            default { LlvmRtHeader.rawbufReturnId(src, tokens, mtok) }
        }
    }

    /// Returns the LLVM type ID for a built-in runtime call (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`, `Simd4`, `Simd2`, `Math`, `ObjC`).
    pub static fun builtinReturnId(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32) -> u32 {
        switch rtKind {
            case 3 { 0 }
            case 2 { LlvmRtHeader.spanTypeFromName(src, tokens, mtok).id }
            case 4 { LlvmTy.pointerType().id }
            case 5 { LlvmRtHeader.ctReturnId(src, tokens, mtok) }
            case 6 { LlvmRtHeader.bitsIs64(src, tokens, mtok: mtok) ? LlvmTy.i64().id : LlvmTy.i32().id }
            default { LlvmRtHeader.builtinReturnIdExt(src, tokens, rtKind: rtKind, mtok: mtok) }
        }
    }

    /// Returns `true` when `callee` is `reflect.declassify` or `reflect.endorse`.
    pub static fun isReflectCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member() { return false }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x7463656C666572, len: 7)
    }

    pub static fun synthSimd4ExtName(_ nameToken: u32) -> Str {
        switch nameToken {
            case 0xFFFF_FF10 { "Simd4__lane" }
            case 0xFFFF_FF11 { "Simd4__min" }
            case 0xFFFF_FF12 { "Simd4__max" }
            case 0xFFFF_FF13 { "Simd4__reduce_add" }
            case 0xFFFF_FF14 { "Simd4__sub" }
            case 0xFFFF_FF15 { "Simd4__mul" }
            case 0xFFFF_FF16 { "Simd4__sdot" }
            case 0xFFFF_FF17 { "Simd4__udot" }
            case 0xFFFF_FF18 { "Simd4__zip_lo" }
            case 0xFFFF_FF19 { "Simd4__zip_hi" }
            case 0xFFFF_FF1A { "Simd4__umull_lo" }
            case 0xFFFF_FF1B { "Simd4__umull_hi" }
            case 0xFFFF_FF1C { "Simd4__as_simd2" }
            case 0xFFFF_FF1D { "Simd4__and" }
            case 0xFFFF_FF1E { "Simd4__shl" }
            case 0xFFFF_FF1F { "Simd4__shr" }
            case 0xFFFF_FF20 { "Simd4F32__make" }
            case 0xFFFF_FF21 { "Simd4F32__splat" }
            case 0xFFFF_FF22 { "Simd4F32__load" }
            case 0xFFFF_FF23 { "Simd4F32__fma" }
            case 0xFFFF_FF24 { "Simd4F32__store" }
            case 0xFFFF_FF25 { "Simd4F32__lane" }
            case 0xFFFF_FF26 { "Simd4F32__reduce_add" }
            case 0xFFFF_FF27 { "Simd4F32__add" }
            case 0xFFFF_FF28 { "Simd4F32__sub" }
            case 0xFFFF_FF29 { "Simd4F32__mul" }
            case 0xFFFF_FF2A { "Simd4F32__min" }
            case 0xFFFF_FF2B { "Simd4F32__max" }
            case 0xFFFF_FF2D { "Simd4F32__div" }
            case 0xFFFF_FF2E { "Simd4F32__sqrt" }
            default { "Simd4F32__loadF16" }
        }
    }

    pub static fun synthSimd2F64Or8Name(_ nameToken: u32) -> Str {
        switch nameToken {
            case 0xFFFF_FF70 { "Simd2F64__make" }
            case 0xFFFF_FF71 { "Simd2F64__splat" }
            case 0xFFFF_FF72 { "Simd2F64__lane" }
            case 0xFFFF_FF73 { "Simd2__add_f64" }
            case 0xFFFF_FF74 { "Simd2__sub_f64" }
            case 0xFFFF_FF75 { "Simd2__mul_f64" }
            case 0xFFFF_FF76 { "Simd2__div_f64" }
            default { "" }
        }
    }

    pub static fun synthCtOrPtrName(_ nameToken: u32) -> Str {
        if nameToken >= 0xFFFF_FF70 && nameToken <= 0xFFFF_FF76 { return LlvmRtHeader.synthSimd2F64Or8Name(nameToken) }
        switch nameToken {
            case 0xFFFF_FF95 { "UnsafeRawBuffer__trap" }
            case 0xFFFF_FF96 { "ConstantTime__select_u8" }
            case 0xFFFF_FF97 { "ConstantTime__select_u32" }
            case 0xFFFF_FF98 { "ConstantTime__select_u64" }
            case 0xFFFF_FF99 { "UnsafeRawBuffer__u64ToPointer" }
            case 0xFFFF_FF9A { "ConstantTime__wipe_bytes" }
            case 0xFFFF_FF9B { "__al_trap_fork" }
            case 0xFFFF_FF9C { "__al_trap_exit" }
            case 0xFFFF_FF9D { "__al_trap_wait" }
            default { "" }
        }
    }
}
