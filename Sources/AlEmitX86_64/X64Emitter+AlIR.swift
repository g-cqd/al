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
}
