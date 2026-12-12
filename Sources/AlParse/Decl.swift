/// Compile-time actor isolation domain (Swift 6.2 `SE-0461` + custom `global actor` semantics).
public enum ActorIsolation: Sendable, Equatable {
    /// Inherits the caller's actor isolation by default (zero accidental thread hops).
    case inherited
    /// Explicitly opts off the caller's actor onto the global cooperative thread pool (`#concurrent`).
    case concurrent
    /// Serialized on a specific named global actor (`#MainActor`, `#DatabaseActor`, etc.).
    case actor(String)
}

/// Actor declaration (`pub actor Cache { ... }` or `pub global actor MainActor { ... }`).
public struct ActorDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isGlobal: Bool
    public let name: String
    public let genericParams: [GenericParam]
    public let fields: [FieldDecl]
    public let methods: [FunctionDecl]

    public init(
        isPublic: Bool,
        isGlobal: Bool,
        name: String,
        genericParams: [GenericParam],
        fields: [FieldDecl],
        methods: [FunctionDecl]
    ) {
        self.isPublic = isPublic
        self.isGlobal = isGlobal
        self.name = name
        self.genericParams = genericParams
        self.fields = fields
        self.methods = methods
    }
}

/// Inline unit test declaration supporting traits (`serialized`, `async`, `throws`)
/// and parameterized cases (`test "name" for x in [1, 2, 3] { ... }`).
public struct TestDecl: Sendable, Equatable {
    public let name: String
    public let isSerialized: Bool
    public let isAsync: Bool
    public let isThrows: Bool
    public let paramName: String?
    public let paramCases: [Expr]
    public let body: BlockExpr

    public init(
        name: String,
        isSerialized: Bool = false,
        isAsync: Bool = false,
        isThrows: Bool = false,
        paramName: String? = nil,
        paramCases: [Expr] = [],
        body: BlockExpr
    ) {
        self.name = name
        self.isSerialized = isSerialized
        self.isAsync = isAsync
        self.isThrows = isThrows
        self.paramName = paramName
        self.paramCases = paramCases
        self.body = body
    }
}

/// Named test suite grouping (`[serialized] suite "Name" { test ... }`).
public struct SuiteDecl: Sendable, Equatable {
    public let name: String
    public let isSerialized: Bool
    public let tests: [TestDecl]

    public init(name: String, isSerialized: Bool = false, tests: [TestDecl]) {
        self.name = name
        self.isSerialized = isSerialized
        self.tests = tests
    }
}

/// Top-level declaration node.
public enum Decl: Sendable, Equatable {
    case function(FunctionDecl)
    case structDecl(StructDecl)
    case enumDecl(EnumDecl)
    case actorDecl(ActorDecl)
    case comptimeBlock(BlockExpr)
    case testDecl(TestDecl)
    case suiteDecl(SuiteDecl)
}

public struct GenericParam: Sendable, Equatable {
    public let isComptime: Bool
    public let name: String
    public let constraint: TypeExpr?

    public init(isComptime: Bool, name: String, constraint: TypeExpr?) {
        self.isComptime = isComptime
        self.name = name
        self.constraint = constraint
    }
}

public enum ParamMode: Sendable, Equatable {
    case borrow
    case mut
    case move
    case out
    case comptime
}

public struct ParamDecl: Sendable, Equatable {
    public let externalLabel: String?
    public let name: String
    public let mode: ParamMode
    public let type: TypeExpr
    public let defaultValue: Expr?

    public init(externalLabel: String?, name: String, mode: ParamMode, type: TypeExpr, defaultValue: Expr?) {
        self.externalLabel = externalLabel
        self.name = name
        self.mode = mode
        self.type = type
        self.defaultValue = defaultValue
    }
}

public struct FunctionDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isNative: Bool
    public let nativeABI: String?
    public let isAsync: Bool
    public let isThrows: Bool
    public let isolation: ActorIsolation
    public let target: TargetArch?
    public let name: String
    public let genericParams: [GenericParam]
    public let params: [ParamDecl]
    public let returnType: TypeExpr?
    public let spec: SpecBlock?
    public let body: BlockExpr

    public init(
        isPublic: Bool,
        isNative: Bool = false,
        nativeABI: String? = nil,
        isAsync: Bool = false,
        isThrows: Bool = false,
        isolation: ActorIsolation = .inherited,
        target: TargetArch?,
        name: String,
        genericParams: [GenericParam],
        params: [ParamDecl],
        returnType: TypeExpr?,
        spec: SpecBlock?,
        body: BlockExpr
    ) {
        self.isPublic = isPublic
        self.isNative = isNative
        self.nativeABI = nativeABI
        self.isAsync = isAsync
        self.isThrows = isThrows
        self.isolation = isolation
        self.target = target
        self.name = name
        self.genericParams = genericParams
        self.params = params
        self.returnType = returnType
        self.spec = spec
        self.body = body
    }
}

public struct FieldDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isMutable: Bool
    public let name: String
    public let type: TypeExpr
    public let defaultValue: Expr?

    public init(isPublic: Bool, isMutable: Bool, name: String, type: TypeExpr, defaultValue: Expr?) {
        self.isPublic = isPublic
        self.isMutable = isMutable
        self.name = name
        self.type = type
        self.defaultValue = defaultValue
    }
}

public struct StructDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isLinear: Bool
    public let isPacked: Bool
    public let name: String
    public let genericParams: [GenericParam]
    public let fields: [FieldDecl]
    public let methods: [FunctionDecl]

    public init(
        isPublic: Bool,
        isLinear: Bool,
        isPacked: Bool,
        name: String,
        genericParams: [GenericParam],
        fields: [FieldDecl],
        methods: [FunctionDecl]
    ) {
        self.isPublic = isPublic
        self.isLinear = isLinear
        self.isPacked = isPacked
        self.name = name
        self.genericParams = genericParams
        self.fields = fields
        self.methods = methods
    }
}

public struct EnumPayloadField: Sendable, Equatable {
    public let label: String?
    public let type: TypeExpr

    public init(label: String?, type: TypeExpr) {
        self.label = label
        self.type = type
    }
}

public struct EnumCaseDecl: Sendable, Equatable {
    public let name: String
    public let payload: [EnumPayloadField]
    public let rawValue: Expr?

    public init(name: String, payload: [EnumPayloadField], rawValue: Expr?) {
        self.name = name
        self.payload = payload
        self.rawValue = rawValue
    }
}

public struct EnumDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isLinear: Bool
    public let isPacked: Bool
    public let name: String
    public let genericParams: [GenericParam]
    public let rawType: TypeExpr?
    public let cases: [EnumCaseDecl]
    public let methods: [FunctionDecl]

    public init(
        isPublic: Bool,
        isLinear: Bool,
        isPacked: Bool,
        name: String,
        genericParams: [GenericParam],
        rawType: TypeExpr?,
        cases: [EnumCaseDecl],
        methods: [FunctionDecl]
    ) {
        self.isPublic = isPublic
        self.isLinear = isLinear
        self.isPacked = isPacked
        self.name = name
        self.genericParams = genericParams
        self.rawType = rawType
        self.cases = cases
        self.methods = methods
    }
}
