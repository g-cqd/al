mod al.bootstrap.emit.elf64_obj

/// Self-hosted 64-bit ELF relocatable object (`.o`) writer written in pure `al`.
///
/// Emits a valid `ELFCLASS64` little-endian `ET_REL` object containing `.text`, `.symtab`,
/// `.strtab`, and `.shstrtab` (supporting `EM_AARCH64 = 183` and `EM_X86_64 = 62`),
/// mirroring `Sources/AlEmitObject/Elf64ObjectEmitter.swift`.
pub struct SelfHostElf64 {
    /// ELF64 file header size (`Elf64_Ehdr`) is strictly 64 bytes.
    pub fun ehdrSize() -> usize
    spec { ensures result == 64 } { 64 }

    /// ELF64 section header entry size (`Elf64_Shdr`) is strictly 64 bytes.
    pub fun shdrSize() -> usize
    spec { ensures result == 64 } { 64 }

    /// ELF64 symbol table entry size (`Elf64_Sym`) is strictly 24 bytes.
    pub fun symbolSize() -> usize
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

    private fun writeLe16(mut out: Span<u8>, at pos: usize, _ v: u16) -> usize {
        if pos + 2 <= out.count {
            out[pos] = (v & 0xFF) as u8
            out[pos + 1] = ((v >> 8) & 0xFF) as u8
        }
        pos + 2
    }

    private fun writeLe32(mut out: Span<u8>, at pos: usize, _ v: u32) -> usize {
        if pos + 4 <= out.count {
            out[pos]     = (v & 0xFF) as u8
            out[pos + 1] = ((v >> 8) & 0xFF) as u8
            out[pos + 2] = ((v >> 16) & 0xFF) as u8
            out[pos + 3] = ((v >> 24) & 0xFF) as u8
        }
        pos + 4
    }

    private fun writeLe64(mut out: Span<u8>, at pos: usize, _ v: u64) -> usize {
        let mid: usize = SelfHostElf64.writeLe32(mut out, at: pos, (v & 0xFFFFFFFF) as u32)
        SelfHostElf64.writeLe32(mut out, at: mid, ((v >> 32) & 0xFFFFFFFF) as u32)
    }

    private fun countSymbols(_ functionDirectory: Span<u64>) -> usize {
        var n: usize = 0
        for i in 0..functionDirectory.count {
            if functionDirectory[i] == 0 { return n }
            n += 1
        }
        n
    }

    private fun measureStrtab(_ tokens: Span<u64>, _ functionDirectory: Span<u64>, nsyms: usize) -> usize {
        var sz: usize = 1
        for i in 0..nsyms {
            let tidx: usize = ((functionDirectory[i] >> 32) & 0xFFFFFFFF) as usize
            let nlen: usize = tidx < tokens.count ? tokenLength(tokens[tidx]) : 0
            sz += nlen + 1
        }
        SelfHostElf64.align8(sz)
    }

    private fun writeEhdr(mut out: Span<u8>, machine: u16, shoff: usize) {
        for i in 0..64 { if i < out.count { out[i] = 0 } }
        if out.count < 64 { return }
        out[0] = 0x7F; out[1] = 0x45; out[2] = 0x4C; out[3] = 0x46 // "\x7FELF"
        out[4] = 2; out[5] = 1; out[6] = 1                         // ELFCLASS64, LSB, EV_CURRENT
        var p: usize = 16
        p = SelfHostElf64.writeLe16(mut out, at: p, 1)            // ET_REL
        p = SelfHostElf64.writeLe16(mut out, at: p, machine)      // e_machine (183=AArch64, 62=x86_64)
        p = SelfHostElf64.writeLe32(mut out, at: p, 1)            // EV_CURRENT
        p = SelfHostElf64.writeLe64(mut out, at: p, 0)            // e_entry
        p = SelfHostElf64.writeLe64(mut out, at: p, 0)            // e_phoff
        p = SelfHostElf64.writeLe64(mut out, at: p, shoff as u64) // e_shoff
        p = SelfHostElf64.writeLe32(mut out, at: p, 0)            // e_flags
        p = SelfHostElf64.writeLe16(mut out, at: p, 64)           // e_ehsize
        p = SelfHostElf64.writeLe16(mut out, at: p, 0)            // e_phentsize
        p = SelfHostElf64.writeLe16(mut out, at: p, 0)            // e_phnum
        p = SelfHostElf64.writeLe16(mut out, at: p, 64)           // e_shentsize
        p = SelfHostElf64.writeLe16(mut out, at: p, 5)            // e_shnum (NULL, .text, .symtab, .strtab, .shstrtab)
        let _end: usize = SelfHostElf64.writeLe16(mut out, at: p, 4) // e_shstrndx = 4
    }

    private fun writeShdr(
        mut out: Span<u8>, at pos: usize,
        nameOffset: u32, shType: u32, flags: u64, offset: usize
    ) -> usize {
        var p: usize = pos
        p = SelfHostElf64.writeLe32(mut out, at: p, nameOffset)
        p = SelfHostElf64.writeLe32(mut out, at: p, shType)
        p = SelfHostElf64.writeLe64(mut out, at: p, flags)
        p = SelfHostElf64.writeLe64(mut out, at: p, 0) // sh_addr
        SelfHostElf64.writeLe64(mut out, at: p, offset as u64)
    }

    private fun writeShdrTail(
        mut out: Span<u8>, at pos: usize,
        size: usize, link: u32, info: u32, entsize: u64
    ) -> usize {
        var p: usize = pos
        p = SelfHostElf64.writeLe64(mut out, at: p, size as u64)
        p = SelfHostElf64.writeLe32(mut out, at: p, link)
        p = SelfHostElf64.writeLe32(mut out, at: p, info)
        p = SelfHostElf64.writeLe64(mut out, at: p, 8) // sh_addralign
        SelfHostElf64.writeLe64(mut out, at: p, entsize)
    }

    private fun writeShstrtab(mut out: Span<u8>, at pos: usize) {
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

    private fun writeSymbolsAndStrings(
        _ src: Span<u8>, _ tokens: Span<u64>, _ functionDirectory: Span<u64>,
        nsyms: usize, symoff: usize, stroff: usize, mut out: Span<u8>
    ) {
        // Index 0 = STN_UNDEF (24 zero bytes)
        for i in 0..24 { if symoff + i < out.count { out[symoff + i] = 0 } }
        if stroff < out.count { out[stroff] = 0 }
        var stringCurrent: usize = 1
        for i in 0..nsyms {
            let entry: u64 = functionDirectory[i]
            let codeOffset: u64 = (entry >> 16) & 0xFFFF
            let tidx: usize = ((entry >> 32) & 0xFFFFFFFF) as usize
            let sp: usize = symoff + (i + 1) * 24
            let _s1: usize = SelfHostElf64.writeLe32(mut out, at: sp, stringCurrent as u32)
            if sp + 4 < out.count { out[sp + 4] = 0x12 } // STB_GLOBAL (1<<4) | STT_FUNC (2)
            if sp + 5 < out.count { out[sp + 5] = 0 }
            let _s2: usize = SelfHostElf64.writeLe16(mut out, at: sp + 6, 1) // shndx = .text (1)
            let _s3: usize = SelfHostElf64.writeLe64(mut out, at: sp + 8, codeOffset)
            let _s4: usize = SelfHostElf64.writeLe64(mut out, at: sp + 16, 0)
            if tidx < tokens.count {
                let noff: usize = tokenOffset(tokens[tidx])
                let nlen: usize = tokenLength(tokens[tidx])
                for k in 0..nlen {
                    if noff + k < src.count && stroff + stringCurrent + k < out.count {
                        out[stroff + stringCurrent + k] = src[noff + k]
                    }
                }
                stringCurrent += nlen
            }
            if stroff + stringCurrent < out.count { out[stroff + stringCurrent] = 0 }
            stringCurrent += 1
        }
    }

    /// Emits a complete 64-bit ELF relocatable object (`.o`) into `out`; returns total byte size (`0` on overflow).
    pub fun emitObject(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
        _ functionDirectory: Span<u64>, machine: u16, mut out: Span<u8>
    ) -> usize {
        if textLength > 1_000_000_000 { return 0 }
        let nsyms: usize = SelfHostElf64.countSymbols(functionDirectory)
        let textOffset: usize = 64
        let alignedText: usize = SelfHostElf64.align8(textLength)
        let symoff: usize = textOffset + alignedText
        let symbolBytes: usize = (nsyms + 1) * 24
        let stroff: usize = symoff + symbolBytes
        let stringBytes: usize = SelfHostElf64.measureStrtab(tokens, functionDirectory, nsyms: nsyms)
        let shstroff: usize = stroff + stringBytes
        let shoff: usize = shstroff + 40
        let total: usize = shoff + 5 * 64
        if total > out.count { return 0 }

        SelfHostElf64.writeEhdr(mut out, machine: machine, shoff: shoff)
        for i in 0..alignedText {
            out[textOffset + i] = i < textLength && i < code.count ? code[i] : 0
        }
        SelfHostElf64.writeSymbolsAndStrings(src, tokens, functionDirectory, nsyms: nsyms, symoff: symoff, stroff: stroff, mut out)
        SelfHostElf64.writeShstrtab(mut out, at: shstroff)

        // 5 Section Headers: NULL (0), .text (1), .symtab (2), .strtab (3), .shstrtab (4)
        for i in 0..64 { out[shoff + i] = 0 }
        let s1: usize = SelfHostElf64.writeShdr(mut out, at: shoff + 64, nameOffset: 1, shType: 1, flags: 6, offset: textOffset)
        let _t1: usize = SelfHostElf64.writeShdrTail(mut out, at: s1, size: textLength, link: 0, info: 0, entsize: 0)
        let s2: usize = SelfHostElf64.writeShdr(mut out, at: shoff + 128, nameOffset: 7, shType: 2, flags: 0, offset: symoff)
        let _t2: usize = SelfHostElf64.writeShdrTail(mut out, at: s2, size: symbolBytes, link: 3, info: 1, entsize: 24)
        let s3: usize = SelfHostElf64.writeShdr(mut out, at: shoff + 192, nameOffset: 15, shType: 3, flags: 0, offset: stroff)
        let _t3: usize = SelfHostElf64.writeShdrTail(mut out, at: s3, size: stringBytes, link: 0, info: 0, entsize: 0)
        let s4: usize = SelfHostElf64.writeShdr(mut out, at: shoff + 256, nameOffset: 23, shType: 3, flags: 0, offset: shstroff)
        let _t4: usize = SelfHostElf64.writeShdrTail(mut out, at: s4, size: 33, link: 0, info: 0, entsize: 0)
        total
    }
}

/// Top-level C-ABI bootstrap entry point emitting a 64-bit ELF relocatable object (`.o`).
pub fun al_emit_elf64_object(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
    _ functionDirectory: Span<u64>, machine: u16, mut out: Span<u8>
) -> usize {
    SelfHostElf64.emitObject(src, tokens, code, textLength: textLength, functionDirectory, machine: machine, mut out)
}
