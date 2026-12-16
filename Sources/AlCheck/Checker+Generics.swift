public import AlParse

/// Compile-time generic & comptime-parameter struct monomorphization
/// (`Box<u32>` -> `Box__u32`, `Atomic<u64>` -> `Atomic__u64`, `Taquin<3>` -> `Taquin__3`, `Taquin<4>` -> `Taquin__4`)
/// — zero boxing, zero runtime dispatch, zero runtime division for power-of-two comptime constants!
extension Checker {
    static func specializedStructName(_ base: String, args: [TypeExpr]) -> String? {
        guard !args.isEmpty else { return nil }
        var parts: [String] = []
        for arg in args {
            guard let part = mangledGenericTypeArg(arg) else { return nil }
            parts.append(part)
        }
        return "\(base)__\(parts.joined(separator: "__"))"
    }

    private static func mangledGenericTypeArg(_ arg: TypeExpr) -> String? {
        switch arg {
            case .intConstant(let v):
                return "\(v)"
            case .named(let n, let inner):
                if inner.isEmpty {
                    if n.count == 1, n.first?.isUppercase == true { return nil }
                    return n
                }
                return specializedStructName(n, args: inner)
            default:
                return nil
        }
    }

    /// At most this many struct specializations per module: a generic struct whose methods mention ever deeper
    /// instances of itself (`S<T>` returning `S<S<T>>`) would otherwise specialize forever.
    static let maxStructSpecializations = 1024

    static func collectSpecializedStructs(
        from module: ModuleFile,
        extraFunctions: [FunctionDecl] = []
    ) -> [StructDecl] {
        var templates: [String: StructDecl] = [:]
        var importedTemplates: Set<String> = []
        for (idx, decl) in module.declarations.enumerated() {
            if case .structDecl(let s) = decl, !s.genericParams.isEmpty {
                templates[s.name] = s
                if idx < module.localDeclStartIndex { importedTemplates.insert(s.name) }
            }
        }
        guard !templates.isEmpty else { return [] }

        var scanner = GenericScanner(templates: templates)
        scanner.scan(module: module)
        for fn in extraFunctions { scanner.scanFn(fn) }
        let constMethods = ComptimeFolder.inferConstMethods(in: module)

        // Fixed-point transitive discovery: e.g. `TaquinEngine<Width4>` instantiates `Taquin<Width4>`!
        var built: [String: StructDecl] = [:]
        while built.count < scanner.instantiations.count, built.count < maxStructSpecializations {
            let pending = scanner.instantiations.keys.sorted().filter { built[$0] == nil }
            for specName in pending {
                guard let entry = scanner.instantiations[specName] else { continue }
                let specDecl = GenericInstantiator(
                    template: entry.template,
                    specName: specName,
                    args: entry.args,
                    constMethods: constMethods,
                    isImportedSpecialization: importedTemplates.contains(entry.template.name)
                )
                .build()
                built[specName] = specDecl
                for m in specDecl.methods { scanner.scanFn(m) }
            }
        }
        return built.keys.sorted().compactMap { built[$0] }
    }

    /// Returns `true` when `s` is a generic template whose methods depend on its generic parameters.
    public static func requiresSpecialization(_ s: StructDecl) -> Bool {
        if ComptimeFolder.requiresSpecialization(s) { return true }
        guard !s.genericParams.isEmpty else { return false }
        let gpNames = Set(s.genericParams.map(\.name))
        return s.methods.contains { m in
            (m.returnType.map { typeMentionsParam($0, names: gpNames) } ?? false)
                || m.params.contains { typeMentionsParam($0.type, names: gpNames) }
        }
    }

    private static func typeMentionsParam(_ ty: TypeExpr, names: Set<String>) -> Bool {
        switch ty {
            case .named(let n, let args):
                return names.contains(n) || args.contains { typeMentionsParam($0, names: names) }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                return typeMentionsParam(i, names: names)
            case .fnType(_, _, _, let ps, let r):
                return ps.contains { typeMentionsParam($0, names: names) } || typeMentionsParam(r, names: names)
            default:
                return false
        }
    }
}

private struct GenericScanner {
    let templates: [String: StructDecl]
    var instantiations: [String: (template: StructDecl, args: [TypeExpr])] = [:]

    var varTypes: [String: TypeExpr] = [:]

    private func inferGenericElemType(_ expr: Expr) -> TypeExpr {
        switch expr {
            case .stringLit:
                return .named(name: "u8", args: [])
            case .member(_, let m) where m == "utf8":
                return .named(name: "u8", args: [])
            case .ident(let n):
                if let t = varTypes[n] {
                    if case .named(let tn, let args) = t {
                        if tn == "String" || tn == "Str" { return .named(name: "u8", args: []) }
                        if tn == "Span" || tn == "Array", let first = args.first { return first }
                    }
                }
                return .named(name: "u8", args: [])
            case .slice(let base, _, _, _):
                return inferGenericElemType(base)
            default:
                return .named(name: "u8", args: [])
        }
    }

    mutating func note(name: String, args: [TypeExpr]) {
        guard let tmpl = templates[name],
            args.count == tmpl.genericParams.count,
            let specName = Checker.specializedStructName(name, args: args),
            instantiations[specName] == nil
        else { return }
        instantiations[specName] = (tmpl, args)
    }

    mutating func scan(module: ModuleFile) {
        for decl in module.declarations {
            switch decl {
                case .function(let fn): scanFn(fn)
                case .structDecl(let s): for m in s.methods { scanFn(m) }
                case .enumDecl(let e): for m in e.methods { scanFn(m) }
                case .actorDecl(let a): for m in a.methods { scanFn(m) }
                case .extendDecl(let ext): for m in ext.methods { scanFn(m) }
                case .testDecl(let td): scanBlock(td.body)
                case .suiteDecl(let sd): for td in sd.tests { scanBlock(td.body) }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .typeAlias: break
            }
        }
    }

    mutating func scanFn(_ fn: FunctionDecl) {
        for p in fn.params {
            varTypes[p.name] = p.type
            scanType(p.type)
        }
        if let r = fn.returnType { scanType(r) }
        scanBlock(fn.body)
    }

    private mutating func scanType(_ ty: TypeExpr) {
        switch ty {
            case .named(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                scanType(i)
            case .comptimeFun(let ps, let r), .fnType(_, _, _, let ps, let r):
                for p in ps { scanType(p) }
                scanType(r)
            case .intConstant: break
        }
    }

    private mutating func scanBlock(_ block: BlockExpr) {
        for stmt in block.statements { scanStmt(stmt) }
        if let t = block.trailingExpr { scanExpr(t) }
    }

    private mutating func scanStmt(_ stmt: Stmt) {
        switch stmt {
            case .letBind(let name, let ty, let v), .asyncLetBind(let name, let ty, let v),
                .ghostBind(let name, let ty, let v), .varBind(let name, let ty, let v):
                if let ty {
                    varTypes[name] = ty
                    scanType(ty)
                }
                scanExpr(v)
            case .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                scanExpr(v)
            case .indexAssign(_, let idx, let v):
                scanExpr(idx)
                scanExpr(v)
            case .returnStmt(let v):
                if let v { scanExpr(v) }
            case .forRange(let fr):
                scanExpr(fr.start)
                scanExpr(fr.end)
                scanBlock(fr.body)
            case .forIn(let fi):
                scanExpr(fi.collection)
                scanBlock(fi.body)
            case .forCond(let fc):
                scanExpr(fc.cond)
                scanBlock(fc.body)
            case .deferStmt(_, _, let b): scanBlock(b)
            case .throwStmt(let e): scanExpr(e)
            case .breakStmt, .continueStmt: break
        }
    }

    private mutating func scanExpr(_ expr: Expr) {
        switch expr {
            case .genericType(let n, let args):
                note(name: n, args: args)
                for a in args { scanType(a) }
            case .call(let callee, let gArgs, let args):
                if case .ident(let n) = callee {
                    if !gArgs.isEmpty {
                        note(name: n, args: gArgs)
                    } else if n == "Array", args.count == 1 {
                        note(name: "Array", args: [inferGenericElemType(args[0].value)])
                    }
                }
                scanExpr(callee)
                for a in gArgs { scanType(a) }
                for a in args { scanExpr(a.value) }
            case .member(let b, _): scanExpr(b)
            case .index(let b, let i):
                scanExpr(b)
                scanExpr(i)
            case .slice(let b, let s, let e, _):
                scanExpr(b)
                if let s { scanExpr(s) }
                if let e { scanExpr(e) }
            case .arrayLit(let elems):
                if let sp = elems.first(where: {
                    guard case .spread = $0 else { return false }
                    return true
                }),
                    case .spread(let inner) = sp
                {
                    note(name: "Array", args: [inferGenericElemType(inner)])
                }
                for e in elems { scanExpr(e) }
            case .dictLit(let entries):
                note(name: "Dictionary", args: [.named(name: "u64", args: []), .named(name: "u64", args: [])])
                for entry in entries {
                    scanExpr(entry.key)
                    scanExpr(entry.value)
                }
            case .range(let lo, let hi, _):
                scanExpr(lo)
                scanExpr(hi)
            case .spread(let inner):
                scanExpr(inner)
            case .binary(_, let l, let r):
                scanExpr(l)
                scanExpr(r)
            case .unary(_, let i), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i), .tryExpr(let i),
                .tryPropagate(let i):
                scanExpr(i)
            case .doCatch(let b, _, let c):
                scanBlock(b)
                scanBlock(c)
            case .cast(let i, let t):
                scanExpr(i)
                scanType(t)
            case .ifExpr(let c, let t, let e):
                scanExpr(c)
                scanBlock(t)
                if let e { scanBlock(e) }
            case .switchExpr(let s, let arms):
                scanExpr(s)
                for arm in arms { scanBlock(arm.body) }
            case .block(let b), .closure(_, let b): scanBlock(b)
            default: break
        }
    }
}
