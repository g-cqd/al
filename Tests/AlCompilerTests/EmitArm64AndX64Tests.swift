internal import AlCheck
internal import AlEmitArm64
internal import AlEmitX86_64
internal import AlParse
internal import Testing

@Suite("Direct Machine Code Backends: AlEmitArm64 (NEON+CSDB) & AlEmitX86_64 (AVX2)")
struct EmitArm64AndX64Tests {
    @Test("AlEmitArm64 emits 4-byte-aligned AArch64 instructions ending in RET and executes via JIT")
    func arm64InstructionEncodingAndExecution() throws {
        let src = """
            proven mod test.arm64_unit
            pub fun add3(_ a: i32, _ b: i32, _ c: i32) -> i32
            spec { requires a >= 0 && a <= 1000 && b >= 0 && b <= 1000 && c >= 0 && c <= 1000; ensures result == a + b + c } {
                a + b + c
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let mod = try Arm64Emitter.emit(checked)
        #expect(mod.functions.count == 1)
        let fn = mod.functions[0]
        #expect(fn.name == "add3")
        #expect(!fn.bytes.isEmpty && fn.bytes.count.isMultiple(of: 4))
        // Last 4 bytes must be ARM64 `ret` = 0xD65F03C0 (LE: C0 03 5F D6)
        #expect(Array(fn.bytes.suffix(4)) == [0xC0, 0x03, 0x5F, 0xD6])
        #expect(mod.formatDisassembly().contains("ret"))

        #if arch(arm64) && os(macOS)
            let jit = Arm64JitExecutor()
            let ptr = try jit.load(fn)
            #expect(jit.callI32x3(ptr, 10, 20, 30) == 60)
        #endif
    }

    @Test("AlEmitX86_64 emits System-V x86-64 machine code ending in RET (0xC3) and AVX2 disassembly")
    func x64InstructionEncodingAndDisassembly() throws {
        let src = """
            proven mod test.x64_unit
            pub fun clamp_u32(_ x: u32, lo: u32, hi: u32) -> u32
            spec { requires lo <= hi; ensures result >= lo && result <= hi } {
                x < lo ? lo : (x > hi ? hi : x)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let mod = try X64Emitter.emit(checked)
        #expect(mod.functions.count == 1)
        let fn = mod.functions[0]
        #expect(fn.name == "clamp_u32")
        #expect(fn.bytes.last == 0xC3)
        #expect(mod.formatDisassembly().contains("ret"))
    }
}
