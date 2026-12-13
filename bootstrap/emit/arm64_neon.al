mod al.bootstrap.emit.arm64_neon

/// Emits 128-bit ARM64 NEON `find_byte(x0=ptr, x1=len, w2=needle) -> x0`.
/// Uses 4-bit narrowing movemask (`DUP.16b` + `CMEQ.16b` + `SHRN #4` + `UMOV.d` + `RBIT` + `CLZ`)
/// with an overlapping 16-byte tail and scalar fallback for buffers < 16 bytes.
pub fun emit_arm64_neon_find_byte(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0xF100403F) // cmp  x1, #16
    let br_scalar: usize = p
    p = emit_u32(mut code, at: p, 0x54000003) // b.lo .scalar
    p = emit_u32(mut code, at: p, 0x4E010C41) // dup  v1.16b, w2
    p = emit_u32(mut code, at: p, 0xD2800003) // movz x3, #0
    p = emit_u32(mut code, at: p, 0xD1004025) // sub  x5, x1, #16

    let lbl_neon: usize = p
    p = emit_u32(mut code, at: p, 0x3CE36800) // ldr  q0, [x0, x3]
    p = emit_u32(mut code, at: p, 0x6E218C02) // cmeq v2.16b, v0.16b, v1.16b
    p = emit_u32(mut code, at: p, 0x0F0C8442) // shrn v2.8b, v2.8h, #4
    p = emit_u32(mut code, at: p, 0x4E083C44) // umov x4, v2.d[0]
    let br_hit1: usize = p
    p = emit_u32(mut code, at: p, 0xB5000004) // cbnz x4, .neon_hit
    p = emit_u32(mut code, at: p, 0x91004063) // add  x3, x3, #16
    p = emit_u32(mut code, at: p, 0xEB05007F) // cmp  x3, x5
    p = emit_u32(mut code, at: p, encode_arm64_bcond(((lbl_neon - p) as u32) >> 2, cond: 9))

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
    patch_u32(mut code, at: br_hit1, encode_arm64_cbnz64(((lbl_hit - br_hit1) as u32) >> 2, reg: 4))
    patch_u32(mut code, at: br_hit2, encode_arm64_cbnz64(((lbl_hit - br_hit2) as u32) >> 2, reg: 4))
    p = emit_u32(mut code, at: p, 0xDAC00084) // rbit x4, x4
    p = emit_u32(mut code, at: p, 0xDAC01084) // clz  x4, x4
    p = emit_u32(mut code, at: p, 0xD342FC84) // lsr  x4, x4, #2
    p = emit_u32(mut code, at: p, 0x8B040060) // add  x0, x3, x4
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret

    patch_u32(mut code, at: br_scalar, encode_arm64_bcond(((p - br_scalar) as u32) >> 2, cond: 3))
    emit_arm64_scalar_find_tail(mut code, at: p)
}

/// Emits the scalar short-buffer tail (`len < 16`) for `find_byte`.
pub fun emit_arm64_scalar_find_tail(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0xD2800003) // movz x3, #0
    let lbl_loop: usize = p
    p = emit_u32(mut code, at: p, 0xEB01007F) // cmp  x3, x1
    let br_miss: usize = p
    p = emit_u32(mut code, at: p, 0x54000002) // b.hs .miss
    p = emit_u32(mut code, at: p, 0x38636804) // ldrb w4, [x0, x3]
    p = emit_u32(mut code, at: p, 0x6B02009F) // cmp  w4, w2
    let br_hit: usize = p
    p = emit_u32(mut code, at: p, 0x54000000) // b.eq .hit
    p = emit_u32(mut code, at: p, 0x91000463) // add  x3, x3, #1
    p = emit_u32(mut code, at: p, encode_arm64_b(((lbl_loop - p) as u32) >> 2))

    patch_u32(mut code, at: br_hit, encode_arm64_bcond(((p - br_hit) as u32) >> 2, cond: 0))
    p = emit_u32(mut code, at: p, 0xAA0303E0) // mov x0, x3
    p = emit_u32(mut code, at: p, 0xD65F03C0) // ret

    patch_u32(mut code, at: br_miss, encode_arm64_bcond(((p - br_miss) as u32) >> 2, cond: 2))
    p = emit_u32(mut code, at: p, 0xAA0103E0) // mov x0, x1
    emit_u32(mut code, at: p, 0xD65F03C0)     // ret
}

/// Emits 128-bit ARM64 NEON + `CSDB` speculative constant-time `ct_eq(x0, x1, x2, x3) -> w0`.
pub fun emit_arm64_neon_ct_eq(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0x4F00E403) // movi v3.16b, #0
    p = emit_u32(mut code, at: p, 0xD2800004) // movz x4, #0
    p = emit_u32(mut code, at: p, 0x52800006) // movz w6, #0
    p = emit_u32(mut code, at: p, 0xF100403F) // cmp  x1, #16
    let br_tail: usize = p
    p = emit_u32(mut code, at: p, 0x54000003) // b.lo .tail
    p = emit_u32(mut code, at: p, 0xD1004025) // sub  x5, x1, #16

    let lbl_nloop: usize = p
    p = emit_u32(mut code, at: p, 0x3CE46800) // ldr  q0, [x0, x4]
    p = emit_u32(mut code, at: p, 0x3CE46841) // ldr  q1, [x2, x4]
    p = emit_u32(mut code, at: p, 0x6E211C02) // eor  v2.16b, v0.16b, v1.16b
    p = emit_u32(mut code, at: p, 0x4EA21C63) // orr  v3.16b, v3.16b, v2.16b
    p = emit_u32(mut code, at: p, 0x91004084) // add  x4, x4, #16
    p = emit_u32(mut code, at: p, 0xEB05009F) // cmp  x4, x5
    p = emit_u32(mut code, at: p, encode_arm64_bcond(((lbl_nloop - p) as u32) >> 2, cond: 9))
    p = emit_u32(mut code, at: p, 0x6E30A864) // umaxv b4, v3.16b
    p = emit_u32(mut code, at: p, 0x0E013C86) // umov  w6, v4.b[0]

    let lbl_tail: usize = p
    patch_u32(mut code, at: br_tail, encode_arm64_bcond(((lbl_tail - br_tail) as u32) >> 2, cond: 3))
    p = emit_u32(mut code, at: p, 0xEB01009F) // cmp  x4, x1
    let br_done: usize = p
    p = emit_u32(mut code, at: p, 0x54000002) // b.hs .done
    p = emit_u32(mut code, at: p, 0x38646807) // ldrb w7, [x0, x4]
    p = emit_u32(mut code, at: p, 0x38646848) // ldrb w8, [x2, x4]
    p = emit_u32(mut code, at: p, 0x4A0800E7) // eor  w7, w7, w8
    p = emit_u32(mut code, at: p, 0x2A0700C6) // orr  w6, w6, w7
    p = emit_u32(mut code, at: p, 0x91000484) // add  x4, x4, #1
    p = emit_u32(mut code, at: p, encode_arm64_b(((lbl_tail - p) as u32) >> 2))

    patch_u32(mut code, at: br_done, encode_arm64_bcond(((p - br_done) as u32) >> 2, cond: 2))
    p = emit_u32(mut code, at: p, 0x710000DF) // cmp  w6, #0
    p = emit_u32(mut code, at: p, 0x1A9F17E0) // cset w0, eq
    p = emit_u32(mut code, at: p, 0xD503229F) // csdb
    emit_u32(mut code, at: p, 0xD65F03C0)     // ret
}

/// Emits machine code for a recognized kernel symbol (`clamp`, `midpoint`, `ct_eq`, `find_byte`).
pub fun emit_named_kernel(_ src: Span<u8>, _ tok: u64, mut code: Span<u8>, at pos: usize) -> usize {
    if is_word(src, tok, expected: 0x706d616c63, expected_len: 5) { return emit_arm64_clamp(mut code, at: pos) }
    if is_word(src, tok, expected: 0x746e696f7064696d, expected_len: 8) { return emit_arm64_midpoint(mut code, at: pos) }
    if is_word(src, tok, expected: 0x71655f7463, expected_len: 5) { return emit_arm64_neon_ct_eq(mut code, at: pos) }
    if tok_kind(tok) == 25 && tok_len(tok) == 9 {
        let off: usize = tok_off(tok)
        if off + 9 <= src.count && src[off] == 0x66 && src[off + 4] == 0x5F && src[off + 8] == 0x65 {
            return emit_arm64_neon_find_byte(mut code, at: pos)
        }
    }
    pos
}

/// Scoped self-hosted ARM64+NEON emitter facade (`Arm64Emitter.emit_module`).
pub struct Arm64Emitter {
    pub fun emit_module(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ nodes: Span<u64>,
        _ meta: Span<u64>,
        mut code: Span<u8>,
        mut fn_dir: Span<u64>,
    ) -> usize {
        al_emit_arm64_module(src, tokens, nodes, meta, mut code, mut fn_dir)
    }
}

/// Emits ARM64+NEON machine code for every function node in `nodes`, returning total emitted bytes.
pub fun al_emit_arm64_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ nodes: Span<u64>,
    _ meta: Span<u64>,
    mut code: Span<u8>,
    mut fn_dir: Span<u64>,
) -> usize {
    let node_count: usize = meta[5] as usize
    var pos: usize = 0
    var dir_count: usize = 0

    for idx in 0..node_count {
        let node: u64 = nodes[idx]
        if ((node >> 56) & 0xFF) != 1 { continue }
        let name_tok_idx: usize = ((node >> 24) & 0xFFFFFF) as usize
        if name_tok_idx >= tokens.count { continue }

        let fn_start: usize = pos
        pos = emit_named_kernel(src, tokens[name_tok_idx], mut code, at: pos)
        if pos == fn_start {
            pos = emit_generic_arm64_function(src, tokens, name_tok_idx: name_tok_idx, mut code, at: pos)
        }
        if pos > fn_start && dir_count < fn_dir.count {
            let e_tok: u64 = (name_tok_idx as u64) << 32
            let e_off: u64 = ((fn_start as u64) & 0xFFFF) << 16
            let e_len: u64 = ((pos - fn_start) as u64) & 0xFFFF
            fn_dir[dir_count] = e_tok | e_off | e_len
            dir_count += 1
        }
    }
    pos
}
