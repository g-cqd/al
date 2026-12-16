internal import AlParse

/// Field visibility across modules. A `private` field belongs to the module that declares its type, and a non-`pub`
/// field of a standard-library type belongs to the standard library (`ModuleLoader` marks it `private` when it is
/// imported into other code). Code elsewhere may not read such a field, write it, or set it through memberwise
/// construction. Without this, any importer can forge a value that bypasses the type's initializer and its contract
/// (`PortNumber(value: 0)`, `File(fd: 2)`).
///
/// Non-`pub`, non-`private` fields stay visible between modules of the same package, as `internal` functions are.
extension Checker {
    /// `private` fields of every struct and actor declared in an imported module, by type name.
    static func foreignHiddenFields(_ module: ModuleFile) -> [String: Set<String>] {
        var hidden: [String: Set<String>] = [:]
        let end = min(module.localDeclStartIndex, module.declarations.count)
        for decl in module.declarations[..<end] {
            let fields: (String, [FieldDecl])? =
                switch decl {
                    case .structDecl(let s): (s.name, s.fields)
                    case .actorDecl(let a): (a.name, a.fields)
                    default: nil
                }
            guard let (name, list) = fields else { continue }
            let names = Set(list.filter { $0.visibility == .private }.map(\.name))
            if !names.isEmpty { hidden[name] = names }
        }
        return hidden
    }

    /// Qualified names (after overload mangling) of the `private` functions and methods declared in imported modules.
    static func foreignPrivateFunctions(_ module: ModuleFile) -> Set<String> {
        var names: Set<String> = []
        let end = min(module.localDeclStartIndex, module.declarations.count)
        for decl in module.declarations[..<end] {
            switch decl {
                case .function(let f) where f.visibility == .private: names.insert(f.name)
                case .structDecl(let s):
                    for m in s.methods where m.visibility == .private { names.insert("\(s.name).\(m.name)") }
                case .enumDecl(let e):
                    for m in e.methods where m.visibility == .private { names.insert("\(e.name).\(m.name)") }
                case .actorDecl(let a):
                    for m in a.methods where m.visibility == .private { names.insert("\(a.name).\(m.name)") }
                case .extendDecl(let x):
                    for m in x.methods where m.visibility == .private { names.insert("\(x.targetTypeName).\(m.name)") }
                default: break
            }
        }
        // Compiler-synthesized helpers (refinement checks, …) are not user declarations.
        return names.filter { !$0.split(separator: ".").contains { $0.hasPrefix("__al_") } }
    }

    /// A default argument is evaluated where the function is called, which may be another module. So in a
    /// function other modules can call, it may not use a `private` function or constant: the caller could not
    /// name it either.
    static func privateNamesInDefaultArguments(_ module: ModuleFile) -> [CheckDiagnostic] {
        let start = min(module.localDeclStartIndex, module.declarations.count)
        let local = module.declarations[start...]
        var privateTopLevel: Set<String> = []
        for case .function(let function) in local where function.visibility == .private {
            privateTopLevel.insert(function.name)
        }
        var found: [CheckDiagnostic] = []
        func check(_ function: FunctionDecl, owner: String?, privateMethods: Set<String>) {
            guard function.visibility != .private else { return }
            let qualified = owner.map { "\($0).\(function.name)" } ?? function.name
            let parameters = Set(function.params.map(\.name))
            // A constant is used by its source name and declared under its carrier's.
            func isPrivate(_ name: String, among names: Set<String>) -> Bool {
                names.contains(name) || names.contains(constantPrefix + name)
            }
            for param in function.params {
                guard let value = param.defaultValue else { continue }
                ExprWalker.visit(value) { expr in
                    let used: String? =
                        switch expr {
                            case .ident(let name), .call(.ident(let name), _, _):
                                !parameters.contains(name)
                                    && (isPrivate(name, among: privateTopLevel)
                                        || isPrivate(name, among: privateMethods))
                                    ? name : nil
                            case .member(.ident(let type), let name), .call(.member(.ident(let type), let name), _, _):
                                type == owner && isPrivate(name, among: privateMethods) ? name : nil
                            default: nil
                        }
                    guard let used else { return }
                    let shown = used.replacing(constantPrefix, with: "")
                    let message =
                        "the default value of '\(param.name)' uses '\(shown)', which is private: a default value is evaluated by the caller, so a function other modules can call may only use what they can"
                    if !found.contains(where: { $0.message == message && $0.functionName == qualified }) {
                        found.append(CheckDiagnostic(message: message, functionName: qualified))
                    }
                }
            }
        }
        for decl in local {
            let (owner, methods): (String?, [FunctionDecl]) =
                switch decl {
                    case .function(let d): (nil, [d])
                    case .structDecl(let d): (d.name, d.methods)
                    case .enumDecl(let d): (d.name, d.methods)
                    case .actorDecl(let d): (d.name, d.methods)
                    case .extendDecl(let d): (d.targetTypeName, d.methods)
                    default: (nil, [])
                }
            let privateMethods = owner == nil ? [] : Set(methods.filter { $0.visibility == .private }.map(\.name))
            for method in methods { check(method, owner: owner, privateMethods: privateMethods) }
        }
        return found
    }

    /// Qualified names (`f`, `Type.method`) of the functions declared in the module being checked.
    static func localFunctionNames(_ module: ModuleFile) -> Set<String> {
        var names: Set<String> = []
        let start = min(module.localDeclStartIndex, module.declarations.count)
        for decl in module.declarations[start...] {
            switch decl {
                case .function(let f): names.insert(f.name)
                case .structDecl(let s): for m in s.methods { names.insert("\(s.name).\(m.name)") }
                case .enumDecl(let e): for m in e.methods { names.insert("\(e.name).\(m.name)") }
                case .actorDecl(let a): for m in a.methods { names.insert("\(a.name).\(m.name)") }
                case .extendDecl(let x): for m in x.methods { names.insert("\(x.targetTypeName).\(m.name)") }
                default: break
            }
        }
        return names
    }

    /// The unspecialized name of a type or function (`HashMap__u64__u64` -> `HashMap`).
    static func unspecializedName(_ name: String) -> String {
        let chars = Array(name)
        for i in 0 ..< max(0, chars.count - 1) where chars[i] == "_" && chars[i + 1] == "_" && i > 0 {
            return String(chars[..<i])
        }
        return name
    }

    /// Whether a checked function (possibly a specialization, or a mangled overload) was written in this module.
    static func isLocalFunction(_ qualified: String, localNames: Set<String>) -> Bool {
        if localNames.contains(qualified) { return true }
        let parts = qualified.split(separator: ".", maxSplits: 1).map { unspecializedName(String($0)) }
        return localNames.contains(parts.joined(separator: "."))
    }

    static func checkFieldAccessible(typeName: String, field: String, access: String, ctx: inout FunctionContext) {
        let owner = unspecializedName(typeName)
        guard let hidden = ctx.foreignHiddenFields[owner], hidden.contains(field) else { return }
        ctx.error(
            "field '\(owner).\(field)' is not public: it cannot be \(access) outside the module that declares '\(owner)'"
        )
    }

    /// Checks every hop of a field path (`a.b.c` assigned through `target`).
    static func checkFieldPathAccessible(target: String, path: String, access: String, ctx: inout FunctionContext) {
        guard var current = ctx.env[target].flatMap(structTypeName) else { return }
        for field in path.split(separator: ".").map(String.init) {
            checkFieldAccessible(typeName: current, field: field, access: access, ctx: &ctx)
            guard let next = ctx.structLayouts[current]?.field(field).flatMap({ structTypeName($0.type) }) else {
                return
            }
            current = next
        }
    }

    /// Memberwise construction (`Type(field: …)`) in this module's code may not set a hidden field of an imported
    /// type, and may not leave one without a default unset. Checked on the source, before defaults are filled in.
    static func checkForeignMemberwiseConstruction(_ module: ModuleFile) -> [CheckDiagnostic] {
        let end = min(module.localDeclStartIndex, module.declarations.count)
        var fieldsByType: [String: [FieldDecl]] = [:]
        var methodsByType: [String: Set<String>] = [:]
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): methodsByType[s.name, default: []].formUnion(s.methods.map(\.name))
                case .actorDecl(let a): methodsByType[a.name, default: []].formUnion(a.methods.map(\.name))
                case .extendDecl(let x): methodsByType[x.targetTypeName, default: []].formUnion(x.methods.map(\.name))
                default: break
            }
        }
        for decl in module.declarations[..<end] {
            switch decl {
                case .structDecl(let s) where s.fields.contains(where: { $0.visibility == .private }):
                    fieldsByType[s.name] = s.fields
                case .actorDecl(let a) where a.fields.contains(where: { $0.visibility == .private }):
                    fieldsByType[a.name] = a.fields
                default: break
            }
        }
        guard !fieldsByType.isEmpty else { return [] }
        let found = MemberwiseViolations()
        for decl in module.declarations[end...] {
            let selfType: String? = if case .extendDecl(let x) = decl { x.targetTypeName } else { nil }
            let owner: String? =
                switch decl {
                    case .function(let f): f.name
                    case .structDecl(let s): s.name
                    case .actorDecl(let a): a.name
                    case .enumDecl(let e): e.name
                    case .extendDecl(let x): x.targetTypeName
                    case .testDecl(let t): "test \(t.name)"
                    default: nil
                }
            let rewriter = ExprRewriter { expr in
                guard case .call(.ident(let callee), _, let args) = expr else { return expr }
                let typeName = callee == "Self" ? (selfType ?? callee) : callee
                guard let fields = fieldsByType[typeName] else { return expr }
                // `T()` and `T(label: …)` are initializer sugar for `T.empty()` / `T.create(…)` when the type
                // declares them (the same rule the sugar rewrite applies): those are not memberwise.
                let methods = methodsByType[typeName] ?? []
                if args.isEmpty, methods.contains("empty") { return expr }
                let isExactMemberwise =
                    args.count == fields.count && zip(args, fields).allSatisfy { $0.label == $1.name }
                if args.contains(where: { $0.label != nil }), methods.contains("create"), !isExactMemberwise {
                    return expr
                }
                for (idx, field) in fields.enumerated() where field.visibility == .private {
                    let passed =
                        args.contains { $0.label == field.name } || (idx < args.count && args[idx].label == nil)
                    if passed || field.defaultValue == nil {
                        found.messages.append(
                            (
                                owner: owner,
                                text:
                                    "cannot construct '\(typeName)' memberwise outside the module that declares it: field '\(field.name)' is not public; use one of its initializers"
                            )
                        )
                        break
                    }
                }
                return expr
            }
            _ = rewriter.decl(decl)
        }
        return found.messages.map {
            CheckDiagnostic(message: $0.text, functionName: $0.owner, code: "field-visibility")
        }
    }
}

private final class MemberwiseViolations {
    var messages: [(owner: String?, text: String)] = []
}
