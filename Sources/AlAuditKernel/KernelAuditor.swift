internal import AemiJSON
internal import CAlBootstrap
internal import FormalSAT
internal import FormalSupport
public import Foundation

/// Elaborator-free, cache-free kernel auditor.
///
/// Links **only** `CAlBootstrap` (pure-`al` FIPS 180-4 SHA-256), `FormalSAT`/`FormalSupport`,
/// and `AemiJSON` (zero `AlParse`, `AlCheck`, `AlEmitLLVM`, `ProofCache`, or `AemiDigest`).
public enum KernelAuditor {
    /// FIPS 180-4 SHA-256 lowercase hex digest backed directly by FormalSAT-proven pure-`al`
    /// `bootstrap/crypto/sha256.al` (`CAlBootstrap.al_sha256_hex`).
    public static func sha256Hex(_ bytes: [UInt8]) -> String {
        var hex = [UInt8](repeating: 0, count: 64)
        var input = bytes.isEmpty ? [UInt8(0)] : bytes
        input.withUnsafeMutableBufferPointer { inPtr in
            hex.withUnsafeMutableBufferPointer { outPtr in
                let inSpan = al_span_u8(ptr: inPtr.baseAddress, count: bytes.count)
                let outSpan = al_span_u8(ptr: outPtr.baseAddress, count: 64)
                al_sha256_hex(inSpan, bytes.count, outSpan)
            }
        }
        return String(decoding: hex, as: UTF8.self)
    }

    public static func sha256Hex(_ text: String) -> String {
        sha256Hex(Array(text.utf8))
    }

    public static func decodeManifest(from data: Data) throws -> AuditManifest {
        try AemiJSON.JSONDecoder().decode(AuditManifest.self, from: data)
    }

    /// Independently checks an SMT-LIB2 obligation with full RUP certificate verification (zero cache).
    public static func verifySMTObligation(
        source: String,
        path: String,
        stepBudget: Int = 5_000_000
    ) -> ObligationAuditOutcome {
        let digest = sha256Hex(source)
        var budget = Budget(maxSteps: stepBudget)
        do {
            let certified = try SMTSolver.checkCertified(source: source, budget: &budget)
            switch certified.result {
                case .unsat:
                    let rupOK = certified.certificate?.verifiedByRUP ?? false
                    let steps = certified.certificate?.proofStepCount ?? 0
                    let detail =
                        rupOK
                        ? "unsat+rup_verified (budget_steps=\(budget.stepsUsed), rup_steps=\(steps))"
                        : "unsat_without_rup_certificate"
                    return ObligationAuditOutcome(
                        path: path,
                        smtSha256: digest,
                        unsat: true,
                        rupVerified: rupOK,
                        detail: detail
                    )
                case .sat:
                    return ObligationAuditOutcome(
                        path: path,
                        smtSha256: digest,
                        unsat: false,
                        rupVerified: false,
                        detail: "counterexample_sat (model_vars=\(certified.model.count))"
                    )
            }
        } catch {
            return ObligationAuditOutcome(
                path: path,
                smtSha256: digest,
                unsat: false,
                rupVerified: false,
                detail: "solver_error:\(error)"
            )
        }
    }

    /// Compares `candidate` against `baseline` to reject silent specification weakening, policy downgrade,
    /// missing functions, dropped obligations, or unapproved new `unsafe` / `unsafe Sendable` sites (Agrawal 2026).
    public static func diffAgainstBaseline(
        baseline: AuditManifest,
        candidate: AuditManifest,
        allowSpecHashChange: Bool = false
    ) -> [BaselineDiffFinding] {
        var findings = diffModuleHeader(baseline: baseline, candidate: candidate)
        findings.append(
            contentsOf: diffFunctions(
                baseline: baseline,
                candidate: candidate,
                allowSpecHashChange: allowSpecHashChange
            )
        )
        findings.append(contentsOf: diffTrustBoundaries(baseline: baseline, candidate: candidate))
        return findings
    }

    private static func diffModuleHeader(
        baseline: AuditManifest,
        candidate: AuditManifest
    ) -> [BaselineDiffFinding] {
        var findings: [BaselineDiffFinding] = []
        let policyOrder = ["draft": 0, "safe": 1, "proven": 2, "sealed": 3]
        if (policyOrder[candidate.policy] ?? -1) < (policyOrder[baseline.policy] ?? -1) {
            findings.append(
                BaselineDiffFinding(
                    severity: "error",
                    function: "<module>",
                    message: "policy downgraded from '\(baseline.policy)' to '\(candidate.policy)'"
                )
            )
        }
        if baseline.allProven && !candidate.allProven {
            findings.append(
                BaselineDiffFinding(
                    severity: "error",
                    function: "<module>",
                    message: "module regressed from all_proven=true to false"
                )
            )
        }
        if baseline.allRupCertified && !candidate.allRupCertified {
            findings.append(
                BaselineDiffFinding(
                    severity: "error",
                    function: "<module>",
                    message: "module regressed from all_rup_certified=true to false"
                )
            )
        }
        return findings
    }

    private static func diffFunctions(
        baseline: AuditManifest,
        candidate: AuditManifest,
        allowSpecHashChange: Bool
    ) -> [BaselineDiffFinding] {
        var findings: [BaselineDiffFinding] = []
        let candByName = Dictionary(uniqueKeysWithValues: candidate.functions.map { ($0.name, $0) })
        for baseFn in baseline.functions {
            guard let candFn = candByName[baseFn.name] else {
                findings.append(
                    BaselineDiffFinding(
                        severity: "error",
                        function: baseFn.name,
                        message: "verified function removed from manifest"
                    )
                )
                continue
            }
            if baseFn.status == "proven" && candFn.status != "proven" {
                findings.append(
                    BaselineDiffFinding(
                        severity: "error",
                        function: baseFn.name,
                        message: "status regressed from 'proven' to '\(candFn.status)'"
                    )
                )
            }
            if candFn.obligations < baseFn.obligations {
                findings.append(
                    BaselineDiffFinding(
                        severity: "error",
                        function: baseFn.name,
                        message:
                            "obligation count dropped from \(baseFn.obligations) to \(candFn.obligations) (possible spec weakening)"
                    )
                )
            }
            if baseFn.rupCertified && !candFn.rupCertified {
                findings.append(
                    BaselineDiffFinding(
                        severity: "error",
                        function: baseFn.name,
                        message: "RUP certification regressed from true to false"
                    )
                )
            }
            if !allowSpecHashChange && !baseFn.smtHash.isEmpty && baseFn.smtHash != candFn.smtHash {
                findings.append(
                    BaselineDiffFinding(
                        severity: "error",
                        function: baseFn.name,
                        message:
                            "canonical SMT hash changed (\(baseFn.smtHash.prefix(12)) -> \(candFn.smtHash.prefix(12)))"
                    )
                )
            }
        }
        return findings
    }

    private static func diffTrustBoundaries(
        baseline: AuditManifest,
        candidate: AuditManifest
    ) -> [BaselineDiffFinding] {
        var findings: [BaselineDiffFinding] = []
        let baseUnsafe = Set(baseline.unsafeSites ?? [])
        for site in (candidate.unsafeSites ?? []).sorted() where !baseUnsafe.contains(site) {
            findings.append(
                BaselineDiffFinding(
                    severity: "error",
                    function: "<trust-boundary>",
                    message: "new unsafe site introduced: \(site)"
                )
            )
        }
        let baseUnsafeSendable = Set(baseline.unsafeSendableTypes ?? [])
        for ty in (candidate.unsafeSendableTypes ?? []).sorted() where !baseUnsafeSendable.contains(ty) {
            findings.append(
                BaselineDiffFinding(
                    severity: "error",
                    function: "<trust-boundary>",
                    message: "new unsafe Sendable type introduced: \(ty)"
                )
            )
        }
        return findings
    }
}
