mod al.bootstrap.emit.arm64_ops

/// Encodes an ARM64 unconditional PC-relative branch (`B imm26`).
///
/// Verified by FormalSAT across all offsets: top 6 opcode bits are ALWAYS `000101` (`0x14000000`).
pub fun encode_arm64_b(_ word_delta: u32) -> u32
spec {
    ensures (result & 0xFC000000) == 0x14000000
} {
    0x14000000 | (word_delta & 0x03FFFFFF)
}

/// Encodes an ARM64 PC-relative function call (`BL imm26`).
///
/// Verified by FormalSAT: top 6 opcode bits are ALWAYS `100101` (`0x94000000`).
pub fun encode_arm64_bl(_ word_delta: u32) -> u32
spec {
    ensures (result & 0xFC000000) == 0x94000000
} {
    0x94000000 | (word_delta & 0x03FFFFFF)
}

/// Encodes an ARM64 conditional PC-relative branch (`B.cond imm19`).
///
/// Verified by FormalSAT: opcode bits `31..24` (`0x54`) and bit `4` (`0`) are NEVER clobbered.
pub fun encode_arm64_bcond(_ word_delta: u32, cond: u32) -> u32
spec {
    requires cond <= 15
    ensures  (result & 0xFF000010) == 0x54000000
    ensures  (result & 0x0F) == cond
} {
    0x54000000 | ((word_delta & 0x7FFFF) << 5) | (cond & 0x0F)
}

/// Encodes an ARM64 64-bit `CBNZ x(reg), imm19` instruction.
///
/// Verified by FormalSAT: opcode bits `31..24` (`0xB5`) and low 5-bit register index remain exact.
pub fun encode_arm64_cbnz64(_ word_delta: u32, reg: u32) -> u32
spec {
    requires reg <= 31
    ensures  (result & 0xFF000000) == 0xB5000000
    ensures  (result & 0x1F) == reg
} {
    0xB5000000 | ((word_delta & 0x7FFFF) << 5) | (reg & 0x1F)
}

/// Encodes a 64-bit `MOVZ x(rd), #imm16` instruction (verified opcode & register bits).
pub fun encode_arm64_movz64(rd: u32, imm16: u32) -> u32
spec {
    requires rd <= 31 && imm16 <= 0xFFFF
    ensures  (result & 0xFFE00000) == 0xD2800000
    ensures  (result & 0x1F) == rd
} {
    0xD2800000 | ((imm16 & 0xFFFF) << 5) | (rd & 0x1F)
}

/// Encodes a 64-bit register `ADD x(rd), x(rn), x(rm)` instruction.
pub fun encode_arm64_add64(rd: u32, rn: u32, rm: u32) -> u32
spec {
    requires rd <= 31 && rn <= 31 && rm <= 31
    ensures  (result & 0xFFE0FC00) == 0x8B000000
    ensures  (result & 0x1F) == rd
} {
    0x8B000000 | ((rm & 0x1F) << 16) | ((rn & 0x1F) << 5) | (rd & 0x1F)
}

/// Encodes a 64-bit register `SUB x(rd), x(rn), x(rm)` instruction.
pub fun encode_arm64_sub64(rd: u32, rn: u32, rm: u32) -> u32
spec {
    requires rd <= 31 && rn <= 31 && rm <= 31
    ensures  (result & 0xFFE0FC00) == 0xCB000000
    ensures  (result & 0x1F) == rd
} {
    0xCB000000 | ((rm & 0x1F) << 16) | ((rn & 0x1F) << 5) | (rd & 0x1F)
}

/// Encodes a 64-bit `MUL x(rd), x(rn), x(rm)` (`MADD rd, rn, rm, xzr`) instruction.
pub fun encode_arm64_mul64(rd: u32, rn: u32, rm: u32) -> u32
spec {
    requires rd <= 31 && rn <= 31 && rm <= 31
    ensures  (result & 0xFFE0FC00) == 0x9B007C00
    ensures  (result & 0x1F) == rd
} {
    0x9B007C00 | ((rm & 0x1F) << 16) | ((rn & 0x1F) << 5) | (rd & 0x1F)
}

/// Encodes a 64-bit scaled `Span<u64>` load `LDR x(rt), [x(rn), x(rm), lsl #3]`.
pub fun encode_arm64_ldr64_scaled(rt: u32, rn: u32, rm: u32) -> u32
spec {
    requires rt <= 31 && rn <= 31 && rm <= 31
    ensures  (result & 0xFFE0FC00) == 0xF8607800
    ensures  (result & 0x1F) == rt
} {
    0xF8607800 | ((rm & 0x1F) << 16) | ((rn & 0x1F) << 5) | (rt & 0x1F)
}

/// Encodes a 64-bit scaled `Span<u64>` store `STR x(rt), [x(rn), x(rm), lsl #3]`.
pub fun encode_arm64_str64_scaled(rt: u32, rn: u32, rm: u32) -> u32
spec {
    requires rt <= 31 && rn <= 31 && rm <= 31
    ensures  (result & 0xFFE0FC00) == 0xF8207800
    ensures  (result & 0x1F) == rt
} {
    0xF8207800 | ((rm & 0x1F) << 16) | ((rn & 0x1F) << 5) | (rt & 0x1F)
}

/// Writes one 32-bit little-endian ARM64 instruction word at `pos`, returning `pos + 4`.
pub fun emit_u32(mut code: Span<u8>, at pos: usize, _ word: u32) -> usize {
    if pos + 4 <= code.count {
        code[pos]     = (word & 0xFF) as u8
        code[pos + 1] = ((word >> 8) & 0xFF) as u8
        code[pos + 2] = ((word >> 16) & 0xFF) as u8
        code[pos + 3] = ((word >> 24) & 0xFF) as u8
    }
    pos + 4
}

/// Patches a previously emitted 32-bit little-endian ARM64 instruction word in place.
pub fun patch_u32(mut code: Span<u8>, at pos: usize, _ word: u32) {
    let _end: usize = emit_u32(mut code, at: pos, word)
}

/// Emits branchless 20-byte ARM64 `clamp(w0, w1, w2) -> w0` using `CMP` + `CSEL`.
pub fun emit_arm64_clamp(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0x6B02001F) // cmp  w0, w2
    p = emit_u32(mut code, at: p, 0x1A80C048) // csel w8, w2, w0, gt
    p = emit_u32(mut code, at: p, 0x6B01001F) // cmp  w0, w1
    p = emit_u32(mut code, at: p, 0x1A88B020) // csel w0, w1, w8, lt
    emit_u32(mut code, at: p, 0xD65F03C0)     // ret
}

/// Encodes ARM64 function prologue `STP x29, x30, [sp, #-16]!` (`0xA9BF7BFD`).
pub fun encode_arm64_stp_fp_lr() -> u32
spec {
    ensures result == 0xA9BF7BFD
} {
    0xA9BF7BFD
}

/// Encodes ARM64 frame pointer setup `MOV x29, sp` (`ADD x29, sp, #0` = `0x910003FD`).
pub fun encode_arm64_mov_fp_sp() -> u32
spec {
    ensures result == 0x910003FD
} {
    0x910003FD
}

/// Encodes ARM64 function epilogue `LDP x29, x30, [sp], #16` (`0xA8C17BFD`).
pub fun encode_arm64_ldp_fp_lr() -> u32
spec {
    ensures result == 0xA8C17BFD
} {
    0xA8C17BFD
}

/// Emits overflow-free 16-byte ARM64 `midpoint(x0, x1) -> x0`.
pub fun emit_arm64_midpoint(mut code: Span<u8>, at start: usize) -> usize {
    var p: usize = start
    p = emit_u32(mut code, at: p, 0xCB000028) // sub x8, x1, x0
    p = emit_u32(mut code, at: p, 0xD341FD08) // lsr x8, x8, #1
    p = emit_u32(mut code, at: p, 0x8B080000) // add x0, x0, x8
    emit_u32(mut code, at: p, 0xD65F03C0)     // ret
}
