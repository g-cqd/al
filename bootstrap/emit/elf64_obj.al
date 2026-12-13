mod al.bootstrap.emit.elf64_obj

/// Self-hosted 64-bit ELF relocatable object (`.o`) writer written in pure `al`.
///
/// Emits a valid `ELFCLASS64` little-endian `ET_REL` object containing `.text`, `.symtab`,
/// `.strtab`, and `.shstrtab` (supporting `EM_AARCH64 = 183` and `EM_X86_64 = 62`),
/// mirroring `Sources/AlEmitObject/Elf64ObjectEmitter.swift`.
pub struct SelfHostElf64 {
    /// ELF64 file header size (`Elf64_Ehdr`) is strictly 64 bytes.
    pub fun ehdr_size() -> usize
    spec { ensures result == 64 } { 64 }

    /// ELF64 section header entry size (`Elf64_Shdr`) is strictly 64 bytes.
    pub fun shdr_size() -> usize
    spec { ensures result == 64 } { 64 }

    /// ELF64 symbol table entry size (`Elf64_Sym`) is strictly 24 bytes.
    pub fun sym_size() -> usize
    spec { ensures result == 24 } { 24 }

    /// Rounds `n` up to an 8-byte ELF64 alignment boundary without overflow.
    pub fun align8(_ n: usize) -> usize
    spec {
        requires n <= 1_000_000_000
        ensures  result >= n
        ensures  (result & 7) == 0
    } {
        (n + 7) & (~7)
    }

    private fun write_le16(mut out: Span<u8>, at pos: usize, _ v: u16) -> usize {
        if pos + 2 <= out.count {
            out[pos] = (v & 0xFF) as u8
            out[pos + 1] = ((v >> 8) & 0xFF) as u8
        }
        pos + 2
    }

    private fun write_le32(mut out: Span<u8>, at pos: usize, _ v: u32) -> usize {
        if pos + 4 <= out.count {
            out[pos]     = (v & 0xFF) as u8
            out[pos + 1] = ((v >> 8) & 0xFF) as u8
            out[pos + 2] = ((v >> 16) & 0xFF) as u8
            out[pos + 3] = ((v >> 24) & 0xFF) as u8
        }
        pos + 4
    }

    private fun write_le64(mut out: Span<u8>, at pos: usize, _ v: u64) -> usize {
        let mid: usize = SelfHostElf64.write_le32(mut out, at: pos, (v & 0xFFFFFFFF) as u32)
        SelfHostElf64.write_le32(mut out, at: mid, ((v >> 32) & 0xFFFFFFFF) as u32)
    }

    private fun count_syms(_ fn_dir: Span<u64>) -> usize {
        var n: usize = 0
        for i in 0..fn_dir.count {
            if fn_dir[i] == 0 { return n }
            n += 1
        }
        n
    }

    private fun measure_strtab(_ tokens: Span<u64>, _ fn_dir: Span<u64>, nsyms: usize) -> usize {
        var sz: usize = 1
        for i in 0..nsyms {
            let tidx: usize = ((fn_dir[i] >> 32) & 0xFFFFFFFF) as usize
            let nlen: usize = tidx < tokens.count ? tok_len(tokens[tidx]) : 0
            sz += nlen + 1
        }
        SelfHostElf64.align8(sz)
    }

    private fun write_ehdr(mut out: Span<u8>, machine: u16, shoff: usize) {
        for i in 0..64 { if i < out.count { out[i] = 0 } }
        if out.count < 64 { return }
        out[0] = 0x7F; out[1] = 0x45; out[2] = 0x4C; out[3] = 0x46 // "\x7FELF"
        out[4] = 2; out[5] = 1; out[6] = 1                         // ELFCLASS64, LSB, EV_CURRENT
        var p: usize = 16
        p = SelfHostElf64.write_le16(mut out, at: p, 1)            // ET_REL
        p = SelfHostElf64.write_le16(mut out, at: p, machine)      // e_machine (183=AArch64, 62=x86_64)
        p = SelfHostElf64.write_le32(mut out, at: p, 1)            // EV_CURRENT
        p = SelfHostElf64.write_le64(mut out, at: p, 0)            // e_entry
        p = SelfHostElf64.write_le64(mut out, at: p, 0)            // e_phoff
        p = SelfHostElf64.write_le64(mut out, at: p, shoff as u64) // e_shoff
        p = SelfHostElf64.write_le32(mut out, at: p, 0)            // e_flags
        p = SelfHostElf64.write_le16(mut out, at: p, 64)           // e_ehsize
        p = SelfHostElf64.write_le16(mut out, at: p, 0)            // e_phentsize
        p = SelfHostElf64.write_le16(mut out, at: p, 0)            // e_phnum
        p = SelfHostElf64.write_le16(mut out, at: p, 64)           // e_shentsize
        p = SelfHostElf64.write_le16(mut out, at: p, 5)            // e_shnum (NULL, .text, .symtab, .strtab, .shstrtab)
        let _end: usize = SelfHostElf64.write_le16(mut out, at: p, 4) // e_shstrndx = 4
    }

    private fun write_shdr(
        mut out: Span<u8>, at pos: usize,
        name_off: u32, sh_type: u32, flags: u64, offset: usize
    ) -> usize {
        var p: usize = pos
        p = SelfHostElf64.write_le32(mut out, at: p, name_off)
        p = SelfHostElf64.write_le32(mut out, at: p, sh_type)
        p = SelfHostElf64.write_le64(mut out, at: p, flags)
        p = SelfHostElf64.write_le64(mut out, at: p, 0) // sh_addr
        SelfHostElf64.write_le64(mut out, at: p, offset as u64)
    }

    private fun write_shdr_tail(
        mut out: Span<u8>, at pos: usize,
        size: usize, link: u32, info: u32, entsize: u64
    ) -> usize {
        var p: usize = pos
        p = SelfHostElf64.write_le64(mut out, at: p, size as u64)
        p = SelfHostElf64.write_le32(mut out, at: p, link)
        p = SelfHostElf64.write_le32(mut out, at: p, info)
        p = SelfHostElf64.write_le64(mut out, at: p, 8) // sh_addralign
        SelfHostElf64.write_le64(mut out, at: p, entsize)
    }

    private fun write_shstrtab(mut out: Span<u8>, at pos: usize) {
        // "\0.text\0.symtab\0.strtab\0.shstrtab\0" (33 bytes, padded to 40)
        for i in 0..40 { if pos + i < out.count { out[pos + i] = 0 } }
        if pos + 33 > out.count { return }
        // [1..6] ".text"
        out[pos + 1] = 46; out[pos + 2] = 116; out[pos + 3] = 101; out[pos + 4] = 120; out[pos + 5] = 116
        // [7..14] ".symtab"
        out[pos + 7] = 46; out[pos + 8] = 115; out[pos + 9] = 121; out[pos + 10] = 109
        out[pos + 11] = 116; out[pos + 12] = 97; out[pos + 13] = 98
        // [15..22] ".strtab"
        out[pos + 15] = 46; out[pos + 16] = 115; out[pos + 17] = 116; out[pos + 18] = 114
        out[pos + 19] = 116; out[pos + 20] = 97; out[pos + 21] = 98
        // [23..32] ".shstrtab"
        out[pos + 23] = 46; out[pos + 24] = 115; out[pos + 25] = 104; out[pos + 26] = 115
        out[pos + 27] = 116; out[pos + 28] = 114; out[pos + 29] = 116; out[pos + 30] = 97; out[pos + 31] = 98
    }

    private fun write_syms_and_strings(
        _ src: Span<u8>, _ tokens: Span<u64>, _ fn_dir: Span<u64>,
        nsyms: usize, symoff: usize, stroff: usize, mut out: Span<u8>
    ) {
        // Index 0 = STN_UNDEF (24 zero bytes)
        for i in 0..24 { if symoff + i < out.count { out[symoff + i] = 0 } }
        if stroff < out.count { out[stroff] = 0 }
        var str_cur: usize = 1
        for i in 0..nsyms {
            let entry: u64 = fn_dir[i]
            let code_off: u64 = (entry >> 16) & 0xFFFF
            let tidx: usize = ((entry >> 32) & 0xFFFFFFFF) as usize
            let sp: usize = symoff + (i + 1) * 24
            let _s1: usize = SelfHostElf64.write_le32(mut out, at: sp, str_cur as u32)
            if sp + 4 < out.count { out[sp + 4] = 0x12 } // STB_GLOBAL (1<<4) | STT_FUNC (2)
            if sp + 5 < out.count { out[sp + 5] = 0 }
            let _s2: usize = SelfHostElf64.write_le16(mut out, at: sp + 6, 1) // shndx = .text (1)
            let _s3: usize = SelfHostElf64.write_le64(mut out, at: sp + 8, code_off)
            let _s4: usize = SelfHostElf64.write_le64(mut out, at: sp + 16, 0)
            if tidx < tokens.count {
                let noff: usize = tok_off(tokens[tidx])
                let nlen: usize = tok_len(tokens[tidx])
                for k in 0..nlen {
                    if noff + k < src.count && stroff + str_cur + k < out.count {
                        out[stroff + str_cur + k] = src[noff + k]
                    }
                }
                str_cur += nlen
            }
            if stroff + str_cur < out.count { out[stroff + str_cur] = 0 }
            str_cur += 1
        }
    }

    /// Emits a complete 64-bit ELF relocatable object (`.o`) into `out`; returns total byte size (`0` on overflow).
    pub fun emit_object(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
        _ fn_dir: Span<u64>, machine: u16, mut out: Span<u8>
    ) -> usize {
        if text_len > 1_000_000_000 { return 0 }
        let nsyms: usize = SelfHostElf64.count_syms(fn_dir)
        let text_off: usize = 64
        let aligned_text: usize = SelfHostElf64.align8(text_len)
        let symoff: usize = text_off + aligned_text
        let sym_bytes: usize = (nsyms + 1) * 24
        let stroff: usize = symoff + sym_bytes
        let str_bytes: usize = SelfHostElf64.measure_strtab(tokens, fn_dir, nsyms: nsyms)
        let shstroff: usize = stroff + str_bytes
        let shoff: usize = shstroff + 40
        let total: usize = shoff + 5 * 64
        if total > out.count { return 0 }

        SelfHostElf64.write_ehdr(mut out, machine: machine, shoff: shoff)
        for i in 0..aligned_text {
            out[text_off + i] = i < text_len && i < code.count ? code[i] : 0
        }
        SelfHostElf64.write_syms_and_strings(src, tokens, fn_dir, nsyms: nsyms, symoff: symoff, stroff: stroff, mut out)
        SelfHostElf64.write_shstrtab(mut out, at: shstroff)

        // 5 Section Headers: NULL (0), .text (1), .symtab (2), .strtab (3), .shstrtab (4)
        for i in 0..64 { out[shoff + i] = 0 }
        let s1: usize = SelfHostElf64.write_shdr(mut out, at: shoff + 64, name_off: 1, sh_type: 1, flags: 6, offset: text_off)
        let _t1: usize = SelfHostElf64.write_shdr_tail(mut out, at: s1, size: text_len, link: 0, info: 0, entsize: 0)
        let s2: usize = SelfHostElf64.write_shdr(mut out, at: shoff + 128, name_off: 7, sh_type: 2, flags: 0, offset: symoff)
        let _t2: usize = SelfHostElf64.write_shdr_tail(mut out, at: s2, size: sym_bytes, link: 3, info: 1, entsize: 24)
        let s3: usize = SelfHostElf64.write_shdr(mut out, at: shoff + 192, name_off: 15, sh_type: 3, flags: 0, offset: stroff)
        let _t3: usize = SelfHostElf64.write_shdr_tail(mut out, at: s3, size: str_bytes, link: 0, info: 0, entsize: 0)
        let s4: usize = SelfHostElf64.write_shdr(mut out, at: shoff + 256, name_off: 23, sh_type: 3, flags: 0, offset: shstroff)
        let _t4: usize = SelfHostElf64.write_shdr_tail(mut out, at: s4, size: 33, link: 0, info: 0, entsize: 0)
        total
    }
}

/// Top-level C-ABI bootstrap entry point emitting a 64-bit ELF relocatable object (`.o`).
pub fun al_emit_elf64_object(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
    _ fn_dir: Span<u64>, machine: u16, mut out: Span<u8>
) -> usize {
    SelfHostElf64.emit_object(src, tokens, code, text_len: text_len, fn_dir, machine: machine, mut out)
}
