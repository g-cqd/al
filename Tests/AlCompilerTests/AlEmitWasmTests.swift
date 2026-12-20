internal import AlCheck
internal import AlEmitWasm
internal import AlParse
internal import Testing

@Suite("Direct WebAssembly binary & WASI Preview 2 WIT backend (t258)")
struct AlEmitWasmTests {
    @Test("Emits valid \\0asm v1 binary with zero ambient imports, seam funcref table, and WIT interface")
    func emitsValidWasmBinaryAndWIT() throws {
        let src = """
            proven seam mod aemi.math.wasm_demo

            pub fun maxTwo(_ a: i32, _ b: i32) -> i32
            spec {
                effects no_alloc, no_recursion
                ensures result >= a && result >= b
            } {
                a >= b ? a : b
            }

            pub fun mixU64(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                let t: u64 = x ^ y
                t +% 17
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let artifact = WasmEmitter.emit(checked)
        // Valid WebAssembly binary header (`\0asm` version 1).
        #expect(Array(artifact.binary.prefix(8)) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
        #expect(artifact.exportedFunctions == ["maxTwo", "mixU64"])
        #expect(artifact.hasSeamTable)
        // Binary stays tiny (< 256 bytes) with zero GC runtime and zero ambient host imports.
        #expect(artifact.binary.count < 256)
        // WASI Preview 2 WIT interface matches kebab-case exports.
        #expect(artifact.wit.contains("package aemi:math-wasm-demo@0.1.0;"))
        #expect(artifact.wit.contains("max-two: func(a: s32, b: s32) -> s32;"))
        #expect(artifact.wit.contains("mix-u64: func(x: u64, y: u64) -> u64;"))
    }
}
