public import AlParse

/// Enforces `al.toml` dependency capability sandboxing (`allow_effects` and `min_policy`).
///
/// Prevents supply-chain authority escalation: if a dependency attempts to use `io<NetCap>`,
/// `unsafe`, or drop below `min_policy` without explicit manifest approval, the build fails!
public enum CapabilityAudit {
    public static func audit(module: ModuleFile, against spec: DependencySpec) -> [String] {
        var violations: [String] = []
        if module.policy < spec.minPolicy {
            violations.append(
                "dependency '\(spec.name)' has policy '\(module.policy)', below required min_policy '\(spec.minPolicy)'"
            )
        }

        for fn in allFunctions(in: module) {
            let allowsUnsafe = spec.allowedEffects.contains("unsafe")
            let allowsFFI = spec.allowedEffects.contains("ffi")
            if !AlPackageContracts.dependencyNativeAllowed(
                declaresNative: fn.isNative,
                allowsUnsafe: allowsUnsafe,
                allowsFFI: allowsFFI
            ) {
                violations.append(
                    "dependency '\(spec.name)' declares 'native fun \(fn.name)' without 'unsafe' or 'ffi' in allow_effects (allowed: \(spec.allowedEffects.sorted()))"
                )
            }
            guard let effects = fn.spec?.effects else { continue }
            for eff in effects {
                let label = effectLabel(eff)
                if label == "total" || label == "no_alloc" || label == "no_recursion" || label == "constant_time" {
                    continue
                }
                if !spec.allowedEffects.contains(label) {
                    violations.append(
                        "dependency '\(spec.name)' function '\(fn.name)' requests unauthorized effect '\(label)' (allowed: \(spec.allowedEffects.sorted()))"
                    )
                }
            }
        }
        return violations
    }

    private static func allFunctions(in module: ModuleFile) -> [FunctionDecl] {
        var fns: [FunctionDecl] = []
        for decl in module.declarations {
            switch decl {
                case .function(let fn): fns.append(fn)
                case .structDecl(let s): fns.append(contentsOf: s.methods)
                case .enumDecl(let e): fns.append(contentsOf: e.methods)
                case .actorDecl(let a): fns.append(contentsOf: a.methods)
                case .extendDecl(let x): fns.append(contentsOf: x.methods)
                default: break
            }
        }
        return fns
    }

    private static func effectLabel(_ effect: EffectName) -> String {
        switch effect {
            case .total: return "total"
            case .constantTime: return "constant_time"
            case .alloc: return "alloc"
            case .noAlloc: return "no_alloc"
            case .noRecursion: return "no_recursion"
            case .div: return "div"
            case .trap: return "trap"
            case .async: return "async"
            case .unsafe: return "unsafe"
            case .throwsError(let e): return "throws(\(e))"
            case .io(let cap): return "io<\(cap)>"
        }
    }
}
