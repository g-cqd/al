internal import AlLex

extension Parser {
    mutating func parseBlock() throws(ParseError) -> BlockExpr {
        let blockNode = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        var stmts: [Stmt] = []
        while current.kind != .rBrace && current.kind != .eof {
            let stmtNode = syntaxBuilder.beginNode(.stmt, startToken: cursor)
            stmts.append(try parseStmt())
            syntaxBuilder.endNode(stmtNode, endTokenExclusive: cursor)
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        syntaxBuilder.endNode(blockNode, endTokenExclusive: cursor)

        if let last = stmts.last, case .expr(let trailing) = last {
            stmts.removeLast()
            return BlockExpr(statements: stmts, trailingExpr: trailing)
        }
        return BlockExpr(statements: stmts, trailingExpr: nil)
    }

    mutating func parseStmt() throws(ParseError) -> Stmt {
        switch current.kind {
            case .kwLet, .kwVar:
                return try parseBindingStmt()
            case .kwReturn:
                advance()
                if current.kind == .rBrace || current.kind == .semicolon || current.newlineBefore
                    || current.kind == .eof
                {
                    return .returnStmt(nil)
                }
                return .returnStmt(try parseExpr())
            case .kwDefer:
                advance()
                var onErr = isIdent("on_err") || isIdent("on_error")
                if onErr {
                    advance()
                } else if current.kind == .lParen {
                    advance()
                    onErr = isIdent("on_err") || isIdent("on_error")
                    if onErr { advance() }
                    try expect(.rParen, "')'")
                }
                return .deferStmt(onError: onErr, body: try parseBlock())
            case .kwFor:
                return try parseForStmt()
            default:
                if isIdent("throw") {
                    advance()
                    return .throwStmt(try parseExpr())
                }
                if isIdent("async"), peek().kind == .kwLet {
                    advance()
                    return try parseAsyncLetStmt()
                }
                if isIdent("ghost"), peek().kind == .kwLet || peek().kind == .kwVar {
                    advance()
                    return try parseGhostBindStmt()
                }
                if isIdent("break") {
                    advance()
                    return .breakStmt
                }
                if isIdent("continue") {
                    advance()
                    return .continueStmt
                }
                if current.kind == .ident, let op = assignmentOp(peek().kind) {
                    let target = text(advance())
                    advance()
                    return .assign(target: target, op: op, value: try parseExpr())
                }
                let expr = try parseExpr()
                if case .member(.ident(let target), let field) = expr, let op = assignmentOp(current.kind) {
                    advance()
                    return .memberAssign(target: target, field: field, op: op, value: try parseExpr())
                }
                if case .index(.ident(let target), let idxExpr) = expr, current.kind == .eq {
                    advance()
                    return .indexAssign(target: target, index: idxExpr, value: try parseExpr())
                }
                return .expr(expr)
        }
    }

    private mutating func parseAsyncLetStmt() throws(ParseError) -> Stmt {
        advance()  // consume 'let'
        let name = try expectIdent("async let binding name")
        var ty: TypeExpr?
        if current.kind == .colon {
            advance()
            ty = try parseType()
        }
        try expect(.eq, "'='")
        return .asyncLetBind(name: name, type: ty, value: try parseExpr())
    }

    private mutating func parseGhostBindStmt() throws(ParseError) -> Stmt {
        advance()  // consume 'let' or 'var'
        let name = try expectIdent("ghost binding name")
        var ty: TypeExpr?
        if current.kind == .colon {
            advance()
            ty = try parseType()
        }
        try expect(.eq, "'='")
        return .ghostBind(name: name, type: ty, value: try parseExpr())
    }

    private mutating func parseBindingStmt() throws(ParseError) -> Stmt {
        let isVar = current.kind == .kwVar
        advance()
        let name = try expectIdent("binding name")
        var ty: TypeExpr?
        if current.kind == .colon {
            advance()
            ty = try parseType()
        }
        try expect(.eq, "'='")
        let val = try parseExpr()
        return isVar ? .varBind(name: name, type: ty, value: val) : .letBind(name: name, type: ty, value: val)
    }

    private func assignmentOp(_ kind: TokenKind) -> AssignOp? {
        switch kind {
            case .eq: return .set
            case .plusEq: return .add
            case .minusEq: return .sub
            case .starEq: return .mul
            case .pipeEq: return .bitOr
            case .ampEq: return .bitAnd
            case .caretEq: return .bitXor
            default: return nil
        }
    }

    private mutating func parseForStmt() throws(ParseError) -> Stmt {
        try expect(.kwFor, "'for'")
        let savedDisallow = disallowTrailingBlock
        disallowTrailingBlock = true

        if current.kind == .ident, peek().kind == .kwIn {
            let binding = text(advance())
            advance()
            let start = try parseExpr()
            let inclusive: Bool
            if current.kind == .dotDot {
                inclusive = false
                advance()
            } else if current.kind == .dotDotEq {
                inclusive = true
                advance()
            } else {
                disallowTrailingBlock = savedDisallow
                throw ParseError(message: "expected '..' or '..=' in range loop", offset: current.offset)
            }
            let end = try parseExpr()
            let (inv, lim) = try parseLoopClauses()
            disallowTrailingBlock = savedDisallow
            let body = try parseBlock()
            return .forRange(
                ForRangeStmt(
                    binding: binding,
                    start: start,
                    end: end,
                    inclusive: inclusive,
                    invariant: inv,
                    limit: lim,
                    body: body
                )
            )
        }

        let cond = try parseExpr()
        let (inv, lim) = try parseLoopClauses()
        disallowTrailingBlock = savedDisallow
        let body = try parseBlock()
        return .forCond(ForCondStmt(cond: cond, invariant: inv, limit: lim, body: body))
    }

    private mutating func parseLoopClauses() throws(ParseError) -> (invariant: Expr?, limit: Expr?) {
        var inv: Expr?
        var lim: Expr?
        while true {
            if isIdent("invariant") {
                advance()
                inv = try parseExpr()
            } else if isIdent("limit") {
                advance()
                lim = try parseExpr()
            } else {
                break
            }
        }
        return (inv, lim)
    }
}
