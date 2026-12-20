internal import AlLex

/// Wave 4 parser helpers for `@Attribute(args...)`, declarative `macro name(...) = expr`,
/// and unified `@name(...)` freestanding macro expressions.
extension Parser {
    mutating func parseAttributeModifier() throws(ParseError) -> AttributeDecl {
        let raw = text(advance())
        let attrName = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        var genericArgs: [TypeExpr] = []
        if current.kind == .lt {
            advance()
            while current.kind != .gt && current.kind != .eof {
                genericArgs.append(try parseType())
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.gt, "'>'")
        }
        let args = current.kind == .lParen ? try parseArgList() : []
        return AttributeDecl(name: attrName, genericArgs: genericArgs, args: args)
    }

    /// Parses `macro name(p1, p2) = expr` (Tier-0 declarative) OR `macro fun name(...) -> T { ... }` (Tier-1 pure VM).
    mutating func parseMacroDecl(mods: DeclModifiers) throws(ParseError) -> MacroDecl {
        advance()  // consume 'macro'
        if current.kind == .kwFun {
            let fn = try parseFunctionDecl(mods: mods)
            return MacroDecl(
                visibility: mods.visibility,
                name: fn.name,
                params: fn.params.map(\.name),
                body: .intLit(0),
                proceduralFunction: fn
            )
        }
        let name = try expectIdent("macro name")
        var params: [String] = []
        if current.kind == .lParen {
            advance()
            while current.kind != .rParen && current.kind != .eof {
                params.append(try expectIdent("macro parameter name"))
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.rParen, "')'")
        }
        try expect(.eq, "'='")
        let body = try parseExpr()
        return MacroDecl(visibility: mods.visibility, name: name, params: params, body: body)
    }

    /// Parses `@name` or `@name(args...)` freestanding macro expression (unified `@Name` syntax).
    mutating func parseFreestandingMacroExpr() throws(ParseError) -> Expr {
        let tok = advance()
        let raw = text(tok)
        let name = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        let line = lex.lineAndColumn(at: tok.offset).line
        if current.kind == .lParen {
            let args = try parseArgList()
            return .call(
                callee: .ident("__al_macro_\(name)"),
                genericArgs: [],
                args: args
            )
        }
        if name == "line" { return .intLit(Int64(line)) }
        if name == "file" { return .stringLit("\"<al>\"") }
        return .call(callee: .ident("__al_macro_\(name)"), genericArgs: [], args: [])
    }
}
