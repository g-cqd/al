mod al.bootstrap.emit.macho_obj

/// Self-hosted 64-bit Apple Silicon Mach-O relocatable object (`.o`) writer written in pure `al`.
///
/// Produces a real linkable `MH_MAGIC_64` (`0xFEEDFACF`), `CPU_TYPE_ARM64` (`0x0100000C`),
/// `MH_OBJECT` (`1`) binary containing `LC_SEGMENT_64` (`__text`), `LC_SYMTAB`, `nlist_64`
/// external symbol entries (`_name`), and a NUL-terminated string table directly linkable by Apple `ld`!
pub struct SelfHostMachO {
    /// Mach-O 64-bit header (32B) + `LC_SEGMENT_64` (72B) + `section_64` (80B) + `LC_SYMTAB` (24B) = 208 bytes.
    pub fun header_size() -> usize
    spec {
        ensures result == 208
    } {
        208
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
        let mid: usize = SelfHostMachO.write_le32(mut out, at: pos, (v & 0xFFFFFFFF) as u32)
        SelfHostMachO.write_le32(mut out, at: mid, ((v >> 32) & 0xFFFFFFFF) as u32)
    }

    private fun write_name16(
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

    private fun count_dir_entries(_ fn_dir: Span<u64>) -> usize {
        var n: usize = 0
        for i in 0..fn_dir.count {
            if fn_dir[i] == 0 { return n }
            n += 1
        }
        n
    }

    private fun measure_strtab(_ tokens: Span<u64>, _ fn_dir: Span<u64>, nsyms: usize) -> usize {
        var sz: usize = 1 // leading NUL byte
        for i in 0..nsyms {
            let tidx: usize = ((fn_dir[i] >> 32) & 0xFFFFFFFF) as usize
            let nlen: usize = tidx < tokens.count ? tok_len(tokens[tidx]) : 0
            sz += 1 + nlen + 1 // '_' + name + '\0'
        }
        (sz + 3) & (~3)
    }

    private fun emit_headers(
        mut out: Span<u8>, text_len: usize,
        reloff: usize, nreloc: usize,
        symoff: usize, nsyms: usize, stroff: usize, strsize: usize
    ) -> usize {
        var p: usize = 0
        // 1. mach_header_64 (32 bytes)
        p = SelfHostMachO.write_le32(mut out, at: p, 0xFEEDFACF) // MH_MAGIC_64
        p = SelfHostMachO.write_le32(mut out, at: p, 0x0100000C) // CPU_TYPE_ARM64
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // CPU_SUBTYPE_ARM64_ALL
        p = SelfHostMachO.write_le32(mut out, at: p, 1)          // MH_OBJECT
        p = SelfHostMachO.write_le32(mut out, at: p, 2)          // ncmds = 2 (LC_SEGMENT_64 + LC_SYMTAB)
        p = SelfHostMachO.write_le32(mut out, at: p, 176)        // sizeofcmds = 152 + 24
        p = SelfHostMachO.write_le32(mut out, at: p, 0x2000)     // MH_SUBSECTIONS_VIA_SYMBOLS
        p = SelfHostMachO.write_le32(mut out, at: p, 0)

        // 2. LC_SEGMENT_64 (72 bytes)
        p = SelfHostMachO.write_le32(mut out, at: p, 0x19)
        p = SelfHostMachO.write_le32(mut out, at: p, 152)
        p = SelfHostMachO.write_name16(mut out, at: p, 0, 0, 0, 0, 0, 0)
        p = SelfHostMachO.write_le64(mut out, at: p, 0)
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64)
        p = SelfHostMachO.write_le64(mut out, at: p, 208)
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64)
        p = SelfHostMachO.write_le32(mut out, at: p, 7)
        p = SelfHostMachO.write_le32(mut out, at: p, 5)
        p = SelfHostMachO.write_le32(mut out, at: p, 1)
        p = SelfHostMachO.write_le32(mut out, at: p, 0)

        // 3. section_64 `__text` in `__TEXT` (80 bytes)
        p = SelfHostMachO.write_name16(mut out, at: p, 95, 95, 116, 101, 120, 116)
        p = SelfHostMachO.write_name16(mut out, at: p, 95, 95, 84, 69, 88, 84)
        p = SelfHostMachO.write_le64(mut out, at: p, 0)
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64)
        p = SelfHostMachO.write_le32(mut out, at: p, 208)
        p = SelfHostMachO.write_le32(mut out, at: p, 2)
        p = SelfHostMachO.write_le32(mut out, at: p, reloff as u32)
        p = SelfHostMachO.write_le32(mut out, at: p, nreloc as u32)
        p = SelfHostMachO.write_le32(mut out, at: p, 0x80000400)
        p = SelfHostMachO.write_le32(mut out, at: p, 0)
        p = SelfHostMachO.write_le32(mut out, at: p, 0)
        p = SelfHostMachO.write_le32(mut out, at: p, 0)

        // 4. LC_SYMTAB (24 bytes)
        p = SelfHostMachO.write_le32(mut out, at: p, 0x02)
        p = SelfHostMachO.write_le32(mut out, at: p, 24)
        p = SelfHostMachO.write_le32(mut out, at: p, symoff as u32)
        p = SelfHostMachO.write_le32(mut out, at: p, nsyms as u32)
        p = SelfHostMachO.write_le32(mut out, at: p, stroff as u32)
        SelfHostMachO.write_le32(mut out, at: p, strsize as u32)
    }

    private fun write_symtab_and_strtab(
        _ src: Span<u8>, _ tokens: Span<u64>, _ fn_dir: Span<u64>, nsyms: usize,
        symoff: usize, stroff: usize, strsize: usize, mut out: Span<u8>
    ) {
        for i in 0..strsize {
            if stroff + i < out.count { out[stroff + i] = 0 }
        }
        var str_cur: usize = 1 // index 0 is leading '\0'
        for i in 0..nsyms {
            let entry: u64 = fn_dir[i]
            let tidx: usize = ((entry >> 32) & 0xFFFFFFFF) as usize
            let fn_off: u64 = (entry >> 16) & 0xFFFF
            let nlist_pos: usize = symoff + i * 16
            let _a: usize = SelfHostMachO.write_le32(mut out, at: nlist_pos, str_cur as u32)
            // n_type = 0x0F (N_SECT | N_EXT), n_sect = 1, n_desc = 0
            let _b: usize = SelfHostMachO.write_le32(mut out, at: nlist_pos + 4, 0x0000010F)
            let _c: usize = SelfHostMachO.write_le64(mut out, at: nlist_pos + 8, fn_off)

            if stroff + str_cur < out.count { out[stroff + str_cur] = 95 } // '_'
            str_cur += 1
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

    /// Emits a complete, Apple-`ld`-linkable 64-bit ARM64 Mach-O `.o` object with `LC_SYMTAB` symbols.
    pub fun emit_object(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
        _ fn_dir: Span<u64>, mut out: Span<u8>
    ) -> usize {
        let nsyms: usize = SelfHostMachO.count_dir_entries(fn_dir)
        let aligned_text: usize = (text_len + 3) & (~3)
        let symoff: usize = SelfHostMachO.header_size() + aligned_text
        let stroff: usize = symoff + nsyms * 16
        let strsize: usize = SelfHostMachO.measure_strtab(tokens, fn_dir, nsyms: nsyms)
        let total: usize = stroff + strsize
        if total > out.count { return 0 }

        let p: usize = SelfHostMachO.emit_headers(
            mut out, text_len: text_len, reloff: 0, nreloc: 0,
            symoff: symoff, nsyms: nsyms, stroff: stroff, strsize: strsize
        )
        for i in 0..aligned_text {
            out[p + i] = i < text_len && i < code.count ? code[i] : 0
        }
        SelfHostMachO.write_symtab_and_strtab(
            src, tokens, fn_dir, nsyms: nsyms, symoff: symoff, stroff: stroff, strsize: strsize, mut out
        )
        total
    }

    /// Emits a Mach-O `.o` containing a single `ARM64_RELOC_BRANCH26` external `BL` relocation
    /// pointing to `ext_sym` (e.g. `_add_pair`) at code offset `reloc_addr`.
    pub fun emit_object_with_branch26_reloc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
        _ fn_dir: Span<u64>, reloc_addr: u32, _ ext_sym: Span<u8>, mut out: Span<u8>
    ) -> usize {
        let local_syms: usize = SelfHostMachO.count_dir_entries(fn_dir)
        let nsyms: usize = local_syms + 1
        let aligned_text: usize = (text_len + 3) & (~3)
        let reloff: usize = SelfHostMachO.header_size() + aligned_text
        let symoff: usize = reloff + 8
        let stroff: usize = symoff + nsyms * 16
        let base_str: usize = SelfHostMachO.measure_strtab(tokens, fn_dir, nsyms: local_syms)
        let strsize: usize = (base_str + ext_sym.count + 2 + 3) & (~3)
        let total: usize = stroff + strsize
        if total > out.count { return 0 }

        let p: usize = SelfHostMachO.emit_headers(
            mut out, text_len: text_len, reloff: reloff, nreloc: 1,
            symoff: symoff, nsyms: nsyms, stroff: stroff, strsize: strsize
        )
        for i in 0..aligned_text { out[p + i] = i < text_len && i < code.count ? code[i] : 0 }
        // Mach-O relocation_info (8 bytes): r_address = reloc_addr,
        // r_info = symnum | (pcrel=1 << 24) | (len=2 << 25) | (extern=1 << 27) | (BRANCH26=2 << 28)
        let _r1: usize = SelfHostMachO.write_le32(mut out, at: reloff, reloc_addr)
        let r_info: u32 = (local_syms as u32) | 0x2D000000
        let _r2: usize = SelfHostMachO.write_le32(mut out, at: reloff + 4, r_info)

        SelfHostMachO.write_symtab_and_strtab(
            src, tokens, fn_dir, nsyms: local_syms, symoff: symoff, stroff: stroff, strsize: strsize, mut out
        )
        // Append undefined external symbol (`N_UNDF | N_EXT` = 0x01) at index `local_syms`
        let ext_str_off: usize = base_str
        let ext_nlist: usize = symoff + local_syms * 16
        let _e1: usize = SelfHostMachO.write_le32(mut out, at: ext_nlist, ext_str_off as u32)
        let _e2: usize = SelfHostMachO.write_le32(mut out, at: ext_nlist + 4, 0x00000001)
        let _e3: usize = SelfHostMachO.write_le64(mut out, at: ext_nlist + 8, 0)
        for k in 0..ext_sym.count {
            if stroff + ext_str_off + k < out.count { out[stroff + ext_str_off + k] = ext_sym[k] }
        }
        total
    }
}

/// Top-level C-ABI bootstrap entry point emitting a linkable ARM64 Mach-O `.o` with `LC_SYMTAB`.
pub fun al_emit_macho_object(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
    _ fn_dir: Span<u64>, mut out: Span<u8>
) -> usize {
    SelfHostMachO.emit_object(src, tokens, code, text_len: text_len, fn_dir, mut out)
}

/// Top-level C-ABI bootstrap entry point emitting a Mach-O `.o` with an `ARM64_RELOC_BRANCH26` relocation.
pub fun al_emit_macho_object_reloc(
    _ src: Span<u8>, _ tokens: Span<u64>, _ code: Span<u8>, text_len: usize,
    _ fn_dir: Span<u64>, reloc_addr: u32, _ ext_sym: Span<u8>, mut out: Span<u8>
) -> usize {
    SelfHostMachO.emit_object_with_branch26_reloc(
        src, tokens, code, text_len: text_len, fn_dir, reloc_addr: reloc_addr, ext_sym, mut out
    )
}
