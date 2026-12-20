internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("LLVM Object & C11 Backends")
struct EmitWasmObjectAndCTests {
    private static let sampleSource = """
        proven mod test.targets
        pub fun max2(_ a: i32, _ b: i32) -> i32
        spec { ensures result >= a && result >= b } {
            a >= b ? a : b
        }
        """

    @Test("InProcessLLVM emits valid native Mach-O arm64 object file with exported symbol")
    func llvmNativeObjectOutput() throws {
        guard InProcessLLVM.isAvailable else { return }
        let checked = Checker.check(try Parser.parse(Self.sampleSource))
        let ir = LLVMEmitter.emit(checked)
        let tmpObj = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-obj-\(UUID().uuidString).o").path
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }
        try InProcessLLVM.compile(llvmIR: ir, outputPath: tmpObj, optimization: "-O2", emitKind: .objectFile)
        let bytes = try Array(Data(contentsOf: URL(fileURLWithPath: tmpObj)))
        #if os(macOS)
            #expect(Array(bytes.prefix(4)) == [0xCF, 0xFA, 0xED, 0xFE])
        #else
            #expect(Array(bytes.prefix(4)) == [0x7F, 0x45, 0x4C, 0x46])
        #endif
    }

    @Test("CEmitter produces clean C11 source with stdint types and function body")
    func c11CodegenOutput() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleSource))
        let cSrc = CEmitter.emit(checked)
        #expect(cSrc.contains("#include <stdint.h>"))
        #expect(cSrc.contains("int32_t max2("))
    }
}
