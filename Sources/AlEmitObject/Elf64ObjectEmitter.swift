public import AlEmitX86_64

/// Direct Linux ELF64 x86-64 relocatable object file (`.o`) emitter.
public enum Elf64ObjectEmitter {
    struct ElfSymbol {
        let nameOffset: UInt32
        let textOffset: UInt64
        let size: UInt64
    }

    private struct SectionSpec {
        let name: UInt32
        let type: UInt32
        let flags: UInt64
        let offset: UInt64
        let size: UInt64
        let link: UInt32
        let info: UInt32
        let align: UInt64
        let entsize: UInt64
    }

    public static func emit(_ module: X64Module) -> [UInt8] {
        let (textBytes, strTab, symbols) = collectTextAndSymbols(module)
        let symTab = buildSymTab(symbols)

        var shStrTab: [UInt8] = [0x00]
        let shText = appendString(".text", to: &shStrTab)
        let shSymtab = appendString(".symtab", to: &shStrTab)
        let shStrtab = appendString(".strtab", to: &shStrTab)
        let shShstrtab = appendString(".shstrtab", to: &shStrTab)

        let textOff: UInt64 = 64
        let textPadded = (textBytes.count + 7) & ~7
        let symOff = textOff + UInt64(textPadded)
        let strOff = symOff + UInt64(symTab.count)
        let shStrOff = strOff + UInt64(strTab.count)
        let shdrOff = (shStrOff + UInt64(shStrTab.count) + 7) & ~7

        var w = BinaryWriter()
        writeElfHeader(&w, shdrOff: shdrOff)
        w.writeBytes(textBytes)
        w.align(to: 8)
        w.writeBytes(symTab)
        w.writeBytes(strTab)
        w.writeBytes(shStrTab)
        w.align(to: 8)

        w.writeBytes(Array(repeating: 0, count: 64))
        writeSectionHeader(
            &w,
            spec: SectionSpec(
                name: shText,
                type: 1,
                flags: 6,
                offset: textOff,
                size: UInt64(textBytes.count),
                link: 0,
                info: 0,
                align: 16,
                entsize: 0
            )
        )
        writeSectionHeader(
            &w,
            spec: SectionSpec(
                name: shSymtab,
                type: 2,
                flags: 0,
                offset: symOff,
                size: UInt64(symTab.count),
                link: 3,
                info: 1,
                align: 8,
                entsize: 24
            )
        )
        writeSectionHeader(
            &w,
            spec: SectionSpec(
                name: shStrtab,
                type: 3,
                flags: 0,
                offset: strOff,
                size: UInt64(strTab.count),
                link: 0,
                info: 0,
                align: 1,
                entsize: 0
            )
        )
        writeSectionHeader(
            &w,
            spec: SectionSpec(
                name: shShstrtab,
                type: 3,
                flags: 0,
                offset: shStrOff,
                size: UInt64(shStrTab.count),
                link: 0,
                info: 0,
                align: 1,
                entsize: 0
            )
        )
        return w.bytes
    }

    private static func collectTextAndSymbols(_ module: X64Module) -> ([UInt8], [UInt8], [ElfSymbol]) {
        var textBytes: [UInt8] = []
        var strTab: [UInt8] = [0x00]
        var symbols: [ElfSymbol] = []
        for fn in module.functions {
            while textBytes.count % 16 != 0 { textBytes.append(0x90) }
            let fnOff = UInt64(textBytes.count)
            let nameOff = appendString(fn.name, to: &strTab)
            symbols.append(ElfSymbol(nameOffset: nameOff, textOffset: fnOff, size: UInt64(fn.bytes.count)))
            textBytes.append(contentsOf: fn.bytes)
        }
        return (textBytes, strTab, symbols)
    }

    private static func buildSymTab(_ symbols: [ElfSymbol]) -> [UInt8] {
        var symTab = BinaryWriter()
        symTab.writeBytes(Array(repeating: 0, count: 24))
        for sym in symbols {
            symTab.writeU32(sym.nameOffset)
            symTab.writeU8(0x12)  // STB_GLOBAL | STT_FUNC
            symTab.writeU8(0)
            symTab.writeU16(1)  // .text
            symTab.writeU64(sym.textOffset)
            symTab.writeU64(sym.size)
        }
        return symTab.bytes
    }

    private static func appendString(_ text: String, to table: inout [UInt8]) -> UInt32 {
        let offset = UInt32(table.count)
        table.append(contentsOf: text.utf8)
        table.append(0x00)
        return offset
    }

    private static func writeElfHeader(_ w: inout BinaryWriter, shdrOff: UInt64) {
        w.writeBytes([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0])
        w.writeBytes(Array(repeating: 0, count: 8))
        w.writeU16(1)  // ET_REL
        w.writeU16(62)  // EM_X86_64
        w.writeU32(1)  // EV_CURRENT
        w.writeU64(0)
        w.writeU64(0)
        w.writeU64(shdrOff)
        w.writeU32(0)
        w.writeU16(64)
        w.writeU16(0)
        w.writeU16(0)
        w.writeU16(64)
        w.writeU16(5)
        w.writeU16(4)
    }

    private static func writeSectionHeader(_ w: inout BinaryWriter, spec: SectionSpec) {
        w.writeU32(spec.name)
        w.writeU32(spec.type)
        w.writeU64(spec.flags)
        w.writeU64(0)
        w.writeU64(spec.offset)
        w.writeU64(spec.size)
        w.writeU32(spec.link)
        w.writeU32(spec.info)
        w.writeU64(spec.align)
        w.writeU64(spec.entsize)
    }
}
