internal import AlLex

extension Parser {
    mutating func parseBlock() throws(ParseError) -> BlockExpr {
        try parseBlockIterative()
    }

    mutating func parseStmt() throws(ParseError) -> Stmt {
        try rejectSemicolon()
        switch current.kind {
            case .kwLet, .kwVar:
                return try parseBindingStmt()
            case .kwReturn:
                advance()
                try rejectSemicolon()
                if current.kind == .rBrace || current.newlineBefore || current.kind == .eof {
                    return .returnStmt(nil)
                }
                return .returnStmt(try parseExpr())
            case .kwDefer:
                return try parseDeferStmt()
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
                if let place = Self.encodePlaceLvalue(expr), let op = assignmentOp(current.kind) {
                    advance()
                    let rhs = try parseExpr()
                    return Self.makePlaceAssign(place: place, op: op, rhs: rhs)
                }
                return .expr(expr)
        }
    }

    private enum ParsedPlace {
        case memberPath(root: String, path: String)
        case spanIndex(root: String, index: Expr)
        case nestedSpanIndex(root: String, fieldPath: String, index: Expr)
    }

    private static func encodePlaceLvalue(_ expr: Expr) -> ParsedPlace? {
        switch expr {
            case .member(let base, let field):
                if let (root, prefix) = flattenMemberChain(base) {
                    return .memberPath(root: root, path: prefix.isEmpty ? field : "\(prefix).\(field)")
                }
                return nil
            case .index(.ident(let target), let idxExpr):
                return .spanIndex(root: target, index: idxExpr)
            case .index(.member(let base, let field), let idxExpr):
                if let (root, prefix) = flattenMemberChain(base) {
                    return .nestedSpanIndex(
                        root: root,
                        fieldPath: prefix.isEmpty ? field : "\(prefix).\(field)",
                        index: idxExpr
                    )
                }
                return nil
            default:
                return nil
        }
    }

    private static func flattenMemberChain(_ expr: Expr) -> (root: String, path: String)? {
        switch expr {
            case .ident(let name):
                return (name, "")
            case .member(let base, let field):
                guard let (root, prefix) = flattenMemberChain(base) else { return nil }
                return (root, prefix.isEmpty ? field : "\(prefix).\(field)")
            default:
                return nil
        }
    }

    private static func makePlaceAssign(place: ParsedPlace, op: AssignOp, rhs: Expr) -> Stmt {
        switch place {
            case .memberPath(let root, let path):
                return .memberAssign(target: root, field: path, op: op, value: rhs)
            case .spanIndex(let root, let idxExpr):
                let finalVal = expandCompoundRhs(lhs: .index(base: .ident(root), index: idxExpr), op: op, rhs: rhs)
                return .indexAssign(target: root, index: idxExpr, value: finalVal)
            case .nestedSpanIndex(let root, let fieldPath, let idxExpr):
                let baseExpr = rebuildMemberExpr(root: root, path: fieldPath)
                let finalVal = expandCompoundRhs(lhs: .index(base: baseExpr, index: idxExpr), op: op, rhs: rhs)
                return .indexAssign(target: "\(root).\(fieldPath)", index: idxExpr, value: finalVal)
        }
    }

    private static func rebuildMemberExpr(root: String, path: String) -> Expr {
        var cur = Expr.ident(root)
        for seg in path.split(separator: ".") {
            cur = .member(base: cur, name: String(seg))
        }
        return cur
    }

    private static func expandCompoundRhs(lhs: Expr, op: AssignOp, rhs: Expr) -> Expr {
        guard op != .set else { return rhs }
        let binOp: BinaryOp =
            switch op {
                case .add: .add
                case .sub: .sub
                case .mul: .mul
                case .bitOr: .bitOr
                case .bitAnd: .bitAnd
                case .bitXor: .bitXor
                case .set: .add
            }
        return .binary(binOp, lhs, rhs)
    }

    private mutating func parseDeferStmt() throws(ParseError) -> Stmt {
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
        let blockNode = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        var errBinding: String? = nil
        if current.kind == .ident, peek().kind == .kwIn {
            errBinding = text(advance())
            advance()
        }
        var stmts: [Stmt] = []
        while current.kind != .rBrace && current.kind != .eof {
            stmts.append(try parseStmt())
            try endStatement()
        }
        try expect(.rBrace, "'}'")
        syntaxBuilder.endNode(blockNode, endTokenExclusive: cursor)
        var trailing: Expr?
        if let last = stmts.last, case .expr(let t) = last {
            stmts.removeLast()
            trailing = t
        }
        return .deferStmt(
            onError: onErr,
            errorBinding: errBinding,
            body: BlockExpr(statements: stmts, trailingExpr: trailing)
        )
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

    /// Parses iterable decomposition (`let [first, ...remaining] = xs`, `let [h, ...m, l] = xs`)
    /// or positional struct decomposition (`let (x, y) = pt`) into core binding statements.
    mutating func parseDestructuringBindingStmts() throws(ParseError) -> [Stmt] {
        let isVar = current.kind == .kwVar
        let anchorOffset = current.offset
        advance()  // consume 'let' or 'var'
        if current.kind == .lBracket {
            return try parseArrayDestructuring(isVar: isVar, anchorOffset: anchorOffset)
        }
        return try parseTupleDestructuring(isVar: isVar, anchorOffset: anchorOffset)
    }

    private mutating func parseArrayDestructuring(isVar: Bool, anchorOffset: Int) throws(ParseError) -> [Stmt] {
        advance()  // consume '['
        var prefixNames: [String] = []
        var restName: String?
        var suffixNames: [String] = []
        while current.kind != .rBracket && current.kind != .eof {
            if current.kind == .dotDot, peek().kind == .dot {
                guard restName == nil else {
                    throw ParseError(
                        message: "at most one '...rest' pattern is allowed in iterable decomposition",
                        offset: current.offset
                    )
                }
                advance()
                advance()
                restName = try expectIdent("rest slice binding name")
            } else {
                let name = try expectIdent("iterable element binding name")
                if restName == nil { prefixNames.append(name) } else { suffixNames.append(name) }
            }
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rBracket, "']'")
        try expect(.eq, "'='")
        let val = try parseExpr()
        return expandArrayDestructuring(
            isVar: isVar,
            anchorOffset: anchorOffset,
            prefixNames: prefixNames,
            restName: restName,
            suffixNames: suffixNames,
            value: val
        )
    }

    private func expandArrayDestructuring(
        isVar: Bool,
        anchorOffset: Int,
        prefixNames: [String],
        restName: String?,
        suffixNames: [String],
        value: Expr
    ) -> [Stmt] {
        var out: [Stmt] = []
        let srcExpr: Expr
        if case .ident = value {
            srcExpr = value
        } else {
            let tmpName = "__al_decomp_\(anchorOffset)"
            out.append(.letBind(name: tmpName, type: nil, value: value))
            srcExpr = .ident(tmpName)
        }
        func bind(_ name: String, _ expr: Expr) {
            out.append(
                isVar ? .varBind(name: name, type: nil, value: expr) : .letBind(name: name, type: nil, value: expr)
            )
        }
        for (idx, name) in prefixNames.enumerated() where name != "_" {
            bind(name, .index(base: srcExpr, index: .intLit(Int64(idx))))
        }
        if let restName, restName != "_" {
            let startExpr: Expr? = prefixNames.isEmpty ? nil : .intLit(Int64(prefixNames.count))
            let endExpr: Expr? =
                suffixNames.isEmpty
                ? nil
                : .binary(.sub, .member(base: srcExpr, name: "count"), .intLit(Int64(suffixNames.count)))
            bind(restName, .slice(base: srcExpr, start: startExpr, end: endExpr, inclusive: false))
        }
        for (sIdx, name) in suffixNames.enumerated() where name != "_" {
            let backOffset = Int64(suffixNames.count - sIdx)
            let idxExpr: Expr = .binary(.sub, .member(base: srcExpr, name: "count"), .intLit(backOffset))
            bind(name, .index(base: srcExpr, index: idxExpr))
        }
        return out
    }

    private mutating func parseTupleDestructuring(isVar: Bool, anchorOffset: Int) throws(ParseError) -> [Stmt] {
        try expect(.lParen, "'('")
        var fields: [String] = []
        while current.kind != .rParen && current.kind != .eof {
            fields.append(try expectIdent("struct field binding name"))
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        try expect(.eq, "'='")
        let val = try parseExpr()
        var out: [Stmt] = []
        let srcExpr: Expr
        if case .ident = val {
            srcExpr = val
        } else {
            let tmpName = "__al_tuple_\(anchorOffset)"
            out.append(.letBind(name: tmpName, type: nil, value: val))
            srcExpr = .ident(tmpName)
        }
        for (idx, name) in fields.enumerated() where name != "_" {
            let fieldExpr: Expr = .member(base: srcExpr, name: "__al_field_\(idx)")
            out.append(
                isVar
                    ? .varBind(name: name, type: nil, value: fieldExpr)
                    : .letBind(name: name, type: nil, value: fieldExpr)
            )
        }
        return out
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
            if case .range(let lo, let hi, let inclusive) = start {
                let (inv, lim) = try parseLoopClauses()
                disallowTrailingBlock = savedDisallow
                let body = try parseBlock()
                return .forRange(
                    ForRangeStmt(
                        binding: binding,
                        start: lo,
                        end: hi,
                        inclusive: inclusive,
                        invariant: inv,
                        limit: lim,
                        body: body
                    )
                )
            }
            if current.kind == .dotDot || current.kind == .dotDotEq {
                let inclusive = current.kind == .dotDotEq
                advance()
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
            // Swift-style `for elem in collection [invariant ...] [limit ...] { ... }`
            let (inv, lim) = try parseLoopClauses()
            disallowTrailingBlock = savedDisallow
            let body = try parseBlock()
            return .forIn(
                ForInStmt(binding: binding, collection: start, invariant: inv, limit: lim, body: body)
            )
        }

        let cond = try parseExpr()
        let (inv, lim) = try parseLoopClauses()
        disallowTrailingBlock = savedDisallow
        let body = try parseBlock()
        return .forCond(ForCondStmt(cond: cond, invariant: inv, limit: lim, body: body))
    }

    mutating func parseLoopClauses() throws(ParseError) -> (invariant: Expr?, limit: Expr?) {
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
