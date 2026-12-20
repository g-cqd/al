internal import AemiJSON

/// Deterministic per-function solver telemetry attached to `FunctionProofReceipt` (Rattle `slow-checks.md`
/// & ExVerus ICML 2026 counterexample reporting).
public struct VerificationProfile: Sendable, Equatable, Codable {
    public let solverStepsUsed: Int
    public let solverStepBudget: Int
    public let smtObligationsSolved: Int
    public let abstractBVDischarged: Int
    public let assumptionsBeforeSlice: Int
    public let assumptionsAfterSlice: Int

    enum CodingKeys: String, CodingKey {
        case solverStepsUsed = "solver_steps_used"
        case solverStepBudget = "solver_step_budget"
        case smtObligationsSolved = "smt_obligations_solved"
        case abstractBVDischarged = "abstract_bv_discharged"
        case assumptionsBeforeSlice = "assumptions_before_slice"
        case assumptionsAfterSlice = "assumptions_after_slice"
    }

    public init(
        solverStepsUsed: Int = 0,
        solverStepBudget: Int = 1_000_000,
        smtObligationsSolved: Int = 0,
        abstractBVDischarged: Int = 0,
        assumptionsBeforeSlice: Int = 0,
        assumptionsAfterSlice: Int = 0
    ) {
        self.solverStepsUsed = solverStepsUsed
        self.solverStepBudget = solverStepBudget
        self.smtObligationsSolved = smtObligationsSolved
        self.abstractBVDischarged = abstractBVDischarged
        self.assumptionsBeforeSlice = assumptionsBeforeSlice
        self.assumptionsAfterSlice = assumptionsAfterSlice
    }
}

extension ModuleVerificationReport {
    private struct FunctionProfilePayload: Encodable {
        let name: String
        let status: String
        let obligations: Int
        let rupCertified: Bool
        let smtHash: String
        let counterexample: [String: String]?
        let profile: VerificationProfile

        enum CodingKeys: String, CodingKey {
            case name
            case status
            case obligations
            case rupCertified = "rup_certified"
            case smtHash = "smt_hash"
            case counterexample
            case profile
        }
    }

    private struct ModuleProfilePayload: Encodable {
        let module: String
        let policy: String
        let allProven: Bool
        let allRupCertified: Bool
        let totalObligations: Int
        let totalSolverSteps: Int
        let functions: [FunctionProfilePayload]

        enum CodingKeys: String, CodingKey {
            case module
            case policy
            case allProven = "all_proven"
            case allRupCertified = "all_rup_certified"
            case totalObligations = "total_obligations"
            case totalSolverSteps = "total_solver_steps"
            case functions
        }
    }

    /// Emits a deterministic JSON verification profile report (`al verify --report <path>`) including
    /// solver step counts, slice reduction ratios, and minimal counterexample models on failure.
    public func toProfileReportJSON() -> String {
        var totalSteps = 0
        let fnPayloads = receipts.map { rec -> FunctionProfilePayload in
            totalSteps += rec.profile.solverStepsUsed
            let statusStr: String
            switch rec.status {
                case .proven: statusStr = "proven"
                case .deferred(let reason): statusStr = "deferred:\(reason)"
                case .counterexampleFound(let ob): statusStr = "counterexample:\(ob)"
                case .solverError(let err): statusStr = "error:\(err)"
            }
            return FunctionProfilePayload(
                name: rec.functionName,
                status: statusStr,
                obligations: rec.obligationsChecked,
                rupCertified: rec.rupCertified,
                smtHash: rec.smtHash,
                counterexample: rec.counterexampleModel.isEmpty ? nil : rec.counterexampleModel,
                profile: rec.profile
            )
        }
        let payload = ModuleProfilePayload(
            module: moduleName,
            policy: "\(policy)",
            allProven: allProven,
            allRupCertified: allRUPCertified,
            totalObligations: totalObligations,
            totalSolverSteps: totalSteps,
            functions: fnPayloads
        )
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(payload) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
