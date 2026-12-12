internal import AlCheck
internal import AlParse

/// Direct 256-bit x86-64 AVX2 SIMD kernel lowering (`find_byte` & speculative CT `ct_eq`).
extension X64Emitter {
    static func tryEmitAvx2Kernel(_ fn: FunctionDecl, sig: FunctionSignature) -> X64Function? {
        if fn.name == "find_byte", sig.params.count == 2,
            case .span(.u8) = sig.params[0], sig.params[1] == .u8, sig.returnType == .usize
        {
            return emitAvx2FindByte(name: fn.name)
        }
        if fn.name == "ct_eq", sig.params.count == 2,
            case .span = sig.params[0], case .span = sig.params[1],
            sig.returnType.unwrappedSecret == .bool,
            fn.spec?.effects.contains(.constantTime) == true
        {
            return emitAvx2ConstantTimeEq(name: fn.name)
        }
        return nil
    }

    /// System V ABI: `rdi = ptr`, `rsi = len`, `dl = needle` -> `rax = index` (or `len`).
    /// Processes **32 bytes per iteration** with `VPBROADCASTB` + `VMOVDQU` + `VPCMPEQB` + `VPMOVMSKB` + `TZCNT`!
    private static func emitAvx2FindByte(name: String) -> X64Function {
        var asm = X64Assembler()
        asm.cmpImm8(.rsi, 32, is64: true)
        asm.jcc(.b, ".scalar_entry")

        asm.vmovdFromReg(1, .rdx)  // xmm1 = needle
        asm.vpbroadcastbYmm(1, fromXmm: 1)  // ymm1 = 32x needle
        asm.xorZero(.r8)  // i = 0
        asm.movReg(.r9, .rsi, is64: true)
        asm.subImm8(.r9, 32, is64: true)  // limit = len - 32

        asm.bindLabel(".avx2_loop")
        asm.vmovdquLoadIndexed(0, base: .rdi, index: .r8)
        asm.vpcmpeqbYmm(2, 0, 1)
        asm.vpmovmskb(.rax, ymm: 2)
        asm.testReg(.rax, .rax, is64: false)
        asm.jcc(.ne, ".avx2_hit")
        asm.addImm8(.r8, 32, is64: true)
        asm.cmpReg(.r8, .r9, is64: true)
        asm.jcc(.be, ".avx2_loop")

        // Overlapping 32-byte tail load at `len - 32`
        asm.movReg(.r8, .r9, is64: true)
        asm.vmovdquLoadIndexed(0, base: .rdi, index: .r8)
        asm.vpcmpeqbYmm(2, 0, 1)
        asm.vpmovmskb(.rax, ymm: 2)
        asm.testReg(.rax, .rax, is64: false)
        asm.jcc(.ne, ".avx2_hit")
        asm.vzeroupper()
        asm.movReg(.rax, .rsi, is64: true)
        asm.ret()

        asm.bindLabel(".avx2_hit")
        asm.tzcnt32(.rax, .rax)
        asm.addReg(.rax, .r8, is64: true)
        asm.vzeroupper()
        asm.ret()

        // Scalar path for buffers shorter than 32 bytes
        asm.bindLabel(".scalar_entry")
        asm.xorZero(.r8)
        asm.bindLabel(".scalar_loop")
        asm.cmpReg(.r8, .rsi, is64: true)
        asm.jcc(.ae, ".scalar_miss")
        asm.movzxByteIndexed(.r9, base: .rdi, index: .r8)
        asm.cmpReg(.r9, .rdx, is64: false)
        asm.jcc(.e, ".scalar_hit")
        asm.addImm8(.r8, 1, is64: true)
        asm.jmp(".scalar_loop")

        asm.bindLabel(".scalar_hit")
        asm.movReg(.rax, .r8, is64: true)
        asm.ret()

        asm.bindLabel(".scalar_miss")
        asm.movReg(.rax, .rsi, is64: true)
        asm.ret()

        try? asm.resolveBranches()
        return buildFunction(name: name, asm: asm, usesAvx2: true, usesLfence: false)
    }

    /// System V ABI: `rdi = a.ptr`, `rsi = a.len`, `rdx = b.ptr`, `rcx = b.len` -> `eax = 1` if eq else `0`.
    /// Processes **32 bytes/iter** branchless with `VPXOR` + `VPOR` + `VPTEST` + `VZEROUPPER` + `SETE` + `LFENCE`!
    private static func emitAvx2ConstantTimeEq(name: String) -> X64Function {
        var asm = X64Assembler()
        asm.vpxorYmm(3, 3, 3)  // ymm3 = 0
        asm.xorZero(.r8)  // i = 0
        asm.xorZero(.r11)  // scalar diff = 0

        asm.cmpImm8(.rsi, 32, is64: true)
        asm.jcc(.b, ".ct_tail_loop")
        asm.movReg(.rcx, .rsi, is64: true)
        asm.subImm8(.rcx, 32, is64: true)

        asm.bindLabel(".ct_avx2_loop")
        asm.vmovdquLoadIndexed(0, base: .rdi, index: .r8)
        asm.vmovdquLoadIndexed(1, base: .rdx, index: .r8)
        asm.vpxorYmm(2, 0, 1)
        asm.vporYmm(3, 3, 2)
        asm.addImm8(.r8, 32, is64: true)
        asm.cmpReg(.r8, .rcx, is64: true)
        asm.jcc(.be, ".ct_avx2_loop")

        // Fold 256-bit `ymm3` into `r11d` branchlessly (`vptest` sets ZF=1 iff ymm3 == 0)
        asm.vptestYmm(3, 3)
        asm.setccAl(.ne)  // eax = 1 if any byte differed, else 0
        asm.orReg(.r11, .rax, is64: false)

        // Scalar tail (zero early exit!)
        asm.bindLabel(".ct_tail_loop")
        asm.cmpReg(.r8, .rsi, is64: true)
        asm.jcc(.ae, ".ct_done")
        asm.movzxByteIndexed(.r9, base: .rdi, index: .r8)
        asm.movzxByteIndexed(.r10, base: .rdx, index: .r8)
        asm.xorReg(.r9, .r10, is64: false)
        asm.orReg(.r11, .r9, is64: false)
        asm.addImm8(.r8, 1, is64: true)
        asm.jmp(".ct_tail_loop")

        asm.bindLabel(".ct_done")
        asm.vzeroupper()
        asm.testReg(.r11, .r11, is64: false)
        asm.setccAl(.e)  // eax = 1 iff diff == 0
        asm.lfence()  // speculative execution barrier!
        asm.ret()

        try? asm.resolveBranches()
        return buildFunction(name: name, asm: asm, usesAvx2: true, usesLfence: true)
    }
}
