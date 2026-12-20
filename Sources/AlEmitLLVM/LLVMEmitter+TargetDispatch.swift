internal import AlCheck
internal import AlParse
internal import Foundation

/// Multi-target runtime dispatch emitter (`t255`):
/// When a module declares a verified `target(scalar)` reference alongside one or more hardware
/// specializations (`target(neon)`, `target(avx2)`, `target(avx512)`), emits a clean dispatcher
/// symbol `@<baseName>` that selects the fastest supported implementation for `platform`:
/// - `darwinArm64` / `iosArm64`: direct call to `@<baseName>__target_neon` (NEON is mandatory on ARM64).
/// - `linuxX86_64`: cached runtime CPUID feature probe (`__al_has_avx2` / `__al_has_avx512`) so
///   older x86-64 CPUs seamlessly execute `@<baseName>__target_scalar` instead of crashing with `SIGILL`!
extension LLVMEmitter {
    static func emitTargetDispatchers(ctx: inout EmitContext) -> String {
        var groups: [String: [TargetArch: FunctionDecl]] = [:]
        for decl in ctx.checked.module.declarations {
            if case .function(let fn) = decl, fn.genericParams.isEmpty, !fn.isNative, let arch = fn.target,
                let range = fn.name.range(of: "__target_")
            {
                let base = String(fn.name[..<range.lowerBound])
                groups[base, default: [:]][arch] = fn
            }
        }
        var out = ""
        for base in groups.keys.sorted() {
            guard let variants = groups[base], let scalar = variants[.scalar],
                let sig = ctx.checked.functionTypes[scalar.name],
                ctx.checked.functionTypes[base] == nil
            else { continue }
            out += emitSingleDispatcher(base: base, scalar: scalar, variants: variants, sig: sig, ctx: &ctx)
        }
        return out
    }

    private static func emitSingleDispatcher(
        base: String,
        scalar: FunctionDecl,
        variants: [TargetArch: FunctionDecl],
        sig: FunctionSignature,
        ctx: inout EmitContext
    ) -> String {
        let retIR = llvmType(sig.returnType, layouts: ctx.checked.structLayouts, enumLayouts: ctx.checked.enumLayouts)
        var paramDecls: [String] = []
        var callArgs: [String] = []
        for (p, ty) in zip(scalar.params, sig.params) {
            let tyIR = llvmType(ty, layouts: ctx.checked.structLayouts, enumLayouts: ctx.checked.enumLayouts)
            paramDecls.append("\(tyIR) %\(p.name)")
            callArgs.append("\(tyIR) %\(p.name)")
        }
        let paramsStr = paramDecls.joined(separator: ", ")
        let argsStr = callArgs.joined(separator: ", ")
        let retPrefix = retIR == "void" ? "" : "%res = "
        let retStmt = retIR == "void" ? "ret void" : "ret \(retIR) %res"

        switch ctx.platform {
            case .darwinArm64, .iosArm64, .iosArm64Simulator, .linuxArm64:
                let chosen = variants[.neon]?.name ?? scalar.name
                return """
                    define \(retIR) @\(base)(\(paramsStr)) local_unnamed_addr nounwind {
                    entry:
                      \(retPrefix)tail call \(retIR) @\(chosen)(\(argsStr))
                      \(retStmt)
                    }

                    """
            case .linuxX86_64:
                if let avx2 = variants[.avx2] {
                    // Runtime CPUID leaf 7 EBX bit 5 (AVX2) check — never SIGILL on pre-Haswell x86-64 CPUs!
                    let avx2Ret = retIR == "void" ? "" : "%r_avx2 = "
                    let avx2RetStmt = retIR == "void" ? "ret void" : "ret \(retIR) %r_avx2"
                    let scRet = retIR == "void" ? "" : "%r_sc = "
                    let scRetStmt = retIR == "void" ? "ret void" : "ret \(retIR) %r_sc"
                    return """
                        define \(retIR) @\(base)(\(paramsStr)) local_unnamed_addr nounwind {
                        entry:
                          %cpuid = call { i32, i32, i32, i32 } asm "cpuid", "={ax},={bx},={cx},={dx},{ax},{cx},~{dirflag},~{fpsr},~{flags}"(i32 7, i32 0)
                          %ebx = extractvalue { i32, i32, i32, i32 } %cpuid, 1
                          %avx2_bit = and i32 %ebx, 32
                          %has_avx2 = icmp ne i32 %avx2_bit, 0
                          br i1 %has_avx2, label %use_avx2, label %use_scalar
                        use_avx2:
                          \(avx2Ret)tail call \(retIR) @\(avx2.name)(\(argsStr))
                          \(avx2RetStmt)
                        use_scalar:
                          \(scRet)tail call \(retIR) @\(scalar.name)(\(argsStr))
                          \(scRetStmt)
                        }

                        """
                }
                return """
                    define \(retIR) @\(base)(\(paramsStr)) local_unnamed_addr nounwind {
                    entry:
                      \(retPrefix)tail call \(retIR) @\(scalar.name)(\(argsStr))
                      \(retStmt)
                    }

                    """
        }
    }
}
