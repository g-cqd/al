internal import AlParse

/// Checks that need a generic function's template or its call sites' type arguments, which leave the module once
/// every call is rewritten to its specialization (`collectSpecializedFunctions`).
extension Checker {
    static func genericTemplateDiagnostics(_ module: ModuleFile, templates: [String: FunctionDecl]) -> [CheckDiagnostic]
    {
        var out: [CheckDiagnostic] = []
        let start = min(module.localDeclStartIndex, module.declarations.count)
        let local = module.declarations[start...]
        if module.isSeam {
            for case .function(let fn) in local where fn.isPublic && !fn.genericParams.isEmpty {
                out.append(
                    CheckDiagnostic(
                        message:
                            "public function '\(fn.name)' exported across a 'seam' boundary cannot have open generic parameters",
                        functionName: fn.name
                    )
                )
            }
        }
        var known = DeclarationSafety.builtinTypeNames
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): known.insert(s.name)
                case .enumDecl(let e): known.insert(e.name)
                case .actorDecl(let a): known.insert(a.name)
                case .protocolDecl(let p): known.insert(p.name)
                case .sessionDecl(let s): known.insert(s.name)
                default: break
            }
        }
        let collector = TypeArgumentCollector()
        for decl in local {
            let scope: Set<String> =
                if case .function(let fn) = decl { known.union(fn.genericParams.map(\.name)) } else { known }
            let owner: String =
                switch decl {
                    case .function(let f): f.name
                    case .testDecl(let t): "test \(t.name)"
                    default: "a declaration"
                }
            collector.current = (scope, owner)
            _ = ExprRewriter { expr in
                if case .call(.ident(let name), let gArgs, _) = expr, templates[name] != nil {
                    collector.found.append(
                        contentsOf: gArgs.map { ($0, collector.current.scope, collector.current.owner) }
                    )
                }
                return expr
            }
            .decl(decl)
        }
        for (ty, scope, owner) in collector.found {
            DeclarationSafety.checkType(ty, where: "a type argument in '\(owner)'", scope: scope, into: &out)
        }
        return out
    }
}

private final class TypeArgumentCollector {
    var current: (scope: Set<String>, owner: String) = ([], "")
    var found: [(TypeExpr, Set<String>, String)] = []
}
