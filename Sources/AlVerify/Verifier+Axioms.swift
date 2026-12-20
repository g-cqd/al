internal import AlCheck
internal import AlParse
internal import FormalSAT
internal import FormalSupport

/// Formal 2-safety / k-safety `QF_BV` + RUP verification of relational protocol `axiom`s (AX-3).
extension Verifier {
    private struct AxiomVerifyEnv {
        let checked: CheckedModule
        let fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)]
        let verifiedFunctions: Set<String>
        let contradictoryContracts: Set<String>
        let certifyRUP: Bool
    }

    static func verifyProtocolAxioms(
        _ checked: CheckedModule,
        fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        verifiedFunctions: Set<String>,
        contradictoryContracts: Set<String>,
        certifyRUP: Bool
    ) -> [FunctionProofReceipt] {
        guard !checked.protocolAxioms.isEmpty else { return [] }
        let vEnv = AxiomVerifyEnv(
            checked: checked,
            fnTable: fnTable,
            verifiedFunctions: verifiedFunctions,
            contradictoryContracts: contradictoryContracts,
            certifyRUP: certifyRUP
        )
        var receipts: [FunctionProofReceipt] = []
        for ax in checked.protocolAxioms where ax.isLocal {
            let qualName = "\(ax.conformingType).axiom.\(ax.protocolName).\(ax.axiomName)"
            guard checked.module.policy >= .safe else {
                receipts.append(deferredReceipt(qualName, "draft-skipped"))
                continue
            }
            guard
                isAxiomQFVerifiable(
                    ax,
                    layouts: checked.structLayouts,
                    enumLayouts: checked.enumLayouts,
                    fnTable: fnTable,
                    verifiedFunctions: verifiedFunctions
                )
            else {
                receipts.append(deferredReceipt(qualName, "axiom-property-tested"))
                continue
            }
            receipts.append(verifyOneProtocolAxiom(ax, qualName: qualName, vEnv: vEnv))
        }
        return receipts
    }

    private static func axiomNominalTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n): n
            default: nil
        }
    }

    private static func isAxiomQFVerifiable(
        _ ax: CheckedProtocolAxiom,
        layouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout],
        fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        verifiedFunctions: Set<String>
    ) -> Bool {
        func isQFBVType(_ ty: AlType, depth: Int) -> Bool {
            guard depth <= 4 else { return false }
            let u = ty.unwrappedSecret
            if u.portableBitWidth != nil || u == .bool || isUnitEnum(u, enumLayouts: enumLayouts) { return true }
            let sName: String? =
                switch u {
                    case .structType(let n), .linear(let n): n
                    default: nil
                }
            if let sName, let layout = layouts[sName] {
                return layout.fields.allSatisfy { isQFBVType($0.type, depth: depth + 1) }
            }
            return false
        }
        guard ax.params.allSatisfy({ isQFBVType($0.type, depth: 0) }) else { return false }

        func exprHasNonBV(_ e: Expr) -> Bool {
            switch e {
                case .floatLit, .stringLit: return true
                case .binary(_, let l, let r): return exprHasNonBV(l) || exprHasNonBV(r)
                case .unary(_, let i), .cast(let i, _), .member(let i, _): return exprHasNonBV(i)
                case .ifExpr(let c, let t, let el):
                    return exprHasNonBV(c) || (t.trailingExpr.map(exprHasNonBV) ?? false)
                        || (el?.trailingExpr.map(exprHasNonBV) ?? false)
                case .call(let callee, _, let args):
                    if case .member(.ident(let base), let method) = callee,
                        let param = ax.params.first(where: { $0.name == base }),
                        let tn = axiomNominalTypeName(param.type),
                        let entry = fnTable["\(tn).\(method)"]
                    {
                        if !isQFBVType(entry.sig.returnType, depth: 0) { return true }
                        // A callee whose own body contains loops or raw memory (so it cannot be inlined
                        // into a loop-free QF_BV formula and has no functional `ensures`) must defer to
                        // the property-test axiom oracle (still rejected under `proven`!).
                        if bodyContainsLoop(entry.decl.body) && (entry.decl.spec?.ensures.isEmpty ?? true) {
                            return true
                        }
                    }
                    if case .ident(let fnName) = callee, let entry = fnTable[fnName],
                        !isQFBVType(entry.sig.returnType, depth: 0)
                    {
                        return true
                    }
                    return exprHasNonBV(callee) || args.contains { exprHasNonBV($0.value) }
                default: return false
            }
        }
        if let pre = ax.precondition, exprHasNonBV(pre) { return false }
        return !ax.predicates.contains(where: exprHasNonBV)
    }

    private static func bodyContainsLoop(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .forRange, .forCond, .forIn: return true
                default: break
            }
        }
        return false
    }

    private static func bindAxiomParam(
        prefix: String,
        type: AlType,
        depth: Int,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard depth <= 4 else { return }
        let u = type.unwrappedSecret
        let safePrefix = String(prefix.map { $0 == "." ? "_" : $0 })
        if u.portableBitWidth != nil || u == .bool || isUnitEnum(u, enumLayouts: ctx.enumLayouts) {
            let sym = ctx.fresh("ax_\(safePrefix)")
            ctx.decls.append("(declare-const \(sym) \(smtSort(for: u)))")
            env[prefix] = SMTBinding(smt: sym, type: type)
            // A unit enum value is always one of its declared case tags, never an arbitrary byte.
            if case .enumType(let en) = u, let layout = ctx.enumLayouts[en] {
                let alts = layout.cases.map { "(= \(sym) \(bvConst($0.tag, width: 8)))" }
                ctx.assumptions.append("(assert \(alts.count == 1 ? alts[0] : "(or \(alts.joined(separator: " ")))"))")
            }
            return
        }
        let structName: String? =
            switch u {
                case .structType(let n), .linear(let n): n
                default: nil
            }
        guard let structName, let layout = ctx.structLayouts[structName] else { return }
        env[prefix] = SMTBinding(smt: "ax_\(safePrefix)", type: type)
        for field in layout.fields {
            bindAxiomParam(prefix: "\(prefix).\(field.name)", type: field.type, depth: depth + 1, env: &env, ctx: &ctx)
        }
    }

    private static func checkAxiomPreconditionSat(
        pre: Expr,
        ax: CheckedProtocolAxiom,
        qualName: String,
        targetCacheKey: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> FunctionProofReceipt? {
        let preSMT = lowerExpr(pre, env: env, ctx: &ctx, hint: .bool)
        ctx.assumptions.append("(assert \(preSMT))")
        var satScript = ctx.usesArrays ? "(set-logic QF_ABV)\n" : "(set-logic QF_BV)\n"
        if !ctx.decls.isEmpty { satScript += ctx.decls.joined(separator: "\n") + "\n" }
        if !ctx.assumptions.isEmpty { satScript += ctx.assumptions.joined(separator: "\n") + "\n" }
        satScript += "(check-sat)\n"
        var budget = Budget()
        let preSat = (try? SMTSolver.run(source: satScript, budget: &budget).first) == .sat
        guard !preSat else { return nil }
        return FunctionProofReceipt(
            functionName: qualName,
            obligationsChecked: 1,
            status: .counterexampleFound(obligation: "vacuous_axiom_precondition_\(ax.protocolName)_\(ax.axiomName)"),
            smtHash: ProofCache.sha256Hex("\(targetCacheKey)::\(satScript)")
        )
    }

    private static func verifyOneProtocolAxiom(
        _ ax: CheckedProtocolAxiom,
        qualName: String,
        vEnv: AxiomVerifyEnv
    ) -> FunctionProofReceipt {
        var ctx = SMTContext()
        ctx.structLayouts = vEnv.checked.structLayouts
        ctx.enumLayouts = vEnv.checked.enumLayouts
        ctx.structInvariants = vEnv.checked.structInvariants
        ctx.functions = vEnv.fnTable
        ctx.verifiedFunctions = vEnv.verifiedFunctions
        ctx.contradictoryContracts = vEnv.contradictoryContracts
        ctx.enclosingType = ax.conformingType

        var env: [String: SMTBinding] = [:]
        for param in ax.params {
            bindAxiomParam(prefix: param.name, type: param.type, depth: 0, env: &env, ctx: &ctx)
            if let tn = nominalInvariantType(param.type.unwrappedSecret, in: vEnv.checked.structInvariants),
                let invPreds = vEnv.checked.structInvariants[tn]
            {
                let sub = invariantEnv(forPrefix: param.name, typeName: tn, from: env, ctx: &ctx)
                for cond in lowerInvariantPredicates(
                    typeName: tn,
                    preds: invPreds,
                    env: sub,
                    asObligation: false,
                    ctx: &ctx
                ) {
                    ctx.assumptions.append("(assert \(cond))")
                }
            }
        }

        if let pre = ax.precondition,
            let vacuous = checkAxiomPreconditionSat(
                pre: pre,
                ax: ax,
                qualName: qualName,
                targetCacheKey: vEnv.checked.target.cacheKey,
                env: env,
                ctx: &ctx
            )
        {
            return vacuous
        }

        var obligations: [SMTObligation] = []
        for (idx, pred) in ax.predicates.enumerated() {
            let predSMT = lowerExpr(pred, env: env, ctx: &ctx, hint: .bool)
            obligations.append(
                SMTObligation(
                    name: "axiom_\(ax.protocolName)_\(ax.axiomName)[\(idx)]",
                    formula: predSMT,
                    assumptionPrefix: ctx.assumptions.count
                )
            )
        }
        obligations.insert(contentsOf: ctx.safetyObligations, at: 0)

        let sliceIndex = SliceIndex(decls: ctx.decls, assumptions: ctx.assumptions)
        let solved = solveSMTObligationsParallel(
            smtPending: obligations.enumerated().map { (index: $0.offset, ob: $0.element) },
            sliceIndex: sliceIndex,
            targetCacheKey: vEnv.checked.target.cacheKey,
            certifyRUP: vEnv.certifyRUP
        )
        return buildAxiomReceipt(
            qualName: qualName,
            obligations: obligations,
            ctx: ctx,
            solved: solved,
            certifyRUP: vEnv.certifyRUP
        )
    }

    private static func buildAxiomReceipt(
        qualName: String,
        obligations: [SMTObligation],
        ctx: SMTContext,
        solved: ParallelSolveOutcome,
        certifyRUP: Bool
    ) -> FunctionProofReceipt {
        let digest = computeReceiptDigest(ctx: ctx, obligations: obligations)
        let profile = VerificationProfile(
            solverStepsUsed: solved.stepsUsed,
            smtObligationsSolved: obligations.count,
            assumptionsBeforeSlice: ctx.assumptions.count,
            assumptionsAfterSlice: solved.slicedAssumptions
        )
        if let failure = solved.firstFailure {
            return FunctionProofReceipt(
                functionName: qualName,
                obligationsChecked: obligations.count,
                status: failure,
                smtHash: digest,
                rupCertified: false,
                rupCertificatesVerified: solved.rupCertCount,
                counterexampleModel: solved.counterexampleModel,
                profile: profile
            )
        }
        return FunctionProofReceipt(
            functionName: qualName,
            obligationsChecked: obligations.count,
            status: .proven,
            smtHash: digest,
            rupCertified: certifyRUP && (obligations.isEmpty || solved.rupCertCount == obligations.count),
            rupCertificatesVerified: solved.rupCertCount,
            profile: profile
        )
    }
}
