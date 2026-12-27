/// C11-Seed-Safe Pure-`al` Relocatable Mach-O 64-bit (`MH_OBJECT`) & ELF64 (`ET_REL`) Object Writer
/// (`compiler/tpde/macho.al`, `t623`).
///
/// Emits deterministic, linkable ARM64 Mach-O `.o` and ELF64 `.o` files directly from `TpdeArm64Enc`
/// machine code without touching `libLLVM`. Zero `al.std.*` imports (`W0207`-clean), zero heap allocations
/// (`proven mod`, `no_alloc`, `no_recursion`). Header magic, CPU type/subtype, 8-byte alignment, and
/// section-size invariants are RUP-certified (`t926`).
proven mod compiler.tpde.macho

/// Zero-allocation relocatable Mach-O 64-bit & ELF64 object emitter for `compiler/tpde/`.
pub struct TpdeObj {
    pub static var archArm64: u8 spec { effects no_alloc, no_recursion } { 0 }
    pub static var archX64: u8 spec { effects no_alloc, no_recursion } { 1 }
    pub static var archRiscv64: u8 spec { effects no_alloc, no_recursion } { 2 }

    /// Canonical Mach-O 64-bit little-endian magic (`MH_MAGIC_64 = 0xFEED_FACF`).
    pub static fun machoMagic64() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0xFEED_FACF } { 0xFEED_FACF }

    /// Canonical Mach-O ARM64 CPU type (`CPU_TYPE_ARM64 = 0x0100_000C`).
    pub static fun machoCpuTypeArm64() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0x0100_000C } { 0x0100_000C }

    /// Canonical Mach-O ARM64 CPU subtype (`CPU_SUBTYPE_ARM64_ALL = 0`).
    pub static fun machoCpuSubtypeArm64() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }

    /// Exact Mach-O 64-bit header size (`32` B, 8-byte aligned).
    pub static fun machoHeaderSize() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 32 && (result & 7) == 0 } { 32 }

    /// Exact Mach-O load-commands payload size (`LC_SEGMENT_64` 152 B + `LC_SYMTAB` 24 B = `176` B, 8-byte aligned).
    pub static fun machoLoadCmdsSize() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 176 && (result & 7) == 0 } { 176 }

    /// Exact Mach-O `__TEXT,__text` file offset (`32 + 176 = 208` B, 8-byte aligned).
    pub static fun machoCodeOffset() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 208 && (result & 7) == 0 } { 208 }

    /// Rounds `n` up to an 8-byte boundary (`(result & 7) == 0`, `n <= result <= n + 7`).
    pub static fun align8(_ n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 100_000_000
        ensures result <= 100_000_000
    } {
        ((n +% 7) / 8) *% 8
    }

    /// Computes the 8-byte aligned symbol table file offset for an ARM64 Mach-O object of `wordCount` words.
    pub static fun machoSymOffset(wordCount: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires wordCount <= 1_000_000
        ensures result >= 208 && result <= 4_000_216
    } {
        let endCode: usize = 208 +% (wordCount *% 4)
        ((endCode +% 7) / 8) *% 8
    }

    /// Computes total 8-byte aligned byte length of an ARM64 Mach-O `MH_OBJECT` (`>= 240` B).
    pub static fun machoTotalSize(wordCount: usize, symNameLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires wordCount >= 1 && wordCount <= 1_000_000 && symNameLen >= 1 && symNameLen <= 120
        ensures result >= 240 && result <= 4_000_360
    } {
        let symOff: usize = ((208 +% (wordCount *% 4) +% 7) / 8) *% 8
        let strEnd: usize = symOff +% 18 +% symNameLen
        ((strEnd +% 7) / 8) *% 8
    }

    /// Exact ELF64 header size (`64` B, 8-byte aligned).
    pub static fun elfHeaderSize() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 64 && (result & 7) == 0 } { 64 }

    /// Maps `TpdeObj.arch*` to ELF64 `e_machine` (`EM_AARCH64=183`, `EM_X86_64=62`, `EM_RISCV=243`).
    pub static fun elfMachineFor(arch: u8) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures result >= 62 && result <= 243
    } {
        switch arch {
            case 1 { 62 }
            case 2 { 243 }
            default { 183 }
        }
    }

    /// Computes total 8-byte aligned byte length of an ELF64 `ET_REL` object (`>= 288` B).
    pub static fun elfTotalSize(byteCount: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires byteCount >= 1 && byteCount <= 4_000_000
        ensures result >= 288 && result <= 4_000_304
    } {
        let shStrOff: usize = ((64 +% byteCount +% 7) / 8) *% 8
        let shOff: usize = ((shStrOff +% 24 +% 7) / 8) *% 8
        shOff +% 192
    }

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
        TpdeObj.putU32(&out, at: 0, TpdeObj.machoMagic64())
        TpdeObj.putU32(&out, at: 4, TpdeObj.machoCpuTypeArm64())
        TpdeObj.putU32(&out, at: 8, TpdeObj.machoCpuSubtypeArm64())
        TpdeObj.putU32(&out, at: 12, 1)
        TpdeObj.putU32(&out, at: 16, 2)
        TpdeObj.putU32(&out, at: 20, TpdeObj.machoLoadCmdsSize() as u32)
        TpdeObj.putU32(&out, at: 24, 0x0000_2000) // MH_SUBSECTIONS_VIA_SYMBOLS
        // LC_SEGMENT_64 (72 B) + 1 section_64 (80 B) = 152 B at offset 32
        TpdeObj.putU32(&out, at: 32, 0x19)
        TpdeObj.putU32(&out, at: 36, 152)
        TpdeObj.putU64(&out, at: 64, codeLen as u64) // vmsize
        TpdeObj.putU64(&out, at: 72, TpdeObj.machoCodeOffset() as u64)
        TpdeObj.putU64(&out, at: 80, codeLen as u64) // filesize
        TpdeObj.putU32(&out, at: 88, 7)
        TpdeObj.putU32(&out, at: 92, 7)
        TpdeObj.putU32(&out, at: 96, 1)
        // section_64 at offset 104: __text / __TEXT
        TpdeObj.copyBytes(&out, at: 104, b"__text")
        TpdeObj.copyBytes(&out, at: 120, b"__TEXT")
        TpdeObj.putU64(&out, at: 144, codeLen as u64)
        TpdeObj.putU32(&out, at: 152, TpdeObj.machoCodeOffset() as u32)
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
    spec {
        effects no_alloc, no_recursion
        requires wordCount <= words.count
        ensures result == 0 || (result <= out.count && result >= 240 && (result & 7) == 0)
    } {
        if wordCount == 0 || wordCount > 1_000_000 || symName.count == 0 || symName.count > 120 { return 0 }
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

    private static fun putElfHeaderAndShdrs(arch: u8, codeLen: usize, shStrOff: usize, shOff: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires shOff +% 192 <= out.count } {
        out[0] = 0x7F
        out[1] = 69
        out[2] = 76
        out[3] = 70
        out[4] = 2
        out[5] = 1
        out[6] = 1
        TpdeObj.putU16(&out, at: 16, 1) // ET_REL
        TpdeObj.putU16(&out, at: 18, TpdeObj.elfMachineFor(arch: arch))
        TpdeObj.putU32(&out, at: 20, 1)
        TpdeObj.putU64(&out, at: 40, shOff as u64)
        TpdeObj.putU32(&out, at: 48, arch == TpdeObj.archRiscv64 ? 4 : 0) // EF_RISCV_FLOAT_ABI_DOUBLE
        TpdeObj.putU16(&out, at: 52, TpdeObj.elfHeaderSize() as u16)
        TpdeObj.putU16(&out, at: 58, 64)
        TpdeObj.putU16(&out, at: 60, 3)
        TpdeObj.putU16(&out, at: 62, 2)
        TpdeObj.copyBytes(&out, at: shStrOff +% 1, b".text")
        TpdeObj.copyBytes(&out, at: shStrOff +% 7, b".shstrtab")
        let align: u64 = arch == TpdeObj.archX64 ? 16 : 4
        TpdeObj.putElfShdr(&out, at: shOff +% 64, nameOff: 1, shType: 1, shFlags: 6, shOff: 64, shSize: codeLen as u64, shAlign: align)
        TpdeObj.putElfShdr(&out, at: shOff +% 128, nameOff: 7, shType: 3, shFlags: 0, shOff: shStrOff as u64, shSize: 17, shAlign: 1)
    }

    /// Writes a minimal valid ELF64 `ET_REL` object from variable-length `codeBytes[0..byteCount)` (`EM_X86_64=62`, `EM_AARCH64=183`, `EM_RISCV=243`).
    pub static fun writeElf64Bytes(arch: u8, _ codeBytes: Span<u8>, byteCount: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires byteCount <= codeBytes.count
        ensures result == 0 || (result <= out.count && (result & 7) == 0)
    } {
        if byteCount == 0 || byteCount > 4_000_000 { return 0 }
        let shStrOff: usize = (64 +% byteCount +% 7) & (~(7 as usize))
        let shOff: usize = (shStrOff +% 24 +% 7) & (~(7 as usize))
        let total: usize = shOff +% 192
        if total > out.count { return 0 }
        for i in 0..total { out[i] = 0 }
        TpdeObj.putElfHeaderAndShdrs(arch: arch, codeLen: byteCount, shStrOff: shStrOff, shOff: shOff, &out)
        TpdeObj.copyBytes(&out, at: 64, codeBytes[0..byteCount])
        total
    }

    /// Writes a minimal valid ELF64 `ET_REL` object for ARM64 (`183`), x86-64 (`62`), or RISC-V 64 (`243`) from 32-bit words.
    pub static fun writeElf64Object(arch: u8, _ words: Span<u32>, wordCount: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires wordCount <= words.count
        ensures result == 0 || (result <= out.count && (result & 7) == 0)
    } {
        if wordCount == 0 || wordCount > 1_000_000 { return 0 }
        let codeLen: usize = wordCount *% 4
        let shStrOff: usize = (64 +% codeLen +% 7) & (~(7 as usize))
        let shOff: usize = (shStrOff +% 24 +% 7) & (~(7 as usize))
        let total: usize = shOff +% 192
        if total > out.count { return 0 }
        for i in 0..total { out[i] = 0 }
        TpdeObj.putElfHeaderAndShdrs(arch: arch, codeLen: codeLen, shStrOff: shStrOff, shOff: shOff, &out)
        TpdeObj.copyWordsLE(&out, at: 64, words, wordCount: wordCount)
        total
    }
}

test "TpdeObj emits valid ARM64 Mach-O MH_OBJECT and ELF64 ET_REL for ARM64, x86_64 & RISC-V 64" {
    var code = Span<u32>(stack: 4)
    code[0] = 0x8B01_0000
    code[1] = 0xD65F_03C0
    var macho = Span<u8>(stack: 512)
    let mLen: usize = TpdeObj.writeMachoArm64Object(b"_add_fast", code, wordCount: 2, &macho)
    expect(mLen >= 240 && macho[0] == 0xCF && macho[1] == 0xFA && macho[2] == 0xED && macho[3] == 0xFE)
    var elf = Span<u8>(stack: 512)
    let eLen: usize = TpdeObj.writeElf64Object(arch: TpdeObj.archArm64, code, wordCount: 2, &elf)
    expect(eLen >= 256 && elf[0] == 0x7F && elf[18] == 183)
    var xBytes = Span<u8>(stack: 4)
    xBytes[0] = 0xC3
    let xLen: usize = TpdeObj.writeElf64Bytes(arch: TpdeObj.archX64, xBytes, byteCount: 1, &elf)
    expect(xLen >= 256 && elf[18] == 62)
    var rvCode = Span<u32>(stack: 2)
    rvCode[0] = 0x0000_8067
    let rLen: usize = TpdeObj.writeElf64Object(arch: TpdeObj.archRiscv64, rvCode, wordCount: 1, &elf)
    expect(rLen >= 256 && elf[18] == 243)
}
