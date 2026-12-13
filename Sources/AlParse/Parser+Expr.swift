internal import AlLex

extension Parser {
    struct BinaryOpInfo {
        let op: BinaryOp
        let prec: Int
        let tokenCount: Int
    }

    mutating func parseExpr(minPrec: Int = 1) throws(ParseError) -> Expr {
        var lhs = try parseUnary()
        while true {
            if current.newlineBefore && !isContinuationToken(current.kind) { break }
            if current.kind == .kwAs {
                if 11 < minPrec { break }
                advance()
                lhs = .cast(lhs, try parseType())
                continue
            }
            // Ternary conditional: `cond ? then_expr : else_expr` (right-associative, prec 2)
            if current.kind == .question, !current.adjacentPrev {
                if 2 < minPrec { break }
                advance()
                let thenExpr = try parseExpr(minPrec: 1)
                try expect(.colon, "':' in ternary expression")
                let elseExpr = try parseExpr(minPrec: 2)
                lhs = .ifExpr(
                    cond: lhs,
                    thenBranch: BlockExpr(statements: [], trailingExpr: thenExpr),
                    elseBranch: BlockExpr(statements: [], trailingExpr: elseExpr)
                )
                continue
            }
            // Range operator: `lo..hi` / `lo..=hi` (prec 6 — below arithmetic/bitwise, above `??`/`&&`/`||`)
            // Preserves open suffix slices `a[lo..]` by stopping before `]`.
            if current.kind == .dotDot || current.kind == .dotDotEq, peek().kind != .rBracket {
                if 6 < minPrec { break }
                let inclusive = current.kind == .dotDotEq
                advance()
                let rhs = try parseExpr(minPrec: 7)
                lhs = .range(start: lhs, end: rhs, inclusive: inclusive)
                continue
            }
            guard let info = binaryOpInfo(), info.prec >= minPrec else { break }
            for _ in 0 ..< info.tokenCount { advance() }
            let rhs = try parseExpr(minPrec: info.prec + 1)
            lhs = .binary(info.op, lhs, rhs)
        }
        return lhs
    }

    private func isContinuationToken(_ kind: TokenKind) -> Bool {
        switch kind {
            case .dot, .pipePipe, .ampAmp, .questionQ, .question, .imply, .equiv: return true
            default: return false
        }
    }

    private func binaryOpInfo() -> BinaryOpInfo? {
        if current.kind == .lt, peek().kind == .lt, peek().adjacentPrev {
            return BinaryOpInfo(op: .shl, prec: 8, tokenCount: 2)
        }
        if current.kind == .gt, peek().kind == .gt, peek().adjacentPrev {
            return BinaryOpInfo(op: .shr, prec: 8, tokenCount: 2)
        }
        switch current.kind {
            case .equiv: return BinaryOpInfo(op: .equiv, prec: 1, tokenCount: 1)
            case .imply: return BinaryOpInfo(op: .imply, prec: 2, tokenCount: 1)
            case .pipePipe: return BinaryOpInfo(op: .or, prec: 3, tokenCount: 1)
            case .ampAmp: return BinaryOpInfo(op: .and, prec: 4, tokenCount: 1)
            case .questionQ: return BinaryOpInfo(op: .coalesce, prec: 5, tokenCount: 1)
            case .eqEq: return BinaryOpInfo(op: .eq, prec: 6, tokenCount: 1)
            case .bangEq: return BinaryOpInfo(op: .ne, prec: 6, tokenCount: 1)
            case .lt: return BinaryOpInfo(op: .lt, prec: 6, tokenCount: 1)
            case .ltEq: return BinaryOpInfo(op: .le, prec: 6, tokenCount: 1)
            case .gt: return BinaryOpInfo(op: .gt, prec: 6, tokenCount: 1)
            case .gtEq: return BinaryOpInfo(op: .ge, prec: 6, tokenCount: 1)
            case .pipe: return BinaryOpInfo(op: .bitOr, prec: 7, tokenCount: 1)
            case .caret: return BinaryOpInfo(op: .bitXor, prec: 7, tokenCount: 1)
            case .amp: return BinaryOpInfo(op: .bitAnd, prec: 7, tokenCount: 1)
            case .plus: return BinaryOpInfo(op: .add, prec: 9, tokenCount: 1)
            case .minus: return BinaryOpInfo(op: .sub, prec: 9, tokenCount: 1)
            case .plusWrap: return BinaryOpInfo(op: .addWrap, prec: 9, tokenCount: 1)
            case .minusWrap: return BinaryOpInfo(op: .subWrap, prec: 9, tokenCount: 1)
            case .plusSat: return BinaryOpInfo(op: .addSat, prec: 9, tokenCount: 1)
            case .minusSat: return BinaryOpInfo(op: .subSat, prec: 9, tokenCount: 1)
            case .star: return BinaryOpInfo(op: .mul, prec: 10, tokenCount: 1)
            case .slash: return BinaryOpInfo(op: .div, prec: 10, tokenCount: 1)
            case .percent: return BinaryOpInfo(op: .mod, prec: 10, tokenCount: 1)
            case .starWrap: return BinaryOpInfo(op: .mulWrap, prec: 10, tokenCount: 1)
            case .starSat: return BinaryOpInfo(op: .mulSat, prec: 10, tokenCount: 1)
            default: return nil
        }
    }

    private mutating func parseUnary() throws(ParseError) -> Expr {
        switch current.kind {
            case .minus:
                advance()
                return .unary(.neg, try parseUnary())
            case .bang:
                advance()
                return .unary(.not, try parseUnary())
            case .tilde:
                advance()
                return .unary(.bitNot, try parseUnary())
            case .kwMut:
                advance()
                return .mutExpr(try parseUnary())
            default:
                if isIdent("move") {
                    advance()
                    return .moveExpr(try parseUnary())
                }
                if isIdent("await") {
                    advance()
                    return .awaitExpr(try parseUnary())
                }
                if isIdent("try") {
                    advance()
                    return .tryExpr(try parseUnary())
                }
                return try parsePostfix()
        }
    }

    private mutating func parsePostfix() throws(ParseError) -> Expr {
        var expr = try parsePrimary()
        while true {
            if current.kind == .dot {
                advance()
                expr = .member(base: expr, name: try expectIdent("member name"))
                continue
            }
            if current.kind == .lBracket, !current.newlineBefore {
                expr = try parseSubscriptOrSlice(base: expr)
                continue
            }
            if current.kind == .lt, current.adjacentPrev {
                let genExpr = try parseGenericCallOrType(callee: expr)
                expr = genExpr
                continue
            }
            if current.kind == .lParen, !current.newlineBefore {
                var args = try parseArgList()
                if !disallowTrailingBlock, current.kind == .lBrace, !current.newlineBefore {
                    args.append(CallArg(label: nil, mode: .borrow, value: try parseClosureOrBlock()))
                }
                expr = .call(callee: expr, genericArgs: [], args: args)
                continue
            }
            if !disallowTrailingBlock, current.kind == .lBrace, !current.newlineBefore {
                if case .ident = expr {
                    expr = .call(
                        callee: expr,
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: try parseClosureOrBlock())]
                    )
                    continue
                }
                if case .member = expr {
                    expr = .call(
                        callee: expr,
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: try parseClosureOrBlock())]
                    )
                    continue
                }
            }
            if current.kind == .question, current.adjacentPrev {
                advance()
                expr = .tryPropagate(expr)
                continue
            }
            break
        }
        return expr
    }

    private mutating func parseSubscriptOrSlice(base: Expr) throws(ParseError) -> Expr {
        advance()  // consume '['
        // Prefix-open slices: `a[..hi]`, `a[..=hi]`, `a[..]`
        if current.kind == .dotDot || current.kind == .dotDotEq {
            let inclusive = current.kind == .dotDotEq
            advance()
            let endExpr: Expr? = current.kind == .rBracket ? nil : try parseExpr()
            try expect(.rBracket, "']'")
            return .slice(base: base, start: nil, end: endExpr, inclusive: inclusive)
        }
        let first = try parseExpr()
        // If `parseExpr` consumed a range `lo..hi` or `lo..=hi`, promote to `.slice`!
        if case .range(let lo, let hi, let inclusive) = first {
            try expect(.rBracket, "']'")
            return .slice(base: base, start: lo, end: hi, inclusive: inclusive)
        }
        // Open suffix slices: `a[lo..]` / `a[lo..=]`
        if current.kind == .dotDot || current.kind == .dotDotEq {
            let inclusive = current.kind == .dotDotEq
            advance()
            let endExpr: Expr? = current.kind == .rBracket ? nil : try parseExpr()
            try expect(.rBracket, "']'")
            return .slice(base: base, start: first, end: endExpr, inclusive: inclusive)
        }
        try expect(.rBracket, "']'")
        return .index(base: base, index: first)
    }

    private mutating func parseGenericCallOrType(callee: Expr) throws(ParseError) -> Expr {
        advance()
        var genArgs: [TypeExpr] = []
        while current.kind != .gt && current.kind != .eof {
            genArgs.append(try parseType())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.gt, "'>'")
        // Support `Clock<Nanoseconds>.advance(...)` and `Atomic<u64>.create(0)`!
        if current.kind == .dot, case .ident(let baseName) = callee {
            return .genericType(name: baseName, args: genArgs)
        }
        return .call(callee: callee, genericArgs: genArgs, args: try parseArgList())
    }

    private mutating func parseClosureOrBlock() throws(ParseError) -> Expr {
        // Detect `{ x in ... }` or `{ x, y in ... }`
        if isClosureHeader() {
            try expect(.lBrace, "'{'")
            var params: [String] = []
            while current.kind == .ident {
                params.append(text(advance()))
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.kwIn, "'in'")
            let body = try parseBlockBodyUntilBrace()
            return .closure(params: params, body: body)
        }
        return .block(try parseBlock())
    }

    private func isClosureHeader() -> Bool {
        guard current.kind == .lBrace else { return false }
        var offset = 1
        while true {
            let tok = peek(offset)
            guard tok.kind == .ident else { return false }
            offset += 1
            let sep = peek(offset)
            if sep.kind == .kwIn { return true }
            if sep.kind == .comma {
                offset += 1
                continue
            }
            return false
        }
    }

    private mutating func parseBlockBodyUntilBrace() throws(ParseError) -> BlockExpr {
        var stmts: [Stmt] = []
        while current.kind != .rBrace && current.kind != .eof {
            stmts.append(try parseStmt())
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        if let last = stmts.last, case .expr(let trailing) = last {
            stmts.removeLast()
            return BlockExpr(statements: stmts, trailingExpr: trailing)
        }
        return BlockExpr(statements: stmts, trailingExpr: nil)
    }

    mutating func parseArgList() throws(ParseError) -> [CallArg] {
        try expect(.lParen, "'('")
        var args: [CallArg] = []
        while current.kind != .rParen && current.kind != .eof {
            var label: String?
            if current.kind == .ident, peek().kind == .colon {
                label = text(advance())
                advance()
            }
            var mode: ParamMode = .borrow
            if current.kind == .kwMut {
                mode = .mut
                advance()
            } else if isIdent("move") {
                mode = .move
                advance()
            }
            var isSpread = false
            if current.kind == .dotDot, peek().kind == .dot {
                advance()
                advance()
                isSpread = true
            }
            args.append(CallArg(label: label, mode: mode, value: try parseExpr(), isSpread: isSpread))
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        return args
    }

    private mutating func parsePrimary() throws(ParseError) -> Expr {
        switch current.kind {
            case .intLit: return .intLit(parseIntLiteral(text(advance())))
            case .floatLit:
                let raw = String(text(advance()).filter { $0 != "_" })
                return .floatLit(Double(raw) ?? 0.0)
            case .kwTrue:
                advance()
                return .boolLit(true)
            case .kwFalse:
                advance()
                return .boolLit(false)
            case .charLit: return .charLit(decodeCharLiteral(text(advance())))
            case .stringLit, .byteStringLit: return .stringLit(text(advance()))
            case .keyPath: return .keyPath(text(advance()))
            case .hash:
                advance()
                return .ident(try expectIdent("comptime parameter name"))
            case .ident:
                if isIdent("do"), peek().kind == .lBrace {
                    return try parseDoCatchExpr()
                }
                return .ident(text(advance()))
            case .dot: return try parseContextualPrimary()
            case .lBracket: return try parseBracketPrimary()
            case .lParen:
                advance()
                let inner = try parseExpr()
                try expect(.rParen, "')'")
                return inner
            case .kwIf: return try parseIfExpr()
            case .kwSwitch: return try parseSwitchExpr()
            case .lBrace:
                if disallowTrailingBlock {
                    throw ParseError(
                        message:
                            "trailing closure/block not allowed directly inside condition header; wrap in parentheses",
                        offset: current.offset
                    )
                }
                return try parseClosureOrBlock()
            default:
                throw ParseError(message: "expected expression, found '\(text(current))'", offset: current.offset)
        }
    }

    private mutating func parseDoCatchExpr() throws(ParseError) -> Expr {
        advance()  // 'do'
        let body = try parseBlock()
        guard isIdent("catch") else {
            throw ParseError(message: "expected 'catch' after 'do { ... }'", offset: current.offset)
        }
        advance()
        var binding: String?
        if current.kind == .ident, current.kind != .lBrace {
            binding = text(advance())
        }
        let catchBody = try parseBlock()
        return .doCatch(body: body, errorBinding: binding, catchBody: catchBody)
    }

    private mutating func parseContextualPrimary() throws(ParseError) -> Expr {
        advance()
        if current.kind == .lParen {
            return .contextualInit(try parseArgList())
        }
        let name = try expectIdent("contextual member name")
        var args: [CallArg]?
        if current.kind == .lParen, !current.newlineBefore {
            args = try parseArgList()
        }
        return .contextualMember(name: name, args: args)
    }

    private mutating func parseIfExpr() throws(ParseError) -> Expr {
        try expect(.kwIf, "'if'")
        let saved = disallowTrailingBlock
        disallowTrailingBlock = true
        let cond = try parseExpr()
        disallowTrailingBlock = saved
        let thenBranch = try parseBlock()
        var elseBranch: BlockExpr?
        if current.kind == .kwElse {
            advance()
            if current.kind == .kwIf {
                elseBranch = BlockExpr(statements: [], trailingExpr: try parseIfExpr())
            } else {
                elseBranch = try parseBlock()
            }
        }
        return .ifExpr(cond: cond, thenBranch: thenBranch, elseBranch: elseBranch)
    }

    private mutating func parseSwitchExpr() throws(ParseError) -> Expr {
        try expect(.kwSwitch, "'switch'")
        let saved = disallowTrailingBlock
        disallowTrailingBlock = true
        let subject = try parseExpr()
        disallowTrailingBlock = saved
        try expect(.lBrace, "'{'")
        var arms: [SwitchArm] = []
        while current.kind != .rBrace && current.kind != .eof {
            arms.append(try parseSwitchArm(savedDisallow: saved))
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return .switchExpr(subject: subject, arms: arms)
    }

    private mutating func parseSwitchArm(savedDisallow: Bool) throws(ParseError) -> SwitchArm {
        if current.kind == .kwDefault {
            advance()
            return SwitchArm(patterns: [], guardExpr: nil, isDefault: true, body: try parseBlock())
        }
        try expect(.kwCase, "'case'")
        var pats: [Pattern] = []
        while true {
            pats.append(try parsePattern())
            guard current.kind == .comma else { break }
            advance()
        }
        var guardExpr: Expr?
        if current.kind == .kwIf {
            advance()
            disallowTrailingBlock = true
            guardExpr = try parseExpr()
            disallowTrailingBlock = savedDisallow
        }
        return SwitchArm(patterns: pats, guardExpr: guardExpr, isDefault: false, body: try parseBlock())
    }

    private mutating func parsePattern() throws(ParseError) -> Pattern {
        if current.kind == .dot {
            advance()
            let caseName = try expectIdent("enum case name")
            var bindings: [String] = []
            if current.kind == .lParen {
                advance()
                while current.kind != .rParen && current.kind != .eof {
                    if current.kind == .kwLet || isIdent("move") { advance() }
                    bindings.append(try expectIdent("pattern binding"))
                    guard current.kind == .comma else { break }
                    advance()
                }
                try expect(.rParen, "')'")
            }
            return .enumCase(name: caseName, bindings: bindings)
        }
        if current.kind == .intLit { return .intLit(parseIntLiteral(text(advance()))) }
        if current.kind == .charLit { return .charLit(decodeCharLiteral(text(advance()))) }
        if isIdent("_") {
            advance()
            return .wildcard
        }
        throw ParseError(message: "expected pattern, found '\(text(current))'", offset: current.offset)
    }

    private func parseIntLiteral(_ raw: String) -> Int64 {
        let clean = raw.replacing("_", with: "")
        if clean.hasPrefix("0x") || clean.hasPrefix("0X") {
            return UInt64(clean.dropFirst(2), radix: 16).map { Int64(bitPattern: $0) } ?? 0
        }
        if clean.hasPrefix("0b") || clean.hasPrefix("0B") {
            return UInt64(clean.dropFirst(2), radix: 2).map { Int64(bitPattern: $0) } ?? 0
        }
        if let signed = Int64(clean) { return signed }
        return UInt64(clean).map { Int64(bitPattern: $0) } ?? 0
    }

    private func decodeCharLiteral(_ raw: String) -> UInt8 {
        let inner = raw.dropFirst().dropLast()
        switch inner {
            case "\\n": return 0x0A
            case "\\r": return 0x0D
            case "\\t": return 0x09
            case "\\0": return 0x00
            case "\\\\": return 0x5C
            case "\\'": return 0x27
            default: return inner.utf8.first ?? 0
        }
    }
}
