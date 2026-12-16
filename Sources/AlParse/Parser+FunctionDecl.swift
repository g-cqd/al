internal import AlLex

extension Parser {
    mutating func isCallableIntroducer() -> Bool {
        current.kind == .kwFun || isIdent("operator") || isIdent("subscript") || isInitializerIntroducer()
    }

    /// `init(` inside a type: an initializer (`pub init(capacity: usize) { Self(...) }`).
    func isInitializerIntroducer() -> Bool {
        currentTypeScope != nil && isIdent("init") && peek(1).kind == .lParen
    }

    mutating func parseCallableHeaderName() throws(ParseError) -> String {
        if isIdent("operator") {
            advance()
            if current.kind == .kwFun { advance() }
            return try parseOperatorMethodName()
        }
        if isIdent("subscript") {
            advance()
            return "op_subscript"
        }
        if isInitializerIntroducer() {
            advance()
            return "init"
        }
        try expect(.kwFun, "'fun'")
        if isIdent("init") {
            throw ParseError(
                message:
                    "'init' is reserved for initializers: write 'init(...)' without 'fun' (it constructs 'Self'), or rename the function",
                offset: current.offset
            )
        }
        if current.kind != .ident {
            return try parseOperatorMethodName()
        }
        let offset = current.offset
        let name = try expectIdent("function name")
        if name.hasPrefix(Self.constantPrefix) {
            throw ParseError(message: "names beginning with '\(Self.constantPrefix)' are reserved", offset: offset)
        }
        return name
    }

    mutating func parseFunctionDecl(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        let startTok = cursor
        let fnNode = syntaxBuilder.beginNode(.functionDecl, startToken: startTok)
        let rawName = try parseCallableHeaderName()
        let generics = try parseGenericParams()
        try expect(.lParen, "'('")
        var params: [ParamDecl] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseParam())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        try synthesizeImplicitSelfIfNeeded(rawName: rawName, mods: mods, params: &params, offset: startTok)
        // Distinguish `subscript(mut self, _ idx: usize, _ value: T)` setter from getter.
        let name: String =
            if rawName == "op_subscript",
                params.first?.name == "self",
                params.first?.mode == .mut,
                params.count == 3
            {
                "op_subscript_set"
            } else if rawName == "op_sub", params.count == 1, params.first?.name == "self" {
                "op_neg"
            } else {
                rawName
            }
        let qualified = currentTypeScope.map { "\($0).\(name)" } ?? name

        var isThrows = mods.isThrows
        var thrownType: TypeExpr?
        if isIdent("throws") {
            isThrows = true
            advance()
            if current.kind == .lParen {
                advance()
                thrownType = try parseType()
                try expect(.rParen, "')'")
            }
        }
        var retType: TypeExpr?
        if current.kind == .arrow {
            if rawName == "init" {
                throw ParseError(
                    message: "an initializer has no return type: it always returns 'Self'",
                    offset: current.offset
                )
            }
            advance()
            retType = try parseType()
        }
        if rawName == "init" {
            if params.first?.name == "self" {
                throw ParseError(
                    message: "an initializer does not take 'self': it constructs it",
                    offset: current.offset
                )
            }
            retType = .named(name: "Self", args: [])
        }
        let spec: SpecBlock? = isIdent("spec") ? try parseSpecBlock() : nil
        let body: BlockExpr = mods.isNative ? BlockExpr(statements: [], trailingExpr: nil) : try parseBlock()
        synthesizeImplicitBorrowSelfIfNeeded(rawName: rawName, mods: mods, body: body, spec: spec, params: &params)
        syntaxBuilder.endNode(fnNode, endTokenExclusive: cursor, qualifiedName: qualified)
        return FunctionDecl(
            visibility: mods.visibility,
            isNative: mods.isNative,
            nativeABI: mods.nativeABI,
            isAsync: mods.isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: mods.isolation,
            target: mods.target,
            name: name,
            genericParams: generics,
            params: params,
            returnType: retType,
            spec: spec,
            body: body,
            isStatic: mods.isStatic
        )
    }

    mutating func parseFunctionDecl(isPublic: Bool, target: TargetArch?) throws(ParseError) -> FunctionDecl {
        var mods = DeclModifiers()
        mods.isPublic = isPublic
        mods.target = target
        return try parseFunctionDecl(mods: mods)
    }

    mutating func parseParam() throws(ParseError) -> ParamDecl {
        var isGhost = false
        if isIdent("ghost") {
            advance()
            isGhost = true
        }
        var mode = parseParamMode()
        if isIdent("self") {
            advance()
            return ParamDecl(
                externalLabel: "_",
                name: "self",
                mode: mode,
                type: .named(name: "Self", args: []),
                defaultValue: nil,
                isGhost: isGhost
            )
        }

        let first = try expectIdent("parameter name or label")
        let label: String?
        let name: String
        if current.kind == .ident {
            label = first
            name = text(advance())
        } else {
            label = nil
            name = first
        }

        try expect(.colon, "':'")
        let postMode = parseParamMode()
        if postMode != .borrow { mode = postMode }
        if current.kind == .hash { mode = .comptime }

        // `sendable` in front of a function type: a word of the parameter, not of the type.
        var isSendable = false
        if isIdent("sendable"), peek().kind == .lParen || peek().kind == .ident {
            isSendable = true
            advance()
        }
        var type = try parseType()
        if isSendable {
            guard case .fnType = type else {
                throw ParseError(message: "'sendable' applies to a function type", offset: current.offset)
            }
        }
        var isVariadic = false
        if current.kind == .dotDot, peek().kind == .dot {
            advance()
            advance()
            isVariadic = true
            type = .named(name: "Span", args: [type])
        }
        var defVal: Expr?
        if current.kind == .eq {
            advance()
            defVal = try parseExpr()
        }
        return ParamDecl(
            externalLabel: label,
            name: name,
            mode: mode,
            type: type,
            defaultValue: defVal,
            isGhost: isGhost,
            isVariadic: isVariadic,
            isSendable: isSendable
        )
    }

    mutating func synthesizeImplicitSelfIfNeeded(
        rawName: String,
        mods: DeclModifiers,
        params: inout [ParamDecl],
        offset: Int
    ) throws(ParseError) {
        if mods.isStatic && (mods.isMutating || mods.isConsuming) {
            throw ParseError(
                message: "'static' cannot be combined with 'mutating' or 'consuming'",
                offset: offset
            )
        }
        if mods.isMutating && mods.isConsuming {
            throw ParseError(
                message: "'mutating' and 'consuming' cannot be combined on the same method",
                offset: offset
            )
        }
        if mods.isStatic, params.first?.name == "self" {
            throw ParseError(
                message: "a 'static' function cannot take 'self'",
                offset: offset
            )
        }
        guard mods.isMutating || mods.isConsuming else { return }
        if rawName == "init" {
            throw ParseError(
                message: "an initializer cannot be marked 'mutating' or 'consuming'",
                offset: offset
            )
        }
        if params.first?.name == "self" {
            throw ParseError(
                message:
                    "do not write explicit 'self' parameter on a '\(mods.isMutating ? "mutating" : "consuming")' method (it receives implicit 'self')",
                offset: offset
            )
        }
        let selfMode: ParamMode = mods.isMutating ? .mut : .move
        params.insert(
            ParamDecl(
                externalLabel: "_",
                name: "self",
                mode: selfMode,
                type: .named(name: "Self", args: []),
                defaultValue: nil
            ),
            at: 0
        )
    }

    mutating func parseParamMode() -> ParamMode {
        if current.kind == .hash {
            advance()
            return .comptime
        }
        if current.kind == .kwMut || isIdent("inout") {
            advance()
            return .mut
        }
        if isIdent("move") || isIdent("consuming") {
            advance()
            return .move
        }
        if isIdent("borrowing") {
            advance()
            return .borrow
        }
        if isIdent("out") {
            advance()
            return .out
        }
        return .borrow
    }
}
