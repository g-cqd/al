/// `al.std.compiler.tpde_obj` — Zero-allocation relocatable object file writer emitting valid
/// **ELF64** (`ET_REL` for Linux x86-64 / ARM64) and **Mach-O 64-bit** (`MH_OBJECT` for macOS
/// ARM64) relocatable `.o` buffers directly from `TpdeArm64` / `TpdeX86_64` machine code,
/// including cross-package weak generic symbol linkage (`N_WEAK_DEF` `0x0080` in Mach-O `n_desc`
/// and `STB_WEAK` `2` in ELF64 `st_info`) (`proven`, `no_alloc`, `no_recursion`).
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

/// Cross-package symbol linkage constants for Mach-O `nlist_64` and ELF64 `Elf64_Sym`.
pub struct TpdeSymBinding: Sendable {
    /// Local / internal linkage (`STB_LOCAL = 0`; Mach-O `N_SECT = 0x0E`, `n_desc = 0`).
    pub static let local: u8 = 0
    /// External strong linkage (`STB_GLOBAL = 1`; Mach-O `N_SECT | N_EXT = 0x0F`, `n_desc = 0`).
    pub static let global: u8 = 1
    /// Cross-package weak generic linkage (`STB_WEAK = 2`; Mach-O `N_SECT | N_EXT = 0x0F`, `n_desc = N_WEAK_DEF = 0x0080`).
    pub static let weak: u8 = 2
    /// Mach-O `n_desc` flag marking a weak coalesced definition (`N_WEAK_DEF = 0x0080`).
    pub static let machoWeakDef: u16 = 0x0080
    /// Mach-O `n_type` for a defined external section symbol (`N_SECT | N_EXT = 0x0F`).
    pub static let machoExtSect: u8 = 0x0F
    /// Mach-O `n_type` for a defined local section symbol (`N_SECT = 0x0E`).
    pub static let machoLocalSect: u8 = 0x0E
    /// ELF64 `STT_FUNC = 2` symbol type.
    pub static let elfTypeFunc: u8 = 2
}

/// One defined function symbol emitted into a relocatable `.o` file's symbol table.
pub struct TpdeObjSymbol: Sendable {
    /// Start byte offset of symbol name inside the caller's name buffer.
    pub let nameStart: usize
    /// Byte length of symbol name (`>= 1`).
    pub let nameLen: usize
    /// Byte offset inside `.text` / `__TEXT,__text`.
    pub let codeOffset: u64
    /// Function byte size (`st_size` in ELF64).
    pub let codeSize: u64
    /// Symbol binding (`TpdeSymBinding.local`, `.global`, or `.weak`).
    pub let binding: u8

    /// Computes ELF64 `st_info = (binding << 4) | STT_FUNC` (`STB_WEAK` = `0x22`, `STB_GLOBAL` = `0x12`, `STB_LOCAL` = `0x02`).
    pub fun elfStInfo() -> u8 spec { effects no_alloc, no_recursion } {
        ((self.binding & 0x0F) << 4) | TpdeSymBinding.elfTypeFunc
    }

    /// Computes Mach-O `nlist_64.n_type` (`N_SECT | N_EXT` for global/weak, `N_SECT` for local).
    pub fun machoNType() -> u8 spec { effects no_alloc, no_recursion } {
        self.binding == TpdeSymBinding.local ? TpdeSymBinding.machoLocalSect : TpdeSymBinding.machoExtSect
    }

    /// Computes Mach-O `nlist_64.n_desc` (`N_WEAK_DEF = 0x0080` for weak generic instantiations, `0` otherwise).
    pub fun machoNDesc() -> u16 spec { effects no_alloc, no_recursion } {
        self.binding == TpdeSymBinding.weak ? TpdeSymBinding.machoWeakDef : 0
    }
}

/// Zero-allocation relocatable ELF64 & Mach-O 64-bit object emitter (`proven`, `no_alloc`, `no_recursion`).
pub struct TpdeObjWriter: Sendable {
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
        TpdeObjWriter.putU32(&out, at: pos, (v & 0xFFFF_FFFF) as u32)
        TpdeObjWriter.putU32(&out, at: pos +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    private static fun zeroRange(out: inout Span<u8>, len: usize)
    spec { effects no_alloc, no_recursion; requires len <= out.count && len <= 1_000_000 } {
        for i in 0..len { out[i] = 0 }
    }

    private static fun copyBytes(out: inout Span<u8>, at dstOff: usize, _ src: Span<u8>, from srcOff: usize, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires dstOff +% len <= out.count && srcOff +% len <= src.count && len <= 1_000_000
    } {
        for i in 0..len { out[dstOff +% i] = src[srcOff +% i] }
    }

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
    spec { effects no_alloc, no_recursion; requires off +% 64 <= out.count } {
        TpdeObjWriter.putU32(&out, at: off, nameOff)
        TpdeObjWriter.putU32(&out, at: off +% 4, shType)
        TpdeObjWriter.putU64(&out, at: off +% 8, shFlags)
        TpdeObjWriter.putU64(&out, at: off +% 24, shOff)
        TpdeObjWriter.putU64(&out, at: off +% 32, shSize)
        TpdeObjWriter.putU64(&out, at: off +% 48, shAlign)
    }

    private static fun putElfShdrLinkInfo(out: inout Span<u8>, at off: usize, shLink: u32, shInfo: u32, shEntSize: u64)
    spec { effects no_alloc, no_recursion; requires off +% 64 <= out.count } {
        TpdeObjWriter.putU32(&out, at: off +% 40, shLink)
        TpdeObjWriter.putU32(&out, at: off +% 44, shInfo)
        TpdeObjWriter.putU64(&out, at: off +% 56, shEntSize)
    }

    private static fun putElfSym(out: inout Span<u8>, at off: usize, stName: u32, stInfo: u8, stShndx: u16, stValue: u64, stSize: u64)
    spec { effects no_alloc, no_recursion; requires off +% 24 <= out.count } {
        TpdeObjWriter.putU32(&out, at: off, stName)
        out[off +% 4] = stInfo
        out[off +% 5] = 0
        TpdeObjWriter.putU16(&out, at: off +% 6, stShndx)
        TpdeObjWriter.putU64(&out, at: off +% 8, stValue)
        TpdeObjWriter.putU64(&out, at: off +% 16, stSize)
    }

    private static fun putMachONlist(out: inout Span<u8>, at off: usize, nStrx: u32, nType: u8, nSect: u8, nDesc: u16, nValue: u64)
    spec { effects no_alloc, no_recursion; requires off +% 16 <= out.count } {
        TpdeObjWriter.putU32(&out, at: off, nStrx)
        out[off +% 4] = nType
        out[off +% 5] = nSect
        TpdeObjWriter.putU16(&out, at: off +% 6, nDesc)
        TpdeObjWriter.putU64(&out, at: off +% 8, nValue)
    }

    private static fun writeElfHeader(out: inout Span<u8>, arch: u8, shOff: usize, shNum: u16, shStrIdx: u16)
    spec { effects no_alloc, no_recursion; requires out.count >= 64 } {
        out[0] = 0x7F
        out[1] = 'E'
        out[2] = 'L'
        out[3] = 'F'
        out[4] = 2
        out[5] = 1
        out[6] = 1
        TpdeObjWriter.putU16(&out, at: 16, 1)
        TpdeObjWriter.putU16(&out, at: 18, arch == TpdeObjArch.arm64 ? 183 : 62)
        TpdeObjWriter.putU32(&out, at: 20, 1)
        TpdeObjWriter.putU64(&out, at: 40, shOff as u64)
        TpdeObjWriter.putU16(&out, at: 52, 64)
        TpdeObjWriter.putU16(&out, at: 58, 64)
        TpdeObjWriter.putU16(&out, at: 60, shNum)
        TpdeObjWriter.putU16(&out, at: 62, shStrIdx)
    }

    /// Emits a minimal valid **ELF64 relocatable object (`ET_REL`)** containing `.text` (`code[0..codeLen)`)
    /// and `.shstrtab` (3 sections: NULL, `.text`, `.shstrtab`). Returns total byte count (`0` on capacity overflow).
    pub static fun writeElf64Object(arch: u8, _ code: Span<u8>, codeLen: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires codeLen <= code.count && codeLen <= 262_144; ensures result <= out.count } {
        let shstrtab: Span<u8> = [0, '.', 't', 'e', 'x', 't', 0, '.', 's', 'h', 's', 't', 'r', 't', 'a', 'b', 0]
        let textOff: usize = 64
        let shstrOff: usize = textOff +% codeLen
        let shOff: usize = (shstrOff +% shstrtab.count +% 7) & (~(7 as usize))
        let total: usize = shOff +% 192
        if total > out.count { return 0 }
        TpdeObjWriter.zeroRange(&out, len: total)
        TpdeObjWriter.writeElfHeader(&out, arch: arch, shOff: shOff, shNum: 3, shStrIdx: 2)
        TpdeObjWriter.copyBytes(&out, at: textOff, code, from: 0, len: codeLen)
        TpdeObjWriter.copyBytes(&out, at: shstrOff, shstrtab, from: 0, len: shstrtab.count)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 64, nameOff: 1, shType: 1, shFlags: 6, shOff: textOff as u64, shSize: codeLen as u64, shAlign: 16)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 128, nameOff: 7, shType: 3, shFlags: 0, shOff: shstrOff as u64, shSize: shstrtab.count as u64, shAlign: 1)
        total
    }

    private static fun calcStrTabSize(_ syms: Span<TpdeObjSymbol>, symCount: usize, _ names: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires symCount <= syms.count && symCount <= 4096 } {
        var sz: usize = 1
        for i in 0..symCount {
            let s: TpdeObjSymbol = syms[i]
            if s.nameStart +% s.nameLen > names.count || s.nameLen > 1024 { return 0 }
            sz +%= s.nameLen +% 1
        }
        sz
    }

    private static fun emitElfSymEntries(
        _ syms: Span<TpdeObjSymbol>,
        symCount: usize,
        _ names: Span<u8>,
        symOff: usize,
        strOff: usize,
        out: inout Span<u8>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires symCount <= syms.count && symCount <= 4096
        requires symOff +% (symCount +% 1) *% 24 <= out.count && strOff < out.count
    } {
        var strPos: usize = 1
        var outIdx: usize = 1
        var firstNonLocal: u32 = 1
        // ELF64 mandates all STB_LOCAL symbols precede STB_GLOBAL / STB_WEAK; emit locals first, then externals/weaks.
        for pass in 0..2 {
            for i in 0..symCount {
                let s: TpdeObjSymbol = syms[i]
                let isLocal: bool = s.binding == TpdeSymBinding.local
                if (pass == 0 && !isLocal) || (pass == 1 && isLocal) { continue }
                if strOff +% strPos +% s.nameLen +% 1 > out.count || s.nameStart +% s.nameLen > names.count { return 0 }
                TpdeObjWriter.copyBytes(&out, at: strOff +% strPos, names, from: s.nameStart, len: s.nameLen)
                out[strOff +% strPos +% s.nameLen] = 0
                TpdeObjWriter.putElfSym(&out, at: symOff +% outIdx *% 24, stName: strPos as u32, stInfo: s.elfStInfo(), stShndx: 1, stValue: s.codeOffset, stSize: s.codeSize)
                strPos +%= s.nameLen +% 1
                outIdx +%= 1
                if pass == 0 { firstNonLocal +%= 1 }
            }
        }
        firstNonLocal
    }

    /// Emits a valid **ELF64 relocatable object (`ET_REL`)** with `.text`, `.symtab` (supporting `STB_WEAK = 2`
    /// for cross-package generic deduplication in `lld`/`mold`/`ld`), `.strtab`, and `.shstrtab` (5 sections).
    pub static fun writeElf64ObjectWithSymbols(
        arch: u8,
        _ code: Span<u8>,
        codeLen: usize,
        _ syms: Span<TpdeObjSymbol>,
        symCount: usize,
        _ names: Span<u8>,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires codeLen <= code.count && codeLen <= 262_144 && symCount <= syms.count && symCount <= 4096
        ensures result <= out.count
    } {
        let strSize: usize = TpdeObjWriter.calcStrTabSize(syms, symCount: symCount, names)
        if strSize == 0 { return 0 }
        let shstrtab: Span<u8> = [
            0, '.', 't', 'e', 'x', 't', 0, '.', 's', 'y', 'm', 't', 'a', 'b', 0,
            '.', 's', 't', 'r', 't', 'a', 'b', 0, '.', 's', 'h', 's', 't', 'r', 't', 'a', 'b', 0
        ]
        let textOff: usize = 64
        let symOff: usize = (textOff +% codeLen +% 7) & (~(7 as usize))
        let symSize: usize = (symCount +% 1) *% 24
        let strOff: usize = symOff +% symSize
        let shstrOff: usize = strOff +% strSize
        let shOff: usize = (shstrOff +% shstrtab.count +% 7) & (~(7 as usize))
        let total: usize = shOff +% 320
        if total > out.count { return 0 }
        TpdeObjWriter.zeroRange(&out, len: total)
        TpdeObjWriter.writeElfHeader(&out, arch: arch, shOff: shOff, shNum: 5, shStrIdx: 4)
        TpdeObjWriter.copyBytes(&out, at: textOff, code, from: 0, len: codeLen)
        let firstNonLocal: u32 = TpdeObjWriter.emitElfSymEntries(syms, symCount: symCount, names, symOff: symOff, strOff: strOff, &out)
        if firstNonLocal == 0 { return 0 }
        TpdeObjWriter.copyBytes(&out, at: shstrOff, shstrtab, from: 0, len: shstrtab.count)
        // [1] .text, [2] .symtab (SHT_SYMTAB=2, sh_link=3, sh_info=firstNonLocal, sh_entsize=24), [3] .strtab, [4] .shstrtab
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 64, nameOff: 1, shType: 1, shFlags: 6, shOff: textOff as u64, shSize: codeLen as u64, shAlign: 16)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 128, nameOff: 7, shType: 2, shFlags: 0, shOff: symOff as u64, shSize: symSize as u64, shAlign: 8)
        TpdeObjWriter.putElfShdrLinkInfo(&out, at: shOff +% 128, shLink: 3, shInfo: firstNonLocal, shEntSize: 24)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 192, nameOff: 15, shType: 3, shFlags: 0, shOff: strOff as u64, shSize: strSize as u64, shAlign: 1)
        TpdeObjWriter.putElfShdr(&out, at: shOff +% 256, nameOff: 23, shType: 3, shFlags: 0, shOff: shstrOff as u64, shSize: shstrtab.count as u64, shAlign: 1)
        total
    }

    private static fun writeMachOHeaderAndTextSeg(out: inout Span<u8>, arch: u8, ncmds: u32, sizeofcmds: u32, textOff: usize, codeLen: usize)
    spec { effects no_alloc, no_recursion; requires out.count >= 184 } {
        TpdeObjWriter.putU32(&out, at: 0, 0xFEED_FACF)
        TpdeObjWriter.putU32(&out, at: 4, arch == TpdeObjArch.arm64 ? 0x0100_000C : 0x0100_0007)
        TpdeObjWriter.putU32(&out, at: 8, arch == TpdeObjArch.arm64 ? 0 : 3)
        TpdeObjWriter.putU32(&out, at: 12, 1) // MH_OBJECT
        TpdeObjWriter.putU32(&out, at: 16, ncmds)
        TpdeObjWriter.putU32(&out, at: 20, sizeofcmds)
        TpdeObjWriter.putU32(&out, at: 24, 0x0000_2000) // MH_SUBSECTIONS_VIA_SYMBOLS (enables dead-strip & weak coalescing)
        // LC_SEGMENT_64 (72B) + 1 section_64 (80B) = 152B at offset 32
        TpdeObjWriter.putU32(&out, at: 32, 0x19)
        TpdeObjWriter.putU32(&out, at: 36, 152)
        TpdeObjWriter.putU64(&out, at: 64, codeLen as u64)
        TpdeObjWriter.putU64(&out, at: 72, textOff as u64)
        TpdeObjWriter.putU64(&out, at: 80, codeLen as u64)
        TpdeObjWriter.putU32(&out, at: 88, 7)
        TpdeObjWriter.putU32(&out, at: 92, 5)
        TpdeObjWriter.putU32(&out, at: 96, 1)
        let secName: Span<u8> = "__text"
        let segName: Span<u8> = "__TEXT"
        for i in 0..secName.count {
            out[104 +% i] = secName[i]
            out[120 +% i] = segName[i]
        }
        TpdeObjWriter.putU64(&out, at: 144, codeLen as u64)
        TpdeObjWriter.putU32(&out, at: 152, textOff as u32)
        TpdeObjWriter.putU32(&out, at: 156, 2)
        TpdeObjWriter.putU32(&out, at: 168, 0x8000_0400)
    }

    /// Emits a minimal valid **Mach-O 64-bit relocatable object (`MH_OBJECT`)** containing one
    /// `LC_SEGMENT_64` with one `__TEXT,__text` section (`code[0..codeLen)`).
    pub static fun writeMachO64Object(arch: u8, _ code: Span<u8>, codeLen: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires codeLen <= code.count && codeLen <= 262_144; ensures result <= out.count } {
        let textOff: usize = 184
        let total: usize = textOff +% codeLen
        if total > out.count { return 0 }
        TpdeObjWriter.zeroRange(&out, len: total)
        TpdeObjWriter.writeMachOHeaderAndTextSeg(&out, arch: arch, ncmds: 1, sizeofcmds: 152, textOff: textOff, codeLen: codeLen)
        TpdeObjWriter.copyBytes(&out, at: textOff, code, from: 0, len: codeLen)
        total
    }

    /// Emits a valid **Mach-O 64-bit relocatable object (`MH_OBJECT`)** with `LC_SEGMENT_64` (`__TEXT,__text`)
    /// and `LC_SYMTAB` supporting `N_WEAK_DEF` (`0x0080`) in `n_desc` for cross-package weak generic coalescing
    /// by macOS `ld_prime`. Returns total byte count (`0` on capacity overflow).
    pub static fun writeMachO64ObjectWithSymbols(
        arch: u8,
        _ code: Span<u8>,
        codeLen: usize,
        _ syms: Span<TpdeObjSymbol>,
        symCount: usize,
        _ names: Span<u8>,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires codeLen <= code.count && codeLen <= 262_144 && symCount <= syms.count && symCount <= 4096
        ensures result <= out.count
    } {
        let strSizeRaw: usize = TpdeObjWriter.calcStrTabSize(syms, symCount: symCount, names)
        if strSizeRaw == 0 { return 0 }
        let strSize: usize = (strSizeRaw +% 7) & (~(7 as usize))
        // Layout: [0..32) mach_header_64 | [32..184) LC_SEGMENT_64 | [184..208) LC_SYMTAB (24B) | [208..) __text | nlist_64[] | strtab
        let textOff: usize = 208
        let symOff: usize = (textOff +% codeLen +% 7) & (~(7 as usize))
        let strOff: usize = symOff +% symCount *% 16
        let total: usize = strOff +% strSize
        if total > out.count { return 0 }
        TpdeObjWriter.zeroRange(&out, len: total)
        TpdeObjWriter.writeMachOHeaderAndTextSeg(&out, arch: arch, ncmds: 2, sizeofcmds: 176, textOff: textOff, codeLen: codeLen)
        // LC_SYMTAB (cmd = 0x02, cmdsize = 24) at offset 184
        TpdeObjWriter.putU32(&out, at: 184, 0x02)
        TpdeObjWriter.putU32(&out, at: 188, 24)
        TpdeObjWriter.putU32(&out, at: 192, symOff as u32)
        TpdeObjWriter.putU32(&out, at: 196, symCount as u32)
        TpdeObjWriter.putU32(&out, at: 200, strOff as u32)
        TpdeObjWriter.putU32(&out, at: 204, strSize as u32)
        TpdeObjWriter.copyBytes(&out, at: textOff, code, from: 0, len: codeLen)
        var strPos: usize = 1
        for i in 0..symCount {
            let s: TpdeObjSymbol = syms[i]
            if s.nameStart +% s.nameLen > names.count { return 0 }
            TpdeObjWriter.copyBytes(&out, at: strOff +% strPos, names, from: s.nameStart, len: s.nameLen)
            out[strOff +% strPos +% s.nameLen] = 0
            TpdeObjWriter.putMachONlist(&out, at: symOff +% i *% 16, nStrx: strPos as u32, nType: s.machoNType(), nSect: 1, nDesc: s.machoNDesc(), nValue: s.codeOffset)
            strPos +%= s.nameLen +% 1
        }
        total
    }
}

suite "al.std.compiler.tpde_obj — Relocatable ELF64 & Mach-O 64-bit Object Writer (Weak Generics)" {
    test "emits valid ELF64 (ET_REL) and Mach-O 64-bit (MH_OBJECT) headers with embedded machine code" {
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

    test "emits weak generic definitions (Mach-O N_WEAK_DEF=0x0080 & ELF64 STB_WEAK=2)" {
        let code: Span<u8> = [0xC0, 0x03, 0x5F, 0xD6, 0xC0, 0x03, 0x5F, 0xD6]
        let names: Span<u8> = b"_main_Array__push__i64_helper"
        let syms: Span<TpdeObjSymbol> = [
            TpdeObjSymbol(nameStart: 0, nameLen: 5, codeOffset: 0, codeSize: 4, binding: TpdeSymBinding.global),
            TpdeObjSymbol(nameStart: 5, nameLen: 17, codeOffset: 4, codeSize: 4, binding: TpdeSymBinding.weak),
            TpdeObjSymbol(nameStart: 22, nameLen: 7, codeOffset: 0, codeSize: 4, binding: TpdeSymBinding.local)
        ]
        var macho = Span<u8>(stack: 1024)
        let mLen: usize = TpdeObjWriter.writeMachO64ObjectWithSymbols(arch: TpdeObjArch.arm64, code, codeLen: 8, syms, symCount: 3, names, &macho)
        expect(mLen > 256 && macho[16] == 2 && macho[184] == 0x02) // ncmds == 2, LC_SYMTAB
        // sym[0] (_main): n_type = 0x0F (N_SECT|N_EXT), n_desc = 0x0000
        let mSymOff: usize = 216
        expect(macho[mSymOff +% 4] == 0x0F && macho[mSymOff +% 6] == 0x00 && macho[mSymOff +% 7] == 0x00)
        // sym[1] (_Array__push__i64): n_type = 0x0F, n_desc = 0x0080 (N_WEAK_DEF)
        expect(macho[mSymOff +% 16 +% 4] == 0x0F && macho[mSymOff +% 16 +% 6] == 0x80 && macho[mSymOff +% 16 +% 7] == 0x00)
        // sym[2] (_helper): n_type = 0x0E (local N_SECT), n_desc = 0x0000
        expect(macho[mSymOff +% 32 +% 4] == 0x0E && macho[mSymOff +% 32 +% 6] == 0x00)

        var elf = Span<u8>(stack: 1024)
        let eLen: usize = TpdeObjWriter.writeElf64ObjectWithSymbols(arch: TpdeObjArch.arm64, code, codeLen: 8, syms, symCount: 3, names, &elf)
        expect(eLen > 400 && elf[60] == 5 && elf[62] == 4) // 5 sections, shstrndx=4
        // ELF64 symtab at offset 72: [0]=UNDEF, [1]=local (0x02), [2]=global (0x12), [3]=weak (0x22)
        expect(elf[72 +% 24 +% 4] == 0x02 && elf[72 +% 48 +% 4] == 0x12 && elf[72 +% 72 +% 4] == 0x22)
    }
}
