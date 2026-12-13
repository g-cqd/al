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

        for decl in module.declarations {
            guard case .function(let fn) = decl, let effects = fn.spec?.effects else { continue }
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
