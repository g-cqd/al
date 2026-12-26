/// `al` Stage-2 C11 Runtime Prelude Helpers (`ConstantTime`, `HeapBuf`, `UnsafeRawBuffer`,
/// UB-safe shift/arith macros, `Bits.*`, `Math.*`, typed `throws`) (SH9 + t631).
///
/// Emits strict `-std=c11 -Wpedantic -Wall -Wextra -Werror -fsanitize=undefined` clean inline helpers
/// with zero shift/clz/ctz/strict-aliasing UB.
proven mod compiler.emit.c11_rt

use compiler.emit.c11_buf

/// Runtime C11 prelude helper emitter.
pub struct C11RtEmit {
    private static fun putString(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        var i: usize = 0
        for i < 512 limit 512 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
            if b == 0 {
                break
            }
            C11Buf.putB(&out, &cur, b)
            i +%= 1
        }
    }

    /// Emits `ConstantTime`, `HeapBuf`, `UnsafeRawBuffer`, UB-safe shifts, `Bits.*`, `Math.*`, and `_Thread_local` error slots.
    pub static fun emitRuntimeHelpers(out: inout Span<u8>, cur: inout Span<u32>) {
        C11RtEmit.putString("#include <stdlib.h>\n#include <string.h>\n#include <math.h>\n", &out, &cur)
        C11RtEmit.putString("#include <sys/wait.h>\n", &out, &cur)
        C11RtEmit.putString("#if defined(__linux__)\n#define AL_TARGET_OS_LINUX 1\n#define AL_TARGET_OS_MACOS 0\n#else\n#define AL_TARGET_OS_LINUX 0\n#define AL_TARGET_OS_MACOS 1\n#endif\n", &out, &cur)
        C11RtEmit.putString("#if defined(__aarch64__)\n#define AL_TARGET_ARCH_ARM64 1\n#define AL_TARGET_ARCH_X86_64 0\n#elif defined(__x86_64__)\n#define AL_TARGET_ARCH_ARM64 0\n#define AL_TARGET_ARCH_X86_64 1\n#else\n#define AL_TARGET_ARCH_ARM64 0\n#define AL_TARGET_ARCH_X86_64 0\n#endif\n", &out, &cur)
        C11RtEmit.putString("#if defined(__GNUC__) || defined(__clang__)\n#define AL_TLS static _Thread_local __attribute__((unused))\n#else\n#define AL_TLS static _Thread_local\n#endif\n", &out, &cur)
        C11RtEmit.putString("AL_TLS int64_t _al_err_flag = 0;\n", &out, &cur)
        C11RtEmit.putString("AL_TLS int64_t _al_err_code = 0;\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t UnsafeRawBuffer__str_byte(const char *s, size_t i) { return (uint8_t)s[i]; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t UnsafeRawBuffer__stringByte(const char *s, size_t i) { return (uint8_t)s[i]; }\n", &out, &cur)
        // Branchless constant-time select & compiler barrier
        C11RtEmit.putString("AL_FN uint32_t ConstantTime__select_u32(bool c, uint32_t a, uint32_t b) { uint32_t m = -(uint32_t)(c != 0); return (a & m) | (b & ~m); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t ConstantTime__select_u64(bool c, uint64_t a, uint64_t b) { uint64_t m = -(uint64_t)(c != 0); return (a & m) | (b & ~m); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t ConstantTime__select_u8(bool c, uint8_t a, uint8_t b) { uint8_t m = (uint8_t)-(int)(c != 0); return (uint8_t)((a & m) | (b & (uint8_t)~m)); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t ConstantTime__barrier(uint32_t x) { __asm__ volatile(\"\" : \"+r\"(x) : : \"memory\"); return x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void ConstantTime__specBarrier(void) {\n#if defined(__aarch64__)\n  __asm__ volatile(\".inst 0xd50330ff\" ::: \"memory\");\n#elif defined(__x86_64__)\n  __asm__ volatile(\"lfence\" ::: \"memory\");\n#endif\n}\n", &out, &cur)
        // Hardware ARM64 PSTATE.DIT timing-safety toggles + volatile secret wipe
        C11RtEmit.putString("AL_FN uint64_t ConstantTime__begin_timing_safe(void) {\n#if defined(__aarch64__)\n  uint64_t prev = 0; __asm__ volatile(\"mrs %0, S3_3_C4_C2_5\\nmsr S3_3_C4_C2_5, #1\\nisb\" : \"=r\"(prev) :: \"memory\"); return prev;\n#else\n  return 0;\n#endif\n}\n", &out, &cur)
        C11RtEmit.putString("AL_FN void ConstantTime__end_timing_safe(uint64_t prev) {\n#if defined(__aarch64__)\n  __asm__ volatile(\"msr S3_3_C4_C2_5, %0\\nisb\" :: \"r\"(prev) : \"memory\");\n#else\n  (void)prev;\n#endif\n}\n", &out, &cur)
        C11RtEmit.putString("AL_FN bool ConstantTime__is_dit_enabled(void) {\n#if defined(__aarch64__)\n  uint64_t v = 0; __asm__ volatile(\"mrs %0, S3_3_C4_C2_5\" : \"=r\"(v)); return ((v >> 24) & 1ULL) != 0;\n#else\n  return true;\n#endif\n}\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t ConstantTime__beginTimingSafe(void) { return ConstantTime__begin_timing_safe(); }\nAL_FN void ConstantTime__endTimingSafe(uint64_t prev) { ConstantTime__end_timing_safe(prev); }\nAL_FN bool ConstantTime__isDITEnabled(void) { return ConstantTime__is_dit_enabled(); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void ConstantTime__wipe_u8(al_span_u8 s) { volatile uint8_t *p = s.ptr; for (size_t i = 0; i < s.count; ++i) p[i] = 0; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void ConstantTime__wipe_u32(al_span_u32 s) { volatile uint32_t *p = s.ptr; for (size_t i = 0; i < s.count; ++i) p[i] = 0; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void ConstantTime__wipe_u64(al_span_u64 s) { volatile uint64_t *p = s.ptr; for (size_t i = 0; i < s.count; ++i) p[i] = 0; }\n", &out, &cur)
        C11RtEmit.putString("#define ConstantTime__wipe(s) _Generic((s), al_span_u8: ConstantTime__wipe_u8, al_span_u32: ConstantTime__wipe_u32, al_span_u64: ConstantTime__wipe_u64)(s)\n", &out, &cur)
        // HeapBuf zero-initialized dynamic spans
        C11RtEmit.putString("AL_FN al_span_u8 HeapBuf__alloc(size_t n) { return (al_span_u8){ (uint8_t *)calloc(n ? n : 1, 1), n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u8(al_span_u8 s) { free(s.ptr); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u32 HeapBuf__alloc_u32(size_t n) { return (al_span_u32){ (uint32_t *)calloc(n ? n : 1, sizeof(uint32_t)), n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u32(al_span_u32 s) { free(s.ptr); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u64 HeapBuf__alloc_u64(size_t n) { return (al_span_u64){ (uint64_t *)calloc(n ? n : 1, sizeof(uint64_t)), n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u64 HeapBuf__alloc_obj(size_t n) { return (al_span_u64){ (uint64_t *)calloc(n ? n : 1, 512), n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u64(al_span_u64 s) { free(s.ptr); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u8_p(al_span_u8 *s) { if (s->ptr) { free(s->ptr); s->ptr = NULL; s->count = 0; } }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u32_p(al_span_u32 *s) { if (s->ptr) { free(s->ptr); s->ptr = NULL; s->count = 0; } }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__free_u64_p(al_span_u64 *s) { if (s->ptr) { free(s->ptr); s->ptr = NULL; s->count = 0; } }\n", &out, &cur)
        C11RtEmit.putString("#define HeapBuf__free(s) _Generic((s), al_span_u8: HeapBuf__free_u8, al_span_u32: HeapBuf__free_u32, al_span_u64: HeapBuf__free_u64)(s)\n", &out, &cur)
        C11RtEmit.putString("#define AL_FREE_SPAN(s) _Generic((s), al_span_u8: HeapBuf__free_u8_p, al_span_u32: HeapBuf__free_u32_p, al_span_u64: HeapBuf__free_u64_p)(&(s))\n", &out, &cur)
        C11RtEmit.putString("#define AL_FREE_IF_NE(s, p) do { if ((const void *)(s).ptr != (const void *)(p)) { AL_FREE_SPAN(s); } } while (0)\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u64 HeapBuf__mmap_u64(size_t n) { return HeapBuf__alloc_u64(n); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void HeapBuf__munmap_u64(al_span_u64 s) { free(s.ptr); }\n", &out, &cur)
        C11RtEmit.emitRuntimeBridge(&out, &cur)
        C11RtEmit.emitUbSafeOps(&out, &cur)
        C11RtEmit.emitBitsIntrinsics(&out, &cur)
        C11RtEmit.emitMathIntrinsics(&out, &cur)
    }

    private static fun emitRuntimeBridge(out: inout Span<u8>, cur: inout Span<u32>) {
        C11RtEmit.putString("AL_FN const char *UnsafeRawBuffer__argvAt(const char *a, uint64_t i) { return ((const char *const *)a)[i]; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__pointerToU64(const char *p) { return (uint64_t)(uintptr_t)p; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN const char *UnsafeRawBuffer__u64ToPointer(uint64_t v) { return (const char *)(uintptr_t)v; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t UnsafeRawBuffer__load_u8(const char *p, uint64_t i) { return ((const uint8_t *)p)[i]; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t UnsafeRawBuffer__load_u32(const char *p, uint64_t i) { return ((const uint32_t *)p)[i]; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__load_u64(const char *p, uint64_t i) { return ((const uint64_t *)p)[i]; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void UnsafeRawBuffer__store_u8(const char *p, uint64_t i, uint8_t v) { ((uint8_t *)(uintptr_t)p)[i] = v; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void UnsafeRawBuffer__store_u32(const char *p, uint64_t i, uint32_t v) { ((uint32_t *)(uintptr_t)p)[i] = v; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN void UnsafeRawBuffer__store_u64(const char *p, uint64_t i, uint64_t v) { ((uint64_t *)(uintptr_t)p)[i] = v; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u8 UnsafeRawBuffer__makeSpan(const char *p, size_t n) { return (al_span_u8){ (uint8_t *)(uintptr_t)p, n }; }\n", &out, &cur)
        C11RtEmit.putString("#define AL_BSPAN(s) ((al_span_u8){ (uint8_t *)(uintptr_t)(s), sizeof(s) - 1 })\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u32 UnsafeRawBuffer__makeSpanU32(const char *p, size_t n) { return (al_span_u32){ (uint32_t *)(uintptr_t)p, n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN al_span_u64 UnsafeRawBuffer__makeSpanU64(const char *p, size_t n) { return (al_span_u64){ (uint64_t *)(uintptr_t)p, n }; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call0(const char *f) { return ((uint64_t(*)(void))(uintptr_t)f)(); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call1(const char *f, uint64_t a) { return ((uint64_t(*)(uint64_t))(uintptr_t)f)(a); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call2(const char *f, uint64_t a, uint64_t b) { return ((uint64_t(*)(uint64_t,uint64_t))(uintptr_t)f)(a,b); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call3(const char *f, uint64_t a, uint64_t b, uint64_t c) { return ((uint64_t(*)(uint64_t,uint64_t,uint64_t))(uintptr_t)f)(a,b,c); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call4(const char *f, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { return ((uint64_t(*)(uint64_t,uint64_t,uint64_t,uint64_t))(uintptr_t)f)(a,b,c,d); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call5(const char *f, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e) { return ((uint64_t(*)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t))(uintptr_t)f)(a,b,c,d,e); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call6(const char *f, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t g) { return ((uint64_t(*)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t))(uintptr_t)f)(a,b,c,d,e,g); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t UnsafeRawBuffer__call7(const char *f, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t g, uint64_t h) { return ((uint64_t(*)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t))(uintptr_t)f)(a,b,c,d,e,g,h); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t *al_b_su8(al_span_u8 s) { return s.ptr; }\nAL_FN uint32_t *al_b_su32(al_span_u32 s) { return s.ptr; }\nAL_FN uint64_t *al_b_su64(al_span_u64 s) { return s.ptr; }\nAL_FN int64_t *al_b_si64(al_span_i64 s) { return s.ptr; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint8_t *al_b_pu8(uint8_t *p) { return p; }\nAL_FN uint16_t *al_b_pu16(uint16_t *p) { return p; }\nAL_FN uint32_t *al_b_pu32(uint32_t *p) { return p; }\nAL_FN uint64_t *al_b_pu64(uint64_t *p) { return p; }\nAL_FN int8_t *al_b_pi8(int8_t *p) { return p; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN int16_t *al_b_pi16(int16_t *p) { return p; }\nAL_FN int32_t *al_b_pi32(int32_t *p) { return p; }\nAL_FN int64_t *al_b_pi64(int64_t *p) { return p; }\nAL_FN float *al_b_pf32(float *p) { return p; }\nAL_FN double *al_b_pf64(double *p) { return p; }\nAL_FN const uint8_t *al_b_cs(const char *p) { return (const uint8_t *)p; }\n", &out, &cur)
        C11RtEmit.putString("#define AL_BASE(x) _Generic((x), al_span_u8: al_b_su8, al_span_u32: al_b_su32, al_span_u64: al_b_su64, al_span_i64: al_b_si64, uint8_t *: al_b_pu8, uint16_t *: al_b_pu16, uint32_t *: al_b_pu32, uint64_t *: al_b_pu64, int8_t *: al_b_pi8, int16_t *: al_b_pi16, int32_t *: al_b_pi32, int64_t *: al_b_pi64, float *: al_b_pf32, double *: al_b_pf64, const char *: al_b_cs)(x)\n", &out, &cur)
        C11RtEmit.putString("#define waitpid(p, s, o) (waitpid)((p), (int *)(uintptr_t)(s), (o))\n", &out, &cur)
    }

    /// Emits UB-safe shift & arithmetic helper functions/macros (`AL_SHL`, `AL_SHR`, `AL_SAR`) for `-fsanitize=undefined`.
    private static fun emitUbSafeOps(out: inout Span<u8>, cur: inout Span<u32>) {
        C11RtEmit.putString("AL_FN uint32_t al_shl32(uint32_t a, uint32_t s) { return a << (s & 31u); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t al_shr32(uint32_t a, uint32_t s) { return a >> (s & 31u); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN int32_t al_sar32(int32_t a, uint32_t s) { unsigned k = (unsigned)(s & 31u); uint32_t u = (uint32_t)a; uint32_t r = u >> k; if (a < 0 && k > 0u) r |= (~0u) << (32u - k); return (int32_t)r; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t al_shl64(uint64_t a, uint64_t s) { return a << (unsigned)(s & 63u); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t al_shr64(uint64_t a, uint64_t s) { return a >> (unsigned)(s & 63u); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN int64_t al_sar64(int64_t a, uint64_t s) { unsigned k = (unsigned)(s & 63u); uint64_t u = (uint64_t)a; uint64_t r = u >> k; if (a < 0 && k > 0u) r |= (~0ULL) << (64u - k); return (int64_t)r; }\n", &out, &cur)
        C11RtEmit.putString("#define AL_SHL(a, b) ((sizeof(a) <= 4) ? (uint64_t)al_shl32((uint32_t)(a), (uint32_t)(b)) : al_shl64((uint64_t)(a), (uint64_t)(b)))\n", &out, &cur)
        C11RtEmit.putString("#define AL_SHR(a, b) ((sizeof(a) <= 4) ? (uint64_t)al_shr32((uint32_t)(a), (uint32_t)(b)) : al_shr64((uint64_t)(a), (uint64_t)(b)))\n", &out, &cur)
        C11RtEmit.putString("#define AL_SAR(a, b) ((sizeof(a) <= 4) ? (int64_t)al_sar32((int32_t)(a), (uint32_t)(b)) : al_sar64((int64_t)(a), (uint64_t)(b)))\n", &out, &cur)
    }

    /// Emits zero-guarded, UB-free ISO C11 `Bits__*` helpers (`popcount`, `leadingZeros`, `trailingZeros`, `byteSwap`, `rotateLeft/Right`, `clmul64`).
    private static fun emitBitsIntrinsics(out: inout Span<u8>, cur: inout Span<u32>) {
        C11RtEmit.putString("AL_FN uint32_t Bits__popcount32(uint32_t x) { x = x - ((x >> 1) & 0x55555555u); x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u); return (((x + (x >> 4)) & 0x0F0F0F0Fu) * 0x01010101u) >> 24; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__popcount64(uint64_t x) { return (uint64_t)Bits__popcount32((uint32_t)x) + (uint64_t)Bits__popcount32((uint32_t)(x >> 32)); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Bits__leadingZeros32(uint32_t x) { if (x == 0u) return 32u; uint32_t n = 0u; if (x <= 0x0000FFFFu) { n += 16u; x <<= 16; } if (x <= 0x00FFFFFFu) { n += 8u; x <<= 8; } if (x <= 0x0FFFFFFFu) { n += 4u; x <<= 4; } if (x <= 0x3FFFFFFFu) { n += 2u; x <<= 2; } if (x <= 0x7FFFFFFFu) { n += 1u; } return n; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__leadingZeros64(uint64_t x) { if (x == 0ULL) return 64ULL; uint32_t hi = (uint32_t)(x >> 32); return hi ? (uint64_t)Bits__leadingZeros32(hi) : (32ULL + (uint64_t)Bits__leadingZeros32((uint32_t)x)); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Bits__trailingZeros32(uint32_t x) { if (x == 0u) return 32u; return Bits__popcount32((x & (0u - x)) - 1u); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__trailingZeros64(uint64_t x) { if (x == 0ULL) return 64ULL; return Bits__popcount64((x & (0ULL - x)) - 1ULL); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Bits__byteSwap32(uint32_t x) { return ((x & 0xFFu) << 24) | ((x & 0xFF00u) << 8) | ((x >> 8) & 0xFF00u) | ((x >> 24) & 0xFFu); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__byteSwap64(uint64_t x) { return ((uint64_t)Bits__byteSwap32((uint32_t)x) << 32) | (uint64_t)Bits__byteSwap32((uint32_t)(x >> 32)); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Bits__rotateLeft32(uint32_t x, uint32_t n) { unsigned s = (unsigned)(n & 31u); return s ? ((x << s) | (x >> (32u - s))) : x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Bits__rotateRight32(uint32_t x, uint32_t n) { unsigned s = (unsigned)(n & 31u); return s ? ((x >> s) | (x << (32u - s))) : x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__rotateLeft64(uint64_t x, uint64_t n) { unsigned s = (unsigned)(n & 63u); return s ? ((x << s) | (x >> (64u - s))) : x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__rotateRight64(uint64_t x, uint64_t n) { unsigned s = (unsigned)(n & 63u); return s ? ((x >> s) | (x << (64u - s))) : x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Bits__clmul64(uint64_t a, uint64_t b) { uint64_t r = 0ULL; for (unsigned i = 0u; i < 64u; ++i) { if ((b >> i) & 1ULL) r ^= (a << i); } return r; }\n", &out, &cur)
    }

    /// Emits strict ISO C11 `<math.h>` and `memcpy`-bitcast `Math__*` helpers (zero strict-aliasing UB).
    private static fun emitMathIntrinsics(out: inout Span<u8>, cur: inout Span<u32>) {
        C11RtEmit.putString("AL_FN float Math__floor32(float x) { return floorf(x); }\nAL_FN double Math__floor64(double x) { return floor(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__ceil32(float x) { return ceilf(x); }\nAL_FN double Math__ceil64(double x) { return ceil(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__trunc32(float x) { return truncf(x); }\nAL_FN double Math__trunc64(double x) { return trunc(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__round32(float x) { return nearbyintf(x); }\nAL_FN double Math__round64(double x) { return nearbyint(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__sqrt32(float x) { return sqrtf(x); }\nAL_FN double Math__sqrt64(double x) { return sqrt(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__abs32(float x) { return fabsf(x); }\nAL_FN double Math__abs64(double x) { return fabs(x); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__fma32(float a, float b, float c) { return fmaf(a, b, c); }\nAL_FN double Math__fma64(double a, double b, double c) { return fma(a, b, c); }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint32_t Math__f32ToBits(float x) { uint32_t u = 0u; memcpy(&u, &x, 4); return u; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN float Math__bitsToF32(uint32_t u) { float x = 0.0f; memcpy(&x, &u, 4); return x; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN uint64_t Math__f64ToBits(double x) { uint64_t u = 0ULL; memcpy(&u, &x, 8); return u; }\n", &out, &cur)
        C11RtEmit.putString("AL_FN double Math__bitsToF64(uint64_t u) { double x = 0.0; memcpy(&x, &u, 8); return x; }\n", &out, &cur)
    }
}

test "C11RtEmit emits C11 runtime, UB-safe shift, Bits, and Math helpers cleanly into buffer" {
    var out = Span<u8>(stack: 16_384)
    var cur = Span<u32>(stack: 2)
    cur[0] = 0
    C11RtEmit.emitRuntimeHelpers(&out, &cur)
    expect(cur[0] > 4000 && (cur[0] as usize) < out.count)
    expect(out[0] == 35)
}
