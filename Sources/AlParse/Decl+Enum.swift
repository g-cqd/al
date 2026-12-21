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
    public let conformances: [TypeExpr]
    public let cases: [EnumCaseDecl]
    public let methods: [FunctionDecl]
    public let attributes: [AttributeDecl]

    public init(
        isPublic: Bool,
        isLinear: Bool,
        isPacked: Bool,
        name: String,
        genericParams: [GenericParam],
        rawType: TypeExpr?,
        conformances: [TypeExpr] = [],
        cases: [EnumCaseDecl],
        methods: [FunctionDecl],
        attributes: [AttributeDecl] = []
    ) {
        self.isPublic = isPublic
        self.isLinear = isLinear
        self.isPacked = isPacked
        self.name = name
        self.genericParams = genericParams
        self.rawType = rawType
        self.conformances = conformances
        self.cases = cases
        self.methods = methods
        self.attributes = attributes
    }
}
