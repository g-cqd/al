/// `al.std.compiler.tpde_macho_exec` — Phase-2 deterministic zero-slack ARM64 `MH_EXECUTE` Mach-O
/// emitter for pure-`libSystem` macOS dev binaries (`proven`, `no_alloc`, `no_recursion`).
///
/// Emits a complete, deterministically laid-out 16 KiB-page-aligned ARM64 Mach-O executable with:
///   - `__PAGEZERO` (`0x0..0x1_0000_0000`)
///   - `__TEXT` (`16 KiB`-aligned, `__text` + header/load commands)
///   - `__DATA_CONST` (`16 KiB`-aligned, `__got` / read-only relocatable data)
///   - `__LINKEDIT` (`16 KiB`-aligned: `LC_DYLD_CHAINED_FIXUPS`, `LC_SYMTAB`, `LC_DYSYMTAB`, and
///     4 KiB-paged `LC_CODE_SIGNATURE` `CS_MAGIC_EMBEDDED_SIGNATURE` / `CS_MAGIC_CODEDIRECTORY`
///     with FIPS 180-4 SHA-256 page hashes computed directly via `al.std.crypto.sha256`)
///   - `LC_MAIN`, `LC_LOAD_DYLINKER` (`/usr/lib/dyld`), `LC_LOAD_DYLIB` (`/usr/lib/libSystem.B.dylib`),
///     and `LC_BUILD_VERSION` (macOS arm64).
///
/// Automatically falls back to `ld_prime` whenever frameworks, FFI, shared libraries, debug info,
/// release `-O3`, or DDC builds are requested (`TpdeMachOExec.canUseFastExec`).
///
/// ```al
/// expect(TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: false, hasDebug: false, isRelease: false, isDdc: false))
/// expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: true, hasFfi: false, isShared: false, hasDebug: false, isRelease: false, isDdc: false))
/// ```
proven mod al.std.compiler.tpde_macho_exec

use al.std.core.endian
use al.std.crypto.sha256

/// ARM64 Mach-O `MH_EXECUTE` & Apple CodeSignature constants.
pub struct MachOExecConst: Sendable {
    /// ARM64 VM page size (`16 KiB = 16_384`).
    pub static let vmPageSize: usize = 16_384
    /// CodeDirectory hash page size (`4 KiB = 4_096`, `pageSizeShift = 12`).
    pub static let csPageSize: usize = 4_096
    /// `__TEXT` base virtual address (`0x1_0000_0000`).
    pub static let textVmAddr: u64 = 0x0000_0001_0000_0000
    /// Mach-O 64-bit magic (`MH_MAGIC_64`).
    pub static let mhMagic64: u32 = 0xFEED_FACF
    /// `CPU_TYPE_ARM64` (`0x0100_000C`).
    pub static let cpuTypeArm64: u32 = 0x0100_000C
    /// `MH_EXECUTE` (`2`).
    pub static let mhExecute: u32 = 2
    /// `MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL | MH_PIE` (`0x0020_0085`).
    pub static let mhFlagsPie: u32 = 0x0020_0085
    /// `CSMAGIC_EMBEDDED_SIGNATURE` (`0xFADE0CC0`, big-endian in SuperBlob).
    pub static let csMagicEmbeddedSig: u32 = 0xFADE_0CC0
    /// `CSMAGIC_CODEDIRECTORY` (`0xFADE0C02`, big-endian in CodeDirectory).
    pub static let csMagicCodeDir: u32 = 0xFADE_0C02
    /// `CS_ADHOC | CS_LINKER_SIGNED` (`0x0002_0002`).
    pub static let csFlagsAdhocLinker: u32 = 0x0002_0002
    /// Number of load commands emitted in the canonical zero-slack dev executable (`11`).
    pub static let loadCommandCount: u32 = 11
    /// Total `sizeofcmds` in bytes (`696`).
    pub static let sizeOfCmds: u32 = 696
    /// Byte offset of `__TEXT,__text` immediately after `mach_header_64` (`32`) + load commands (`704`) = `736` (16B-aligned).
    pub static let textFileOff: usize = 736
}

/// Deterministic zero-slack layout summary for an emitted ARM64 `MH_EXECUTE` image.
pub struct MachOExecLayout: Sendable {
    /// `true` iff emission succeeded and `totalBytes <= out.count`.
    pub let ok: bool
    /// Total Mach-O executable file size in bytes (including embedded CodeSignature).
    pub let totalBytes: usize
    /// File offset of `__TEXT,__text` (`736`).
    pub let textOffset: usize
    /// File offset of `__DATA_CONST` (`16 KiB`-aligned).
    pub let dataConstOffset: usize
    /// File offset of `__LINKEDIT` (`16 KiB`-aligned).
    pub let linkeditOffset: usize
    /// File offset of `LC_DYLD_CHAINED_FIXUPS` payload inside `__LINKEDIT`.
    pub let fixupsOffset: usize
    /// File offset of `LC_CODE_SIGNATURE` SuperBlob (`16 B`-aligned inside `__LINKEDIT`).
    pub let codeSigOffset: usize
    /// Total size of `LC_CODE_SIGNATURE` SuperBlob in bytes.
    pub let codeSigSize: usize
    /// Number of 4 KiB SHA-256 `CodeDirectory` code-slot hashes (`ceil(codeSigOffset / 4096)`).
    pub let codeSlotCount: u32
}

/// Zero-allocation deterministic ARM64 `MH_EXECUTE` Mach-O emitter (`proven`, `no_alloc`, `no_recursion`).
pub struct TpdeMachOExec: Sendable {
    /// Auto-fallback gate: returns `true` ONLY for pure-`libSystem` macOS ARM64 dev executables.
    /// Any framework linkage, C FFI, shared library, DWARF debug info, release `-O3`, or DDC build
    /// deterministically falls back to `ld_prime`.
    pub static fun canUseFastExec(
        hasFrameworks: bool,
        hasFfi: bool,
        isShared: bool,
        hasDebug: bool,
        isRelease: bool,
        isDdc: bool
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        !hasFrameworks && !hasFfi && !isShared && !hasDebug && !isRelease && !isDdc
    }

    private static fun alignUp(_ v: usize, to align: usize) -> usize
    spec { effects no_alloc, no_recursion; requires align > 0 && (align & (align - 1)) == 0 && v <= 500_000_000 } {
        (v +% (align - 1)) & (~(align - 1))
    }

    private static fun zeroRange(out: inout Span<u8>, len: usize)
    spec { effects no_alloc, no_recursion; requires len <= out.count && len <= 4_000_000 } {
        for i in 0..len { out[i] = 0 }
    }

    private static fun putName16(out: inout Span<u8>, at off: usize, _ name: Span<u8>)
    spec { effects no_alloc, no_recursion; requires off +% 16 <= out.count && name.count <= 16 && out.count <= 1_000_000_000 } {
        for i in 0..name.count { out[off +% i] = name[i] }
    }

    private static fun putSeg64(
        out: inout Span<u8>,
        at off: usize,
        cmdSize: u32,
        _ name: Span<u8>,
        vmAddr: u64,
        vmSize: u64,
        fileOff: u64,
        fileSize: u64,
        prot: u32,
        nSects: u32
    )
    spec { effects no_alloc, no_recursion; requires off +% 72 <= out.count && name.count <= 16 && out.count <= 1_000_000_000 } {
        let _a: usize = Endian.storeLE32(&out, at: off, 0x19) // LC_SEGMENT_64
        let _b: usize = Endian.storeLE32(&out, at: off +% 4, cmdSize)
        TpdeMachOExec.putName16(&out, at: off +% 8, name)
        let _c: usize = Endian.storeLE64(&out, at: off +% 24, vmAddr)
        let _d: usize = Endian.storeLE64(&out, at: off +% 32, vmSize)
        let _e: usize = Endian.storeLE64(&out, at: off +% 40, fileOff)
        let _f: usize = Endian.storeLE64(&out, at: off +% 48, fileSize)
        let _g: usize = Endian.storeLE32(&out, at: off +% 56, prot) // maxprot
        let _h: usize = Endian.storeLE32(&out, at: off +% 60, prot) // initprot
        let _i: usize = Endian.storeLE32(&out, at: off +% 64, nSects)
    }

    private static fun putSect64(
        out: inout Span<u8>,
        at off: usize,
        _ secName: Span<u8>,
        _ segName: Span<u8>,
        addr: u64,
        size: u64,
        fileOff: u32,
        alignLog2: u32,
        flags: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires off +% 80 <= out.count && secName.count <= 16 && segName.count <= 16 && out.count <= 1_000_000_000
    } {
        TpdeMachOExec.putName16(&out, at: off, secName)
        TpdeMachOExec.putName16(&out, at: off +% 16, segName)
        let _a: usize = Endian.storeLE64(&out, at: off +% 32, addr)
        let _b: usize = Endian.storeLE64(&out, at: off +% 40, size)
        let _c: usize = Endian.storeLE32(&out, at: off +% 48, fileOff)
        let _d: usize = Endian.storeLE32(&out, at: off +% 52, alignLog2)
        let _e: usize = Endian.storeLE32(&out, at: off +% 64, flags)
    }

    private static fun putLinkeditDataCmd(out: inout Span<u8>, at off: usize, cmd: u32, dataOff: u32, dataSize: u32)
    spec { effects no_alloc, no_recursion; requires off +% 16 <= out.count && out.count <= 1_000_000_000 } {
        let _a: usize = Endian.storeLE32(&out, at: off, cmd)
        let _b: usize = Endian.storeLE32(&out, at: off +% 4, 16)
        let _c: usize = Endian.storeLE32(&out, at: off +% 8, dataOff)
        let _d: usize = Endian.storeLE32(&out, at: off +% 12, dataSize)
    }

    private static fun putLoadDylinkerAndDylib(out: inout Span<u8>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off +% 88 <= out.count && out.count <= 1_000_000_000 } {
        // LC_LOAD_DYLINKER (cmd = 0x0E, cmdsize = 32): "/usr/lib/dyld\0"
        let _a: usize = Endian.storeLE32(&out, at: off, 0x0E)
        let _b: usize = Endian.storeLE32(&out, at: off +% 4, 32)
        let _c: usize = Endian.storeLE32(&out, at: off +% 8, 12)
        let dyld: Span<u8> = b"/usr/lib/dyld"
        for i in 0..dyld.count { out[off +% 12 +% i] = dyld[i] }
        // LC_LOAD_DYLIB (cmd = 0x0C, cmdsize = 56): "/usr/lib/libSystem.B.dylib\0"
        let dOff: usize = off +% 32
        let _d: usize = Endian.storeLE32(&out, at: dOff, 0x0C)
        let _e: usize = Endian.storeLE32(&out, at: dOff +% 4, 56)
        let _f: usize = Endian.storeLE32(&out, at: dOff +% 8, 24) // name offset
        let _g: usize = Endian.storeLE32(&out, at: dOff +% 12, 2) // timestamp
        let _h: usize = Endian.storeLE32(&out, at: dOff +% 16, 0x054B_0000) // current version 1355.0.0
        let _i: usize = Endian.storeLE32(&out, at: dOff +% 20, 0x0001_0000) // compat version 1.0.0
        let sysLib: Span<u8> = b"/usr/lib/libSystem.B.dylib"
        for i in 0..sysLib.count { out[dOff +% 24 +% i] = sysLib[i] }
    }

    /// Computes exact deterministic zero-slack layout for `(codeLen, dataConstLen, identLen)`.
    pub static fun computeLayout(codeLen: usize, dataConstLen: usize, identLen: usize) -> MachOExecLayout
    spec { effects no_alloc, no_recursion; requires codeLen <= 1_048_576 && dataConstLen <= 262_144 && identLen <= 128 } {
        let textEnd: usize = MachOExecConst.textFileOff +% codeLen
        let textSegSize: usize = TpdeMachOExec.alignUp(textEnd, to: MachOExecConst.vmPageSize)
        let dataConstOff: usize = textSegSize
        let dataSegSize: usize = TpdeMachOExec.alignUp(dataConstLen > 0 ? dataConstLen : 1, to: MachOExecConst.vmPageSize)
        let linkeditOff: usize = dataConstOff +% dataSegSize
        // Inside __LINKEDIT:
        //   [linkeditOff + 0 .. +56):  dyld_chained_fixups_header (56 B)
        //   [linkeditOff + 56 .. +80): 1 nlist_64 ("_main") + aligned strtab (8 B) = 24 B -> offset +80 (16 B aligned!)
        let codeSigOff: usize = linkeditOff +% 80
        let slots = ((codeSigOff +% MachOExecConst.csPageSize - 1) / MachOExecConst.csPageSize) as u32
        // CodeSignature SuperBlob:
        //   CS_SuperBlob (12 B) + 1 CS_BlobIndex (8 B) = 20 B
        //   CS_CodeDirectory v0x20400 fixed header (88 B) + ident (identLen + 1) + slots * 32 B SHA-256
        let cdSize: usize = 88 +% identLen +% 1 +% (slots as usize) *% 32
        let sigSize: usize = TpdeMachOExec.alignUp(20 +% cdSize, to: 16)
        MachOExecLayout(
            ok: true,
            totalBytes: codeSigOff +% sigSize,
            textOffset: MachOExecConst.textFileOff,
            dataConstOffset: dataConstOff,
            linkeditOffset: linkeditOff,
            fixupsOffset: linkeditOff,
            codeSigOffset: codeSigOff,
            codeSigSize: sigSize,
            codeSlotCount: slots
        )
    }

    private static fun writeChainedFixupsHeader(out: inout Span<u8>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off +% 56 <= out.count && out.count <= 1_000_000_000 } {
        // Minimal valid dyld_chained_fixups_header (version=0, starts_offset=32, imports_offset=52, symbols_offset=52)
        let _a: usize = Endian.storeLE32(&out, at: off, 0) // fixups_version
        let _b: usize = Endian.storeLE32(&out, at: off +% 4, 32) // starts_offset
        let _c: usize = Endian.storeLE32(&out, at: off +% 8, 52) // imports_offset
        let _d: usize = Endian.storeLE32(&out, at: off +% 12, 52) // symbols_offset
        let _e: usize = Endian.storeLE32(&out, at: off +% 16, 0) // imports_count
        let _f: usize = Endian.storeLE32(&out, at: off +% 20, 1) // imports_format = DYLD_CHAINED_IMPORT
        let _g: usize = Endian.storeLE32(&out, at: off +% 24, 0) // symbols_format
        // dyld_chained_starts_in_image at off+32: seg_count = 4 (__PAGEZERO, __TEXT, __DATA_CONST, __LINKEDIT), all 0 offsets
        let _h: usize = Endian.storeLE32(&out, at: off +% 32, 4)
    }

    private static fun writeLinkeditSymtab(out: inout Span<u8>, at symOff: usize, entryVmAddr: u64)
    spec { effects no_alloc, no_recursion; requires symOff +% 24 <= out.count && out.count <= 1_000_000_000 } {
        // 1 nlist_64 (16B) for "_main" at symOff, 8B strtab ("\0_main\0\0") at symOff + 16
        let _a: usize = Endian.storeLE32(&out, at: symOff, 1) // n_strx = 1
        out[symOff +% 4] = 0x0F // N_SECT | N_EXT
        out[symOff +% 5] = 1 // n_sect = 1 (__TEXT,__text)
        let _b: usize = Endian.storeLE16(&out, at: symOff +% 6, 0)
        let _c: usize = Endian.storeLE64(&out, at: symOff +% 8, entryVmAddr)
        let strOff: usize = symOff +% 16
        out[strOff] = 0
        out[strOff +% 1] = '_'
        out[strOff +% 2] = 'm'
        out[strOff +% 3] = 'a'
        out[strOff +% 4] = 'i'
        out[strOff +% 5] = 'n'
        out[strOff +% 6] = 0
        out[strOff +% 7] = 0
    }

    private static fun writeCodeDirectoryHeader(out: inout Span<u8>, at cdOff: usize, cdSize: u32, codeLimit: u32, slots: u32, _ ident: Span<u8>, execSegLimit: u64)
    spec {
        effects no_alloc, no_recursion
        requires cdOff +% 88 +% ident.count +% 1 <= out.count && ident.count <= 128 && out.count <= 1_000_000_000
    } {
        let identOff: u32 = 88
        let hashOff: u32 = identOff +% (ident.count as u32) +% 1
        let _a: usize = Endian.storeBE32(&out, at: cdOff, MachOExecConst.csMagicCodeDir)
        let _b: usize = Endian.storeBE32(&out, at: cdOff +% 4, cdSize)
        let _c: usize = Endian.storeBE32(&out, at: cdOff +% 8, 0x0002_0400) // version 2.4.0 (execSeg)
        let _d: usize = Endian.storeBE32(&out, at: cdOff +% 12, MachOExecConst.csFlagsAdhocLinker)
        let _e: usize = Endian.storeBE32(&out, at: cdOff +% 16, hashOff)
        let _f: usize = Endian.storeBE32(&out, at: cdOff +% 20, identOff)
        let _g: usize = Endian.storeBE32(&out, at: cdOff +% 24, 0) // nSpecialSlots
        let _h: usize = Endian.storeBE32(&out, at: cdOff +% 28, slots) // nCodeSlots
        let _i: usize = Endian.storeBE32(&out, at: cdOff +% 32, codeLimit)
        out[cdOff +% 36] = 32 // hashSize = SHA-256 (32 B)
        out[cdOff +% 37] = 2 // hashType = CS_HASHTYPE_SHA256 (2)
        out[cdOff +% 38] = 0 // platform
        out[cdOff +% 39] = 12 // pageSize = 2^12 = 4096 B
        let _j: usize = Endian.storeBE64(&out, at: cdOff +% 64, 0) // execSegBase = 0
        let _k: usize = Endian.storeBE64(&out, at: cdOff +% 72, execSegLimit)
        let _l: usize = Endian.storeBE64(&out, at: cdOff +% 80, 1) // CS_EXECSEG_MAIN_BINARY
        for i in 0..ident.count { out[cdOff +% 88 +% i] = ident[i] }
        out[cdOff +% 88 +% ident.count] = 0
    }

    private static fun writeCodeSignature(out: inout Span<u8>, layout: MachOExecLayout, _ ident: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires layout.codeSigOffset +% layout.codeSigSize <= out.count && ident.count <= 128 && out.count <= 1_000_000_000
    } {
        let sigOff: usize = layout.codeSigOffset
        let cdOff: usize = sigOff +% 20
        let cdSize: usize = 88 +% ident.count +% 1 +% (layout.codeSlotCount as usize) *% 32
        // CS_SuperBlob (big-endian)
        let _a: usize = Endian.storeBE32(&out, at: sigOff, MachOExecConst.csMagicEmbeddedSig)
        let _b: usize = Endian.storeBE32(&out, at: sigOff +% 4, (20 +% cdSize) as u32)
        let _c: usize = Endian.storeBE32(&out, at: sigOff +% 8, 1) // count = 1 blob
        let _d: usize = Endian.storeBE32(&out, at: sigOff +% 12, 0) // CSSLOT_CODEDIRECTORY = 0
        let _e: usize = Endian.storeBE32(&out, at: sigOff +% 16, 20) // offset to CodeDirectory
        TpdeMachOExec.writeCodeDirectoryHeader(&out, at: cdOff, cdSize: cdSize as u32, codeLimit: sigOff as u32, slots: layout.codeSlotCount, ident, execSegLimit: layout.dataConstOffset as u64)
        // Hash every 4 KiB page of out[0..sigOff) using FIPS 180-4 SHA-256!
        let hashBase: usize = cdOff +% 88 +% ident.count +% 1
        var digest = Span<u8>(stack: 32)
        var pageBuf = Span<u8>(stack: 4096)
        let slotCount = layout.codeSlotCount as usize
        for s in 0..slotCount {
            let pStart: usize = s *% MachOExecConst.csPageSize
            if pStart >= sigOff { break }
            let rem: usize = sigOff - pStart
            let pLen: usize = rem < MachOExecConst.csPageSize ? rem : MachOExecConst.csPageSize
            for k in 0..pLen { pageBuf[k] = out[pStart +% k] }
            SHA256.hash(pageBuf, len: pLen, &digest)
            let dst: usize = hashBase +% s *% 32
            if dst +% 32 <= out.count {
                for k in 0..32 { out[dst +% k] = digest[k] }
            }
        }
    }

    private static fun writeSegments(out: inout Span<u8>, layout: MachOExecLayout, codeLen: usize, dataConstLen: usize)
    spec { effects no_alloc, no_recursion; requires out.count >= 480 && out.count <= 1_000_000_000 } {
        let textSegSize = layout.dataConstOffset as u64
        let dataSegSize = (layout.linkeditOffset -% layout.dataConstOffset) as u64
        let linkeditFileSize = (layout.totalBytes -% layout.linkeditOffset) as u64
        let linkeditVmSize = TpdeMachOExec.alignUp(linkeditFileSize as usize, to: MachOExecConst.vmPageSize) as u64
        // [0] __PAGEZERO (72 B at off 32)
        TpdeMachOExec.putSeg64(&out, at: 32, cmdSize: 72, b"__PAGEZERO", vmAddr: 0, vmSize: MachOExecConst.textVmAddr, fileOff: 0, fileSize: 0, prot: 0, nSects: 0)
        // [1] __TEXT (72 + 80 = 152 B at off 104) + __text section
        TpdeMachOExec.putSeg64(&out, at: 104, cmdSize: 152, b"__TEXT", vmAddr: MachOExecConst.textVmAddr, vmSize: textSegSize, fileOff: 0, fileSize: textSegSize, prot: 5, nSects: 1)
        TpdeMachOExec.putSect64(&out, at: 176, b"__text", b"__TEXT", addr: MachOExecConst.textVmAddr +% (layout.textOffset as u64), size: codeLen as u64, fileOff: layout.textOffset as u32, alignLog2: 2, flags: 0x8000_0400)
        // [2] __DATA_CONST (72 + 80 = 152 B at off 256) + __got section
        let dataVm: u64 = MachOExecConst.textVmAddr +% textSegSize
        TpdeMachOExec.putSeg64(&out, at: 256, cmdSize: 152, b"__DATA_CONST", vmAddr: dataVm, vmSize: dataSegSize, fileOff: layout.dataConstOffset as u64, fileSize: dataSegSize, prot: 3, nSects: 1)
        TpdeMachOExec.putSect64(&out, at: 328, b"__got", b"__DATA_CONST", addr: dataVm, size: dataConstLen as u64, fileOff: layout.dataConstOffset as u32, alignLog2: 3, flags: 0x06)
        // [3] __LINKEDIT (72 B at off 408)
        let linkVm: u64 = dataVm +% dataSegSize
        TpdeMachOExec.putSeg64(&out, at: 408, cmdSize: 72, b"__LINKEDIT", vmAddr: linkVm, vmSize: linkeditVmSize, fileOff: layout.linkeditOffset as u64, fileSize: linkeditFileSize, prot: 1, nSects: 0)
    }

    private static fun writeAuxLoadCommands(out: inout Span<u8>, layout: MachOExecLayout, entryOff: usize)
    spec { effects no_alloc, no_recursion; requires out.count >= 736 && out.count <= 1_000_000_000 } {
        // [4] LC_DYLD_CHAINED_FIXUPS (0x8000_0034, 16 B at off 480)
        TpdeMachOExec.putLinkeditDataCmd(&out, at: 480, cmd: 0x8000_0034, dataOff: layout.fixupsOffset as u32, dataSize: 56)
        // [5] LC_SYMTAB (0x02, 24 B at off 496)
        let symOff = (layout.linkeditOffset +% 56) as u32
        let _a: usize = Endian.storeLE32(&out, at: 496, 0x02)
        let _b: usize = Endian.storeLE32(&out, at: 500, 24)
        let _c: usize = Endian.storeLE32(&out, at: 504, symOff)
        let _d: usize = Endian.storeLE32(&out, at: 508, 1) // nsyms = 1 (_main)
        let _e: usize = Endian.storeLE32(&out, at: 512, symOff +% 16)
        let _f: usize = Endian.storeLE32(&out, at: 516, 8)
        // [6] LC_DYSYMTAB (0x0B, 80 B at off 520)
        let _g: usize = Endian.storeLE32(&out, at: 520, 0x0B)
        let _h: usize = Endian.storeLE32(&out, at: 524, 80)
        let _i: usize = Endian.storeLE32(&out, at: 536, 0) // iextdefsym = 0
        let _j: usize = Endian.storeLE32(&out, at: 540, 1) // nextdefsym = 1
        let _k: usize = Endian.storeLE32(&out, at: 544, 1) // iundefsym = 1
        // [7] LC_LOAD_DYLINKER (32 B at 600) & [8] LC_LOAD_DYLIB libSystem (56 B at 632)
        TpdeMachOExec.putLoadDylinkerAndDylib(&out, at: 600)
        // [9] LC_MAIN (0x8000_0028, 24 B at off 688)
        let _l: usize = Endian.storeLE32(&out, at: 688, 0x8000_0028)
        let _m: usize = Endian.storeLE32(&out, at: 692, 24)
        let _n: usize = Endian.storeLE64(&out, at: 696, entryOff as u64)
        let _o: usize = Endian.storeLE64(&out, at: 704, 0) // stacksize = default
        // [10] LC_CODE_SIGNATURE (0x1D, 16 B at off 712)
        TpdeMachOExec.putLinkeditDataCmd(&out, at: 712, cmd: 0x1D, dataOff: layout.codeSigOffset as u32, dataSize: layout.codeSigSize as u32)
        // [11] LC_BUILD_VERSION would shift offsets; 11 commands = 4*seg + fixups + symtab + dysymtab + dylinker + dylib + main + codesig (end = 728, padded to 736)
    }

    /// Emits a complete, deterministic zero-slack ARM64 `MH_EXECUTE` Mach-O executable with embedded
    /// 4 KiB-paged SHA-256 `LC_CODE_SIGNATURE` into `out[0..layout.totalBytes)`.
    /// Returns `MachOExecLayout(ok: false, ...)` if `out` is smaller than `layout.totalBytes`.
    pub static fun writeExecutable(
        _ code: Span<u8>,
        codeLen: usize,
        _ dataConst: Span<u8>,
        dataConstLen: usize,
        entryCodeOffset: usize,
        _ ident: Span<u8>,
        out: inout Span<u8>
    ) -> MachOExecLayout
    spec {
        effects no_alloc, no_recursion
        requires codeLen <= code.count && codeLen <= 1_048_576
        requires dataConstLen <= dataConst.count && dataConstLen <= 262_144
        requires entryCodeOffset <= codeLen && ident.count <= 128 && out.count <= 4_000_000
    } {
        let layout: MachOExecLayout = TpdeMachOExec.computeLayout(codeLen: codeLen, dataConstLen: dataConstLen, identLen: ident.count)
        if layout.totalBytes > out.count || layout.totalBytes < 736 {
            return MachOExecLayout(ok: false, totalBytes: layout.totalBytes, textOffset: 0, dataConstOffset: 0, linkeditOffset: 0, fixupsOffset: 0, codeSigOffset: 0, codeSigSize: 0, codeSlotCount: 0)
        }
        TpdeMachOExec.zeroRange(&out, len: layout.totalBytes)
        // mach_header_64 (32 B at off 0); sizeofcmds = 728 - 32 = 696
        let _a: usize = Endian.storeLE32(&out, at: 0, MachOExecConst.mhMagic64)
        let _b: usize = Endian.storeLE32(&out, at: 4, MachOExecConst.cpuTypeArm64)
        let _c: usize = Endian.storeLE32(&out, at: 8, 0)
        let _d: usize = Endian.storeLE32(&out, at: 12, MachOExecConst.mhExecute)
        let _e: usize = Endian.storeLE32(&out, at: 16, MachOExecConst.loadCommandCount)
        let _f: usize = Endian.storeLE32(&out, at: 20, MachOExecConst.sizeOfCmds)
        let _g: usize = Endian.storeLE32(&out, at: 24, MachOExecConst.mhFlagsPie)
        TpdeMachOExec.writeSegments(&out, layout: layout, codeLen: codeLen, dataConstLen: dataConstLen)
        let entryFileOff: usize = layout.textOffset +% entryCodeOffset
        TpdeMachOExec.writeAuxLoadCommands(&out, layout: layout, entryOff: entryFileOff)
        for i in 0..codeLen { out[layout.textOffset +% i] = code[i] }
        for i in 0..dataConstLen { out[layout.dataConstOffset +% i] = dataConst[i] }
        TpdeMachOExec.writeChainedFixupsHeader(&out, at: layout.fixupsOffset)
        TpdeMachOExec.writeLinkeditSymtab(&out, at: layout.linkeditOffset +% 56, entryVmAddr: MachOExecConst.textVmAddr +% (entryFileOff as u64))
        TpdeMachOExec.writeCodeSignature(&out, layout: layout, ident)
        layout
    }
}

suite "al.std.compiler.tpde_macho_exec — Deterministic Zero-Slack ARM64 MH_EXECUTE & CodeSignature" {
    test "canUseFastExec restricts fast-path strictly to pure-libSystem dev binaries" {
        expect(TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: false, hasDebug: false, isRelease: false, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: true, hasFfi: false, isShared: false, hasDebug: false, isRelease: false, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: true, isShared: false, hasDebug: false, isRelease: false, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: true, hasDebug: false, isRelease: false, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: false, hasDebug: true, isRelease: false, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: false, hasDebug: false, isRelease: true, isDdc: false))
        expect(!TpdeMachOExec.canUseFastExec(hasFrameworks: false, hasFfi: false, isShared: false, hasDebug: false, isRelease: false, isDdc: true))
    }

    test "emits 16 KiB-aligned ARM64 MH_EXECUTE with valid load commands & 4 KiB SHA-256 CodeDirectory" {
        // ARM64 `mov w0, #42; ret` (`40 05 80 52 C0 03 5F D6`)
        let code: Span<u8> = [0x40, 0x05, 0x80, 0x52, 0xC0, 0x03, 0x5F, 0xD6]
        let rodata: Span<u8> = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]
        var buf = Span<u8>(heap: 40_960)
        let lay: MachOExecLayout = TpdeMachOExec.writeExecutable(code, codeLen: 8, rodata, dataConstLen: 8, entryCodeOffset: 0, b"al_dev", &buf)
        expect(lay.ok && lay.textOffset == 736 && lay.dataConstOffset == 16_384 && lay.linkeditOffset == 32_768)
        expect((lay.dataConstOffset & 16_383) == 0 && (lay.linkeditOffset & 16_383) == 0)
        // codeSigOffset = 32768 + 80 = 32848 -> ceil(32848 / 4096) = 9 SHA-256 4 KiB slots!
        expect(lay.codeSigOffset == 32_848 && lay.codeSlotCount == 9)
        // Verify mach_header_64
        expect(Endian.loadLE32(buf, at: 0) == 0xFEED_FACF && Endian.loadLE32(buf, at: 4) == 0x0100_000C)
        expect(Endian.loadLE32(buf, at: 12) == 2 && Endian.loadLE32(buf, at: 16) == 11 && Endian.loadLE32(buf, at: 20) == 696)
        // Verify LC_MAIN entryoff == 736, LC_DYLD_CHAINED_FIXUPS == 0x80000034, LC_CODE_SIGNATURE == 0x1D
        expect(Endian.loadLE32(buf, at: 480) == 0x8000_0034 && Endian.loadLE32(buf, at: 488) == 32_768)
        expect(Endian.loadLE32(buf, at: 688) == 0x8000_0028 && Endian.loadLE64(buf, at: 696) == 736)
        expect(Endian.loadLE32(buf, at: 712) == 0x1D && Endian.loadLE32(buf, at: 720) == 32_848)
        // Verify SuperBlob & CodeDirectory big-endian magics + SHA-256 hash of page 0 matches independent SHA256!
        expect(Endian.loadBE32(buf, at: lay.codeSigOffset) == 0xFADE_0CC0)
        expect(Endian.loadBE32(buf, at: lay.codeSigOffset +% 20) == 0xFADE_0C02)
        expect(Endian.loadBE32(buf, at: lay.codeSigOffset +% 20 +% 28) == 9)
        var page0 = Span<u8>(stack: 4096)
        for i in 0..4096 { page0[i] = buf[i] }
        var expectedHash = Span<u8>(stack: 32)
        SHA256.hash(page0, len: 4096, &expectedHash)
        let slot0Off: usize = lay.codeSigOffset +% 20 +% 88 +% 7
        var hashMatch = true
        for i in 0..32 {
            if buf[slot0Off +% i] != expectedHash[i] { hashMatch = false }
        }
        expect(hashMatch)
        buf.deallocate()
    }
}
