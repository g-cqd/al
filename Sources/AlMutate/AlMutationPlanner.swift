public import AlParse

/// Configuration options controlling `AlMutationPlanner`.
public struct AlPlanOptions: Sendable {
    public let tier: AlMutateTier
    public let domains: Set<AlMutationDomain>
    public let allowedRules: Set<AlMutateRule>?
    public let subsumption: AlSubsumptionMode
    public let maxMutantsPerFunction: Int
    public let functionFilter: String?
    public let onlyID: String?
    /// Optional 1-based line numbers changed vs `--diff-base` for this file (`nil` = all lines).
    public let changedLines: Set<Int>?

    public init(
        tier: AlMutateTier = .standard,
        domains: Set<AlMutationDomain> = Set(AlMutationDomain.allCases),
        allowedRules: Set<AlMutateRule>? = nil,
        subsumption: AlSubsumptionMode = .minimal,
        maxMutantsPerFunction: Int = 32,
        functionFilter: String? = nil,
        onlyID: String? = nil,
        changedLines: Set<Int>? = nil
    ) {
        self.tier = tier
        self.domains = domains
        self.allowedRules = allowedRules
        self.subsumption = subsumption
        self.maxMutantsPerFunction = maxMutantsPerFunction
        self.functionFilter = functionFilter
        self.onlyID = onlyID
        self.changedLines = changedLines
    }

    public func allows(_ rule: AlMutateRule) -> Bool {
        guard rule.tier <= tier, domains.contains(rule.domain) else { return false }
        if let allowedRules { return allowedRules.contains(rule) }
        return true
    }
}

/// Deterministic, local-file-scoped AST mutation planner powered by `AlSyntaxTable` & Litmus subsumption.
public enum AlMutationPlanner {
    struct RawMutant {
        let rule: AlMutateRule
        let astPath: String
        let original: String
        let replacement: String
        let description: String
        let mutatedFunction: FunctionDecl
    }

    private struct PlanAccumulator {
        let filePath: String
        let syntax: AlSyntaxTable?
        let options: AlPlanOptions
        var nextIndex: Int
        var subsumed: Int = 0
        var filteredDiff: Int = 0
        var truncated: Int = 0
        var sites: [AlMutationSite] = []
    }

    /// Ceiling on the mutants generated for one function before `maxMutantsPerFunction` thins them.
    static let generationCeiling = 4096

    /// Plans mutation sites strictly over local declarations (`resolved.localDeclStartIndex...`),
    /// never mutating imported `use` dependencies.
    public static func plan(
        resolvedModule: ModuleFile,
        filePath: String,
        options: AlPlanOptions = AlPlanOptions(),
        startingSiteIndex: Int = 1
    ) -> AlMutationPlan {
        let startDecl = min(max(0, resolvedModule.localDeclStartIndex), resolvedModule.declarations.count)
        var acc = PlanAccumulator(
            filePath: filePath,
            syntax: resolvedModule.syntax,
            options: options,
            nextIndex: startingSiteIndex
        )

        for declIdx in startDecl ..< resolvedModule.declarations.count {
            let decl = resolvedModule.declarations[declIdx]
            switch decl {
                case .function(let fn):
                    guard !fn.isNative, fn.genericParams.isEmpty else { continue }
                    collectForFunction(fn: fn, qualifiedName: fn.name, declIndex: declIdx, methodIndex: nil, into: &acc)
                case .structDecl(let sd):
                    guard sd.genericParams.isEmpty else { continue }
                    for (mIdx, fn) in sd.methods.enumerated() where !fn.isNative && fn.genericParams.isEmpty {
                        collectForFunction(
                            fn: fn,
                            qualifiedName: "\(sd.name).\(fn.name)",
                            declIndex: declIdx,
                            methodIndex: mIdx,
                            into: &acc
                        )
                    }
                case .enumDecl(let ed):
                    guard ed.genericParams.isEmpty else { continue }
                    for (mIdx, fn) in ed.methods.enumerated() where !fn.isNative && fn.genericParams.isEmpty {
                        collectForFunction(
                            fn: fn,
                            qualifiedName: "\(ed.name).\(fn.name)",
                            declIndex: declIdx,
                            methodIndex: mIdx,
                            into: &acc
                        )
                    }
                default:
                    continue
            }
        }

        return AlMutationPlan(
            filePath: filePath,
            sites: acc.sites,
            subsumedCount: acc.subsumed,
            filteredOutByDiff: acc.filteredDiff,
            truncatedCount: acc.truncated
        )
    }

    private static func collectForFunction(
        fn: FunctionDecl,
        qualifiedName: String,
        declIndex: Int,
        methodIndex: Int?,
        into acc: inout PlanAccumulator
    ) {
        if let filter = acc.options.functionFilter, !qualifiedName.contains(filter) { return }
        let (raws, fnSubsumed) = generateRawMutants(for: fn, options: acc.options)
        acc.subsumed += fnSubsumed

        let declNodeID = acc.syntax?.declNodeIDs[qualifiedName] ?? .invalid
        let declSpan = (declNodeID.isValid ? acc.syntax?.nodeSpan(declNodeID) : nil) ?? .empty
        var tokenHits: [String: Int] = [:]
        var candidates: [AlMutationSite] = []
        let locator = acc.syntax.flatMap { AlMutationLocator(syntax: $0, declName: qualifiedName, body: fn.body) }

        for raw in raws {
            let exactSpan: SourceSpan
            if let located = locator?.span(forPath: raw.astPath) {
                exactSpan = located
            } else {
                // Nodes without a single token of their own (`if`/`else` swaps, spec clauses, removed defers).
                let occ = tokenHits[raw.original, default: 0]
                let skipSpec = raw.rule.domain != .spec && raw.rule != .dropConstantTimeEffect
                exactSpan =
                    acc.syntax?
                    .findTokenSpan(
                        inDecl: qualifiedName,
                        matchingText: raw.original,
                        occurrence: occ,
                        skipSpec: skipSpec
                    )
                    ?? declSpan
                if exactSpan != declSpan { tokenHits[raw.original] = occ + 1 }
            }
            let loc = acc.syntax?.lineColumn(at: exactSpan.start) ?? LineColumn(line: 1, column: 1)

            if let changedLines = acc.options.changedLines {
                let declRange = acc.syntax?.lineRange(for: exactSpan) ?? (loc.line ... loc.line)
                if !declRange.contains(where: { changedLines.contains($0) }) {
                    acc.filteredDiff += 1
                    continue
                }
            }

            let id = AlMutationSite.stableID(
                filePath: acc.filePath,
                functionName: qualifiedName,
                astPath: raw.astPath,
                rule: raw.rule,
                original: raw.original,
                replacement: raw.replacement
            )
            if let only = acc.options.onlyID, id != only { continue }

            candidates.append(
                AlMutationSite(
                    id: id,
                    siteIndex: 0,
                    filePath: acc.filePath,
                    functionName: qualifiedName,
                    declIndex: declIndex,
                    methodIndex: methodIndex,
                    rule: raw.rule,
                    domain: raw.rule.domain,
                    tier: raw.rule.tier,
                    span: exactSpan,
                    line: loc.line,
                    column: loc.column,
                    astPath: raw.astPath,
                    original: raw.original,
                    replacement: raw.replacement,
                    description: raw.description,
                    mutatedFunction: raw.mutatedFunction,
                    originalFunction: fn
                )
            )
        }
        let kept = thin(candidates, to: acc.options.maxMutantsPerFunction)
        acc.truncated += AlMutateContracts.truncatedMutantCount(planned: candidates.count, limit: max(1, kept.count))
        for site in kept {
            acc.sites.append(site.withSiteIndex(acc.nextIndex))
            acc.nextIndex += 1
        }
    }

    /// At most `cap` of `sites`, spread evenly over the function in source order (not just its first lines).
    static func thin(_ sites: [AlMutationSite], to cap: Int) -> [AlMutationSite] {
        guard cap > 0, sites.count > cap else { return cap > 0 ? sites : [] }
        let ordered = sites.enumerated()
            .sorted { ($0.element.span.start, $0.offset) < ($1.element.span.start, $1.offset) }
        return (0 ..< cap).map { ordered[$0 * ordered.count / cap].element }
    }

    private static func generateRawMutants(for fn: FunctionDecl, options: AlPlanOptions) -> ([RawMutant], Int) {
        var out: [RawMutant] = []
        var pruned = 0
        let limit = generationCeiling

        // 1. Security domain: drop `effects constant_time`
        if let spec = fn.spec, spec.effects.contains(.constantTime), options.allows(.dropConstantTimeEffect),
            out.count < limit
        {
            let newEffects = spec.effects.filter { $0 != .constantTime }
            let newSpec = SpecBlock(
                effects: newEffects,
                requires: spec.requires,
                ensures: spec.ensures,
                invariants: spec.invariants,
                limits: spec.limits,
                proves: spec.proves
            )
            out.append(
                RawMutant(
                    rule: .dropConstantTimeEffect,
                    astPath: "spec.effects.constant_time",
                    original: "constant_time",
                    replacement: "(removed)",
                    description: "drop 'effects constant_time' from spec",
                    mutatedFunction: fn.replacingSpec(newSpec)
                )
            )
        }

        // 2. Spec domain: drop individual `ensures` clauses (non-vacuity check against test suite)
        if let spec = fn.spec, !spec.ensures.isEmpty, options.allows(.dropEnsuresClause) {
            for idx in 0 ..< spec.ensures.count where out.count < limit {
                var remaining = spec.ensures
                remaining.remove(at: idx)
                let newSpec = SpecBlock(
                    effects: spec.effects,
                    requires: spec.requires,
                    ensures: remaining,
                    invariants: spec.invariants,
                    limits: spec.limits,
                    proves: spec.proves
                )
                out.append(
                    RawMutant(
                        rule: .dropEnsuresClause,
                        astPath: "spec.ensures[\(idx)]",
                        original: "ensures[\(idx)]",
                        replacement: "(removed)",
                        description: "drop ensures clause #\(idx)",
                        mutatedFunction: fn.replacingSpec(newSpec)
                    )
                )
            }
        }

        // 3. Body statement & expression mutations
        let (bodyMuts, bodyPruned) = mutateBlock(
            fn.body,
            pathPrefix: "body",
            options: options,
            limit: limit - out.count
        )
        pruned += bodyPruned
        for bm in bodyMuts {
            out.append(
                RawMutant(
                    rule: bm.rule,
                    astPath: bm.path,
                    original: bm.orig,
                    replacement: bm.repl,
                    description: bm.desc,
                    mutatedFunction: fn.replacingBody(bm.body)
                )
            )
        }
        return (out, pruned)
    }
}

extension FunctionDecl {
    func replacingBody(_ newBody: BlockExpr) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: spec,
            body: newBody
        )
    }

    func replacingSpec(_ newSpec: SpecBlock?) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: newSpec,
            body: body
        )
    }
}

extension StructDecl {
    func replacingMethods(_ newMethods: [FunctionDecl]) -> StructDecl {
        StructDecl(
            visibility: visibility,
            isLinear: isLinear,
            isPacked: isPacked,
            isolation: isolation,
            name: name,
            genericParams: genericParams,
            conformances: conformances,
            fields: fields,
            methods: newMethods,
            invariants: invariants
        )
    }
}

extension EnumDecl {
    func replacingMethods(_ newMethods: [FunctionDecl]) -> EnumDecl {
        EnumDecl(
            isPublic: isPublic,
            isLinear: isLinear,
            isPacked: isPacked,
            name: name,
            genericParams: genericParams,
            rawType: rawType,
            cases: cases,
            methods: newMethods
        )
    }
}
