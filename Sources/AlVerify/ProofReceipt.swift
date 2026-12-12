public import AlParse

public enum VerificationStatus: Sendable, Equatable {
    case proven
    case counterexampleFound(obligation: String)
    case solverError(String)
}

public struct FunctionProofReceipt: Sendable, Equatable {
    public let functionName: String
    public let obligationsChecked: Int
    public let status: VerificationStatus
    public let smtHash: String

    public init(functionName: String, obligationsChecked: Int, status: VerificationStatus, smtHash: String) {
        self.functionName = functionName
        self.obligationsChecked = obligationsChecked
        self.status = status
        self.smtHash = smtHash
    }
}

public struct ModuleVerificationReport: Sendable, Equatable {
    public let moduleName: String
    public let policy: SafetyPolicy
    public let receipts: [FunctionProofReceipt]

    public var allProven: Bool {
        receipts.allSatisfy { $0.status == .proven }
    }

    public var totalObligations: Int {
        receipts.reduce(0) { $0 + $1.obligationsChecked }
    }

    /// Emits a deterministic `SafetyManifest` JSON proof receipt (compatible with `AemiFormal` receipts).
    public func toReceiptJSON(ctGuarantee: String = "speculative_native") -> String {
        var lines = [
            "{",
            "  \"module\": \"\(moduleName)\",",
            "  \"policy\": \"\(policy)\",",
            "  \"ct_guarantee\": \"\(ctGuarantee)\",",
            "  \"all_proven\": \(allProven ? "true" : "false"),",
            "  \"total_obligations\": \(totalObligations),",
            "  \"functions\": ["
        ]
        for (idx, rec) in receipts.enumerated() {
            let comma = idx + 1 < receipts.count ? "," : ""
            let statusStr: String
            switch rec.status {
                case .proven: statusStr = "proven"
                case .counterexampleFound(let ob): statusStr = "counterexample:\(ob)"
                case .solverError(let err): statusStr = "error:\(err)"
            }
            lines.append(
                "    {\"name\": \"\(rec.functionName)\", \"obligations\": \(rec.obligationsChecked), \"status\": \"\(statusStr)\", \"smt_hash\": \"\(rec.smtHash)\"}\(comma)"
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
