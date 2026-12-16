public import AlLex

/// Single-pass LL(1) + Pratt parser for `al`.
public struct Parser: Sendable {
    let lex: LexResult
    var cursor: Int = 0
    var depth: Int = 0
    var disallowTrailingBlock: Bool = false
    var syntaxBuilder: AlSyntaxBuilder
    var currentTypeScope: String?
    /// Legacy-syntax sites seen while parsing; only filled by `Migration.plan(for:)`.
    var migration = MigrationRecorder()
    /// Parameter-list bookkeeping for the receiver of the function being parsed (migration only).
    var lastSelfParamWord: String?
    /// Family 1 rules: legacy spellings are errors and every non-static member `fun` has an implicit `self`.
    var strictFamily1 = true
    /// `operator fun` and `subscript` keep an explicit `self` parameter (they have no implicit receiver).
    var explicitSelfAllowed = false
    /// The actor whose default isolation the member being parsed received (migration only).
    var defaultedActorIsolation: String?

    private static let maxBlockDepth = 512
    private static let maxExprChainDepth = 256
    private static let maxTypeNestingDepth = 128
    private static let maxOptionalChainDepth = 16
    var typeDepth: Int = 0
    var exprDepth: Int = 0

    mutating func enterRecursion() throws(ParseError) {
        depth += 1
        if depth > Self.maxBlockDepth {
            throw ParseError(
                message: "maximum block nesting depth (\(Self.maxBlockDepth)) exceeded",
                offset: current.offset
            )
        }
    }

    mutating func leaveRecursion() {
        depth = AlParseContracts.decrementDepth(depth)
    }

    /// Iterative O(n) pre-scan preventing pathological nesting/chain depth (`{`, `[`, `(`,
    /// `<T<...>>`, `~~~x`, `a.b.c...`, `T????...`) from overflowing cooperative/LSP worker stacks.
    mutating func validateNestingDepth() throws(ParseError) {
        try validateDelimiterDepths()
        try validateChainDepths()
    }

    private func validateDelimiterDepths() throws(ParseError) {
        var brace = 0
        var bracket = 0
        var paren = 0
        for tok in lex.tokens {
            switch tok.kind {
                case .lBrace:
                    brace += 1
                    if brace > Self.maxBlockDepth {
                        throw ParseError(
                            message: "maximum block nesting depth (\(Self.maxBlockDepth)) exceeded",
                            offset: tok.offset
                        )
                    }
                case .rBrace: brace = max(0, brace - 1)
                case .lBracket:
                    bracket += 1
                    if bracket > Self.maxExprChainDepth {
                        throw ParseError(
                            message: "maximum bracket nesting depth (\(Self.maxExprChainDepth)) exceeded",
                            offset: tok.offset
                        )
                    }
                case .rBracket: bracket = max(0, bracket - 1)
                case .lParen:
                    paren += 1
                    if paren > Self.maxBlockDepth {
                        throw ParseError(
                            message: "maximum parenthesis nesting depth (\(Self.maxBlockDepth)) exceeded",
                            offset: tok.offset
                        )
                    }
                case .rParen: paren = max(0, paren - 1)
                default: break
            }
        }
    }

    private func validateChainDepths() throws(ParseError) {
        var angle = 0
        var unary = 0
        var member = 0
        var opt = 0
        var prev: TokenKind = .eof
        for tok in lex.tokens {
            let k = tok.kind
            if k == .lt && prev == .ident {
                angle += 1
                if angle > Self.maxTypeNestingDepth {
                    throw ParseError(
                        message: "maximum generic type nesting depth (\(Self.maxTypeNestingDepth)) exceeded",
                        offset: tok.offset
                    )
                }
            } else if k == .gt {
                angle = max(0, angle - 1)
            } else if k == .lBrace || k == .semicolon || k == .eq {
                angle = 0
            }
            let isPrefixKw: Bool
            if k == .ident {
                let s = lex.text(of: tok)
                isPrefixKw = (s == "try" || s == "await" || s == "move" || s == "consume" || s == "inout")
            } else {
                isPrefixKw = (k == .tilde || k == .bang || k == .minus || k == .kwMut)
            }
            unary = isPrefixKw ? unary + 1 : 0
            if unary > Self.maxExprChainDepth {
                throw ParseError(
                    message: "maximum unary operator chain depth (\(Self.maxExprChainDepth)) exceeded",
                    offset: tok.offset
                )
            }
            member = k == .dot ? member + 1 : (k == .ident ? member : 0)
            if member > Self.maxExprChainDepth {
                throw ParseError(
                    message: "maximum member access chain depth (\(Self.maxExprChainDepth)) exceeded",
                    offset: tok.offset
                )
            }
            opt = (k == .question || k == .questionQ) ? opt + (k == .questionQ ? 2 : 1) : 0
            if opt > Self.maxOptionalChainDepth {
                throw ParseError(
                    message: "maximum optional nesting depth (\(Self.maxOptionalChainDepth)) exceeded",
                    offset: tok.offset
                )
            }
            prev = k
        }
    }

    public init(lex: LexResult) {
        self.lex = lex
        self.syntaxBuilder = AlSyntaxBuilder(lex: lex)
    }

    static func makeActorLockFields() -> [FieldDecl] {
        [
            FieldDecl(
                visibility: .private,
                isMutable: true,
                name: "__al_actor_lock",
                type: .named(name: "u64", args: []),
                defaultValue: .intLit(0)
            ),
            FieldDecl(
                visibility: .private,
                isMutable: true,
                name: "__al_actor_owner",
                type: .named(name: "u64", args: []),
                defaultValue: .intLit(0)
            ),
            FieldDecl(
                visibility: .private,
                isMutable: true,
                name: "__al_actor_depth",
                type: .named(name: "u32", args: []),
                defaultValue: .intLit(0)
            )
        ]
    }

    /// Parses `source` under the Family 1 rules. `acceptLegacy` is only for `al migrate`, which must read old spellings.
    public static func parse(_ source: String, acceptLegacy: Bool = false) throws(ParseError) -> ModuleFile {
        let lexed = Lexer.lex(source)
        if let first = lexed.diagnostics.first {
            throw ParseError(message: first.message, offset: first.offset)
        }
        var parser = Parser(lex: lexed)
        parser.strictFamily1 = !acceptLegacy
        return try parser.parseFile()
    }

    var current: Token { lex.tokens[min(cursor, lex.tokens.count - 1)] }

    func peek(_ offset: Int = 1) -> Token {
        let idx = AlParseContracts.peekCursor(cursor, offset: max(0, offset), tokenCount: lex.tokens.count)
        return lex.tokens[idx]
    }

    func rawText(_ token: Token) -> String { lex.text(of: token) }

    func text(_ token: Token) -> String {
        let raw = lex.text(of: token)
        if token.kind == .ident, raw.count >= 2, raw.first == "`", raw.last == "`" {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    /// Matches the ownership prefixes `inout x` / `consume x`: contextual keywords only when an identifier follows on the
    /// same line, so `consume()` or `let inout` still name ordinary bindings (same rule as the self-hosted parser).
    func isOwnershipPrefix(_ word: String) -> Bool {
        isIdent(word) && peek().kind == .ident && !peek().newlineBefore
    }

    /// Matches unescaped contextual keywords only (backtick-escaped `` `async` `` is ALWAYS an identifier!).
    func isIdent(_ word: String, at offset: Int = 0) -> Bool {
        let tok = offset == 0 ? current : peek(offset)
        return tok.kind == .ident && rawText(tok) == word
    }

    @discardableResult
    mutating func advance() -> Token {
        let tok = current
        cursor = AlParseContracts.advanceCursor(cursor, tokenCount: lex.tokens.count)
        return tok
    }

    @discardableResult
    mutating func expect(_ kind: TokenKind, _ desc: String) throws(ParseError) -> Token {
        if current.kind == kind { return advance() }
        throw ParseError(message: "expected \(desc), found '\(text(current))'", offset: current.offset)
    }

    mutating func expectIdent(_ desc: String = "identifier") throws(ParseError) -> String {
        if current.kind == .ident { return text(advance()) }
        throw ParseError(message: "expected \(desc), found '\(text(current))'", offset: current.offset)
    }

    mutating func consumeOptionalSemicolons() {
        while current.kind == .semicolon { advance() }
    }

    public mutating func parseFile() throws(ParseError) -> ModuleFile {
        try validateNestingDepth()
        let policy = parseSafetyPolicy()
        var isSeam = false
        if isIdent("seam") {
            isSeam = true
            advance()
        }

        try expect(.kwMod, "'mod'")
        var modPath = [try expectIdent("module name")]
        while current.kind == .dot {
            advance()
            modPath.append(try expectIdent("module path segment"))
        }
        consumeOptionalSemicolons()

        var imports: [UseDecl] = []
        while current.kind == .kwUse {
            advance()
            var usePath = [try expectIdent("import path")]
            while current.kind == .dot {
                advance()
                usePath.append(try expectIdent("import path segment"))
            }
            imports.append(UseDecl(path: usePath))
            consumeOptionalSemicolons()
        }

        let rootNode = syntaxBuilder.beginNode(.module, startToken: 0)
        var decls: [Decl] = []
        while current.kind != .eof {
            decls.append(try parseTopDecl())
            consumeOptionalSemicolons()
        }
        syntaxBuilder.endNode(rootNode, endTokenExclusive: cursor, qualifiedName: modPath.joined(separator: "."))
        return ModuleFile(
            policy: policy,
            isSeam: isSeam,
            name: modPath,
            imports: imports,
            declarations: decls,
            syntax: syntaxBuilder.finish()
        )
    }

    mutating func parseTypeAliasDecl(mods: DeclModifiers) throws(ParseError) -> TypeAliasDecl {
        advance()  // consume 'type'
        let name = try expectIdent("type alias name")
        try expect(.eq, "'='")
        let underlying = try parseType()
        var pred: Expr?
        if isIdent("where") {
            advance()
            pred = try parseExpr()
        }
        return TypeAliasDecl(visibility: mods.visibility, name: name, underlying: underlying, wherePredicate: pred)
    }

    private mutating func parseSafetyPolicy() -> SafetyPolicy {
        if isIdent("draft") {
            advance()
            return .draft
        }
        if isIdent("safe") {
            advance()
            return .safe
        }
        if isIdent("proven") {
            advance()
            return .proven
        }
        if isIdent("sealed") {
            advance()
            return .sealed
        }
        return .safe
    }
}
