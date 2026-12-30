/// Flat byte-buffer C11 code writer for Stage-1 self-hosting (SH3).
///
/// Zero heap allocations: writes directly into caller-provided `mut out: Span<u8>` using
/// `mut cur: Span<u32>` (`cur[0] = byte_pos`, `cur[1] = indent`, `cur[2] = tmp_id`).
proven mod compiler.emit.c11_buf

use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Zero-allocation byte writer & C11 type/token emitter.
pub struct C11Buf {
    pub static fun putB(out: inout Span<u8>, cur: inout Span<u32>, _ b: u8) {
        if cur.count == 0 {
            return
        }
        let p = cur[0] as usize
        if p < out.count {
            out[p] = b
            cur[0] = (p +% 1) as u32
        }
    }

    /// Emits `len` little-endian ASCII bytes packed in `word`.
    pub static fun putW(out: inout Span<u8>, cur: inout Span<u32>, _ word: u64, len n: usize) {
        if cur.count == 0 {
            return
        }
        var p = cur[0] as usize
        for i in 0..n {
            if p < out.count {
                out[p] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
                p +%= 1
            }
        }
        cur[0] = p as u32
    }

    /// Emits `src[off..off+len]` verbatim into `out` (zero-copy slice).
    pub static fun putSlice(_ src: Span<u8>, off: usize, len: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 {
            return
        }
        var p = cur[0] as usize
        for i in 0..len {
            if off +% i < src.count && p < out.count {
                out[p] = src[off +% i]
                p +%= 1
            }
        }
        cur[0] = p as u32
    }

    /// Emits token `ti`'s exact source bytes into `out`.
    pub static fun putToken(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if (ti as usize) >= tokens.count {
            return
        }
        let tok: u64 = tokens[ti as usize]
        C11Buf.putSlice(src, off: tokenOffset(tok), len: tokenLength(tok), &out, &cur)
    }

    /// Emits an integer literal token stripping `_` digit separators (`0xFFFF_FFFF` -> `0xFFFFFFFFULL`).
    pub static fun putIntToken(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if (ti as usize) >= tokens.count || cur.count == 0 {
            return
        }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var p = cur[0] as usize
        var isFloat = false
        for i in 0..len {
            if off +% i < src.count {
                let b: u8 = src[off +% i]
                if b == 46 || b == 101 || b == 69 { isFloat = true }
                if b != 95 && p < out.count {
                    out[p] = b
                    p +%= 1
                }
            }
        }
        cur[0] = p as u32
        // Append ULL suffix for large integer literals only (never float literals like 4294967296.0).
        if !isFloat && len >= 10 {
            C11Buf.putW(&out, &cur, 0x4C4C55, len: 3)
        }
    }

    /// Emits `cur[1] * 2` spaces of indentation.
    pub static fun putIndent(out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 2 {
            return
        }
        let spaces: usize = (cur[1] as usize) *% 2
        for _ in 0..spaces {
            C11Buf.putB(&out, &cur, 32)
        }
    }

    /// Emits a decimal `u32` with a zero-alloc fast path for `< 1000` (99.9% of SSA vregs & labels).
    pub static fun putU32(out: inout Span<u8>, cur: inout Span<u32>, _ v: u32) {
        if cur.count == 0 {
            return
        }
        var p = cur[0] as usize
        if v < 10 {
            if p < out.count {
                out[p] = (48 +% v) as u8
                cur[0] = (p +% 1) as u32
            }
            return
        }
        if v < 100 {
            let d0: u32 = v / 10
            if p +% 1 < out.count {
                out[p] = (48 +% d0) as u8
                out[p +% 1] = (48 +% (v -% d0 *% 10)) as u8
                cur[0] = (p +% 2) as u32
            }
            return
        }
        if v < 1000 {
            let d0: u32 = v / 100
            let rem: u32 = v -% d0 *% 100
            let d1: u32 = rem / 10
            if p +% 2 < out.count {
                out[p] = (48 +% d0) as u8
                out[p +% 1] = (48 +% d1) as u8
                out[p +% 2] = (48 +% (rem -% d1 *% 10)) as u8
                cur[0] = (p +% 3) as u32
            }
            return
        }
        var started = false
        var div: u32 = 1_000_000_000
        while div > 0 limit 24 {
            let d: u32 = (v / div) % 10
            if d > 0 || started {
                if p < out.count {
                    out[p] = (48 +% d) as u8
                    p +%= 1
                }
                started = true
            }
            div = div / 10
        }
        cur[0] = p as u32
    }

    /// Emits a full 64-bit unsigned decimal integer (`0..18446744073709551615`) without `u32` truncation.
    pub static fun putU64(out: inout Span<u8>, cur: inout Span<u32>, _ v: u64) {
        if cur.count == 0 { return }
        if v <= 0xFFFF_FFFF { C11Buf.putU32(&out, &cur, v as u32)
            return }
        var digits = Span<u8>(stack: 24)
        var n: usize = 0
        var rem: u64 = v
        while rem > 0 && n < 24 limit 24 {
            digits[n] = (48 +% (rem % 10)) as u8
            rem = rem / 10
            n +%= 1
        }
        var p = cur[0] as usize
        while n > 0 limit 24 {
            n -%= 1
            if p < out.count { out[p] = digits[n]
                p +%= 1 }
        }
        cur[0] = p as u32
    }

    /// Emits a string literal token, lowering `b"..."` to `AL_BSPAN("...")` for C11 byte spans.
    pub static fun putStringLit(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if (tokIdx as usize) < tokens.count {
            let t: u64 = tokens[tokIdx as usize]
            let off: usize = tokenOffset(t)
            let len: usize = tokenLength(t)
            if len >= 3 && off +% len <= src.count && src[off] == 'b' && src[off +% 1] == '"' {
                C11Buf.putW(&out, &cur, 0x4E415053425F4C41, len: 8)
                C11Buf.putB(&out, &cur, '(')
                for i in 1..len {
                    C11Buf.putB(&out, &cur, src[off +% i])
                }
                C11Buf.putB(&out, &cur, ')')
                return
            }
        }
        C11Buf.putToken(src, tokens, tokIdx, &out, &cur)
    }

    /// Emits `(<CType>)(uintptr_t)(` prefix for pointer/address casts or `(<CType>)(` for ordinary casts.
    pub static fun putCastPrefix(_ ty: u32, withUintptr: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putW(&out, &cur, 0x2828, len: 2)
        C11Buf.putCType(&out, &cur, ty)
        C11Buf.putB(&out, &cur, 41)
        if withUintptr {
            C11Buf.putW(&out, &cur, 0x727470746E697528, len: 8)
            C11Buf.putW(&out, &cur, 0x29745F, len: 3)
        }
        C11Buf.putB(&out, &cur, 40)
    }

    /// Returns `true` when `ty` is `Str` (`9`) or a typed raw pointer `*T` (`30..39`).
    pub static fun isPtrSemaTy(_ ty: u32) -> bool {
        ty == 9 || (ty >= 30 && ty <= 39)
    }

    /// Returns `true` when `ty` is a pointer or 64-bit address integer requiring `(uintptr_t)` bridging in C11.
    pub static fun isPtrOrAddrSemaTy(_ ty: u32) -> bool {
        C11Buf.isPtrSemaTy(ty) || ty == SemaTy.typeU64 || ty == SemaTy.typeUsize
    }

    private static fun putPtrCType(out: inout Span<u8>, cur: inout Span<u32>, _ ty: u32) {
        switch ty {
            case 31 { C11Buf.putCType(&out, &cur, 4) }
            case 32 { C11Buf.putCType(&out, &cur, 5) }
            case 33 { C11Buf.putCType(&out, &cur, 6) }
            case 34 { C11Buf.putCType(&out, &cur, 7) }
            case 35 { C11Buf.putW(&out, &cur, 0x74616F6C66, len: 5) }
            case 36 { C11Buf.putW(&out, &cur, 0x656C62756F64, len: 6) }
            case 37 { C11Buf.putCType(&out, &cur, 3) }
            case 38 { C11Buf.putCType(&out, &cur, 41) }
            case 39 { C11Buf.putCType(&out, &cur, 40) }
            default { C11Buf.putCType(&out, &cur, 2) }
        }
        C11Buf.putW(&out, &cur, 0x2A20, len: 2)
    }

    /// Emits the exact C11 type spelling for compact `SemaTy` code `ty`.
    pub static fun putCType(out: inout Span<u8>, cur: inout Span<u32>, _ ty: u32) {
        if ty >= 30 && ty <= 39 {
            C11Buf.putPtrCType(&out, &cur, ty)
            return
        }
        switch ty {
            case 0 { C11Buf.putW(&out, &cur, 0x64696F76, len: 4) } // void
            case 1 { C11Buf.putW(&out, &cur, 0x6C6F6F62, len: 4) } // bool
            case 2 { C11Buf.putW(&out, &cur, 0x745F38746E6975, len: 7) } // uint8_t
            case 3 {
                C11Buf.putW(&out, &cur, 0x3631746E6975, len: 6) // uint16
                C11Buf.putW(&out, &cur, 0x745F, len: 2) // _t
            }
            case 4 {
                C11Buf.putW(&out, &cur, 0x3233746E6975, len: 6) // uint32
                C11Buf.putW(&out, &cur, 0x745F, len: 2)
            }
            case 5 {
                C11Buf.putW(&out, &cur, 0x3436746E6975, len: 6) // uint64
                C11Buf.putW(&out, &cur, 0x745F, len: 2)
            }
            case 6 { C11Buf.putW(&out, &cur, 0x745F3233746E69, len: 7) } // int32_t
            case 7 { C11Buf.putW(&out, &cur, 0x745F3436746E69, len: 7) } // int64_t
            case 8 { C11Buf.putW(&out, &cur, 0x745F657A6973, len: 6) } // size_t
            case 9 {
                C11Buf.putW(&out, &cur, 0x632074736E6F63, len: 7) // "const c"
                C11Buf.putW(&out, &cur, 0x2A20726168, len: 5) // "har *"
            }
            case 10 {
                C11Buf.putW(&out, &cur, 0x6E6170735F6C61, len: 7) // al_span
                C11Buf.putW(&out, &cur, 0x38755F, len: 3) // _u8
            }
            case 11, 28 {
                C11Buf.putW(&out, &cur, 0x6E6170735F6C61, len: 7)
                C11Buf.putW(&out, &cur, 0x3233755F, len: 4) // _u32
            }
            case 12 {
                C11Buf.putW(&out, &cur, 0x6E6170735F6C61, len: 7)
                C11Buf.putW(&out, &cur, 0x3436755F, len: 4) // _u64
            }
            case 19 { C11Buf.putW(&out, &cur, 0x74616F6C66, len: 5) } // float
            case 20 { C11Buf.putW(&out, &cur, 0x656C62756F64, len: 6) } // double
            case 23 {
                C11Buf.putW(&out, &cur, 0x6E6170735F6C61, len: 7)
                C11Buf.putW(&out, &cur, 0x3436695F, len: 4) // _i64
            }
            case 24 {
                C11Buf.putW(&out, &cur, 0x6E6170735F6C61, len: 7)
                C11Buf.putW(&out, &cur, 0x3436755F, len: 4) // _u64 (usize)
            }
            case 40 { C11Buf.putW(&out, &cur, 0x745F38746E69, len: 6) } // int8_t
            case 41 { C11Buf.putW(&out, &cur, 0x745F3631746E69, len: 7) } // int16_t
            default {
                C11Buf.putW(&out, &cur, 0x3436746E6975, len: 6)
                C11Buf.putW(&out, &cur, 0x745F, len: 2)
            }
        }
    }

    private static fun putSpanTypedef(out: inout Span<u8>, cur: inout Span<u32>, elementType: u32, spanType: u32) {
        // "typedef struct { T *ptr; size_t count; } al_span_X;\n"
        C11Buf.putW(&out, &cur, 0x2066656465707974, len: 8) // "typedef "
        C11Buf.putW(&out, &cur, 0x7B20746375727473, len: 8) // "struct {"
        C11Buf.putB(&out, &cur, 32)
        C11Buf.putCType(&out, &cur, elementType)
        C11Buf.putW(&out, &cur, 0x203B7274702A20, len: 7) // " *ptr; "
        C11Buf.putW(&out, &cur, 0x20745F657A6973, len: 7) // "size_t "
        C11Buf.putW(&out, &cur, 0x7D203B746E756F63, len: 8) // "count; }"
        C11Buf.putB(&out, &cur, 32)
        C11Buf.putCType(&out, &cur, spanType)
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2) // ";\n"
    }

    /// Emits standard C11 `#include` prelude, `#pragma STDC FP_CONTRACT OFF`, and `al_span_u8/u32/u64/i64` typedefs.
    pub static fun putPrelude(out: inout Span<u8>, cur: inout Span<u32>) {
        // #ifndef _POSIX_C_SOURCE\n#define _POSIX_C_SOURCE 200809L\n#endif\n#pragma STDC FP_CONTRACT OFF\n
        let pfx: Span<u8> = b"#ifndef _POSIX_C_SOURCE\n#define _POSIX_C_SOURCE 200809L\n#endif\n#if defined(__clang__)\n#pragma STDC FP_CONTRACT OFF\n#endif\n"
        for i in 0..pfx.count {
            C11Buf.putB(&out, &cur, pfx[i])
        }
        // #include <stdint.h>\n#include <stddef.h>\n#include <stdbool.h>\n
        C11Buf.putW(&out, &cur, 0x64756C636E6923, len: 7)
        C11Buf.putW(&out, &cur, 0x6474733C2065, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3E682E746E69, len: 7)
        C11Buf.putW(&out, &cur, 0x64756C636E6923, len: 7)
        C11Buf.putW(&out, &cur, 0x6474733C2065, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3E682E666564, len: 7)
        C11Buf.putW(&out, &cur, 0x64756C636E6923, len: 7)
        C11Buf.putW(&out, &cur, 0x6474733C2065, len: 6)
        C11Buf.putW(&out, &cur, 0x3E682E6C6F6F62, len: 7)
        C11Buf.putB(&out, &cur, 10)
        C11Buf.putSpanTypedef(&out, &cur, elementType: SemaTy.typeU8, spanType: SemaTy.typeSpanU8)
        C11Buf.putSpanTypedef(&out, &cur, elementType: SemaTy.typeU32, spanType: SemaTy.typeSpanU32)
        C11Buf.putSpanTypedef(&out, &cur, elementType: SemaTy.typeU64, spanType: SemaTy.typeSpanU64)
        C11Buf.putSpanTypedef(&out, &cur, elementType: SemaTy.typeI64, spanType: SemaTy.typeSpanI64)
        // #if defined(__GNUC__) || defined(__clang__)
        // #define AL_FN static inline __attribute__((unused))
        // #else
        // #define AL_FN static inline
        // #endif
        C11Buf.putW(&out, &cur, 0x66656420666923, len: 7) // "#if def"
        C11Buf.putW(&out, &cur, 0x5F2864656E69, len: 6) // "ined(_"
        C11Buf.putW(&out, &cur, 0x5F5F43554E475F, len: 7) // "_GNUC__"
        C11Buf.putW(&out, &cur, 0x64207C7C2029, len: 6) // ") || d"
        C11Buf.putW(&out, &cur, 0x2864656E696665, len: 7) // "efined("
        C11Buf.putW(&out, &cur, 0x676E616C635F5F, len: 7) // "__clang"
        C11Buf.putW(&out, &cur, 0x0A295F5F, len: 4) // "__)\n"
        C11Buf.putW(&out, &cur, 0x656E6966656423, len: 7) // "#define"
        C11Buf.putW(&out, &cur, 0x204E465F4C4120, len: 7) // " AL_FN "
        C11Buf.putW(&out, &cur, 0x20636974617473, len: 7) // "static "
        C11Buf.putW(&out, &cur, 0x20656E696C6E69, len: 7) // "inline "
        C11Buf.putW(&out, &cur, 0x727474615F5F, len: 6) // "__attr"
        C11Buf.putW(&out, &cur, 0x5F5F6574756269, len: 7) // "ibute__"
        C11Buf.putW(&out, &cur, 0x646573756E752828, len: 8) // "((unused"
        C11Buf.putW(&out, &cur, 0x0A2929, len: 3) // "))\n"
        C11Buf.putW(&out, &cur, 0x0A65736C6523, len: 6) // "#else\n"
        C11Buf.putW(&out, &cur, 0x656E6966656423, len: 7) // "#define"
        C11Buf.putW(&out, &cur, 0x204E465F4C4120, len: 7) // " AL_FN "
        C11Buf.putW(&out, &cur, 0x20636974617473, len: 7) // "static "
        C11Buf.putW(&out, &cur, 0x0A656E696C6E69, len: 7) // "inline\n"
        C11Buf.putW(&out, &cur, 0x0A6669646E6523, len: 7) // "#endif\n"
    }

    /// Emits either a built-in C11 type or a user-defined struct type name directly from `src`.
    pub static fun putTypeNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let ty: u32 = SemaTable.resolveType(src, tokens, ast, typeNode)
        if ty >= 13 && ty <= 16 && typeNode != 0 {
            C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, typeNode), &out, &cur)
        } else {
            C11Buf.putCType(&out, &cur, ty == 0 ? SemaTy.typeVoid : ty)
        }
        ty
    }
}

test "C11Buf writes packed words, bytes, and prelude headers without overflow" {
    var out = Span<u8>(stack: 64)
    var cur = Span<u32>(stack: 4)
    cur[0] = 0
    C11Buf.putW(&out, &cur, 0x6F6C6C6568, len: 5)
    C11Buf.putB(&out, &cur, '!')
    expect(cur[0] == 6 && out[0] == 'h' && out[4] == 'o' && out[5] == '!')
    var hdr = Span<u8>(stack: 512)
    cur[0] = 0
    C11Buf.putPrelude(&hdr, &cur)
    expect(cur[0] > 100 && hdr[0] == '#' && hdr[1] == 'i')
}
