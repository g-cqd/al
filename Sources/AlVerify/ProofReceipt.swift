public import AlParse

public enum VerificationStatus: Sendable, Equatable {
    case proven
    case deferred(reason: String)
    case counterexampleFound(obligation: String)
    case solverError(String)
}

public struct FunctionProofReceipt: Sendable, Equatable {
    public let functionName: String
    public let obligationsChecked: Int
    public let status: VerificationStatus
    public let smtHash: String
    /// `true` when every SMT-discharged obligation was independently certified by `AemiFormal.RUPChecker`.
    public let rupCertified: Bool
    /// Number of UNSAT obligations certified with an independently checked RUP proof trace.
    public let rupCertificatesVerified: Int

    public init(
        functionName: String,
        obligationsChecked: Int,
        status: VerificationStatus,
        smtHash: String,
        rupCertified: Bool = false,
        rupCertificatesVerified: Int = 0
    ) {
        self.functionName = functionName
        self.obligationsChecked = obligationsChecked
        self.status = status
        self.smtHash = smtHash
        self.rupCertified = rupCertified
        self.rupCertificatesVerified = rupCertificatesVerified
    }
}

public struct ModuleVerificationReport: Sendable, Equatable {
    public let moduleName: String
    public let policy: SafetyPolicy
    public let receipts: [FunctionProofReceipt]

    public var allProven: Bool {
        receipts.allSatisfy { rec in
            switch rec.status {
                case .proven: return true
                case .deferred: return policy < .proven
                case .counterexampleFound, .solverError: return false
            }
        }
    }

    public var allRUPCertified: Bool {
        allProven && receipts.allSatisfy { $0.obligationsChecked == 0 || $0.rupCertified }
    }

    public var totalObligations: Int {
        receipts.reduce(0) { $0 + $1.obligationsChecked }
    }

    public var totalRUPCertificatesVerified: Int {
        receipts.reduce(0) { $0 + $1.rupCertificatesVerified }
    }

    /// Emits a deterministic `SafetyManifest` JSON proof receipt (compatible with `AemiFormal` receipts).
    public func toReceiptJSON(ctGuarantee: String = "speculative_native") -> String {
        var lines = [
            "{",
            "  \"module\": \"\(moduleName)\",",
            "  \"policy\": \"\(policy)\",",
            "  \"ct_guarantee\": \"\(ctGuarantee)\",",
            "  \"all_proven\": \(allProven ? "true" : "false"),",
            "  \"all_rup_certified\": \(allRUPCertified ? "true" : "false"),",
            "  \"total_obligations\": \(totalObligations),",
            "  \"rup_certificates_verified\": \(totalRUPCertificatesVerified),",
            "  \"functions\": ["
        ]
        for (idx, rec) in receipts.enumerated() {
            let comma = idx + 1 < receipts.count ? "," : ""
            let statusStr: String
            switch rec.status {
                case .proven: statusStr = "proven"
                case .deferred(let reason): statusStr = "deferred:\(reason)"
                case .counterexampleFound(let ob): statusStr = "counterexample:\(ob)"
                case .solverError(let err): statusStr = "error:\(err)"
            }
            lines.append(
                "    {\"name\": \"\(rec.functionName)\", \"obligations\": \(rec.obligationsChecked), \"status\": \"\(statusStr)\", \"rup_certified\": \(rec.rupCertified ? "true" : "false"), \"smt_hash\": \"\(rec.smtHash)\"}\(comma)"
            )
        }
        lines.append("  ]")
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    public init(moduleName: String, policy: SafetyPolicy, receipts: [FunctionProofReceipt]) {
        self.moduleName = moduleName
        self.policy = policy
        self.receipts = receipts
    }
}
