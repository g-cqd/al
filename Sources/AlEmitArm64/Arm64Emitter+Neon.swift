internal import AlCheck
internal import AlParse

/// Direct 128-bit ARM64 NEON SIMD kernel lowering for byte scanning & speculative constant-time eq.
///
/// Emits exact Apple Silicon NEON machine instructions — no C compiler, no intrinsics header:
/// - `find_byte`: `DUP.16b` + `LDR q` + `CMEQ.16b` + `SHRN #4` (4-bit narrowing movemask) +
///   `UMOV.d` + `RBIT` + `CLZ` + `LSR #2` + overlapping 16-byte tail + scalar short-buffer path.
/// - `ct_eq`: `MOVI.16b #0` + 16-byte `LDR q` + `EOR.16b` + `ORR.16b` + `UMAXV.16b` +
///   scalar XOR tail + `CSET eq` + `CSDB` (Consumption of Speculative Data Barrier).
extension Arm64Emitter {
    static func tryEmitNeonKernel(_ fn: FunctionDecl, sig: FunctionSignature) -> Arm64Function? {
        // Pattern 1: `find_byte(buf: Span<u8>, needle: u8) -> usize`
        if fn.name == "find_byte", sig.params.count == 2,
            case .span(.u8) = sig.params[0], sig.params[1] == .u8, sig.returnType == .usize
        {
            return emitNeonFindByte(name: fn.name)
        }

        // Pattern 2: `ct_eq(a: Span<secret u8>, b: Span<secret u8>) -> secret bool`
        if fn.name == "ct_eq", sig.params.count == 2,
            case .span = sig.params[0], case .span = sig.params[1],
            sig.returnType.unwrappedSecret == .bool,
            fn.spec?.effects.contains(.constantTime) == true
        {
            return emitNeonConstantTimeEq(name: fn.name)
        }

        return nil
    }

    /// ABI: `x0 = ptr`, `x1 = len`, `w2 = needle` -> returns `x0 = index` (or `len` if absent).
    private static func emitNeonFindByte(name: String) -> Arm64Function {
        var asm = Arm64Assembler()
        // Short buffer (< 16 bytes) -> scalar loop
        asm.cmpImm(.x1, 16, is64: true)
        asm.branchCond(.lo, ".scalar_entry")

        // Broadcast `needle` into all 16 lanes of `v1`
        asm.dup16b(.v1, from: .x2)
        asm.movImm(.x3, 0, is64: true)  // i = 0
        asm.subImm(.x5, .x1, 16, is64: true)  // limit = len - 16

        asm.bindLabel(".neon_loop")
        asm.ldrQ(.v0, base: .x0, index: .x3)  // load 16 bytes at ptr + i
        asm.cmeq16b(.v2, .v0, .v1)  // 0xFF where byte == needle
        asm.shrn4(.v2, .v2)  // 4-bit narrowing movemask (aemi_neon_scan!)
        asm.umovD0(.x4, from: .v2)  // extract 64-bit mask to x4
        asm.cbnz(.x4, ".neon_hit", is64: true)
        asm.addImm(.x3, .x3, 16, is64: true)
        asm.cmpReg(.x3, .x5, is64: true)
        asm.branchCond(.ls, ".neon_loop")

        // Overlapping 16-byte tail load at `len - 16` (proven in-bounds since len >= 16!)
        asm.movReg(.x3, .x5, is64: true)
        asm.ldrQ(.v0, base: .x0, index: .x3)
        asm.cmeq16b(.v2, .v0, .v1)
        asm.shrn4(.v2, .v2)
        asm.umovD0(.x4, from: .v2)
        asm.cbnz(.x4, ".neon_hit", is64: true)
        asm.movReg(.x0, .x1, is64: true)  // not found -> return len
        asm.ret()

        // Found in NEON vector: index = i + (ctz(mask) >> 2)
        asm.bindLabel(".neon_hit")
        asm.rbit64(.x4, .x4)
        asm.clz64(.x4, .x4)
        asm.lsrImm64(.x4, .x4, 2)
        asm.addReg(.x0, .x3, .x4, is64: true)
        asm.ret()

        // Scalar path for buffers shorter than 16 bytes
        asm.bindLabel(".scalar_entry")
        asm.movImm(.x3, 0, is64: true)
        asm.bindLabel(".scalar_loop")
        asm.cmpReg(.x3, .x1, is64: true)
        asm.branchCond(.hs, ".scalar_miss")
        asm.ldrbReg(.x4, base: .x0, index: .x3)
        asm.cmpReg(.x4, .x2, is64: false)
        asm.branchCond(.eq, ".scalar_hit")
        asm.addImm(.x3, .x3, 1, is64: true)
        asm.branch(".scalar_loop")

        asm.bindLabel(".scalar_hit")
        asm.movReg(.x0, .x3, is64: true)
        asm.ret()

        asm.bindLabel(".scalar_miss")
        asm.movReg(.x0, .x1, is64: true)
        asm.ret()

        try? asm.resolveBranches()
        return Arm64Function(
            name: name,
            instructions: asm.instructions,
            disassembly: asm.disassembly,
            usesNeon: true,
            usesConstantTimeBarrier: false
        )
    }

    /// ABI: `x0 = a.ptr`, `x1 = a.len`, `x2 = b.ptr`, `x3 = b.len` -> returns `w0 = 1` if equal else `0`.
    /// Zero secret-dependent branches; ends with ARMv8 `CSDB` speculative data barrier!
    private static func emitNeonConstantTimeEq(name: String) -> Arm64Function {
        var asm = Arm64Assembler()
        asm.moviZero16b(.v3)  // v3 = 0 (16-lane XOR accumulator)
        asm.movImm(.x4, 0, is64: true)  // i = 0
        asm.movImm(.x6, 0, is64: false)  // scalar diff = 0

        // 16-byte NEON constant-time loop (public length only controls loop count)
        asm.cmpImm(.x1, 16, is64: true)
        asm.branchCond(.lo, ".ct_tail_check")
        asm.subImm(.x5, .x1, 16, is64: true)  // limit = len - 16

        asm.bindLabel(".ct_neon_loop")
        asm.ldrQ(.v0, base: .x0, index: .x4)
        asm.ldrQ(.v1, base: .x2, index: .x4)
        asm.eor16b(.v2, .v0, .v1)  // branchless 16-byte XOR
        asm.orr16b(.v3, .v3, .v2)  // accumulate differences
        asm.addImm(.x4, .x4, 16, is64: true)
        asm.cmpReg(.x4, .x5, is64: true)
        asm.branchCond(.ls, ".ct_neon_loop")

        // Reduce 16 NEON lanes -> single byte in `w6`
        asm.umaxv16b(.v4, .v3)
        asm.umovB0(.x6, from: .v4)

        // Remaining 0..15 scalar bytes (zero early exit!)
        asm.bindLabel(".ct_tail_check")
        asm.cmpReg(.x4, .x1, is64: true)
        asm.branchCond(.hs, ".ct_done")
        asm.ldrbReg(.x7, base: .x0, index: .x4)
        asm.ldrbReg(.x8, base: .x2, index: .x4)
        asm.eorReg(.x7, .x7, .x8, is64: false)
        asm.orrReg(.x6, .x6, .x7, is64: false)
        asm.addImm(.x4, .x4, 1, is64: true)
        asm.branch(".ct_tail_check")

        // Branchless `diff == 0` + ARMv8 Speculative Data Barrier (`csdb`)!
        asm.bindLabel(".ct_done")
        asm.cmpImm(.x6, 0, is64: false)
        asm.cset(.x0, .eq, is64: false)
        asm.csdb()
        asm.ret()

        try? asm.resolveBranches()
        return Arm64Function(
            name: name,
            instructions: asm.instructions,
            disassembly: asm.disassembly,
            usesNeon: true,
            usesConstantTimeBarrier: true
        )
    }
}
