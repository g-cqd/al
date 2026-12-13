/// Flat byte-buffer C11 code writer for Stage-1 self-hosting (SH3).
///
/// Zero heap allocations: writes directly into caller-provided `mut out: Span<u8>` using
/// `mut cur: Span<u32>` (`cur[0] = byte_pos`, `cur[1] = indent`, `cur[2] = tmp_id`).
mod bootstrap.emit.c11_buf

use bootstrap.parser.cursor
use bootstrap.sema.symbols

/// Zero-allocation byte writer & C11 type/token emitter.
pub struct C11Buf {
    pub fun put_b(mut out: Span<u8>, mut cur: Span<u32>, _ b: u8) {
        if cur.len == 0 { return }
        let p: usize = cur[0] as usize
        if p < out.len {
            out[p] = b
            cur[0] = (p +% 1) as u32
        }
    }

    /// Emits `len` little-endian ASCII bytes packed in `word`.
    pub fun put_w(mut out: Span<u8>, mut cur: Span<u32>, _ word: u64, len n: usize) {
        if cur.len == 0 { return }
        var p: usize = cur[0] as usize
        for i in 0..n {
            if p < out.len {
                out[p] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
                p = p +% 1
            }
        }
        cur[0] = p as u32
    }

    /// Emits `src[off..off+len]` verbatim into `out` (zero-copy slice).
    pub fun put_slice(_ src: Span<u8>, off: usize, len: usize, mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.len == 0 { return }
        var p: usize = cur[0] as usize
        for i in 0..len {
            if off +% i < src.len && p < out.len {
                out[p] = src[off +% i]
                p = p +% 1
            }
        }
        cur[0] = p as u32
    }

    /// Emits token `ti`'s exact source bytes into `out`.
    pub fun put_tok(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        if (ti as usize) >= tokens.len { return }
        let tok: u64 = tokens[ti as usize]
        C11Buf.put_slice(src, off: tok_off(tok), len: tok_len(tok), mut out, mut cur)
    }

    /// Emits an integer literal token stripping `_` digit separators (`0xFFFF_FFFF` -> `0xFFFFFFFFULL`).
    pub fun put_int_tok(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        if (ti as usize) >= tokens.len || cur.len == 0 { return }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tok_off(tok)
        let len: usize = tok_len(tok)
        var p: usize = cur[0] as usize
        for i in 0..len {
            if off +% i < src.len {
                let b: u8 = src[off +% i]
                if b != 95 && p < out.len {
                    out[p] = b
                    p = p +% 1
                }
            }
        }
        cur[0] = p as u32
        // Append ULL suffix for large (> 9-digit or 0x > 8-digit) literals so C11 never warns on 64-bit constants!
        if len >= 10 { C11Buf.put_w(mut out, mut cur, 0x4C4C55, len: 3) }
    }

    /// Emits `cur[1] * 2` spaces of indentation.
    pub fun put_indent(mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.len < 2 { return }
        let spaces: usize = (cur[1] as usize) *% 2
        for _ in 0..spaces { C11Buf.put_b(mut out, mut cur, 32) }
    }

    /// Emits a decimal `u32`.
    pub fun put_u32(mut out: Span<u8>, mut cur: Span<u32>, _ v: u32) {
        if v == 0 { C11Buf.put_b(mut out, mut cur, 48); return }
        var started: bool = false
        var div: u32 = 1_000_000_000
        for div > 0 limit 12 {
            let d: u32 = (v / div) % 10
            if d > 0 || started {
                C11Buf.put_b(mut out, mut cur, (48 +% d) as u8)
                started = true
            }
            div = div / 10
        }
    }

    /// Emits the exact C11 type spelling for compact `SemaTy` code `ty`.
    pub fun put_c_type(mut out: Span<u8>, mut cur: Span<u32>, _ ty: u32) {
        switch ty {
            case 0 { C11Buf.put_w(mut out, mut cur, 0x64696F76, len: 4) }           // void
            case 1 { C11Buf.put_w(mut out, mut cur, 0x6C6F6F62, len: 4) }           // bool
            case 2 { C11Buf.put_w(mut out, mut cur, 0x745F38746E6975, len: 7) }     // uint8_t
            case 3 {
                C11Buf.put_w(mut out, mut cur, 0x3631746E6975, len: 6)              // uint16
                C11Buf.put_w(mut out, mut cur, 0x745F, len: 2)                      // _t
            }
            case 4 {
                C11Buf.put_w(mut out, mut cur, 0x3233746E6975, len: 6)              // uint32
                C11Buf.put_w(mut out, mut cur, 0x745F, len: 2)
            }
            case 5 {
                C11Buf.put_w(mut out, mut cur, 0x3436746E6975, len: 6)              // uint64
                C11Buf.put_w(mut out, mut cur, 0x745F, len: 2)
            }
            case 6 { C11Buf.put_w(mut out, mut cur, 0x745F3233746E69, len: 7) }     // int32_t
            case 7 { C11Buf.put_w(mut out, mut cur, 0x745F3436746E69, len: 7) }     // int64_t
            case 8 { C11Buf.put_w(mut out, mut cur, 0x745F657A6973, len: 6) }       // size_t
            case 9 {
                C11Buf.put_w(mut out, mut cur, 0x632074736E6F63, len: 7)            // "const c"
                C11Buf.put_w(mut out, mut cur, 0x2A20726168, len: 5)                // "har *"
            }
            case 10 {
                C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C61, len: 7)            // al_span
                C11Buf.put_w(mut out, mut cur, 0x38755F, len: 3)                    // _u8
            }
            case 11 {
                C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C61, len: 7)
                C11Buf.put_w(mut out, mut cur, 0x3233755F, len: 4)                  // _u32
            }
            case 12 {
                C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C61, len: 7)
                C11Buf.put_w(mut out, mut cur, 0x3436755F, len: 4)                  // _u64
            }
            case 13 {
                C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C61, len: 7)
                C11Buf.put_w(mut out, mut cur, 0x3436695F, len: 4)                  // _i64
            }
            default {
                C11Buf.put_w(mut out, mut cur, 0x3436746E6975, len: 6)
                C11Buf.put_w(mut out, mut cur, 0x745F, len: 2)
            }
        }
    }

    private fun put_span_typedef(mut out: Span<u8>, mut cur: Span<u32>, elem_ty: u32, span_ty: u32) {
        // "typedef struct { T *ptr; size_t len; } al_span_X;\n"
        C11Buf.put_w(mut out, mut cur, 0x2066656465707974, len: 8)   // "typedef "
        C11Buf.put_w(mut out, mut cur, 0x7B20746375727473, len: 8)   // "struct {"
        C11Buf.put_b(mut out, mut cur, 32)
        C11Buf.put_c_type(mut out, mut cur, elem_ty)
        C11Buf.put_w(mut out, mut cur, 0x203B7274702A20, len: 7)     // " *ptr; "
        C11Buf.put_w(mut out, mut cur, 0x20745F657A6973, len: 7)     // "size_t "
        C11Buf.put_w(mut out, mut cur, 0x207D203B6E656C, len: 7)     // "len; } "
        C11Buf.put_c_type(mut out, mut cur, span_ty)
        C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)               // ";\n"
    }

    /// Emits standard C11 `#include` prelude and `al_span_u8/u32/u64/i64` typedefs.
    pub fun put_prelude(mut out: Span<u8>, mut cur: Span<u32>) {
        // #include <stdint.h>\n#include <stddef.h>\n#include <stdbool.h>\n
        C11Buf.put_w(mut out, mut cur, 0x64756C636E6923, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x6474733C2065, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x0A3E682E746E69, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x64756C636E6923, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x6474733C2065, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x0A3E682E666564, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x64756C636E6923, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x6474733C2065, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x3E682E6C6F6F62, len: 7)
        C11Buf.put_b(mut out, mut cur, 10)
        C11Buf.put_span_typedef(mut out, mut cur, elem_ty: SemaTy.ty_u8(), span_ty: SemaTy.ty_span_u8())
        C11Buf.put_span_typedef(mut out, mut cur, elem_ty: SemaTy.ty_u32(), span_ty: SemaTy.ty_span_u32())
        C11Buf.put_span_typedef(mut out, mut cur, elem_ty: SemaTy.ty_u64(), span_ty: SemaTy.ty_span_u64())
        C11Buf.put_span_typedef(mut out, mut cur, elem_ty: SemaTy.ty_i64(), span_ty: SemaTy.ty_span_i64())
        // #if defined(__GNUC__) || defined(__clang__)
        // #define AL_FN static inline __attribute__((unused))
        // #else
        // #define AL_FN static inline
        // #endif
        C11Buf.put_w(mut out, mut cur, 0x66656420666923, len: 7)    // "#if def"
        C11Buf.put_w(mut out, mut cur, 0x5F2864656E69, len: 6)      // "ined(_"
        C11Buf.put_w(mut out, mut cur, 0x5F5F43554E475F, len: 7)    // "_GNUC__"
        C11Buf.put_w(mut out, mut cur, 0x64207C7C2029, len: 6)      // ") || d"
        C11Buf.put_w(mut out, mut cur, 0x2864656E696665, len: 7)    // "efined("
        C11Buf.put_w(mut out, mut cur, 0x676E616C635F5F, len: 7)    // "__clang"
        C11Buf.put_w(mut out, mut cur, 0x0A295F5F, len: 4)          // "__)\n"
        C11Buf.put_w(mut out, mut cur, 0x656E6966656423, len: 7)    // "#define"
        C11Buf.put_w(mut out, mut cur, 0x204E465F4C4120, len: 7)    // " AL_FN "
        C11Buf.put_w(mut out, mut cur, 0x20636974617473, len: 7)    // "static "
        C11Buf.put_w(mut out, mut cur, 0x20656E696C6E69, len: 7)    // "inline "
        C11Buf.put_w(mut out, mut cur, 0x727474615F5F, len: 6)      // "__attr"
        C11Buf.put_w(mut out, mut cur, 0x5F5F6574756269, len: 7)    // "ibute__"
        C11Buf.put_w(mut out, mut cur, 0x646573756E752828, len: 8)  // "((unused"
        C11Buf.put_w(mut out, mut cur, 0x0A2929, len: 3)            // "))\n"
        C11Buf.put_w(mut out, mut cur, 0x0A65736C6523, len: 6)      // "#else\n"
        C11Buf.put_w(mut out, mut cur, 0x656E6966656423, len: 7)    // "#define"
        C11Buf.put_w(mut out, mut cur, 0x204E465F4C4120, len: 7)    // " AL_FN "
        C11Buf.put_w(mut out, mut cur, 0x20636974617473, len: 7)    // "static "
        C11Buf.put_w(mut out, mut cur, 0x0A656E696C6E69, len: 7)    // "inline\n"
        C11Buf.put_w(mut out, mut cur, 0x0A6669646E6523, len: 7)    // "#endif\n"
        // AL_FN uint8_t RawBuf__str_byte(const char *s, size_t i) { return (uint8_t)s[i]; }\n
        C11Buf.put_w(mut out, mut cur, 0x204E465F4C41, len: 6)      // "AL_FN "
        C11Buf.put_w(mut out, mut cur, 0x745F38746E6975, len: 7)    // "uint8_t"
        C11Buf.put_w(mut out, mut cur, 0x4277615220, len: 5)        // " RawB"
        C11Buf.put_w(mut out, mut cur, 0x74735F5F6675, len: 6)      // "uf__st"
        C11Buf.put_w(mut out, mut cur, 0x657479625F72, len: 6)      // "r_byte"
        C11Buf.put_w(mut out, mut cur, 0x74736E6F6328, len: 6)      // "(const"
        C11Buf.put_w(mut out, mut cur, 0x7261686320, len: 5)        // " char"
        C11Buf.put_w(mut out, mut cur, 0x202C732A20, len: 5)        // " *s, "
        C11Buf.put_w(mut out, mut cur, 0x20745F657A6973, len: 7)    // "size_t "
        C11Buf.put_w(mut out, mut cur, 0x72207B202969, len: 6)      // "i) { r"
        C11Buf.put_w(mut out, mut cur, 0x6E72757465, len: 5)        // "eturn"
        C11Buf.put_w(mut out, mut cur, 0x6E69752820, len: 5)        // " (uin"
        C11Buf.put_w(mut out, mut cur, 0x29745F3874, len: 5)        // "t8_t)"
        C11Buf.put_w(mut out, mut cur, 0x3B5D695B73, len: 5)        // "s[i];"
        C11Buf.put_w(mut out, mut cur, 0x0A7D20, len: 3)            // " }\n"
    }

    /// Emits either a built-in C11 type or a user-defined struct type name directly from `src`.
    pub fun put_type_node(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ ty_node: u32,
        mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let ty: u32 = SemaTable.resolve_type(src, tokens, ast, ty_node)
        if ty == SemaTy.ty_user() && ty_node != 0 {
            C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, ty_node), mut out, mut cur)
        } else {
            C11Buf.put_c_type(mut out, mut cur, ty == 0 ? SemaTy.ty_void() : ty)
        }
        ty
    }
}
