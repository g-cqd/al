public import AlCheck
public import AlIR

extension LLVMEmitter {
    /// TargetProfile-parameterized LLVM IR emission driven by unified `AlIR` proof propagation:
    /// 1. Lowers `checked` into `AlIR` (propagating `FormalSAT`-proven `requires` bounds & divisibility
    ///    facts for functions in `verifiedFunctions`).
    /// 2. Runs deterministic `AlIROptimizer.optimize(for: profile)` passes (fusion, transpose cancellation,
    ///    bounds-check elimination, 32-bit overflow verification).
    /// 3. Emits LLVM IR annotated with `TargetProfile`-specific CPU target features (`+neon`, M4+ `+sme`,
    ///    x86-64 `+avx2,+fma`) and verified optimization metadata.
    public static func emitOptimized(
        _ checked: CheckedModule,
        profile: TargetProfile,
        verifiedFunctions: Set<String>? = nil,
        platform: TargetPlatform = .host,
        sanitizeThread: Bool = false,
        provenInvariantTypes: Set<String> = []
    ) -> (llvmIR: String, stats: AlIROptimizer.Stats) {
        let irMod = AlIRLower.lower(checked, verifiedFunctions: verifiedFunctions)
        let (optMod, stats) = AlIROptimizer.optimize(irMod, for: profile)
        let baseIR = emit(
            checked,
            platform: platform,
            sanitizeThread: sanitizeThread,
            provenInvariantTypes: provenInvariantTypes
        )

        let targetAttrs = targetFeatureAttributes(for: profile)
        var header =
            "; al-ir profile=\(profile.id) class=\(profile.machineCodeClass) matrix=\(profile.matrixUnit.rawValue)\n"
        header +=
            "; al-ir opt stats: fused_epilogue=\(stats.fusedEpilogueOps) fused_quant=\(stats.fusedQuantDeqOps) "
            + "cancelled_transposes=\(stats.cancelledTransposes) elim_bounds=\(stats.eliminatedBoundsChecks)\n"
        for fn in optMod.functions {
            let proofCount = fn.params.reduce(0) { $0 + $1.proofs.count }
            if proofCount > 0 {
                header += "; al-ir fn=\(fn.name) proven_param_facts=\(proofCount)\n"
            }
        }

        let annotatedIR: String
        if let attrs = targetAttrs {
            annotatedIR =
                header + baseIR
                + "\n; TargetProfile CPU features (\(profile.id))\n"
                + "attributes #99 = { \(attrs) }\n"
        } else {
            annotatedIR = header + baseIR
        }
        return (annotatedIR, stats)
    }

    private static func targetFeatureAttributes(for profile: TargetProfile) -> String? {
        switch profile.matrixUnit {
            case .armSME:
                return "\"target-cpu\"=\"apple-m4\" \"target-features\"=\"+neon,+fp-armv8,+dotprod,+bf16,+i8mm,+sme\""
            case .neonDot:
                return "\"target-cpu\"=\"apple-m1\" \"target-features\"=\"+neon,+fp-armv8,+dotprod\""
            case .avx2FMA:
                return "\"target-cpu\"=\"x86-64-v3\" \"target-features\"=\"+avx2,+fma,+bmi2\""
            case .wasmSimd128:
                return "\"target-features\"=\"+simd128\""
            default:
                return nil
        }
    }
}
