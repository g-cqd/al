mod al.bootstrap.emit.macho_obj

/// Self-hosted 64-bit Apple Silicon Mach-O relocatable object (`.o`) writer written in pure `al`.
///
/// Produces a valid `MH_MAGIC_64` (`0xFEEDFACF`), `CPU_TYPE_ARM64` (`0x0100000C`), `MH_OBJECT` (`1`)
/// binary containing `LC_SEGMENT_64` + `__text` section holding `al1`'s emitted ARM64 machine code.
pub struct SelfHostMachO {
    /// Mach-O 64-bit header (32B) + `LC_SEGMENT_64` (72B) + 1 `section_64` (80B) = 184 bytes.
    pub fun header_size() -> usize
    spec {
        ensures result == 184
    } {
        184
    }

    private fun write_le32(mut out: Span<u8>, at pos: usize, _ v: u32) -> usize {
        if pos + 4 <= out.len {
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

    /// Writes a 16-byte NUL-padded ASCII name (`__text`, `__TEXT`).
    private fun write_name16(mut out: Span<u8>, at pos: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8, _ b4: u8, _ b5: u8) -> usize {
        for i in 0..16 {
            if pos + i < out.len { out[pos + i] = 0 }
        }
        if pos + 6 <= out.len {
            out[pos] = b0; out[pos + 1] = b1; out[pos + 2] = b2
            out[pos + 3] = b3; out[pos + 4] = b4; out[pos + 5] = b5
        }
        pos + 16
    }

    /// Emits a complete 64-bit ARM64 Mach-O `.o` object into `out` from `code[0..<text_len]`,
    /// returning the total byte size of the object file (`184 + text_len`).
    pub fun emit_object(_ code: Span<u8>, text_len: usize, mut out: Span<u8>) -> usize {
        let total: usize = SelfHostMachO.header_size() + text_len
        if total > out.len { return 0 }

        // 1. mach_header_64 (32 bytes)
        var p: usize = 0
        p = SelfHostMachO.write_le32(mut out, at: p, 0xFEEDFACF) // MH_MAGIC_64
        p = SelfHostMachO.write_le32(mut out, at: p, 0x0100000C) // CPU_TYPE_ARM64
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // CPU_SUBTYPE_ARM64_ALL
        p = SelfHostMachO.write_le32(mut out, at: p, 1)          // MH_OBJECT
        p = SelfHostMachO.write_le32(mut out, at: p, 1)          // ncmds = 1 (LC_SEGMENT_64)
        p = SelfHostMachO.write_le32(mut out, at: p, 152)        // sizeofcmds = 72 + 80
        p = SelfHostMachO.write_le32(mut out, at: p, 0x2000)     // MH_SUBSECTIONS_VIA_SYMBOLS
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // reserved

        // 2. segment_command_64 (72 bytes)
        p = SelfHostMachO.write_le32(mut out, at: p, 0x19)       // LC_SEGMENT_64
        p = SelfHostMachO.write_le32(mut out, at: p, 152)        // cmdsize
        p = SelfHostMachO.write_name16(mut out, at: p, 0, 0, 0, 0, 0, 0) // unnamed MH_OBJECT segment
        p = SelfHostMachO.write_le64(mut out, at: p, 0)          // vmaddr
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64) // vmsize
        p = SelfHostMachO.write_le64(mut out, at: p, 184)        // fileoff
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64) // filesize
        p = SelfHostMachO.write_le32(mut out, at: p, 7)          // maxprot (rwx)
        p = SelfHostMachO.write_le32(mut out, at: p, 5)          // initprot (rx)
        p = SelfHostMachO.write_le32(mut out, at: p, 1)          // nsects = 1
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // flags

        // 3. section_64 `__text` in `__TEXT` (80 bytes)
        p = SelfHostMachO.write_name16(mut out, at: p, 95, 95, 116, 101, 120, 116) // "__text"
        p = SelfHostMachO.write_name16(mut out, at: p, 95, 95, 84, 69, 88, 84)     // "__TEXT"
        p = SelfHostMachO.write_le64(mut out, at: p, 0)          // addr
        p = SelfHostMachO.write_le64(mut out, at: p, text_len as u64) // size
        p = SelfHostMachO.write_le32(mut out, at: p, 184)        // offset
        p = SelfHostMachO.write_le32(mut out, at: p, 2)          // align = 2^2 = 4 bytes
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // reloff
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // nreloc
        p = SelfHostMachO.write_le32(mut out, at: p, 0x80000400) // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // reserved1
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // reserved2
        p = SelfHostMachO.write_le32(mut out, at: p, 0)          // reserved3

        // 4. Copy ARM64 __text payload
        for i in 0..text_len {
            if i < code.len { out[p + i] = code[i] }
        }
        total
    }
}

/// Top-level C-ABI bootstrap entry point wrapping `SelfHostMachO.emit_object`.
pub fun al_emit_macho_object(_ code: Span<u8>, text_len: usize, mut out: Span<u8>) -> usize {
    SelfHostMachO.emit_object(code, text_len: text_len, mut out)
}
