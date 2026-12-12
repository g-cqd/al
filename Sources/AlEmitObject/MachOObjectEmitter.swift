public import AlEmitArm64

/// Direct Apple Silicon ARM64 Mach-O relocatable object file (`.o`) emitter.
///
/// Produces standard `MH_OBJECT` ARM64 `.o` files directly linkable by macOS `/usr/bin/ld`
/// and `swiftc` — zero C compiler, zero assembler, zero LLVM!
public enum MachOObjectEmitter {
    struct SymbolEntry {
        let strOffset: UInt32
        let textOffset: UInt64
    }

    public static func emit(_ module: Arm64Module) -> [UInt8] {
        var textBytes: [UInt8] = []
        var strTable: [UInt8] = [0x00]  // Mach-O string table starts with NUL
        var symbols: [SymbolEntry] = []

        for fn in module.functions {
            let fnOffset = UInt64(textBytes.count)
            let strOff = UInt32(strTable.count)
            // macOS Mach-O C ABI prefixes global symbol names with `_`
            strTable.append(contentsOf: "_\(fn.name)".utf8)
            strTable.append(0x00)
            symbols.append(SymbolEntry(strOffset: strOff, textOffset: fnOffset))
            textBytes.append(contentsOf: fn.bytes)
        }

        // Pad string table to 8-byte alignment
        while strTable.count % 8 != 0 { strTable.append(0x00) }

        let headerSize: UInt32 = 32
        let segCmdSize: UInt32 = 72 + 80  // LC_SEGMENT_64 + 1 section_64
        let buildVerCmdSize: UInt32 = 24  // LC_BUILD_VERSION
        let symtabCmdSize: UInt32 = 24  // LC_SYMTAB
        let sizeOfCmds = segCmdSize + buildVerCmdSize + symtabCmdSize

        let textFileOffset = headerSize + sizeOfCmds
        let textSize = UInt64(textBytes.count)
        let textPaddedSize = (textBytes.count + 7) & ~7
        let symOffset = textFileOffset + UInt32(textPaddedSize)
        let strOffset = symOffset + UInt32(symbols.count * 16)

        var w = BinaryWriter()
        writeHeader(&w, sizeOfCmds: sizeOfCmds)
        writeSegmentCommand(&w, textOffset: textFileOffset, textSize: textSize)
        writeBuildVersionCommand(&w)
        writeSymtabCommand(
            &w,
            symOff: symOffset,
            nsyms: UInt32(symbols.count),
            strOff: strOffset,
            strSize: UInt32(strTable.count)
        )

        // Section payload (`__TEXT,__text`)
        w.writeBytes(textBytes)
        w.align(to: 8)

        // Symbol table (`nlist_64`, 16 bytes each)
        for sym in symbols {
            w.writeU32(sym.strOffset)  // n_strx
            w.writeU8(0x0F)  // N_SECT (0x0E) | N_EXT (0x01)
            w.writeU8(1)  // n_sect = 1 (__TEXT,__text)
            w.writeU16(0)  // n_desc
            w.writeU64(sym.textOffset)
        }

        w.writeBytes(strTable)
        return w.bytes
    }

    private static func writeHeader(_ w: inout BinaryWriter, sizeOfCmds: UInt32) {
        w.writeU32(0xFEED_FACF)  // MH_MAGIC_64
        w.writeU32(0x0100_000C)  // CPU_TYPE_ARM64
        w.writeU32(0x0000_0000)  // CPU_SUBTYPE_ARM64_ALL
        w.writeU32(0x0000_0001)  // MH_OBJECT
        w.writeU32(3)  // ncmds (SEGMENT_64, BUILD_VERSION, SYMTAB)
        w.writeU32(sizeOfCmds)  // sizeofcmds
        w.writeU32(0x0000_2000)  // MH_SUBSECTIONS_VIA_SYMBOLS
        w.writeU32(0)  // reserved
    }

    private static func writeSegmentCommand(_ w: inout BinaryWriter, textOffset: UInt32, textSize: UInt64) {
        w.writeU32(0x19)  // LC_SEGMENT_64
        w.writeU32(72 + 80)  // cmdsize
        w.writeFixedString("", length: 16)
        w.writeU64(0)  // vmaddr
        w.writeU64(textSize)  // vmsize
        w.writeU64(UInt64(textOffset))  // fileoff
        w.writeU64(textSize)  // filesize
        w.writeU32(7)  // maxprot (rwx)
        w.writeU32(5)  // initprot (r-x)
        w.writeU32(1)  // nsects
        w.writeU32(0)  // flags

        // section_64: `__text` in `__TEXT`
        w.writeFixedString("__text", length: 16)
        w.writeFixedString("__TEXT", length: 16)
        w.writeU64(0)  // addr
        w.writeU64(textSize)  // size
        w.writeU32(textOffset)  // offset
        w.writeU32(2)  // align = 2^2 = 4 bytes
        w.writeU32(0)  // reloff
        w.writeU32(0)  // nreloc
        w.writeU32(0x8000_0400)  // S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS
        w.writeU32(0)  // reserved1
        w.writeU32(0)  // reserved2
        w.writeU32(0)  // reserved3
    }

    private static func writeBuildVersionCommand(_ w: inout BinaryWriter) {
        w.writeU32(0x32)  // LC_BUILD_VERSION
        w.writeU32(24)  // cmdsize
        w.writeU32(1)  // PLATFORM_MACOS
        w.writeU32(0x000F_0000)  // minos 15.0.0
        w.writeU32(0x000F_0000)  // sdk 15.0.0
        w.writeU32(0)  // ntools
    }

    private static func writeSymtabCommand(
        _ w: inout BinaryWriter,
        symOff: UInt32,
        nsyms: UInt32,
        strOff: UInt32,
        strSize: UInt32
    ) {
        w.writeU32(0x02)  // LC_SYMTAB
        w.writeU32(24)  // cmdsize
        w.writeU32(symOff)
        w.writeU32(nsyms)
        w.writeU32(strOff)
        w.writeU32(strSize)
    }
}
