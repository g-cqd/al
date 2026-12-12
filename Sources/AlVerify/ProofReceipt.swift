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

    public init(moduleName: String, policy: SafetyPolicy, receipts: [FunctionProofReceipt]) {
        self.moduleName = moduleName
        self.policy = policy
        self.receipts = receipts
    }
}
