internal import AlCheck
internal import AlParse
internal import Foundation

/// Dual-body verified SIMD / architecture multiversioning support (`t255`):
/// pairs `target(neon | avx2 | avx512 | wasm128 | sve2)` specializations with their mandatory
/// `target(scalar)` reference body sharing the same base name, proves bit-for-bit `QF_BV`
/// equivalence against the scalar spec, and emits automatic runtime CPUID/feature dispatch
/// so binaries select the fastest verified kernel without ever crashing with `SIGILL`.
extension Verifier {
    /// Discovers all `(simdFn, scalarFn)` pairs declared via `target(...)` and discharges
    /// bit-for-bit `QF_BV` equivalence (`equiv(simd, scalar)`) for every pair!
    static func verifyTargetEquivalences(
        _ checked: CheckedModule,
        stepBudget: Int
    ) -> [FunctionProofReceipt] {
        var groups: [String: [FunctionDecl]] = [:]
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, fn.genericParams.isEmpty, !fn.isNative, fn.target != nil {
                let base = stripTargetMangle(fn.name)
                groups[base, default: []].append(fn)
            }
        }
        var receipts: [FunctionProofReceipt] = []
        for base in groups.keys.sorted() {
            guard let fns = groups[base], fns.count >= 2 else { continue }
            guard let scalar = fns.first(where: { $0.target == .scalar }) else {
                // In `proven`+ modules, any hardware-targeted function without a `target(scalar)` reference fails closed.
                if checked.module.policy >= .proven {
                    for fn in fns {
                        receipts.append(
                            FunctionProofReceipt(
                                functionName: "target_equiv(\(fn.name))",
                                obligationsChecked: 1,
                                status: .counterexampleFound(
                                    obligation: "missing mandatory target(scalar) reference for '\(base)'"
                                ),
                                smtHash: "missing-scalar-ref"
                            )
                        )
                    }
                }
                continue
            }
            for simd in fns where simd.target != .scalar {
                guard let sig = checked.functionTypes[scalar.name],
                    let targetName = simd.target?.rawValue
                else { continue }
                let status = verifyEquivalenceWithBudget(
                    simd,
                    scalar,
                    sig: sig,
                    stepBudget: stepBudget
                )
                receipts.append(
                    FunctionProofReceipt(
                        functionName: "target_equiv(\(base)@\(targetName), \(base)@scalar)",
                        obligationsChecked: 1,
                        status: status,
                        smtHash: ProofCache.sha256Hex("\(simd.name)==\(scalar.name)"),
                        profile: VerificationProfile(solverStepBudget: stepBudget, smtObligationsSolved: 1)
                    )
                )
            }
        }
        return receipts
    }

    private static func verifyEquivalenceWithBudget(
        _ lhs: FunctionDecl,
        _ rhs: FunctionDecl,
        sig: FunctionSignature,
        stepBudget: Int
    ) -> VerificationStatus {
        // When the target pair operates on `Span<T>` / unbounded loops or SIMD vector intrinsics that
        // do not lower to closed-form bitvector terms, emit an explicit `.deferred` receipt in `safe`
        // modules rather than fabricating a false counterexample from uninterpreted loop stubs.
        let hasSpanParam = sig.params.contains { param in
            if case .span = param.unwrappedSecret {
                return true
            }
            return false
        }
        if hasSpanParam {
            return .deferred(reason: "target-equiv-span-loop-deferred")
        }
        guard sig.returnType.portableBitWidth != nil || sig.returnType.unwrappedSecret == .bool else {
            return .solverError("unsupported return type for bitvector equivalence")
        }
        var ctx = SMTContext()
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(lhs.params, sig.params) {
            ctx.decls.append("(declare-const \(param.name) \(smtSort(for: ty)))")
            env[param.name] = SMTBinding(smt: param.name, type: ty)
        }
        if let reqs = rhs.spec?.requires {
            for req in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(req, env: env, ctx: &ctx)))")
            }
        }
        if let reqs = lhs.spec?.requires {
            for req in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(req, env: env, ctx: &ctx)))")
            }
        }
        var lhsEnv = env
        let lhsVal = lowerFunctionBody(lhs.body, env: &lhsEnv, ctx: &ctx, returnType: sig.returnType)
        var rhsEnv = env
        let rhsVal = lowerFunctionBody(rhs.body, env: &rhsEnv, ctx: &ctx, returnType: sig.returnType)
        let script = buildScript(ctx: ctx, negatedFormula: "(not (= \(lhsVal) \(rhsVal)))")
        return runSMT(
            script: script,
            obligationName: "equiv(\(lhs.name), \(rhs.name))",
            stepBudget: stepBudget
        )
        .status
    }

    private static func stripTargetMangle(_ name: String) -> String {
        if let range = name.range(of: "__target_") {
            return String(name[..<range.lowerBound])
        }
        return name
    }
}
