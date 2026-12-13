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
}
