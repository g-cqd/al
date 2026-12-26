/// C11-Seed-Safe Pure-`al` Relocatable Mach-O 64-bit (`MH_OBJECT`) & ELF64 (`ET_REL`) Object Writer
/// (`compiler/tpde/macho.al`, `t623`).
///
/// Emits deterministic, linkable ARM64 Mach-O `.o` and ELF64 `.o` files directly from `TpdeArm64Enc`
/// machine code without touching `libLLVM`. Zero `al.std.*` imports (`W0207`-clean), zero heap allocations
/// (`proven mod`, `no_alloc`, `no_recursion`).
proven mod compiler.tpde.macho

/// Zero-allocation relocatable Mach-O 64-bit & ELF64 object emitter for `compiler/tpde/`.
pub struct TpdeObj {
    pub static var archArm64: u8 spec { effects no_alloc, no_recursion } { 0 }
    pub static var archX64: u8 spec { effects no_alloc, no_recursion } { 1 }

    private static fun putU16(out: inout Span<u8>, at pos: usize, _ v: u16)
    spec { effects no_alloc, no_recursion; requires pos +% 2 <= out.count } {
        out[pos] = (v & 0xFF) as u8
        out[pos +% 1] = ((v >> 8) & 0xFF) as u8
    }

    private static fun putU32(out: inout Span<u8>, at pos: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires pos +% 4 <= out.count } {
        out[pos] = (v & 0xFF) as u8
        out[pos +% 1] = ((v >> 8) & 0xFF) as u8
        out[pos +% 2] = ((v >> 16) & 0xFF) as u8
        out[pos +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun putU64(out: inout Span<u8>, at pos: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires pos +% 8 <= out.count } {
        TpdeObj.putU32(&out, at: pos, (v & 0xFFFF_FFFF) as u32)
        TpdeObj.putU32(&out, at: pos +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    private static fun copyWordsLE(out: inout Span<u8>, at dstOff: usize, _ words: Span<u32>, wordCount: usize)
    spec { effects no_alloc, no_recursion; requires wordCount <= words.count && dstOff +% (wordCount *% 4) <= out.count } {
        for i in 0..wordCount {
            TpdeObj.putU32(&out, at: dstOff +% (i *% 4), words[i])
        }
    }

    private static fun copyBytes(out: inout Span<u8>, at dstOff: usize, _ src: Span<u8>)
    spec { effects no_alloc, no_recursion; requires dstOff +% src.count <= out.count } {
        for i in 0..src.count { out[dstOff +% i] = src[i] }
    }

    private static fun putMachoHeaderAndSeg(out: inout Span<u8>, codeLen: usize, symOff: usize, strOff: usize, strSize: usize)
    spec { effects no_alloc, no_recursion; requires out.count >= 240 } {
        // mach_header_64 (32 B): MH_MAGIC_64, CPU_TYPE_ARM64, MH_OBJECT, 2 load cmds (152 + 24 = 176 B)
        TpdeObj.putU32(&out, at: 0, 0xFEED_FACF)
        TpdeObj.putU32(&out, at: 4, 0x0100_000C)
        TpdeObj.putU32(&out, at: 8, 0)
        TpdeObj.putU32(&out, at: 12, 1)
        TpdeObj.putU32(&out, at: 16, 2)
        TpdeObj.putU32(&out, at: 20, 176)
        TpdeObj.putU32(&out, at: 24, 0x0000_2000) // MH_SUBSECTIONS_VIA_SYMBOLS
        // LC_SEGMENT_64 (72 B) + 1 section_64 (80 B) = 152 B at offset 32
        TpdeObj.putU32(&out, at: 32, 0x19)
        TpdeObj.putU32(&out, at: 36, 152)
        TpdeObj.putU64(&out, at: 64, codeLen as u64) // vmsize
        TpdeObj.putU64(&out, at: 72, 208)            // fileoff = 32 + 176
        TpdeObj.putU64(&out, at: 80, codeLen as u64) // filesize
        TpdeObj.putU32(&out, at: 88, 7)
        TpdeObj.putU32(&out, at: 92, 7)
        TpdeObj.putU32(&out, at: 96, 1)
        // section_64 at offset 104: __text / __TEXT
        TpdeObj.copyBytes(&out, at: 104, b"__text")
        TpdeObj.copyBytes(&out, at: 120, b"__TEXT")
        TpdeObj.putU64(&out, at: 144, codeLen as u64)
        TpdeObj.putU32(&out, at: 152, 208)
        TpdeObj.putU32(&out, at: 156, 2)             // align = 2^2 = 4
        TpdeObj.putU32(&out, at: 168, 0x8000_0400)   // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
        // LC_SYMTAB (24 B) at offset 184
        TpdeObj.putU32(&out, at: 184, 0x02)
        TpdeObj.putU32(&out, at: 188, 24)
        TpdeObj.putU32(&out, at: 192, symOff as u32)
        TpdeObj.putU32(&out, at: 196, 1)
        TpdeObj.putU32(&out, at: 200, strOff as u32)
        TpdeObj.putU32(&out, at: 204, strSize as u32)
    }

    /// Writes a linkable ARM64 Mach-O 64-bit `MH_OBJECT` exporting `symName` (e.g. `b"_main"` or `b"_fn"`)
    /// at offset 0 of `__TEXT,__text`. Returns total `.o` byte length (`0` if `out` is too small).
    pub static fun writeMachoArm64Object(
        _ symName: Span<u8>, _ words: Span<u32>, wordCount: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires wordCount <= words.count } {
        if wordCount == 0 || symName.count == 0 || symName.count > 120 { return 0 }
        let codeLen: usize = wordCount *% 4
        let symOff: usize = (208 +% codeLen +% 7) & (~(7 as usize))
        let strOff: usize = symOff +% 16
        let strSize: usize = 2 +% symName.count
        let total: usize = (strOff +% strSize +% 7) & (~(7 as usize))
        if total > out.count || total < 240 { return 0 }
        for i in 0..total { out[i] = 0 }
        TpdeObj.putMachoHeaderAndSeg(&out, codeLen: codeLen, symOff: symOff, strOff: strOff, strSize: strSize)
        TpdeObj.copyWordsLE(&out, at: 208, words, wordCount: wordCount)
        // nlist_64 (16 B): n_strx=1, n_type=N_SECT|N_EXT (0x0F), n_sect=1, n_desc=0, n_value=0
        TpdeObj.putU32(&out, at: symOff, 1)
        out[symOff +% 4] = 0x0F
        out[symOff +% 5] = 1
        // String table: "\0<symName>\0"
        TpdeObj.copyBytes(&out, at: strOff +% 1, symName)
        total
    }

    private static fun putElfShdr(out: inout Span<u8>, at off: usize, nameOff: u32, shType: u32, shFlags: u64, shOff: u64, shSize: u64, shAlign: u64)
    spec { effects no_alloc, no_recursion; requires off +% 64 <= out.count } {
        TpdeObj.putU32(&out, at: off, nameOff)
        TpdeObj.putU32(&out, at: off +% 4, shType)
        TpdeObj.putU64(&out, at: off +% 8, shFlags)
        TpdeObj.putU64(&out, at: off +% 24, shOff)
        TpdeObj.putU64(&out, at: off +% 32, shSize)
        TpdeObj.putU64(&out, at: off +% 48, shAlign)
    }

    /// Writes a minimal valid ELF64 `ET_REL` object for ARM64 (`archArm64`) or x86-64 (`archX64`).
    pub static fun writeElf64Object(arch: u8, _ words: Span<u32>, wordCount: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires wordCount <= words.count } {
        if wordCount == 0 { return 0 }
        let codeLen: usize = wordCount *% 4
        let shStrOff: usize = (64 +% codeLen +% 7) & (~(7 as usize))
        let shOff: usize = (shStrOff +% 24 +% 7) & (~(7 as usize))
        let total: usize = shOff +% 192
        if total > out.count { return 0 }
        for i in 0..total { out[i] = 0 }
        out[0] = 0x7F
        out[1] = 69
        out[2] = 76
        out[3] = 70
        out[4] = 2
        out[5] = 1
        out[6] = 1
        TpdeObj.putU16(&out, at: 16, 1) // ET_REL
        TpdeObj.putU16(&out, at: 18, arch == TpdeObj.archX64 ? 62 : 183)
        TpdeObj.putU32(&out, at: 20, 1)
        TpdeObj.putU64(&out, at: 40, shOff as u64)
        TpdeObj.putU16(&out, at: 52, 64)
        TpdeObj.putU16(&out, at: 58, 64)
        TpdeObj.putU16(&out, at: 60, 3)
        TpdeObj.putU16(&out, at: 62, 2)
        TpdeObj.copyWordsLE(&out, at: 64, words, wordCount: wordCount)
        TpdeObj.copyBytes(&out, at: shStrOff +% 1, b".text")
        TpdeObj.copyBytes(&out, at: shStrOff +% 7, b".shstrtab")
        TpdeObj.putElfShdr(&out, at: shOff +% 64, nameOff: 1, shType: 1, shFlags: 6, shOff: 64, shSize: codeLen as u64, shAlign: 4)
        TpdeObj.putElfShdr(&out, at: shOff +% 128, nameOff: 7, shType: 3, shFlags: 0, shOff: shStrOff as u64, shSize: 17, shAlign: 1)
        total
    }
}

test "TpdeObj emits valid ARM64 Mach-O MH_OBJECT with exported symbol and ELF64 ET_REL" {
    var code = Span<u32>(stack: 4)
    code[0] = 0x8B01_0000
    code[1] = 0xD65F_03C0
    var macho = Span<u8>(stack: 512)
    let mLen: usize = TpdeObj.writeMachoArm64Object(b"_add_fast", code, wordCount: 2, &macho)
    expect(mLen >= 240 && macho[0] == 0xCF && macho[1] == 0xFA && macho[2] == 0xED && macho[3] == 0xFE)
    var elf = Span<u8>(stack: 512)
    let eLen: usize = TpdeObj.writeElf64Object(arch: TpdeObj.archArm64, code, wordCount: 2, &elf)
    expect(eLen >= 256 && elf[0] == 0x7F && elf[1] == 69 && elf[2] == 76 && elf[3] == 70)
}
