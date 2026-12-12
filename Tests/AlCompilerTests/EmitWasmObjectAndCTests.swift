internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlParse
internal import Testing

@Suite("Object, WebAssembly & C11 Backends (Mach-O, ELF64, WASM, C11)")
struct EmitWasmObjectAndCTests {
    private static let sampleSource = """
        proven mod test.targets
        pub fun max2(_ a: i32, _ b: i32) -> i32
        spec { ensures result >= a && result >= b } {
            a >= b ? a : b
        }
        """

    @Test("AlEmitWasm produces valid WebAssembly binary header (\\0asm v1) with exported function")
    func wasmHeaderAndExport() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleSource))
        let wasm = try WasmEmitter.emit(checked)
        // Magic `\0asm` + version `1`
        #expect(Array(wasm.prefix(8)) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
        #expect(String(decoding: wasm, as: UTF8.self).contains("max2"))
    }

    @Test("MachOObjectEmitter & Elf64ObjectEmitter emit valid 64-bit object headers & symbols")
    func machoAndElf64Headers() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleSource))
        let macho = MachOObjectEmitter.emit(try Arm64Emitter.emit(checked))
        // MH_MAGIC_64 (0xFEEDFACF LE)
        #expect(Array(macho.prefix(4)) == [0xCF, 0xFA, 0xED, 0xFE])
        #expect(String(decoding: macho, as: UTF8.self).contains("_max2"))

        let elf = Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))
        // ELF64 magic `\x7FELF`, class=2 (64-bit), data=1 (LE), machine=0x3E (x86-64) at offset 18
        #expect(Array(elf.prefix(6)) == [0x7F, 0x45, 0x4C, 0x46, 0x02, 0x01])
        #expect(elf.count > 20 && elf[18] == 0x3E)
        #expect(String(decoding: elf, as: UTF8.self).contains("max2"))
    }

    @Test("CEmitter produces clean C11 source with stdint types and function body")
    func c11CodegenOutput() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleSource))
        let cSrc = CEmitter.emit(checked)
        #expect(cSrc.contains("#include <stdint.h>"))
        #expect(cSrc.contains("int32_t max2("))
    }
}
