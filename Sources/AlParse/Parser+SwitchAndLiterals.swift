internal import AlLex

extension Parser {
    mutating func parseSwitchExpr() throws(ParseError) -> Expr {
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

    mutating func parseSwitchArm(savedDisallow: Bool) throws(ParseError) -> SwitchArm {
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

    mutating func parsePattern() throws(ParseError) -> Pattern {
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
    func parseIntLiteralExpr(_ raw: String, offset: Int) throws(ParseError) -> Expr {
        guard let value = LiteralInt.parse(raw) else {
            throw ParseError(message: "integer literal '\(raw)' is out of range (more than 256 bits)", offset: offset)
        }
        if let small = value.int64Value { return .intLit(small) }
        return .bigIntLit(value)
    }

    func decodeCharLiteral(_ raw: String) -> UInt8 {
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
    /// Call-site exclusive arguments are spelled `&x` (not `mut x` or `inout x`), and ownership transfer is `consume x`.
    func rejectLegacyArgumentMode() throws(ParseError) {
        if current.kind == .kwMut {
            throw ParseError(message: "'mut' was renamed: write '&x'", offset: current.offset)
        }
        if isOwnershipPrefix("inout") {
            throw ParseError(message: "'inout' at call sites was replaced by '&': write '&x'", offset: current.offset)
        }
        if isIdent("move") {
            throw ParseError(message: "'move' was renamed: write 'consume x'", offset: current.offset)
        }
    }
}
