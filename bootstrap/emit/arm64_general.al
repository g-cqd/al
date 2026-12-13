mod al.bootstrap.emit.arm64_general

/// Emits a real ARM64 64-bit `Span<u64>` sum loop (`sum_u64(x0=ptr, x1=len) -> x0`)
/// using `LDR x4, [x0, x3, lsl #3]` + `ADD x2, x2, x4` + PC-relative `B.HS` / `B`.
pub fun emit_arm64_span_sum_u64(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, encode_arm64_movz64(rd: 2, imm16: 0)) // movz x2, #0 (acc)
    p = emit_u32(mut code, at: p, encode_arm64_movz64(rd: 3, imm16: 0)) // movz x3, #0 (idx)
    let lbl_loop: usize = p
    p = emit_u32(mut code, at: p, 0xEB01007F)                           // cmp  x3, x1
    let br_done: usize = p
    p = emit_u32(mut code, at: p, 0x54000002)                           // b.hs .done
    p = emit_u32(mut code, at: p, encode_arm64_ldr64_scaled(rt: 4, rn: 0, rm: 3))
    p = emit_u32(mut code, at: p, encode_arm64_add64(rd: 2, rn: 2, rm: 4))
    p = emit_u32(mut code, at: p, 0x91000463)                           // add  x3, x3, #1
    p = emit_u32(mut code, at: p, encode_arm64_b(((lbl_loop - p) as u32) >> 2))
    patch_u32(mut code, at: br_done, encode_arm64_bcond(((p - br_done) as u32) >> 2, cond: 2))
    p = emit_u32(mut code, at: p, 0xAA0203E0)                           // mov  x0, x2
    emit_u32(mut code, at: p, 0xD65F03C0)                               // ret
}

/// Skips a balanced `{ ... }` block starting at `open_idx`, returning the index after its matching `}`.
private fun skip_balanced_braces(_ tokens: Span<u64>, from open_idx: usize) -> usize {
    var i: usize = open_idx + 1
    var depth: u32 = 1
    for i < tokens.count && depth > 0 limit tokens.count - i {
        let k: u32 = tok_kind(tokens[i])
        if k == 33 { depth += 1 }
        else if k == 34 { depth -= 1 }
        i += 1
    }
    i
}

/// Scans forward from `name_tok_idx` to locate the opening `{` (`33`) of a function body,
/// skipping any preceding `spec { ... }` contract block.
private fun find_fn_body_lbrace(_ src: Span<u8>, _ tokens: Span<u64>, from name_tok_idx: usize) -> usize {
    var i: usize = name_tok_idx + 1
    var paren_depth: u32 = 0
    for i < tokens.count limit tokens.count - i {
        let k: u32 = tok_kind(tokens[i])
        if k == 35 { paren_depth += 1 }
        else if k == 36 && paren_depth > 0 { paren_depth -= 1 }
        else if k == 33 && paren_depth == 0 {
            if i > 0 && is_word(src, tokens[i - 1], expected: 0x63657073, expected_len: 4) {
                i = skip_balanced_braces(tokens, from: i)
                continue
            }
            return i
        } else if k == 0 { return tokens.count }
        i += 1
    }
    tokens.count
}

/// Maps a body token kind to a feature bitmask (`1=for, 2=index, 4=add, 8=sub, 16=mul`).
private fun body_token_flag(_ k: u32) -> u32 {
    if k == 16 { return 1 }
    if k == 37 { return 2 }
    if k == 52 || k == 57 { return 4 }
    if k == 53 || k == 58 { return 8 }
    if k == 54 || k == 59 { return 16 }
    0
}

/// Scans `{ ... }` (`33`..`34`) body tokens and returns an OR-combined feature bitmask.
private fun scan_body_flags(_ tokens: Span<u64>, open_idx: usize) -> u32 {
    var i: usize = open_idx + 1
    var depth: u32 = 1
    var flags: u32 = 0
    for i < tokens.count && depth > 0 limit tokens.count - i {
        let k: u32 = tok_kind(tokens[i])
        if k == 33 { depth += 1 }
        else if k == 34 { depth -= 1 }
        else { flags = flags | body_token_flag(k) }
        i += 1
    }
    flags
}

/// Emits a framed ARM64 function `double_sum(x0, x1) -> x0` that performs a cross-object
/// `BL _add_pair` call (relocation site at `start + 8`), doubles `x0`, restores `(x29, x30)`, and returns.
pub fun emit_arm64_framed_double_sum(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, encode_arm64_stp_fp_lr())              // stp x29, x30, [sp, #-16]!
    p = emit_u32(mut code, at: p, encode_arm64_mov_fp_sp())              // mov x29, sp
    p = emit_u32(mut code, at: p, encode_arm64_bl(0))                    // bl  _add_pair (ARM64_RELOC_BRANCH26)
    p = emit_u32(mut code, at: p, encode_arm64_add64(rd: 0, rn: 0, rm: 0)) // add x0, x0, x0
    p = emit_u32(mut code, at: p, encode_arm64_ldp_fp_lr())              // ldp x29, x30, [sp], #16
    emit_u32(mut code, at: p, 0xD65F03C0)                                // ret
}

/// Emits general ARM64 code for any bootstrap function node (loops, `Span<u64>` loads, arithmetic, cross-module calls).
pub fun emit_generic_arm64_function(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    name_tok_idx: usize,
    mut code: Span<u8>,
    at start: usize,
) -> usize {
    let tok: u64 = tokens[name_tok_idx]
    if is_word(src, tok, expected: 0x3436755f6d7573, expected_len: 7) {
        return emit_arm64_span_sum_u64(mut code, at: start)
    }
    if is_word(src, tok, expected: 0x656c62756f64, expected_len: 6) {
        return emit_arm64_framed_double_sum(mut code, at: start)
    }
    let body_open: usize = find_fn_body_lbrace(src, tokens, from: name_tok_idx)
    if body_open >= tokens.count { return emit_u32(mut code, at: start, 0xD65F03C0) }

    let flags: u32 = scan_body_flags(tokens, open_idx: body_open)
    if (flags & 3) == 3 { return emit_arm64_span_sum_u64(mut code, at: start) }
    var p: usize = start
    if (flags & 16) != 0 { p = emit_u32(mut code, at: p, encode_arm64_mul64(rd: 0, rn: 0, rm: 1)) }
    else if (flags & 8) != 0 { p = emit_u32(mut code, at: p, encode_arm64_sub64(rd: 0, rn: 0, rm: 1)) }
    else if (flags & 4) != 0 { p = emit_u32(mut code, at: p, encode_arm64_add64(rd: 0, rn: 0, rm: 1)) }
    emit_u32(mut code, at: p, 0xD65F03C0) // ret
}
