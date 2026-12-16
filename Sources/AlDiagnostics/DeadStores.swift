internal import AlCheck
public import AlParse

/// Dead stores: a value written to a local that no later code can read before it is overwritten or goes out of
/// scope, and `let` bindings that are never read. Runs on the parsed module (the checker's desugaring adds
/// temporaries and moves code), one function, method or test at a time.
public enum DeadStores {
    public static let ruleDeadStore = "dead-store"
    public static let ruleUnusedBinding = "unused-binding"

    public static func analyze(_ module: ModuleFile, file: String) -> [Finding] {
        let local = Array(module.declarations[min(module.localDeclStartIndex, module.declarations.count)...])
        var out: [Finding] = []
        for (name, body, params) in bodies(local) {
            out += analyze(body: body, params: params, owner: name, module: module, file: file)
        }
        return out
    }

    private static func bodies(_ decls: [Decl]) -> [(String, BlockExpr, [ParamDecl])] {
        var out: [(String, BlockExpr, [ParamDecl])] = []
        let methodsOf: (String, [FunctionDecl]) -> Void = { owner, methods in
            for m in methods where !m.isNative { out.append(("\(owner).\(m.name)", m.body, m.params)) }
        }
        for decl in decls {
            switch decl {
                case .function(let fn) where !fn.isNative: out.append((fn.name, fn.body, fn.params))
                case .structDecl(let s): methodsOf(s.name, s.methods)
                case .enumDecl(let e): methodsOf(e.name, e.methods)
                case .actorDecl(let a): methodsOf(a.name, a.methods)
                case .extendDecl(let x): methodsOf(x.targetTypeName, x.methods)
                case .testDecl(let t): out.append(("test \(t.name)", t.body, []))
                case .suiteDecl(let s): for t in s.tests { out.append(("test \(t.name)", t.body, [])) }
                default: break
            }
        }
        return out
    }

    private static func analyze(
        body: BlockExpr,
        params: [ParamDecl],
        owner: String,
        module: ModuleFile,
        file: String
    ) -> [Finding] {
        var vars: Set<String> = []
        var captured: Set<String> = []
        collectBindings(body, vars: &vars, captured: &captured)
        var liveness = Liveness(
            tracked: vars.union(params.filter { $0.mode == .mut || $0.mode == .out }.map(\.name)),
            alwaysLive: captured.union(params.filter { $0.mode == .mut || $0.mode == .out }.map(\.name)),
            outerBound: Set(params.map(\.name))
        )
        _ = liveness.block(body, [])
        var locator = StoreLocator(module: module, owner: owner)
        var out: [Finding] = []
        // Reported in reverse program order; locate in program order so repeated names map to the right line.
        for store in liveness.deadStores.reversed() {
            let at = locator.next(store.name, initializer: store.initializer)
            let what = store.initializer ? "initial value of '\(store.name)'" : "value assigned to '\(store.name)'"
            out.append(
                Finding(
                    ruleID: ruleDeadStore,
                    severity: .warning,
                    message: "\(what) is never read (overwritten or out of scope first)",
                    file: file,
                    line: at?.line,
                    column: at?.column,
                    symbol: "\(owner).\(store.name)"
                )
            )
        }
        for name in liveness.unusedLets.reversed() {
            let at = locator.next(name, initializer: true)
            out.append(
                Finding(
                    ruleID: ruleUnusedBinding,
                    severity: .warning,
                    message: "'\(name)' is bound but never read (name it '_\(name)' if that is intended)",
                    file: file,
                    line: at?.line,
                    column: at?.column,
                    symbol: "\(owner).\(name)"
                )
            )
        }
        return out
    }

    /// `var` names declared anywhere in the body, and every name read by a `defer` body or a closure (live at
    /// every exit, since they run there or may run at any later point).
    private static func collectBindings(_ body: BlockExpr, vars: inout Set<String>, captured: inout Set<String>) {
        ExprWalker.visit(body) { e in
            switch e {
                case .closure(_, let b): captured.formUnion(ExprWalker.identifiers(in: b))
                default: break
            }
        }
        forEachStatement(in: body) { stmt in
            switch stmt {
                case .varBind(let n, _, _): vars.insert(n)
                case .deferStmt(_, _, let b): captured.formUnion(ExprWalker.identifiers(in: b))
                default: break
            }
        }
    }

    /// Every statement of a block and of the blocks nested in it (loops, `if`, `switch`, `do`/`catch`, blocks).
    static func forEachStatement(in block: BlockExpr, _ visit: (Stmt) -> Void) {
        func nested(_ e: Expr) {
            switch e {
                case .ifExpr(_, let t, let el):
                    walk(t)
                    if let el { walk(el) }
                case .switchExpr(_, let arms): for arm in arms { walk(arm.body) }
                case .block(let b): walk(b)
                case .doCatch(let b, _, let h):
                    walk(b)
                    walk(h)
                default: break
            }
        }
        func walk(_ b: BlockExpr) {
            for stmt in b.statements {
                visit(stmt)
                switch stmt {
                    case .forRange(let l): walk(l.body)
                    case .forIn(let l): walk(l.body)
                    case .forCond(let l): walk(l.body)
                    case .deferStmt(_, _, let d): walk(d)
                    case .expr(let e), .letBind(_, _, let e), .varBind(_, _, let e), .assign(_, _, let e),
                        .asyncLetBind(_, _, let e):
                        nested(e)
                    default: break
                }
            }
            if let t = b.trailingExpr { nested(t) }
        }
        walk(block)
    }
}
