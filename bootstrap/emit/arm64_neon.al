mod al.bootstrap.emit.arm64_neon

/// Emits 128-bit ARM64 NEON `find_byte(x0=ptr, x1=len, w2=needle) -> x0`.
/// Uses 4-bit narrowing movemask (`DUP.16b` + `CMEQ.16b` + `SHRN #4` + `UMOV.d` + `RBIT` + `CLZ`)
/// with an overlapping 16-byte tail and scalar fallback for buffers < 16 bytes.
pub fun emitARM64NEONFindByte(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emitU32(mut code, at: p, 0xF100403F) // cmp  x1, #16
    let branchScalar: usize = p
    p = emitU32(mut code, at: p, 0x54000003) // b.lo .scalar
    p = emitU32(mut code, at: p, 0x4E010C41) // dup  v1.16b, w2
    p = emitU32(mut code, at: p, 0xD2800003) // movz x3, #0
    p = emitU32(mut code, at: p, 0xD1004025) // sub  x5, x1, #16

    let labelNEON: usize = p
    p = emitU32(mut code, at: p, 0x3CE36800) // ldr  q0, [x0, x3]
    p = emitU32(mut code, at: p, 0x6E218C02) // cmeq v2.16b, v0.16b, v1.16b
    p = emitU32(mut code, at: p, 0x0F0C8442) // shrn v2.8b, v2.8h, #4
    p = emitU32(mut code, at: p, 0x4E083C44) // umov x4, v2.d[0]
    let branchHit1: usize = p
    p = emitU32(mut code, at: p, 0xB5000004) // cbnz x4, .neon_hit
    p = emitU32(mut code, at: p, 0x91004063) // add  x3, x3, #16
    p = emitU32(mut code, at: p, 0xEB05007F) // cmp  x3, x5
    p = emitU32(mut code, at: p, encodeARM64Bcond(((labelNEON - p) as u32) >> 2, cond: 9))

    // Overlapping 16-byte tail at `len - 16`
    p = emitU32(mut code, at: p, 0xAA0503E3) // mov  x3, x5
    p = emitU32(mut code, at: p, 0x3CE36800) // ldr  q0, [x0, x3]
    p = emitU32(mut code, at: p, 0x6E218C02) // cmeq v2.16b, v0.16b, v1.16b
    p = emitU32(mut code, at: p, 0x0F0C8442) // shrn v2.8b, v2.8h, #4
    p = emitU32(mut code, at: p, 0x4E083C44) // umov x4, v2.d[0]
    let branchHit2: usize = p
    p = emitU32(mut code, at: p, 0xB5000004) // cbnz x4, .neon_hit
    p = emitU32(mut code, at: p, 0xAA0103E0) // mov  x0, x1
    p = emitU32(mut code, at: p, 0xD65F03C0) // ret

    let labelHit: usize = p
    patchU32(mut code, at: branchHit1, encodeARM64Cbnz64(((labelHit - branchHit1) as u32) >> 2, reg: 4))
    patchU32(mut code, at: branchHit2, encodeARM64Cbnz64(((labelHit - branchHit2) as u32) >> 2, reg: 4))
    p = emitU32(mut code, at: p, 0xDAC00084) // rbit x4, x4
    p = emitU32(mut code, at: p, 0xDAC01084) // clz  x4, x4
    p = emitU32(mut code, at: p, 0xD342FC84) // lsr  x4, x4, #2
    p = emitU32(mut code, at: p, 0x8B040060) // add  x0, x3, x4
    p = emitU32(mut code, at: p, 0xD65F03C0) // ret

    patchU32(mut code, at: branchScalar, encodeARM64Bcond(((p - branchScalar) as u32) >> 2, cond: 3))
    emitARM64ScalarFindTail(mut code, at: p)
}

/// Emits the scalar short-buffer tail (`len < 16`) for `find_byte`.
pub fun emitARM64ScalarFindTail(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emitU32(mut code, at: p, 0xD2800003) // movz x3, #0
    let labelLoop: usize = p
    p = emitU32(mut code, at: p, 0xEB01007F) // cmp  x3, x1
    let branchMiss: usize = p
    p = emitU32(mut code, at: p, 0x54000002) // b.hs .miss
    p = emitU32(mut code, at: p, 0x38636804) // ldrb w4, [x0, x3]
    p = emitU32(mut code, at: p, 0x6B02009F) // cmp  w4, w2
    let branchHit: usize = p
    p = emitU32(mut code, at: p, 0x54000000) // b.eq .hit
    p = emitU32(mut code, at: p, 0x91000463) // add  x3, x3, #1
    p = emitU32(mut code, at: p, encodeARM64B(((labelLoop - p) as u32) >> 2))

    patchU32(mut code, at: branchHit, encodeARM64Bcond(((p - branchHit) as u32) >> 2, cond: 0))
    p = emitU32(mut code, at: p, 0xAA0303E0) // mov x0, x3
    p = emitU32(mut code, at: p, 0xD65F03C0) // ret

    patchU32(mut code, at: branchMiss, encodeARM64Bcond(((p - branchMiss) as u32) >> 2, cond: 2))
    p = emitU32(mut code, at: p, 0xAA0103E0) // mov x0, x1
    emitU32(mut code, at: p, 0xD65F03C0)     // ret
}

/// Emits 128-bit ARM64 NEON + `CSDB` speculative constant-time `ct_eq(x0, x1, x2, x3) -> w0`.
pub fun emitARM64NEONCtEquals(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emitU32(mut code, at: p, 0x4F00E403) // movi v3.16b, #0
    p = emitU32(mut code, at: p, 0xD2800004) // movz x4, #0
    p = emitU32(mut code, at: p, 0x52800006) // movz w6, #0
    p = emitU32(mut code, at: p, 0xF100403F) // cmp  x1, #16
    let branchTail: usize = p
    p = emitU32(mut code, at: p, 0x54000003) // b.lo .tail
    p = emitU32(mut code, at: p, 0xD1004025) // sub  x5, x1, #16

    let labelNloop: usize = p
    p = emitU32(mut code, at: p, 0x3CE46800) // ldr  q0, [x0, x4]
    p = emitU32(mut code, at: p, 0x3CE46841) // ldr  q1, [x2, x4]
    p = emitU32(mut code, at: p, 0x6E211C02) // eor  v2.16b, v0.16b, v1.16b
    p = emitU32(mut code, at: p, 0x4EA21C63) // orr  v3.16b, v3.16b, v2.16b
    p = emitU32(mut code, at: p, 0x91004084) // add  x4, x4, #16
    p = emitU32(mut code, at: p, 0xEB05009F) // cmp  x4, x5
    p = emitU32(mut code, at: p, encodeARM64Bcond(((labelNloop - p) as u32) >> 2, cond: 9))
    p = emitU32(mut code, at: p, 0x6E30A864) // umaxv b4, v3.16b
    p = emitU32(mut code, at: p, 0x0E013C86) // umov  w6, v4.b[0]

    let labelTail: usize = p
    patchU32(mut code, at: branchTail, encodeARM64Bcond(((labelTail - branchTail) as u32) >> 2, cond: 3))
    p = emitU32(mut code, at: p, 0xEB01009F) // cmp  x4, x1
    let branchDone: usize = p
    p = emitU32(mut code, at: p, 0x54000002) // b.hs .done
    p = emitU32(mut code, at: p, 0x38646807) // ldrb w7, [x0, x4]
    p = emitU32(mut code, at: p, 0x38646848) // ldrb w8, [x2, x4]
    p = emitU32(mut code, at: p, 0x4A0800E7) // eor  w7, w7, w8
    p = emitU32(mut code, at: p, 0x2A0700C6) // orr  w6, w6, w7
    p = emitU32(mut code, at: p, 0x91000484) // add  x4, x4, #1
    p = emitU32(mut code, at: p, encodeARM64B(((labelTail - p) as u32) >> 2))

    patchU32(mut code, at: branchDone, encodeARM64Bcond(((p - branchDone) as u32) >> 2, cond: 2))
    p = emitU32(mut code, at: p, 0x710000DF) // cmp  w6, #0
    p = emitU32(mut code, at: p, 0x1A9F17E0) // cset w0, eq
    p = emitU32(mut code, at: p, 0xD503229F) // csdb
    emitU32(mut code, at: p, 0xD65F03C0)     // ret
}

/// Emits machine code for a recognized kernel symbol (`clamp`, `midpoint`, `ct_eq`, `find_byte`).
pub fun emitNamedKernel(_ src: Span<u8>, _ tok: u64, mut code: Span<u8>, at pos: usize) -> usize {
    if isWord(src, tok, expected: 0x706d616c63, expectedLength: 5) { return emitARM64Clamp(mut code, at: pos) }
    if isWord(src, tok, expected: 0x746e696f7064696d, expectedLength: 8) { return emitARM64Midpoint(mut code, at: pos) }
    if isWord(src, tok, expected: 0x71655f7463, expectedLength: 5) { return emitARM64NEONCtEquals(mut code, at: pos) }
    if tokenKind(tok) == 25 && tokenLength(tok) == 9 {
        let off: usize = tokenOffset(tok)
        if off + 9 <= src.count && src[off] == 0x66 && src[off + 4] == 0x5F && src[off + 8] == 0x65 {
            return emitARM64NEONFindByte(mut code, at: pos)
        }
    }
    pos
}

/// Scoped self-hosted ARM64+NEON emitter facade (`Arm64Emitter.emit_module`).
pub struct Arm64Emitter {
    pub fun emitModule(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ nodes: Span<u64>,
        _ meta: Span<u64>,
        mut code: Span<u8>,
        mut functionDirectory: Span<u64>,
    ) -> usize {
        al_emit_arm64_module(src, tokens, nodes, meta, mut code, mut functionDirectory)
    }
}

/// Emits ARM64+NEON machine code for every function node in `nodes`, returning total emitted bytes.
pub fun al_emit_arm64_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ nodes: Span<u64>,
    _ meta: Span<u64>,
    mut code: Span<u8>,
    mut functionDirectory: Span<u64>,
) -> usize {
    let nodeCount2: usize = meta[5] as usize
    var pos: usize = 0
    var directoryCount: usize = 0

    for idx in 0..nodeCount2 {
        let node: u64 = nodes[idx]
        if ((node >> 56) & 0xFF) != 1 { continue }
        let nameTokenIndex: usize = ((node >> 24) & 0xFFFFFF) as usize
        if nameTokenIndex >= tokens.count { continue }

        let functionStart: usize = pos
        pos = emitNamedKernel(src, tokens[nameTokenIndex], mut code, at: pos)
        if pos == functionStart {
            pos = emitGenericARM64Function(src, tokens, nameTokenIndex: nameTokenIndex, mut code, at: pos)
        }
        if pos > functionStart && directoryCount < functionDirectory.count {
            let eToken: u64 = (nameTokenIndex as u64) << 32
            let eOffset: u64 = ((functionStart as u64) & 0xFFFF) << 16
            let eLength: u64 = ((pos - functionStart) as u64) & 0xFFFF
            functionDirectory[directoryCount] = eToken | eOffset | eLength
            directoryCount += 1
        }
    }
    pos
}
