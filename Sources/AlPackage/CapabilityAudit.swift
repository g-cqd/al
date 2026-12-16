public import AlCheck
public import AlParse

/// Enforces `al.toml` dependency capability sandboxing (`allow_effects` and `min_policy`)
/// across the root module AND every transitively imported submodule.
///
/// Prevents supply-chain authority escalation: if a dependency (or any submodule it `use`s)
/// attempts to use `io<NetCap>`, `unsafe`, `UnsafeRawBuffer`, `native fun`, or drop below `min_policy`
/// without explicit manifest approval, the build and `pkg check` fail!
public enum CapabilityAudit {
    public static func audit(
        module: ModuleFile,
        importedModules: [ModuleLoader.ImportedModule] = [],
        against spec: DependencySpec
    ) -> [String] {
        var violations: [String] = []
        auditSingleModule(module, label: nil, isStdlib: false, against: spec, into: &violations)

        for entry in importedModules {
            let sub = entry.module
            let modName = sub.name.joined(separator: ".")
            // Security (RT-10 C-1): NEVER trust `sub.name` (`mod al.std.*`) — only trust filesystem provenance!
            if !entry.isTrustedStdlib && sub.name.count >= 2 && sub.name[0] == "al" && sub.name[1] == "std" {
                violations.append(
                    "dependency '\(spec.name)' imported submodule '\(modName)' spoofs reserved 'al.std.*' namespace"
                )
            }
            auditSingleModule(
                sub,
                label: modName,
                isStdlib: entry.isTrustedStdlib,
                against: spec,
                into: &violations
            )
        }
        return violations
    }

    private static func auditSingleModule(
        _ module: ModuleFile,
        label: String?,
        isStdlib: Bool,
        against spec: DependencySpec,
        into violations: inout [String]
    ) {
        let allowsUnsafe = spec.allowedEffects.contains("unsafe")
        let allowsFFI = spec.allowedEffects.contains("ffi")
        let scope = label.map { " (via imported module '\($0)')" } ?? ""
        if !isStdlib && module.policy < spec.minPolicy {
            violations.append(
                "dependency '\(spec.name)'\(scope) has policy '\(module.policy)', below required min_policy '\(spec.minPolicy)'"
            )
        }

        for fn in allFunctions(in: module) {
            if !AlPackageContracts.dependencyNativeAllowed(
                declaresNative: fn.isNative,
                allowsUnsafe: allowsUnsafe,
                allowsFFI: allowsFFI
            ) {
                violations.append(
                    "dependency '\(spec.name)'\(scope) declares 'native fun \(fn.name)' without 'unsafe' or 'ffi' in allow_effects (allowed: \(spec.allowedEffects.sorted()))"
                )
            }
            if !isStdlib && !allowsUnsafe && bodyUsesRawPrimitive(fn.body) {
                violations.append(
                    "dependency '\(spec.name)'\(scope) function '\(fn.name)' uses unsafe raw primitive 'UnsafeRawBuffer' or mapped memory without 'unsafe' in allow_effects (allowed: \(spec.allowedEffects.sorted()))"
                )
            }
            guard let effects = fn.spec?.effects else { continue }
            for eff in effects {
                let effLabel = effectLabel(eff)
                if effLabel == "total" || effLabel == "no_alloc" || effLabel == "no_recursion"
                    || effLabel == "constant_time"
                {
                    continue
                }
                if !spec.allowedEffects.contains(effLabel) {
                    violations.append(
                        "dependency '\(spec.name)'\(scope) function '\(fn.name)' requests unauthorized effect '\(effLabel)' (allowed: \(spec.allowedEffects.sorted()))"
                    )
                }
            }
        }
    }

    /// Walks EVERY expression variant via `ExprWalker.anyExpr` (including `.arrayLit`, `.slice`, `.dictLit`,
    /// `.stringInterp`, `.contextualInit`, closures, etc.) so `UnsafeRawBuffer` can never be smuggled inside a container literal.
    private static func bodyUsesRawPrimitive(_ block: BlockExpr) -> Bool {
        var found = false
        ExprWalker.visit(block) { expr in
            if found { return }
            switch expr {
                case .member(.ident("UnsafeRawBuffer"), _):
                    found = true
                case .member(.ident("HeapBuf"), let m) where m.hasPrefix("mmap") || m.hasPrefix("munmap"):
                    found = true
                default:
                    break
            }
        }
        return found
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
