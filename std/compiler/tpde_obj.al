/// `al.std.compiler.tpde_obj` — Zero-allocation relocatable object file writer emitting valid
/// **ELF64** (`ET_REL` for Linux x86-64 / ARM64) and **Mach-O 64-bit** (`MH_OBJECT` for macOS
/// ARM64) single-symbol `.o` buffers directly from `TpdeArm64` / `TpdeX86_64` machine code
/// (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let armRet: Span<u8> = [0xC0, 0x03, 0x5F, 0xD6]
/// var elf = Span<u8>(stack: 512)
/// let n: usize = TpdeObjWriter.writeElf64Object(arch: TpdeObjArch.arm64, armRet, codeLen: 4, &elf)
/// n > 256 && elf[0] == 0x7F && elf[1] == 'E'
/// ```
proven mod al.std.compiler.tpde_obj

/// Target architecture codes for `TpdeObjWriter`.
pub struct TpdeObjArch: Sendable {
    /// ARM64 / AArch64 (`EM_AARCH64 = 183`, `CPU_TYPE_ARM64 = 0x0100000C`) (`0`).
    pub static let arm64: u8 = 0
    /// x86-64 / AMD64 (`EM_X86_64 = 62`, `CPU_TYPE_X86_64 = 0x01000007`) (`1`).
    pub static let x64: u8 = 1
}

/// Zero-allocation relocatable ELF64 & Mach-O 64-bit object emitter (`proven`, `no_alloc`, `no_recursion`).
pub struct TpdeObjWriter: Sendable {
    /// Writes a little-endian `u16` at `out[pos..pos+2)`.
    private static fun putU16(out: inout Span<u8>, at pos: usize, _ v: u16)
    spec {
        effects no_alloc, no_recursion
        requires pos +% 2 <= out.count
    } {
        out[pos] = (v & 0xFF) as u8
        out[pos +% 1] = ((v >> 8) & 0xFF) as u8
    }

    /// Writes a little-endian `u32` at `out[pos..pos+4)`.
    private static fun putU32(out: inout Span<u8>, at pos: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires pos +% 4 <= out.count
    } {
        out[pos] = (v & 0xFF) as u8
        out[pos +% 1] = ((v >> 8) & 0xFF) as u8
        out[pos +% 2] = ((v >> 16) & 0xFF) as u8
        out[pos +% 3] = ((v >> 24) & 0xFF) as u8
    }

    /// Writes a little-endian `u64` at `out[pos..pos+8)`.
    private static fun putU64(out: inout Span<u8>, at pos: usize, _ v: u64)
    spec {
        effects no_alloc, no_recursion
        requires pos +% 8 <= out.count
    } {
        TpdeObjWriter.putU32(&out, at: pos, (v & 0xFFFF_FFFF) as u32)
        TpdeObjWriter.putU32(&out, at: pos +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    /// Zero-fills `out[0..len)`.
    private static fun zeroRange(out: inout Span<u8>, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires len <= out.count && len <= 1_000_000
    } {
        for i in 0..len {
            out[i] = 0
        }
    }

    /// Writes one 64-byte ELF64 section header entry at `out[off..off+64)`.
    private static fun putElfShdr(
        out: inout Span<u8>,
        at off: usize,
        nameOff: u32,
        shType: u32,
        shFlags: u64,
        shOff: u64,
        shSize: u64,
        shAlign: u64
    )
    spec {
        effects no_alloc, no_recursion
        requires off +% 64 <= out.count
    } {
        TpdeObjWriter.putU32(&out, at: off, nameOff)
        TpdeObjWriter.putU32(&out, at: off +% 4, shType)
        TpdeObjWriter.putU64(&out, at: off +% 8, shFlags)
        TpdeObjWriter.putU64(&out, at: off +% 24, shOff)
        TpdeObjWriter.putU64(&out, at: off +% 32, shSize)
        TpdeObjWriter.putU64(&out, at: off +% 48, shAlign)
    }

    /// Emits a minimal valid **ELF64 relocatable object (`ET_REL`)** containing `.text` (`code[0..codeLen)`)
    /// and `.shstrtab` (3 sections: NULL, `.text`, `.shstrtab`), compatible with `ld`/`lld` and
    /// `PostRaCtCertifier`'s ELF64 `.text` extractor. Returns total byte count (`0` on capacity overflow).
    pub static fun writeElf64Object(
        arch: u8,
        _ code: Span<u8>,
        codeLen: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires codeLen <= code.count && codeLen <= 262_144
        ensures result <= out.count
    } {
        // Layout: [0..64) ELF64 header | [64..64+codeLen) .text | aligned .shstrtab (17B) | 3*64=192B shdrs
        let shstrtab: Span<u8> = [0, '.', 't', 'e', 'x', 't', 0, '.', 's', 'h', 's', 't', 'r', 't', 'a', 'b', 0]
        let textOff: usize = 64
        let shstrOff: usize = textOff +% codeLen
        let shOffUnaligned: usize = shstrOff +% shstrtab.count
        let shOff: usize = (shOffUnaligned +% 7) & (~(7 as usize))
        let total: usize = shOff +% 192
        if total > out.count {
            return 0
        }
        TpdeObjWriter.zeroRange(&out, len: total)
        // ELF64 ident: 7F 'E' 'L' 'F', class=2 (64-bit), data=1 (LE), version=1
        out[0] = 0x7F
        out[1] = 'E'
        out[2] = 'L'
        out[3] = 'F'
        out[4] = 2
        out[5] = 1
        out[6] = 1
        TpdeObjWriter.putU16(&out, at: 16, 1) // e_type = ET_REL
        TpdeObjWriter.putU16(&out, at: 18, arch == TpdeObjArch.arm64 ? 183 : 62) // EM_AARCH64 / EM_X86_64
        TpdeObjWriter.putU32(&out, at: 20, 1) // e_version
        TpdeObjWriter.putU64(&out, at: 40, shOff as u64) // e_shoff
        TpdeObjWriter.putU16(&out, at: 52, 64) // e_ehsize
        TpdeObjWriter.putU16(&out, at: 58, 64) // e_shentsize
        TpdeObjWriter.putU16(&out, at: 60, 3) // e_shnum
        TpdeObjWriter.putU16(&out, at: 62, 2) // e_shstrndx = 2 (.shstrtab)
        for i in 0..codeLen {
            out[textOff +% i] = code[i]
        }
        for i in 0..shstrtab.count {
            out[shstrOff +% i] = shstrtab[i]
        }
        // Section 1: .text (SHT_PROGBITS=1, SHF_ALLOC|SHF_EXECINSTR=6)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 64, nameOff: 1, shType: 1, shFlags: 6, shOff: textOff as u64, shSize: codeLen as u64, shAlign: 16)
        // Section 2: .shstrtab (SHT_STRTAB=3)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 128, nameOff: 7, shType: 3, shFlags: 0, shOff: shstrOff as u64, shSize: shstrtab.count as u64, shAlign: 1)
        total
    }

    /// Emits a minimal valid **Mach-O 64-bit relocatable object (`MH_OBJECT`)** containing one
    /// `LC_SEGMENT_64` with one `__TEXT,__text` section (`code[0..codeLen)`), compatible with
    /// macOS `ld_prime` and `PostRaCtCertifier`'s Mach-O `__TEXT,__text` extractor.
    pub static fun writeMachO64Object(
        arch: u8,
        _ code: Span<u8>,
        codeLen: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires codeLen <= code.count && codeLen <= 262_144
        ensures result <= out.count
    } {
        // Layout: [0..32) mach_header_64 | [32..104) segment_command_64 (72B) | [104..184) section_64 (80B) | [184..184+codeLen) __text
        let textOff: usize = 184
        let total: usize = textOff +% codeLen
        if total > out.count {
            return 0
        }
        TpdeObjWriter.zeroRange(&out, len: total)
        // mach_header_64
        TpdeObjWriter.putU32(&out, at: 0, 0xFEED_FACF) // MH_MAGIC_64
        TpdeObjWriter.putU32(&out, at: 4, arch == TpdeObjArch.arm64 ? 0x0100_000C : 0x0100_0007) // cputype
        TpdeObjWriter.putU32(&out, at: 8, arch == TpdeObjArch.arm64 ? 0 : 3) // cpusubtype
        TpdeObjWriter.putU32(&out, at: 12, 1) // filetype = MH_OBJECT
        TpdeObjWriter.putU32(&out, at: 16, 1) // ncmds = 1 (LC_SEGMENT_64)
        TpdeObjWriter.putU32(&out, at: 20, 152) // sizeofcmds = 72 + 80
        // LC_SEGMENT_64 at offset 32
        TpdeObjWriter.putU32(&out, at: 32, 0x19) // cmd = LC_SEGMENT_64
        TpdeObjWriter.putU32(&out, at: 36, 152) // cmdsize
        TpdeObjWriter.putU64(&out, at: 64, codeLen as u64) // vmsize
        TpdeObjWriter.putU64(&out, at: 72, textOff as u64) // fileoff
        TpdeObjWriter.putU64(&out, at: 80, codeLen as u64) // filesize
        TpdeObjWriter.putU32(&out, at: 88, 7) // maxprot = RWX
        TpdeObjWriter.putU32(&out, at: 92, 5) // initprot = RX
        TpdeObjWriter.putU32(&out, at: 96, 1) // nsects = 1
        // section_64 "__text" / "__TEXT" at offset 104
        let secName: Span<u8> = "__text"
        let segName: Span<u8> = "__TEXT"
        for i in 0..secName.count {
            out[104 +% i] = secName[i]
            out[120 +% i] = segName[i]
        }
        TpdeObjWriter.putU64(&out, at: 144, codeLen as u64) // size
        TpdeObjWriter.putU32(&out, at: 152, textOff as u32) // offset
        TpdeObjWriter.putU32(&out, at: 156, 2) // align = 2^2 = 4
        TpdeObjWriter.putU32(&out, at: 168, 0x8000_0400) // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
        for i in 0..codeLen {
            out[textOff +% i] = code[i]
        }
        total
    }
}

suite "al.std.compiler.tpde_obj — Relocatable ELF64 & Mach-O 64-bit Object Writer" {
    test "emits valid ELF64 (ET_REL) and Mach-O 64-bit (MH_OBJECT) headers with embedded machine code" {
        // ARM64 `RET` (`C0 03 5F D6`)
        let armRet: Span<u8> = [0xC0, 0x03, 0x5F, 0xD6]
        var elf = Span<u8>(stack: 512)
        let elfLen: usize = TpdeObjWriter.writeElf64Object(arch: TpdeObjArch.arm64, armRet, codeLen: 4, &elf)
        expect(elfLen > 256 && elf[0] == 0x7F && elf[1] == 'E' && elf[2] == 'L' && elf[3] == 'F')
        expect(elf[16] == 1 && elf[18] == 183 && elf[64] == 0xC0 && elf[67] == 0xD6)

        var macho = Span<u8>(stack: 512)
        let machoLen: usize = TpdeObjWriter.writeMachO64Object(arch: TpdeObjArch.arm64, armRet, codeLen: 4, &macho)
        expect(machoLen == 188 && macho[0] == 0xCF && macho[1] == 0xFA && macho[2] == 0xED && macho[3] == 0xFE)
        expect(macho[184] == 0xC0 && macho[187] == 0xD6)
    }
}
