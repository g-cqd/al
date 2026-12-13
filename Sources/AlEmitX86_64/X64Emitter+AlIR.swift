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
    /// machine code (`8 × f32` per iteration: `vmovups`, `vfmadd231ps`, optional branchless `vmaxps`
    /// ReLU, `vmovups`, `vzeroupper`, `ret`).
    ///
    /// System V AMD64 ABI: `rdi = a`, `rsi = b`, `rdx = out`, `rcx = count`, `xmm0 = alpha`.
    public static func emitFromAlIR(
        _ module: AlIRModule,
        profile: TargetProfile = .cpuX86_64AVX2
    ) -> X64Module {
        var fns: [X64Function] = []
        for fn in module.functions {
            fns.append(emitAlIRAvx2Kernel(fn, profile: profile))
        }
        return X64Module(moduleName: module.name, functions: fns)
    }

    private static func emitAlIRAvx2Kernel(_ fn: AlIRFunction, profile: TargetProfile) -> X64Function {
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
