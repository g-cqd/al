internal import AlCheck
internal import AlParse

/// C11 struct typedef, constant carrier (`let` / `static let`), and constant-use lowering for `CEmitter`.
extension CEmitter {
    struct CConstantTable {
        let moduleConstants: Set<String>
        let typeConstants: [String: Set<String>]
        let structNames: Set<String>
        let structFields: [String: [String]]
    }

    static func buildConstantTable(from checked: CheckedModule) -> CConstantTable {
        var modConsts: Set<String> = []
        var typeConsts: [String: Set<String>] = [:]
        var structNames: Set<String> = []
        var structFields: [String: [String]] = [:]

        func record(_ fn: FunctionDecl, owner: String?) {
            guard fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty else { return }
            let srcName = String(fn.name.dropFirst(Parser.constantPrefix.count))
            if let owner {
                typeConsts[owner, default: []].insert(srcName)
            } else {
                modConsts.insert(srcName)
            }
        }

        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): record(fn, owner: nil)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    structNames.insert(s.name)
                    structFields[s.name] = s.fields.map(\.name)
                    for m in s.methods { record(m, owner: s.name) }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { record(m, owner: e.name) }
                case .actorDecl(let a) where a.genericParams.isEmpty:
                    for m in a.methods { record(m, owner: a.name) }
                case .extendDecl(let ext):
                    for m in ext.methods { record(m, owner: ext.targetTypeName) }
                default:
                    break
            }
        }
        return CConstantTable(
            moduleConstants: modConsts,
            typeConstants: typeConsts,
            structNames: structNames,
            structFields: structFields
        )
    }

    static func emitStructTypedefs(for checked: CheckedModule) -> String {
        var out = ""
        for decl in checked.module.declarations {
            guard case .structDecl(let s) = decl, s.genericParams.isEmpty, !s.fields.isEmpty else { continue }
            out += "typedef struct {\n"
            for f in s.fields {
                out += "    \(cTypeFromExpr(f.type)) \(f.name);\n"
            }
            out += "} \(s.name);\n\n"
        }
        return out
    }

    struct CEmitFunctionItem {
        let cName: String
        let owner: String?
        let fn: FunctionDecl
        let sig: FunctionSignature
    }

    static func collectCEmitFunctions(from checked: CheckedModule) -> [CEmitFunctionItem] {
        var constants: [CEmitFunctionItem] = []
        var regular: [CEmitFunctionItem] = []

        func appendFn(_ fn: FunctionDecl, owner: String?, cName: String) {
            guard !fn.isNative, fn.genericParams.isEmpty else { return }
            let key = owner.map { "\($0).\(fn.name)" } ?? fn.name
            guard let sig = checked.functionTypes[key] else { return }
            let item = CEmitFunctionItem(cName: cName, owner: owner, fn: fn, sig: sig)
            if fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty {
                constants.append(item)
            } else {
                regular.append(item)
            }
        }

        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): appendFn(fn, owner: nil, cName: fn.name)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods { appendFn(m, owner: s.name, cName: "\(s.name)__\(m.name)") }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { appendFn(m, owner: e.name, cName: "\(e.name)__\(m.name)") }
                case .actorDecl(let a) where a.genericParams.isEmpty:
                    for m in a.methods { appendFn(m, owner: a.name, cName: "\(a.name)__\(m.name)") }
                case .extendDecl(let ext):
                    for m in ext.methods {
                        appendFn(m, owner: ext.targetTypeName, cName: "\(ext.targetTypeName)__\(m.name)")
                    }
                default: break
            }
        }
        return constants + regular
    }

    /// Rewrites constant references (`limit` -> `__const_limit()`, `Color.red` -> `Color____const_red()`)
    /// inside `block` while respecting local variable shadowing.
    static func rewriteConstantsInBlock(
        _ block: BlockExpr,
        enclosing: String?,
        locals: Set<String>,
        table: CConstantTable
    ) -> BlockExpr {
        var scope = locals
        var stmts: [Stmt] = []
        stmts.reserveCapacity(block.statements.count)
        for stmt in block.statements {
            stmts.append(rewriteStmt(stmt, enclosing: enclosing, locals: &scope, table: table))
        }
        let trailing = block.trailingExpr.map {
            rewriteExpr($0, enclosing: enclosing, locals: scope, table: table)
        }
        return BlockExpr(statements: stmts, trailingExpr: trailing, isUnsafe: block.isUnsafe)
    }

    private static func rewriteStmt(
        _ stmt: Stmt,
        enclosing: String?,
        locals: inout Set<String>,
        table: CConstantTable
    ) -> Stmt {
        switch stmt {
            case .letBind(let n, let t, let v):
                let nv = rewriteExpr(v, enclosing: enclosing, locals: locals, table: table)
                locals.insert(n)
                return .letBind(name: n, type: t, value: nv)
            case .varBind(let n, let t, let v):
                let nv = rewriteExpr(v, enclosing: enclosing, locals: locals, table: table)
                locals.insert(n)
                return .varBind(name: n, type: t, value: nv)
            case .assign(let n, let op, let v):
                return .assign(
                    target: n,
                    op: op,
                    value: rewriteExpr(v, enclosing: enclosing, locals: locals, table: table)
                )
            case .memberAssign(let t, let f, let op, let v):
                return .memberAssign(
                    target: t,
                    field: f,
                    op: op,
                    value: rewriteExpr(v, enclosing: enclosing, locals: locals, table: table)
                )
            case .indexAssign(let t, let idx, let v):
                return .indexAssign(
                    target: t,
                    index: rewriteExpr(idx, enclosing: enclosing, locals: locals, table: table),
                    value: rewriteExpr(v, enclosing: enclosing, locals: locals, table: table)
                )
            case .expr(let e):
                return .expr(rewriteExpr(e, enclosing: enclosing, locals: locals, table: table))
            case .returnStmt(let e):
                return .returnStmt(e.map { rewriteExpr($0, enclosing: enclosing, locals: locals, table: table) })
            case .forRange(let f):
                var inner = locals
                inner.insert(f.binding)
                return .forRange(
                    ForRangeStmt(
                        binding: f.binding,
                        start: rewriteExpr(f.start, enclosing: enclosing, locals: locals, table: table),
                        end: rewriteExpr(f.end, enclosing: enclosing, locals: locals, table: table),
                        inclusive: f.inclusive,
                        invariant: f.invariant,
                        limit: f.limit,
                        body: rewriteConstantsInBlock(f.body, enclosing: enclosing, locals: inner, table: table)
                    )
                )
            case .forCond(let f):
                return .forCond(
                    ForCondStmt(
                        cond: rewriteExpr(f.cond, enclosing: enclosing, locals: locals, table: table),
                        invariant: f.invariant,
                        limit: f.limit,
                        body: rewriteConstantsInBlock(f.body, enclosing: enclosing, locals: locals, table: table)
                    )
                )
            default:
                return stmt
        }
    }

    private static func rewriteExpr(
        _ expr: Expr,
        enclosing: String?,
        locals: Set<String>,
        table: CConstantTable
    ) -> Expr {
        switch expr {
            case .ident(let n) where !locals.contains(n):
                if let enc = enclosing, table.typeConstants[enc]?.contains(n) == true {
                    return .call(callee: .ident("\(enc)__\(Parser.constantPrefix)\(n)"), genericArgs: [], args: [])
                }
                if table.moduleConstants.contains(n) {
                    return .call(callee: .ident("\(Parser.constantPrefix)\(n)"), genericArgs: [], args: [])
                }
                return expr
            case .member(.ident(let owner), let m)
            where !locals.contains(owner) && table.typeConstants[owner]?.contains(m) == true:
                return .call(callee: .ident("\(owner)__\(Parser.constantPrefix)\(m)"), genericArgs: [], args: [])
            case .member(let base, let m):
                return .member(base: rewriteExpr(base, enclosing: enclosing, locals: locals, table: table), name: m)
            case .unary(let op, let inner):
                return .unary(op, rewriteExpr(inner, enclosing: enclosing, locals: locals, table: table))
            case .binary(let op, let l, let r):
                return .binary(
                    op,
                    rewriteExpr(l, enclosing: enclosing, locals: locals, table: table),
                    rewriteExpr(r, enclosing: enclosing, locals: locals, table: table)
                )
            case .cast(let inner, let ty):
                return .cast(rewriteExpr(inner, enclosing: enclosing, locals: locals, table: table), ty)
            case .index(let b, let i):
                return .index(
                    base: rewriteExpr(b, enclosing: enclosing, locals: locals, table: table),
                    index: rewriteExpr(i, enclosing: enclosing, locals: locals, table: table)
                )
            case .call(let callee, let gen, let args):
                let newCallee: Expr =
                    if case .ident = callee {
                        callee
                    } else {
                        rewriteExpr(callee, enclosing: enclosing, locals: locals, table: table)
                    }
                let newArgs = args.map {
                    CallArg(
                        label: $0.label,
                        value: rewriteExpr($0.value, enclosing: enclosing, locals: locals, table: table)
                    )
                }
                return .call(callee: newCallee, genericArgs: gen, args: newArgs)
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExpr(c, enclosing: enclosing, locals: locals, table: table),
                    thenBranch: rewriteConstantsInBlock(t, enclosing: enclosing, locals: locals, table: table),
                    elseBranch: e.map {
                        rewriteConstantsInBlock($0, enclosing: enclosing, locals: locals, table: table)
                    }
                )
            case .block(let b):
                return .block(rewriteConstantsInBlock(b, enclosing: enclosing, locals: locals, table: table))
            case .arrayLit(let elems):
                return .arrayLit(elems.map { rewriteExpr($0, enclosing: enclosing, locals: locals, table: table) })
            default:
                return expr
        }
    }
}
