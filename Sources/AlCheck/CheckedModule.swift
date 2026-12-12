public import AlParse

public struct FunctionSignature: Sendable, Equatable {
    public let params: [AlType]
    public let returnType: AlType

    public init(params: [AlType], returnType: AlType) {
        self.params = params
        self.returnType = returnType
    }
}

public struct CheckDiagnostic: Sendable, Equatable {
    public let message: String
    public let functionName: String?

    public init(message: String, functionName: String? = nil) {
        self.message = message
        self.functionName = functionName
    }
}

public struct CheckedModule: Sendable {
    public let module: ModuleFile
    public let diagnostics: [CheckDiagnostic]
    public let functionTypes: [String: FunctionSignature]

    public var isValid: Bool { diagnostics.isEmpty }

    public init(
        module: ModuleFile,
        diagnostics: [CheckDiagnostic],
        functionTypes: [String: FunctionSignature]
    ) {
        self.module = module
        self.diagnostics = diagnostics
        self.functionTypes = functionTypes
    }
}
