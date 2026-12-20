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
            let isTargetFamily =
                fns.count > 1 && fns.allSatisfy { $0.target != nil }
                && Set(fns.compactMap(\.target)).count == fns.count
            for (fn, mangled) in zip(fns, names) {
                if isTargetFamily && fn.target != .scalar { continue }
                let nonSelf = fn.params.first?.name == "self" ? Array(fn.params.dropFirst()) : fn.params
                let retName = fn.returnType.flatMap(overloadTypeBaseName)
                cands.append(
                    OverloadCandidate(
                        baseName: fn.name,
                        mangledName: isTargetFamily ? fn.name : mangled,
                        nonSelfParams: nonSelf,
                        returnTypeName: retName
                    )
                )
                if let retName {
                    let dotPrefix = key.contains(".") ? "\(key.split(separator: ".").first ?? "")." : ""
                    table.fnReturnTypeNames["\(dotPrefix)\(mangled)"] = retName
                    if fns.count == 1 || isTargetFamily { table.fnReturnTypeNames[key] = retName }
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
            syntax: module.syntax.map { overloadAliases($0, mangled: mangledByGroupAndIndex) },
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    /// Points each mangled overload name at its own declaration: the i-th overload of a group is the i-th
    /// declaration of that name in source order (imported overloads have no node in this file).
    private static func overloadAliases(_ syntax: AlSyntaxTable, mangled: [String: [String]]) -> AlSyntaxTable {
        var aliases: [String: NodeID] = [:]
        for (key, names) in mangled where names.count > 1 {
            let nodes = syntax.declOccurrences[key] ?? []
            guard nodes.count == names.count else { continue }
            let owner = key.split(separator: ".", maxSplits: 1).count == 2 ? "\(key.split(separator: ".")[0])." : ""
            for (name, node) in zip(names, nodes) { aliases["\(owner)\(name)"] = node }
        }
        return aliases.isEmpty ? syntax : syntax.addingDeclAliases(aliases)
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
                    if m.params.first?.name != "self" {
                        table.staticMethods[ed.name, default: []].insert(m.name)
                    }
                }
            default:
                break
        }
    }

    private static func assignMangledNames(overloads: [FunctionDecl]) -> [String] {
        guard overloads.count > 1 else { return overloads.map(\.name) }
        // Dual-body target specializations (`target(scalar)` + `target(neon|avx2|...)`) sharing identical
        // signatures mangle cleanly to `<name>__target_<arch>` while keeping `<name>` as the runtime dispatcher!
        let explicitTargets = overloads.compactMap(\.target)
        if explicitTargets.count == overloads.count, Set(explicitTargets).count == overloads.count {
            return zip(overloads, explicitTargets).map { fn, target in "\(fn.name)__target_\(target.rawValue)" }
        }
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
            case .tuple(let es): return canonicalTupleStructName(es)
            case .secret(let inner), .untrusted(let inner), .optional(let inner), .linear(let inner):
                return overloadTypeBaseName(inner)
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
            if best.map({ score > $0.score }) ?? true {
                best = (cand, filled, score)
            }
        }
        return best.map { ($0.candidate, $0.filledArgs) }
    }

    private static func isClosureLike(_ expr: Expr) -> Bool {
        switch expr {
            case .block, .closure: return true
            default: return false
        }
    }

    private static func isFnTypeExpr(_ ty: TypeExpr) -> Bool {
        switch ty {
            case .fnType, .comptimeFun: return true
            default: return false
        }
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
                let closureMismatch = isClosureLike(arg.value) && !isFnTypeExpr(p.type)
                let labelMatches: Bool =
                    if closureMismatch {
                        false
                    } else if expectedLabel == nil {
                        arg.label == nil
                    } else if arg.label == expectedLabel {
                        true
                    } else if isClosureLike(arg.value) && isFnTypeExpr(p.type) && arg.label == nil {
                        true
                    } else {
                        !strictLabels && arg.label == nil
                    }
                if labelMatches {
                    let rVal = rewriteOverloadExpr(arg.value, ctx: ctx, expectedType: p.type)
                    filled.append(CallArg(label: arg.label, mode: arg.mode, value: rVal, isSpread: arg.isSpread))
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
                filled.append(CallArg(label: expectedLabel, mode: .borrow, value: rDef))
                score += 1
                continue
            }
            return nil
        }
        guard argIdx == args.count else { return nil }
        return (filled, score)
    }

    static func inferOverloadTypeName(_ expr: Expr, ctx: OverloadRewriteCtx) -> String? {
        switch expr {
            case .ident(let n): return ctx.env[n]
            case .floatLit: return "f32"
            case .intLit, .bigIntLit: return "i32"
            case .boolLit: return "bool"
            case .stringLit: return "Str"
            case .member(.ident(let base), let field):
                if ctx.table.enumCases[base]?.contains(field) == true { return base }
                if let owner = ctx.env[base] {
                    if let f = ctx.table.structFields[owner]?.first(where: { $0.name == field }) {
                        return overloadTypeBaseName(f.type)
                    }
                    return ctx.table.fnReturnTypeNames["\(owner).__get_\(field)"]
                }
                return nil
            case .call(.ident(let name), _, _):
                if ctx.table.structFields[name] != nil { return name }
                if let enc = ctx.enclosingType, let rt = ctx.table.fnReturnTypeNames["\(enc).\(name)"] { return rt }
                return ctx.table.fnReturnTypeNames[name]
            case .call(.member(let baseExpr, let methodName), _, _):
                if case .ident(let bName) = baseExpr {
                    if ctx.table.enumCases[bName]?.contains(methodName) == true { return bName }
                    if let owner = ctx.env[bName], let rt = ctx.table.fnReturnTypeNames["\(owner).\(methodName)"] {
                        return rt
                    }
                    return ctx.table.fnReturnTypeNames["\(bName).\(methodName)"]
                }
                if let recv = inferOverloadTypeName(baseExpr, ctx: ctx) {
                    return ctx.table.fnReturnTypeNames["\(recv).\(methodName)"]
                }
                return nil
            case .tryExpr(let inner), .tryPropagate(let inner), .awaitExpr(let inner),
                .moveExpr(let inner), .mutExpr(let inner):
                return inferOverloadTypeName(inner, ctx: ctx)
            default:
                return nil
        }
    }

    /// `Dictionary<u64, u64>.init(...)`: the overloads of a static call on a generic type are declared on its
    /// template.
    static func genericTemplateKey(_ base: Expr, _ method: String, ctx: OverloadRewriteCtx) -> String? {
        guard case .genericType(let typeName, _) = base, ctx.table.candidates["\(typeName).\(method)"] != nil else {
            return nil
        }
        return "\(typeName).\(method)"
    }
}
