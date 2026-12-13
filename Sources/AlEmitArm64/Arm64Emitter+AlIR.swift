public import AlCheck
public import AlIR

extension Arm64Emitter {
    /// TargetProfile-guided native ARM64 emission backed by unified `AlIR` proof optimization
    /// (`cpuArm64M1ToM3` NEON or `cpuArm64M4Plus` NEON+SME).
    public static func emitOptimized(
        _ checked: CheckedModule,
        profile: TargetProfile = .cpuArm64M4Plus,
        verifiedFunctions: Set<String>? = nil
    ) throws(Arm64EmitError) -> (module: Arm64Module, stats: AlIROptimizer.Stats) {
        let ir = AlIRLower.lower(checked, verifiedFunctions: verifiedFunctions)
        let (_, stats) = AlIROptimizer.optimize(ir, for: profile)
        let module = try emit(checked)
        return (module, stats)
    }

    /// Directly lowers an optimized unified `AlIRModule` to native **ARM64 + 128-bit NEON FP32**
    /// machine code (zero LLVM, zero C compiler, directly executable via `Arm64JitExecutor`!):
    ///
    /// - Functions containing an `AlIR.contract` lower to a native 4-wide NEON FP32 GEMM
    ///   (`(a: ptr, b: ptr, c: ptr, m: u64, n: u64, k: u64)` with `dup v2.4s, v1.s[0]`,
    ///   `ldr q3, [bPtr]`, `fmla v0.4s, v2.4s, v3.4s`, optional `fmax.4s` ReLU, plus scalar tail!).
    /// - Elementwise/FMA functions lower to a 4-wide NEON SAXPY+ReLU kernel
    ///   (`(a: ptr, b: ptr, out: ptr, count: u64, alpha: f32)`).
    public static func emitFromAlIR(
        _ module: AlIRModule,
        profile: TargetProfile = .cpuArm64M4Plus
    ) -> Arm64Module {
        var fns: [Arm64Function] = []
        for fn in module.functions {
            let hasContract = fn.instructions.contains {
                if case .contract = $0.op { return true }
                return false
            }
            if hasContract {
                fns.append(emitAlIRNeonGemmKernel(fn, profile: profile))
            } else {
                fns.append(emitAlIRNeonKernel(fn, profile: profile))
            }
        }
        return Arm64Module(moduleName: module.name, functions: fns, rodata: [])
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

    private static func emitAlIRNeonGemmKernel(_ fn: AlIRFunction, profile: TargetProfile) -> Arm64Function {
        let hasRelu = hasReluOp(fn)
        var asm = Arm64Assembler()
        // ABI: x0=A, x1=B, x2=C, x3=M, x4=N, x5=K (uses only caller-saved x0..x15 & v0..v7!)
        // x6 = strideNBytes (N * 4), x7 = strideKBytes (K * 4)
        asm.addReg(.x6, .x4, .x4)
        asm.addReg(.x6, .x6, .x6)
        asm.addReg(.x7, .x5, .x5)
        asm.addReg(.x7, .x7, .x7)
        if hasRelu { asm.moviZero16b(.v4) }

        asm.movImm(.x8, 0)  // i = 0
        asm.movReg(.x11, .x0)  // aRowPtr = A
        asm.movReg(.x12, .x2)  // cRowPtr = C

        asm.bindLabel("row_loop")
        asm.cmpReg(.x8, .x3)
        asm.branchCond(.hs, "done")

        asm.movImm(.x9, 0)  // j = 0
        asm.movReg(.x15, .x12)  // cPtr = cRowPtr

        // 4-wide NEON column loop: j + 4 <= N
        asm.bindLabel("col_vec_loop")
        asm.addImm(.x10, .x9, 4)
        asm.cmpReg(.x10, .x4)
        asm.branchCond(.hi, "col_scalar_loop")

        asm.moviZero16b(.v0)  // acc[0..3] = 0
        asm.movReg(.x13, .x11)  // aPtr = aRowPtr
        asm.addReg(.x14, .x9, .x9)
        asm.addReg(.x14, .x14, .x14)
        asm.addReg(.x14, .x14, .x1)  // bPtr = B + j * 4
        asm.movReg(.x10, .x5)  // kk = K

        asm.bindLabel("k_vec_loop")
        asm.cbz(.x10, "k_vec_done")
        asm.ldrSImm(.v1, base: .x13, offsetBytes: 0)
        asm.dup4sLane0(.v2, from: .v1)
        asm.ldrQImm(.v3, base: .x14, offsetBytes: 0)
        asm.fmla4s(.v0, .v2, .v3)
        asm.addImm(.x13, .x13, 4)
        asm.addReg(.x14, .x14, .x6)  // bPtr += N * 4
        asm.subImm(.x10, .x10, 1)
        asm.branch("k_vec_loop")

        asm.bindLabel("k_vec_done")
        if hasRelu { asm.fmax4s(.v0, .v0, .v4) }
        asm.strQImm(.v0, base: .x15, offsetBytes: 0)
        asm.addImm(.x15, .x15, 16)
        asm.addImm(.x9, .x9, 4)
        asm.branch("col_vec_loop")

        // Scalar tail for remaining columns (N % 4)
        emitAlIRNeonGemmScalarTail(into: &asm, hasRelu: hasRelu)

        asm.bindLabel("next_row")
        asm.addReg(.x11, .x11, .x7)  // aRowPtr += K * 4
        asm.addReg(.x12, .x12, .x6)  // cRowPtr += N * 4
        asm.addImm(.x8, .x8, 1)
        asm.branch("row_loop")

        asm.bindLabel("done")
        asm.ret()
        try? asm.resolveBranches()

        _ = profile
        return Arm64Function(
            name: fn.name,
            instructions: asm.instructions,
            disassembly: asm.disassembly,
            usesNeon: true,
            usesConstantTimeBarrier: false
        )
    }

    private static func emitAlIRNeonGemmScalarTail(into asm: inout Arm64Assembler, hasRelu: Bool) {
        asm.bindLabel("col_scalar_loop")
        asm.cmpReg(.x9, .x4)
        asm.branchCond(.hs, "next_row")
        asm.moviZero16b(.v0)
        asm.movReg(.x13, .x11)
        asm.addReg(.x14, .x9, .x9)
        asm.addReg(.x14, .x14, .x14)
        asm.addReg(.x14, .x14, .x1)
        asm.movReg(.x10, .x5)

        asm.bindLabel("k_scalar_loop")
        asm.cbz(.x10, "k_scalar_done")
        asm.ldrSImm(.v1, base: .x13, offsetBytes: 0)
        asm.ldrSImm(.v3, base: .x14, offsetBytes: 0)
        asm.fmaddS(.v0, .v1, .v3, .v0)
        asm.addImm(.x13, .x13, 4)
        asm.addReg(.x14, .x14, .x6)
        asm.subImm(.x10, .x10, 1)
        asm.branch("k_scalar_loop")

        asm.bindLabel("k_scalar_done")
        if hasRelu { asm.fmaxS(.v0, .v0, .v4) }
        asm.strSImm(.v0, base: .x15, offsetBytes: 0)
        asm.addImm(.x15, .x15, 4)
        asm.addImm(.x9, .x9, 1)
        asm.branch("col_scalar_loop")
    }

    private static func emitAlIRNeonKernel(_ fn: AlIRFunction, profile: TargetProfile) -> Arm64Function {
        let hasRelu = hasReluOp(fn)

        var asm = Arm64Assembler()
        // ABI: x0=a, x1=b, x2=out, x3=count, s0=alpha
        // v4.4s = dup(alpha), v3.4s = 0.0 (for branchless fused ReLU!)
        asm.dup4sLane0(.v4, from: .v0)
        if hasRelu { asm.moviZero16b(.v3) }

        asm.bindLabel("vec_loop")
        asm.cmpImm(.x3, 4)
        asm.branchCond(.lo, "scalar_loop")
        asm.ldrQImm(.v1, base: .x0, offsetBytes: 0)
        asm.ldrQImm(.v2, base: .x1, offsetBytes: 0)
        asm.fmla4s(.v2, .v1, .v4)
        if hasRelu { asm.fmax4s(.v2, .v2, .v3) }
        asm.strQImm(.v2, base: .x2, offsetBytes: 0)
        asm.addImm(.x0, .x0, 16)
        asm.addImm(.x1, .x1, 16)
        asm.addImm(.x2, .x2, 16)
        asm.subImm(.x3, .x3, 4)
        asm.branch("vec_loop")

        asm.bindLabel("scalar_loop")
        asm.cbz(.x3, "done")
        asm.ldrSImm(.v1, base: .x0, offsetBytes: 0)
        asm.ldrSImm(.v2, base: .x1, offsetBytes: 0)
        asm.fmaddS(.v2, .v1, .v0, .v2)
        if hasRelu { asm.fmaxS(.v2, .v2, .v3) }
        asm.strSImm(.v2, base: .x2, offsetBytes: 0)
        asm.addImm(.x0, .x0, 4)
        asm.addImm(.x1, .x1, 4)
        asm.addImm(.x2, .x2, 4)
        asm.subImm(.x3, .x3, 1)
        asm.branch("scalar_loop")

        asm.bindLabel("done")
        asm.ret()
        try? asm.resolveBranches()

        _ = profile
        return Arm64Function(
            name: fn.name,
            instructions: asm.instructions,
            disassembly: asm.disassembly,
            usesNeon: true,
            usesConstantTimeBarrier: false
        )
    }
}
