internal import AlCheck
internal import AlParse

extension Verifier {
    /// `target.field = v` or `target.path.prop = v` where the last step is a computed property: the setter runs on the
    /// place `target[.path]` (matching the emitter, which passes that place's address).
    static func computedSetterPlace(
        target: String,
        field: String,
        env: [String: SMTBinding],
        ctx: SMTContext
    ) -> ComputedSetterPlace? {
        var segments = field.split(separator: ".").map(String.init)
        guard let property = segments.popLast() else { return nil }
        let base = segments.isEmpty ? target : "\(target).\(segments.joined(separator: "."))"
        let owner: String? =
            segments.isEmpty
            ? resolveStructOwner(name: target, env: env, ctx: ctx)
            : structFieldLayout(target: target, path: segments.joined(separator: "."), env: env, ctx: ctx)?.name
        guard let owner, let entry = ctx.functions["\(owner).__set_\(property)"] else { return nil }
        return ComputedSetterPlace(base: base, owner: owner, property: property, entry: entry)
    }

    struct ComputedSetterPlace {
        let base: String
        let owner: String
        let property: String
        let entry: (decl: FunctionDecl, sig: FunctionSignature)
    }
}
