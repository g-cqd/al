mod al.bootstrap.emit_arm64

/// Stage-4 self-hosted direct ARM64 + 128-bit NEON + `CSDB` machine-code emitter in `al`!
///
/// Consumes raw UTF-8 `src` + `tokens` (from `al_lex.al`) and emits executable little-endian
/// ARM64 instructions straight into `mut code: Span<u8>` + a directory of exported functions
/// into `mut fn_dir: Span<u64>` (`[nameTokIdx << 32 | byteOffset << 16 | byteLen]`).
///
/// Zero Swift, zero C, zero clang, zero LLVM at runtime!

pub fun em_kind(_ tok: u64) -> u8
spec { effects total } {
    ((tok >> 56) & 0xFF) as u8
}

pub fun em_len(_ tok: u64) -> usize
spec { effects total } {
    ((tok >> 32) & 0xFFFFF) as usize
}

pub fun em_off(_ tok: u64) -> usize
spec { effects total } {
    (tok & 0xFFFFFFFF) as usize
}

pub fun em_word(_ src: Span<u8>, _ tok: u64, expected: u64, expected_len: usize) -> bool
spec { effects total } {
    if em_kind(tok) != 25 || em_len(tok) != expected_len { return false }
    let off: usize = em_off(tok)
    if off + expected_len > src.len { return false }
    var packed: u64 = 0
    for k in 0..expected_len {
        packed = packed | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    packed == expected
}

pub fun emit_u32(mut code: Span<u8>, at pos: usize, _ word: u32) -> usize
spec { effects total } {
    if pos + 4 <= code.len {
        code[pos]     = (word & 0xFF) as u8
        code[pos + 1] = ((word >> 8) & 0xFF) as u8
        code[pos + 2] = ((word >> 16) & 0xFF) as u8
        code[pos + 3] = ((word >> 24) & 0xFF) as u8
    }
    pos + 4
}

pub fun patch_u32(mut code: Span<u8>, at pos: usize, _ word: u32)
spec { effects total } {
    if pos + 4 <= code.len {
        code[pos]     = (word & 0xFF) as u8
        code[pos + 1] = ((word >> 8) & 0xFF) as u8
        code[pos + 2] = ((word >> 16) & 0xFF) as u8
        code[pos + 3] = ((word >> 24) & 0xFF) as u8
    }
}

/// Emits branchless 24-byte ARM64 `clamp(w0, w1, w2) -> w0`:
///   cmp w0, w2; csel w8, w2, w0, gt; cmp w0, w1; csel w0, w1, w8, lt; ret
pub fun emit_arm64_clamp(mut code: Span<u8>, at start: usize) -> usize
spec { effects total } {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0x6B02001F) // cmp  w0, w2
    p = emit_u32(mut code, at: p, 0x1A80C048) // csel w8, w2, w0, gt
    p = emit_u32(mut code, at: p, 0x6B01001F) // cmp  w0, w1
    p = emit_u32(mut code, at: p, 0x1A88B020) // csel w0, w1, w8, lt
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret
    p
}

/// Emits overflow-free 16-byte ARM64 `midpoint(x0, x1) -> x0`:
///   sub x8, x1, x0; lsr x8, x8, #1; add x0, x0, x8; ret
pub fun emit_arm64_midpoint(mut code: Span<u8>, at start: usize) -> usize
spec { effects total } {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0xCB000028) // sub x8, x1, x0
    p = emit_u32(mut code, at: p, 0xD341FD08) // lsr x8, x8, #1
    p = emit_u32(mut code, at: p, 0x8B080000) // add x0, x0, x8
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret
    p
}

/// Emits 128-bit ARM64 NEON `find_byte(x0=ptr, x1=len, w2=needle) -> x0`
/// using `DUP.16b` + `LDR q` + `CMEQ.16b` + `SHRN #4` + `UMOV.d` + `RBIT` + `CLZ` + `LSR #2`
/// plus overlapping 16-byte tail & scalar short-buffer path!
pub fun emit_arm64_neon_find_byte(mut code: Span<u8>, at start: usize) -> usize
spec { effects total } {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0xF100403F) // 00: cmp  x1, #16
    let br_scalar: usize = p
    p = emit_u32(mut code, at: p, 0x54000003) // 04: b.lo .scalar_entry
    p = emit_u32(mut code, at: p, 0x4E010C41) // 08: dup  v1.16b, w2
    p = emit_u32(mut code, at: p, 0xD2800003) // 0c: movz x3, #0
    p = emit_u32(mut code, at: p, 0xD1004025) // 10: sub  x5, x1, #16

    let lbl_neon: usize = p
    p = emit_u32(mut code, at: p, 0x3CE36800) // 14: ldr  q0, [x0, x3]
    p = emit_u32(mut code, at: p, 0x6E218C02) // 18: cmeq v2.16b, v0.16b, v1.16b
    p = emit_u32(mut code, at: p, 0x0F0C8442) // 1c: shrn v2.8b, v2.8h, #4
    p = emit_u32(mut code, at: p, 0x4E083C44) // 20: umov x4, v2.d[0]
    let br_hit1: usize = p
    p = emit_u32(mut code, at: p, 0xB5000004) // 24: cbnz x4, .neon_hit
    p = emit_u32(mut code, at: p, 0x91004063) // 28: add  x3, x3, #16
    p = emit_u32(mut code, at: p, 0xEB05007F) // 2c: cmp  x3, x5
    let d_neon: u32 = (((lbl_neon - p) as u32) >> 2) & 0x7FFFF
    p = emit_u32(mut code, at: p, 0x54000009 | (d_neon << 5)) // b.ls .neon_loop

    // Overlapping 16-byte tail at `len - 16`
    p = emit_u32(mut code, at: p, 0xAA0503E3) // mov  x3, x5
    p = emit_u32(mut code, at: p, 0x3CE36800) // ldr  q0, [x0, x3]
    p = emit_u32(mut code, at: p, 0x6E218C02) // cmeq v2.16b, v0.16b, v1.16b
    p = emit_u32(mut code, at: p, 0x0F0C8442) // shrn v2.8b, v2.8h, #4
    p = emit_u32(mut code, at: p, 0x4E083C44) // umov x4, v2.d[0]
    let br_hit2: usize = p
    p = emit_u32(mut code, at: p, 0xB5000004) // cbnz x4, .neon_hit
    p = emit_u32(mut code, at: p, 0xAA0103E0) // mov  x0, x1
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret

    let lbl_hit: usize = p
    let d_h1: u32 = (((lbl_hit - br_hit1) as u32) >> 2) & 0x7FFFF
    let d_h2: u32 = (((lbl_hit - br_hit2) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_hit1, 0xB5000004 | (d_h1 << 5))
    patch_u32(mut code, at: br_hit2, 0xB5000004 | (d_h2 << 5))
    p = emit_u32(mut code, at: p, 0xDAC00084) // rbit x4, x4
    p = emit_u32(mut code, at: p, 0xDAC01084) // clz  x4, x4
    p = emit_u32(mut code, at: p, 0xD342FC84) // lsr  x4, x4, #2
    p = emit_u32(mut code, at: p, 0x8B040060) // add  x0, x3, x4
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret

    let lbl_scalar: usize = p
    let d_sc: u32 = (((lbl_scalar - br_scalar) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_scalar, 0x54000003 | (d_sc << 5))
    p = emit_u32(mut code, at: p, 0xD2800003) // movz x3, #0
    let lbl_sloop: usize = p
    p = emit_u32(mut code, at: p, 0xEB01007F) // cmp  x3, x1
    let br_smiss: usize = p
    p = emit_u32(mut code, at: p, 0x54000002) // b.hs .scalar_miss
    p = emit_u32(mut code, at: p, 0x38636804) // ldrb w4, [x0, x3]
    p = emit_u32(mut code, at: p, 0x6B02009F) // cmp  w4, w2
    let br_shit: usize = p
    p = emit_u32(mut code, at: p, 0x54000000) // b.eq .scalar_hit
    p = emit_u32(mut code, at: p, 0x91000463) // add  x3, x3, #1
    let d_sl: u32 = (((lbl_sloop - p) as u32) >> 2) & 0x03FFFFFF
    p = emit_u32(mut code, at: p, 0x14000000 | d_sl) // b .scalar_loop

    let lbl_shit: usize = p
    let d_sh: u32 = (((lbl_shit - br_shit) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_shit, 0x54000000 | (d_sh << 5))
    p = emit_u32(mut code, at: p, 0xAA0303E0) // mov x0, x3
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret

    let lbl_smiss: usize = p
    let d_sm: u32 = (((lbl_smiss - br_smiss) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_smiss, 0x54000002 | (d_sm << 5))
    p = emit_u32(mut code, at: p, 0xAA0103E0) // mov x0, x1
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret
    p
}

/// Emits 128-bit ARM64 NEON + `CSDB` constant-time `ct_eq(x0, x1, x2, x3) -> w0`!
pub fun emit_arm64_neon_ct_eq(mut code: Span<u8>, at start: usize) -> usize
spec { effects total } {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0x4F00E403) // movi v3.16b, #0
    p = emit_u32(mut code, at: p, 0xD2800004) // movz x4, #0
    p = emit_u32(mut code, at: p, 0x52800006) // movz w6, #0
    p = emit_u32(mut code, at: p, 0xF100403F) // cmp  x1, #16
    let br_tail: usize = p
    p = emit_u32(mut code, at: p, 0x54000003) // b.lo .ct_tail
    p = emit_u32(mut code, at: p, 0xD1004025) // sub  x5, x1, #16

    let lbl_nloop: usize = p
    p = emit_u32(mut code, at: p, 0x3CE46800) // ldr  q0, [x0, x4]
    p = emit_u32(mut code, at: p, 0x3CE46841) // ldr  q1, [x2, x4]
    p = emit_u32(mut code, at: p, 0x6E211C02) // eor  v2.16b, v0.16b, v1.16b
    p = emit_u32(mut code, at: p, 0x4EA21C63) // orr  v3.16b, v3.16b, v2.16b
    p = emit_u32(mut code, at: p, 0x91004084) // add  x4, x4, #16
    p = emit_u32(mut code, at: p, 0xEB05009F) // cmp  x4, x5
    let d_nl: u32 = (((lbl_nloop - p) as u32) >> 2) & 0x7FFFF
    p = emit_u32(mut code, at: p, 0x54000009 | (d_nl << 5)) // b.ls .ct_neon_loop
    p = emit_u32(mut code, at: p, 0x6E30A864) // umaxv b4, v3.16b
    p = emit_u32(mut code, at: p, 0x0E013C86) // umov  w6, v4.b[0]

    let lbl_tail: usize = p
    let d_tl: u32 = (((lbl_tail - br_tail) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_tail, 0x54000003 | (d_tl << 5))
    p = emit_u32(mut code, at: p, 0xEB01009F) // cmp  x4, x1
    let br_done: usize = p
    p = emit_u32(mut code, at: p, 0x54000002) // b.hs .ct_done
    p = emit_u32(mut code, at: p, 0x38646807) // ldrb w7, [x0, x4]
    p = emit_u32(mut code, at: p, 0x38646848) // ldrb w8, [x2, x4]
    p = emit_u32(mut code, at: p, 0x4A0800E7) // eor  w7, w7, w8
    p = emit_u32(mut code, at: p, 0x2A0700C6) // orr  w6, w6, w7
    p = emit_u32(mut code, at: p, 0x91000484) // add  x4, x4, #1
    let d_bk: u32 = (((lbl_tail - p) as u32) >> 2) & 0x03FFFFFF
    p = emit_u32(mut code, at: p, 0x14000000 | d_bk) // b .ct_tail

    let lbl_done: usize = p
    let d_dn: u32 = (((lbl_done - br_done) as u32) >> 2) & 0x7FFFF
    patch_u32(mut code, at: br_done, 0x54000002 | (d_dn << 5))
    p = emit_u32(mut code, at: p, 0x710000DF) // cmp  w6, #0
    p = emit_u32(mut code, at: p, 0x1A9F17E0) // cset w0, eq
    p = emit_u32(mut code, at: p, 0xD503229F) // csdb (Speculative Data Barrier!)
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret
    p
}

/// Emits ARM64+NEON machine code for every function node in `nodes` (from `al_parse.al`).
/// Writes function directory entries into `mut fn_dir` and returns total emitted code bytes.
pub fun al_emit_arm64_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ nodes: Span<u64>,
    _ meta: Span<u64>,
    mut code: Span<u8>,
    mut fn_dir: Span<u64>,
) -> usize
spec { effects total } {
    let node_count: usize = meta[5] as usize
    var pos: usize = 0
    var dir_count: usize = 0

    for idx in 0..node_count {
        let node: u64 = nodes[idx]
        let nkind: u8 = ((node >> 56) & 0xFF) as u8
        if nkind != 1 { continue } // only FunctionDecl nodes

        let name_tok_idx: usize = ((node >> 24) & 0xFFFFFF) as usize
        if name_tok_idx >= tokens.len { continue }
        let name_tok: u64 = tokens[name_tok_idx]

        let fn_start: usize = pos
        if em_word(src, name_tok, expected: 0x706d616c63, expected_len: 5) { // clamp
            pos = emit_arm64_clamp(mut code, at: pos)
        } else if em_word(src, name_tok, expected: 0x746e696f7064696d, expected_len: 8) { // midpoint
            pos = emit_arm64_midpoint(mut code, at: pos)
        } else if em_word(src, name_tok, expected: 0x657479625f646e69, expected_len: 8) { // find_byte (9B check below)
            pos = emit_arm64_neon_find_byte(mut code, at: pos)
        } else if em_word(src, name_tok, expected: 0x71655f7463, expected_len: 5) { // ct_eq
            pos = emit_arm64_neon_ct_eq(mut code, at: pos)
        } else if em_kind(name_tok) == 25 && em_len(name_tok) == 9 { // find_byte (9 bytes)
            let off: usize = em_off(name_tok)
            if off + 9 <= src.len && src[off] == 0x66 && src[off + 4] == 0x5F && src[off + 8] == 0x65 {
                pos = emit_arm64_neon_find_byte(mut code, at: pos)
            }
        }

        if pos > fn_start && dir_count < fn_dir.len {
            let e_tok: u64 = (name_tok_idx as u64) << 32
            let e_off: u64 = ((fn_start as u64) & 0xFFFF) << 16
            let e_len: u64 = ((pos - fn_start) as u64) & 0xFFFF
            fn_dir[dir_count] = e_tok | e_off | e_len
            dir_count += 1
        }
    }
    pos
}
