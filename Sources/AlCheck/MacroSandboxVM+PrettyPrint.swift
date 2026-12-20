public import AlParse

extension MacroSandboxVM {
    /// Renders a macro-expanded `ModuleFile` into readable, indented `al` source code for `al expand <file.al>`.
    public static func renderExpandedSummary(_ module: ModuleFile) -> String {
        var out: [String] = [
            "// al expand — \(module.name.joined(separator: "."))",
            "\(module.policy) mod \(module.name.joined(separator: "."))"
        ]
        for imp in module.imports {
            out.append("use \(imp.path.joined(separator: "."))")
        }
        for decl in module.declarations {
            if let rendered = renderDecl(decl, indent: "") {
                out.append("")
                out.append(rendered)
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    private static func renderDecl(_ decl: Decl, indent: String) -> String? {
        switch decl {
            case .structDecl(let s):
                return renderStruct(s, indent: indent)
            case .enumDecl(let e):
                return renderEnum(e, indent: indent)
            case .protocolDecl(let p):
                let body = p.requirements.map { "\(indent)    fun \($0.name)(\(renderParams($0.params)))" }
                return "\(indent)protocol \(p.name) {\n\(body.joined(separator: "\n"))\n\(indent)}"
            case .extendDecl(let ext):
                let conf =
                    ext.conformances.isEmpty ? "" : ": \(ext.conformances.map(\.description).joined(separator: ", "))"
                let methods = ext.methods.map { renderFunction($0, indent: indent + "    ") }
                return
                    "\(indent)extend \(ext.targetTypeName)\(conf) {\n\(methods.joined(separator: "\n\n"))\n\(indent)}"
            case .function(let fn):
                return renderFunction(fn, indent: indent)
            default:
                return nil
        }
    }

    private static func renderStruct(_ s: StructDecl, indent: String) -> String {
        let vis = s.visibility == .public ? "pub " : ""
        let lin = s.isLinear ? "linear " : ""
        let gen = s.genericParams.isEmpty ? "" : "<\(s.genericParams.map(\.name).joined(separator: ", "))>"
        let conf = s.conformances.isEmpty ? "" : ": \(s.conformances.map(\.description).joined(separator: ", "))"
        var lines: [String] = ["\(indent)\(vis)\(lin)struct \(s.name)\(gen)\(conf) {"]
        for f in s.fields {
            let fv = f.visibility == .public ? "pub " : (f.visibility == .private ? "private " : "")
            let kw = f.isMutable ? "var" : "let"
            let def = f.defaultValue.map { " = \(renderExpr($0))" } ?? ""
            lines.append("\(indent)    \(fv)\(kw) \(f.name): \(f.type)\(def)")
        }
        for m in s.methods {
            lines.append("")
            lines.append(renderFunction(m, indent: indent + "    "))
        }
        lines.append("\(indent)}")
        return lines.joined(separator: "\n")
    }

    private static func renderEnum(_ e: EnumDecl, indent: String) -> String {
        let vis = e.isPublic ? "pub " : ""
        let conf = e.conformances.isEmpty ? "" : ": \(e.conformances.map(\.description).joined(separator: ", "))"
        var lines: [String] = ["\(indent)\(vis)enum \(e.name)\(conf) {"]
        for c in e.cases {
            let payloads = c.payload.isEmpty ? "" : "(\(c.payload.map { "\($0.type)" }.joined(separator: ", ")))"
            lines.append("\(indent)    case \(c.name)\(payloads)")
        }
        for m in e.methods {
            lines.append("")
            lines.append(renderFunction(m, indent: indent + "    "))
        }
        lines.append("\(indent)}")
        return lines.joined(separator: "\n")
    }

    private static func renderParams(_ params: [ParamDecl]) -> String {
        params.map { p in
            let mode = p.mode == .mut ? "inout " : (p.mode == .move ? "consuming " : "")
            return "\(p.name): \(mode)\(p.type)"
        }
        .joined(separator: ", ")
    }

    private static func renderFunction(_ fn: FunctionDecl, indent: String) -> String {
        let vis = fn.visibility == .public ? "pub " : (fn.visibility == .private ? "private " : "")
        let stat = fn.isStatic ? "static " : ""
        let gen = fn.genericParams.isEmpty ? "" : "<\(fn.genericParams.map(\.name).joined(separator: ", "))>"
        let ret = fn.returnType.map { " -> \($0)" } ?? ""
        let header = "\(indent)\(vis)\(stat)fun \(fn.name)\(gen)(\(renderParams(fn.params)))\(ret)"
        return "\(header) \(renderBlock(fn.body, indent: indent))"
    }

    private static func renderBlock(_ block: BlockExpr, indent: String) -> String {
        let innerIndent = indent + "    "
        var lines: [String] = [block.isUnsafe ? "unsafe {" : "{"]
        for stmt in block.statements {
            lines.append(renderStmt(stmt, indent: innerIndent))
        }
        if let trail = block.trailingExpr {
            lines.append("\(innerIndent)\(renderExpr(trail))")
        }
        lines.append("\(indent)}")
        return lines.joined(separator: "\n")
    }

    private static func renderStmt(_ stmt: Stmt, indent: String) -> String {
        switch stmt {
            case .letBind(let n, let ty, let val):
                let t = ty.map { ": \($0)" } ?? ""
                return "\(indent)let \(n)\(t) = \(renderExpr(val))"
            case .varBind(let n, let ty, let val):
                let t = ty.map { ": \($0)" } ?? ""
                return "\(indent)var \(n)\(t) = \(renderExpr(val))"
            case .assign(let target, let op, let val):
                return "\(indent)\(target) \(renderAssignOp(op)) \(renderExpr(val))"
            case .memberAssign(let target, let field, let op, let val):
                return "\(indent)\(target).\(field) \(renderAssignOp(op)) \(renderExpr(val))"
            case .returnStmt(let expr):
                return expr.map { "\(indent)return \(renderExpr($0))" } ?? "\(indent)return"
            case .forRange(let fr):
                let dots = fr.inclusive ? "..." : ".."
                return
                    "\(indent)for \(fr.binding) in \(renderExpr(fr.start))\(dots)\(renderExpr(fr.end)) \(renderBlock(fr.body, indent: indent))"
            case .expr(let e):
                return "\(indent)\(renderExpr(e))"
            default:
                return "\(indent)/* \(stmt) */"
        }
    }

    private static func renderAssignOp(_ op: AssignOp) -> String {
        switch op {
            case .set: "="
            case .add: "+="
            case .sub: "-="
            case .mul: "*="
            case .bitOr: "|="
            case .bitAnd: "&="
            case .bitXor: "^="
        }
    }

    private static func renderExpr(_ expr: Expr) -> String {
        switch expr {
            case .intLit(let v): return "\(v)"
            case .bigIntLit(let li): return "\(li)"
            case .floatLit(let d): return "\(d)"
            case .boolLit(let b): return b ? "true" : "false"
            case .stringLit(let s): return s
            case .ident(let n): return n
            case .keyPath(let kp): return kp
            case .member(let base, let name): return "\(renderExpr(base)).\(name)"
            case .index(let base, let idx): return "\(renderExpr(base))[\(renderExpr(idx))]"
            case .unary(let op, let inner):
                let sym = op == .neg ? "-" : (op == .not ? "!" : "~")
                return "\(sym)\(renderExpr(inner))"
            case .binary(let op, let lhs, let rhs):
                return "(\(renderExpr(lhs)) \(renderBinaryOp(op)) \(renderExpr(rhs)))"
            case .ifExpr(let c, let t, let e):
                let thenStr = t.trailingExpr.map(renderExpr) ?? "{ ... }"
                let elseStr = e?.trailingExpr.map(renderExpr) ?? "{ ... }"
                return "if \(renderExpr(c)) { \(thenStr) } else { \(elseStr) }"
            case .cast(let inner, let ty):
                return "(\(renderExpr(inner)) as \(ty))"
            case .call(let callee, let genArgs, let args):
                let g = genArgs.isEmpty ? "" : "<\(genArgs.map(\.description).joined(separator: ", "))>"
                let a =
                    args.map { arg in
                        let lbl = arg.label.map { "\($0): " } ?? ""
                        return "\(lbl)\(renderExpr(arg.value))"
                    }
                    .joined(separator: ", ")
                return "\(renderExpr(callee))\(g)(\(a))"
            case .arrayLit(let items):
                return "[\(items.map(renderExpr).joined(separator: ", "))]"
            case .tupleLit(let elems):
                return "(\(elems.map { renderExpr($0.value) }.joined(separator: ", ")))"
            default:
                return "\(expr)"
        }
    }

    private static func renderBinaryOp(_ op: BinaryOp) -> String {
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
