internal import AlCheck
public import AlParse

/// MutDafny-style (ICSE 2026) specification-clause mutation auditor.
///
/// Mutates `requires` and `ensures` clauses directly to detect:
/// - **Redundant preconditions (`drop-requires`):** dropping a `requires` clause still verifies cleanly.
/// - **Vacuous postconditions (`negate-ensures`):** negating an `ensures` clause STILL verifies (meaning
///   the path/precondition is unreachable or contradictory!).
/// - **Slack relational postconditions (`tighten-ensures`):** tightening `<=` to `<` or `>=` to `>` still
///   verifies (the spec is looser than what the implementation actually guarantees).
extension MutationAuditor {
    private struct SpecCandidate {
        let operatorID: AlMutationOperator
        let description: String
        let spec: SpecBlock
    }

    public static func auditSpecifications(
        module: ModuleFile,
        tier: AlOperatorTier = .standard
    ) -> ProofMutationReport {
        var total = 0
        var killed = 0
        var survivors: [ProofMutantResult] = []

        for (declIdx, decl) in module.declarations.enumerated() {
            switch decl {
                case .function(let fn):
                    guard let spec = fn.spec, !fn.isNative else { continue }
                    let candidates = generateSpecMutants(for: spec, tier: tier)
                    for cand in candidates {
                        var modDecls = module.declarations
                        modDecls[declIdx] = .function(fnWithSpec(fn, spec: cand.spec))
                        let outcome = evaluateSpecMutant(
                            module: module,
                            mutatedDecls: modDecls,
                            qualifiedName: fn.name,
                            candidate: cand
                        )
                        total += 1
                        if outcome.killed { killed += 1 } else { survivors.append(outcome) }
                    }
                case .structDecl(let sd):
                    guard sd.genericParams.isEmpty else { continue }
                    for (mIdx, fn) in sd.methods.enumerated() {
                        guard let spec = fn.spec, !fn.isNative else { continue }
                        let candidates = generateSpecMutants(for: spec, tier: tier)
                        for cand in candidates {
                            var methods = sd.methods
                            methods[mIdx] = fnWithSpec(fn, spec: cand.spec)
                            var modDecls = module.declarations
                            modDecls[declIdx] = .structDecl(structWithMethods(sd, methods: methods))
                            let outcome = evaluateSpecMutant(
                                module: module,
                                mutatedDecls: modDecls,
                                qualifiedName: "\(sd.name).\(fn.name)",
                                candidate: cand
                            )
                            total += 1
                            if outcome.killed { killed += 1 } else { survivors.append(outcome) }
                        }
                    }
                default:
                    continue
            }
        }

        return ProofMutationReport(
            totalMutants: total,
            killedMutants: killed,
            subsumedMutants: 0,
            survivors: survivors
        )
    }

    private static func structWithMethods(_ sd: StructDecl, methods: [FunctionDecl]) -> StructDecl {
        StructDecl(
            visibility: sd.visibility,
            isLinear: sd.isLinear,
            isPacked: sd.isPacked,
            isObservable: sd.isObservable,
            isLocal: sd.isLocal,
            isImportedSpecialization: sd.isImportedSpecialization,
            isolation: sd.isolation,
            name: sd.name,
            genericParams: sd.genericParams,
            conformances: sd.conformances,
            typeAliases: sd.typeAliases,
            fields: sd.fields,
            methods: methods,
            invariants: sd.invariants
        )
    }

    private static func fnWithSpec(_ fn: FunctionDecl, spec: SpecBlock) -> FunctionDecl {
        FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType,
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: fn.params,
            returnType: fn.returnType,
            spec: spec,
            body: fn.body,
            isStatic: fn.isStatic
        )
    }

    private static func evaluateSpecMutant(
        module: ModuleFile,
        mutatedDecls: [Decl],
        qualifiedName: String,
        candidate: SpecCandidate
    ) -> ProofMutantResult {
        let mutatedFile = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: mutatedDecls
        )
        let checked = Checker.check(mutatedFile)
        if !checked.isValid {
            return ProofMutantResult(
                functionName: qualifiedName,
                operatorID: candidate.operatorID,
                mutation: candidate.description,
                killed: true
            )
        }
        let receipt = Verifier.verifySingle(functionNamed: qualifiedName, in: checked)
        let isKilled = (receipt?.status != VerificationStatus.proven)
        return ProofMutantResult(
            functionName: qualifiedName,
            operatorID: candidate.operatorID,
            mutation: candidate.description,
            killed: isKilled
        )
    }

    private static func generateSpecMutants(for spec: SpecBlock, tier: AlOperatorTier) -> [SpecCandidate] {
        var out: [SpecCandidate] = []
        if AlMutationOperator.dropRequires.tier <= tier {
            for idx in spec.requires.indices {
                var reqs = spec.requires
                reqs.remove(at: idx)
                let mutated = SpecBlock(
                    effects: spec.effects,
                    requires: reqs,
                    ensures: spec.ensures,
                    invariants: spec.invariants,
                    limits: spec.limits,
                    proves: spec.proves
                )
                out.append(
                    SpecCandidate(
                        operatorID: .dropRequires,
                        description: "drop requires[\(idx)]",
                        spec: mutated
                    )
                )
            }
        }
        if AlMutationOperator.negateEnsures.tier <= tier {
            for (idx, expr) in spec.ensures.enumerated() {
                var ens = spec.ensures
                ens[idx] = .unary(.not, expr)
                let mutated = SpecBlock(
                    effects: spec.effects,
                    requires: spec.requires,
                    ensures: ens,
                    invariants: spec.invariants,
                    limits: spec.limits,
                    proves: spec.proves
                )
                out.append(
                    SpecCandidate(
                        operatorID: .negateEnsures,
                        description: "negate ensures[\(idx)]",
                        spec: mutated
                    )
                )
            }
        }
        if AlMutationOperator.tightenEnsures.tier <= tier {
            for (idx, expr) in spec.ensures.enumerated() {
                guard let (tight, desc) = tightenRelational(expr) else { continue }
                var ens = spec.ensures
                ens[idx] = tight
                let mutated = SpecBlock(
                    effects: spec.effects,
                    requires: spec.requires,
                    ensures: ens,
                    invariants: spec.invariants,
                    limits: spec.limits,
                    proves: spec.proves
                )
                out.append(
                    SpecCandidate(
                        operatorID: .tightenEnsures,
                        description: "ensures[\(idx)]: \(desc)",
                        spec: mutated
                    )
                )
            }
        }
        return out
    }

    private static func tightenRelational(_ expr: Expr) -> (Expr, String)? {
        guard case .binary(let op, let lhs, let rhs) = expr else { return nil }
        switch op {
            case .le: return (.binary(.lt, lhs, rhs), "<= -> <")
            case .ge: return (.binary(.gt, lhs, rhs), ">= -> >")
            default: return nil
        }
    }
}
