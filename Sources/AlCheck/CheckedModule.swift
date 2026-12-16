public import AlParse

public struct FunctionSignature: Sendable, Equatable {
    public let params: [AlType]
    public let paramModes: [ParamMode]
    public let returnType: AlType
    public let thrownType: AlType?
    /// Declared `async`: the function may wait, so a call to it is written `await`.
    public let isAsync: Bool

    public var isThrows: Bool { thrownType != nil }

    public init(
        params: [AlType],
        paramModes: [ParamMode] = [],
        returnType: AlType,
        thrownType: AlType? = nil,
        isAsync: Bool = false
    ) {
        self.isAsync = isAsync
        self.params = params
        self.paramModes = paramModes
        self.returnType = returnType
        self.thrownType = thrownType
    }
}

public struct StructFieldLayout: Sendable, Equatable {
    public let name: String
    public let type: AlType
    public let isMutable: Bool

    public init(name: String, type: AlType, isMutable: Bool) {
        self.name = name
        self.type = type
        self.isMutable = isMutable
    }
}

public struct StructLayout: Sendable, Equatable {
    public let name: String
    public let fields: [StructFieldLayout]
    public let isObservable: Bool
    public let isPacked: Bool
    public let isActor: Bool
    public let isLocal: Bool

    public init(
        name: String,
        fields: [StructFieldLayout],
        isObservable: Bool = false,
        isPacked: Bool = false,
        isActor: Bool = false,
        isLocal: Bool = false
    ) {
        self.name = name
        self.fields = fields
        self.isObservable = isObservable
        self.isPacked = isPacked
        self.isActor = isActor
        self.isLocal = isLocal
    }

    public func fieldIndex(_ fieldName: String) -> Int? {
        fields.firstIndex { $0.name == fieldName }
    }

    public func field(_ fieldName: String) -> StructFieldLayout? {
        fields.first { $0.name == fieldName }
    }
}

public struct EnumCaseLayout: Sendable, Equatable {
    public let name: String
    public let tag: Int64
    public let payloadType: AlType?

    public init(name: String, tag: Int64, payloadType: AlType?) {
        self.name = name
        self.tag = tag
        self.payloadType = payloadType
    }
}

public struct EnumLayout: Sendable, Equatable {
    public let name: String
    public let cases: [EnumCaseLayout]

    public init(name: String, cases: [EnumCaseLayout]) {
        self.name = name
        self.cases = cases
    }

    public func `case`(_ caseName: String) -> EnumCaseLayout? {
        cases.first { $0.name == caseName }
    }
}

public struct CheckDiagnostic: Sendable, Equatable {
    public let message: String
    public let functionName: String?
    /// Stable rule id (`heap-ownership`, `span-escape`, …); `nil` for general type errors (reported as `check`).
    public let code: String?

    public init(message: String, functionName: String? = nil, code: String? = nil) {
        self.message = message
        self.functionName = functionName
        self.code = code
    }
}

/// A resolved protocol `axiom` instantiated for a concrete conforming type (`struct` or `actor`) (AX-3).
public struct CheckedProtocolAxiom: Sendable, Equatable {
    public let protocolName: String
    public let conformingType: String
    public let axiomName: String
    public let params: [(name: String, type: AlType)]
    public let precondition: Expr?
    public let predicates: [Expr]
    public let isLocal: Bool

    public init(
        protocolName: String,
        conformingType: String,
        axiomName: String,
        params: [(name: String, type: AlType)],
        precondition: Expr?,
        predicates: [Expr],
        isLocal: Bool
    ) {
        self.protocolName = protocolName
        self.conformingType = conformingType
        self.axiomName = axiomName
        self.params = params
        self.precondition = precondition
        self.predicates = predicates
        self.isLocal = isLocal
    }

    public static func == (lhs: CheckedProtocolAxiom, rhs: CheckedProtocolAxiom) -> Bool {
        lhs.protocolName == rhs.protocolName && lhs.conformingType == rhs.conformingType
            && lhs.axiomName == rhs.axiomName && lhs.precondition == rhs.precondition
            && lhs.predicates == rhs.predicates && lhs.isLocal == rhs.isLocal
            && lhs.params.count == rhs.params.count
            && zip(lhs.params, rhs.params).allSatisfy { $0.name == $1.name && $0.type == $1.type }
    }
}

public struct CheckedModule: Sendable {
    public let module: ModuleFile
    public let diagnostics: [CheckDiagnostic]
    public let functionTypes: [String: FunctionSignature]
    public let structLayouts: [String: StructLayout]
    public let enumLayouts: [String: EnumLayout]
    public let specializedStructs: [StructDecl]
    public let specializedFunctions: [FunctionDecl]
    /// Compiler-native dense semantic side-table populated directly by `Checker.check(_:)` (zero `IndexStoreDB`).
    public let semantics: SemanticSideTable

    /// The target this module was checked for: its target conditions are already decided for it.
    public let target: TargetFacts
    /// Whether any code in the module reads a target fact. When it does, emitting for another target would
    /// ship the branches chosen for this one.
    public let readsTarget: Bool
    /// Inferred parameter types for parameterized `test "..." for x in [...]` declarations, keyed by test ordinal.
    public let testParamTypes: [Int: AlType]
    /// Ordinals of `test` declarations whose body evaluates to `void` (assertion-driven tests).
    public let voidTestOrdinals: Set<Int>
    /// Type representation `invariant { ... }` predicates keyed by nominal `struct`/`actor` name (AX-2).
    public let structInvariants: [String: [Expr]]
    /// Instantiated protocol `axiom` laws for every concrete conformance in this module (AX-3).
    public let protocolAxioms: [CheckedProtocolAxiom]

    public var isValid: Bool { diagnostics.isEmpty }

    /// Why this module cannot be emitted for `other`, or `nil` when it can.
    public func targetMismatch(with other: TargetFacts) -> String? {
        guard readsTarget else { return nil }
        let same =
            target.os == other.os && target.arch == other.arch && target.environment == other.environment
            && target.isDebug == other.isDebug
        guard !same else { return nil }
        let curBuild = target.isDebug ? "debug" : "release"
        let othBuild = other.isDebug ? "debug" : "release"
        return "the module reads 'Target' facts and was checked for "
            + "\(target.os)/\(target.arch)/\(target.environment)/\(curBuild), "
            + "not \(other.os)/\(other.arch)/\(other.environment)/\(othBuild): check it for the target it is emitted for"
    }

    public init(
        module: ModuleFile,
        diagnostics: [CheckDiagnostic],
        functionTypes: [String: FunctionSignature],
        structLayouts: [String: StructLayout] = [:],
        enumLayouts: [String: EnumLayout] = [:],
        specializedStructs: [StructDecl] = [],
        specializedFunctions: [FunctionDecl] = [],
        semantics: SemanticSideTable = .empty,
        target: TargetFacts = .host,
        readsTarget: Bool = false,
        testParamTypes: [Int: AlType] = [:],
        voidTestOrdinals: Set<Int> = [],
        structInvariants: [String: [Expr]] = [:],
        protocolAxioms: [CheckedProtocolAxiom] = []
    ) {
        self.target = target
        self.readsTarget = readsTarget
        self.testParamTypes = testParamTypes
        self.voidTestOrdinals = voidTestOrdinals
        self.structInvariants = structInvariants
        self.protocolAxioms = protocolAxioms
        self.module = module
        self.diagnostics = diagnostics
        self.functionTypes = functionTypes
        self.structLayouts = structLayouts
        self.enumLayouts = enumLayouts
        self.specializedStructs = specializedStructs
        self.specializedFunctions = specializedFunctions
        self.semantics = semantics
    }
}
