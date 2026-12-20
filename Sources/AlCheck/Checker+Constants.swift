public import AlParse

/// Constants: `static let name: T = value` in a type and `let name: T = value` in a module.
///
/// A constant has no storage and no initialization at run time. The parser carries it as a parameterless function
/// (`__const_name`), and each use reads the initializer in place: the verifier lowers it at the use, the code
/// generators emit the literal or an always-inlined call. That is only sound when the initializer is closed and has
/// nothing to do at run time, so this pass, which runs on the source form before any desugaring:
///
/// - qualifies the sibling constants an initializer names without their type (`maxChannel` -> `Color.maxChannel`),
///   so the initializer means the same thing wherever it is read;
/// - requires the initializer to be a constant expression: literals, other constants, enum cases, operators, casts,
///   conditionals on constants, array literals and the construction of a value type from constant arguments;
/// - rejects a constant that depends on itself, a type that cannot be shared (`Secret`, linear, `Span`), and a name
///   that a case, another constant or a static function of the same type already has.
extension Checker {
    static let constantPrefix = Parser.constantPrefix

    /// The name a constant was declared with (`__const_limit` -> `limit`), or `nil` for any other function.
    static func constantName(_ function: FunctionDecl) -> String? {
        guard function.name.hasPrefix(constantPrefix), function.params.isEmpty else { return nil }
        return String(function.name.dropFirst(constantPrefix.count))
    }

    /// Presents constants under the names the source gives them and drops what merely follows from a constant
    /// this pass already rejected (its carrier function fails later checks for the same reason).
    static func presentConstantDiagnostics(_ diagnostics: [CheckDiagnostic]) -> [CheckDiagnostic] {
        func sourceName(_ text: String) -> String { text.replacing(constantPrefix, with: "") }
        let rejected = Set(diagnostics.filter { $0.code == constantCode }.compactMap(\.functionName))
        return diagnostics.compactMap { diagnostic in
            guard let scope = diagnostic.functionName, scope.contains(constantPrefix) else { return diagnostic }
            let name = sourceName(scope)
            let base = name.firstRange(of: "__ov").map { String(name[..<$0.lowerBound]) } ?? name
            if rejected.contains(base) || rejected.contains(where: { name.contains("'\($0)'") }) { return nil }
            return CheckDiagnostic(message: sourceName(diagnostic.message), functionName: name, code: diagnostic.code)
        }
    }

    /// A `private` constant of an imported module is not readable here.
    static func reportForeignPrivateConstant(_ key: String, shown: String, ctx: inout FunctionContext) {
        if ctx.foreignPrivateFunctions.contains(key) {
            ctx.error("'\(shown)' is private to the module that declares it")
        }
    }

    /// The type of every constant of a parsed module, by source name (`limit`, `Color.red`): the type written, else
    /// the one the value makes evident. For tools that read the parsed module without checking it.
    public static func constantTypes(_ module: ModuleFile) -> [String: TypeExpr] {
        let index = ConstantIndex(module)
        var types: [String: TypeExpr] = [:]
        for key in index.constantKeys {
            if let type = index.evidentType(of: key) { types[key] = type }
        }
        return types
    }

    /// The constant a path starts at (`Size.unit.w`, `origin.x`, `limit`), when no local hides it.
    static func constantRootName(of expr: Expr, ctx: FunctionContext) -> String? {
        switch expr {
            case .ident(let name):
                guard ctx.env[name] == nil else { return nil }
                if let owner = ctx.enclosingType, ctx.fnSigs["\(owner).\(constantPrefix)\(name)"] != nil {
                    return "\(owner).\(name)"
                }
                return ctx.fnSigs[constantPrefix + name] != nil ? name : nil
            case .member(.ident(let owner), let name)
            where ctx.env[owner] == nil && ctx.fnSigs["\(owner).\(constantPrefix)\(name)"] != nil:
                return "\(owner).\(name)"
            case .member(let base, _), .index(let base, _), .slice(let base, _, _, _), .mutExpr(let base),
                .moveExpr(let base):
                return constantRootName(of: base, ctx: ctx)
            default: return nil
        }
    }

    /// A constant has no storage: nothing can be written through it. Returns whether `expr` starts at one.
    @discardableResult
    static func rejectWriteToConstant(
        _ expr: Expr,
        what: String,
        as role: String = "",
        ctx: inout FunctionContext
    ) -> Bool {
        guard let constant = constantRootName(of: expr, ctx: ctx) else { return false }
        ctx.error("cannot \(what) '\(constant)'\(role): a constant cannot be changed (copy it into a 'var' first)")
        return true
    }

    /// The expression a statement's target names: `target`, then each segment of a dotted `path`.
    static func targetExpr(_ target: String, path: String = "") -> Expr {
        path.split(separator: ".").reduce(Expr.ident(target)) { .member(base: $0, name: String($1)) }
    }

    static func checkAndQualifyConstants(_ module: ModuleFile, diagnostics: inout [CheckDiagnostic]) -> ModuleFile {
        let index = ConstantIndex(module)
        guard !index.isEmpty else { return module }
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        var found: [CheckDiagnostic] = []
        let declarations = module.declarations.enumerated()
            .map { position, decl -> Decl in
                var problems: [CheckDiagnostic] = []
                let rewritten = index.qualify(decl, problems: &problems)
                if position >= localStart { found += problems }
                return rewritten
            }
        var reported: Set<String> = []
        diagnostics += found.filter { reported.insert("\($0.functionName ?? "")|\($0.message)").inserted }
        let qualified = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
        let closed = ConstantIndex(qualified)
        let cycles = closed.cycles(localFrom: localStart)
        diagnostics += cycles.isEmpty ? closed.oversized(localFrom: localStart) : cycles
        return qualified
    }
}

/// Diagnostic code of a rejected constant.
let constantCode = "constant"

/// The constants, cases and types of one module, as the source declares them.
struct ConstantIndex {
    /// Module-level constant names.
    private(set) var moduleConstants: Set<String> = []
    /// Constant names by owning type.
    private(set) var typeConstants: [String: Set<String>] = [:]
    private(set) var enumCases: [String: Set<String>] = [:]
    private(set) var structs: Set<String> = []
    private var linearTypes: Set<String> = []
    private var genericTypes: Set<String> = []
    /// Initializer of each constant by qualified key (`limit`, `Color.red`), with whether it is a local declaration.
    private(set) var initializers: [String: (value: Expr, position: Int)] = [:]
    /// The type each constant was written with, and the field types of each struct, to read evident types.
    private(set) var writtenTypes: [String: TypeExpr] = [:]
    private(set) var fieldTypes: [String: [String: TypeExpr]] = [:]

    /// Names declared more than once among this module's own functions and constants.
    private var clashingModuleNames: Set<String> = []
    /// Per type, across its declaration and all its extensions: how often each constant is declared, and the
    /// names of its static functions.
    private var constantCounts: [String: [String: Int]] = [:]
    private var staticFunctions: [String: Set<String>] = [:]

    var isEmpty: Bool { moduleConstants.isEmpty && typeConstants.isEmpty }
    var constantKeys: [String] { initializers.keys.sorted() }

    init(_ module: ModuleFile) {
        var localNames: [String: Int] = [:]
        for (position, decl) in module.declarations.enumerated() {
            switch decl {
                case .function(let function):
                    record(function, owner: nil, position: position)
                    if position >= module.localDeclStartIndex {
                        localNames[Checker.constantName(function) ?? function.name, default: 0] += 1
                    }
                case .structDecl(let decl):
                    structs.insert(decl.name)
                    fieldTypes[decl.name] = Dictionary(decl.fields.map { ($0.name, $0.type) }) { first, _ in first }
                    if decl.isLinear { linearTypes.insert(decl.name) }
                    if !decl.genericParams.isEmpty { genericTypes.insert(decl.name) }
                    decl.methods.forEach { record($0, owner: decl.name, position: position) }
                case .enumDecl(let decl):
                    enumCases[decl.name, default: []].formUnion(decl.cases.map(\.name))
                    if decl.isLinear { linearTypes.insert(decl.name) }
                    if !decl.genericParams.isEmpty { genericTypes.insert(decl.name) }
                    decl.methods.forEach { record($0, owner: decl.name, position: position) }
                case .actorDecl(let decl): decl.methods.forEach { record($0, owner: decl.name, position: position) }
                case .extendDecl(let decl):
                    decl.methods.forEach { record($0, owner: decl.targetTypeName, position: position) }
                default: break
            }
        }
        clashingModuleNames = Set(localNames.filter { $0.value > 1 }.keys)
    }

    private mutating func record(_ function: FunctionDecl, owner: String?, position: Int) {
        guard let name = Checker.constantName(function), let value = function.body.trailingExpr else {
            if let owner, !function.params.contains(where: { $0.name == "self" }) {
                staticFunctions[owner, default: []].insert(function.name)
            }
            return
        }
        let key = owner.map { "\($0).\(name)" } ?? name
        if let owner {
            constantCounts[owner, default: [:]][name, default: 0] += 1
            typeConstants[owner, default: []].insert(name)
        } else {
            moduleConstants.insert(name)
        }
        initializers[key] = (value, position)
        writtenTypes[key] = function.returnType
    }

    // MARK: Qualification and shape

    func qualify(_ decl: Decl, problems: inout [CheckDiagnostic]) -> Decl {
        switch decl {
            case .function(let function):
                if let name = Checker.constantName(function), clashingModuleNames.contains(name) {
                    let text = "constant '\(name)' has the name of another constant or function of this module"
                    problems.append(.init(message: text, functionName: name, code: constantCode))
                }
                return .function(qualify(function, owner: nil, problems: &problems))
            case .structDecl(let decl):
                let methods = qualify(decl.methods, owner: decl.name, problems: &problems)
                return .structDecl(decl.withMembers(fields: decl.fields, methods: methods))
            case .enumDecl(let decl):
                return .enumDecl(decl.withMethods(qualify(decl.methods, owner: decl.name, problems: &problems)))
            case .actorDecl(let decl):
                let methods = qualify(decl.methods, owner: decl.name, problems: &problems)
                return .actorDecl(decl.withMembers(fields: decl.fields, methods: methods))
            case .extendDecl(let decl):
                let methods = qualify(decl.methods, owner: decl.targetTypeName, problems: &problems)
                return .extendDecl(decl.withMethods(methods))
            default: return decl
        }
    }

    private func qualify(_ methods: [FunctionDecl], owner: String, problems: inout [CheckDiagnostic]) -> [FunctionDecl]
    {
        let staticFunctions = staticFunctions[owner] ?? []
        return methods.map { method in
            guard let name = Checker.constantName(method) else { return method }
            let label = "\(owner).\(name)"
            if genericTypes.contains(owner) {
                let text =
                    "constant '\(label)' cannot be declared in a generic type: declare it in the module or in a type without parameters"
                problems.append(.init(message: text, functionName: label, code: constantCode))
            } else if (constantCounts[owner]?[name] ?? 0) > 1 {
                let text = "constant '\(label)' is declared more than once: a type and its extensions share their names"
                problems.append(.init(message: text, functionName: label, code: constantCode))
            } else if enumCases[owner]?.contains(name) == true {
                let text = "constant '\(label)' has the name of a case of '\(owner)': '.\(name)' must have one meaning"
                problems.append(.init(message: text, functionName: label, code: constantCode))
            } else if staticFunctions.contains(name) {
                let text = "constant '\(label)' has the name of a static function of '\(owner)': rename one of them"
                problems.append(.init(message: text, functionName: label, code: constantCode))
            }
            return qualify(method, owner: owner, problems: &problems)
        }
    }

    private func qualify(_ function: FunctionDecl, owner: String?, problems: inout [CheckDiagnostic]) -> FunctionDecl {
        guard let name = Checker.constantName(function), let value = function.body.trailingExpr else { return function }
        let label = owner.map { "\($0).\(name)" } ?? name
        let type = function.returnType ?? evidentType(of: label)
        if type == nil {
            let text = "the type of constant '\(label)' is not evident from its value: write '\(name): T = value'"
            problems.append(.init(message: text, functionName: label, code: constantCode))
        }
        if let reason = type.flatMap(unshareable) {
            let text = "constant '\(label)' cannot have \(reason): a constant is copied to every use"
            problems.append(.init(message: text, functionName: label, code: constantCode))
        }
        // A sibling constant named without its type: the innermost declaration wins, as in any scope.
        let siblings = owner.flatMap { typeConstants[$0] } ?? []
        let qualified = ExprRewriter { expr in
            if case .ident(let name) = expr, siblings.contains(name), let owner {
                return .member(base: .ident(owner), name: name)
            }
            return expr
        }
        .expr(value)
        if let reason = nonConstantReason(qualified) {
            let text = "the value of constant '\(label)' is not a constant expression: \(reason)"
            problems.append(.init(message: text, functionName: label, code: constantCode))
        }
        return function.with(
            genericParams: function.genericParams,
            params: function.params,
            returnType: type,
            body: BlockExpr(statements: [], trailingExpr: qualified)
        )
    }

    private func unshareable(_ type: TypeExpr) -> String? {
        switch type {
            case .secret: return "a 'Secret' type (it would never be wiped)"
            case .linear: return "a linear type (it would never be released)"
            case .named("Span", _): return "a 'Span' type (it borrows storage)"
            case .named(let name, _) where linearTypes.contains(name):
                return "the linear type '\(name)' (it would never be released)"
            case .fnType, .comptimeFun: return "a function type"
            default: return nil
        }
    }

    /// Why `expr` is not a constant expression, or `nil` when it is one.
    func nonConstantReason(_ expr: Expr) -> String? {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit: return nil
            case .ident(let name):
                return moduleConstants.contains(name) ? nil : "'\(name)' is not a constant"
            case .member(.ident(let owner), let name):
                if typeConstants[owner]?.contains(name) == true || enumCases[owner]?.contains(name) == true {
                    return nil
                }
                // A field of a module constant (`origin.x`).
                return moduleConstants.contains(owner) ? nil : "'\(owner).\(name)' is not a constant"
            case .member(let base, _): return nonConstantReason(base)  // a field of a constant (`Color.red.r`)
            case .contextualMember(_, let args): return args.flatMap(firstReason)
            case .contextualInit(let args): return firstReason(args)
            case .unary(_, let inner), .cast(let inner, _): return nonConstantReason(inner)
            case .binary(_, let lhs, let rhs): return nonConstantReason(lhs) ?? nonConstantReason(rhs)
            case .arrayLit(let elements): return elements.lazy.compactMap(nonConstantReason).first
            case .ifExpr(let cond, let thenBranch, let elseBranch?):
                guard thenBranch.statements.isEmpty, elseBranch.statements.isEmpty,
                    let thenValue = thenBranch.trailingExpr, let elseValue = elseBranch.trailingExpr
                else { return "a conditional with statements is not a constant" }
                return nonConstantReason(cond) ?? nonConstantReason(thenValue) ?? nonConstantReason(elseValue)
            case .call(let callee, _, let args): return constructionReason(callee) ?? firstReason(args)
            default: return "only literals, constants, operators and the construction of values are allowed"
        }
    }

    private func firstReason(_ args: [CallArg]) -> String? {
        args.lazy.compactMap { nonConstantReason($0.value) }.first
    }

    /// A call is constant when it constructs a value type or an enum case.
    private func constructionReason(_ callee: Expr) -> String? {
        switch callee {
            case .ident(let name), .genericType(let name, _):
                if linearTypes.contains(name) { return "'\(name)' is a linear type" }
                return structs.contains(name) ? nil : "it calls '\(name)', which runs code at each use"
            case .member(.ident(let owner), let name):
                if enumCases[owner]?.contains(name) == true { return nil }
                return "it calls '\(owner).\(name)', which runs code at each use"
            default: return "it calls a function, which runs code at each use"
        }
    }
}
