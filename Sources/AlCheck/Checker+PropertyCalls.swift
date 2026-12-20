internal import AlParse

extension Checker {
    /// `x.name(...)` where `name` is a computed property of `x`'s type (and no method of that name exists) is an error,
    /// not a silent call to nothing. Returns the property's type to keep later diagnostics quiet.
    static func rejectPropertyCall(
        _ receiverType: AlType?,
        _ name: String,
        ctx: inout FunctionContext
    ) -> AlType? {
        guard let receiverType else { return nil }
        let owner: String
        if let structOwner = structTypeName(receiverType) {
            owner = structOwner
        } else if case .enumType(let enumOwner) = receiverType.unwrappedSecret {
            owner = enumOwner
        } else {
            return nil
        }
        guard ctx.fnSigs["\(owner).\(name)"] == nil else { return nil }
        let getter = ctx.fnSigs["\(owner).__get_\(name)"]
        guard getter != nil || ctx.fnSigs["\(owner).__set_\(name)"] != nil else { return nil }
        ctx.error("'\(name)' is a property of '\(owner)', not a method: write '.\(name)' without '()'")
        return getter?.returnType ?? .void
    }

    /// A computed property and a method of the same name in one type (including its `extend`s) are rejected at the
    /// declaration: `x.name` and `x.name(...)` would otherwise name different members (the self-hosted compiler agrees).
    static func propertyMethodClashes(_ module: ModuleFile) -> [CheckDiagnostic] {
        var methods: [String: Set<String>] = [:]
        var properties: [String: Set<String>] = [:]
        func record(_ owner: String, _ members: [FunctionDecl]) {
            for m in members {
                if let prop = computedPropertyName(m.name) {
                    properties[owner, default: []].insert(prop)
                } else if !m.name.hasPrefix("__") {
                    methods[owner, default: []].insert(m.name)
                }
            }
        }
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): record(s.name, s.methods)
                case .enumDecl(let e): record(e.name, e.methods)
                case .actorDecl(let a): record(a.name, a.methods)
                case .extendDecl(let x): record(x.targetTypeName, x.methods)
                default: break
            }
        }
        return properties.keys.sorted()
            .flatMap { owner in
                (properties[owner] ?? []).intersection(methods[owner] ?? []).sorted()
                    .map { name in
                        CheckDiagnostic(
                            message: "'\(owner).\(name)' is declared both as a computed property and as a method",
                            functionName: owner
                        )
                    }
            }
    }

    /// Strips synthesized computed-property prefixes (`__get_` / `__set_`) for user-facing diagnostics (`t17`).
    static func humanMemberName(_ name: String) -> String {
        name.replacing(".__get_", with: ".")
            .replacing(".__set_", with: ".")
            .replacing("__get_", with: "")
            .replacing("__set_", with: "")
    }

    private static func computedPropertyName(_ member: String) -> String? {
        for prefix in ["__get_", "__set_"] where member.hasPrefix(prefix) {
            return String(member.dropFirst(prefix.count))
        }
        return nil
    }
}
