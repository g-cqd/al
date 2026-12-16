internal import AlLex

extension Parser {
    struct DeclModifiers {
        var visibility: Visibility = .internal
        var isPublic: Bool {
            get { visibility == .public }
            set { if newValue { visibility = .public } }
        }
        var isStatic: Bool = false
        var isMutating: Bool = false
        var isConsuming: Bool = false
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
        if isIdent("const") { throw obsoleteConstError() }
        if isIdent("static") {
            throw ParseError(
                message: "'static' belongs inside a type: a module-level constant is written 'let name: T = value'",
                offset: current.offset
            )
        }
        switch current.kind {
            case .kwLet:
                return .function(try parseConstantDecl(mods: mods))
            case .kwVar:
                throw ParseError(
                    message: "a module cannot hold mutable state: write 'let name: T = value' for a constant",
                    offset: current.offset
                )
            case .kwFun:
                return .function(try parseFunctionDecl(mods: mods))
            case .kwStruct:
                return .structDecl(try parseStructDecl(mods: mods))
            case .kwEnum:
                return .enumDecl(try parseEnumDecl(mods: mods))
            case .kwType:
                return .typeAlias(try parseTypeAliasDecl(mods: mods))
            default:
                throw ParseError(message: "expected declaration, found '\(text(current))'", offset: current.offset)
        }
    }

    /// Prefix of the function that carries a constant (`static let name` in a type, `let name` in a module). Every
    /// stage reads a constant through it: the checker types a use by its return type, the verifier lowers the
    /// initializer in place, and the code generators emit the literal or an always-inlined call.
    public static let constantPrefix = "__const_"

    func obsoleteConstError() -> ParseError {
        ParseError(
            message:
                "'const' is not a source spelling: write 'static let name: T = value' in a type, or 'let name: T = value' in a module",
            offset: current.offset
        )
    }

    /// `static let name: T = value` in a type body. Returns `nil` when `mods.isStatic` is false and current token is not `static`.
    mutating func parseStaticConstant(mods: DeclModifiers) throws(ParseError) -> FunctionDecl? {
        if mods.isStatic {
            guard current.kind == .kwLet else { return nil }
            return try parseConstantDecl(mods: mods)
        }
        guard isIdent("static") else { return nil }
        advance()
        if current.kind == .kwVar {
            throw ParseError(
                message:
                    "'static var' requires a computed body '{ ... }'; for a compile-time constant write 'static let'",
                offset: current.offset
            )
        }
        guard current.kind == .kwLet else {
            throw ParseError(
                message: "expected 'let', 'var', or 'fun' after 'static', found '\(text(current))'",
                offset: current.offset
            )
        }
        return try parseConstantDecl(mods: mods)
    }

    /// Parses a `static var name: T [spec { ... }] { ... }` computed type property when `mods.isStatic` and current is `var`.
    mutating func parseStaticComputedProperty(
        mods: DeclModifiers,
        ownerName: String
    ) throws(ParseError) -> FunctionDecl? {
        guard mods.isStatic, current.kind == .kwVar else { return nil }
        advance()
        let propName = try expectIdent("static property name")
        try expect(.colon, "':'")
        let propType = try parseType()
        guard isIdent("spec") || current.kind == .lBrace else {
            throw ParseError(
                message:
                    "'static var' is not supported as stored mutable global state: write 'static let' for a constant, or 'static var \(propName): ... { ... }' for a computed property",
                offset: current.offset
            )
        }
        let userSpec: SpecBlock?
        let body: BlockExpr
        if isIdent("spec") || !isAccessorBlockAhead() {
            userSpec = isIdent("spec") ? try parseSpecBlock() : nil
            body = try parseBlock()
        } else {
            try expect(.lBrace, "'{'")
            var getterBody: BlockExpr?
            var getterSpec: SpecBlock?
            while current.kind != .rBrace && current.kind != .eof {
                let kw = try expectIdent("'get'")
                guard kw == "get" else {
                    throw ParseError(
                        message: "static computed property '\(ownerName).\(propName)' cannot have a '\(kw)' accessor",
                        offset: current.offset
                    )
                }
                getterSpec = isIdent("spec") ? try parseSpecBlock() : nil
                getterBody = try parseBlock()
                consumeOptionalSemicolons()
            }
            try expect(.rBrace, "'}'")
            guard let gBody = getterBody else {
                throw ParseError(
                    message: "static computed property '\(ownerName).\(propName)' must define a 'get' accessor",
                    offset: current.offset
                )
            }
            userSpec = getterSpec
            body = gBody
        }
        var effects = userSpec?.effects ?? []
        if !effects.contains(.noAlloc) { effects.append(.noAlloc) }
        if !effects.contains(.noRecursion) { effects.append(.noRecursion) }
        let spec = SpecBlock(
            effects: effects,
            requires: userSpec?.requires ?? [],
            ensures: userSpec?.ensures ?? [],
            invariants: userSpec?.invariants ?? [],
            limits: userSpec?.limits ?? [],
            proves: userSpec?.proves ?? []
        )
        return FunctionDecl(
            visibility: mods.visibility,
            isolation: mods.isolation,
            target: mods.target,
            name: "__get_\(propName)",
            genericParams: [],
            params: [],
            returnType: propType,
            spec: spec,
            body: body
        )
    }

    /// `let name: T = value`, after any `static`. The current token is `let`.
    mutating func parseConstantDecl(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        let node = syntaxBuilder.beginNode(.functionDecl, startToken: cursor)
        advance()  // consume 'let'
        let name = try expectIdent("constant name")
        let qualified = currentTypeScope.map { "\($0).\(name)" } ?? name
        defer { syntaxBuilder.endNode(node, endTokenExclusive: cursor, qualifiedName: qualified) }
        // The type may be left out when the value makes it evident (`let origin = Point(x: 0, y: 0)`): the
        // checker fills it in.
        var ty: TypeExpr?
        if current.kind == .colon {
            advance()
            ty = try parseType()
        }
        guard current.kind == .eq else {
            throw ParseError(message: "a constant needs a value: write '\(name) = value'", offset: current.offset)
        }
        advance()
        let val = try parseExpr()
        let spec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [],
            invariants: [],
            limits: [],
            proves: []
        )
        return FunctionDecl(
            visibility: mods.visibility,
            isolation: mods.isolation,
            target: mods.target,
            name: Self.constantPrefix + name,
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
            case "static" where currentTypeScope != nil: mods.isStatic = true
            case "mutating" where currentTypeScope != nil: mods.isMutating = true
            case "consuming" where currentTypeScope != nil: mods.isConsuming = true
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

    func isInvariantBlockStart() -> Bool {
        current.kind == .ident && text(current) == "invariant" && peek(1).kind == .lBrace
    }

    /// Parses a type representation `invariant { pred1; pred2 ... }` block on a `struct` or `actor`.
    mutating func parseInvariantBlock() throws(ParseError) -> [Expr] {
        advance()
        try expect(.lBrace, "'{'")
        var preds: [Expr] = []
        while current.kind != .rBrace && current.kind != .eof {
            if current.kind == .semicolon {
                advance()
                continue
            }
            preds.append(try parseExpr())
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return preds
    }

    private mutating func parseActorDecl(mods: DeclModifiers) throws(ParseError) -> ActorDecl {
        advance()
        let name = try expectIdent("actor name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []
        var invariants: [Expr] = []
        while current.kind != .rBrace && current.kind != .eof {
            if isInvariantBlockStart() {
                invariants.append(contentsOf: try parseInvariantBlock())
                if current.kind == .semicolon { advance() }
                continue
            }
            var mMods = try parseDeclModifiers()
            if let constant = try parseStaticConstant(mods: mMods) {
                methods.append(constant)
            } else if let staticProp = try parseStaticComputedProperty(mods: mMods, ownerName: name) {
                methods.append(staticProp)
            } else if current.kind == .kwFun || isCallableIntroducer() {
                defaultedActorIsolation = nil
                if mMods.isolation == .inherited {
                    mMods.isolation = mMods.isStatic ? .nonisolated : .actor(name)
                    if !mMods.isStatic { defaultedActorIsolation = name }
                }
                methods.append(try parseFunctionDecl(mods: mMods))
                defaultedActorIsolation = nil
            } else if current.kind == .kwLet || current.kind == .kwVar {
                let effIso = mMods.isolation == .inherited ? .actor(name) : mMods.isolation
                let member = try parseStructFieldOrProperty(
                    visibility: mMods.visibility,
                    isolation: effIso,
                    structName: name
                )
                if let field = member.field { fields.append(field) }
                methods.append(contentsOf: member.accessors)
            } else {
                throw ParseError(
                    message: "expected 'let', 'var', 'fun', or 'invariant' inside actor",
                    offset: current.offset
                )
            }
            if current.kind == .semicolon { advance() }
        }
        try expect(.rBrace, "'}'")
        // Every non-global actor embeds a private per-instance lock word + owner/depth state.
        if !mods.isGlobalActor {
            fields.append(contentsOf: Self.makeActorLockFields())
        }
        return ActorDecl(
            isPublic: mods.isPublic,
            isGlobal: mods.isGlobalActor,
            name: name,
            genericParams: generics,
            conformances: conformances,
            fields: fields,
            methods: methods,
            invariants: invariants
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
}
