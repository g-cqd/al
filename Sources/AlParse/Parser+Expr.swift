internal import AlLex

extension Parser {
    struct BinaryOpInfo {
        let op: BinaryOp
        let prec: Int
        let tokenCount: Int
    }

    func isContinuationToken(_ kind: TokenKind) -> Bool {
        switch kind {
            case .dot, .pipePipe, .ampAmp, .questionQ, .question, .imply, .equiv: return true
            default: return false
        }
    }

    /// Whether the current token, which starts a new line, continues the expression on the previous line.
    /// Besides the continuation tokens, a binary operator continues it when whitespace follows it (Swift's rule:
    /// an operator with whitespace on both sides is infix), so `let x = a` / `- b` is `a - b`, never a discarded
    /// `-b` statement; `-b` written without the space still starts a new expression.
    func continuesPreviousLine() -> Bool {
        if isContinuationToken(current.kind) { return true }
        guard let info = binaryOpInfo() else { return false }
        let after = peek(info.tokenCount)
        return !after.adjacentPrev && !after.newlineBefore
    }

    func binaryOpInfo() -> BinaryOpInfo? {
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

    mutating func parsePostfix() throws(ParseError) -> Expr {
        let base = try parsePrimary()
        return try parsePostfixSuffix(startingWith: base)
    }

    mutating func parsePostfixSuffix(startingWith initial: Expr) throws(ParseError) -> Expr {
        var expr = initial
        var chainSteps = 0
        while true {
            chainSteps += 1
            if chainSteps > 256 {
                throw ParseError(
                    message: "maximum postfix expression chain depth (256) exceeded",
                    offset: current.offset
                )
            }
            if current.kind == .dot {
                advance()
                if current.kind == .intLit {
                    let raw = text(advance()).replacing("_", with: "")
                    guard let idx = Int(raw), idx >= 0 else {
                        throw ParseError(message: "invalid tuple index '\(raw)'", offset: current.offset)
                    }
                    expr = .member(base: expr, name: "__al_field_\(idx)")
                    continue
                }
                if current.kind == .floatLit {
                    let raw = text(advance())
                    let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
                    if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), a >= 0, b >= 0 {
                        expr = .member(
                            base: .member(base: expr, name: "__al_field_\(a)"),
                            name: "__al_field_\(b)"
                        )
                        continue
                    }
                    throw ParseError(message: "invalid tuple index '\(raw)'", offset: current.offset)
                }
                expr = .member(base: expr, name: try expectIdent("member name"))
                continue
            }
            if current.kind == .lBracket, !current.newlineBefore {
                expr = try parseSubscriptOrSlice(base: expr)
                continue
            }
            if current.kind == .lt, looksLikeGenericArgList() {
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

    /// Disambiguates `foo<T>(x)` / `Array<u8>.empty()` from less-than comparisons `a<b` without
    /// relying on whitespace: scans balanced `< Type, ... >` and requires `(`, `.`, or `{` after `>`.
    private func looksLikeGenericArgList() -> Bool {
        var offset = 1
        var angleDepth = 1
        while offset < 64 {
            let tok = peek(offset)
            switch tok.kind {
                case .ident, .comma, .intLit, .hash, .lBracket, .rBracket, .lParen, .rParen, .colon, .dot:
                    offset += 1
                case .question:
                    // Only treat `?` as an optional type suffix when tightly adjacent to the type (`T?`),
                    // never as a spaced ternary operator (`value < 0 ? 0 : (value > ...)`).
                    if !tok.adjacentPrev { return false }
                    offset += 1
                case .lt:
                    angleDepth += 1
                    offset += 1
                case .gt:
                    angleDepth -= 1
                    offset += 1
                    if angleDepth == 0 {
                        let next = peek(offset).kind
                        return next == .lParen || next == .dot || next == .lBrace
                    }
                default:
                    return false
            }
        }
        return false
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

    func isClosureHeader() -> Bool {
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
        try parseBlockBodyUntilBraceIterative()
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
            try rejectLegacyArgumentMode()
            if current.kind == .kwMut || isOwnershipPrefix("inout") {
                mode = .mut
                advance()
            } else if isIdent("move") || isOwnershipPrefix("consume") {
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
            case .intLit:
                let tok = advance()
                return try parseIntLiteralExpr(text(tok), offset: tok.offset)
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
                if isIdent("unsafe"), peek().kind == .lBrace {
                    advance()
                    let b = try parseBlockIterative()
                    return .block(BlockExpr(statements: b.statements, trailingExpr: b.trailingExpr, isUnsafe: true))
                }
                return .ident(text(advance()))
            case .dot: return try parseContextualPrimary()
            case .lBracket: return try parseBracketPrimary()
            case .lParen:
                return try parseParenOrTupleExpr()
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

    private mutating func parseParenOrTupleExpr() throws(ParseError) -> Expr {
        let startOffset = current.offset
        try expect(.lParen, "'('")
        var firstLabel: String?
        if current.kind == .ident, peek().kind == .colon {
            firstLabel = text(advance())
            advance()
        }
        let firstVal = try parseExpr()
        if current.kind == .comma {
            var elems: [TupleExprElement] = [TupleExprElement(label: firstLabel, value: firstVal)]
            while current.kind == .comma {
                advance()
                if current.kind == .rParen { break }
                var lbl: String?
                if current.kind == .ident, peek().kind == .colon {
                    lbl = text(advance())
                    advance()
                }
                elems.append(TupleExprElement(label: lbl, value: try parseExpr()))
            }
            try expect(.rParen, "')'")
            if elems.count < 2 {
                throw ParseError(message: "tuple literal requires at least two elements", offset: startOffset)
            }
            return .tupleLit(elems)
        }
        if firstLabel != nil {
            throw ParseError(message: "tuple literal requires at least two elements", offset: startOffset)
        }
        try expect(.rParen, "')'")
        return firstVal
    }

    private mutating func parseDoCatchExpr() throws(ParseError) -> Expr {
        try enterRecursion()
        defer { leaveRecursion() }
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
        try parseIfExprIterative()
    }

    private mutating func parseSwitchExpr() throws(ParseError) -> Expr {
        try enterRecursion()
        defer { leaveRecursion() }
        try expect(.kwSwitch, "'switch'")
        let saved = disallowTrailingBlock
        disallowTrailingBlock = true
        let subject = try parseExpr()
        disallowTrailingBlock = saved
        try expect(.lBrace, "'{'")
        var arms: [SwitchArm] = []
        while current.kind != .rBrace && current.kind != .eof {
            arms.append(try parseSwitchArm(savedDisallow: saved))
            try rejectSemicolon()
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
        if current.kind == .minus {
            let minusTok = advance()
            let tok = try expect(.intLit, "integer literal after '-'")
            guard let raw = LiteralInt.parse(text(tok)) else {
                throw ParseError(
                    message: "integer literal '-\(text(tok))' is out of range (more than 256 bits)",
                    offset: minusTok.offset
                )
            }
            let value = raw.negated()
            return value.int64Value.map { .intLit($0) } ?? .bigIntLit(value)
        }
        if current.kind == .intLit {
            let tok = advance()
            guard let value = LiteralInt.parse(text(tok)) else {
                throw ParseError(
                    message: "integer literal '\(text(tok))' is out of range (more than 256 bits)",
                    offset: tok.offset
                )
            }
            return value.int64Value.map { .intLit($0) } ?? .bigIntLit(value)
        }
        if current.kind == .charLit { return .charLit(decodeCharLiteral(text(advance()))) }
        if isIdent("_") {
            advance()
            return .wildcard
        }
        throw ParseError(message: "expected pattern, found '\(text(current))'", offset: current.offset)
    }

    /// An integer literal with its exact value: `.intLit` when it fits `Int64`, `.bigIntLit` up to 256 bits.
    private func parseIntLiteralExpr(_ raw: String, offset: Int) throws(ParseError) -> Expr {
        guard let value = LiteralInt.parse(raw) else {
            throw ParseError(message: "integer literal '\(raw)' is out of range (more than 256 bits)", offset: offset)
        }
        if let small = value.int64Value { return .intLit(small) }
        return .bigIntLit(value)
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

extension Parser {
    /// `mut x` / `move x` arguments are spelled `inout x` / `consume x`.
    func rejectLegacyArgumentMode() throws(ParseError) {
        if current.kind == .kwMut {
            throw ParseError(message: "'mut' was renamed: write 'inout x'", offset: current.offset)
        }
        if isIdent("move") {
            throw ParseError(message: "'move' was renamed: write 'consume x'", offset: current.offset)
        }
    }
}
