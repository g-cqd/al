internal import AlParse

/// What `al audit --sendable` reports about the public types a module declares without stating `Sendable`.
public struct SendableAudit: Sendable, Equatable {
    /// Public types that would pass as `: Sendable` today (every part of them is `Sendable`).
    public let candidates: [String]
    /// Public types that cannot say `: Sendable` as they are, each with the reason.
    public let blocked: [String: String]
    /// Generic public types: whether they can say `: Sendable` depends on their arguments.
    public let generic: [String]
    /// Candidates that hold an integer used as a memory address: they pass the checker as `Sendable` only because
    /// the address is a bare `u64`. They should move to `RawAddress` before stating anything.
    public let addressHolders: [String: [String]]
}

extension Checker {
    /// Lists the module's own public structs and payload enums that do not state `Sendable` / `unsafe Sendable`,
    /// split into those that could state `Sendable` now and those that cannot. A type is judged by what it is
    /// made of alone: another type that is merely unstated does not count against it, because it is on the list too.
    public static func auditSendable(_ checked: CheckedModule) -> SendableAudit {
        let module = checked.module
        let silent = publicTypesWithoutSendable(module)
        var linear: Set<String> = []
        var actors: Set<String> = []
        var conformances: [String: [TypeExpr]] = [:]
        var genericNames: Set<String> = []
        var natives: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .structDecl(let d):
                    if d.isLinear { linear.insert(d.name) }
                    if !d.genericParams.isEmpty { genericNames.insert(d.name) }
                    conformances[d.name, default: []] += d.conformances
                case .enumDecl(let d):
                    if d.isLinear { linear.insert(d.name) }
                    if !d.genericParams.isEmpty { genericNames.insert(d.name) }
                case .function(let d) where d.isNative:
                    natives.insert(d.name)
                case .actorDecl(let d):
                    actors.insert(d.name)
                case .extendDecl(let d):
                    conformances[d.targetTypeName, default: []] += d.conformances
                default:
                    break
            }
        }
        let facts = SendableFacts(
            linearTypes: linear,
            actorTypes: actors,
            structLayouts: checked.structLayouts,
            enumLayouts: checked.enumLayouts,
            unsafeSendable: typesAssertedSendable(conformances),
            publicWithoutSendable: []
        )
        let start = min(module.localDeclStartIndex, module.declarations.count)
        var candidates: [String] = []
        var blocked: [String: String] = [:]
        var generic: [String] = []
        var addressHolders: [String: [String]] = [:]
        for decl in module.declarations[start...] {
            let name: String
            let type: AlType
            switch decl {
                case .structDecl(let d):
                    name = d.name
                    type = d.isLinear ? .linear(d.name) : .structType(d.name)
                case .enumDecl(let d):
                    name = d.name
                    type = .enumType(d.name)
                default:
                    continue
            }
            guard silent.contains(name) else { continue }
            if genericNames.contains(name) {
                generic.append(name)
            } else if let why = whyNotSendable(type, facts, visiting: []) {
                blocked[name] = why
            } else {
                candidates.append(name)
                if case .structDecl(let d) = decl {
                    let held = addressFields(of: d, natives: natives)
                    if !held.isEmpty { addressHolders[name] = held }
                }
            }
        }
        return SendableAudit(
            candidates: candidates,
            blocked: blocked,
            generic: generic,
            addressHolders: addressHolders
        )
    }

    /// Whether a call leaves the language's own memory model: a `native fun`, or an `UnsafeRawBuffer`, `ObjC`, `Gpu`
    /// or `Ane` intrinsic.
    private static func reachesOutside(_ callee: Expr, natives: Set<String>) -> Bool {
        switch callee {
            case .ident(let name): natives.contains(name)
            case .member(.ident(let base), _): ["UnsafeRawBuffer", "ObjC", "Gpu", "Ane"].contains(base)
            default: false
        }
    }

    private static let addressWords = [
        "ptr", "addr", "buf", "handle", "base", "mem", "storage", "slab", "socket", "pool"
    ]

    /// The integer fields of `decl` that look like memory addresses: named like one, or handed by a method to an
    /// native or `UnsafeRawBuffer`/`ObjC` call.
    private static func addressFields(of decl: StructDecl, natives: Set<String>) -> [String] {
        let integers = decl.fields.filter { field in
            if case .named(let type, _) = field.type { return type == "u64" || type == "usize" }
            return false
        }
        var found: Set<String> = []
        for field in integers where addressWords.contains(where: { field.name.lowercased().contains($0) }) {
            found.insert(field.name)
        }
        let names = Set(integers.map(\.name))
        // A type with a method that gives something back owns a resource: every integer it holds is suspect.
        let releases = ["free", "release", "destroy", "close", "deallocate", "dispose"]
        if decl.methods.contains(where: { releases.contains($0.name) }) {
            for field in integers { found.insert(field.name) }
        }
        for method in decl.methods {
            ExprWalker.visit(method.body) { expr in
                guard case .call(let callee, _, let args) = expr, reachesOutside(callee, natives: natives) else {
                    return
                }
                for arg in args {
                    if case .member(.ident("self"), let field) = arg.value, names.contains(field) {
                        found.insert(field)
                    }
                }
            }
        }
        return found.sorted()
    }
}
