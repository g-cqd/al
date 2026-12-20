/// Decoded receipt manifest matching `ModuleVerificationReport.toReceiptJSON` (plus optional trust-boundary inventory).
public struct AuditManifest: Codable, Sendable, Equatable {
    public struct FunctionEntry: Codable, Sendable, Equatable {
        public let name: String
        public let obligations: Int
        public let status: String
        public let rupCertified: Bool
        public let smtHash: String

        enum CodingKeys: String, CodingKey {
            case name
            case obligations
            case status
            case rupCertified = "rup_certified"
            case smtHash = "smt_hash"
        }

        public init(name: String, obligations: Int, status: String, rupCertified: Bool, smtHash: String) {
            self.name = name
            self.obligations = obligations
            self.status = status
            self.rupCertified = rupCertified
            self.smtHash = smtHash
        }
    }

    public let module: String
    public let policy: String
    public let ctGuarantee: String
    public let allProven: Bool
    public let allRupCertified: Bool
    public let totalObligations: Int
    public let rupCertificatesVerified: Int
    public let functions: [FunctionEntry]
    public let unsafeSites: [String]?
    public let unsafeSendableTypes: [String]?

    enum CodingKeys: String, CodingKey {
        case module
        case policy
        case ctGuarantee = "ct_guarantee"
        case allProven = "all_proven"
        case allRupCertified = "all_rup_certified"
        case totalObligations = "total_obligations"
        case rupCertificatesVerified = "rup_certificates_verified"
        case functions
        case unsafeSites = "unsafe_sites"
        case unsafeSendableTypes = "unsafe_sendable_types"
    }

    public init(
        module: String,
        policy: String,
        ctGuarantee: String,
        allProven: Bool,
        allRupCertified: Bool,
        totalObligations: Int,
        rupCertificatesVerified: Int,
        functions: [FunctionEntry],
        unsafeSites: [String]? = nil,
        unsafeSendableTypes: [String]? = nil
    ) {
        self.module = module
        self.policy = policy
        self.ctGuarantee = ctGuarantee
        self.allProven = allProven
        self.allRupCertified = allRupCertified
        self.totalObligations = totalObligations
        self.rupCertificatesVerified = rupCertificatesVerified
        self.functions = functions
        self.unsafeSites = unsafeSites
        self.unsafeSendableTypes = unsafeSendableTypes
    }
}

/// Result of independently checking a single SMT-LIB2 obligation with RUP proof validation.
public struct ObligationAuditOutcome: Sendable, Equatable {
    public let path: String
    public let smtSha256: String
    public let unsat: Bool
    public let rupVerified: Bool
    public let detail: String

    public init(path: String, smtSha256: String, unsat: Bool, rupVerified: Bool, detail: String) {
        self.path = path
        self.smtSha256 = smtSha256
        self.unsat = unsat
        self.rupVerified = rupVerified
        self.detail = detail
    }
}

/// Phase-separated completeness finding comparing a candidate manifest against a baseline manifest.
public struct BaselineDiffFinding: Sendable, Equatable {
    public let severity: String
    public let function: String
    public let message: String

    public init(severity: String, function: String, message: String) {
        self.severity = severity
        self.function = function
        self.message = message
    }
}
