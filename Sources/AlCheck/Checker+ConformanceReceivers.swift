internal import AlParse

/// Family 1 conformance receivers: a member `fun` that satisfies a non-`static` protocol requirement is an instance
/// method, even when its body never names `self` (`pub fun value() -> i32 { 7 }`). Without this, the legacy rule
/// (no `self` named, so implicitly static) rejects valid Swift-style conformances.
extension Checker {
    static func synthesizeConformanceReceivers(_ module: ModuleFile) -> ModuleFile {
        let instanceRequirements = protocolInstanceRequirements(module)
        guard !instanceRequirements.isEmpty else { return module }
        let conformances = typeConformances(module)
        let declarations = module.declarations.map { decl -> Decl in
            func receivers(_ owner: String, _ extra: [TypeExpr], _ methods: [FunctionDecl]) -> [FunctionDecl] {
                let protocols = (conformances[owner] ?? []).union(extra.compactMap(protocolName))
                let names = protocols.reduce(into: Set<String>()) { $0.formUnion(instanceRequirements[$1] ?? []) }
                return methods.map { names.contains($0.name) ? withBorrowedReceiver($0) : $0 }
            }
            switch decl {
                case .structDecl(let s):
                    return .structDecl(s.withMembers(fields: s.fields, methods: receivers(s.name, [], s.methods)))
                case .enumDecl(let e):
                    return .enumDecl(e.withMethods(receivers(e.name, [], e.methods)))
                case .actorDecl(let a):
                    return .actorDecl(a.withMembers(fields: a.fields, methods: receivers(a.name, [], a.methods)))
                case .extendDecl(let x):
                    return .extendDecl(x.withMethods(receivers(x.targetTypeName, x.conformances, x.methods)))
                default:
                    return decl
            }
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    private static func protocolName(_ type: TypeExpr) -> String? {
        if case .named(let name, _) = type { return name }
        return nil
    }

    /// Every protocol's instance-requirement names, including those inherited from parent protocols.
    private static func protocolInstanceRequirements(_ module: ModuleFile) -> [String: Set<String>] {
        var own: [String: Set<String>] = [:]
        var parents: [String: [String]] = [:]
        for case .protocolDecl(let p) in module.declarations {
            own[p.name] = Set(p.requirements.filter { $0.params.first?.name == "self" }.map(\.name))
            parents[p.name] = p.inheritedProtocols.compactMap(protocolName)
        }
        var closed: [String: Set<String>] = [:]
        for name in own.keys {
            var seen: Set<String> = []
            var stack = [name]
            var names: Set<String> = []
            while let next = stack.popLast() {
                guard seen.insert(next).inserted else { continue }
                names.formUnion(own[next] ?? [])
                stack += parents[next] ?? []
            }
            if !names.isEmpty { closed[name] = names }
        }
        return closed
    }

    /// Protocols each type conforms to through its declaration or any `extend Type: P`.
    private static func typeConformances(_ module: ModuleFile) -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): out[s.name, default: []].formUnion(s.conformances.compactMap(protocolName))
                case .actorDecl(let a): out[a.name, default: []].formUnion(a.conformances.compactMap(protocolName))
                case .extendDecl(let x):
                    out[x.targetTypeName, default: []].formUnion(x.conformances.compactMap(protocolName))
                default: break
            }
        }
        return out
    }

    /// A legacy receiver-less, non-`static` member gains the implicit borrowing `self: Self`.
    private static func withBorrowedReceiver(_ fn: FunctionDecl) -> FunctionDecl {
        guard !fn.isStatic, fn.name != "init", fn.params.first?.name != "self" else { return fn }
        let receiver = ParamDecl(
            externalLabel: "_",
            name: "self",
            mode: .borrow,
            type: .named(name: "Self", args: []),
            defaultValue: nil
        )
        return fn.with(genericParams: fn.genericParams, params: [receiver] + fn.params, body: fn.body)
    }
}
