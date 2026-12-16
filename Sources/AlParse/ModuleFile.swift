/// Module-wide verification policy (`draft` < `safe` default < `proven` < `sealed`).
public enum SafetyPolicy: Int, Sendable, Equatable, Comparable {
    case draft = 0
    case safe = 1
    case proven = 2
    case sealed = 3

    public static func < (lhs: SafetyPolicy, rhs: SafetyPolicy) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Hardware or WebAssembly specialization target attached via `target(...)`.
public enum TargetArch: String, Sendable, Equatable {
    case scalar
    case neon
    case avx2
    case avx512
    case sve2
    case amx
    case metal
    case agx2
    case agx3
    case ane
    case wasm128
}

/// Module import declaration (`use al.std.crypto.blake2b`).
public struct UseDecl: Sendable, Equatable {
    public let path: [String]

    public init(path: [String]) {
        self.path = path
    }

    public var qualifiedName: String { path.joined(separator: ".") }
}

/// Top-level parsed `al` source file.
public struct ModuleFile: Sendable, Equatable {
    public let policy: SafetyPolicy
    public let isSeam: Bool
    public let name: [String]
    public let imports: [UseDecl]
    public let declarations: [Decl]
    /// Flat SoA zero-copy lossless syntax table populated by `Parser` (excluded from AST equality).
    public let syntax: AlSyntaxTable?
    /// Index in `declarations` where local (non-imported) declarations start (`0` before `ModuleLoader.resolve`).
    public let localDeclStartIndex: Int
    /// Provenance flag set exclusively by `ModuleLoader` when the file's canonical path resides inside
    /// compiler-owned `stdlib/` roots (never inferred from the user-controlled `mod` header; RT-28 HIGH-1).
    public let isTrustedStdlib: Bool

    public init(
        policy: SafetyPolicy,
        isSeam: Bool,
        name: [String],
        imports: [UseDecl] = [],
        declarations: [Decl],
        syntax: AlSyntaxTable? = nil,
        localDeclStartIndex: Int = 0,
        isTrustedStdlib: Bool = false
    ) {
        self.policy = policy
        self.isSeam = isSeam
        self.name = name
        self.imports = imports
        self.declarations = declarations
        self.syntax = syntax
        self.localDeclStartIndex = localDeclStartIndex
        self.isTrustedStdlib = isTrustedStdlib
    }

    public static func == (lhs: ModuleFile, rhs: ModuleFile) -> Bool {
        lhs.policy == rhs.policy
            && lhs.isSeam == rhs.isSeam
            && lhs.name == rhs.name
            && lhs.imports == rhs.imports
            && lhs.declarations == rhs.declarations
    }
}
