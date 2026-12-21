internal import AlParse

extension ModuleLoader {
    /// A `private` top-level function or constant belongs to its module. Merged into an importer under its own
    /// name, it would collide with, or be mistaken for, a declaration of the same name elsewhere; left out, the
    /// module's public functions that use it would no longer compile. So the name is replaced, everywhere it
    /// occurs in the module, by one no other module can write.
    ///
    /// The replacement is a consistent renaming of the identifier: every use and every binder of that name in
    /// the module (parameters, locals, loop and closure variables, pattern and catch bindings) is renamed
    /// together, so a local that hides the private declaration still hides it, and nothing needs to know which
    /// use means which. Member names, argument labels and types are not identifiers in this sense and stay.
    static func scopingPrivateDeclarations(_ declarations: [Decl], moduleName: String) -> [Decl] {
        let prefix = Parser.constantPrefix
        func sourceName(_ function: FunctionDecl) -> String {
            function.name.hasPrefix(prefix) ? String(function.name.dropFirst(prefix.count)) : function.name
        }
        // Each segment carries its length, so `a.b_c` and `a_b.c` cannot give the same scope.
        let scope =
            "__private_" + moduleName.split(separator: ".").map { "\($0.count)\($0)" }.joined(separator: "_") + "__"
        var privateNames: Set<String> = []
        var otherNames: Set<String> = []
        for case .function(let function) in declarations {
            // A native function is named by its symbol, which is not the module's to change.
            if function.visibility == .private, !function.isNative {
                privateNames.insert(sourceName(function))
            } else {
                otherNames.insert(sourceName(function))
            }
        }
        // A name shared with a function importers can call stays as written.
        privateNames.subtract(otherNames)
        guard !privateNames.isEmpty else { return declarations }
        let renamed = Dictionary(uniqueKeysWithValues: privateNames.map { ($0, scope + $0) })
        // Inside a type, a bare name is first a member of the type: such a name is left alone there.
        var memberNames: [String: Set<String>] = [:]
        for decl in declarations {
            let (owner, methods): (String, [FunctionDecl]) =
                switch decl {
                    case .structDecl(let d): (d.name, d.methods)
                    case .enumDecl(let d): (d.name, d.methods)
                    case .actorDecl(let d): (d.name, d.methods)
                    case .extendDecl(let d): (d.targetTypeName, d.methods)
                    default: ("", [])
                }
            memberNames[owner, default: []].formUnion(methods.map(sourceName))
        }
        return declarations.map { decl -> Decl in
            switch decl {
                case .function(let d):
                    let renamer = PrivateNameRenamer(renamed)
                    var function = renamer.function(d)
                    if d.visibility == .private, !d.isNative, let scoped = renamed[sourceName(d)] {
                        function = function.named((d.name.hasPrefix(prefix) ? prefix : "") + scoped)
                    }
                    return .function(function)
                case .structDecl(let d):
                    let renamer = PrivateNameRenamer(renamed.filter { memberNames[d.name]?.contains($0.key) != true })
                    guard
                        case .structDecl(let fields) = renamer.rewriter.decl(
                            .structDecl(d.withMembers(fields: d.fields, methods: []))
                        )
                    else { return decl }
                    return .structDecl(
                        fields.withMembers(fields: fields.fields, methods: d.methods.map(renamer.function))
                    )
                case .enumDecl(let d):
                    let renamer = PrivateNameRenamer(renamed.filter { memberNames[d.name]?.contains($0.key) != true })
                    return .enumDecl(d.withMethods(d.methods.map(renamer.function)))
                case .actorDecl(let d):
                    let renamer = PrivateNameRenamer(renamed.filter { memberNames[d.name]?.contains($0.key) != true })
                    return .actorDecl(d.withMembers(fields: d.fields, methods: d.methods.map(renamer.function)))
                case .extendDecl(let d):
                    let names = renamed.filter { memberNames[d.targetTypeName]?.contains($0.key) != true }
                    let renamer = PrivateNameRenamer(names)
                    return .extendDecl(d.withMethods(d.methods.map(renamer.function)))
                default:
                    return PrivateNameRenamer(renamed).rewriter.decl(decl)
            }
        }
    }
}

/// Renames every occurrence of a set of identifiers, uses and binders alike.
private final class PrivateNameRenamer {
    let names: [String: String]
    private(set) var rewriter = ExprRewriter { $0 }

    init(_ names: [String: String]) {
        self.names = names
        rewriter = ExprRewriter(
            blocks: { [unowned self] block in
                BlockExpr(
                    statements: block.statements.map { self.renamingBinders(self.rewriter.stmt($0)) },
                    trailingExpr: block.trailingExpr.map(self.rewriter.expr),
                    isUnsafe: block.isUnsafe
                )
            },
            { [unowned self] expr in
                switch expr {
                    case .ident(let name):
                        return .ident(self.renamed(name))
                    case .closure(let params, let body):
                        return .closure(params: params.map(self.renamed), body: body)
                    case .doCatch(let body, let binding, let catchBody):
                        return .doCatch(body: body, errorBinding: binding.map(self.renamed), catchBody: catchBody)
                    case .switchExpr(let subject, let arms):
                        return .switchExpr(subject: subject, arms: arms.map(self.renamingBindings))
                    default:
                        return expr
                }
            }
        )
    }

    func renamed(_ name: String) -> String { names[name] ?? name }

    /// The function with the names replaced in its body, contracts and parameters. A renamed parameter keeps
    /// the label callers write.
    func function(_ function: FunctionDecl) -> FunctionDecl {
        let rewritten = rewriter.function(function)
        guard rewritten.params.contains(where: { names[$0.name] != nil }) else { return rewritten }
        return rewritten.withParams(
            rewritten.params.map { param in
                guard let scoped = names[param.name] else { return param }
                return ParamDecl(
                    externalLabel: param.externalLabel ?? param.name,
                    name: scoped,
                    mode: param.mode,
                    type: param.type,
                    defaultValue: param.defaultValue,
                    isGhost: param.isGhost,
                    isVariadic: param.isVariadic,
                    isSendable: param.isSendable
                )
            }
        )
    }

    private func renamingBindings(_ arm: SwitchArm) -> SwitchArm {
        let patterns = arm.patterns.map { pattern -> Pattern in
            guard case .enumCase(let name, let bindings) = pattern else { return pattern }
            return .enumCase(name: name, bindings: bindings.map(renamed))
        }
        return SwitchArm(patterns: patterns, guardExpr: arm.guardExpr, isDefault: arm.isDefault, body: arm.body)
    }

    private func renamingBinders(_ stmt: Stmt) -> Stmt {
        switch stmt {
            case .letBind(let name, let type, let value):
                return .letBind(name: renamed(name), type: type, value: value)
            case .varBind(let name, let type, let value):
                return .varBind(name: renamed(name), type: type, value: value)
            case .asyncLetBind(let name, let type, let value):
                return .asyncLetBind(name: renamed(name), type: type, value: value)
            case .ghostBind(let name, let type, let value):
                return .ghostBind(name: renamed(name), type: type, value: value)
            case .assign(let target, let op, let value):
                return .assign(target: renamed(target), op: op, value: value)
            case .memberAssign(let target, let field, let op, let value):
                return .memberAssign(target: renamed(target), field: field, op: op, value: value)
            case .indexAssign(let target, let index, let value):
                return .indexAssign(target: renamed(target), index: index, value: value)
            case .forRange(let loop):
                return .forRange(
                    ForRangeStmt(
                        binding: renamed(loop.binding),
                        start: loop.start,
                        end: loop.end,
                        inclusive: loop.inclusive,
                        invariant: loop.invariant,
                        limit: loop.limit,
                        body: loop.body
                    )
                )
            case .forIn(let loop):
                return .forIn(
                    ForInStmt(
                        binding: renamed(loop.binding),
                        collection: loop.collection,
                        invariant: loop.invariant,
                        limit: loop.limit,
                        body: loop.body
                    )
                )
            case .deferStmt(let onError, let binding, let body):
                return .deferStmt(onError: onError, errorBinding: binding.map(renamed), body: body)
            default:
                return stmt
        }
    }
}

extension FunctionDecl {
    fileprivate func named(_ name: String) -> FunctionDecl { copy(name: name, params: params) }

    fileprivate func withParams(_ params: [ParamDecl]) -> FunctionDecl { copy(name: name, params: params) }

    private func copy(name: String, params: [ParamDecl]) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: spec,
            body: body,
            isStatic: isStatic,
            attributes: attributes
        )
    }
}
