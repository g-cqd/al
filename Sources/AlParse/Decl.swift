/// Swift-style 4-level access control:
///   - `private`: file- or enclosing-type-scoped (emits LLVM `internal` linkage)
///   - default (`internal`): module-scoped across all files declaring the same `mod`
///   - `package`: shared across modules inside the same `al.toml` package
///   - `pub` (`public`): exported outside the package & audited by `proven`/`sealed`/`seam`
public enum Visibility: Int, Sendable, Equatable, Comparable {
    case `private` = 0
    case `internal` = 1
    case `package` = 2
    case `public` = 3

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Compile-time actor isolation domain (Swift 6.4 `SE-0461` + custom `global actor` semantics).
public enum ActorIsolation: Sendable, Equatable {
    /// Inherits the enclosing type/caller isolation by default (zero accidental thread hops).
    case inherited
    /// Explicitly opts a synchronous or pure method out of its enclosing actor / `isolated(...)` struct.
    case nonisolated
    /// Explicitly opts an `async` method off the caller's actor onto the global cooperative thread pool.
    case concurrent
    /// Serialized on a specific named global actor (`isolated(main)`, `isolated(DatabaseActor)`, etc.).
    case actor(String)

    /// Canonical actor key equating `isolated(main)` with `isolated(MainActor)`.
    public var canonicalActorName: String? {
        guard case .actor(let raw) = self else { return nil }
        return raw == "main" ? "MainActor" : raw
    }

    public func matchesDomain(_ other: ActorIsolation) -> Bool {
        if let lhs = canonicalActorName, let rhs = other.canonicalActorName {
            return lhs == rhs
        }
        return self == other
    }
}

/// Associated type requirement inside a protocol (`associatedtype Body: View` or `type Body: View`).
public struct AssociatedTypeDecl: Sendable, Equatable {
    public let name: String
    public let constraint: TypeExpr?

    public init(name: String, constraint: TypeExpr? = nil) {
        self.name = name
        self.constraint = constraint
    }
}

/// Conditional conformance constraint in `extend Box<T>: Proto where T: OtherProto`.
public struct WhereConstraint: Sendable, Equatable {
    public let typeParam: String
    public let protocolName: String

    public init(typeParam: String, protocolName: String) {
        self.typeParam = typeParam
        self.protocolName = protocolName
    }
}

/// Protocol (behavioral interface) declaration (`pub protocol Instant { ... }`).
/// A relational algebraic law declared inside a `protocol` (`axiom name(a: Self, b: Self) [where guard] { pred ... }`).
public struct ProtocolAxiomDecl: Sendable, Equatable {
    public let name: String
    public let params: [ParamDecl]
    public let precondition: Expr?
    public let predicates: [Expr]

    public init(
        name: String,
        params: [ParamDecl],
        precondition: Expr? = nil,
        predicates: [Expr]
    ) {
        self.name = name
        self.params = params
        self.precondition = precondition
        self.predicates = predicates
    }
}

public struct ProtocolDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let name: String
    public let genericParams: [GenericParam]
    public let inheritedProtocols: [TypeExpr]
    public let associatedTypes: [AssociatedTypeDecl]
    public let requirements: [FunctionDecl]
    public let axioms: [ProtocolAxiomDecl]

    public init(
        isPublic: Bool,
        name: String,
        genericParams: [GenericParam],
        inheritedProtocols: [TypeExpr] = [],
        associatedTypes: [AssociatedTypeDecl] = [],
        requirements: [FunctionDecl],
        axioms: [ProtocolAxiomDecl] = []
    ) {
        self.isPublic = isPublic
        self.name = name
        self.genericParams = genericParams
        self.inheritedProtocols = inheritedProtocols
        self.associatedTypes = associatedTypes
        self.requirements = requirements
        self.axioms = axioms
    }
}

/// Type extension & retroactive/conditional conformance (`extend Type[<T>][: Proto] [where T: P] { ... }`).
public struct ExtendDecl: Sendable, Equatable {
    public let targetTypeName: String
    public let genericParams: [GenericParam]
    public let isolation: ActorIsolation
    public let conformances: [TypeExpr]
    public let whereConstraints: [WhereConstraint]
    public let methods: [FunctionDecl]

    public init(
        targetTypeName: String,
        genericParams: [GenericParam] = [],
        isolation: ActorIsolation = .inherited,
        conformances: [TypeExpr] = [],
        whereConstraints: [WhereConstraint] = [],
        methods: [FunctionDecl]
    ) {
        self.targetTypeName = targetTypeName
        self.genericParams = genericParams
        self.isolation = isolation
        self.conformances = conformances
        self.whereConstraints = whereConstraints
        self.methods = methods
    }
}

/// Actor declaration (`pub actor Cache { ... }` or `pub global actor MainActor { ... }`).
public struct ActorDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let isGlobal: Bool
    public let name: String
    public let genericParams: [GenericParam]
    public let conformances: [TypeExpr]
    public let fields: [FieldDecl]
    public let methods: [FunctionDecl]
    public let invariants: [Expr]

    public init(
        isPublic: Bool,
        isGlobal: Bool,
        name: String,
        genericParams: [GenericParam],
        conformances: [TypeExpr] = [],
        fields: [FieldDecl],
        methods: [FunctionDecl],
        invariants: [Expr] = []
    ) {
        self.isPublic = isPublic
        self.isGlobal = isGlobal
        self.name = name
        self.genericParams = genericParams
        self.conformances = conformances
        self.fields = fields
        self.methods = methods
        self.invariants = invariants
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

/// Actor state-machine transition rule (`state idle -> open | closed`).
public struct SessionTransition: Sendable, Equatable {
    public let from: String
    public let targets: [String]

    public init(from: String, targets: [String]) {
        self.from = from
        self.targets = targets
    }
}

/// Actor state-machine `session` declaration verified unboundedly by `AemiFormal.Symbolic` (IC3/PDR).
public struct SessionDecl: Sendable, Equatable {
    public let isPublic: Bool
    public let name: String
    public let states: [String]
    public let transitions: [SessionTransition]
    public let forbiddenStates: [String]

    public init(
        isPublic: Bool,
        name: String,
        states: [String],
        transitions: [SessionTransition],
        forbiddenStates: [String] = []
    ) {
        self.isPublic = isPublic
        self.name = name
        self.states = states
        self.transitions = transitions
        self.forbiddenStates = forbiddenStates
    }
}

/// Top-level declaration node.
public enum Decl: Sendable, Equatable {
    case function(FunctionDecl)
    case structDecl(StructDecl)
    case enumDecl(EnumDecl)
    case actorDecl(ActorDecl)
    case protocolDecl(ProtocolDecl)
    case sessionDecl(SessionDecl)
    case extendDecl(ExtendDecl)
    case comptimeBlock(BlockExpr)
    case testDecl(TestDecl)
    case suiteDecl(SuiteDecl)
    case typeAlias(TypeAliasDecl)
    case macroDecl(MacroDecl)
}

/// Top-level type alias or verified refinement subtype:
/// `pub type Port = u16 where value >= 1 && value <= 65535`
public struct TypeAliasDecl: Sendable, Equatable {
    public let visibility: Visibility
    public let name: String
    public let underlying: TypeExpr
    public let wherePredicate: Expr?

    public var isPublic: Bool { visibility == .public }

    public init(visibility: Visibility, name: String, underlying: TypeExpr, wherePredicate: Expr? = nil) {
        self.visibility = visibility
        self.name = name
        self.underlying = underlying
        self.wherePredicate = wherePredicate
    }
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
    public let isGhost: Bool
    public let isVariadic: Bool
    /// Written `name: sendable (A) -> B`: the function may run the value on other tasks, so a closure given
    /// for it may only capture what tasks can share.
    public let isSendable: Bool

    public init(
        externalLabel: String?,
        name: String,
        mode: ParamMode,
        type: TypeExpr,
        defaultValue: Expr?,
        isGhost: Bool = false,
        isVariadic: Bool = false,
        isSendable: Bool = false
    ) {
        self.isSendable = isSendable
        self.externalLabel = externalLabel
        self.name = name
        self.mode = mode
        self.type = type
        self.defaultValue = defaultValue
        self.isGhost = isGhost
        self.isVariadic = isVariadic
    }
}

public struct FunctionDecl: Sendable, Equatable {
    public let visibility: Visibility
    public var isPublic: Bool { visibility == .public }
    public let isNative: Bool
    public let nativeABI: String?
    public let isAsync: Bool
    public let isThrows: Bool
    public let thrownType: TypeExpr?
    public let isolation: ActorIsolation
    public let target: TargetArch?
    public let name: String
    public let genericParams: [GenericParam]
    public let params: [ParamDecl]
    public let returnType: TypeExpr?
    public let spec: SpecBlock?
    public let body: BlockExpr
    /// Declared `static fun` in a type body (Family 1). Members without it and without a receiver are legacy
    /// implicit-static until a protocol requirement or the P3 cutover gives them one.
    public let isStatic: Bool
    public let attributes: [AttributeDecl]

    public init(
        visibility: Visibility? = nil,
        isPublic: Bool = false,
        isNative: Bool = false,
        nativeABI: String? = nil,
        isAsync: Bool = false,
        isThrows: Bool = false,
        thrownType: TypeExpr? = nil,
        isolation: ActorIsolation = .inherited,
        target: TargetArch?,
        name: String,
        genericParams: [GenericParam],
        params: [ParamDecl],
        returnType: TypeExpr?,
        spec: SpecBlock?,
        body: BlockExpr,
        isStatic: Bool = false,
        attributes: [AttributeDecl] = []
    ) {
        self.visibility = visibility ?? (isPublic ? .public : .internal)
        self.isStatic = isStatic
        self.attributes = attributes
        self.isNative = isNative
        self.nativeABI = nativeABI
        self.isAsync = isAsync
        self.isThrows = isThrows || thrownType != nil
        self.thrownType = thrownType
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
    public let visibility: Visibility
    public var isPublic: Bool { visibility == .public }
    public let isMutable: Bool
    public let name: String
    public let type: TypeExpr
    public let defaultValue: Expr?
    public let attributes: [AttributeDecl]

    public init(
        visibility: Visibility? = nil,
        isPublic: Bool = false,
        isMutable: Bool,
        name: String,
        type: TypeExpr,
        defaultValue: Expr?,
        attributes: [AttributeDecl] = []
    ) {
        self.visibility = visibility ?? (isPublic ? .public : .internal)
        self.isMutable = isMutable
        self.name = name
        self.type = type
        self.defaultValue = defaultValue
        self.attributes = attributes
    }
}

public struct StructDecl: Sendable, Equatable {
    public let visibility: Visibility
    public var isPublic: Bool { visibility == .public }
    public let isLinear: Bool
    public let isPacked: Bool
    public let isLocal: Bool
    public let isImportedSpecialization: Bool
    public let isolation: ActorIsolation
    public let name: String
    public let genericParams: [GenericParam]
    public let conformances: [TypeExpr]
    public let typeAliases: [String: TypeExpr]
    public let fields: [FieldDecl]
    public let methods: [FunctionDecl]
    public let invariants: [Expr]
    public let attributes: [AttributeDecl]

    public init(
        visibility: Visibility? = nil,
        isPublic: Bool = false,
        isLinear: Bool,
        isPacked: Bool,
        isLocal: Bool = false,
        isImportedSpecialization: Bool = false,
        isolation: ActorIsolation = .inherited,
        name: String,
        genericParams: [GenericParam],
        conformances: [TypeExpr] = [],
        typeAliases: [String: TypeExpr] = [:],
        fields: [FieldDecl],
        methods: [FunctionDecl],
        invariants: [Expr] = [],
        attributes: [AttributeDecl] = []
    ) {
        self.visibility = visibility ?? (isPublic ? .public : .internal)
        self.isLinear = isLinear
        self.isPacked = isPacked
        self.isLocal = isLocal
        self.isImportedSpecialization = isImportedSpecialization
        self.isolation = isolation
        self.name = name
        self.genericParams = genericParams
        self.conformances = conformances
        self.typeAliases = typeAliases
        self.fields = fields
        self.methods = methods
        self.invariants = invariants
        self.attributes = attributes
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
