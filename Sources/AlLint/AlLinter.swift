public import AlParse

/// Metrics and complexity linter for `.al` source files (mirrors AemiFamily `.swiftlint.yml`).
///
/// Enforces:
/// - `file_length`: keeps `.al` modules cleanly split (default <= 350 lines).
/// - `cyclomatic_complexity`: limits decision branches (`if`, `for`, `&&`, `||`, ternary) per function.
/// - `function_length`: caps statement count per function body.
/// - `redundant_total`: flags unnecessary `spec { effects total }` since `total` is the default!
public enum AlLinter {
    public static func lint(
        source: String,
        module: ModuleFile,
        config: AlLintConfig = .default
    ) -> [AlLintViolation] {
        var violations: [AlLintViolation] = []
        let lineCount = source.split(separator: "\n", omittingEmptySubsequences: false).count
        if lineCount > config.maxFileLines {
            violations.append(
                AlLintViolation(
                    rule: "file_length",
                    message: "file has \(lineCount) lines (max \(config.maxFileLines)); split into focused modules"
                )
            )
        }

        for decl in module.declarations {
            lintDecl(decl, config: config, into: &violations)
        }
        return violations
    }

    private static func lintDecl(_ decl: Decl, config: AlLintConfig, into out: inout [AlLintViolation]) {
        switch decl {
            case .function(let fn):
                lintFunction(fn, config: config, into: &out)
            case .structDecl(let st):
                for method in st.methods { lintFunction(method, config: config, into: &out) }
            case .enumDecl(let en):
                for method in en.methods { lintFunction(method, config: config, into: &out) }
            case .actorDecl(let act):
                for method in act.methods { lintFunction(method, config: config, into: &out) }
            case .extendDecl(let ext):
                for method in ext.methods { lintFunction(method, config: config, into: &out) }
            case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl:
                break
        }
    }

    private static func lintFunction(_ fn: FunctionDecl, config: AlLintConfig, into out: inout [AlLintViolation]) {
        if config.forbidRedundantTotal, let spec = fn.spec,
            spec.effects == [.total],
            spec.requires.isEmpty && spec.ensures.isEmpty && spec.invariants.isEmpty && spec.limits.isEmpty
                && spec.proves.isEmpty
        {
            out.append(
                AlLintViolation(
                    rule: "redundant_total",
                    symbol: fn.name,
                    message: "'spec { effects total }' is redundant ('total' is the implicit default)"
                )
            )
        }

        let complexity = 1 + blockComplexity(fn.body)
        if complexity > config.maxCyclomaticComplexity {
            out.append(
                AlLintViolation(
                    rule: "cyclomatic_complexity",
                    symbol: fn.name,
                    message:
                        "function '\(fn.name)' has cyclomatic complexity \(complexity) (max \(config.maxCyclomaticComplexity))"
                )
            )
        }

        let stmts = blockStatementCount(fn.body)
        if stmts > config.maxFunctionStatements {
            out.append(
                AlLintViolation(
                    rule: "function_length",
                    symbol: fn.name,
                    message: "function '\(fn.name)' has \(stmts) statements (max \(config.maxFunctionStatements))"
                )
            )
        }
    }

    private static func blockComplexity(_ block: BlockExpr) -> Int {
        var score = 0
        for stmt in block.statements { score += stmtComplexity(stmt) }
        if let trailing = block.trailingExpr { score += exprComplexity(trailing) }
        return score
    }

    private static func stmtComplexity(_ stmt: Stmt) -> Int {
        switch stmt {
            case .letBind(_, _, let v), .asyncLetBind(_, _, let v), .varBind(_, _, let v),
                .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                return exprComplexity(v)
            case .indexAssign(_, let i, let v):
                return exprComplexity(i) + exprComplexity(v)
            case .returnStmt(let v):
                return v.map(exprComplexity) ?? 0
            case .forRange(let l):
                return 1 + blockComplexity(l.body)
            case .forCond(let l):
                return 1 + exprComplexity(l.cond) + blockComplexity(l.body)
            case .deferStmt(_, let b):
                return blockComplexity(b)
            case .throwStmt(let e):
                return exprComplexity(e)
            case .breakStmt, .continueStmt:
                return 0
        }
    }

    private static func exprComplexity(_ expr: Expr) -> Int {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                let branch = (op == .and || op == .or) ? 1 : 0
                return branch + exprComplexity(lhs) + exprComplexity(rhs)
            case .ifExpr(let cond, let thenB, let elseB):
                return 1 + exprComplexity(cond) + blockComplexity(thenB) + (elseB.map(blockComplexity) ?? 0)
            case .switchExpr(let sub, let arms):
                // Mirrors .swiftlint.yml `ignores_case_statements: true`: switch itself counts 1 + arm bodies
                return 1 + exprComplexity(sub) + arms.reduce(0) { $0 + blockComplexity($1.body) }
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .tryExpr(let i),
                .tryPropagate(let i):
                return exprComplexity(i)
            case .doCatch(let b, _, let c):
                return 1 + blockComplexity(b) + blockComplexity(c)
            case .call(let c, _, let args):
                return exprComplexity(c) + args.reduce(0) { $0 + exprComplexity($1.value) }
            case .member(let b, _):
                return exprComplexity(b)
            case .index(let b, let i):
                return exprComplexity(b) + exprComplexity(i)
            case .block(let b):
                return blockComplexity(b)
            default:
                return 0
        }
    }

    private static func blockStatementCount(_ block: BlockExpr) -> Int {
        var total = block.statements.count + (block.trailingExpr != nil ? 1 : 0)
        for stmt in block.statements {
            switch stmt {
                case .forRange(let l): total += blockStatementCount(l.body)
                case .forCond(let l): total += blockStatementCount(l.body)
                case .deferStmt(_, let b): total += blockStatementCount(b)
                case .throwStmt: total += 1
                case .expr(.ifExpr(_, let t, let e)):
                    total += blockStatementCount(t) + (e.map(blockStatementCount) ?? 0)
                default: break
            }
        }
        return total
    }
}
