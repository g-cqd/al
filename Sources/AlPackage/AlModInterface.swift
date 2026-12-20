internal import AemiJSON
public import AlCheck
internal import AlParse
public import AlVerify
public import Foundation

/// Public signature, formal contract (`spec`), and verification receipt of one exported function.
public struct AlModFunctionSummary: Codable, Sendable, Equatable {
    public let name: String
    public let params: [String]
    public let returnType: String
    public let thrownType: String?
    public let effects: [String]
    public let requires: [String]
    public let ensures: [String]
    public let proven: Bool

    public init(
        name: String,
        params: [String],
        returnType: String,
        thrownType: String?,
        effects: [String],
        requires: [String],
        ensures: [String],
        proven: Bool
    ) {
        self.name = name
        self.params = params
        self.returnType = returnType
        self.thrownType = thrownType
        self.effects = effects
        self.requires = requires
        self.ensures = ensures
        self.proven = proven
    }
}

/// Public struct shape exported in a `.almod` module interface.
public struct AlModStructSummary: Codable, Sendable, Equatable {
    public let name: String
    public let isLinear: Bool
    public let isObservable: Bool
    public let fields: [String]
}

/// Compact `.almod` binary/JSON module interface, formal contract (`spec`), and proof summary.
///
/// Powers **proof-aware early cutoff**: downstream packages depend ONLY on `interfaceHash` (the SHA-256
/// of exported signatures, `spec` contracts, and proof status) rather than implementation bodies, so
/// body-only optimizations that preserve the proven contract skip rebuilding & re-verifying dependents.
public struct AlModInterface: Codable, Sendable, Equatable {
    public let schemaVersion: String
    public let moduleName: String
    public let policy: String
    public let allProven: Bool
    public let publicStructs: [AlModStructSummary]
    public let publicFunctions: [AlModFunctionSummary]
    public let interfaceHash: String

    /// Builds a deterministic `.almod` summary from a checked & verified module.
    public static func build(checked: CheckedModule, verification: ModuleVerificationReport) -> AlModInterface {
        let provenByFn = Dictionary(
            uniqueKeysWithValues: verification.receipts.map { ($0.functionName, $0.status == .proven) }
        )
        let localDecls = Array(checked.module.declarations.dropFirst(checked.module.localDeclStartIndex))

        var structs: [AlModStructSummary] = []
        var fns: [AlModFunctionSummary] = []

        for decl in localDecls {
            switch decl {
                case .function(let fn) where fn.visibility == .public && fn.genericParams.isEmpty:
                    fns.append(summarize(fn: fn, qualifiedName: fn.name, proven: provenByFn[fn.name] ?? false))
                case .structDecl(let sd) where sd.visibility == .public && sd.genericParams.isEmpty:
                    let fieldDescs = sd.fields.filter { $0.visibility == .public }
                        .map {
                            "\($0.isMutable ? "var" : "let") \($0.name): \($0.type)"
                        }
                    structs.append(
                        AlModStructSummary(
                            name: sd.name,
                            isLinear: sd.isLinear,
                            isObservable: sd.attributes.contains { $0.name == "Observable" },
                            fields: fieldDescs
                        )
                    )
                    for m in sd.methods where m.visibility == .public && m.genericParams.isEmpty {
                        let q = "\(sd.name).\(m.name)"
                        fns.append(summarize(fn: m, qualifiedName: q, proven: provenByFn[q] ?? false))
                    }
                default:
                    continue
            }
        }

        structs.sort { $0.name < $1.name }
        fns.sort { $0.name < $1.name }

        let modName = checked.module.name.joined(separator: ".")
        let hash = computeInterfaceHash(
            moduleName: modName,
            policy: "\(checked.module.policy)",
            allProven: verification.allProven,
            structs: structs,
            functions: fns
        )

        return AlModInterface(
            schemaVersion: "almod-v1|\(ProofCache.schemaVersion)",
            moduleName: modName,
            policy: "\(checked.module.policy)",
            allProven: verification.allProven,
            publicStructs: structs,
            publicFunctions: fns,
            interfaceHash: hash
        )
    }

    public func encodeJSON() throws -> Data {
        var enc = AemiJSON.JSONEncoder()
        enc.prettyPrinted = true
        enc.options.keyOrder = .sorted
        return try enc.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> AlModInterface {
        try AemiJSON.JSONDecoder().decode(AlModInterface.self, from: data)
    }

    private static func summarize(fn: FunctionDecl, qualifiedName: String, proven: Bool) -> AlModFunctionSummary {
        let paramDescs = fn.params.map { p in
            let lbl = p.externalLabel.map { "\($0) " } ?? ""
            return "\(lbl)\(p.mode):\(p.type)"
        }
        let effects = (fn.spec?.effects ?? []).map { "\($0)" }.sorted()
        let reqs = (fn.spec?.requires ?? []).map { String(describing: $0) }
        let enss = (fn.spec?.ensures ?? []).map { String(describing: $0) }
        return AlModFunctionSummary(
            name: qualifiedName,
            params: paramDescs,
            returnType: fn.returnType.map { "\($0)" } ?? "void",
            thrownType: fn.thrownType.map { "\($0)" },
            effects: effects,
            requires: reqs,
            ensures: enss,
            proven: proven
        )
    }

    private static func computeInterfaceHash(
        moduleName: String,
        policy: String,
        allProven: Bool,
        structs: [AlModStructSummary],
        functions: [AlModFunctionSummary]
    ) -> String {
        var canonical = "almod-v1|\(moduleName)|\(policy)|\(allProven)\n"
        for s in structs {
            canonical += "S:\(s.name):\(s.isLinear):\(s.isObservable):\(s.fields.joined(separator: ","))\n"
        }
        for f in functions {
            canonical +=
                "F:\(f.name)(\(f.params.joined(separator: ",")))->\(f.returnType)!\(f.thrownType ?? "")"
                + "|eff:\(f.effects.joined(separator: ","))|req:\(f.requires.joined(separator: ";"))"
                + "|ens:\(f.ensures.joined(separator: ";"))|proven:\(f.proven)\n"
        }
        return BuildCache.sha256Hex(Array(canonical.utf8))
    }
}
