internal import AlParse

extension ModuleLoader {
    /// A `private` top-level function or constant belongs to its module. Merged into an importer under its own
    /// name, it would collide with, or be mistaken for, a declaration of the same name elsewhere; left out, the
    /// module's public functions that use it would no longer compile. So it is kept under a name that only its
    /// own module's code is rewritten to use.
    static func scopingPrivateDeclarations(_ declarations: [Decl], moduleName: String) -> [Decl] {
        let prefix = Parser.constantPrefix
        let scope = "__private_" + moduleName.map { $0.isLetter || $0.isNumber ? $0 : "_" } + "__"
        var renamed: [String: String] = [:]
        // A native function is named by its symbol, which is not the module's to change.
        for case .function(let function) in declarations where function.visibility == .private && !function.isNative {
            let source = function.name.hasPrefix(prefix) ? String(function.name.dropFirst(prefix.count)) : function.name
            renamed[source] = scope + source
        }
        guard !renamed.isEmpty else { return declarations }
        let references = ExprRewriter { expr in
            if case .ident(let name) = expr, let scoped = renamed[name] { return .ident(scoped) }
            return expr
        }
        let names = Set(renamed.keys)
        return declarations.map { decl -> Decl in
            // Where a local of the same name exists, which use means which is not known here: leave the uses, so
            // that one meant for the private declaration is reported as unresolved instead of bound elsewhere.
            let rewritten = Checker.binds(names, in: decl) ? decl : references.decl(decl)
            guard case .function(let function) = rewritten, function.visibility == .private, !function.isNative
            else { return rewritten }
            let isConstant = function.name.hasPrefix(prefix)
            let source = isConstant ? String(function.name.dropFirst(prefix.count)) : function.name
            return .function(
                FunctionDecl(
                    visibility: function.visibility,
                    isNative: function.isNative,
                    nativeABI: function.nativeABI,
                    isAsync: function.isAsync,
                    isThrows: function.isThrows,
                    thrownType: function.thrownType,
                    isolation: function.isolation,
                    target: function.target,
                    name: (isConstant ? prefix : "") + scope + source,
                    genericParams: function.genericParams,
                    params: function.params,
                    returnType: function.returnType,
                    spec: function.spec,
                    body: function.body
                )
            )
        }
    }
}
