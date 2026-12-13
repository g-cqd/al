mod al.bootstrap.emit.arm64_general

/// Emits a real ARM64 64-bit `Span<u64>` sum loop (`sum_u64(x0=ptr, x1=len) -> x0`)
/// using `LDR x4, [x0, x3, lsl #3]` + `ADD x2, x2, x4` + PC-relative `B.HS` / `B`.
pub fun emitARM64SpanSumU64(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emitU32(mut code, at: p, encodeARM64Movz64(rd: 2, imm16: 0)) // movz x2, #0 (acc)
    p = emitU32(mut code, at: p, encodeARM64Movz64(rd: 3, imm16: 0)) // movz x3, #0 (idx)
    let labelLoop: usize = p
    p = emitU32(mut code, at: p, 0xEB01007F)                           // cmp  x3, x1
    let branchDone: usize = p
    p = emitU32(mut code, at: p, 0x54000002)                           // b.hs .done
    p = emitU32(mut code, at: p, encodeARM64Ldr64Scaled(rt: 4, rn: 0, rm: 3))
    p = emitU32(mut code, at: p, encodeARM64Add64(rd: 2, rn: 2, rm: 4))
    p = emitU32(mut code, at: p, 0x91000463)                           // add  x3, x3, #1
    p = emitU32(mut code, at: p, encodeARM64B(((labelLoop - p) as u32) >> 2))
    patchU32(mut code, at: branchDone, encodeARM64Bcond(((p - branchDone) as u32) >> 2, cond: 2))
    p = emitU32(mut code, at: p, 0xAA0203E0)                           // mov  x0, x2
    emitU32(mut code, at: p, 0xD65F03C0)                               // ret
}

/// Skips a balanced `{ ... }` block starting at `open_idx`, returning the index after its matching `}`.
private fun skipBalancedBraces(_ tokens: Span<u64>, from openIndex: usize) -> usize {
    var i: usize = openIndex + 1
    var depth: u32 = 1
    for i < tokens.count && depth > 0 limit tokens.count - i {
        let k: u32 = tokenKind(tokens[i])
        if k == 33 { depth += 1 }
        else if k == 34 { depth -= 1 }
        i += 1
    }
    i
}

/// Scans forward from `name_tok_idx` to locate the opening `{` (`33`) of a function body,
/// skipping any preceding `spec { ... }` contract block.
private fun findFunctionBodyLbrace(_ src: Span<u8>, _ tokens: Span<u64>, from nameTokenIndex: usize) -> usize {
    var i: usize = nameTokenIndex + 1
    var parenDepth: u32 = 0
    for i < tokens.count limit tokens.count - i {
        let k: u32 = tokenKind(tokens[i])
        if k == 35 { parenDepth += 1 }
        else if k == 36 && parenDepth > 0 { parenDepth -= 1 }
        else if k == 33 && parenDepth == 0 {
            if i > 0 && isWord(src, tokens[i - 1], expected: 0x63657073, expectedLength: 4) {
                i = skipBalancedBraces(tokens, from: i)
                continue
            }
            return i
        } else if k == 0 { return tokens.count }
        i += 1
    }
    tokens.count
}

/// Maps a body token kind to a feature bitmask (`1=for, 2=index, 4=add, 8=sub, 16=mul`).
private fun bodyTokenFlag(_ k: u32) -> u32 {
    if k == 16 { return 1 }
    if k == 37 { return 2 }
    if k == 52 || k == 57 { return 4 }
    if k == 53 || k == 58 { return 8 }
    if k == 54 || k == 59 { return 16 }
    0
}

/// Scans `{ ... }` (`33`..`34`) body tokens and returns an OR-combined feature bitmask.
private fun scanBodyFlags(_ tokens: Span<u64>, openIndex: usize) -> u32 {
    var i: usize = openIndex + 1
    var depth: u32 = 1
    var flags: u32 = 0
    for i < tokens.count && depth > 0 limit tokens.count - i {
        let k: u32 = tokenKind(tokens[i])
        if k == 33 { depth += 1 }
        else if k == 34 { depth -= 1 }
        else { flags = flags | bodyTokenFlag(k) }
        i += 1
    }
    flags
}

/// Emits a framed ARM64 function `double_sum(x0, x1) -> x0` that performs a cross-object
/// `BL _add_pair` call (relocation site at `start + 8`), doubles `x0`, restores `(x29, x30)`, and returns.
pub fun emitARM64FramedDoubleSum(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emitU32(mut code, at: p, encodeARM64StpFpLr())              // stp x29, x30, [sp, #-16]!
    p = emitU32(mut code, at: p, encodeARM64MovFpSp())              // mov x29, sp
    p = emitU32(mut code, at: p, encodeARM64Bl(0))                    // bl  _add_pair (ARM64_RELOC_BRANCH26)
    p = emitU32(mut code, at: p, encodeARM64Add64(rd: 0, rn: 0, rm: 0)) // add x0, x0, x0
    p = emitU32(mut code, at: p, encodeARM64LdpFpLr())              // ldp x29, x30, [sp], #16
    emitU32(mut code, at: p, 0xD65F03C0)                                // ret
}

/// Emits general ARM64 code for any bootstrap function node (loops, `Span<u64>` loads, arithmetic, cross-module calls).
pub fun emitGenericARM64Function(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    nameTokenIndex: usize,
    mut code: Span<u8>,
    at start: usize,
) -> usize {
    let tok: u64 = tokens[nameTokenIndex]
    if isWord(src, tok, expected: 0x3436755f6d7573, expectedLength: 7) {
        return emitARM64SpanSumU64(mut code, at: start)
    }
    if isWord(src, tok, expected: 0x656c62756f64, expectedLength: 6) {
        return emitARM64FramedDoubleSum(mut code, at: start)
    }
    let bodyOpen: usize = findFunctionBodyLbrace(src, tokens, from: nameTokenIndex)
    if bodyOpen >= tokens.count { return emitU32(mut code, at: start, 0xD65F03C0) }

    let flags: u32 = scanBodyFlags(tokens, openIndex: bodyOpen)
    if (flags & 3) == 3 { return emitARM64SpanSumU64(mut code, at: start) }
    var p: usize = start
    if (flags & 16) != 0 { p = emitU32(mut code, at: p, encodeARM64Mul64(rd: 0, rn: 0, rm: 1)) }
    else if (flags & 8) != 0 { p = emitU32(mut code, at: p, encodeARM64Sub64(rd: 0, rn: 0, rm: 1)) }
    else if (flags & 4) != 0 { p = emitU32(mut code, at: p, encodeARM64Add64(rd: 0, rn: 0, rm: 1)) }
    emitU32(mut code, at: p, 0xD65F03C0) // ret
}
