/// Inline unit test declaration (`test "name" { ... }` returning `bool`).
public struct TestDecl: Sendable, Equatable {
    public let name: String
    public let body: BlockExpr

    public init(name: String, body: BlockExpr) {
        self.name = name
        self.body = body
    }
}

/// Top-level declaration node.
public enum Decl: Sendable, Equatable {
    case function(FunctionDecl)
    case structDecl(StructDecl)
    case enumDecl(EnumDecl)
    case comptimeBlock(BlockExpr)
    case testDecl(TestDecl)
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
    public let isExtern: Bool
    public let target: TargetArch?
    public let name: String
    public let genericParams: [GenericParam]
    public let params: [ParamDecl]
    public let returnType: TypeExpr?
    public let spec: SpecBlock?
    public let body: BlockExpr

    public init(
        isPublic: Bool,
        isExtern: Bool = false,
        target: TargetArch?,
        name: String,
        genericParams: [GenericParam],
        params: [ParamDecl],
        returnType: TypeExpr?,
        spec: SpecBlock?,
        body: BlockExpr
    ) {
        self.isPublic = isPublic
        self.isExtern = isExtern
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
