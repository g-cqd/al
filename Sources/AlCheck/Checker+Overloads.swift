internal import AlParse

extension Checker {
    struct OverloadCandidate {
        let baseName: String
        let mangledName: String
        let nonSelfParams: [ParamDecl]
        let returnTypeName: String?
    }

    struct OverloadTable {
        var candidates: [String: [OverloadCandidate]] = [:]
        var structFields: [String: [FieldDecl]] = [:]
        var enumCases: [String: Set<String>] = [:]
        var staticMethods: [String: Set<String>] = [:]
        var fnReturnTypeNames: [String: String] = [:]
    }

    /// Resolves label/arity/type-overloaded functions & methods, fills omitted default parameters
    /// and struct field defaults, and lowers contextual `.member` shorthands before checking/verification/emission.
    static func normalizeOverloadsAndDefaults(_ module: ModuleFile) -> ModuleFile {
        var table = OverloadTable()
        var groups: [String: [FunctionDecl]] = [:]

        for decl in module.declarations {
            collectOverloadGroup(decl, table: &table, groups: &groups)
        }

        var mangledByGroupAndIndex: [String: [String]] = [:]
        for (key, fns) in groups {
            let names = assignMangledNames(overloads: fns)
            mangledByGroupAndIndex[key] = names
            var cands: [OverloadCandidate] = []
            for (fn, mangled) in zip(fns, names) {
                let nonSelf = fn.params.first?.name == "self" ? Array(fn.params.dropFirst()) : fn.params
                let retName = fn.returnType.flatMap(overloadTypeBaseName)
                cands.append(
                    OverloadCandidate(
                        baseName: fn.name,
                        mangledName: mangled,
                        nonSelfParams: nonSelf,
                        returnTypeName: retName
                    )
                )
                if let retName {
                    let dotPrefix = key.contains(".") ? "\(key.split(separator: ".").first ?? "")." : ""
                    table.fnReturnTypeNames["\(dotPrefix)\(mangled)"] = retName
                    if fns.count == 1 { table.fnReturnTypeNames[key] = retName }
                }
            }
            table.candidates[key] = cands
        }

        var groupCursors: [String: Int] = [:]
        let newDecls = module.declarations.map {
            rewriteOverloadDecl($0, table: table, mangledMap: mangledByGroupAndIndex, cursors: &groupCursors)
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: newDecls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex
        )
    }

    private static func collectOverloadGroup(
        _ decl: Decl,
        table: inout OverloadTable,
        groups: inout [String: [FunctionDecl]]
    ) {
        switch decl {
            case .function(let fn):
                groups[fn.name, default: []].append(fn)
            case .structDecl(let sd):
                table.structFields[sd.name] = sd.fields
                for m in sd.methods {
                    groups["\(sd.name).\(m.name)", default: []].append(m)
                    if m.params.first?.name != "self" {
                        table.staticMethods[sd.name, default: []].insert(m.name)
                    }
                }
            case .extendDecl(let ed):
                for m in ed.methods {
                    groups["\(ed.targetTypeName).\(m.name)", default: []].append(m)
                    if m.params.first?.name != "self" {
                        table.staticMethods[ed.targetTypeName, default: []].insert(m.name)
                    }
                }
            case .enumDecl(let ed):
                table.enumCases[ed.name] = Set(ed.cases.map(\.name))
                for m in ed.methods {
                    groups["\(ed.name).\(m.name)", default: []].append(m)
                }
            default:
                break
        }
    }

    private static func assignMangledNames(overloads: [FunctionDecl]) -> [String] {
        guard overloads.count > 1 else { return overloads.map(\.name) }
        var labelNames: [String] = []
        var counts: [String: Int] = [:]
        for fn in overloads {
            let nonSelf = fn.params.first?.name == "self" ? Array(fn.params.dropFirst()) : fn.params
            let labelSig = nonSelf.map { $0.externalLabel == "_" ? "x" : ($0.externalLabel ?? $0.name) }
            let cand = "\(fn.name)__ov\(nonSelf.count)_\(labelSig.joined(separator: "_"))"
            labelNames.append(cand)
            counts[cand, default: 0] += 1
        }
        return zip(overloads, labelNames)
            .map { fn, cand in
                guard (counts[cand] ?? 0) > 1 else { return cand }
                let nonSelf = fn.params.first?.name == "self" ? Array(fn.params.dropFirst()) : fn.params
                let typeSig = nonSelf.map { overloadTypeBaseName($0.type) ?? "t" }.joined(separator: "_")
                return "\(cand)__\(typeSig)"
            }
    }

    static func overloadTypeBaseName(_ ty: TypeExpr) -> String? {
        switch ty {
            case .named(let n, _): return n
            case .secret(let inner), .optional(let inner), .linear(let inner): return overloadTypeBaseName(inner)
            case .fnType, .comptimeFun: return "Fn"
            case .intConstant(let v): return "\(v)"
        }
    }

    static func selectOverload(
        candidates: [OverloadCandidate],
        args: [CallArg],
        ctx: OverloadRewriteCtx
    ) -> (candidate: OverloadCandidate, filledArgs: [CallArg])? {
        let isOverloaded = candidates.count > 1
        var best: (candidate: OverloadCandidate, filledArgs: [CallArg], score: Int)?
        for cand in candidates {
            guard
                let (filled, score) = matchOverloadCandidate(
                    cand,
                    args: args,
                    strictLabels: isOverloaded,
                    ctx: ctx
                )
            else { continue }
            if best == nil || score > best!.score {
                best = (cand, filled, score)
            }
        }
        return best.map { ($0.candidate, $0.filledArgs) }
    }

    private static func matchOverloadCandidate(
        _ cand: OverloadCandidate,
        args: [CallArg],
        strictLabels: Bool,
        ctx: OverloadRewriteCtx
    ) -> ([CallArg], Int)? {
        var argIdx = 0
        var filled: [CallArg] = []
        var score = 0
        for p in cand.nonSelfParams {
            let expectedLabel: String? = p.externalLabel == "_" ? nil : (p.externalLabel ?? p.name)
            if argIdx < args.count {
                let arg = args[argIdx]
                let labelMatches: Bool =
                    if expectedLabel == nil {
                        arg.label == nil
                    } else if arg.label == expectedLabel {
                        true
                    } else {
                        !strictLabels && arg.label == nil
                    }
                if labelMatches {
                    let rVal = rewriteOverloadExpr(arg.value, ctx: ctx, expectedType: p.type)
                    filled.append(CallArg(label: arg.label, value: rVal))
                    if arg.label == expectedLabel { score += 4 }
                    if let argTy = inferOverloadTypeName(rVal, ctx: ctx),
                        let pTy = overloadTypeBaseName(p.type), argTy == pTy
                    {
                        score += 8
                    }
                    argIdx += 1
                    continue
                }
            }
            if let defVal = p.defaultValue {
                let rDef = rewriteOverloadExpr(defVal, ctx: ctx, expectedType: p.type)
                filled.append(CallArg(label: expectedLabel, value: rDef))
                score += 1
                continue
            }
            return nil
        }
        guard argIdx == args.count else { return nil }
        return (filled, score)
    }
}
