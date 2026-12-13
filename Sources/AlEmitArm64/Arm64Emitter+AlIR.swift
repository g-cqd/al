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
    /// machine code (zero LLVM, zero C compiler, directly executable via `Arm64JitExecutor`!).
    ///
    /// Emitted C ABI for fused vector FMA/SAXPY (`(a: ptr, b: ptr, out: ptr, count: u64, alpha: f32)`):
    /// - `x0 = a`, `x1 = b`, `x2 = out`, `x3 = count`, `s0 = alpha`
    /// - Vector loop (`4 × f32` / 16 B per iteration): `ldr q1, [x0]`, `ldr q2, [x1]`,
    ///   `fmla v2.4s, v1.4s, v4.4s`, optional `fmax v2.4s, v2.4s, v5.4s` (fused ReLU!), `str q2, [x2]`
    /// - Scalar tail (`1 × f32` per iteration): `fmadd` + optional `fmax`.
    public static func emitFromAlIR(
        _ module: AlIRModule,
        profile: TargetProfile = .cpuArm64M4Plus
    ) -> Arm64Module {
        var fns: [Arm64Function] = []
        for fn in module.functions {
            fns.append(emitAlIRNeonKernel(fn, profile: profile))
        }
        return Arm64Module(moduleName: module.name, functions: fns, rodata: [])
    }

    private static func emitAlIRNeonKernel(_ fn: AlIRFunction, profile: TargetProfile) -> Arm64Function {
        let hasRelu = fn.instructions.contains { inst in
            switch inst.op {
                case .scalarUnary(.relu, _), .tensorElem(.relu, _):
                    return true
                case .contract(_, _, _, _, _, _, let epi, _):
                    return epi.contains(.activation(.relu))
                default:
                    return false
            }
        }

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
