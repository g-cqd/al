internal import AlLex

extension Parser {
    struct DeclModifiers {
        var visibility: Visibility = .internal
        var isPublic: Bool {
            get { visibility == .public }
            set { if newValue { visibility = .public } }
        }
        var isNative: Bool = false
        var nativeABI: String?
        var isAsync: Bool = false
        var isThrows: Bool = false
        var isSerialized: Bool = false
        var isGlobalActor: Bool = false
        var isolation: ActorIsolation = .inherited
        var target: TargetArch?
        var isLinear: Bool = false
        var isPacked: Bool = false
        var isObservable: Bool = false
        var isLocal: Bool = false
    }

    mutating func parseTopDecl() throws(ParseError) -> Decl {
        if current.kind == .hash, peek().kind == .lBrace {
            advance()
            return .comptimeBlock(try parseBlock())
        }

        let mods = try parseDeclModifiers()
        if isIdent("suite"), peek().kind == .stringLit {
            return .suiteDecl(try parseSuiteDecl(isSerialized: mods.isSerialized))
        }
        if isIdent("test"), peek().kind == .stringLit {
            return .testDecl(try parseTestDecl(mods: mods))
        }
        if isIdent("protocol") {
            return .protocolDecl(try parseProtocolDecl(mods: mods))
        }
        if isIdent("session") {
            return .sessionDecl(try parseSessionDecl(mods: mods))
        }
        if isIdent("extend") {
            return .extendDecl(try parseExtendDecl(mods: mods))
        }
        if isIdent("actor") {
            return .actorDecl(try parseActorDecl(mods: mods))
        }
        if isIdent("const") {
            return .function(try parseConstDecl(mods: mods))
        }
        switch current.kind {
            case .kwFun:
                return .function(try parseFunctionDecl(mods: mods))
            case .kwStruct:
                return .structDecl(try parseStructDecl(mods: mods))
            case .kwEnum:
                return .enumDecl(try parseEnumDecl(mods: mods))
            default:
                throw ParseError(message: "expected declaration, found '\(text(current))'", offset: current.offset)
        }
    }

    mutating func parseConstDecl(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        advance()  // consume 'const'
        let name = try expectIdent("constant name")
        try expect(.colon, "':'")
        let ty = try parseType()
        try expect(.eq, "'='")
        let val = try parseExpr()
        let spec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [.binary(.eq, .ident("result"), val)],
            invariants: [],
            limits: [],
            proves: []
        )
        return FunctionDecl(
            visibility: mods.visibility,
            isolation: mods.isolation,
            target: mods.target,
            name: "__const_\(name)",
            genericParams: [],
            params: [],
            returnType: ty,
            spec: spec,
            body: BlockExpr(statements: [], trailingExpr: val)
        )
    }

    mutating func parseDeclModifiers() throws(ParseError) -> DeclModifiers {
        var mods = DeclModifiers()
        while try parseOneModifier(into: &mods) {}
        return mods
    }

    private mutating func parseOneModifier(into mods: inout DeclModifiers) throws(ParseError) -> Bool {
        if current.kind == .kwPub {
            mods.visibility = .public
            advance()
            return true
        }
        guard current.kind == .ident else { return false }
        switch rawText(current) {
            case "isolated" where peek().kind == .lParen:
                mods.isolation = try parseIsolatedAttr()
            case "target":
                mods.target = try parseTargetAttr()
            case "native":
                mods.isNative = true
                advance()
                if current.kind == .stringLit {
                    let raw = text(advance())
                    mods.nativeABI = String(raw.dropFirst().dropLast())
                }
            default:
                return parseSimpleModifier(rawText(current), into: &mods)
        }
        return true
    }

    private mutating func parseSimpleModifier(_ word: String, into mods: inout DeclModifiers) -> Bool {
        switch word {
            case "nonisolated": mods.isolation = .nonisolated
            case "concurrent": mods.isolation = .concurrent
            case "package": mods.visibility = .package
            case "private": mods.visibility = .private
            case "async": mods.isAsync = true
            case "throws": mods.isThrows = true
            case "serialized": mods.isSerialized = true
            case "global": mods.isGlobalActor = true
            case "linear": mods.isLinear = true
            case "packed": mods.isPacked = true
            case "observable": mods.isObservable = true
            case "local": mods.isLocal = true
            default: return false
        }
        advance()
        return true
    }

    mutating func parseIsolatedAttr() throws(ParseError) -> ActorIsolation {
        advance()  // consume 'isolated'
        try expect(.lParen, "'('")
        let actorName = try expectIdent("actor name (e.g. 'main' or global actor name)")
        try expect(.rParen, "')'")
        return .actor(actorName)
    }

    private mutating func parseSuiteDecl(isSerialized: Bool) throws(ParseError) -> SuiteDecl {
        advance()  // consume 'suite'
        let rawName = text(advance())
        let cleanName = String(rawName.dropFirst().dropLast())
        try expect(.lBrace, "'{'")
        var tests: [TestDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
            var tMods = try parseDeclModifiers()
            if isSerialized { tMods.isSerialized = true }
            guard isIdent("test") else {
                throw ParseError(
                    message: "expected 'test' inside suite, found '\(text(current))'",
                    offset: current.offset
                )
            }
            tests.append(try parseTestDecl(mods: tMods))
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return SuiteDecl(name: cleanName, isSerialized: isSerialized, tests: tests)
    }

    private mutating func parseTestDecl(mods: DeclModifiers) throws(ParseError) -> TestDecl {
        advance()  // consume 'test'
        guard current.kind == .stringLit else {
            throw ParseError(message: "expected test name string literal", offset: current.offset)
        }
        let rawName = text(advance())
        let cleanName = String(rawName.dropFirst().dropLast())
        var paramName: String?
        var paramCases: [Expr] = []
        if current.kind == .kwFor {
            advance()
            paramName = try expectIdent("parameterized test variable")
            try expect(.kwIn, "'in'")
            try expect(.lBracket, "'['")
            while current.kind != .rBracket && current.kind != .eof {
                paramCases.append(try parseExpr())
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.rBracket, "']'")
        }
        let body = try parseBlock()
        return TestDecl(
            name: cleanName,
            isSerialized: mods.isSerialized,
            isAsync: mods.isAsync,
            isThrows: mods.isThrows,
            paramName: paramName,
            paramCases: paramCases,
            body: body
        )
    }

    private mutating func parseActorDecl(mods: DeclModifiers) throws(ParseError) -> ActorDecl {
        advance()
        let name = try expectIdent("actor name")
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
            var mMods = try parseDeclModifiers()
            if current.kind == .kwFun {
                if mMods.isolation == .inherited { mMods.isolation = .actor(name) }
                methods.append(try parseFunctionDecl(mods: mMods))
            } else if current.kind == .kwLet || current.kind == .kwVar {
                let isMut = current.kind == .kwVar
                advance()
                let fname = try expectIdent("field name")
                try expect(.colon, "':'")
                let ftype = try parseType()
                fields.append(
                    FieldDecl(isPublic: mMods.isPublic, isMutable: isMut, name: fname, type: ftype, defaultValue: nil)
                )
            } else {
                throw ParseError(message: "expected 'let', 'var', or 'fun' inside actor", offset: current.offset)
            }
            if current.kind == .semicolon { advance() }
        }
        try expect(.rBrace, "'}'")
        // Every non-global actor embeds a private per-instance lock word so distinct actor instances
        // execute concurrently without contending on a single global lock.
        if !mods.isGlobalActor {
            fields.append(
                FieldDecl(
                    visibility: .private,
                    isMutable: true,
                    name: "__al_actor_lock",
                    type: .named(name: "u64", args: []),
                    defaultValue: .intLit(0)
                )
            )
        }
        return ActorDecl(
            isPublic: mods.isPublic,
            isGlobal: mods.isGlobalActor,
            name: name,
            genericParams: generics,
            conformances: conformances,
            fields: fields,
            methods: methods
        )
    }

    private mutating func parseTargetAttr() throws(ParseError) -> TargetArch {
        advance()
        try expect(.lParen, "'('")
        let name = try expectIdent("target architecture")
        guard let arch = TargetArch(rawValue: name) else {
            throw ParseError(message: "unknown target '\(name)'", offset: current.offset)
        }
        try expect(.rParen, "')'")
        return arch
    }

    mutating func parseGenericParams() throws(ParseError) -> [GenericParam] {
        guard current.kind == .lt else { return [] }
        advance()
        var params: [GenericParam] = []
        while current.kind != .gt && current.kind != .eof {
            let isCt = current.kind == .hash
            if isCt { advance() }
            let name = try expectIdent("generic parameter name")
            var constraint: TypeExpr?
            if current.kind == .colon {
                advance()
                constraint = try parseType()
            }
            params.append(GenericParam(isComptime: isCt, name: name, constraint: constraint))
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.gt, "'>'")
        return params
    }

    /// Maps an operator token (`==`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `/`, `%`, `&`, `|`, `^`)
    /// to its canonical protocol/method name (`op_eq`, `op_lt`, `op_add`, ...).
    mutating func parseOperatorMethodName() throws(ParseError) -> String {
        switch current.kind {
            case .eqEq:
                advance()
                return "op_eq"
            case .bangEq:
                advance()
                return "op_ne"
            case .lt:
                advance()
                return "op_lt"
            case .ltEq:
                advance()
                return "op_le"
            case .gt:
                advance()
                return "op_gt"
            case .gtEq:
                advance()
                return "op_ge"
            case .plus:
                advance()
                return "op_add"
            case .minus:
                advance()
                return "op_sub"
            case .star:
                advance()
                return "op_mul"
            case .slash:
                advance()
                return "op_div"
            case .percent:
                advance()
                return "op_rem"
            case .amp:
                advance()
                return "op_bitand"
            case .pipe:
                advance()
                return "op_bitor"
            case .caret:
                advance()
                return "op_bitxor"
            case .bang:
                advance()
                return "op_not"
            case .tilde:
                advance()
                return "op_bitnot"
            case .lBracket:
                advance()
                try expect(.rBracket, "']'")
                return "op_subscript"
            default:
                throw ParseError(
                    message:
                        "expected operator symbol (==, !=, <, <=, >, >=, +, -, *, /, %, &, |, ^, !, ~, []), found '\(text(current))'",
                    offset: current.offset
                )
        }
    }

    mutating func isCallableIntroducer() -> Bool {
        current.kind == .kwFun || isIdent("operator") || isIdent("subscript")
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
        try expect(.kwFun, "'fun'")
        if current.kind != .ident {
            return try parseOperatorMethodName()
        }
        return try expectIdent("function name")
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
            advance()
            retType = try parseType()
        }
        let spec: SpecBlock? = isIdent("spec") ? try parseSpecBlock() : nil
        let body: BlockExpr = mods.isNative ? BlockExpr(statements: [], trailingExpr: nil) : try parseBlock()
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
            body: body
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

        var type = try parseType()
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
            isVariadic: isVariadic
        )
    }

    private mutating func parseParamMode() -> ParamMode {
        if current.kind == .hash {
            advance()
            return .comptime
        }
        if current.kind == .kwMut {
            advance()
            return .mut
        }
        if isIdent("move") {
            advance()
            return .move
        }
        if isIdent("out") {
            advance()
            return .out
        }
        return .borrow
    }
}
