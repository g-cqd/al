mod al.bootstrap.emit.macho_obj

/// Self-hosted 64-bit Apple Silicon Mach-O relocatable object (`.o`) writer written in pure `al`.
///
/// Produces a real linkable `MH_MAGIC_64` (`0xFEEDFACF`), `CPU_TYPE_ARM64` (`0x0100000C`),
/// `MH_OBJECT` (`1`) binary containing `LC_SEGMENT_64` (`__text`), `LC_SYMTAB`, `nlist_64`
/// external symbol entries (`_name`), and a NUL-terminated string table directly linkable by Apple `ld`!
pub struct SelfHostMachO {
    /// Mach-O 64-bit header (32B) + `LC_SEGMENT_64` (72B) + `section_64` (80B) + `LC_SYMTAB` (24B) = 208 bytes.
    pub fun headerSize() -> usize
    spec {
        ensures result == 208
    } {
        208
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
        let mid: usize = SelfHostMachO.writeLe32(mut out, at: pos, (v & 0xFFFFFFFF) as u32)
        SelfHostMachO.writeLe32(mut out, at: mid, ((v >> 32) & 0xFFFFFFFF) as u32)
    }

    private fun writeName16(
        mut out: Span<u8>, at pos: usize,
        _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8, _ b4: u8, _ b5: u8
    ) -> usize {
        for i in 0..16 {
            if pos + i < out.count { out[pos + i] = 0 }
        }
        if pos + 6 <= out.count {
            out[pos] = b0; out[pos + 1] = b1; out[pos + 2] = b2
            out[pos + 3] = b3; out[pos + 4] = b4; out[pos + 5] = b5
        }
        pos + 16
    }

    private fun countDirectoryEntries(_ functionDirectory: Span<u64>) -> usize {
        var n: usize = 0
        for i in 0..functionDirectory.count {
            if functionDirectory[i] == 0 { return n }
            n += 1
        }
        n
    }

    private fun measureStrtab(_ tokens: Span<u64>, _ functionDirectory: Span<u64>, nsyms: usize) -> usize {
        var sz: usize = 1 // leading NUL byte
        for i in 0..nsyms {
            let tidx: usize = ((functionDirectory[i] >> 32) & 0xFFFFFFFF) as usize
            let nlen: usize = tidx < tokens.count ? tokenLength(tokens[tidx]) : 0
            sz += 1 + nlen + 1 // '_' + name + '\0'
        }
        (sz + 3) & (~3)
    }

    private fun emitHeaders(
        mut out: Span<u8>, textLength: usize,
        reloff: usize, nreloc: usize,
        symoff: usize, nsyms: usize, stroff: usize, strsize: usize
    ) -> usize {
        var p: usize = 0
        // 1. mach_header_64 (32 bytes)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0xFEEDFACF) // MH_MAGIC_64
        p = SelfHostMachO.writeLe32(mut out, at: p, 0x0100000C) // CPU_TYPE_ARM64
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)          // CPU_SUBTYPE_ARM64_ALL
        p = SelfHostMachO.writeLe32(mut out, at: p, 1)          // MH_OBJECT
        p = SelfHostMachO.writeLe32(mut out, at: p, 2)          // ncmds = 2 (LC_SEGMENT_64 + LC_SYMTAB)
        p = SelfHostMachO.writeLe32(mut out, at: p, 176)        // sizeofcmds = 152 + 24
        p = SelfHostMachO.writeLe32(mut out, at: p, 0x2000)     // MH_SUBSECTIONS_VIA_SYMBOLS
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)

        // 2. LC_SEGMENT_64 (72 bytes)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0x19)
        p = SelfHostMachO.writeLe32(mut out, at: p, 152)
        p = SelfHostMachO.writeName16(mut out, at: p, 0, 0, 0, 0, 0, 0)
        p = SelfHostMachO.writeLe64(mut out, at: p, 0)
        p = SelfHostMachO.writeLe64(mut out, at: p, textLength as u64)
        p = SelfHostMachO.writeLe64(mut out, at: p, 208)
        p = SelfHostMachO.writeLe64(mut out, at: p, textLength as u64)
        p = SelfHostMachO.writeLe32(mut out, at: p, 7)
        p = SelfHostMachO.writeLe32(mut out, at: p, 5)
        p = SelfHostMachO.writeLe32(mut out, at: p, 1)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)

        // 3. section_64 `__text` in `__TEXT` (80 bytes)
        p = SelfHostMachO.writeName16(mut out, at: p, 95, 95, 116, 101, 120, 116)
        p = SelfHostMachO.writeName16(mut out, at: p, 95, 95, 84, 69, 88, 84)
        p = SelfHostMachO.writeLe64(mut out, at: p, 0)
        p = SelfHostMachO.writeLe64(mut out, at: p, textLength as u64)
        p = SelfHostMachO.writeLe32(mut out, at: p, 208)
        p = SelfHostMachO.writeLe32(mut out, at: p, 2)
        p = SelfHostMachO.writeLe32(mut out, at: p, reloff as u32)
        p = SelfHostMachO.writeLe32(mut out, at: p, nreloc as u32)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0x80000400)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0)

        // 4. LC_SYMTAB (24 bytes)
        p = SelfHostMachO.writeLe32(mut out, at: p, 0x02)
        p = SelfHostMachO.writeLe32(mut out, at: p, 24)
        p = SelfHostMachO.writeLe32(mut out, at: p, symoff as u32)
        p = SelfHostMachO.writeLe32(mut out, at: p, nsyms as u32)
        p = SelfHostMachO.writeLe32(mut out, at: p, stroff as u32)
        SelfHostMachO.writeLe32(mut out, at: p, strsize as u32)
    }

    private fun writeSymtabAndStrtab(
        _ src: Span<u8>, _ tokens: Span<u64>, _ functionDirectory: Span<u64>, nsyms: usize,
        symoff: usize, stroff: usize, strsize: usize, mut out: Span<u8>
    ) {
        for i in 0..strsize {
            if stroff + i < out.count { out[stroff + i] = 0 }
        }
        var stringCurrent: usize = 1 // index 0 is leading '\0'
        for i in 0..nsyms {
            let entry: u64 = functionDirectory[i]
            let tidx: usize = ((entry >> 32) & 0xFFFFFFFF) as usize
            let functionOffset: u64 = (entry >> 16) & 0xFFFF
            let nlistPosition: usize = symoff + i * 16
            let _a: usize = SelfHostMachO.writeLe32(mut out, at: nlistPosition, stringCurrent as u32)
            // n_type = 0x0F (N_SECT | N_EXT), n_sect = 1, n_desc = 0
            let _b: usize = SelfHostMachO.writeLe32(mut out, at: nlistPosition + 4, 0x0000010F)
            let _c: usize = SelfHostMachO.writeLe64(mut out, at: nlistPosition + 8, functionOffset)

            if stroff + stringCurrent < out.count { out[stroff + stringCurrent] = 95 } // '_'
            stringCurrent += 1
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

    /// Emits a complete, Apple-`ld`-linkable 64-bit ARM64 Mach-O `.o` object with `LC_SYMTAB` symbols.
    pub fun emitObject(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
        _ functionDirectory: Span<u64>, mut out: Span<u8>
    ) -> usize {
        let nsyms: usize = SelfHostMachO.countDirectoryEntries(functionDirectory)
        let alignedText: usize = (textLength + 3) & (~3)
        let symoff: usize = SelfHostMachO.headerSize() + alignedText
        let stroff: usize = symoff + nsyms * 16
        let strsize: usize = SelfHostMachO.measureStrtab(tokens, functionDirectory, nsyms: nsyms)
        let total: usize = stroff + strsize
        if total > out.count { return 0 }

        let p: usize = SelfHostMachO.emitHeaders(
            mut out, textLength: textLength, reloff: 0, nreloc: 0,
            symoff: symoff, nsyms: nsyms, stroff: stroff, strsize: strsize
        )
        for i in 0..alignedText {
            out[p + i] = i < textLength && i < code.count ? code[i] : 0
        }
        SelfHostMachO.writeSymtabAndStrtab(
            src, tokens, functionDirectory, nsyms: nsyms, symoff: symoff, stroff: stroff, strsize: strsize, mut out
        )
        total
    }

    /// Emits a Mach-O `.o` containing a single `ARM64_RELOC_BRANCH26` external `BL` relocation
    /// pointing to `ext_sym` (e.g. `_add_pair`) at code offset `reloc_addr`.
    pub fun emitObjectWithBranch26Relocation(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
        _ functionDirectory: Span<u64>, relocationAddress: u32, _ externalSymbol: Span<u8>, mut out: Span<u8>
    ) -> usize {
        let localSymbols: usize = SelfHostMachO.countDirectoryEntries(functionDirectory)
        let nsyms: usize = localSymbols + 1
        let alignedText: usize = (textLength + 3) & (~3)
        let reloff: usize = SelfHostMachO.headerSize() + alignedText
        let symoff: usize = reloff + 8
        let stroff: usize = symoff + nsyms * 16
        let baseString: usize = SelfHostMachO.measureStrtab(tokens, functionDirectory, nsyms: localSymbols)
        let strsize: usize = (baseString + externalSymbol.count + 2 + 3) & (~3)
        let total: usize = stroff + strsize
        if total > out.count { return 0 }

        let p: usize = SelfHostMachO.emitHeaders(
            mut out, textLength: textLength, reloff: reloff, nreloc: 1,
            symoff: symoff, nsyms: nsyms, stroff: stroff, strsize: strsize
        )
        for i in 0..alignedText { out[p + i] = i < textLength && i < code.count ? code[i] : 0 }
        // Mach-O relocation_info (8 bytes): r_address = reloc_addr,
        // r_info = symnum | (pcrel=1 << 24) | (len=2 << 25) | (extern=1 << 27) | (BRANCH26=2 << 28)
        let _r1: usize = SelfHostMachO.writeLe32(mut out, at: reloff, relocationAddress)
        let rInfo: u32 = (localSymbols as u32) | 0x2D000000
        let _r2: usize = SelfHostMachO.writeLe32(mut out, at: reloff + 4, rInfo)

        SelfHostMachO.writeSymtabAndStrtab(
            src, tokens, functionDirectory, nsyms: localSymbols, symoff: symoff, stroff: stroff, strsize: strsize, mut out
        )
        // Append undefined external symbol (`N_UNDF | N_EXT` = 0x01) at index `local_syms`
        let externalStringOffset: usize = baseString
        let externalNlist: usize = symoff + localSymbols * 16
        let _e1: usize = SelfHostMachO.writeLe32(mut out, at: externalNlist, externalStringOffset as u32)
        let _e2: usize = SelfHostMachO.writeLe32(mut out, at: externalNlist + 4, 0x00000001)
        let _e3: usize = SelfHostMachO.writeLe64(mut out, at: externalNlist + 8, 0)
        for k in 0..externalSymbol.count {
            if stroff + externalStringOffset + k < out.count { out[stroff + externalStringOffset + k] = externalSymbol[k] }
        }
        total
    }
}

/// Top-level C-ABI bootstrap entry point emitting a linkable ARM64 Mach-O `.o` with `LC_SYMTAB`.
pub fun al_emit_macho_object(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
    _ functionDirectory: Span<u64>, mut out: Span<u8>
) -> usize {
    SelfHostMachO.emitObject(src, tokens, code, textLength: textLength, functionDirectory, mut out)
}

/// Top-level C-ABI bootstrap entry point emitting a Mach-O `.o` with an `ARM64_RELOC_BRANCH26` relocation.
pub fun al_emit_macho_object_reloc(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, textLength: usize,
    _ functionDirectory: Span<u64>, relocationAddress: u32, _ externalSymbol: Span<u8>, mut out: Span<u8>
) -> usize {
    SelfHostMachO.emitObjectWithBranch26Relocation(
        src, tokens, code, textLength: textLength, functionDirectory, relocationAddress: relocationAddress, externalSymbol, mut out
    )
}
