public import AlParse

/// Enforces `al.toml` dependency capability sandboxing (`allow_effects` and `min_policy`)
/// across the root module AND every transitively imported submodule.
///
/// Prevents supply-chain authority escalation: if a dependency (or any submodule it `use`s)
/// attempts to use `io<NetCap>`, `unsafe`, `RawBuf`, `native fun`, or drop below `min_policy`
/// without explicit manifest approval, the build and `pkg check` fail!
public enum CapabilityAudit {
    public static func audit(
        module: ModuleFile,
        importedModules: [ModuleFile] = [],
        against spec: DependencySpec
    ) -> [String] {
        var violations: [String] = []
        auditSingleModule(module, label: nil, isStdlib: false, against: spec, into: &violations)

        for sub in importedModules {
            let modName = sub.name.joined(separator: ".")
            let isStdlib = sub.name.count >= 2 && sub.name[0] == "al" && sub.name[1] == "std"
            auditSingleModule(sub, label: modName, isStdlib: isStdlib, against: spec, into: &violations)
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
                    "dependency '\(spec.name)'\(scope) function '\(fn.name)' uses unsafe raw primitive 'RawBuf'/'HeapBuf.mmap' without 'unsafe' in allow_effects (allowed: \(spec.allowedEffects.sorted()))"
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

    private static func bodyUsesRawPrimitive(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v), .assign(_, _, let v), .memberAssign(_, _, _, let v):
                    if exprUsesRawPrimitive(v) { return true }
                case .indexAssign(_, let idx, let v):
                    if exprUsesRawPrimitive(idx) || exprUsesRawPrimitive(v) { return true }
                case .expr(let e), .throwStmt(let e):
                    if exprUsesRawPrimitive(e) { return true }
                case .returnStmt(let e?):
                    if exprUsesRawPrimitive(e) { return true }
                case .forRange(let l):
                    if exprUsesRawPrimitive(l.start) || exprUsesRawPrimitive(l.end) || bodyUsesRawPrimitive(l.body) {
                        return true
                    }
                case .forCond(let l):
                    if exprUsesRawPrimitive(l.cond) || bodyUsesRawPrimitive(l.body) { return true }
                case .forIn(let l):
                    if exprUsesRawPrimitive(l.collection) || bodyUsesRawPrimitive(l.body) { return true }
                case .deferStmt(_, let b):
                    if bodyUsesRawPrimitive(b) { return true }
                case .returnStmt(nil), .breakStmt, .continueStmt:
                    break
            }
        }
        return block.trailingExpr.map(exprUsesRawPrimitive) ?? false
    }

    private static func exprUsesRawPrimitive(_ expr: Expr) -> Bool {
        switch expr {
            case .member(.ident("RawBuf"), _):
                return true
            case .member(.ident("HeapBuf"), let m) where m.hasPrefix("mmap") || m.hasPrefix("munmap"):
                return true
            case .call(let callee, _, let args):
                return exprUsesRawPrimitive(callee) || args.contains { exprUsesRawPrimitive($0.value) }
            case .binary(_, let l, let r):
                return exprUsesRawPrimitive(l) || exprUsesRawPrimitive(r)
            case .unary(_, let inner), .cast(let inner, _), .mutExpr(let inner),
                .moveExpr(let inner), .tryExpr(let inner), .awaitExpr(let inner):
                return exprUsesRawPrimitive(inner)
            case .member(let base, _):
                return exprUsesRawPrimitive(base)
            case .index(let base, let idx):
                return exprUsesRawPrimitive(base) || exprUsesRawPrimitive(idx)
            case .ifExpr(let c, let t, let e):
                return exprUsesRawPrimitive(c) || bodyUsesRawPrimitive(t) || (e.map(bodyUsesRawPrimitive) ?? false)
            case .switchExpr(let s, let arms):
                return exprUsesRawPrimitive(s) || arms.contains { bodyUsesRawPrimitive($0.body) }
            case .block(let b):
                return bodyUsesRawPrimitive(b)
            case .doCatch(let b, _, let h):
                return bodyUsesRawPrimitive(b) || bodyUsesRawPrimitive(h)
            case .closure(_, let b):
                return bodyUsesRawPrimitive(b)
            default:
                return false
        }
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
