internal import AlParse

/// Every token-bearing expression node of a function body in source order, under the AST paths the planner uses
/// (`body.s[2].val.l`, `body.trail`, …). Nested blocks are walked too (loop bodies, `if` branches, `switch` arms,
/// closures), so counting same-text nodes before a node gives that node's occurrence among the body's tokens.
enum AlSourceOrder {
    struct Node: Equatable {
        let path: String
        /// Operator spelling (`+%`, `<`, `..=`, `!`) or `#<value>` for an integer literal.
        let key: String
    }

    static func nodes(in body: BlockExpr, prefix: String = "body") -> [Node] {
        var out: [Node] = []
        block(body, prefix, &out)
        return out
    }

    private static func block(_ b: BlockExpr, _ p: String, _ out: inout [Node]) {
        for (i, stmt) in b.statements.enumerated() { self.stmt(stmt, "\(p).s[\(i)]", &out) }
        if let t = b.trailingExpr { expr(t, "\(p).trail", &out) }
    }

    private static func stmt(_ s: Stmt, _ p: String, _ out: inout [Node]) {
        switch s {
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v), .ghostBind(_, _, let v):
                expr(v, "\(p).val", &out)
            case .assign(_, _, let v), .memberAssign(_, _, _, let v):
                expr(v, "\(p).rhs", &out)
            case .indexAssign(_, let idx, let v):
                expr(idx, "\(p).idx", &out)
                expr(v, "\(p).rhs", &out)
            case .returnStmt(let v):
                if let v { expr(v, "\(p).ret", &out) }
            case .throwStmt(let v):
                expr(v, "\(p).thr", &out)
            case .expr(let e):
                expr(e, "\(p).x", &out)
            case .deferStmt(_, _, let body):
                block(body, "\(p).body", &out)
            case .forRange(let l):
                expr(l.start, "\(p).lo", &out)
                out.append(Node(path: "\(p).range", key: l.inclusive ? "..=" : ".."))
                expr(l.end, "\(p).hi", &out)
                loopClauses(l.invariant, l.limit, l.body, p, &out)
            case .forCond(let l):
                expr(l.cond, "\(p).cond", &out)
                loopClauses(l.invariant, l.limit, l.body, p, &out)
            case .forIn(let l):
                expr(l.collection, "\(p).coll", &out)
                loopClauses(l.invariant, l.limit, l.body, p, &out)
            case .breakStmt, .continueStmt:
                break
        }
    }

    private static func loopClauses(_ inv: Expr?, _ lim: Expr?, _ body: BlockExpr, _ p: String, _ out: inout [Node]) {
        if let inv { expr(inv, "\(p).inv", &out) }
        if let lim { expr(lim, "\(p).lim", &out) }
        block(body, "\(p).body", &out)
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func expr(_ e: Expr, _ p: String, _ out: inout [Node]) {
        switch e {
            case .binary(let op, let l, let r):
                expr(l, "\(p).l", &out)
                out.append(Node(path: p, key: symbol(op)))
                expr(r, "\(p).r", &out)
            case .unary(let op, let inner):
                out.append(Node(path: p, key: op == .not ? "!" : op == .neg ? "-" : "~"))
                expr(inner, "\(p).u", &out)
            case .intLit(let n):
                out.append(Node(path: p, key: "#\(n)"))
            case .bigIntLit(let n):
                out.append(Node(path: p, key: "#\(n)"))
            case .boolLit(let b):
                out.append(Node(path: p, key: b ? "true" : "false"))
            case .ifExpr(let c, let t, let el):
                expr(c, "\(p).c", &out)
                block(t, "\(p).t", &out)
                if let el { block(el, "\(p).e", &out) }
            case .switchExpr(let subject, let arms):
                expr(subject, "\(p).subj", &out)
                for (i, arm) in arms.enumerated() { switchArm(arm, "\(p).a[\(i)]", &out) }
            case .range(let lo, let hi, let inc):
                expr(lo, "\(p).lo", &out)
                out.append(Node(path: "\(p).dots", key: inc ? "..=" : ".."))
                expr(hi, "\(p).hi", &out)
            case .slice(let base, let lo, let hi, let inc):
                expr(base, "\(p).b", &out)
                if let lo { expr(lo, "\(p).lo", &out) }
                out.append(Node(path: "\(p).dots", key: inc ? "..=" : ".."))
                if let hi { expr(hi, "\(p).hi", &out) }
            case .call(let callee, _, let args):
                expr(callee, "\(p).f", &out)
                for (i, a) in args.enumerated() { expr(a.value, "\(p).arg[\(i)]", &out) }
            case .contextualInit(let args), .contextualMember(_, let args?):
                for (i, a) in args.enumerated() { expr(a.value, "\(p).arg[\(i)]", &out) }
            case .member(let base, _):
                expr(base, "\(p).b", &out)
            case .index(let base, let idx):
                expr(base, "\(p).b", &out)
                expr(idx, "\(p).i", &out)
            case .arrayLit(let elems):
                for (i, x) in elems.enumerated() { expr(x, "\(p).el[\(i)]", &out) }
            case .dictLit(let entries):
                for (i, x) in entries.enumerated() {
                    expr(x.key, "\(p).k[\(i)]", &out)
                    expr(x.value, "\(p).v[\(i)]", &out)
                }
            case .tupleLit(let elems):
                for (i, x) in elems.enumerated() { expr(x.value, "\(p).t[\(i)]", &out) }
            case .spread(let inner), .cast(let inner, _), .moveExpr(let inner), .mutExpr(let inner),
                .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner):
                expr(inner, "\(p).w", &out)
            case .closure(_, let body):
                block(body, "\(p).cl", &out)
            case .block(let b):
                block(b, "\(p).blk", &out)
            case .doCatch(let body, _, let handler):
                block(body, "\(p).do", &out)
                block(handler, "\(p).catch", &out)
            default:
                break
        }
    }

    private static func switchArm(_ arm: SwitchArm, _ p: String, _ out: inout [Node]) {
        for (j, pattern) in arm.patterns.enumerated() {
            if case .intLit(let n) = pattern { out.append(Node(path: "\(p).p[\(j)]", key: "#\(n)")) }
            if case .bigIntLit(let n) = pattern { out.append(Node(path: "\(p).p[\(j)]", key: "#\(n)")) }
        }
        if let g = arm.guardExpr { expr(g, "\(p).g", &out) }
        block(arm.body, p, &out)
    }

    /// Source spelling of a binary operator (`<<` and `>>` are two adjacent tokens; the locator merges them).
    static func symbol(_ op: BinaryOp) -> String {
        switch op {
            case .add: "+"
            case .sub: "-"
            case .mul: "*"
            case .div: "/"
            case .mod: "%"
            case .addWrap: "+%"
            case .subWrap: "-%"
            case .mulWrap: "*%"
            case .addSat: "+|"
            case .subSat: "-|"
            case .mulSat: "*|"
            case .shl: "<<"
            case .shr: ">>"
            case .bitAnd: "&"
            case .bitOr: "|"
            case .bitXor: "^"
            case .eq: "=="
            case .ne: "!="
            case .lt: "<"
            case .le: "<="
            case .gt: ">"
            case .ge: ">="
            case .and: "&&"
            case .or: "||"
            case .imply: "==>"
            case .equiv: "<==>"
            case .coalesce: "??"
        }
    }
}
