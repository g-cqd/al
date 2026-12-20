internal import AemiJSON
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
    /// Minimal concrete variable assignments from `FormalSAT` when `status` is `.counterexampleFound` (ExVerus).
    public let counterexampleModel: [String: String]
    /// Deterministic solver step, slicing, and abstract-BV discharge telemetry (`al verify --report`).
    public let profile: VerificationProfile

    public init(
        functionName: String,
        obligationsChecked: Int,
        status: VerificationStatus,
        smtHash: String,
        rupCertified: Bool = false,
        rupCertificatesVerified: Int = 0,
        counterexampleModel: [String: String] = [:],
        profile: VerificationProfile = VerificationProfile()
    ) {
        self.functionName = functionName
        self.obligationsChecked = obligationsChecked
        self.status = status
        self.smtHash = smtHash
        self.rupCertified = rupCertified
        self.rupCertificatesVerified = rupCertificatesVerified
        self.counterexampleModel = counterexampleModel
        self.profile = profile
    }
}

public struct ModuleVerificationReport: Sendable, Equatable {
    public let moduleName: String
    public let policy: SafetyPolicy
    public let receipts: [FunctionProofReceipt]

    private struct FunctionReceiptPayload: Encodable {
        let name: String
        let obligations: Int
        let status: String
        let rupCertified: Bool
        let smtHash: String

        enum CodingKeys: String, CodingKey {
            case name
            case obligations
            case status
            case rupCertified = "rup_certified"
            case smtHash = "smt_hash"
        }
    }

    private struct ModuleReceiptPayload: Encodable {
        let module: String
        let policy: String
        let ctGuarantee: String
        let allProven: Bool
        let allRupCertified: Bool
        let totalObligations: Int
        let rupCertificatesVerified: Int
        let functions: [FunctionReceiptPayload]

        enum CodingKeys: String, CodingKey {
            case module
            case policy
            case ctGuarantee = "ct_guarantee"
            case allProven = "all_proven"
            case allRupCertified = "all_rup_certified"
            case totalObligations = "total_obligations"
            case rupCertificatesVerified = "rup_certificates_verified"
            case functions
        }
    }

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

    /// Emits a deterministic, strictly escaped `SafetyManifest` JSON proof receipt via `AemiJSON.JSONEncoder`.
    public func toReceiptJSON(ctGuarantee: String = "speculative_native") -> String {
        let fnPayloads = receipts.map { rec -> FunctionReceiptPayload in
            let statusStr: String
            switch rec.status {
                case .proven: statusStr = "proven"
                case .deferred(let reason): statusStr = "deferred:\(reason)"
                case .counterexampleFound(let ob): statusStr = "counterexample:\(ob)"
                case .solverError(let err): statusStr = "error:\(err)"
            }
            return FunctionReceiptPayload(
                name: rec.functionName,
                obligations: rec.obligationsChecked,
                status: statusStr,
                rupCertified: rec.rupCertified,
                smtHash: rec.smtHash
            )
        }
        let payload = ModuleReceiptPayload(
            module: moduleName,
            policy: "\(policy)",
            ctGuarantee: ctGuarantee,
            allProven: allProven,
            allRupCertified: allRUPCertified,
            totalObligations: totalObligations,
            rupCertificatesVerified: totalRUPCertificatesVerified,
            functions: fnPayloads
        )
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(payload) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    public init(moduleName: String, policy: SafetyPolicy, receipts: [FunctionProofReceipt]) {
        self.moduleName = moduleName
        self.policy = policy
        self.receipts = receipts
    }
}
