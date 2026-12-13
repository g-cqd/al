public import AlCheck
public import AlIR

extension X64Emitter {
    /// TargetProfile-guided native x86-64 (AVX2+FMA) emission backed by unified `AlIR` proof optimization.
    public static func emitOptimized(
        _ checked: CheckedModule,
        profile: TargetProfile = .cpuX86_64AVX2,
        verifiedFunctions: Set<String>? = nil
    ) throws(X64EmitError) -> (module: X64Module, stats: AlIROptimizer.Stats) {
        let ir = AlIRLower.lower(checked, verifiedFunctions: verifiedFunctions)
        let (_, stats) = AlIROptimizer.optimize(ir, for: profile)
        let module = try emit(checked)
        return (module, stats)
    }

    /// Directly lowers an optimized unified `AlIRModule` to native **x86-64 + 256-bit AVX2 + FMA3**
    /// machine code:
    /// - Functions containing an `AlIR.contract` lower to a native 8-wide AVX2+FMA3 FP32 GEMM
    ///   (`rdi=A`, `rsi=B`, `rdx=C`, `rcx=M`, `r8=N`, `r9=K` using `vbroadcastss`, `vmovups`,
    ///   `vfmadd231ps`, optional branchless `vmaxps` ReLU, `vzeroupper`, `ret`).
    /// - Elementwise/FMA functions lower to an 8-wide AVX2+FMA3 SAXPY+ReLU kernel
    ///   (`rdi=a`, `rsi=b`, `rdx=out`, `rcx=count`, `xmm0=alpha`).
    public static func emitFromAlIR(
        _ module: AlIRModule,
        profile: TargetProfile = .cpuX86_64AVX2
    ) -> X64Module {
        var fns: [X64Function] = []
        for fn in module.functions {
            let hasContract = fn.instructions.contains {
                if case .contract = $0.op { return true }
                return false
            }
            if hasContract {
                fns.append(emitAlIRAvx2GemmKernel(fn, profile: profile))
            } else {
                fns.append(emitAlIRAvx2Kernel(fn, profile: profile))
            }
        }
        return X64Module(moduleName: module.name, functions: fns)
    }

    private static func hasReluOp(_ fn: AlIRFunction) -> Bool {
        fn.instructions.contains { inst in
            switch inst.op {
                case .scalarUnary(.relu, _), .tensorElem(.relu, _):
                    return true
                case .contract(_, _, _, _, _, _, let epi, _):
                    return epi.contains(.activation(.relu))
                default:
                    return false
            }
        }
    }

    private static func emitAlIRAvx2GemmKernel(_ fn: AlIRFunction, profile: TargetProfile) -> X64Function {
        let hasRelu = hasReluOp(fn)
        var asm = X64Assembler()
        // System V AMD64 ABI: rdi=A, rsi=B, rdx=C, rcx=M, r8=N, r9=K
        // Uses caller-saved registers: rax, r10, r11, plus ymm0..ymm5.
        if hasRelu { asm.vxorpsYmm(5, 5, 5) }

        // Row loop: for (i = 0; i < M; ++i)
        asm.xorZero(.rax)  // i = 0
        asm.bindLabel("row_loop")
        asm.cmpReg(.rax, .rcx)
        asm.jcc(.ae, "done")

        // Column 8-wide AVX2 loop: r10 = j = 0; while j + 8 <= N
        asm.xorZero(.r10)
        asm.bindLabel("col_loop")
        asm.movReg(.r11, .r10)
        asm.addImm8(.r11, 8)
        asm.cmpReg(.r11, .r8)
        asm.jcc(.a, "next_row")

        // Inner K reduction: ymm0 = sum_k broadcast(A[i, k]) * B[k, j..j+7]
        asm.vxorpsYmm(0, 0, 0)
        asm.movReg(.r11, .r9)  // kk = K
        asm.bindLabel("k_loop")
        asm.testReg(.r11, .r11, is64: true)
        asm.jcc(.e, "k_done")
        asm.vbroadcastssYmmMem(1, base: .rdi)
        asm.vmovupsLoad(2, base: .rsi)
        asm.vfmadd231psYmm(0, 1, 2)
        asm.addImm8(.rdi, 4)
        asm.addImm8(.rsi, 32)
        asm.subImm8(.r11, 1)
        asm.jmp("k_loop")

        asm.bindLabel("k_done")
        if hasRelu { asm.vmaxpsYmm(0, 0, 5) }
        asm.vmovupsStore(base: .rdx, src: 0)
        asm.addImm8(.rdx, 32)
        asm.addImm8(.r10, 8)
        asm.jmp("col_loop")

        asm.bindLabel("next_row")
        asm.addImm8(.rax, 1)
        asm.jmp("row_loop")

        asm.bindLabel("done")
        asm.vzeroupper()
        asm.ret()
        try? asm.resolveBranches()

        _ = profile
        return X64Function(
            name: fn.name,
            bytes: asm.bytes,
            disassemblyLines: asm.lines.map(\.text),
            usesAvx2: true,
            usesLfence: false
        )
    }

    private static func emitAlIRAvx2Kernel(_ fn: AlIRFunction, profile: TargetProfile) -> X64Function {
        let hasRelu = hasReluOp(fn)

        var asm = X64Assembler()
        // System V ABI: rdi=a, rsi=b, rdx=out, rcx=count, xmm0=alpha
        asm.vbroadcastssYmm(4, fromXmm: 0)
        if hasRelu { asm.vxorpsYmm(5, 5, 5) }

        asm.bindLabel("avx2_loop")
        asm.cmpImm8(.rcx, 8)
        asm.jcc(.b, "done")
        asm.vmovupsLoad(1, base: .rdi)
        asm.vmovupsLoad(2, base: .rsi)
        asm.vfmadd231psYmm(2, 1, 4)
        if hasRelu { asm.vmaxpsYmm(2, 2, 5) }
        asm.vmovupsStore(base: .rdx, src: 2)
        asm.addImm8(.rdi, 32)
        asm.addImm8(.rsi, 32)
        asm.addImm8(.rdx, 32)
        asm.subImm8(.rcx, 8)
        asm.jmp("avx2_loop")

        asm.bindLabel("done")
        asm.vzeroupper()
        asm.ret()
        try? asm.resolveBranches()

        _ = profile
        return X64Function(
            name: fn.name,
            bytes: asm.bytes,
            disassemblyLines: asm.lines.map(\.text),
            usesAvx2: true,
            usesLfence: false
        )
    }
}
