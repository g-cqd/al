internal import AlParse

/// Every type name in a declaration signature (parameters, results, thrown types, fields, enum payloads) must name
/// a built-in type, a type declared in the module or its imports, or a generic parameter in scope. An unknown name
/// used to resolve silently to an opaque struct, which the code generator lowered to a pointer (`i8`, a typo in
/// `Spna<u8>`, or a missing import all compiled).
extension DeclarationSafety {
    static let builtinTypeNames: Set<String> = [
        "bool", "void", "Void", "u8", "u16", "u32", "u64", "usize", "i32", "i64", "f32", "f64",
        "Span", "Simd2", "Simd4", "Simd16", "Str", "Self", "Linear", "ConsoleCap", "RawBuf", "StackBuf", "HeapBuf",
        "Shared", "Arena"
    ]

    static func checkKnownTypes(module: ModuleFile, local: [Decl], into out: inout [CheckDiagnostic]) {
        var known = builtinTypeNames
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): known.insert(s.name)
                case .enumDecl(let e): known.insert(e.name)
                case .actorDecl(let a): known.insert(a.name)
                case .protocolDecl(let p):
                    known.insert(p.name)  // its associated types are in scope only inside the protocol
                case .sessionDecl(let s): known.insert(s.name)
                default: break
            }
        }
        for decl in local { checkDecl(decl, known: known, protocols: protocolTable(module), into: &out) }
    }

    /// Each protocol's associated types and inherited protocols.
    private static func protocolTable(_ module: ModuleFile) -> [String: (assoc: [String], inherits: [String])] {
        var table: [String: (assoc: [String], inherits: [String])] = [:]
        for case .protocolDecl(let p) in module.declarations {
            let parents = p.inheritedProtocols.compactMap { ty -> String? in
                if case .named(let n, _) = ty { return n }
                return nil
            }
            table[p.name] = (p.associatedTypes.map(\.name), parents)
        }
        return table
    }

    /// Associated types visible inside protocol `name`: its own and every inherited protocol's.
    private static func associatedTypes(
        of name: String,
        _ table: [String: (assoc: [String], inherits: [String])]
    ) -> Set<String> {
        var seen: Set<String> = []
        var out: Set<String> = []
        var pending = [name]
        while let p = pending.popLast() {
            guard seen.insert(p).inserted, let entry = table[p] else { continue }
            out.formUnion(entry.assoc)
            pending += entry.inherits
        }
        return out
    }

    private static func checkDecl(
        _ decl: Decl,
        known: Set<String>,
        protocols: [String: (assoc: [String], inherits: [String])],
        into out: inout [CheckDiagnostic]
    ) {
        switch decl {
            case .function(let fn):
                checkSignature(fn, owner: nil, scope: known, into: &out)
            case .structDecl(let s):
                let scope = known.union(s.genericParams.map(\.name))
                for f in s.fields { checkType(f.type, where: "field '\(s.name).\(f.name)'", scope: scope, into: &out) }
                for m in s.methods { checkSignature(m, owner: s.name, scope: scope, into: &out) }
            case .actorDecl(let a):
                for f in a.fields { checkType(f.type, where: "field '\(a.name).\(f.name)'", scope: known, into: &out) }
                for m in a.methods { checkSignature(m, owner: a.name, scope: known, into: &out) }
            case .enumDecl(let e):
                let scope = known.union(e.genericParams.map(\.name))
                for c in e.cases {
                    for p in c.payload {
                        checkType(p.type, where: "case '\(e.name).\(c.name)'", scope: scope, into: &out)
                    }
                }
                for m in e.methods { checkSignature(m, owner: e.name, scope: scope, into: &out) }
            case .extendDecl(let x):
                if !known.contains(x.targetTypeName) {
                    out.append(
                        CheckDiagnostic(
                            message: "unknown type '\(x.targetTypeName)' in 'extend \(x.targetTypeName)'",
                            functionName: "extend \(x.targetTypeName)",
                            code: "unknown-type"
                        )
                    )
                }
                let scope = known.union(x.genericParams.map(\.name))
                for m in x.methods { checkSignature(m, owner: x.targetTypeName, scope: scope, into: &out) }
            case .protocolDecl(let p):
                let scope = known.union(p.genericParams.map(\.name)).union(associatedTypes(of: p.name, protocols))
                for r in p.requirements { checkSignature(r, owner: p.name, scope: scope, into: &out) }
            case .testDecl(let t):
                checkBody(t.body, in: "test \(t.name)", scope: known, into: &out)
            case .suiteDecl(let suite):
                for t in suite.tests { checkBody(t.body, in: "test \(t.name)", scope: known, into: &out) }
            default:
                break
        }
    }

    private static func checkSignature(
        _ fn: FunctionDecl,
        owner: String?,
        scope: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        let name = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let inner = scope.union(fn.genericParams.map(\.name))
        for p in fn.params { checkType(p.type, where: "parameter '\(p.name)' of '\(name)'", scope: inner, into: &out) }
        if let r = fn.returnType { checkType(r, where: "the result of '\(name)'", scope: inner, into: &out) }
        if let t = fn.thrownType { checkType(t, where: "the thrown type of '\(name)'", scope: inner, into: &out) }
        checkBody(fn.body, in: name, scope: inner, into: &out)
    }

    /// Type annotations of local bindings and cast targets, in every nested block of a body.
    private static func checkBody(
        _ body: BlockExpr,
        in name: String,
        scope: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        ExprWalker.visit(body) { expr in
            switch expr {
                case .cast(_, let ty):
                    checkType(ty, where: "a cast in '\(name)'", scope: scope, into: &out)
                case .call(_, let typeArgs, _):
                    for ty in typeArgs {
                        checkType(ty, where: "a type argument in '\(name)'", scope: scope, into: &out)
                    }
                default:
                    break
            }
        }
        for stmt in allStatements(body) {
            switch stmt {
                case .letBind(let n, let ty?, _), .varBind(let n, let ty?, _), .ghostBind(let n, let ty?, _),
                    .asyncLetBind(let n, let ty?, _):
                    checkType(ty, where: "local '\(n)' in '\(name)'", scope: scope, into: &out)
                default:
                    break
            }
        }
    }

    /// Every statement of a block and of the blocks nested in it (loops, `defer`, and blocks inside expressions).
    private static func allStatements(_ block: BlockExpr) -> [Stmt] {
        var out: [Stmt] = []
        var pending = [block]
        while let b = pending.popLast() {
            for stmt in b.statements {
                out.append(stmt)
                switch stmt {
                    case .forRange(let l): pending.append(l.body)
                    case .forIn(let l): pending.append(l.body)
                    case .forCond(let l): pending.append(l.body)
                    case .deferStmt(_, let d): pending.append(d)
                    default: break
                }
                ExprWalker.visit(stmt) { pending += nestedBlocks($0) }
            }
            if let t = b.trailingExpr { ExprWalker.visit(t) { pending += nestedBlocks($0) } }
        }
        return out
    }

    /// Blocks directly inside an expression. `ExprWalker` reaches nested expressions; statements of these blocks
    /// are collected by `allStatements` (a block may be reached twice, which only repeats a diagnostic).
    private static func nestedBlocks(_ expr: Expr) -> [BlockExpr] {
        switch expr {
            case .block(let b), .closure(_, let b): return [b]
            case .ifExpr(_, let t, let e): return [t] + (e.map { [$0] } ?? [])
            case .switchExpr(_, let arms): return arms.map(\.body)
            case .doCatch(let body, _, let handler): return [body, handler]
            default: return []
        }
    }

    static func checkType(
        _ ty: TypeExpr,
        where context: String,
        scope: Set<String>,
        into out: inout [CheckDiagnostic]
    ) {
        switch ty {
            case .named(let name, let args):
                if !scope.contains(name) {
                    out.append(
                        CheckDiagnostic(
                            message: "unknown type '\(name)' in \(context)",
                            functionName: context,
                            code: "unknown-type"
                        )
                    )
                }
                for a in args { checkType(a, where: context, scope: scope, into: &out) }
            case .optional(let inner), .secret(let inner), .untrusted(let inner), .linear(let inner):
                checkType(inner, where: context, scope: scope, into: &out)
            case .fnType(_, _, _, let params, let result), .comptimeFun(let params, let result):
                for p in params { checkType(p, where: context, scope: scope, into: &out) }
                checkType(result, where: context, scope: scope, into: &out)
            case .intConstant:
                break
        }
    }

    /// Type aliases are expanded away before the declaration checks run, so their targets are checked here, on the
    /// module as parsed: every name in an alias must be a known type or another alias.
    static func checkTypeAliasTargets(_ module: ModuleFile) -> [CheckDiagnostic] {
        var known = builtinTypeNames
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): known.insert(s.name)
                case .enumDecl(let e): known.insert(e.name)
                case .actorDecl(let a): known.insert(a.name)
                case .protocolDecl(let p): known.insert(p.name)
                case .sessionDecl(let s): known.insert(s.name)
                case .typeAlias(let a): known.insert(a.name)
                default: break
            }
        }
        var out: [CheckDiagnostic] = []
        let start = min(module.localDeclStartIndex, module.declarations.count)
        for case .typeAlias(let a) in module.declarations[start...] {
            checkType(a.underlying, where: "type alias '\(a.name)'", scope: known, into: &out)
        }
        return out
    }
}
